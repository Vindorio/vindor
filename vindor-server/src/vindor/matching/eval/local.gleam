//// `make eval-local`: does a model on this computer clear the E4 threshold
//// as tier 2 of the tier engine? (`docs/prd/model-evals.md`, T366.)
////
//// The fixed prompt set is E1's 200 name pairs (`priv/eval/names.jsonl`),
//// asked exactly as `make eval-names` asks them, so the two share cached
//// answers. Each model in `VINDOR_LOCAL_MODELS` (Gemma 4 E2B and Qwen3.5
//// 4B) answers every pair as the one tier of a real `tier_engine.decide`
//// race (`vindor/matching/local_tier`), at the engine's configured
//// threshold (`VINDOR_TIER_THRESHOLD`, or its default). The engine logs its
//// decision for each pair in `tier_runs`; this eval adds one row per pair
//// to `local_tier_evals`: the answer, whether the engine kept it, whether
//// it was right, how long the model took and whether that was a real call
//// or a cached one. Both tables live in the app database (`VINDOR_DB`).
////
//// A model clears the threshold when, as the first tier with nothing
//// behind it, the answers it keeps leave final accuracy at 95% or more
//// (every pair handed on counted right, the most any second tier could
//// give) and it hands on 20% or fewer: the same rule `make eval-names`
//// uses to pick a threshold. The report also names the lowest threshold of
//// E4's sweep at which each model would clear. `docs/eval-report-local.md`
//// is written from the latest run.

import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import simplifile
import sqlight.{type Connection}
import vindor/config
import vindor/db
import vindor/matching/eval/names.{type Pair, Reading}
import vindor/matching/local_model
import vindor/matching/local_tier
import vindor/matching/tier_engine.{Chosen, NoneCleared}
import wisp

/// The tier a local model takes in the engine (`docs/prd/model-evals.md`).
pub const tier = 2

/// How long one race waits for its tier: room for Ollama to swap a model
/// onto the card (16-30 s cold) and answer.
pub const timeout = 180_000

// --- the log --------------------------------------------------------------------

pub const schema = "
create table if not exists local_tier_evals (
  id integer primary key autoincrement,
  eval_id text not null, model text not null, run_id text not null,
  a text not null, b text not null, kind text not null default '',
  expect integer not null, answered integer not null, p real not null,
  kept integer not null, value text not null, score real not null,
  right integer not null, ms integer not null, fresh integer not null,
  threshold real not null);
create index if not exists local_tier_evals_of on local_tier_evals (eval_id, model);
"

/// One pair, one model: what it said, what the engine did with it.
pub type Row {
  Row(
    eval_id: String,
    model: String,
    /// The engine run (`tier_runs.run_id`) that decided this pair.
    run_id: String,
    a: String,
    b: String,
    kind: String,
    expect: Bool,
    /// Whether the model gave a number at all. `p` is 0.5 when it did not.
    answered: Bool,
    /// The model's probability that the two names are the same entity.
    p: Float,
    /// Whether the engine kept the answer (it cleared the threshold).
    kept: Bool,
    value: String,
    score: Float,
    right: Bool,
    ms: Int,
    /// A real call to the model, not an answer read from the cache.
    fresh: Bool,
    threshold: Float,
  )
}

pub fn record(conn: Connection, row: Row) -> Result(Nil, sqlight.Error) {
  sqlight.query(
    "insert into local_tier_evals
       (eval_id, model, run_id, a, b, kind, expect, answered, p, kept, value,
        score, right, ms, fresh, threshold)
     values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    on: conn,
    with: [
      sqlight.text(row.eval_id),
      sqlight.text(row.model),
      sqlight.text(row.run_id),
      sqlight.text(row.a),
      sqlight.text(row.b),
      sqlight.text(row.kind),
      sqlight.bool(row.expect),
      sqlight.bool(row.answered),
      sqlight.float(row.p),
      sqlight.bool(row.kept),
      sqlight.text(row.value),
      sqlight.float(row.score),
      sqlight.bool(row.right),
      sqlight.int(row.ms),
      sqlight.bool(row.fresh),
      sqlight.float(row.threshold),
    ],
    expecting: decode.success(Nil),
  )
  |> result.replace(Nil)
}

/// Every row of one eval run, in the order they were written.
pub fn rows(
  conn: Connection,
  eval_id: String,
) -> Result(List(Row), sqlight.Error) {
  sqlight.query(
    "select eval_id, model, run_id, a, b, kind, expect, answered, p, kept,
       value, score, right, ms, fresh, threshold
     from local_tier_evals where eval_id = ? order by id",
    on: conn,
    with: [sqlight.text(eval_id)],
    expecting: {
      use eval_id <- decode.field(0, decode.string)
      use model <- decode.field(1, decode.string)
      use run_id <- decode.field(2, decode.string)
      use a <- decode.field(3, decode.string)
      use b <- decode.field(4, decode.string)
      use kind <- decode.field(5, decode.string)
      use expect <- decode.field(6, sqlight.decode_bool())
      use answered <- decode.field(7, sqlight.decode_bool())
      use p <- decode.field(8, decode.float)
      use kept <- decode.field(9, sqlight.decode_bool())
      use value <- decode.field(10, decode.string)
      use score <- decode.field(11, decode.float)
      use right <- decode.field(12, sqlight.decode_bool())
      use ms <- decode.field(13, decode.int)
      use fresh <- decode.field(14, sqlight.decode_bool())
      use threshold <- decode.field(15, decode.float)
      decode.success(Row(
        eval_id:,
        model:,
        run_id:,
        a:,
        b:,
        kind:,
        expect:,
        answered:,
        p:,
        kept:,
        value:,
        score:,
        right:,
        ms:,
        fresh:,
        threshold:,
      ))
    },
  )
}

/// The count and mean milliseconds of every real call `model` has made in
/// any run of this eval: a rerun reads answers from the cache, which says
/// nothing about the model's speed.
pub fn fresh_latency(
  conn: Connection,
  model: String,
) -> Result(#(Int, Float), sqlight.Error) {
  sqlight.query(
    "select count(*), coalesce(avg(ms), 0.0) from local_tier_evals
     where model = ? and fresh = 1",
    on: conn,
    with: [sqlight.text(model)],
    expecting: {
      use n <- decode.field(0, decode.int)
      use mean <- decode.field(1, decode.float)
      decode.success(#(n, mean))
    },
  )
  |> result.map(fn(found) {
    case found {
      [one] -> one
      _ -> #(0, 0.0)
    }
  })
}

// --- the scores -------------------------------------------------------------------

pub type Summary {
  Summary(
    model: String,
    n: Int,
    answered: Int,
    /// Right over every pair; a pair with no answer counts as wrong.
    right: Int,
    /// What the engine did at the configured threshold.
    threshold: Float,
    kept: Int,
    kept_right: Int,
    /// Real calls this run, and their mean milliseconds (`main` falls
    /// back to earlier runs' real calls when this one made none).
    fresh: Int,
    mean_ms: Float,
    /// The lowest threshold of E4's sweep at which this model would clear.
    lowest: Option(Float),
  )
}

/// One model's scores from its rows of one run.
pub fn summarise(model: String, rows: List(Row), threshold: Float) -> Summary {
  let fresh = list.filter(rows, fn(row) { row.fresh })
  let judged =
    list.map(rows, fn(row) {
      #(
        names.Pair(
          a: row.a,
          b: row.b,
          expect: row.expect,
          kind: row.kind,
          sample: False,
          checked: False,
        ),
        Reading(a: row.a, b: row.b, p: row.p, tokens: 0, ms: row.ms),
      )
    })
  let lowest =
    names.sweep(judged, None)
    |> names.choose_threshold
    |> option.from_result
    |> option.map(fn(step) { step.threshold })
  Summary(
    model:,
    n: list.length(rows),
    answered: list.count(rows, fn(row) { row.answered }),
    right: list.count(rows, fn(row) { row.right }),
    threshold:,
    kept: list.count(rows, fn(row) { row.kept }),
    kept_right: list.count(rows, fn(row) { row.kept && row.right }),
    fresh: list.length(fresh),
    mean_ms: mean(list.map(fresh, fn(row) { int.to_float(row.ms) })),
    lowest:,
  )
}

pub fn accuracy(summary: Summary) -> Float {
  ratio(summary.right, summary.n)
}

/// The share of pairs the engine handed on: it did not keep the answer.
pub fn handed_on(summary: Summary) -> Float {
  ratio(summary.n - summary.kept, summary.n)
}

/// Accuracy over every pair if each one handed on came back right.
pub fn final_accuracy(summary: Summary) -> Float {
  ratio(summary.kept_right + summary.n - summary.kept, summary.n)
}

/// Whether the model clears the configured threshold as tier 2: final
/// accuracy at the bar or above, and no more than the escalation bar handed on.
pub fn clears(summary: Summary) -> Bool {
  summary.n > 0
  && final_accuracy(summary) >=. names.accuracy_bar
  && handed_on(summary) <=. names.escalation_bar
}

fn mean(values: List(Float)) -> Float {
  case values {
    [] -> 0.0
    _ -> float.sum(values) /. int.to_float(list.length(values))
  }
}

fn ratio(part: Int, whole: Int) -> Float {
  case whole {
    0 -> 0.0
    _ -> int.to_float(part) /. int.to_float(whole)
  }
}

// --- one pair ---------------------------------------------------------------------

/// The user message E1 sends for a pair, the same as `names.local_body`'s.
pub fn user_text(pair: Pair) -> String {
  "A: " <> pair.a <> "\nB: " <> pair.b
}

/// Ask `model` about one pair, then let the engine decide on it with that
/// model as its one tier, and say what happened.
pub fn judge(
  app: Connection,
  url: String,
  model: String,
  eval_id: String,
  index: Int,
  pair: Pair,
  threshold: tier_engine.Threshold,
) -> Row {
  let user = user_text(pair)
  let body =
    local_model.chat_body(
      model,
      local_tier.max_tokens,
      names.local_system,
      user,
    )
  let fresh = !local_model.is_cached(app, url, body)
  // The timed call: a fresh one goes to the model and fills the cache, so
  // the engine's tier below reads the same answer back for free.
  let started = timestamp.system_time()
  let asked =
    local_model.ask(
      app,
      url,
      model,
      local_tier.max_tokens,
      names.local_system,
      user,
    )
  let ms =
    timestamp.difference(started, timestamp.system_time())
    |> duration.to_milliseconds
  let #(answered, p) = case asked {
    Ok(local_model.Answer(score: Ok(p), ..)) -> #(True, p)
    _ -> #(False, 0.5)
  }
  let run_id =
    "eval-local:" <> eval_id <> ":" <> model <> ":" <> int.to_string(index)
  let decided =
    tier_engine.decide(
      tier_engine.log(app, run_id),
      [local_tier.yes_no(app, url, model, tier, names.local_system, user)],
      threshold,
      timeout,
    )
  let fallback = local_tier.to_answer(tier, p)
  let #(kept, answer) = case decided {
    Ok(Some(Chosen(answer))) -> #(True, answer)
    Ok(Some(NoneCleared)) | Ok(None) | Error(_) -> #(False, fallback)
  }
  Row(
    eval_id:,
    model:,
    run_id:,
    a: pair.a,
    b: pair.b,
    kind: pair.kind,
    expect: pair.expect,
    answered:,
    p:,
    kept:,
    value: case answered {
      True -> answer.value
      False -> local_tier.unanswered
    },
    score: case answered {
      True -> answer.score
      False -> 0.0
    },
    right: answered && names.says_same(p) == pair.expect,
    ms:,
    fresh: fresh && answered,
    threshold: threshold.score,
  )
}

// --- the report -------------------------------------------------------------------

/// `docs/eval-report-local.md`, from one run's summaries.
pub fn report(eval_id: String, pairs: Int, summaries: List(Summary)) -> String {
  let threshold = case summaries {
    [first, ..] -> first.threshold
    [] -> tier_engine.default_threshold
  }
  let rows =
    list.map(summaries, fn(s) {
      "| "
      <> s.model
      <> " | "
      <> int.to_string(s.answered)
      <> "/"
      <> int.to_string(s.n)
      <> " | "
      <> names.percent(accuracy(s))
      <> " | "
      <> int.to_string(s.kept_right)
      <> "/"
      <> int.to_string(s.kept)
      <> " | "
      <> names.percent(handed_on(s))
      <> " | "
      <> names.percent(final_accuracy(s))
      <> " | "
      <> case s.fresh {
        0 -> "cached"
        n -> names.fixed(s.mean_ms, 0) <> " (" <> int.to_string(n) <> " calls)"
      }
      <> " | "
      <> case s.lowest {
        Some(t) -> names.fixed(t, 2)
        None -> "none"
      }
      <> " | "
      <> case clears(s) {
        True -> "yes"
        False -> "no"
      }
      <> " |"
    })
  let cleared = list.filter(summaries, clears)
  let verdict = case cleared {
    [] ->
      "No local model clears the threshold. Tier 2 stays empty; nothing changes in the app."
    _ ->
      "Clears the threshold: "
      <> string.join(list.map(cleared, fn(s) { s.model }), ", ")
      <> "."
  }
  string.join(
    [
      "# Eval report: local models as tier 2",
      "Written by `make eval-local` (`vindor/matching/eval/local`). The rules are in [`prd/model-evals.md`](prd/model-evals.md); E1 and the E4 sweep for every contender are in [`eval-report.md`](eval-report.md).",
      "Run `"
        <> eval_id
        <> "`: "
        <> int.to_string(pairs)
        <> " pairs from `vindor-server/priv/eval/names.jsonl`, each asked of every model as the one tier of a `tier_engine.decide` race at threshold "
        <> names.fixed(threshold, 2)
        <> ". Every pair's answer is in the `local_tier_evals` table of the app database (`VINDOR_DB`), and every engine decision in `tier_runs`.",
      "| Model | Answered | Accuracy | Kept right | Handed on | Final accuracy | Mean ms (real calls) | Lowest threshold that clears | Clears "
        <> names.fixed(threshold, 2)
        <> " |\n|---|---|---|---|---|---|---|---|---|\n"
        <> string.join(rows, "\n"),
      "Accuracy counts a pair with no answer as wrong. The engine keeps an answer when the model's confidence (its probability or one minus it, whichever is larger) reaches the threshold and hands on the rest. Final accuracy counts every pair handed on as right, the most a later tier could give. A model clears at final accuracy of "
        <> names.percent(names.accuracy_bar)
        <> " or more with "
        <> names.percent(names.escalation_bar)
        <> " or less handed on. Mean ms is over real calls to the model: this run's, or when a rerun read every answer from the cache, every earlier run's in `local_tier_evals`.",
      verdict,
    ],
    "\n\n",
  )
  <> "\n"
}

// --- the run ----------------------------------------------------------------------

pub fn main() -> Nil {
  let url = case names.env("VINDOR_LOCAL_ENDPOINT") {
    Some(url) -> url
    None -> {
      io.println(
        "VINDOR_LOCAL_ENDPOINT not set (try http://127.0.0.1:11434/v1/chat/completions)",
      )
      panic as "VINDOR_LOCAL_ENDPOINT not set"
    }
  }
  let models = case names.env("VINDOR_LOCAL_MODELS") {
    Some(text) -> local_tier.model_names(text)
    None -> []
  }
  case models {
    [] -> {
      io.println("VINDOR_LOCAL_MODELS not set (try gemma4:e2b,qwen3.5:4b)")
      panic as "VINDOR_LOCAL_MODELS not set"
    }
    _ -> Nil
  }
  case local_model.health(url, models) {
    Ok(Nil) -> Nil
    Error(reason) -> {
      io.println("model server not healthy: " <> reason)
      panic as "model server not healthy"
    }
  }

  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(pairs) = names.read_pairs(priv <> "/eval/names.jsonl")
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let assert Ok(app) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(app)
  let assert Ok(Nil) = sqlight.exec(schema, app)
  let threshold = tier_engine.threshold_from_env(config.get)
  let eval_id =
    timestamp.system_time()
    |> timestamp.to_rfc3339(duration.seconds(0))

  io.println(
    "eval-local "
    <> eval_id
    <> ": "
    <> int.to_string(list.length(pairs))
    <> " pairs, threshold "
    <> names.fixed(threshold.score, 2)
    <> ", "
    <> url,
  )
  // One model at a time: only one fits on the card, and alternating would
  // make Ollama swap them on every pair.
  let summaries =
    list.map(models, fn(model) {
      io.print(names.pad(model, 16))
      list.index_map(pairs, fn(pair, index) {
        let row = judge(app, url, model, eval_id, index, pair, threshold)
        let assert Ok(Nil) = record(app, row)
        case index % 20 {
          19 -> io.print(".")
          _ -> Nil
        }
      })
      let assert Ok(written) = rows(app, eval_id)
      let mine = list.filter(written, fn(row) { row.model == model })
      let summary = case summarise(model, mine, threshold.score) {
        // Every answer came from the cache: time the model by the real
        // calls earlier runs made instead.
        Summary(fresh: 0, ..) as summary ->
          case fresh_latency(app, model) {
            Ok(#(n, mean_ms)) -> Summary(..summary, fresh: n, mean_ms:)
            Error(_) -> summary
          }
        summary -> summary
      }
      io.println(
        " "
        <> names.percent(accuracy(summary))
        <> " right, kept "
        <> int.to_string(summary.kept)
        <> ", final "
        <> names.percent(final_accuracy(summary))
        <> ", "
        <> case summary.fresh {
          0 -> "all cached"
          n ->
            names.fixed(summary.mean_ms, 0)
            <> " ms over "
            <> int.to_string(n)
            <> " calls"
        }
        <> ", clears: "
        <> case clears(summary) {
          True -> "yes"
          False -> "no"
        },
      )
      summary
    })
  let text = report(eval_id, list.length(pairs), summaries)
  let assert Ok(Nil) = simplifile.write("../docs/eval-report-local.md", text)
  io.println("wrote docs/eval-report-local.md")
}
