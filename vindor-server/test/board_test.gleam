//// The teaming board: valid records become rows, invalid ones do not, a
//// deactivated account is hidden, a handle change shows, and a replay
//// rebuilds the same board. See docs/prd/members.md, step 2.

import gleam/json.{type Json}
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import sqlight
import vindor/atproto/account
import vindor/atproto/board
import vindor/atproto/log
import vindor/db
import vindor_core/atproto/jetstream
import vindor_core/atproto/teaming
import wisp/simulate

const alice = "did:plc:alice"

const bob = "did:plc:bob"

const carol = "did:plc:carol"

// --- events as Jetstream sends them ----------------------------------------------

fn commit(
  did: String,
  time_us: Int,
  op: String,
  collection: String,
  rkey: String,
  record: option.Option(Json),
) -> String {
  let body = [
    #("rev", json.string("3l")),
    #("operation", json.string(op)),
    #("collection", json.string(collection)),
    #("rkey", json.string(rkey)),
    #("cid", json.string("bafy" <> string.inspect(time_us))),
  ]
  let body = case record {
    Some(r) -> list.append(body, [#("record", r)])
    None -> body
  }
  json.to_string(
    json.object([
      #("did", json.string(did)),
      #("time_us", json.int(time_us)),
      #("kind", json.string("commit")),
      #("commit", json.object(body)),
    ]),
  )
}

fn account_event(did: String, time_us: Int, active: Bool) -> String {
  json.to_string(
    json.object([
      #("did", json.string(did)),
      #("time_us", json.int(time_us)),
      #("kind", json.string("account")),
      #(
        "account",
        json.object([
          #("active", json.bool(active)),
          #("did", json.string(did)),
        ]),
      ),
    ]),
  )
}

fn identity_event(did: String, time_us: Int, handle: String) -> String {
  json.to_string(
    json.object([
      #("did", json.string(did)),
      #("time_us", json.int(time_us)),
      #("kind", json.string("identity")),
      #(
        "identity",
        json.object([
          #("did", json.string(did)),
          #("handle", json.string(handle)),
        ]),
      ),
    ]),
  )
}

const when = "2026-12-11T12:00:00Z"

fn profile(name: String) -> Json {
  json.object([
    #("$type", json.string(teaming.nsid_profile)),
    #("name", json.string(name)),
    #("naics", json.array(["541512"], json.string)),
    #("states", json.array(["TX"], json.string)),
    #("createdAt", json.string(when)),
  ])
}

fn looking_for(notice: String, summary: String) -> Json {
  json.object([
    #("$type", json.string(teaming.nsid_looking_for)),
    #("offering", json.string("sub")),
    #("seeking", json.string("prime")),
    #("notice", json.object([#("noticeId", json.string(notice))])),
    #("summary", json.string(summary)),
    #("createdAt", json.string(when)),
  ])
}

fn interest(subject: String, offering: String) -> Json {
  json.object([
    #("$type", json.string(teaming.nsid_interest)),
    #("subject", json.string(subject)),
    #("offering", json.string(offering)),
    #("createdAt", json.string(when)),
  ])
}

fn team_json(
  name: String,
  notice: String,
  members: List(#(String, String)),
  status: String,
) -> Json {
  json.object([
    #("$type", json.string(teaming.nsid_team)),
    #("name", json.string(name)),
    #("notice", json.object([#("noticeId", json.string(notice))])),
    #(
      "members",
      json.preprocessed_array(
        list.map(members, fn(m) {
          json.object([
            #("did", json.string(m.0)),
            #("role", json.string(m.1)),
          ])
        }),
      ),
    ),
    #("status", json.string(status)),
    #("createdAt", json.string(when)),
  ])
}

fn membership_json(team_uri: String) -> Json {
  json.object([
    #("$type", json.string(teaming.nsid_membership)),
    #("team", json.string(team_uri)),
    #("createdAt", json.string(when)),
  ])
}

fn profile_commit(did: String, time_us: Int, name: String) -> String {
  commit(
    did,
    time_us,
    "create",
    teaming.nsid_profile,
    "self",
    Some(profile(name)),
  )
}

fn fresh_db() -> sqlight.Connection {
  let assert Ok(conn) = sqlight.open(":memory:")
  let assert Ok(Nil) = db.migrate(conn)
  conn
}

fn append(conn: sqlight.Connection, raw: String) -> Nil {
  let assert Ok(event) = jetstream.parse(raw)
  let assert Ok(_) = log.append(conn, event, raw)
  Nil
}

fn names(conn: sqlight.Connection) -> List(String) {
  list.map(board.members(conn), fn(m) { m.profile.name })
}

// --- records become rows ----------------------------------------------------------

pub fn a_valid_profile_makes_a_member_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  let assert [member] = board.members(conn)
  assert member.did == alice
  assert member.handle == None
  assert member.profile.name == "Alice Cabling LLC"
  assert member.profile.naics == ["541512"]
  let assert Ok(same) = board.member(conn, alice)
  assert same == member
  assert board.member(conn, bob) == Error(Nil)
}

pub fn an_invalid_record_is_kept_but_makes_no_row_test() {
  let conn = fresh_db()
  // No name: not a profile we accept.
  let bad =
    json.object([
      #("$type", json.string(teaming.nsid_profile)),
      #("createdAt", json.string(when)),
    ])
  append(
    conn,
    commit(alice, 100, "create", teaming.nsid_profile, "self", Some(bad)),
  )
  // A valid profile under the wrong key: the lexicon says `self`.
  append(
    conn,
    commit(
      bob,
      101,
      "create",
      teaming.nsid_profile,
      "another",
      Some(profile("Bob Wireless Inc")),
    ),
  )
  assert board.members(conn) == []
  // Both are still in the document store, as they came.
  assert list.length(log.records(conn, teaming.nsid_profile)) == 2
}

pub fn an_update_that_breaks_a_record_removes_its_row_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  assert names(conn) == ["Alice Cabling LLC"]
  let broken = json.object([#("name", json.int(7))])
  append(
    conn,
    commit(alice, 200, "update", teaming.nsid_profile, "self", Some(broken)),
  )
  assert names(conn) == []
  // And a later good one brings it back.
  append(conn, profile_commit(alice, 300, "Alice Cabling & Fiber"))
  assert names(conn) == ["Alice Cabling & Fiber"]
}

pub fn an_older_version_arriving_late_changes_nothing_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 300, "The newer name"))
  append(conn, profile_commit(alice, 200, "The older name"))
  assert names(conn) == ["The newer name"]
}

pub fn a_deleted_record_is_gone_from_the_board_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  append(
    conn,
    commit(
      alice,
      110,
      "create",
      teaming.nsid_looking_for,
      "3kpost",
      Some(looking_for("NOTICE1", "Fiber crew, bonded")),
    ),
  )
  assert list.length(board.posts(conn, None, Some("2030-01-01T00:00:00Z"))) == 1
  append(
    conn,
    commit(alice, 120, "delete", teaming.nsid_looking_for, "3kpost", None),
  )
  assert board.posts(conn, None, Some("2030-01-01T00:00:00Z")) == []
  append(conn, commit(alice, 130, "delete", teaming.nsid_profile, "self", None))
  assert board.members(conn) == []
}

pub fn a_follow_of_an_entry_is_counted_until_it_is_deleted_test() {
  let conn = fresh_db()
  let page = "https://alternatives.example.org/example-co/"
  let follow = fn(subject) {
    json.object([
      #("$type", json.string(teaming.nsid_follow)),
      #("subject", json.string(subject)),
      #("intent", json.string("follow")),
      #("createdAt", json.string(when)),
    ])
  }
  append(
    conn,
    commit(alice, 100, "create", teaming.nsid_follow, "3kf", Some(follow(page))),
  )
  // Not a web page: kept in the log, but no row.
  append(
    conn,
    commit(
      bob,
      110,
      "create",
      teaming.nsid_follow,
      "3kg",
      Some(follow("at://did:plc:alice/io.vindor.teaming.lookingFor/3k")),
    ),
  )
  assert board.follow_count(conn, page, "follow") == 1
  assert board.own_follows(conn, alice, page)
    == [#("at://" <> alice <> "/" <> teaming.nsid_follow <> "/3kf", "follow")]
  assert board.own_follows(conn, bob, page) == []
  append(conn, commit(alice, 120, "delete", teaming.nsid_follow, "3kf", None))
  assert board.follow_count(conn, page, "follow") == 0
  assert board.own_follows(conn, alice, page) == []
}

pub fn team_handles_lists_who_offers_to_team_up_and_not_who_follows_test() {
  let conn = fresh_db()
  let page = "https://alternatives.example.org/example-co/"
  let record = fn(intent) {
    json.object([
      #("$type", json.string(teaming.nsid_follow)),
      #("subject", json.string(page)),
      #("intent", json.string(intent)),
      #("createdAt", json.string(when)),
    ])
  }
  append(conn, identity_event(alice, 90, "alice.example"))
  append(
    conn,
    commit(
      alice,
      100,
      "create",
      teaming.nsid_follow,
      "3kt",
      Some(record("team")),
    ),
  )
  append(
    conn,
    commit(
      alice,
      101,
      "create",
      teaming.nsid_follow,
      "3kf",
      Some(record("follow")),
    ),
  )
  // Bob only follows: not a teammate.
  let assert Ok(Nil) =
    board.saw_handle(conn, did: bob, handle: "bob.example", time_us: 95)
  append(
    conn,
    commit(
      bob,
      110,
      "create",
      teaming.nsid_follow,
      "3kg",
      Some(record("follow")),
    ),
  )
  assert board.team_handles(conn, page) == ["alice.example"]
  assert board.team_handles(conn, "https://elsewhere.example/") == []
  append(conn, commit(alice, 120, "delete", teaming.nsid_follow, "3kt", None))
  assert board.team_handles(conn, page) == []
}

// --- posts ---------------------------------------------------------------------------

pub fn posts_are_found_by_notice_with_who_posted_them_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  append(conn, identity_event(alice, 105, "alice.example"))
  append(
    conn,
    commit(
      alice,
      110,
      "create",
      teaming.nsid_looking_for,
      "3ka",
      Some(looking_for("NOTICE1", "Fiber crew, bonded")),
    ),
  )
  // Bob has no profile: his post still counts, without a business name.
  append(
    conn,
    commit(
      bob,
      120,
      "create",
      teaming.nsid_looking_for,
      "3kb",
      Some(looking_for("NOTICE2", "Network design")),
    ),
  )
  let assert [post] =
    board.posts(conn, Some("NOTICE1"), Some("2030-01-01T00:00:00Z"))
  assert post.did == alice
  assert post.handle == Some("alice.example")
  assert post.name == Some("Alice Cabling LLC")
  assert post.post.summary == "Fiber crew, bonded"
  let assert [other] =
    board.posts(conn, Some("NOTICE2"), Some("2030-01-01T00:00:00Z"))
  assert other.name == None
  assert list.length(board.posts(conn, None, Some("2030-01-01T00:00:00Z"))) == 2
  assert board.posts(conn, Some("NOTICE3"), Some("2030-01-01T00:00:00Z")) == []
}

pub fn an_expired_looking_for_post_is_not_returned_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  append(conn, profile_commit(bob, 101, "Bob Wireless Inc"))
  // A post that expired in the past
  let expired_looking_for =
    json.object([
      #("$type", json.string(teaming.nsid_looking_for)),
      #("offering", json.string("sub")),
      #("seeking", json.string("prime")),
      #("notice", json.object([#("noticeId", json.string("NOTICE1"))])),
      #("summary", json.string("Expired crew")),
      #("expiresAt", json.string("2000-01-01T23:59:59Z")),
      #("createdAt", json.string(when)),
    ])
  append(
    conn,
    commit(
      alice,
      110,
      "create",
      teaming.nsid_looking_for,
      "3kexpired",
      Some(expired_looking_for),
    ),
  )
  // A post with no expiry
  append(
    conn,
    commit(
      bob,
      120,
      "create",
      teaming.nsid_looking_for,
      "3kno_expiry",
      Some(looking_for("NOTICE1", "Permanent crew")),
    ),
  )
  // A post that expires in the future
  let future_looking_for =
    json.object([
      #("$type", json.string(teaming.nsid_looking_for)),
      #("offering", json.string("sub")),
      #("seeking", json.string("prime")),
      #("notice", json.object([#("noticeId", json.string("NOTICE1"))])),
      #("summary", json.string("Future crew")),
      #("expiresAt", json.string("2099-12-31T23:59:59Z")),
      #("createdAt", json.string(when)),
    ])
  append(
    conn,
    commit(
      alice,
      130,
      "create",
      teaming.nsid_looking_for,
      "3kfuture",
      Some(future_looking_for),
    ),
  )
  let posts = board.posts(conn, Some("NOTICE1"), Some("2026-12-27T00:00:00Z"))
  assert list.length(posts) == 2
  let summaries =
    list.map(posts, fn(p) { p.post.summary })
    |> list.sort(string.compare)
  assert summaries == ["Future crew", "Permanent crew"]
}

// --- interests -------------------------------------------------------------------------

pub fn an_interest_shows_for_its_post_and_withdrawing_removes_it_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  append(
    conn,
    commit(
      alice,
      110,
      "create",
      teaming.nsid_looking_for,
      "3ka",
      Some(looking_for("NOTICE1", "Fiber crew, bonded")),
    ),
  )
  let post_uri = "at://" <> alice <> "/" <> teaming.nsid_looking_for <> "/3ka"
  append(conn, identity_event(bob, 115, "bob.example"))
  append(
    conn,
    commit(
      bob,
      120,
      "create",
      teaming.nsid_interest,
      "3ki",
      Some(interest(post_uri, "prime")),
    ),
  )
  assert board.interests_for(conn, [post_uri])
    == [
      #(
        post_uri,
        board.Interested(
          did: bob,
          handle: Some("bob.example"),
          name: None,
          offering: "prime",
          note: None,
        ),
      ),
    ]
  assert board.own_interests(conn, bob, post_uri)
    == ["at://" <> bob <> "/" <> teaming.nsid_interest <> "/3ki"]
  append(conn, commit(bob, 130, "delete", teaming.nsid_interest, "3ki", None))
  assert board.interests_for(conn, [post_uri]) == []
  assert board.own_interests(conn, bob, post_uri) == []
}

pub fn an_interest_on_a_deleted_post_is_not_returned_test() {
  let conn = fresh_db()
  append(
    conn,
    commit(
      alice,
      100,
      "create",
      teaming.nsid_looking_for,
      "3ka",
      Some(looking_for("NOTICE1", "Fiber crew")),
    ),
  )
  let post_uri = "at://" <> alice <> "/" <> teaming.nsid_looking_for <> "/3ka"
  append(
    conn,
    commit(
      bob,
      110,
      "create",
      teaming.nsid_interest,
      "3ki",
      Some(interest(post_uri, "sub")),
    ),
  )
  assert board.interests_for(conn, [post_uri]) != []
  append(
    conn,
    commit(alice, 120, "delete", teaming.nsid_looking_for, "3ka", None),
  )
  // The post is gone, but its own interest row is not: only a reader
  // asking about posts still on the board leaves it out.
  assert board.interests_for(conn, [post_uri]) != []
  let live = list.map(board.posts(conn, None, None), fn(p) { p.uri })
  assert board.interests_for(conn, live) == []
}

pub fn an_inactive_members_interest_is_hidden_test() {
  let conn = fresh_db()
  append(
    conn,
    commit(
      alice,
      100,
      "create",
      teaming.nsid_looking_for,
      "3ka",
      Some(looking_for("NOTICE1", "Fiber crew")),
    ),
  )
  let post_uri = "at://" <> alice <> "/" <> teaming.nsid_looking_for <> "/3ka"
  append(
    conn,
    commit(
      bob,
      110,
      "create",
      teaming.nsid_interest,
      "3ki",
      Some(interest(post_uri, "sub")),
    ),
  )
  assert board.interests_for(conn, [post_uri]) != []
  append(conn, account_event(bob, 120, False))
  assert board.interests_for(conn, [post_uri]) == []
}

// --- teams ---------------------------------------------------------------------------

pub fn a_confirmed_members_state_shows_and_an_unlisted_membership_is_ignored_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  append(conn, identity_event(bob, 101, "bob.example"))
  append(
    conn,
    commit(
      alice,
      110,
      "create",
      teaming.nsid_team,
      "3kteam",
      Some(team_json(
        "Fiber for Fort Hood",
        "NOTICE1",
        [#(bob, "sub")],
        "forming",
      )),
    ),
  )
  let team_uri = "at://" <> alice <> "/" <> teaming.nsid_team <> "/3kteam"
  let assert Ok(row) = board.team(conn, team_uri)
  assert list.map(row.members, fn(m) { #(m.did, m.state) })
    == [#(bob, board.Invited)]

  append(
    conn,
    commit(
      bob,
      120,
      "create",
      teaming.nsid_membership,
      "3km",
      Some(membership_json(team_uri)),
    ),
  )
  let assert Ok(row) = board.team(conn, team_uri)
  assert list.map(row.members, fn(m) { #(m.did, m.state) })
    == [#(bob, board.Confirmed)]

  // Carol's own membership points at the same team, but the lead never
  // listed her: ignored, not shown as a third member.
  append(
    conn,
    commit(
      carol,
      125,
      "create",
      teaming.nsid_membership,
      "3kc",
      Some(membership_json(team_uri)),
    ),
  )
  let assert Ok(row) = board.team(conn, team_uri)
  assert list.map(row.members, fn(m) { m.did }) == [bob]
}

pub fn leaving_a_team_goes_back_to_invited_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  append(
    conn,
    commit(
      alice,
      110,
      "create",
      teaming.nsid_team,
      "3kteam",
      Some(team_json("Fiber crew", "NOTICE1", [#(bob, "sub")], "forming")),
    ),
  )
  let team_uri = "at://" <> alice <> "/" <> teaming.nsid_team <> "/3kteam"
  append(
    conn,
    commit(
      bob,
      120,
      "create",
      teaming.nsid_membership,
      "3km",
      Some(membership_json(team_uri)),
    ),
  )
  let assert Ok(row) = board.team(conn, team_uri)
  assert list.map(row.members, fn(m) { m.state }) == [board.Confirmed]
  append(conn, commit(bob, 130, "delete", teaming.nsid_membership, "3km", None))
  let assert Ok(row) = board.team(conn, team_uri)
  assert list.map(row.members, fn(m) { m.state }) == [board.Invited]
}

pub fn a_deleted_teams_memberships_are_orphaned_and_ignored_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  append(
    conn,
    commit(
      alice,
      110,
      "create",
      teaming.nsid_team,
      "3kteam",
      Some(team_json("Fiber crew", "NOTICE1", [#(bob, "sub")], "forming")),
    ),
  )
  let team_uri = "at://" <> alice <> "/" <> teaming.nsid_team <> "/3kteam"
  append(
    conn,
    commit(
      bob,
      120,
      "create",
      teaming.nsid_membership,
      "3km",
      Some(membership_json(team_uri)),
    ),
  )
  append(conn, commit(alice, 130, "delete", teaming.nsid_team, "3kteam", None))
  assert board.team(conn, team_uri) == Error(Nil)
  // The membership row itself is untouched by the team's deletion: it is
  // only ever read starting from the team it names, so it is orphaned, not
  // removed.
  assert board.own_memberships(conn, bob, team_uri)
    == ["at://" <> bob <> "/" <> teaming.nsid_membership <> "/3km"]
  assert board.teams_for_notice(conn, "NOTICE1") == []
}

pub fn an_inactive_members_confirmation_is_not_counted_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  append(
    conn,
    commit(
      alice,
      110,
      "create",
      teaming.nsid_team,
      "3kteam",
      Some(team_json("Fiber crew", "NOTICE1", [#(bob, "sub")], "forming")),
    ),
  )
  let team_uri = "at://" <> alice <> "/" <> teaming.nsid_team <> "/3kteam"
  append(
    conn,
    commit(
      bob,
      120,
      "create",
      teaming.nsid_membership,
      "3km",
      Some(membership_json(team_uri)),
    ),
  )
  let assert Ok(row) = board.team(conn, team_uri)
  assert list.map(row.members, fn(m) { m.state }) == [board.Confirmed]
  append(conn, account_event(bob, 130, False))
  let assert Ok(row) = board.team(conn, team_uri)
  assert list.map(row.members, fn(m) { m.state }) == [board.Invited]
}

pub fn teams_for_notice_and_my_teams_list_them_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  append(
    conn,
    commit(
      alice,
      110,
      "create",
      teaming.nsid_team,
      "3kteam",
      Some(team_json("Fiber crew", "NOTICE1", [#(bob, "sub")], "forming")),
    ),
  )
  let team_uri = "at://" <> alice <> "/" <> teaming.nsid_team <> "/3kteam"
  assert list.map(board.teams_for_notice(conn, "NOTICE1"), fn(t) { t.uri })
    == [team_uri]
  assert board.teams_for_notice(conn, "OTHER") == []
  assert list.map(board.my_teams(conn, alice), fn(t) { t.uri }) == [team_uri]
  assert list.map(board.my_teams(conn, bob), fn(t) { t.uri }) == [team_uri]
  assert board.my_teams(conn, carol) == []
}

// --- accounts ------------------------------------------------------------------------

pub fn a_deactivated_account_is_hidden_until_it_comes_back_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  append(conn, profile_commit(bob, 101, "Bob Wireless Inc"))
  append(
    conn,
    commit(
      alice,
      110,
      "create",
      teaming.nsid_looking_for,
      "3ka",
      Some(looking_for("NOTICE1", "Fiber crew, bonded")),
    ),
  )
  append(conn, account_event(alice, 200, False))
  assert names(conn) == ["Bob Wireless Inc"]
  assert board.posts(conn, None, Some("2030-01-01T00:00:00Z")) == []
  assert board.member(conn, alice) == Error(Nil)
  // Nothing was deleted: the account coming back shows it all again.
  append(conn, account_event(alice, 300, True))
  assert names(conn) == ["Alice Cabling LLC", "Bob Wireless Inc"]
  assert list.length(board.posts(conn, None, Some("2030-01-01T00:00:00Z"))) == 1
  // An older "inactive" arriving late does not hide it again.
  append(conn, account_event(alice, 250, False))
  assert list.length(names(conn)) == 2
}

pub fn the_newest_handle_is_the_one_shown_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  append(conn, identity_event(alice, 200, "alice.example"))
  let assert Ok(member) = board.member(conn, alice)
  assert member.handle == Some("alice.example")
  append(conn, identity_event(alice, 300, "alice.cabling.example"))
  append(conn, identity_event(alice, 250, "an.older.example"))
  let assert Ok(member) = board.member(conn, alice)
  assert member.handle == Some("alice.cabling.example")
}

// --- replay --------------------------------------------------------------------------

pub fn replay_rebuilds_the_same_board_test() {
  let conn = fresh_db()
  let team_uri = "at://" <> alice <> "/" <> teaming.nsid_team <> "/3kteam"
  let team =
    json.object([
      #("$type", json.string(teaming.nsid_team)),
      #("name", json.string("Fiber for Fort Hood")),
      #("notice", json.object([#("noticeId", json.string("NOTICE1"))])),
      #(
        "members",
        json.preprocessed_array([
          json.object([
            #("did", json.string(bob)),
            #("role", json.string("sub")),
          ]),
        ]),
      ),
      #("status", json.string("forming")),
      #("createdAt", json.string(when)),
    ])
  let membership =
    json.object([
      #("$type", json.string(teaming.nsid_membership)),
      #("team", json.string(team_uri)),
      #("createdAt", json.string(when)),
    ])
  let interest =
    json.object([
      #("$type", json.string(teaming.nsid_interest)),
      #(
        "subject",
        json.string(
          "at://" <> alice <> "/" <> teaming.nsid_looking_for <> "/3ka",
        ),
      ),
      #("offering", json.string("prime")),
      #("createdAt", json.string(when)),
    ])
  [
    profile_commit(alice, 100, "Alice Cabling LLC"),
    profile_commit(bob, 101, "Bob Wireless Inc"),
    identity_event(alice, 102, "alice.example"),
    commit(
      alice,
      110,
      "create",
      teaming.nsid_looking_for,
      "3ka",
      Some(looking_for("NOTICE1", "Fiber crew, bonded")),
    ),
    commit(bob, 120, "create", teaming.nsid_interest, "3ki", Some(interest)),
    commit(alice, 130, "create", teaming.nsid_team, "3kteam", Some(team)),
    commit(bob, 140, "create", teaming.nsid_membership, "3km", Some(membership)),
    profile_commit(bob, 150, "Bob Wireless & Design"),
    commit(bob, 160, "delete", teaming.nsid_interest, "3ki", None),
    account_event(bob, 170, False),
    // Something that is not ours at all, and something invalid.
    commit(
      alice,
      180,
      "create",
      teaming.nsid_looking_for,
      "3kbad",
      Some(json.object([#("summary", json.string("no roles"))])),
    ),
  ]
  |> list.each(append(conn, _))
  // A handle seen at sign-in is not in the log; it must survive a replay.
  let assert Ok(Nil) =
    board.saw_handle(conn, did: bob, handle: "bob.example", time_us: 165)

  let before = board.dump(conn)
  let counts = board.counts(conn)
  assert list.key_find(counts, "net_profiles") == Ok(2)
  assert list.key_find(counts, "net_looking_for") == Ok(1)
  assert list.key_find(counts, "net_interests") == Ok(0)
  assert list.key_find(counts, "net_teams") == Ok(1)
  assert list.key_find(counts, "net_team_members") == Ok(1)
  assert list.key_find(counts, "net_memberships") == Ok(1)
  assert list.key_find(counts, "net_accounts") == Ok(2)

  let assert Ok(folded) = log.replay(conn)
  assert folded == 11
  assert board.dump(conn) == before
  // Run twice, still the same.
  let assert Ok(_) = log.replay(conn)
  assert board.dump(conn) == before
  assert names(conn) == ["Alice Cabling LLC"]
}

pub fn a_database_from_before_the_board_is_filled_on_migrate_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  // As if the board had never been built for this database.
  let assert Ok(Nil) = board.clear(conn)
  db.set_setting(conn, "board_version", "")
  assert board.members(conn) == []
  let assert Ok(Nil) = db.migrate(conn)
  assert names(conn) == ["Alice Cabling LLC"]
}

// --- notifications ---------------------------------------------------------------------

pub fn an_interest_on_my_post_is_a_notification_test() {
  let conn = fresh_db()
  append(
    conn,
    commit(
      alice,
      100,
      "create",
      teaming.nsid_looking_for,
      "3ka",
      Some(looking_for("NOTICE1", "Fiber crew")),
    ),
  )
  let post_uri = "at://" <> alice <> "/" <> teaming.nsid_looking_for <> "/3ka"
  append(
    conn,
    commit(
      bob,
      110,
      "create",
      teaming.nsid_interest,
      "3ki",
      Some(interest(post_uri, "sub")),
    ),
  )
  let assert [n] = board.notifications_for(conn, alice, 50)
  assert n.reason == "interest"
  assert n.uri == post_uri
  assert n.author == bob
  assert n.time_us == 110
  // Bob sees nothing: it's not his post.
  assert board.notifications_for(conn, bob, 50) == []
}

pub fn my_own_interest_on_my_own_post_is_not_a_notification_test() {
  let conn = fresh_db()
  append(
    conn,
    commit(
      alice,
      100,
      "create",
      teaming.nsid_looking_for,
      "3ka",
      Some(looking_for("NOTICE1", "Fiber crew")),
    ),
  )
  let post_uri = "at://" <> alice <> "/" <> teaming.nsid_looking_for <> "/3ka"
  append(
    conn,
    commit(
      alice,
      110,
      "create",
      teaming.nsid_interest,
      "3ki",
      Some(interest(post_uri, "sub")),
    ),
  )
  assert board.notifications_for(conn, alice, 50) == []
}

pub fn being_listed_on_a_team_is_a_notification_until_confirmed_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  append(
    conn,
    commit(
      alice,
      110,
      "create",
      teaming.nsid_team,
      "3kteam",
      Some(team_json("Fiber crew", "NOTICE1", [#(bob, "sub")], "forming")),
    ),
  )
  let team_uri = "at://" <> alice <> "/" <> teaming.nsid_team <> "/3kteam"
  let assert [n] = board.notifications_for(conn, bob, 50)
  assert n.reason == "teamInvite"
  assert n.uri == team_uri
  assert n.author == alice
  assert n.time_us == 110
  // Alice, the lead, has no invite of her own.
  assert board.notifications_for(conn, alice, 50) == []

  // Bob accepts: his invite becomes alice's confirmation, and his own
  // invite notification is gone.
  append(
    conn,
    commit(
      bob,
      120,
      "create",
      teaming.nsid_membership,
      "3km",
      Some(membership_json(team_uri)),
    ),
  )
  assert board.notifications_for(conn, bob, 50) == []
  let assert [n] = board.notifications_for(conn, alice, 50)
  assert n.reason == "membershipConfirmed"
  assert n.uri == team_uri
  assert n.author == bob
  assert n.time_us == 120
}

pub fn an_inactive_actors_notification_is_hidden_test() {
  let conn = fresh_db()
  append(
    conn,
    commit(
      alice,
      100,
      "create",
      teaming.nsid_looking_for,
      "3ka",
      Some(looking_for("NOTICE1", "Fiber crew")),
    ),
  )
  let post_uri = "at://" <> alice <> "/" <> teaming.nsid_looking_for <> "/3ka"
  append(
    conn,
    commit(
      bob,
      110,
      "create",
      teaming.nsid_interest,
      "3ki",
      Some(interest(post_uri, "sub")),
    ),
  )
  assert board.notifications_for(conn, alice, 50) != []
  append(conn, account_event(bob, 120, False))
  assert board.notifications_for(conn, alice, 50) == []
}

// --- the endpoint ----------------------------------------------------------------------

pub fn members_are_listed_over_http_test() {
  let conn = fresh_db()
  append(conn, profile_commit(alice, 100, "Alice Cabling LLC"))
  append(conn, identity_event(alice, 105, "alice.example"))
  let res = account.members(conn)
  assert res.status == 200
  let body = simulate.read_body(res)
  assert string.contains(body, "\"name\":\"Alice Cabling LLC\"")
  assert string.contains(body, "\"handle\":\"alice.example\"")
}
