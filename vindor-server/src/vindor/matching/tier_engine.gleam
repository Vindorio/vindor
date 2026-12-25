//// The model-tier engine (`docs/prd/model-evals.md`): tiers 1, 2 and 3
//// race to answer the same question, and the engine keeps the first
//// answer that scores at or above the escalation threshold ("E4"). A tier
//// is a plain function, `fn() -> Answer`, so this module never calls a
//// model itself; the concrete backends (Jev, a local model, a hosted LLM)
//// are passed in by whoever asks a question.
////
//// The engine is a `waggle` run (`docs/roadmap.md`, "Built on our own
//// libraries", decided 2026-12-11): the race keeps one event, the chosen
//// answer or that none cleared the bar, and its log is a SQLite table
//// (`tier_runs`), a read/write pair implementing `waggle.Log`.

import gleam/dynamic/decode
import gleam/float
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import sqlight.{type Connection}
import vindor/config
import waggle.{type Logged, Logged}

// --- answers and the run's state ----------------------------------------------

/// One tier's answer: which tier produced it, how sure it is (0.0 to 1.0,
/// Jev-style), and the decision as plain text. A caller whose decision is
/// not already a string encodes it first (JSON, as `vindor/pursuit` does
/// for its own log).
pub type Answer {
  Answer(tier: Int, score: Float, value: String)
}

/// What the run's log keeps: the answer the race accepted, or that every
/// tier fell short of the threshold.
pub type Event {
  Chosen(Answer)
  NoneCleared
}

/// The run's state is just its one event, once there is one.
pub type State =
  Option(Event)

/// Fold an event into the state. Pure, as a run's `apply` must be: the
/// race already decided which answer to keep before this ever runs.
pub fn apply(_state: State, event: Event) -> State {
  Some(event)
}

// --- the escalation threshold (E4) --------------------------------------------

/// The lowest score a tier's answer must clear to be kept without trying
/// the rest of the tiers. Always a config value passed into `decide`,
/// never a literal inside this module.
pub type Threshold {
  Threshold(score: Float)
}

pub fn threshold(score: Float) -> Threshold {
  Threshold(score)
}

/// `VINDOR_TIER_THRESHOLD`, or this default, if the eval hasn't picked one
/// or the environment doesn't set it. Provisional: `docs/prd/model-evals.md`
/// ("E4") sweeps 0.60 to 0.95 and has not picked a value yet — no
/// contender clears the eval's bar as of 2026-12-22 (`docs/roadmap.md`).
pub const default_threshold = 0.8

pub fn threshold_from_env(env: config.Env) -> Threshold {
  config.lookup(env, "VINDOR_TIER_THRESHOLD")
  |> result.try(fn(text) { float.parse(text) })
  |> result.unwrap(default_threshold)
  |> threshold
}

// --- the race --------------------------------------------------------------

/// Run `tiers` (tier 1 first, then 2, then 3) as a `waggle.race`: every
/// tier is called at once, and the first answer that scores at or above
/// `threshold` wins, cancelling the rest. If every tier's answer falls
/// short, or none finishes within `timeout` ms, the run keeps
/// `NoneCleared` instead.
///
/// `log` is this run's SQLite-backed log (`log`, below); each caller
/// opens its own, keyed by whatever tells its runs apart.
pub fn decide(
  log: waggle.Log(Event),
  tiers: List(fn() -> Answer),
  threshold: Threshold,
  timeout: Int,
) -> Result(State, waggle.RunError) {
  use run <- result.try(waggle.start(log, None, apply))
  let candidates = list.map(tiers, fn(tier) { fn() { Chosen(tier()) } })
  let accept = fn(event: Event) {
    case event {
      Chosen(answer) -> answer.score >=. threshold.score
      NoneCleared -> False
    }
  }
  let work =
    waggle.race_with(
      run,
      candidates,
      accept,
      waggle.options()
        |> waggle.timeout(timeout)
        |> waggle.on_failure(fn(_failure) { NoneCleared }),
    )
  let _ = waggle.await(work, timeout + 1000)
  waggle.snapshot(run)
}

// --- the run's log, as a SQLite table ----------------------------------------

pub const schema = "
create table if not exists tier_runs (
  id integer primary key autoincrement,
  run_id text not null, event_id text not null, at integer not null,
  n integer not null, kind text not null,
  tier integer not null default 0, score real not null default 0,
  value text not null default '');
create index if not exists tier_runs_of on tier_runs (run_id, n);
"

type Row {
  Row(
    event_id: String,
    at: Int,
    n: Int,
    kind: String,
    tier: Int,
    score: Float,
    value: String,
  )
}

fn rows(conn: Connection, run_id: String) -> Result(List(Row), sqlight.Error) {
  sqlight.query(
    "select event_id, at, n, kind, tier, score, value
     from tier_runs where run_id = ? order by n",
    on: conn,
    with: [sqlight.text(run_id)],
    expecting: {
      use event_id <- decode.field(0, decode.string)
      use at <- decode.field(1, decode.int)
      use n <- decode.field(2, decode.int)
      use kind <- decode.field(3, decode.string)
      use tier <- decode.field(4, decode.int)
      use score <- decode.field(5, decode.float)
      use value <- decode.field(6, decode.string)
      decode.success(Row(event_id:, at:, n:, kind:, tier:, score:, value:))
    },
  )
}

fn to_event(row: Row) -> Event {
  case row.kind {
    "chosen" ->
      Chosen(Answer(tier: row.tier, score: row.score, value: row.value))
    _ -> NoneCleared
  }
}

fn of_event(event: Event) -> #(String, Int, Float, String) {
  case event {
    Chosen(answer) -> #("chosen", answer.tier, answer.score, answer.value)
    NoneCleared -> #("none_cleared", 0, 0.0, "")
  }
}

/// A tier run's history as a waggle log, kept in the `tier_runs` table.
/// Each run has its own `run_id`, so many runs can share one database.
pub fn log(conn: Connection, run_id: String) -> waggle.Log(Event) {
  waggle.new_log(
    read: fn() {
      rows(conn, run_id)
      |> result.map(fn(rows) {
        waggle.Contents(
          events: list.map(rows, fn(row) {
            Logged(id: row.event_id, at: row.at, n: row.n, event: to_event(row))
          }),
          skipped: [],
        )
      })
      |> result.map_error(fn(e) { waggle.ReadFailed(e.message) })
    },
    write: fn(logged: Logged(Event)) {
      let #(kind, tier, score, value) = of_event(logged.event)
      sqlight.query(
        "insert into tier_runs
           (run_id, event_id, at, n, kind, tier, score, value)
         values (?, ?, ?, ?, ?, ?, ?, ?)",
        on: conn,
        with: [
          sqlight.text(run_id),
          sqlight.text(logged.id),
          sqlight.int(logged.at),
          sqlight.int(logged.n),
          sqlight.text(kind),
          sqlight.int(tier),
          sqlight.float(score),
          sqlight.text(value),
        ],
        expecting: decode.success(Nil),
      )
      |> result.replace(Nil)
      |> result.map_error(fn(e) { waggle.WriteFailed(e.message) })
    },
  )
}
