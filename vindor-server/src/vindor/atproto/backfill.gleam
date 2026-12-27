//// `make backfill`: ask the network what the members' records are now.
////
//// The event log only knows what the stream reader was running to see.
//// This fills the gaps from rookery, Vindor's own account server
//// (`VINDOR_PDS_URL`), which holds the truth:
////
//// 1. It says which accounts have records of our types
////    (`com.atproto.sync.listReposByCollection`). `VINDOR_RELAY` asks
////    somewhere else instead.
//// 2. Each account's own server lists those records
////    (`com.atproto.repo.listRecords`). Members are Vindor accounts, so that
////    is rookery too: an account whose identity document names another
////    server is left alone. Both are public; nobody signs in.
////
//// A record we lack, or hold an older version of, is appended to the log
//// as a create. A record we hold that the account no longer has is appended
//// as a delete. Nothing is written past the log: the board follows from it,
//// so a replay gives the same answer. A server that cannot be reached
//// changes nothing: no answer is never read as "no records".
////
//// This is also how members of the old site come over. Their records never
//// left their own repositories.
////
//// `VINDOR_PLC_URL` says where identity documents are read, as for sign-in.

import envoy
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri
import simplifile
import sqlight.{type Connection}
import vindor/atproto/board
import vindor/atproto/identity
import vindor/atproto/log
import vindor/atproto/note
import vindor/config
import vindor/db
import vindor_core/atproto/build
import vindor_core/atproto/jetstream
import vindor_core/atproto/teaming

/// Every collection a backfill asks about: the teaming ones (which already
/// include `io.vindor.alternatives.follow`) plus the build wall's link and
/// update. "Joining" a build is a follow, already covered.
fn collections() -> List(String) {
  list.append(teaming.collections, build.collections)
}

/// One record as an account's server lists it.
pub type Listed {
  Listed(rkey: String, cid: String, value: Dynamic)
}

/// Where an account lives, and the handle it has proved is its own.
pub type Home {
  Home(pds: String, handle: Option(String))
}

/// The three questions a backfill asks, as functions, so a test can answer
/// them without a network.
pub type Source {
  Source(
    /// The accounts with records in a collection.
    repos: fn(String) -> Result(List(String), String),
    /// An account's server and handle.
    home: fn(String) -> Result(Home, String),
    /// Every record an account has in a collection: server, DID, collection.
    records: fn(String, String, String) -> Result(List(Listed), String),
  )
}

pub type Summary {
  Summary(
    accounts: Int,
    /// Records appended as new or changed.
    added: Int,
    /// Records appended as deleted.
    removed: Int,
    /// Records that were already as the account has them.
    unchanged: Int,
    /// What could not be asked, and so was left alone.
    problems: List(String),
  )
}

/// Bring the log in line with the network. `also` names accounts to ask
/// even if no relay lists them. `now_us` stamps every event of this run.
pub fn run(
  conn: Connection,
  source: Source,
  also also: List(String),
  now_us now_us: Int,
) -> Summary {
  let #(listed, problems) =
    list.fold(collections(), #([], []), fn(acc, collection) {
      case source.repos(collection) {
        Ok(dids) -> #(list.append(acc.0, dids), acc.1)
        Error(why) -> #(acc.0, [
          "accounts with " <> collection <> ": " <> why,
          ..acc.1
        ])
      }
    })
  let dids =
    list.flatten([listed, log.known_dids(conn), also])
    |> list.filter(fn(did) { string.starts_with(did, "did:") })
    |> list.unique
  list.fold(
    dids,
    Summary(
      accounts: list.length(dids),
      added: 0,
      removed: 0,
      unchanged: 0,
      problems:,
    ),
    fn(summary, did) { account(conn, source, did, now_us, summary) },
  )
  |> fn(s: Summary) { Summary(..s, problems: list.reverse(s.problems)) }
}

fn account(
  conn: Connection,
  source: Source,
  did: String,
  now_us: Int,
  summary: Summary,
) -> Summary {
  case source.home(did) {
    Error(why) ->
      Summary(..summary, problems: [did <> ": " <> why, ..summary.problems])
    Ok(home) -> {
      // Jetstream only reports a handle when it changes.
      case home.handle {
        Some(handle) ->
          case board.handle(conn, did) == Some(handle) {
            True -> Nil
            False -> append(conn, identity_event(did, now_us, handle))
          }
        None -> Nil
      }
      list.fold(collections(), summary, fn(summary, collection) {
        case source.records(home.pds, did, collection) {
          Error(why) ->
            Summary(..summary, problems: [
              did <> " " <> collection <> ": " <> why,
              ..summary.problems
            ])
          Ok(theirs) ->
            collection_of(conn, did, collection, theirs, now_us, summary)
        }
      })
    }
  }
}

fn collection_of(
  conn: Connection,
  did: String,
  collection: String,
  theirs: List(Listed),
  now_us: Int,
  summary: Summary,
) -> Summary {
  let ours = log.held(conn, did, collection)
  let summary =
    list.fold(theirs, summary, fn(summary, record) {
      case list.key_find(ours, record.rkey) {
        Ok(cid) if cid == record.cid ->
          Summary(..summary, unchanged: summary.unchanged + 1)
        found -> {
          let operation = case found {
            Ok(_) -> "update"
            Error(Nil) -> "create"
          }
          append(
            conn,
            commit_event(did, now_us, operation, collection, record.rkey, [
              #("cid", quoted(record.cid)),
              #("record", log.encode_json(record.value)),
            ]),
          )
          Summary(..summary, added: summary.added + 1)
        }
      }
    })
  list.fold(ours, summary, fn(summary, held) {
    case list.any(theirs, fn(record) { record.rkey == held.0 }) {
      True -> summary
      False -> {
        append(
          conn,
          commit_event(did, now_us, "delete", collection, held.0, []),
        )
        Summary(..summary, removed: summary.removed + 1)
      }
    }
  })
}

fn append(conn: Connection, raw: String) -> Nil {
  case jetstream.parse(raw) {
    Ok(event) -> {
      let _ = log.append_from(conn, event, raw, "backfill")
      Nil
    }
    Error(_) ->
      note.warning("backfill", "made an event that does not parse", [])
  }
}

// The events are written as Jetstream writes them, so one fold reads both.

fn commit_event(
  did: String,
  time_us: Int,
  operation: String,
  collection: String,
  rkey: String,
  more: List(#(String, String)),
) -> String {
  let commit =
    [
      #("operation", quoted(operation)),
      #("collection", quoted(collection)),
      #("rkey", quoted(rkey)),
      ..more
    ]
    |> object
  object([
    #("did", quoted(did)),
    #("time_us", int.to_string(time_us)),
    #("kind", quoted("commit")),
    #("via", quoted("backfill")),
    #("commit", commit),
  ])
}

fn identity_event(did: String, time_us: Int, handle: String) -> String {
  object([
    #("did", quoted(did)),
    #("time_us", int.to_string(time_us)),
    #("kind", quoted("identity")),
    #("via", quoted("backfill")),
    #("identity", object([#("did", quoted(did)), #("handle", quoted(handle))])),
  ])
}

/// A JSON object from fields whose values are already JSON text.
fn object(fields: List(#(String, String))) -> String {
  "{"
  <> list.map(fields, fn(field) { quoted(field.0) <> ":" <> field.1 })
  |> string.join(",")
  <> "}"
}

fn quoted(text: String) -> String {
  json.to_string(json.string(text))
}

// --- the real network ---------------------------------------------------------

/// The most pages read of one list. A list that is longer is an error, not
/// a short answer: a short answer would read as deletions.
const most_pages = 50

/// Ask `relay` which accounts have records, and each account's own server,
/// which must be `pds` (rookery), for them.
pub fn network(relay: String, pds: String) -> Source {
  Source(
    repos: fn(collection) {
      pages(
        relay
          <> "/xrpc/com.atproto.sync.listReposByCollection?limit=1000&collection="
          <> uri.percent_encode(collection),
        decode.at(["repos"], decode.list(decode.at(["did"], decode.string))),
      )
    },
    home: fn(did) {
      use found <- result.try(identity.document(did))
      use Nil <- result.map(case identity.same_origin(found.pds, pds) {
        True -> Ok(Nil)
        False -> Error("lives on " <> found.pds <> ", not a Vindor account")
      })
      // The document names a handle; the server that holds the account
      // must name the account back.
      let handle = case handle_on(pds, found.handle) {
        Ok(back) if back == did -> Some(found.handle)
        _ -> None
      }
      Home(pds: found.pds, handle:)
    },
    records: fn(pds, did, collection) {
      pages(
        pds
          <> "/xrpc/com.atproto.repo.listRecords?limit=100&repo="
          <> uri.percent_encode(did)
          <> "&collection="
          <> uri.percent_encode(collection),
        decode.at(
          ["records"],
          decode.list({
            use uri <- decode.field("uri", decode.string)
            use cid <- decode.field("cid", decode.string)
            use value <- decode.field("value", decode.dynamic)
            let rkey = string.split(uri, "/") |> list.last |> result.unwrap("")
            decode.success(Listed(rkey:, cid:, value:))
          }),
        ),
      )
    },
  )
}

/// The DID a server says a handle is (`com.atproto.identity.resolveHandle`).
fn handle_on(pds: String, handle: String) -> Result(String, Nil) {
  use body <- result.try(identity.get(
    pds
    <> "/xrpc/com.atproto.identity.resolveHandle?handle="
    <> uri.percent_encode(handle),
  ))
  json.parse(body, decode.at(["did"], decode.string))
  |> result.replace_error(Nil)
}

/// Read every page of a list endpoint that pages with `cursor`.
fn pages(
  url: String,
  items: decode.Decoder(List(a)),
) -> Result(List(a), String) {
  page(url, items, None, most_pages, [])
}

fn page(
  url: String,
  items: decode.Decoder(List(a)),
  cursor: Option(String),
  left: Int,
  got: List(List(a)),
) -> Result(List(a), String) {
  use <- guard(left == 0, "the list is longer than this command reads")
  let address = case cursor {
    Some(c) -> url <> "&cursor=" <> uri.percent_encode(c)
    None -> url
  }
  use body <- result.try(
    identity.get(address) |> result.replace_error("no answer"),
  )
  use found <- result.try(
    json.parse(body, items) |> result.replace_error("an answer we can't read"),
  )
  let next =
    json.parse(body, decode.at(["cursor"], decode.string))
    |> option.from_result
  case next, found {
    Some(c), [_, ..] -> page(url, items, Some(c), left - 1, [found, ..got])
    _, _ -> Ok(list.flatten(list.reverse([found, ..got])))
  }
}

fn guard(
  when: Bool,
  why: String,
  otherwise: fn() -> Result(a, String),
) -> Result(a, String) {
  case when {
    True -> Error(why)
    False -> otherwise()
  }
}

pub fn main() -> Nil {
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let pds = config.pds_url(envoy.get)
  let relay = case config.get("VINDOR_RELAY") {
    Ok(relay) if relay != "" -> identity.trim_slash(relay)
    _ -> pds
  }
  // Accounts to ask as well, one DID a line, for any the relay does not list.
  let also = case config.get("VINDOR_BACKFILL_DIDS") {
    Ok(path) ->
      simplifile.read(path)
      |> result.unwrap("")
      |> string.split("\n")
      |> list.map(string.trim)
    Error(Nil) -> []
  }
  let assert Ok(conn) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(conn)
  io.println("asking " <> relay <> " for accounts, " <> pds <> " for records")
  let summary = run(conn, network(relay, pds), also:, now_us: note.now_us())
  io.println(
    "asked "
    <> int.to_string(summary.accounts)
    <> " accounts: "
    <> int.to_string(summary.added)
    <> " records new or changed, "
    <> int.to_string(summary.removed)
    <> " gone, "
    <> int.to_string(summary.unchanged)
    <> " already right",
  )
  list.each(summary.problems, fn(problem) {
    io.println("  left alone: " <> problem)
  })
  list.each(board.counts(conn), fn(row) {
    io.println("  " <> row.0 <> ": " <> int.to_string(row.1))
  })
}
