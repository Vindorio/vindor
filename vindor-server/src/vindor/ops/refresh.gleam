//// The daily refresh, inside the server: what `make daily` does by hand.
//// At 06:15 New York time it runs, in order:
////
//// 1. pull: `scripts/pull-notices.sh`, SAM.gov's public file into
////    `data/notices.jsonl`;
//// 2. ingest: that file into the database, embedding what is new (skipped
////    when the pull failed: yesterday's file has nothing new);
//// 3. stats: the open data behind the Stats pages into stats.db;
//// 4. alternatives: the open-alternatives feed at `VINDOR_ALTERNATIVES_URL`
////    into the database (skipped, not failed, while that is unset);
//// 5. sf_contracts: San Francisco's supplier contracts at
////    `VINDOR_SF_CONTRACTS_URL` (`vindor/sf_contracts`; skipped, not
////    failed, while that is unset; on any failure the rows stored before
////    stay);
//// 6. news: what is new on the open-alternatives entries members follow
////    (`vindor/alternatives/news`), from the feed just stored;
//// 7. candidates: the open candidates, built from the contract graph
////    (`vindor/candidates`; skipped, not failed, while there is no graph);
//// 8. alert: the owner's alert (`vindor/alerts/alert`), skipped unless
////    `VINDOR_DAILY_ALERT=1`, and never run on a read-only copy.
////
//// Each step runs in a process of its own, so a crash in one is a failed
//// step, never a dead server. How the run went is stored in settings, which
//// the `refresh` health check reads, and in the event log.
////
//// On an empty volume (no ingest has ever run, or stats.db holds nothing)
//// the first run starts as soon as the server is up.

import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/order
import gleam/result
import gleam/string
import gleam/time/calendar.{type Date, Date}
import gleam/time/duration.{type Duration}
import gleam/time/timestamp.{type Timestamp}
import simplifile
import sqlight
import vindor/alerts/alert
import vindor/alerts/mailer
import vindor/alternatives
import vindor/alternatives/news
import vindor/candidates
import vindor/config
import vindor/db
import vindor/embed/model2vec.{type Model}
import vindor/graph
import vindor/matching/jev
import vindor/ops/ingest
import vindor/sf_contracts
import vindor/stats/http
import vindor/stats/ingest as stats_ingest
import vindor/stats/store
import vindor_core/api/alternatives as alternatives_api
import vindor_core/clock

/// When the refresh runs, New York time. SAM.gov's file is rebuilt
/// overnight; vindor-atproto's refresh ran at the same minute.
pub const at = calendar.TimeOfDay(6, 15, 0, 0)

pub type Deps {
  Deps(
    db_path: String,
    model: Model,
    /// `scripts/pull-notices.sh`.
    pull_script: String,
    /// The file the pull writes and the ingest reads.
    notices: String,
    /// Whether this run also sends the owner's alert.
    alert: Bool,
  )
}

pub type Step {
  Step(name: String, ok: Bool, ms: Int, summary: String)
}

/// Start the loop in a process of its own, not linked to the caller. With
/// `now` the first run starts at once; otherwise at the next 06:15.
pub fn start(deps: Deps, now: Bool) -> Nil {
  process.spawn_unlinked(fn() { loop(deps, now) })
  Nil
}

/// True when this volume has no data yet: the ingest has never run, or
/// stats.db has no pull on record.
pub fn first_boot(conn: sqlight.Connection) -> Bool {
  let no_ingest = db.setting(conn, "ingest_last_run", "") == ""
  let no_stats =
    store.with(fn(stats) {
      db.scalar(stats, "select count(*) from pull_log", []) == 0
    })
    |> result.unwrap(True)
  no_ingest || no_stats
}

fn loop(deps: Deps, now: Bool) -> Nil {
  case now {
    True -> {
      let _ = run(deps)
      Nil
    }
    False -> Nil
  }
  let wait = wait_ms(timestamp.system_time())
  io.println(
    "refresh: next run in " <> int.to_string(wait / 60_000) <> " minutes",
  )
  process.sleep(wait)
  loop(deps, True)
}

/// Milliseconds from `now` to the next run.
pub fn wait_ms(now: Timestamp) -> Int {
  timestamp.difference(now, next_run(now)) |> duration.to_milliseconds
}

/// Run every step now and store how it went. Returns the steps.
pub fn run(deps: Deps) -> List(Step) {
  io.println("refresh: starting")
  let started = timestamp.system_time()
  let pull = step("pull", fn() { pull(deps) })
  let ingest = case pull.ok {
    True -> step("ingest", fn() { ingest(deps) })
    False -> Step("ingest", False, 0, "skipped: the pull failed")
  }
  let stats = step("stats", fn() { stats() })
  let alternatives = step("alternatives", fn() { fetch_alternatives(deps) })
  let sf_contracts = step("sf_contracts", fn() { fetch_sf_contracts(deps) })
  let news = step("news", fn() { follower_news(deps) })
  let candidates = step("candidates", fn() { build_candidates(deps) })
  let alert = step("alert", fn() { send_alert(deps) })
  let steps = [
    pull, ingest, stats, alternatives, sf_contracts, news, candidates, alert,
  ]
  let ok = list.all(steps, fn(s) { s.ok })
  let summary = describe(steps)
  let ms = since_ms(started)
  io.println("refresh: " <> summary)
  case db.open(deps.db_path) {
    Ok(conn) -> {
      db.set_setting(conn, "refresh_last_run", clock.now())
      db.set_setting(conn, "refresh_last_ok", case ok {
        True -> "1"
        False -> "0"
      })
      db.set_setting(conn, "refresh_last_summary", summary)
      db.log_event(
        conn,
        kind: "refresh",
        ok:,
        ms:,
        cached: False,
        tokens: 0,
        summary: "Daily refresh: " <> summary,
        detail: json.object(
          list.map(steps, fn(s) {
            #(
              s.name,
              json.object([
                #("ok", json.bool(s.ok)),
                #("ms", json.int(s.ms)),
                #("summary", json.string(s.summary)),
              ]),
            )
          }),
        ),
      )
      let _ = sqlight.close(conn)
      Nil
    }
    Error(e) ->
      io.println_error(
        "refresh: could not record the run in "
        <> deps.db_path
        <> ": "
        <> e.message,
      )
  }
  steps
}

/// "pull ok, ingest ok, stats failed: …", one clause per step.
pub fn describe(steps: List(Step)) -> String {
  steps
  |> list.map(fn(s) {
    s.name
    <> case s.ok {
      True -> " ok"
      False -> " failed"
    }
    <> case s.summary {
      "" -> ""
      text -> " (" <> string.slice(text, 0, 160) <> ")"
    }
  })
  |> string.join("; ")
}

fn pull(deps: Deps) -> Result(String, String) {
  case run_script(deps.pull_script) {
    Ok(output) -> Ok(last_line(output))
    Error(#(code, output)) ->
      Error("exit " <> int.to_string(code) <> ": " <> last_line(output))
  }
}

fn ingest(deps: Deps) -> Result(String, String) {
  use conn <- result.try(
    db.open(deps.db_path) |> result.map_error(fn(e) { e.message }),
  )
  let outcome = ingest.run(conn, deps.model, deps.notices)
  let _ = sqlight.close(conn)
  outcome
}

fn stats() -> Result(String, String) {
  stats_ingest.run(fn(line) { io.println("  " <> line) })
  |> result.replace("stats.db is up to date")
}

/// Fetch the open-alternatives feed and keep it, if it decodes. On any
/// failure the feed kept before stays.
fn fetch_alternatives(deps: Deps) -> Result(String, String) {
  case config.get("VINDOR_ALTERNATIVES_URL") {
    Error(Nil) | Ok("") -> Ok("skipped: VINDOR_ALTERNATIVES_URL is not set")
    Ok(url) -> {
      use reply <- result.try(http.get(url, []))
      use feed <- result.try(
        json.parse(reply.body, alternatives_api.feed_decoder())
        |> result.replace_error("the feed at " <> url <> " does not decode"),
      )
      use conn <- result.try(
        db.open(deps.db_path) |> result.map_error(fn(e) { e.message }),
      )
      let stored = alternatives.store(conn, reply.body)
      let _ = sqlight.close(conn)
      stored
      |> result.map_error(fn(e) { e.message })
      |> result.replace(int.to_string(list.length(feed.entries)) <> " entries")
    }
  }
}

/// Fetch San Francisco's supplier contracts and replace what is stored. On
/// any failure the rows stored before stay.
fn fetch_sf_contracts(deps: Deps) -> Result(String, String) {
  case config.get("VINDOR_SF_CONTRACTS_URL") {
    Error(Nil) | Ok("") -> Ok("skipped: VINDOR_SF_CONTRACTS_URL is not set")
    Ok(url) -> {
      use #(rows, as_of) <- result.try(sf_contracts.pull(url, clock.today()))
      use conn <- result.try(
        db.open(deps.db_path) |> result.map_error(fn(e) { e.message }),
      )
      let stored = sf_contracts.store(conn, rows, as_of)
      let _ = sqlight.close(conn)
      stored
      |> result.map_error(fn(e) { e.message })
      |> result.replace(
        int.to_string(list.length(rows)) <> " rows, data as of " <> as_of,
      )
    }
  }
}

/// Store what is new for the members who follow an entry. Without a graph
/// file the awards are left out, not failed.
fn follower_news(deps: Deps) -> Result(String, String) {
  use conn <- result.try(
    db.open(deps.db_path) |> result.map_error(fn(e) { e.message }),
  )
  let stored = news.refresh(conn, graph.path(), clock.today())
  let _ = sqlight.close(conn)
  use count <- result.map(stored |> result.map_error(fn(e) { e.message }))
  int.to_string(count) <> " new for followers"
}

/// Build the open candidates from the contract graph. On any failure the
/// rows built before stay.
fn build_candidates(deps: Deps) -> Result(String, String) {
  let graph_path = graph.path()
  case simplifile.is_file(graph_path) {
    Ok(True) -> {
      use conn <- result.try(
        db.open(deps.db_path) |> result.map_error(fn(e) { e.message }),
      )
      let built = candidates.build(conn, graph_path, clock.today())
      let _ = sqlight.close(conn)
      use count <- result.map(built)
      int.to_string(count) <> " candidates"
    }
    _ -> Ok("skipped: no contract graph at " <> graph_path)
  }
}

/// Run the owner's alert, when this run is configured to. Skipped, not
/// failed, while `VINDOR_DAILY_ALERT` is not set (or the copy is read-only).
fn send_alert(deps: Deps) -> Result(String, String) {
  case deps.alert {
    False -> Ok("skipped: VINDOR_DAILY_ALERT is not set")
    True -> {
      use conn <- result.try(
        db.open(deps.db_path) |> result.map_error(fn(e) { e.message }),
      )
      let outcome =
        alert.run(
          conn,
          deps.model,
          jev.env_key(),
          deps.db_path,
          mailer.config(),
          clock.now(),
          clock.today(),
        )
      let _ = sqlight.close(conn)
      case outcome {
        alert.NotSent(why) -> Error(why)
        outcome -> Ok(alert.describe(outcome))
      }
    }
  }
}

fn last_line(output: String) -> String {
  output
  |> string.trim
  |> string.split("\n")
  |> list.last
  |> result.unwrap("")
}

/// Run `work` in a process of its own and wait for it. A crash comes back
/// as a failed step with the reason.
pub fn step(name: String, work: fn() -> Result(String, String)) -> Step {
  io.println("refresh: " <> name)
  let started = timestamp.system_time()
  let reply = process.new_subject()
  let pid = process.spawn_unlinked(fn() { process.send(reply, work()) })
  let monitor = process.monitor(pid)
  let outcome =
    process.new_selector()
    |> process.select(reply)
    |> process.select_specific_monitor(monitor, fn(down) {
      Error("crashed: " <> string.slice(string.inspect(down.reason), 0, 300))
    })
    |> process.selector_receive_forever
  process.demonitor_process(monitor)
  let ms = since_ms(started)
  case outcome {
    Ok(summary) -> Step(name:, ok: True, ms:, summary:)
    Error(why) -> Step(name:, ok: False, ms:, summary: why)
  }
}

fn since_ms(started: Timestamp) -> Int {
  timestamp.difference(started, timestamp.system_time())
  |> duration.to_milliseconds
}

@external(erlang, "vindor_refresh_ffi", "run_script")
fn run_script(script: String) -> Result(String, #(Int, String))

// --- the schedule --------------------------------------------------------------

/// The first 06:15 New York time strictly after `now`.
pub fn next_run(now: Timestamp) -> Timestamp {
  let #(today, _) = timestamp.to_calendar(now, calendar.utc_offset)
  [-1, 0, 1, 2]
  |> list.map(fn(days) { run_on(add_days(today, days)) })
  |> list.filter(fn(t) { timestamp.compare(t, now) == order.Gt })
  |> list.reduce(fn(a, b) {
    case timestamp.compare(a, b) {
      order.Gt -> b
      _ -> a
    }
  })
  // Unreachable: two days ahead is always later than now.
  |> result.unwrap(timestamp.add(now, duration.hours(24)))
}

/// 06:15 New York time on `date`, as an instant.
pub fn run_on(date: Date) -> Timestamp {
  timestamp.from_calendar(date:, time: at, offset: new_york_offset(date))
}

/// New York's offset from UTC at 06:15 on `date`: daylight time (-4 h) from
/// the second Sunday of March to the first Sunday of November, standard
/// time (-5 h) otherwise. The clocks change at 02:00, so by 06:15 on either
/// Sunday the new offset holds.
pub fn new_york_offset(date: Date) -> Duration {
  let starts = nth_sunday(date.year, calendar.March, 2)
  let ends = nth_sunday(date.year, calendar.November, 1)
  let summer =
    calendar.naive_date_compare(date, starts) != order.Lt
    && calendar.naive_date_compare(date, ends) == order.Lt
  case summer {
    True -> duration.hours(-4)
    False -> duration.hours(-5)
  }
}

/// The `n`th Sunday of a month.
fn nth_sunday(year: Int, month: calendar.Month, n: Int) -> Date {
  let first = Date(year, month, 1)
  let to_sunday = case calendar.day_of_week(first) {
    calendar.Sunday -> 0
    calendar.Monday -> 6
    calendar.Tuesday -> 5
    calendar.Wednesday -> 4
    calendar.Thursday -> 3
    calendar.Friday -> 2
    calendar.Saturday -> 1
  }
  Date(year, month, 1 + to_sunday + 7 * { n - 1 })
}

fn add_days(date: Date, days: Int) -> Date {
  let noon = calendar.TimeOfDay(12, 0, 0, 0)
  timestamp.from_calendar(date:, time: noon, offset: calendar.utc_offset)
  |> timestamp.add(duration.hours(24 * days))
  |> timestamp.to_calendar(calendar.utc_offset)
  |> fn(pair) { pair.0 }
}
