//// Live ingest: rookery's Jetstream-shaped stream (`VINDOR_STREAM_URL`) →
//// `atproto_events` → `records`.
////
//// Subscribes to our collections only. On (re)connect the cursor is the
//// newest `time_us` already in the log, so a restart resumes where the last
//// run stopped. Ported from vindor/atproto, where the log was a Kafka topic.
////
//// While it hears the stream, it writes the time down every few seconds
//// (`jetstream_heard`). The health check reads that, and so does a watchdog
//// that ends a connection which is open but hearing nothing.
////
//// Vindor's network is small and often quiet for hours, and rookery sends
//// nothing of its own between events. So the watchdog also sends a
//// WebSocket ping every `watch_ms`, and the connection counts as heard when
//// anything came back since the last ping: the pong, or an event. stratus
//// answers pongs itself without passing them on, so "came back" is read
//// from the socket's count of bytes received.

import envoy
import gleam/erlang/process
import gleam/http/request
import gleam/int
import gleam/option.{None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string
import sqlight
import stratus
import vindor/atproto/log
import vindor/atproto/note
import vindor/atproto/worker
import vindor/config
import vindor/db
import vindor_core/atproto/jetstream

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
    /// Bytes the socket had received when the last ping went out.
    received_bytes: Result(Int, Nil),
  )
}

/// What the watchdog sends the connection.
type Tick {
  /// Note whether anything came back since the last ping, and ping again.
  Ping
}

/// How often a connection that is receiving says so in the database.
const beat_ms = 15_000

/// A connection that has heard nothing for this long, not even the answer
/// to a ping, is not well, whatever the socket says.
pub const silent_after_s = 120

/// How often the watchdog looks, and pings.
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
          "heard from the stream " <> int.to_string(now - heard) <> " s ago",
        )
        True -> #(
          "fail",
          "nothing from the stream for " <> int.to_string(now - heard) <> " s",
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
  let stream = config.stream_url(envoy.get)
  let url =
    jetstream.subscribe_url(
      stream:,
      collections: jetstream.collections,
      cursor:,
    )
  let req = case request.to(http_url(url)) {
    Ok(req) -> req
    Error(Nil) -> worker.give_up("VINDOR_STREAM_URL is not a URL: " <> stream)
  }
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
      received_bytes: Error(Nil),
    )
  // A fresh connection gets the full silent window before it is judged.
  db.set_setting(conn, "jetstream_heard", int.to_string(now_s()))
  let started =
    stratus.new(req, seen)
    |> stratus.on_message(fn(seen, message, conn) {
      case message {
        stratus.Text(raw) ->
          case append(seen, raw) {
            Ok(seen) -> stratus.continue(summarise(seen))
            // Stop rather than carry on: the next session resumes from the
            // last event that reached the log, so this one isn't lost.
            Error(e) -> stratus.stop_abnormal("appending to the log: " <> e)
          }
        stratus.User(Ping) -> ping(seen, conn)
        stratus.Binary(_) -> stratus.continue(seen)
      }
    })
    |> stratus.on_close(fn(_, _) { process.send(closed, Nil) })
    |> stratus.start
  let started = case started {
    Ok(started) -> started
    Error(e) -> worker.give_up("connecting: " <> string.inspect(e))
  }
  note.info("jetstream", "connected", [
    #("stream", stream),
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
  let ping = fn() { process.send(started.data, stratus.to_user_message(Ping)) }
  case watch(ended, conn, ping) {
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
/// still hearing anything, and pinging it each time.
fn watch(
  ended: process.Selector(Nil),
  conn: sqlight.Connection,
  ping: fn() -> Nil,
) -> Ended {
  ping()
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
        False -> watch(ended, conn, ping)
      }
    }
  }
}

/// gleam_http only knows http and https; stratus upgrades them to ws and
/// wss.
fn http_url(url: String) -> String {
  case url {
    "wss://" <> rest -> "https://" <> rest
    "ws://" <> rest -> "http://" <> rest
    _ -> url
  }
}

/// The watchdog's tick: if anything came back since the last ping, the
/// connection is heard; then ping again. A ping that cannot be sent means
/// the connection is gone.
fn ping(seen: Seen, conn: stratus.Connection) -> stratus.Next(Seen, Tick) {
  let now = received_bytes(conn)
  case answered(before: seen.received_bytes, now:) {
    True -> heard(seen)
    False -> Nil
  }
  // Never an empty ping: stratus 3.0 masks an empty one with 4 bits
  // instead of 4 bytes, and the frame fails to build.
  case stratus.send_ping(conn, <<"vindor":utf8>>) {
    Ok(Nil) -> stratus.continue(Seen(..seen, received_bytes: now))
    Error(e) -> stratus.stop_abnormal("ping: " <> string.inspect(e))
  }
}

/// Whether the socket received anything between two counts of its bytes.
/// Without a count (the first ping, or a socket that gives none) nothing
/// is claimed.
pub fn answered(
  before before: Result(Int, Nil),
  now now: Result(Int, Nil),
) -> Bool {
  case before, now {
    Ok(before), Ok(now) -> now > before
    _, _ -> False
  }
}

fn heard(seen: Seen) -> Nil {
  db.set_setting(seen.conn, "jetstream_heard", int.to_string(now_s()))
}

/// How many bytes the connection's socket has received.
@external(erlang, "vindor_atproto_ffi", "received_bytes")
fn received_bytes(conn: stratus.Connection) -> Result(Int, Nil)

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
