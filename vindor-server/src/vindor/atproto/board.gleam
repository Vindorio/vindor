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
-- Not derived from the log, so never cleared: the handle an account had
-- when it signed in here. Jetstream only says when a handle changes.
create table if not exists signin_handles (
  did text primary key, handle text not null, time_us integer not null);
"

/// Raise this when the tables or a check in `vindor_core/atproto/teaming`
/// change: `db.migrate` replays the log once for each new value.
pub const version = "2"

const tables = [
  "net_accounts", "net_profiles", "net_looking_for", "net_interests",
  "net_teams", "net_team_members", "net_memberships", "net_follows",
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

/// The at:// addresses of the teams forming on a notice, by address.
pub fn team_uris(conn: Connection, notice: String) -> List(String) {
  sqlight.query("select t.uri from net_teams t
     left join net_accounts a on a.did = t.did
     where" <> active_only <> "and t.notice_id = ? order by t.uri", on: conn, with: [
    sqlight.text(notice),
  ], expecting: decode.at([0], decode.string))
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
