//// `make backfill` and `make import-log`: the log is brought in line with
//// what accounts hold, and with an older log. A stand-in answers for the
//// network. See docs/prd/members.md, step 4.

import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/json.{type Json}
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import sqlight
import vindor/atproto/backfill.{type Listed, type Source, Home, Listed, Source}
import vindor/atproto/board
import vindor/atproto/log
import vindor/atproto/old_log
import vindor/db
import vindor_core/atproto/build
import vindor_core/atproto/jetstream
import vindor_core/atproto/teaming

const alice = "did:plc:alice"

const bob = "did:plc:bob"

fn fresh_db() -> sqlight.Connection {
  let assert Ok(conn) = sqlight.open(":memory:")
  let assert Ok(Nil) = db.migrate(conn)
  conn
}

fn dynamic(value: Json) -> Dynamic {
  let assert Ok(d) = json.parse(json.to_string(value), decode.dynamic)
  d
}

fn profile(rkey: String, cid: String, name: String) -> Listed {
  Listed(
    rkey:,
    cid:,
    value: dynamic(
      json.object([
        #("name", json.string(name)),
        #("naics", json.array(["238210"], json.string)),
        #("createdAt", json.string("2026-12-11T12:00:00Z")),
      ]),
    ),
  )
}

fn post(rkey: String, cid: String, summary: String) -> Listed {
  Listed(
    rkey:,
    cid:,
    value: dynamic(
      json.object([
        #("offering", json.string("sub")),
        #("seeking", json.string("prime")),
        #("notice", json.object([#("noticeId", json.string("NOTICE1"))])),
        #("summary", json.string(summary)),
        #("createdAt", json.string("2026-12-11T12:00:00Z")),
      ]),
    ),
  )
}

/// A network of accounts: each DID with its handle and what it holds, by
/// collection. An account in `down` has a server that does not answer.
fn network(
  accounts: List(#(String, String, List(#(String, List(Listed))))),
  down: List(String),
) -> Source {
  Source(
    repos: fn(collection) {
      Ok(
        list.filter_map(accounts, fn(account) {
          case list.key_find(account.2, collection) {
            Ok([_, ..]) -> Ok(account.0)
            _ -> Error(Nil)
          }
        }),
      )
    },
    home: fn(did) {
      case list.find(accounts, fn(account) { account.0 == did }) {
        Ok(account) ->
          Ok(Home(pds: "https://pds.example", handle: Some(account.1)))
        Error(Nil) -> Error("no such account")
      }
    },
    records: fn(_pds, did, collection) {
      case list.contains(down, did) {
        True -> Error("no answer")
        False ->
          list.find(accounts, fn(account) { account.0 == did })
          |> fn(found) {
            case found {
              Ok(account) ->
                Ok(list.key_find(account.2, collection) |> unwrap_list)
              Error(Nil) -> Ok([])
            }
          }
      }
    },
  )
}

fn unwrap_list(found: Result(List(a), Nil)) -> List(a) {
  case found {
    Ok(items) -> items
    Error(Nil) -> []
  }
}

fn names(conn: sqlight.Connection) -> List(String) {
  list.map(board.members(conn), fn(m) { m.profile.name })
}

fn summaries(conn: sqlight.Connection) -> List(String) {
  list.map(board.posts(conn, None, Some("2030-01-01T00:00:00Z")), fn(p) {
    p.post.summary
  })
}

pub fn members_nobody_saw_arrive_are_found_test() {
  let conn = fresh_db()
  let net =
    network(
      [
        #(alice, "alice.example", [
          #(teaming.nsid_profile, [profile("self", "c1", "Alice Cabling LLC")]),
          #(teaming.nsid_looking_for, [post("3ka", "c2", "Fiber crew")]),
        ]),
        #(bob, "bob.example", [
          #(teaming.nsid_profile, [profile("self", "c3", "Bob Wireless Inc")]),
        ]),
      ],
      [],
    )
  let done = backfill.run(conn, net, also: [], now_us: 5000)
  assert done.accounts == 2
  assert done.added == 3
  assert done.removed == 0
  assert done.problems == []
  assert names(conn) == ["Alice Cabling LLC", "Bob Wireless Inc"]
  assert summaries(conn) == ["Fiber crew"]
  let assert Ok(member) = board.member(conn, alice)
  assert member.handle == Some("alice.example")

  // It went through the log, so a replay keeps it.
  let assert Ok(_) = log.replay(conn)
  assert names(conn) == ["Alice Cabling LLC", "Bob Wireless Inc"]

  // Asked again, there is nothing to do.
  let again = backfill.run(conn, net, also: [], now_us: 6000)
  assert again.added == 0
  assert again.removed == 0
  assert again.unchanged == 3
  assert log.count_events(conn) == 5
}

pub fn a_changed_record_and_a_deleted_one_are_caught_test() {
  let conn = fresh_db()
  let before =
    network(
      [
        #(alice, "alice.example", [
          #(teaming.nsid_profile, [profile("self", "c1", "Alice Cabling LLC")]),
          #(teaming.nsid_looking_for, [post("3ka", "c2", "Fiber crew")]),
        ]),
      ],
      [],
    )
  let _ = backfill.run(conn, before, also: [], now_us: 5000)
  // While nobody was listening she renamed the business and took the post
  // down. No relay lists her for posts any more; we still know her.
  let after =
    network(
      [
        #(alice, "alice.example", [
          #(teaming.nsid_profile, [
            profile("self", "c9", "Alice Cabling & Fiber"),
          ]),
        ]),
      ],
      [],
    )
  let done = backfill.run(conn, after, also: [], now_us: 6000)
  assert done.added == 1
  assert done.removed == 1
  assert names(conn) == ["Alice Cabling & Fiber"]
  assert summaries(conn) == []
}

pub fn a_server_that_does_not_answer_deletes_nothing_test() {
  let conn = fresh_db()
  let accounts = [
    #(alice, "alice.example", [
      #(teaming.nsid_profile, [profile("self", "c1", "Alice Cabling LLC")]),
    ]),
  ]
  let _ = backfill.run(conn, network(accounts, []), also: [], now_us: 5000)
  let done =
    backfill.run(conn, network(accounts, [alice]), also: [], now_us: 6000)
  assert done.removed == 0
  assert list.length(done.problems)
    == list.length(teaming.collections) + list.length(build.collections)
  assert names(conn) == ["Alice Cabling LLC"]
}

pub fn an_account_named_by_hand_is_asked_too_test() {
  let conn = fresh_db()
  // No relay lists Bob: `repos` only knows accounts with records, and this
  // stand-in is asked about him by name.
  let net =
    Source(
      ..network(
        [
          #(bob, "bob.example", [
            #(teaming.nsid_profile, [profile("self", "c3", "Bob Wireless Inc")]),
          ]),
        ],
        [],
      ),
      repos: fn(_) { Error("the relay is down") },
    )
  let done = backfill.run(conn, net, also: [bob, "", "not a did"], now_us: 5000)
  assert done.accounts == 1
  assert names(conn) == ["Bob Wireless Inc"]
  // The relay failing is reported, once for each collection.
  assert list.length(done.problems)
    == list.length(teaming.collections) + list.length(build.collections)
}

pub fn only_the_reader_moves_the_cursor_test() {
  let conn = fresh_db()
  let net =
    network(
      [
        #(alice, "alice.example", [
          #(teaming.nsid_profile, [profile("self", "c1", "Alice Cabling LLC")]),
        ]),
      ],
      [],
    )
  let _ = backfill.run(conn, net, also: [], now_us: 9_000_000)
  // Nothing has come from Jetstream yet: start it from now, not from the
  // backfill's clock.
  assert log.cursor(conn) == None
  let raw =
    "{\"did\":\"did:plc:alice\",\"time_us\":1000,\"kind\":\"identity\","
    <> "\"identity\":{\"did\":\"did:plc:alice\",\"handle\":\"alice.example\"}}"
  let assert Ok(event) = jetstream.parse(raw)
  let assert Ok(True) = log.append(conn, event, raw)
  assert log.cursor(conn) == Some(1000)
}

// --- an older log ------------------------------------------------------------------

pub fn an_older_log_is_imported_once_test() {
  let conn = fresh_db()
  let event =
    "{\"did\":\"did:plc:alice\",\"time_us\":100,\"kind\":\"commit\",\"commit\":"
    <> "{\"operation\":\"create\",\"collection\":\"io.vindor.teaming.profile\","
    <> "\"rkey\":\"self\",\"cid\":\"c1\",\"record\":{\"name\":\"Alice Cabling LLC\","
    <> "\"createdAt\":\"2026-11-14T12:00:00Z\"}}}"
  let enveloped =
    "{\"source\":\"jetstream\",\"kind\":\"at.record\",\"id\":\"x\","
    <> "\"observed_at\":\"2026-11-14T12:00:01Z\",\"payload\":"
    <> string.replace(
      string.replace(event, "did:plc:alice", "did:plc:bob"),
      "Alice Cabling LLC",
      "Bob Wireless Inc",
    )
    <> "}"
  let file =
    string.join([event, "", enveloped, "not json at all", "{\"x\":1}"], "\n")
  let done = old_log.lines(conn, file)
  assert done == old_log.Summary(added: 2, already: 0, skipped: 2)
  assert names(conn) == ["Alice Cabling LLC", "Bob Wireless Inc"]
  // The same file again adds nothing.
  assert old_log.lines(conn, file)
    == old_log.Summary(added: 0, already: 2, skipped: 2)
  // An imported event is history: it does not say where the reader got to.
  assert log.cursor(conn) == None
}
