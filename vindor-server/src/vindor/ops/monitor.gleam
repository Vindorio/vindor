//// The Monitor tab's numbers: one JSON document built from the event log
//// and the tables. `GET /api/monitor?after=N` returns it with the events
//// newer than N, so the page can poll and only receive what is new.

import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/result
import simplifile
import sqlight.{type Connection}
import vindor/alerts/alert
import vindor/alerts/mailer
import vindor/db.{type Event}
import vindor/embed/vectors
import vindor/matching/jev
import vindor/ops/health
import vindor_core/clock

/// Jev's price: dollars per million input tokens. Output tokens are free.
pub const usd_per_million_tokens = 0.042

/// How many recent latencies each chart gets.
const chart_points = 40

pub fn document(
  conn: Connection,
  db_path: String,
  jev_live: Bool,
  after: Int,
) -> Json {
  let events = db.events_after(conn, after, 100)
  json.object([
    #("jev", jev_json(conn, jev_live)),
    #("vectors", vectors_json(conn, db_path)),
    #("health", health.stored_json(conn)),
    #("alerts", alert.status_json(conn, mailer.config(), clock.today())),
    #("events", json.array(events, event_json)),
    #("last_id", json.int(db.scalar(conn, "select max(id) from events", []))),
  ])
}

// --- Jev ----------------------------------------------------------------------

pub type JevStats {
  JevStats(
    calls: Int,
    live: Int,
    cached: Int,
    failed: Int,
    /// Input tokens paid for (live calls).
    tokens_spent: Int,
    /// Input tokens the cache answered for free.
    tokens_saved: Int,
    /// Milliseconds of each successful live call, oldest first.
    latencies: List(Int),
  )
}

/// `events` are `jev` events, newest first.
pub fn jev_stats(events: List(Event)) -> JevStats {
  let ok = list.filter(events, fn(e) { e.ok })
  let live = list.filter(ok, fn(e) { !e.cached })
  let cached = list.filter(ok, fn(e) { e.cached })
  JevStats(
    calls: list.length(events),
    live: list.length(live),
    cached: list.length(cached),
    failed: list.length(events) - list.length(ok),
    tokens_spent: live |> list.map(fn(e) { e.tokens }) |> int.sum,
    tokens_saved: cached |> list.map(fn(e) { e.tokens }) |> int.sum,
    latencies: live |> list.map(fn(e) { e.ms }) |> list.reverse,
  )
}

fn jev_json(conn: Connection, live: Bool) -> Json {
  let events = db.events_of(conn, "jev")
  let stats = jev_stats(events)
  let answered = stats.live + stats.cached
  let last_ok = list.find(events, fn(e) { e.ok })
  let last_error = list.find(events, fn(e) { !e.ok })
  json.object([
    #(
      "state",
      json.string(case live {
        True -> "live"
        False -> "off"
      }),
    ),
    #("model", json.string(jev.model)),
    #(
      "answered_by",
      json.string(
        last_ok
        |> result.try(fn(e) { detail_string(e, "model") })
        |> result.unwrap(""),
      ),
    ),
    #("calls", json.int(stats.calls)),
    #("live", json.int(stats.live)),
    #("cached", json.int(stats.cached)),
    #("failed", json.int(stats.failed)),
    #("hit_rate", json.float(ratio(stats.cached, answered))),
    #("tokens_spent", json.int(stats.tokens_spent)),
    #("tokens_saved", json.int(stats.tokens_saved)),
    #(
      "cost_usd",
      json.float(
        int.to_float(stats.tokens_spent)
        *. usd_per_million_tokens
        /. 1_000_000.0,
      ),
    ),
    #("p50", json.int(percentile(stats.latencies, 50))),
    #("p95", json.int(percentile(stats.latencies, 95))),
    #("latencies", json.array(last(stats.latencies, chart_points), json.int)),
    #("last_error", case last_error {
      Ok(e) ->
        json.object([
          #("at", json.string(e.at)),
          #("summary", json.string(e.summary)),
          // An error older than the last success is history, not a problem.
          #(
            "current",
            json.bool(case last_ok {
              Ok(good) -> e.id > good.id
              Error(Nil) -> True
            }),
          ),
        ])
      Error(Nil) -> json.null()
    }),
    #("cache_rows", json.int(db.count(conn, "jev_cache"))),
    #("last_run", last_run(conn)),
  ])
}

/// The newest match run: what was decided and by whom.
fn last_run(conn: Connection) -> Json {
  case db.events_of(conn, "matches") {
    [] -> json.null()
    [e, ..] -> {
      let n = fn(field) { detail_int(e, field) |> result.unwrap(0) }
      json.object([
        #("at", json.string(e.at)),
        #("ms", json.int(e.ms)),
        #(
          "business",
          json.string(detail_string(e, "business") |> result.unwrap("")),
        ),
        #("contracts", json.int(n("contracts"))),
        #("by_jev", json.int(n("by_jev"))),
        #("by_rules", json.int(n("by_rules"))),
        #("agree", json.int(n("agree"))),
        #("prime", json.int(n("prime"))),
        #("team", json.int(n("team"))),
        #("pass", json.int(n("pass"))),
      ])
    }
  }
}

// --- vectors ------------------------------------------------------------------

fn vectors_json(conn: Connection, db_path: String) -> Json {
  let current = fn(kind) {
    db.scalar(
      conn,
      "select count(*) from vectors where kind = ? and recipe = ?",
      [sqlight.text(kind), sqlight.text(vectors.recipe)],
    )
  }
  let contracts = current("contract")
  let partners = current("partner")
  let stale =
    db.scalar(conn, "select count(*) from vectors where recipe <> ?", [
      sqlight.text(vectors.recipe),
    ])
  // A text with no known words embeds to all zeros and can never be found.
  let zero =
    db.scalar(
      conn,
      "select count(*) from vectors where vec = zeroblob(length(vec))",
      [],
    )
  let missing = db.missing_vectors(conn)
  let searches = db.events_of(conn, "search")
  let latencies = searches |> list.map(fn(e) { e.ms }) |> list.reverse
  json.object([
    #("recipe", json.string(vectors.recipe)),
    #("dims", json.int(vectors.dims)),
    #("contract", json.int(contracts)),
    #("partner", json.int(partners)),
    #("stale", json.int(stale)),
    #("zero", json.int(zero)),
    #("missing", json.int(missing)),
    #("db_bytes", json.int(file_bytes(db_path) + file_bytes(db_path <> "-wal"))),
    #("searches", json.int(list.length(searches))),
    #("p50", json.int(percentile(latencies, 50))),
    #("p95", json.int(percentile(latencies, 95))),
    #("latencies", json.array(last(latencies, chart_points), json.int)),
    #("last_embed", case db.events_of(conn, "embed") {
      [e, ..] ->
        json.object([
          #("at", json.string(e.at)),
          #("summary", json.string(e.summary)),
        ])
      [] -> json.null()
    }),
  ])
}

fn file_bytes(path: String) -> Int {
  simplifile.file_info(path)
  |> result.map(fn(info) { info.size })
  |> result.unwrap(0)
}

// --- events -------------------------------------------------------------------

fn event_json(e: Event) -> Json {
  json.object([
    #("id", json.int(e.id)),
    #("at", json.string(e.at)),
    #("kind", json.string(e.kind)),
    #("ok", json.bool(e.ok)),
    #("ms", json.int(e.ms)),
    #("cached", json.bool(e.cached)),
    #("tokens", json.int(e.tokens)),
    #("summary", json.string(e.summary)),
  ])
}

fn detail_string(e: Event, field: String) -> Result(String, Nil) {
  json.parse(e.detail, decode.at([field], decode.string))
  |> result.replace_error(Nil)
}

fn detail_int(e: Event, field: String) -> Result(Int, Nil) {
  json.parse(e.detail, decode.at([field], decode.int))
  |> result.replace_error(Nil)
}

// --- numbers ------------------------------------------------------------------

/// The value below which `p` percent of `values` fall (nearest rank); 0 for
/// an empty list.
pub fn percentile(values: List(Int), p: Int) -> Int {
  let sorted = list.sort(values, int.compare)
  let n = list.length(sorted)
  case n {
    0 -> 0
    _ -> {
      let rank =
        float.ceiling(int.to_float(p) /. 100.0 *. int.to_float(n))
        |> float.round
        |> int.clamp(1, n)
      sorted |> list.drop(rank - 1) |> list.first |> result.unwrap(0)
    }
  }
}

fn ratio(part: Int, whole: Int) -> Float {
  case whole {
    0 -> 0.0
    _ -> int.to_float(part) /. int.to_float(whole)
  }
}

fn last(items: List(a), n: Int) -> List(a) {
  list.drop(items, int.max(0, list.length(items) - n))
}
