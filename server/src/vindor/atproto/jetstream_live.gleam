//// Live ingest: Jetstream → `atproto_events` → `records`.
////
//// Subscribes to our collections only. On (re)connect the cursor is the
//// newest `time_us` already in the log, so a restart resumes where the last
//// run stopped. Ported from vindor/atproto, where the log was a Kafka topic.

import gleam/erlang/process
import gleam/http/request
import gleam/int
import gleam/option.{None, Some}
import gleam/set.{type Set}
import gleam/string
import sqlight
import stratus
import vindor/atproto/jetstream
import vindor/atproto/log
import vindor/atproto/note
import vindor/atproto/worker
import vindor/db

/// The name this loop goes by in the log.
pub const worker_name = "jetstream"

/// Start the reader in its own supervised process. Returns at once.
pub fn start(db_path: String) -> Nil {
  worker.start(worker_name, fn() { session(db_path) })
}

/// What one connection has seen since its last summary line.
type Seen {
  Seen(
    conn: sqlight.Connection,
    /// Accounts that have written a record we keep.
    known: Set(String),
    received: Int,
    kept: Int,
    unparseable: Int,
    since: Int,
  )
}

/// How often a connection that kept or failed to read events says so.
const summary_ms = 60_000

/// One connection: subscribe from the log's cursor and append events until
/// the socket closes.
fn session(db_path: String) -> Nil {
  let conn = case db.open(db_path) {
    Ok(conn) -> conn
    Error(e) -> worker.give_up("opening the database: " <> string.inspect(e))
  }
  let cursor = log.cursor(conn)
  let url =
    jetstream.subscribe_url(
      host: jetstream.default_host,
      collections: jetstream.collections,
      cursor:,
    )
  // gleam_http only knows http/https; stratus upgrades https to wss.
  let assert Ok(req) = request.to(string.replace(url, "wss://", "https://"))
  let closed = process.new_subject()
  let seen =
    Seen(
      conn:,
      known: set.from_list(log.known_dids(conn)),
      received: 0,
      kept: 0,
      unparseable: 0,
      since: note.monotonic_ms(),
    )
  let started =
    stratus.new(req, seen)
    |> stratus.on_message(fn(seen, message, _conn) {
      case message {
        stratus.Text(raw) ->
          case append(seen, raw) {
            Ok(seen) -> stratus.continue(summarise(seen))
            // Stop rather than carry on: the next session resumes from the
            // last event that reached the log, so this one isn't lost.
            Error(e) -> stratus.stop_abnormal("appending to the log: " <> e)
          }
        _ -> stratus.continue(seen)
      }
    })
    |> stratus.on_close(fn(_, _) { process.send(closed, Nil) })
    |> stratus.start
  let started = case started {
    Ok(started) -> started
    Error(e) -> worker.give_up("connecting: " <> string.inspect(e))
  }
  note.info("jetstream", "connected", [
    #("host", jetstream.default_host),
    #("cursor", case cursor {
      Some(c) -> int.to_string(c)
      None -> "now"
    }),
    note.int("known_accounts", set.size(seen.known)),
  ])
  let monitor = process.monitor(started.pid)
  process.new_selector()
  |> process.select(closed)
  |> process.select_specific_monitor(monitor, fn(_) { Nil })
  |> process.selector_receive_forever
  let _ = sqlight.close(conn)
  note.warning("jetstream", "connection closed", [])
}

/// Once a window, say what arrived, if any of it mattered to us.
fn summarise(seen: Seen) -> Seen {
  case note.monotonic_ms() - seen.since >= summary_ms {
    False -> seen
    True -> {
      let fields = [
        note.int("received", seen.received),
        note.int("kept", seen.kept),
        note.int("unparseable", seen.unparseable),
      ]
      case seen.kept > 0 || seen.unparseable > 0 {
        True -> note.info("jetstream", "events", fields)
        False -> note.debug("jetstream", "events", fields)
      }
      Seen(
        ..seen,
        received: 0,
        kept: 0,
        unparseable: 0,
        since: note.monotonic_ms(),
      )
    }
  }
}

/// Append one raw Jetstream event. Commits for our collections are always
/// kept. Account and identity events arrive for every account on the
/// network, so they are kept only for accounts that have written a record
/// we keep.
fn append(seen: Seen, raw: String) -> Result(Seen, String) {
  let seen = Seen(..seen, received: seen.received + 1)
  case jetstream.parse(raw) {
    Error(e) -> {
      case seen.unparseable {
        0 ->
          note.warning("jetstream", "unparseable event dropped", [
            #("error", string.inspect(e)),
            #("event", string.slice(raw, 0, 300)),
          ])
        _ -> Nil
      }
      Ok(Seen(..seen, unparseable: seen.unparseable + 1))
    }
    Ok(event) -> {
      let keep = case event {
        jetstream.Commit(..) -> True
        jetstream.Account(did:, ..) | jetstream.Identity(did:, ..) ->
          set.contains(seen.known, did)
      }
      case keep {
        False -> Ok(seen)
        True ->
          case log.append(seen.conn, event, raw) {
            Error(e) -> Error(string.inspect(e))
            Ok(_) -> {
              note.debug("jetstream", "event appended", [
                #("key", jetstream.key(event)),
              ])
              Ok(
                Seen(
                  ..seen,
                  known: set.insert(seen.known, event.did),
                  kept: seen.kept + 1,
                ),
              )
            }
          }
      }
    }
  }
}
