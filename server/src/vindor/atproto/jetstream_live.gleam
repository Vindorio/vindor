//// Live ingest: Jetstream → `atproto_events` → `records`.
////
//// Subscribes to our collections only. On (re)connect the cursor is the
//// newest `time_us` already in the log, so a restart resumes where the last
//// run stopped. Ported from vindor/atproto, where the log was a Kafka topic.
////
//// While it receives, it writes the time down every few seconds
//// (`jetstream_heard`). The health check reads that, and so does a watchdog
//// that ends a connection which is open but hearing nothing.

import gleam/erlang/process
import gleam/http/request
import gleam/int
import gleam/option.{None, Some}
import gleam/result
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
    /// When this connection last wrote down that it is hearing events.
    beat: Int,
  )
}

/// How often a connection that is receiving says so in the database.
const beat_ms = 15_000

/// Jetstream sends account and identity events for the whole network, a
/// few every second. A connection that has heard nothing for this long is
/// not well, whatever the socket says.
pub const silent_after_s = 120

/// How often the watchdog looks.
const watch_ms = 30_000

/// The health check's answer for the reader. `on`: whether this copy runs
/// it. `heard`: when it last received anything, in seconds since 1970, or 0.
pub fn health(on: Bool, heard: Int, now: Int) -> #(String, String) {
  case on, heard {
    False, _ -> #("off", "the reader is off on this copy")
    True, 0 -> #("fail", "the reader has not connected yet")
    True, _ ->
      case silent(heard, now) {
        False -> #(
          "ok",
          "heard from Jetstream " <> int.to_string(now - heard) <> " s ago",
        )
        True -> #(
          "fail",
          "nothing from Jetstream for " <> int.to_string(now - heard) <> " s",
        )
      }
  }
}

pub fn silent(heard: Int, now: Int) -> Bool {
  now - heard > silent_after_s
}

fn now_s() -> Int {
  note.now_us() / 1_000_000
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
      beat: note.monotonic_ms(),
    )
  // A fresh connection gets the full silent window before it is judged.
  db.set_setting(conn, "jetstream_heard", int.to_string(now_s()))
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
  let ended =
    process.new_selector()
    |> process.select(closed)
    |> process.select_specific_monitor(monitor, fn(_) { Nil })
  case watch(ended, conn) {
    Closed -> note.warning("jetstream", "connection closed", [])
    Silent(seconds) -> {
      // Connected, and nothing arriving: end it, and the supervisor starts
      // a new connection from the log's cursor.
      note.error("jetstream", "connected but silent; reconnecting", [
        note.int("silent_s", seconds),
      ])
      process.kill(started.pid)
    }
  }
  let _ = sqlight.close(conn)
  Nil
}

type Ended {
  Closed
  Silent(seconds: Int)
}

/// Wait for the connection to end, looking now and then at whether it is
/// still hearing anything.
fn watch(ended: process.Selector(Nil), conn: sqlight.Connection) -> Ended {
  case process.selector_receive(ended, watch_ms) {
    Ok(Nil) -> Closed
    Error(Nil) -> {
      let heard =
        db.setting(conn, "jetstream_heard", "0")
        |> int.parse
        |> result.unwrap(0)
      let now = now_s()
      case silent(heard, now) {
        True -> Silent(now - heard)
        False -> watch(ended, conn)
      }
    }
  }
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
  let seen = case note.monotonic_ms() - seen.beat >= beat_ms {
    True -> {
      db.set_setting(seen.conn, "jetstream_heard", int.to_string(now_s()))
      Seen(..seen, beat: note.monotonic_ms())
    }
    False -> seen
  }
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
