//// The teaming board: what members have posted, read out of `records`.
////
//// `records` keeps every record as it came, valid or not. The `net_*`
//// tables here hold only the ones that pass their check
//// (`vindor_core/atproto/teaming`), with the columns a query filters on beside
//// the checked JSON. They follow the ingester pattern from Dan Abramov's
//// "A Social Filesystem": a commit upserts or deletes by at-uri, an account
//// event hides or shows everything an account posted, an identity event
//// changes the handle shown.
////
//// Nothing here is a source of truth. `clear` empties it and
//// `vindor/atproto/log.replay` builds it again from the event log.

import gleam/dict.{type Dict}
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor_core/atproto/build
import vindor_core/atproto/teaming

pub const schema = "
create table if not exists net_accounts (
  did text primary key, handle text, handle_time_us integer not null default 0,
  active integer not null default 1, active_time_us integer not null default 0);
create table if not exists net_profiles (
  did text primary key, uri text not null, cid text not null,
  name text not null, json text not null);
create table if not exists net_looking_for (
  uri text primary key, did text not null, cid text not null,
  notice_id text, expires_at text, created_at text not null,
  json text not null);
create index if not exists net_looking_for_notice
  on net_looking_for (notice_id);
create table if not exists net_interests (
  uri text primary key, did text not null, cid text not null,
  subject text not null, json text not null);
create index if not exists net_interests_subject on net_interests (subject);
-- Follows of open-alternatives entries; subject is the entry's web page.
create table if not exists net_follows (
  uri text primary key, did text not null, cid text not null,
  subject text not null, intent text not null);
create index if not exists net_follows_subject on net_follows (subject);
create table if not exists net_teams (
  uri text primary key, did text not null, cid text not null,
  notice_id text, status text not null, json text not null);
-- The lead's side of each membership; replaced whenever the team changes.
create table if not exists net_team_members (
  team_uri text not null, did text not null, role text not null,
  primary key (team_uri, did));
-- The member's side. A member is confirmed only when both sides exist.
create table if not exists net_memberships (
  uri text primary key, did text not null, cid text not null,
  team_uri text not null);
-- Building the open version of a failed system (`vindor_core/atproto/build`);
-- subject is the project's page on We Could've Built That. Joining a
-- build is a net_follows row with intent 'build', not a table here.
create table if not exists net_build_links (
  uri text primary key, did text not null, cid text not null,
  subject text not null, url text not null, title text, kind text not null,
  created_at text not null);
create index if not exists net_build_links_subject on net_build_links (subject);
create table if not exists net_build_updates (
  uri text primary key, did text not null, cid text not null,
  subject text not null, text text not null, created_at text not null);
create index if not exists net_build_updates_subject
  on net_build_updates (subject);
-- Not derived from the log, so never cleared: the handle an account had
-- when it signed in here. Jetstream only says when a handle changes.
create table if not exists signin_handles (
  did text primary key, handle text not null, time_us integer not null);
"

/// Raise this when the tables or a check in `vindor_core/atproto/teaming`
/// change: `db.migrate` replays the log once for each new value.
pub const version = "4"

const tables = [
  "net_accounts", "net_profiles", "net_looking_for", "net_interests",
  "net_teams", "net_team_members", "net_memberships", "net_follows",
  "net_build_links", "net_build_updates",
]

// --- writing: called by the log as it folds ------------------------------------

/// Bring the board in line with one record, after `records` has changed.
/// A record that is gone, or that fails its check, has no row here.
pub fn project(
  conn: Connection,
  did did: String,
  collection collection: String,
  rkey rkey: String,
) -> Result(Nil, sqlight.Error) {
  let uri = "at://" <> did <> "/" <> collection <> "/" <> rkey
  use stored <- result.try(
    sqlight.query(
      "select cid, json from records where uri = ?",
      on: conn,
      with: [sqlight.text(uri)],
      expecting: {
        use cid <- decode.field(0, decode.string)
        use text <- decode.field(1, decode.string)
        decode.success(#(cid, text))
      },
    ),
  )
  let checked = case stored {
    [#(cid, text), ..] ->
      json.parse(text, decode.dynamic)
      |> result.replace_error(Nil)
      |> result.try(check(collection, rkey, _))
      |> result.map(fn(valid) { #(cid, text, valid) })
    [] -> Error(Nil)
  }
  use _ <- result.try(case checked {
    Ok(#(cid, text, valid)) -> upsert(conn, uri, did, cid, text, valid)
    Error(Nil) -> remove(conn, uri, did, collection)
  })
  case collection == teaming.nsid_profile {
    True -> touch(conn)
    False -> Ok(Nil)
  }
}

/// Count a change to who the members are. `vindor/matching/members` compares this
/// number with the one it last synced at, so it does no work in between.
fn touch(conn: Connection) -> Result(Nil, sqlight.Error) {
  exec(
    conn,
    "insert into settings (key, value) values ('members_changed', '1')
     on conflict (key) do update set value = cast(value as integer) + 1",
    [],
  )
}

/// One of our record types, checked.
type Valid {
  ValidProfile(teaming.Profile)
  ValidLookingFor(teaming.LookingFor)
  ValidInterest(teaming.Interest)
  ValidTeam(teaming.Team)
  ValidMembership(teaming.Membership)
  ValidFollow(teaming.Follow)
  ValidBuildLink(build.Link)
  ValidBuildUpdate(build.Update)
}

fn check(
  collection: String,
  rkey: String,
  data: Dynamic,
) -> Result(Valid, Nil) {
  case collection {
    c if c == teaming.nsid_profile ->
      // One profile per account, and the lexicon fixes its key.
      case rkey {
        "self" -> teaming.profile(data) |> result.map(ValidProfile)
        _ -> Error(Nil)
      }
    c if c == teaming.nsid_looking_for ->
      teaming.looking_for(data) |> result.map(ValidLookingFor)
    c if c == teaming.nsid_interest ->
      teaming.interest(data) |> result.map(ValidInterest)
    c if c == teaming.nsid_team -> teaming.team(data) |> result.map(ValidTeam)
    c if c == teaming.nsid_membership ->
      teaming.membership(data) |> result.map(ValidMembership)
    c if c == teaming.nsid_follow ->
      teaming.follow(data) |> result.map(ValidFollow)
    c if c == build.nsid_link -> build.link(data) |> result.map(ValidBuildLink)
    c if c == build.nsid_update ->
      build.update(data) |> result.map(ValidBuildUpdate)
    _ -> Error(Nil)
  }
}

fn upsert(
  conn: Connection,
  uri: String,
  did: String,
  cid: String,
  text: String,
  valid: Valid,
) -> Result(Nil, sqlight.Error) {
  let key = [sqlight.text(uri), sqlight.text(did), sqlight.text(cid)]
  case valid {
    ValidProfile(p) ->
      exec(
        conn,
        "insert into net_profiles (uri, did, cid, name, json)
         values (?, ?, ?, ?, ?)
         on conflict (did) do update set uri = excluded.uri,
           cid = excluded.cid, name = excluded.name, json = excluded.json",
        list.append(key, [sqlight.text(p.name), sqlight.text(text)]),
      )
    ValidLookingFor(l) ->
      exec(
        conn,
        "insert into net_looking_for
           (uri, did, cid, notice_id, expires_at, created_at, json)
         values (?, ?, ?, ?, ?, ?, ?)
         on conflict (uri) do update set cid = excluded.cid,
           notice_id = excluded.notice_id, expires_at = excluded.expires_at,
           created_at = excluded.created_at, json = excluded.json",
        list.append(key, [
          sqlight.nullable(sqlight.text, notice_id(l.notice)),
          sqlight.nullable(sqlight.text, l.expires_at),
          sqlight.text(l.created_at),
          sqlight.text(text),
        ]),
      )
    ValidInterest(i) ->
      exec(
        conn,
        "insert into net_interests (uri, did, cid, subject, json)
         values (?, ?, ?, ?, ?)
         on conflict (uri) do update set cid = excluded.cid,
           subject = excluded.subject, json = excluded.json",
        list.append(key, [sqlight.text(i.subject), sqlight.text(text)]),
      )
    ValidTeam(t) -> {
      use _ <- result.try(exec(
        conn,
        "insert into net_teams (uri, did, cid, notice_id, status, json)
         values (?, ?, ?, ?, ?, ?)
         on conflict (uri) do update set cid = excluded.cid,
           notice_id = excluded.notice_id, status = excluded.status,
           json = excluded.json",
        list.append(key, [
          sqlight.nullable(sqlight.text, notice_id(t.notice)),
          sqlight.text(t.status),
          sqlight.text(text),
        ]),
      ))
      use _ <- result.try(
        exec(conn, "delete from net_team_members where team_uri = ?", [
          sqlight.text(uri),
        ]),
      )
      list.try_each(t.members, fn(m) {
        exec(
          conn,
          "insert or replace into net_team_members (team_uri, did, role)
           values (?, ?, ?)",
          [sqlight.text(uri), sqlight.text(m.did), sqlight.text(m.role)],
        )
      })
    }
    ValidMembership(m) ->
      exec(
        conn,
        "insert into net_memberships (uri, did, cid, team_uri)
         values (?, ?, ?, ?)
         on conflict (uri) do update set cid = excluded.cid,
           team_uri = excluded.team_uri",
        list.append(key, [sqlight.text(m.team)]),
      )
    ValidFollow(f) ->
      exec(
        conn,
        "insert into net_follows (uri, did, cid, subject, intent)
         values (?, ?, ?, ?, ?)
         on conflict (uri) do update set cid = excluded.cid,
           subject = excluded.subject, intent = excluded.intent",
        list.append(key, [sqlight.text(f.subject), sqlight.text(f.intent)]),
      )
    ValidBuildLink(l) ->
      exec(
        conn,
        "insert into net_build_links
           (uri, did, cid, subject, url, title, kind, created_at)
         values (?, ?, ?, ?, ?, ?, ?, ?)
         on conflict (uri) do update set cid = excluded.cid,
           subject = excluded.subject, url = excluded.url,
           title = excluded.title, kind = excluded.kind,
           created_at = excluded.created_at",
        list.append(key, [
          sqlight.text(l.subject),
          sqlight.text(l.url),
          sqlight.nullable(sqlight.text, l.title),
          sqlight.text(l.kind),
          sqlight.text(l.created_at),
        ]),
      )
    ValidBuildUpdate(u) ->
      exec(
        conn,
        "insert into net_build_updates
           (uri, did, cid, subject, text, created_at)
         values (?, ?, ?, ?, ?, ?)
         on conflict (uri) do update set cid = excluded.cid,
           subject = excluded.subject, text = excluded.text,
           created_at = excluded.created_at",
        list.append(key, [
          sqlight.text(u.subject),
          sqlight.text(u.text),
          sqlight.text(u.created_at),
        ]),
      )
  }
}

fn remove(
  conn: Connection,
  uri: String,
  did: String,
  collection: String,
) -> Result(Nil, sqlight.Error) {
  let by_uri = fn(table) {
    exec(conn, "delete from " <> table <> " where uri = ?", [sqlight.text(uri)])
  }
  case collection {
    // Keyed by account; only the row this record made is removed.
    c if c == teaming.nsid_profile ->
      exec(conn, "delete from net_profiles where did = ? and uri = ?", [
        sqlight.text(did),
        sqlight.text(uri),
      ])
    c if c == teaming.nsid_looking_for -> by_uri("net_looking_for")
    c if c == teaming.nsid_interest -> by_uri("net_interests")
    c if c == teaming.nsid_team -> {
      use _ <- result.try(by_uri("net_teams"))
      exec(conn, "delete from net_team_members where team_uri = ?", [
        sqlight.text(uri),
      ])
    }
    c if c == teaming.nsid_membership -> by_uri("net_memberships")
    c if c == teaming.nsid_follow -> by_uri("net_follows")
    c if c == build.nsid_link -> by_uri("net_build_links")
    c if c == build.nsid_update -> by_uri("net_build_updates")
    _ -> Ok(Nil)
  }
}

/// An account was deactivated, deleted or taken down, or came back. Its
/// rows stay; every reader below leaves out an account that is not active.
/// An older event never undoes a newer one.
pub fn set_active(
  conn: Connection,
  did did: String,
  active active: Bool,
  time_us time_us: Int,
) -> Result(Nil, sqlight.Error) {
  exec(
    conn,
    "insert into net_accounts (did, active, active_time_us) values (?, ?, ?)
     on conflict (did) do update set active = excluded.active,
       active_time_us = excluded.active_time_us
     where excluded.active_time_us >= net_accounts.active_time_us",
    [sqlight.text(did), sqlight.bool(active), sqlight.int(time_us)],
  )
  |> result.try(fn(_) { touch(conn) })
}

/// An account's handle, from an identity event or from a sign-in here.
pub fn set_handle(
  conn: Connection,
  did did: String,
  handle handle: String,
  time_us time_us: Int,
) -> Result(Nil, sqlight.Error) {
  exec(
    conn,
    "insert into net_accounts (did, handle, handle_time_us) values (?, ?, ?)
     on conflict (did) do update set handle = excluded.handle,
       handle_time_us = excluded.handle_time_us
     where excluded.handle_time_us >= net_accounts.handle_time_us",
    [sqlight.text(did), sqlight.text(handle), sqlight.int(time_us)],
  )
}

/// An account signed in here with this handle. Kept apart from the log
/// (`signin_handles`), and put back by `restore_handles` after a replay.
pub fn saw_handle(
  conn: Connection,
  did did: String,
  handle handle: String,
  time_us time_us: Int,
) -> Result(Nil, sqlight.Error) {
  use _ <- result.try(
    exec(
      conn,
      "insert into signin_handles (did, handle, time_us) values (?, ?, ?)
     on conflict (did) do update set handle = excluded.handle,
       time_us = excluded.time_us",
      [sqlight.text(did), sqlight.text(handle), sqlight.int(time_us)],
    ),
  )
  set_handle(conn, did:, handle:, time_us:)
}

/// Empty every table built from the log, before a replay.
pub fn clear(conn: Connection) -> Result(Nil, sqlight.Error) {
  use _ <- result.try(
    list.try_each(tables, fn(table) { exec(conn, "delete from " <> table, []) }),
  )
  touch(conn)
}

/// After a replay: the handles seen at sign-in, each still losing to a
/// newer identity event.
pub fn restore_handles(conn: Connection) -> Result(Nil, sqlight.Error) {
  use seen <- result.try(
    sqlight.query(
      "select did, handle, time_us from signin_handles",
      on: conn,
      with: [],
      expecting: {
        use did <- decode.field(0, decode.string)
        use handle <- decode.field(1, decode.string)
        use time_us <- decode.field(2, decode.int)
        decode.success(#(did, handle, time_us))
      },
    ),
  )
  list.try_each(seen, fn(row) {
    set_handle(conn, did: row.0, handle: row.1, time_us: row.2)
  })
}

// --- reading ---------------------------------------------------------------------

/// A member: an active account with a valid profile.
pub type Member {
  Member(did: String, handle: Option(String), profile: teaming.Profile)
}

/// "I'm going for this": a looking-for post, with who posted it.
pub type Post {
  Post(
    uri: String,
    did: String,
    handle: Option(String),
    /// The poster's business name, when they have a profile.
    name: Option(String),
    post: teaming.LookingFor,
  )
}

// An account with no row has sent no account event: it is active.
const active_only = " coalesce(a.active, 1) = 1 "

/// Every member, by name.
pub fn members(conn: Connection) -> List(Member) {
  sqlight.query("select p.did, a.handle, p.json from net_profiles p
     left join net_accounts a on a.did = p.did
     where" <> active_only <> "order by p.name collate nocase, p.did", on: conn, with: [], expecting: member_row())
  |> result.unwrap([])
  |> option.values
}

pub fn member(conn: Connection, did: String) -> Result(Member, Nil) {
  sqlight.query("select p.did, a.handle, p.json from net_profiles p
     left join net_accounts a on a.did = p.did
     where p.did = ? and" <> active_only, on: conn, with: [sqlight.text(did)], expecting: member_row())
  |> result.unwrap([])
  |> option.values
  |> list.first
}

/// Looking-for posts, newest first: all of them, or those for one notice.
///
/// `now`, when given, hides a post whose `expiresAt` has already passed —
/// the live "still looking" feed. Pass `None` for a full historical
/// listing (a notice's whole record of who posted, expired or not).
pub fn posts(
  conn: Connection,
  notice: Option(String),
  now: Option(String),
) -> List(Post) {
  let #(filter, values) = case notice {
    Some(id) -> #("and l.notice_id = ? ", [sqlight.text(id)])
    None -> #("", [])
  }
  let #(expiry, values) = case now {
    Some(now) -> #(
      "and (l.expires_at is null or l.expires_at > ?) ",
      list.append(values, [sqlight.text(now)]),
    )
    None -> #("", values)
  }
  sqlight.query(
    "select l.uri, l.did, a.handle, p.name, l.json from net_looking_for l
     left join net_accounts a on a.did = l.did
     left join net_profiles p on p.did = l.did
     where" <> active_only <> filter <> expiry <> "order by l.created_at desc, l.uri",
    on: conn,
    with: values,
    expecting: {
      use uri <- decode.field(0, decode.string)
      use did <- decode.field(1, decode.string)
      use handle <- decode.field(2, decode.optional(decode.string))
      use name <- decode.field(3, decode.optional(decode.string))
      use text <- decode.field(4, decode.string)
      decode.success(
        again(text, teaming.looking_for)
        |> option.map(fn(post) { Post(uri:, did:, handle:, name:, post:) }),
      )
    },
  )
  |> result.unwrap([])
  |> option.values
}

/// One looking-for post, found by its own at:// address.
pub fn post_by_uri(conn: Connection, uri: String) -> Result(Post, Nil) {
  sqlight.query(
    "select l.uri, l.did, a.handle, p.name, l.json from net_looking_for l
     left join net_accounts a on a.did = l.did
     left join net_profiles p on p.did = l.did
     where" <> active_only <> "and l.uri = ?",
    on: conn,
    with: [sqlight.text(uri)],
    expecting: {
      use uri <- decode.field(0, decode.string)
      use did <- decode.field(1, decode.string)
      use handle <- decode.field(2, decode.optional(decode.string))
      use name <- decode.field(3, decode.optional(decode.string))
      use text <- decode.field(4, decode.string)
      decode.success(
        again(text, teaming.looking_for)
        |> option.map(fn(post) { Post(uri:, did:, handle:, name:, post:) }),
      )
    },
  )
  |> result.unwrap([])
  |> option.values
  |> list.first
}

/// "I'm in": a member's `io.vindor.teaming.interest` record, with who they
/// are.
pub type Interested {
  Interested(
    did: String,
    handle: Option(String),
    /// Their business name, when they have a profile.
    name: Option(String),
    offering: String,
    note: Option(String),
  )
}

/// Every active account's interest on these posts (by at:// address), as
/// (subject, interest) pairs. A post not among `subjects` — because it is
/// gone, or simply not asked for — is left out even if someone raised a
/// hand on it before.
pub fn interests_for(
  conn: Connection,
  subjects: List(String),
) -> List(#(String, Interested)) {
  case subjects {
    [] -> []
    _ ->
      sqlight.query(
        "select i.subject, i.did, a.handle, p.name, i.json from net_interests i
         left join net_accounts a on a.did = i.did
         left join net_profiles p on p.did = i.did
         where" <> active_only <> "and i.subject in (" <> string.join(
          list.map(subjects, fn(_) { "?" }),
          ",",
        ) <> ") order by i.uri desc",
        on: conn,
        with: list.map(subjects, sqlight.text),
        expecting: {
          use subject <- decode.field(0, decode.string)
          use did <- decode.field(1, decode.string)
          use handle <- decode.field(2, decode.optional(decode.string))
          use name <- decode.field(3, decode.optional(decode.string))
          use text <- decode.field(4, decode.string)
          decode.success(
            again(text, teaming.interest)
            |> option.map(fn(i) {
              #(
                subject,
                Interested(
                  did:,
                  handle:,
                  name:,
                  offering: i.offering,
                  note: i.note,
                ),
              )
            }),
          )
        },
      )
      |> result.unwrap([])
      |> option.values
  }
}

/// One account's at:// URIs of interest records on one post. Looked up
/// before a write, so it does not ask whether the account is active.
pub fn own_interests(
  conn: Connection,
  did: String,
  subject: String,
) -> List(String) {
  sqlight.query(
    "select uri from net_interests where did = ? and subject = ?
     order by uri desc",
    on: conn,
    with: [sqlight.text(did), sqlight.text(subject)],
    expecting: decode.at([0], decode.string),
  )
  |> result.unwrap([])
}

/// The at:// addresses of the teams forming on a notice, by address.
pub fn team_uris(conn: Connection, notice: String) -> List(String) {
  sqlight.query("select t.uri from net_teams t
     left join net_accounts a on a.did = t.did
     where" <> active_only <> "and t.notice_id = ? order by t.uri", on: conn, with: [
    sqlight.text(notice),
  ], expecting: decode.at([0], decode.string))
  |> result.unwrap([])
}

/// A listed member's confirmation on one team: `Invited` until their own
/// `io.vindor.teaming.membership` record points back at the team and their
/// account is active; `Confirmed` once both hold.
pub type RosterState {
  Confirmed
  Invited
}

pub fn roster_state_to_string(state: RosterState) -> String {
  case state {
    Confirmed -> "confirmed"
    Invited -> "invited"
  }
}

/// One member the lead listed on a team, with who they are and their state.
pub type RosterMember {
  RosterMember(
    did: String,
    handle: Option(String),
    name: Option(String),
    role: String,
    state: RosterState,
  )
}

/// A team, with its lead (name, when known) and the roster: every member
/// the lead listed, each with their confirmation state.
pub type TeamRow {
  TeamRow(
    uri: String,
    did: String,
    handle: Option(String),
    name: Option(String),
    team: teaming.Team,
    members: List(RosterMember),
  )
}

/// The lead's listed roster for one team: every row of `net_team_members`
/// for it, confirmed only when a `net_memberships` row for the same team
/// and member exists and the member's account is active. A membership
/// whose did the lead didn't list, or whose team is gone, never reaches
/// this query: it only ever starts from `net_team_members`.
fn roster(conn: Connection, team_uri: String) -> List(RosterMember) {
  sqlight.query(
    "select m.did, a.handle, p.name, m.role,
       case when ms.uri is not null and coalesce(a.active, 1) = 1
         then 1 else 0 end
     from net_team_members m
     left join net_accounts a on a.did = m.did
     left join net_profiles p on p.did = m.did
     left join net_memberships ms
       on ms.team_uri = m.team_uri and ms.did = m.did
     where m.team_uri = ? order by m.did",
    on: conn,
    with: [sqlight.text(team_uri)],
    expecting: {
      use did <- decode.field(0, decode.string)
      use handle <- decode.field(1, decode.optional(decode.string))
      use name <- decode.field(2, decode.optional(decode.string))
      use role <- decode.field(3, decode.string)
      use confirmed <- decode.field(4, decode.int)
      decode.success(
        RosterMember(did:, handle:, name:, role:, state: case confirmed {
          1 -> Confirmed
          _ -> Invited
        }),
      )
    },
  )
  |> result.unwrap([])
}

fn team_row() -> decode.Decoder(
  Option(#(String, String, Option(String), Option(String), teaming.Team)),
) {
  use uri <- decode.field(0, decode.string)
  use did <- decode.field(1, decode.string)
  use handle <- decode.field(2, decode.optional(decode.string))
  use name <- decode.field(3, decode.optional(decode.string))
  use text <- decode.field(4, decode.string)
  decode.success(
    again(text, teaming.team)
    |> option.map(fn(t) { #(uri, did, handle, name, t) }),
  )
}

/// One team, by its own at:// address, with its roster.
pub fn team(conn: Connection, uri: String) -> Result(TeamRow, Nil) {
  sqlight.query("select t.uri, t.did, a.handle, p.name, t.json from net_teams t
     left join net_accounts a on a.did = t.did
     left join net_profiles p on p.did = t.did
     where" <> active_only <> "and t.uri = ?", on: conn, with: [
    sqlight.text(uri),
  ], expecting: team_row())
  |> result.unwrap([])
  |> option.values
  |> list.first
  |> result.map(fn(row) {
    let #(uri, did, handle, name, t) = row
    TeamRow(uri:, did:, handle:, name:, team: t, members: roster(conn, uri))
  })
}

/// Teams forming on a notice.
pub fn teams_for_notice(conn: Connection, notice: String) -> List(TeamRow) {
  team_uris(conn, notice)
  |> list.filter_map(fn(uri) { team(conn, uri) })
}

/// Teams this account leads, or is listed on, newest-address first.
pub fn my_teams(conn: Connection, did: String) -> List(TeamRow) {
  sqlight.query("select distinct t.uri from net_teams t
     left join net_accounts a on a.did = t.did
     left join net_team_members m on m.team_uri = t.uri
     where" <> active_only <> "and (t.did = ? or m.did = ?) order by t.uri", on: conn, with: [
    sqlight.text(did),
    sqlight.text(did),
  ], expecting: decode.at([0], decode.string))
  |> result.unwrap([])
  |> list.filter_map(fn(uri) { team(conn, uri) })
}

/// One account's at:// URIs of membership records on one team. Looked up
/// before a write, so it does not ask whether the account is active.
pub fn own_memberships(
  conn: Connection,
  did: String,
  team_uri: String,
) -> List(String) {
  sqlight.query(
    "select uri from net_memberships where did = ? and team_uri = ?
     order by uri desc",
    on: conn,
    with: [sqlight.text(did), sqlight.text(team_uri)],
    expecting: decode.at([0], decode.string),
  )
  |> result.unwrap([])
}

/// How many members have said they are going for each of these notices.
/// A notice nobody posted on is left out.
pub fn post_counts(
  conn: Connection,
  notices: List(String),
  now: String,
) -> Dict(String, Int) {
  case notices {
    [] -> dict.new()
    _ ->
      sqlight.query(
        "select l.notice_id, count(distinct l.did) from net_looking_for l
         left join net_accounts a on a.did = l.did
         where" <> active_only <> "and (l.expires_at is null or l.expires_at > ?) and l.notice_id in (" <> string.join(
          list.map(notices, fn(_) { "?" }),
          ",",
        ) <> ") group by l.notice_id",
        on: conn,
        with: [sqlight.text(now), ..list.map(notices, sqlight.text)],
        expecting: {
          use id <- decode.field(0, decode.string)
          use count <- decode.field(1, decode.int)
          decode.success(#(id, count))
        },
      )
      |> result.unwrap([])
      |> dict.from_list
  }
}

/// The handle we show for an account, if we know one.
pub fn handle(conn: Connection, did: String) -> Option(String) {
  sqlight.query(
    "select handle from net_accounts where did = ?",
    on: conn,
    with: [sqlight.text(did)],
    expecting: decode.at([0], decode.optional(decode.string)),
  )
  |> result.unwrap([])
  |> list.first
  |> result.unwrap(None)
}

/// The at:// URIs of one account's posts on one notice, newest first.
/// Looked up before a write, so it does not ask whether the account is
/// active.
pub fn own_posts(
  conn: Connection,
  did: String,
  notice: String,
) -> List(String) {
  sqlight.query(
    "select uri from net_looking_for where did = ? and notice_id = ?
     order by created_at desc, uri desc",
    on: conn,
    with: [sqlight.text(did), sqlight.text(notice)],
    expecting: decode.at([0], decode.string),
  )
  |> result.unwrap([])
}

/// How many active accounts hold a record with this intent on this entry
/// page.
pub fn follow_count(conn: Connection, subject: String, intent: String) -> Int {
  sqlight.query("select count(distinct f.did) from net_follows f
     left join net_accounts a on a.did = f.did
     where" <> active_only <> "and f.subject = ? and f.intent = ?", on: conn, with: [
    sqlight.text(subject),
    sqlight.text(intent),
  ], expecting: decode.at([0], decode.int))
  |> result.unwrap([])
  |> list.first
  |> result.unwrap(0)
}

/// The handles of the active accounts holding a "team" record on this
/// entry page: who wants to team up to bid on it, by handle. An account
/// with no known handle is left out.
pub fn team_handles(conn: Connection, subject: String) -> List(String) {
  sqlight.query("select distinct coalesce(a.handle, s.handle) as h
     from net_follows f
     left join net_accounts a on a.did = f.did
     left join signin_handles s on s.did = f.did
     where" <> active_only <> "and f.subject = ? and f.intent = 'team'
       and coalesce(a.handle, s.handle) is not null
     order by h", on: conn, with: [sqlight.text(subject)], expecting: decode.at(
    [0],
    decode.string,
  ))
  |> result.unwrap([])
}

/// One account's follow records on one entry page, as (at:// URI, intent).
/// Looked up before a write, so it does not ask whether the account is
/// active.
pub fn own_follows(
  conn: Connection,
  did: String,
  subject: String,
) -> List(#(String, String)) {
  sqlight.query(
    "select uri, intent from net_follows where did = ? and subject = ?
     order by uri",
    on: conn,
    with: [sqlight.text(did), sqlight.text(subject)],
    expecting: {
      use uri <- decode.field(0, decode.string)
      use intent <- decode.field(1, decode.string)
      decode.success(#(uri, intent))
    },
  )
  |> result.unwrap([])
}

/// Interest in the member's own posts, team invitations, and
/// confirmations, as `io.vindor.teaming.listNotifications` sends them.
/// `reason` is "interest", "teamInvite" or "membershipConfirmed"; `uri` is
/// the subject at-uri; `author` is who raised it. `active_only` applies to
/// the author.
pub type Notification {
  Notification(reason: String, uri: String, author: String, time_us: Int)
}

/// Every notification for one account, newest first.
///
/// - **interest**: someone else raised a hand (`net_interests`) on one of
///   this account's `net_looking_for` posts.
/// - **teamInvite**: a team (`net_teams`) lists this account
///   (`net_team_members`) with no confirming `net_memberships` row yet.
/// - **membershipConfirmed**: a `net_memberships` record exists for a team
///   this account leads.
pub fn notifications_for(
  conn: Connection,
  did: String,
  limit: Int,
) -> List(Notification) {
  sqlight.query("select reason, uri, author, time_us from (
       select 'interest' as reason, i.subject as uri, i.did as author,
         r.time_us as time_us, r.rowid as seen
       from net_interests i
       join net_looking_for l on l.uri = i.subject
       join records r on r.uri = i.uri
       left join net_accounts a on a.did = i.did
       where l.did = ? and i.did != ? and" <> active_only <> "
       union all
       select 'teamInvite' as reason, m.team_uri as uri, t.did as author,
         r.time_us as time_us, r.rowid as seen
       from net_team_members m
       join net_teams t on t.uri = m.team_uri
       join records r on r.uri = t.uri
       left join net_memberships ms
         on ms.team_uri = m.team_uri and ms.did = m.did
       left join net_accounts a on a.did = t.did
       where m.did = ? and ms.uri is null and" <> active_only <> "
       union all
       select 'membershipConfirmed' as reason, ms.team_uri as uri,
         ms.did as author, r.time_us as time_us, r.rowid as seen
       from net_memberships ms
       join net_teams t on t.uri = ms.team_uri
       join net_team_members m
         on m.team_uri = ms.team_uri and m.did = ms.did
       join records r on r.uri = ms.uri
       left join net_accounts a on a.did = ms.did
       where t.did = ? and" <> active_only <> "
     )
     -- `time_us` is 0 for a record this server just wrote itself, until
     -- Jetstream's own event for it arrives and fills in the real time
     -- (`log.wrote`'s doc); `seen` (the row's place in `records`, which
     -- only grows) orders those sensibly meanwhile.
     order by time_us desc, seen desc limit ?", on: conn, with: [
    sqlight.text(did),
    sqlight.text(did),
    sqlight.text(did),
    sqlight.text(did),
    sqlight.int(limit),
  ], expecting: {
    use reason <- decode.field(0, decode.string)
    use uri <- decode.field(1, decode.string)
    use author <- decode.field(2, decode.string)
    use time_us <- decode.field(3, decode.int)
    decode.success(Notification(reason:, uri:, author:, time_us:))
  })
  |> result.unwrap([])
}

// --- the build wall --------------------------------------------------------------

/// Someone building a project: handle, when known.
pub type Builder {
  Builder(did: String, handle: Option(String))
}

pub type BuildLink {
  BuildLink(
    did: String,
    handle: Option(String),
    url: String,
    title: Option(String),
    kind: String,
    created_at: String,
  )
}

pub type BuildUpdate {
  BuildUpdate(
    did: String,
    handle: Option(String),
    subject: String,
    text: String,
    created_at: String,
  )
}

/// Active accounts following this project page with `intent` "build",
/// i.e. who is building it, by did.
pub fn build_joins(conn: Connection, subject: String) -> List(Builder) {
  sqlight.query("select distinct f.did, coalesce(a.handle, s.handle)
     from net_follows f
     left join net_accounts a on a.did = f.did
     left join signin_handles s on s.did = f.did
     where" <> active_only <> "and f.subject = ? and f.intent = ? order by f.did", on: conn, with: [
    sqlight.text(subject),
    sqlight.text(build.follow_intent),
  ], expecting: {
    use did <- decode.field(0, decode.string)
    use handle <- decode.field(1, decode.optional(decode.string))
    decode.success(Builder(did:, handle:))
  })
  |> result.unwrap([])
}

/// One account's "build" follow records on one project page, as at://
/// URIs. Looked up before a write, so it does not ask whether the account
/// is active.
pub fn own_build_joins(
  conn: Connection,
  did: String,
  subject: String,
) -> List(String) {
  own_follows(conn, did, subject)
  |> list.filter(fn(follow) { follow.1 == build.follow_intent })
  |> list.map(fn(follow) { follow.0 })
}

/// Links posted on this project page by active accounts, newest first.
pub fn build_links(conn: Connection, subject: String) -> List(BuildLink) {
  sqlight.query(
    "select l.did, coalesce(a.handle, s.handle), l.url, l.title, l.kind,
       l.created_at
     from net_build_links l
     left join net_accounts a on a.did = l.did
     left join signin_handles s on s.did = l.did
     where" <> active_only <> "and l.subject = ?
     order by l.created_at desc, l.uri desc",
    on: conn,
    with: [
      sqlight.text(subject),
    ],
    expecting: {
      use did <- decode.field(0, decode.string)
      use handle <- decode.field(1, decode.optional(decode.string))
      use url <- decode.field(2, decode.string)
      use title <- decode.field(3, decode.optional(decode.string))
      use kind <- decode.field(4, decode.string)
      use created_at <- decode.field(5, decode.string)
      decode.success(BuildLink(did:, handle:, url:, title:, kind:, created_at:))
    },
  )
  |> result.unwrap([])
}

/// Updates by active accounts, newest first: on one project page, or
/// across the wall when `subject` is `None`.
pub fn build_updates(
  conn: Connection,
  subject: Option(String),
  limit: Int,
) -> List(BuildUpdate) {
  let #(filter, args) = case subject {
    Some(s) -> #("and u.subject = ?", [sqlight.text(s)])
    None -> #("", [])
  }
  sqlight.query("select u.did, coalesce(a.handle, s.handle), u.subject, u.text,
       u.created_at
     from net_build_updates u
     left join net_accounts a on a.did = u.did
     left join signin_handles s on s.did = u.did
     where" <> active_only <> filter <> "
     order by u.created_at desc, u.uri desc limit ?", on: conn, with: list.append(
    args,
    [sqlight.int(limit)],
  ), expecting: {
    use did <- decode.field(0, decode.string)
    use handle <- decode.field(1, decode.optional(decode.string))
    use subject <- decode.field(2, decode.string)
    use text <- decode.field(3, decode.string)
    use created_at <- decode.field(4, decode.string)
    decode.success(BuildUpdate(did:, handle:, subject:, text:, created_at:))
  })
  |> result.unwrap([])
}

/// For each project page: builders, links, updates, by active accounts.
pub fn build_counts(conn: Connection, subject: String) -> #(Int, Int, Int) {
  let count = fn(sql, values) {
    sqlight.query(
      sql,
      on: conn,
      with: values,
      expecting: decode.at([0], decode.int),
    )
    |> result.unwrap([])
    |> list.first
    |> result.unwrap(0)
  }
  #(count("select count(distinct f.did) from net_follows f
       left join net_accounts a on a.did = f.did
       where" <> active_only <> "and f.subject = ? and f.intent = ?", [
    sqlight.text(subject),
    sqlight.text(build.follow_intent),
  ]), count("select count(*) from net_build_links l
       left join net_accounts a on a.did = l.did
       where" <> active_only <> "and l.subject = ?", [sqlight.text(subject)]), count(
    "select count(*) from net_build_updates u
       left join net_accounts a on a.did = u.did
       where" <> active_only <> "and u.subject = ?",
    [sqlight.text(subject)],
  ))
}

/// How many valid rows each table holds, for `make replay` and the tests.
pub fn counts(conn: Connection) -> List(#(String, Int)) {
  list.map(tables, fn(table) {
    let n =
      sqlight.query(
        "select count(*) from " <> table,
        on: conn,
        with: [],
        expecting: decode.at([0], decode.int),
      )
      |> result.replace_error(Nil)
      |> result.try(list.first)
      |> result.unwrap(0)
    #(table, n)
  })
}

/// Every row of every table here, as text, in a fixed order: two databases
/// hold the same board when these are equal.
pub fn dump(conn: Connection) -> List(String) {
  list.flat_map(tables, fn(table) {
    sqlight.query("select json_group_array(json_array(" <> columns(table) <> "))
       from (select * from " <> table <> " order by 1, 2)", on: conn, with: [], expecting: decode.at(
      [0],
      decode.string,
    ))
    |> result.unwrap([])
    |> list.map(fn(rows) { table <> " " <> rows })
  })
}

fn columns(table: String) -> String {
  case table {
    "net_accounts" -> "did, handle, handle_time_us, active, active_time_us"
    "net_profiles" -> "did, uri, cid, name, json"
    "net_looking_for" ->
      "uri, did, cid, notice_id, expires_at, created_at, json"
    "net_interests" -> "uri, did, cid, subject, json"
    "net_teams" -> "uri, did, cid, notice_id, status, json"
    "net_team_members" -> "team_uri, did, role"
    "net_follows" -> "uri, did, cid, subject, intent"
    _ -> "uri, did, cid, team_uri"
  }
}

fn member_row() -> decode.Decoder(Option(Member)) {
  use did <- decode.field(0, decode.string)
  use handle <- decode.field(1, decode.optional(decode.string))
  use text <- decode.field(2, decode.string)
  decode.success(
    again(text, teaming.profile)
    |> option.map(fn(profile) { Member(did:, handle:, profile:) }),
  )
}

/// Check stored JSON once more on the way out. It was checked on the way
/// in, so this only fails if the check has been tightened since; then the
/// row is left out until the next replay drops it.
fn again(text: String, check: fn(Dynamic) -> Result(a, Nil)) -> Option(a) {
  json.parse(text, decode.dynamic)
  |> result.replace_error(Nil)
  |> result.try(check)
  |> option.from_result
}

fn notice_id(notice: Option(teaming.NoticeRef)) -> Option(String) {
  option.map(notice, fn(n) { n.notice_id })
}

fn exec(
  conn: Connection,
  sql: String,
  values: List(sqlight.Value),
) -> Result(Nil, sqlight.Error) {
  sqlight.query(sql, on: conn, with: values, expecting: decode.success(Nil))
  |> result.replace(Nil)
}
