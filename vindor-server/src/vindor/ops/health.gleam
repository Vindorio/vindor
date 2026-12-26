//// Health checks: is each part of the app working right now?
////
//// A background loop runs every check every few seconds and keeps the
//// results, so the Monitor tab can show a history strip per check and
//// `GET /health` can answer 200 or 503 for anything that wants to watch
//// the app from outside.
////
//// One check is a pretend: the **fake feature**. It stands in for a
//// dependency you don't have yet. Its mode (`healthy`, `slow`, `flaky`,
//// `failing`) is a setting you flip from the Monitor tab, to see what the
//// health check does when something goes wrong.

import gleam/dynamic/decode
import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/result
import gleam/string
import gleam/time/duration
import gleam/time/timestamp.{type Timestamp}
import sqlight.{type Connection}
import vindor/atproto/jetstream_live
import vindor/db.{type Check, Check}
import vindor/embed/model2vec.{type Model}
import vindor/embed/vectors
import vindor_core/clock

/// How often the background loop checks, in milliseconds.
pub const every_ms = 5000

/// A check that takes longer than this is `slow`.
pub const slow_ms = 300

pub const fake_modes = ["healthy", "slow", "flaky", "failing"]

pub const names = [
  "database", "model", "vectors", "jev", "notices", "refresh", "alert",
  "fake feature",
]

/// The ingest and the alert run once a day; this long without one is a miss.
pub const daily_hours = 26

/// Run every check once. Nothing is stored.
pub fn run(conn: Connection, model: Model, jev_live: Bool) -> List(Check) {
  [
    timed("database", fn() { database(conn) }),
    timed("model", fn() { embedding(model) }),
    timed("vectors", fn() { vector_table(conn) }),
    timed("jev", fn() { jev(conn, jev_live) }),
    timed("notices", fn() { notices(conn, timestamp.system_time()) }),
    timed("refresh", fn() { refresh(conn, timestamp.system_time()) }),
    timed("alert", fn() { alert(conn, timestamp.system_time()) }),
    timed("jetstream", fn() { jetstream(conn, timestamp.system_time()) }),
    timed("fake feature", fn() { fake_feature(conn) }),
  ]
}

/// Check forever, storing each result. Opens its own connection.
pub fn loop(db_path: String, model: Model, jev_live: fn() -> Bool) -> Nil {
  case db.open(db_path) {
    Ok(conn) -> {
      run(conn, model, jev_live()) |> list.each(record(conn, _))
      let _ = sqlight.close(conn)
      Nil
    }
    Error(_) -> Nil
  }
  process.sleep(every_ms)
  loop(db_path, model, jev_live)
}

/// Store one result. When a check's status is not what it was last time,
/// that change also goes in the event log, so the feed shows it.
pub fn record(conn: Connection, check: Check) -> Nil {
  let before = db.check_history(conn, check.name, 1)
  db.record_check(conn, check)
  case before {
    [previous, ..] if previous.status != check.status ->
      db.log_event(
        conn,
        kind: "health",
        ok: check.status != "fail",
        ms: check.ms,
        cached: False,
        tokens: 0,
        summary: check.name
          <> ": "
          <> word(previous.status)
          <> " → "
          <> word(check.status)
          <> " ("
          <> check.detail
          <> ")",
        detail: json.object([
          #("check", json.string(check.name)),
          #("from", json.string(previous.status)),
          #("to", json.string(check.status)),
        ]),
      )
    _ -> Nil
  }
}

fn word(status: String) -> String {
  case status {
    "ok" -> "OK"
    "slow" -> "slow"
    "fail" -> "failing"
    _ -> "off"
  }
}

/// `ok` when everything is; `degraded` when something is slow; `down` when
/// something fails. A part that is switched off doesn't count against it.
pub fn overall(checks: List(Check)) -> String {
  let has = fn(status) { list.any(checks, fn(c: Check) { c.status == status }) }
  case has("fail"), has("slow") {
    True, _ -> "down"
    False, True -> "degraded"
    False, False -> "ok"
  }
}

// --- the checks ---------------------------------------------------------------

/// Each returns `#(status, detail)`; `timed` adds the clock and turns a
/// slow success into `slow`.
fn timed(name: String, check: fn() -> #(String, String)) -> Check {
  let started = timestamp.system_time()
  let #(status, detail) = check()
  let ms =
    timestamp.difference(started, timestamp.system_time())
    |> duration.to_milliseconds
  let #(status, detail) = case status, ms > slow_ms {
    "ok", True -> #(
      "slow",
      "took "
        <> int.to_string(ms)
        <> " ms (slow is over "
        <> int.to_string(slow_ms)
        <> ")",
    )
    _, _ -> #(status, detail)
  }
  Check(name:, status:, ms:, detail:, at: "")
}

/// Can we read and write?
fn database(conn: Connection) -> #(String, String) {
  db.set_setting(conn, "health_probe", "1")
  case db.setting(conn, "health_probe", "") {
    "1" -> #(
      "ok",
      int.to_string(db.open_contracts(conn, clock.today()))
        <> " open contracts, "
        <> int.to_string(db.count(conn, "events"))
        <> " events",
    )
    _ -> #("fail", "wrote a row and could not read it back")
  }
}

/// Does the embedding model still turn text into a vector of the right size?
fn embedding(model: Model) -> #(String, String) {
  case vectors.encode(model, "janitorial services at an air base") {
    Ok(vector) ->
      case list.length(vector) == vectors.dims {
        True -> #("ok", vectors.recipe)
        False -> #(
          "fail",
          "vectors have "
            <> int.to_string(list.length(vector))
            <> " dimensions, expected "
            <> int.to_string(vectors.dims),
        )
      }
    Error(Nil) -> #("fail", "the model could not embed a plain sentence")
  }
}

/// Does every contract and partner have a usable vector?
fn vector_table(conn: Connection) -> #(String, String) {
  let current =
    db.scalar(conn, "select count(*) from vectors where recipe = ?", [
      sqlight.text(vectors.recipe),
    ])
  let missing = db.missing_vectors(conn)
  let zero =
    db.scalar(
      conn,
      "select count(*) from vectors where vec = zeroblob(length(vec))",
      [],
    )
  case missing > 0, zero > 0 {
    True, _ -> #(
      "fail",
      int.to_string(missing) <> " rows have no vector; restart to embed them",
    )
    False, True -> #(
      "slow",
      int.to_string(zero) <> " vectors are all zeros and can't be found",
    )
    False, False -> #("ok", int.to_string(current) <> " vectors")
  }
}

/// Jev is judged by its last call, so checking costs no tokens. Use Ping Jev
/// to test it for real.
fn jev(conn: Connection, live: Bool) -> #(String, String) {
  case live, db.events_of(conn, "jev") {
    False, _ -> #(
      "off",
      "no key, or today's limit is reached; matches use the rules",
    )
    True, [] -> #("ok", "key set, no calls yet")
    True, [last, ..] ->
      case last.ok {
        True -> #("ok", "last call answered")
        False -> #("fail", string.slice(last.summary, 0, 140))
      }
  }
}

/// Is the Jetstream reader hearing the network? Judged by the time it last
/// wrote down, so checking opens no connection.
fn jetstream(conn: Connection, now: Timestamp) -> #(String, String) {
  let #(seconds, _) = timestamp.to_unix_seconds_and_nanoseconds(now)
  jetstream_live.health(
    db.setting(conn, "jetstream_on", "0") == "1",
    db.setting(conn, "jetstream_heard", "0") |> int.parse |> result.unwrap(0),
    seconds,
  )
}

/// Did the daily ingest run, and did it trust what it read?
fn notices(conn: Connection, now: Timestamp) -> #(String, String) {
  daily(
    now,
    db.setting(conn, "ingest_last_run", ""),
    db.setting(conn, "ingest_last_ok", "1") == "1",
    db.setting(conn, "ingest_last_summary", ""),
    "no ingest yet; run `make pull ingest`",
    "notices refreshed",
  )
}

/// Did the server's own daily refresh (`vindor/ops/refresh`) run, and did every
/// step of it work? Off where the server doesn't refresh by itself.
fn refresh(conn: Connection, now: Timestamp) -> #(String, String) {
  daily(
    now,
    db.setting(conn, "refresh_last_run", ""),
    db.setting(conn, "refresh_last_ok", "1") == "1",
    db.setting(conn, "refresh_last_summary", ""),
    "no refresh has finished here yet; VINDOR_DAILY_REFRESH=1 runs one daily, `make daily` by hand",
    "pull, ingest and stats ran",
  )
}

/// Did the daily alert run, and did its last email go out?
fn alert(conn: Connection, now: Timestamp) -> #(String, String) {
  let last =
    sqlight.query(
      "select at, status, detail from alerts order by id desc limit 1",
      on: conn,
      with: [],
      expecting: {
        use at <- decode.field(0, decode.string)
        use status <- decode.field(1, decode.string)
        use detail <- decode.field(2, decode.string)
        decode.success(#(at, status, detail))
      },
    )
  case last {
    Ok([#(at, status, detail)]) ->
      daily(
        now,
        at,
        status != "failed",
        status
          <> case detail {
          "" -> ""
          _ -> ": " <> detail
        },
        "",
        "alert ran (" <> status <> ")",
      )
    _ -> #("off", "no alert yet; run `make alert`")
  }
}

/// A once-a-day job: `off` until it has run, `fail` when its last run went
/// wrong or was more than `daily_hours` ago.
pub fn daily(
  now: Timestamp,
  at: String,
  ok: Bool,
  summary: String,
  never: String,
  done: String,
) -> #(String, String) {
  case at, timestamp.parse_rfc3339(at) {
    "", _ -> #("off", never)
    _, Error(Nil) -> #("fail", "could not read the time of the last run")
    _, Ok(then) -> {
      let hours =
        float.round(
          duration.to_seconds(timestamp.difference(then, now)) /. 3600.0,
        )
      case ok, hours > daily_hours {
        False, _ -> #("fail", string.slice(summary, 0, 140))
        True, True -> #(
          "fail",
          "last ran " <> int.to_string(hours) <> " hours ago",
        )
        True, False -> #("ok", done <> " " <> int.to_string(hours) <> " h ago")
      }
    }
  }
}

/// The pretend dependency. Its mode is the `fake_mode` setting.
pub fn fake_feature(conn: Connection) -> #(String, String) {
  case db.setting(conn, "fake_mode", "healthy") {
    "slow" -> {
      process.sleep(400 + int.random(400))
      #("ok", "answered")
    }
    "failing" -> #("fail", "switched to failing")
    "flaky" ->
      case int.random(3) {
        0 -> #("fail", "flaky: failed this time")
        1 -> {
          process.sleep(350 + int.random(250))
          #("ok", "answered")
        }
        _ -> #("ok", "flaky: fine this time")
      }
    _ -> {
      process.sleep(5 + int.random(20))
      #("ok", "answered")
    }
  }
}

pub fn set_fake_mode(conn: Connection, mode: String) -> Result(String, Nil) {
  use mode <- result.try(list.find(fake_modes, fn(m) { m == mode }))
  db.set_setting(conn, "fake_mode", mode)
  db.log_event(
    conn,
    kind: "health",
    ok: True,
    ms: 0,
    cached: False,
    tokens: 0,
    summary: "Fake feature switched to " <> mode,
    detail: json.object([#("fake_mode", json.string(mode))]),
  )
  Ok(mode)
}

// --- JSON ---------------------------------------------------------------------

/// The latest stored result of every check, with its recent history
/// (oldest first), for the Monitor tab.
pub fn stored_json(conn: Connection) -> Json {
  let latest =
    list.filter_map(names, fn(name) {
      case db.check_history(conn, name, 40) {
        [] -> Error(Nil)
        [newest, ..] as history -> Ok(#(newest, list.reverse(history)))
      }
    })
  json.object([
    #("status", json.string(overall(list.map(latest, fn(pair) { pair.0 })))),
    #("every_ms", json.int(every_ms)),
    #("fake_mode", json.string(db.setting(conn, "fake_mode", "healthy"))),
    #(
      "checks",
      json.array(latest, fn(pair) {
        let #(check, history) = pair
        json.object([
          #("name", json.string(check.name)),
          #("status", json.string(check.status)),
          #("ms", json.int(check.ms)),
          #("detail", json.string(check.detail)),
          #("at", json.string(check.at)),
          #(
            "history",
            json.array(history, fn(c: Check) {
              json.object([
                #("status", json.string(c.status)),
                #("ms", json.int(c.ms)),
                #("at", json.string(c.at)),
              ])
            }),
          ),
        ])
      }),
    ),
  ])
}

/// A fresh run, for `GET /health`.
pub fn fresh_json(checks: List(Check)) -> Json {
  json.object([
    #("status", json.string(overall(checks))),
    #(
      "checks",
      json.array(checks, fn(c: Check) {
        json.object([
          #("name", json.string(c.name)),
          #("status", json.string(c.status)),
          #("ms", json.int(c.ms)),
          #("detail", json.string(c.detail)),
        ])
      }),
    ),
  ])
}
