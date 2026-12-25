//// `make eval-local` (`vindor/matching/eval/local`, T366): the log, the
//// scores and the report, with replies seeded in the cache so nothing here
//// calls a model.

import gleam/list
import gleam/option.{None}
import gleam/string
import sqlight
import vindor/db
import vindor/matching/eval/local.{type Row, Row}
import vindor/matching/eval/names
import vindor/matching/local_model
import vindor/matching/local_tier
import vindor/matching/tier_engine
import waggle

const url = "http://127.0.0.1:1/v1/chat/completions"

fn row(model: String, kept: Bool, right: Bool, ms: Int, fresh: Bool) -> Row {
  Row(
    eval_id: "e1",
    model:,
    run_id: "r",
    a: "ACME INC",
    b: "ACME",
    kind: "spelling",
    expect: True,
    answered: True,
    p: case kept, right {
      True, True -> 0.95
      True, False -> 0.05
      False, True -> 0.6
      False, False -> 0.4
    },
    kept:,
    value: "yes",
    score: 0.95,
    right:,
    ms:,
    fresh:,
    threshold: 0.8,
  )
}

fn open() -> sqlight.Connection {
  let assert Ok(conn) = sqlight.open(":memory:")
  let assert Ok(Nil) = db.migrate(conn)
  let assert Ok(Nil) = sqlight.exec(local.schema, conn)
  conn
}

pub fn a_row_is_written_to_the_log_and_read_back_test() {
  let conn = open()
  let written = row("gemma4:e2b", True, True, 300, True)
  let assert Ok(Nil) = local.record(conn, written)
  let assert Ok(Nil) = local.record(conn, Row(..written, eval_id: "e2"))

  assert local.rows(conn, "e1") == Ok([written])
}

pub fn latency_counts_only_real_calls_test() {
  let conn = open()
  let assert Ok(Nil) = local.record(conn, row("m", True, True, 300, True))
  let assert Ok(Nil) = local.record(conn, row("m", True, True, 500, True))
  let assert Ok(Nil) = local.record(conn, row("m", True, True, 1, False))

  assert local.fresh_latency(conn, "m") == Ok(#(2, 400.0))
  assert local.fresh_latency(conn, "other") == Ok(#(0, 0.0))
}

pub fn a_model_that_keeps_enough_and_is_right_clears_test() {
  let rows =
    list.flatten([
      list.repeat(row("m", True, True, 300, True), 9),
      [row("m", False, False, 300, True)],
    ])
  let summary = local.summarise("m", rows, 0.8)

  assert summary.kept == 9
  assert summary.kept_right == 9
  assert local.handed_on(summary) == 0.1
  assert local.final_accuracy(summary) == 1.0
  assert local.clears(summary)
  assert summary.mean_ms == 300.0
}

pub fn a_model_that_keeps_wrong_answers_does_not_clear_test() {
  let rows =
    list.flatten([
      list.repeat(row("m", True, True, 300, True), 8),
      list.repeat(row("m", True, False, 300, True), 2),
    ])
  let summary = local.summarise("m", rows, 0.8)

  assert local.final_accuracy(summary) == 0.8
  assert !local.clears(summary)
  assert summary.lowest == None
}

pub fn a_model_that_hands_on_too_much_does_not_clear_test() {
  let rows =
    list.flatten([
      list.repeat(row("m", True, True, 300, True), 7),
      list.repeat(row("m", False, True, 300, True), 3),
    ])
  let summary = local.summarise("m", rows, 0.8)

  assert local.final_accuracy(summary) == 1.0
  assert local.handed_on(summary) == 0.3
  assert !local.clears(summary)
}

pub fn judge_asks_once_then_lets_the_engine_decide_test() {
  let conn = open()
  let pair =
    names.Pair(
      a: "ACME INC",
      b: "ACME",
      expect: True,
      kind: "spelling",
      sample: False,
      checked: False,
    )
  let body =
    local_model.chat_body(
      "gemma4:e2b",
      local_tier.max_tokens,
      names.local_system,
      local.user_text(pair),
    )
  db.cache(
    conn,
    local_model.cache_key(url, body),
    "{\"choices\":[{\"message\":{\"content\":\"97\"}}]}",
  )

  let judged =
    local.judge(
      conn,
      url,
      "gemma4:e2b",
      "e1",
      0,
      pair,
      tier_engine.threshold(0.8),
    )

  assert judged.answered
  assert judged.p == 0.97
  assert judged.kept
  assert judged.value == "yes"
  assert judged.right
  assert !judged.fresh
  let assert Ok([logged]) = waggle.read(tier_engine.log(conn, judged.run_id))
  assert logged.event
    == tier_engine.Chosen(tier_engine.Answer(tier: 2, score: 0.97, value: "yes"))
}

pub fn a_pair_the_model_cannot_answer_is_handed_on_and_wrong_test() {
  let conn = open()
  let pair =
    names.Pair(
      a: "X",
      b: "Y",
      expect: False,
      kind: "random",
      sample: False,
      checked: False,
    )

  let judged =
    local.judge(
      conn,
      url,
      "gemma4:e2b",
      "e1",
      0,
      pair,
      tier_engine.threshold(0.8),
    )

  assert !judged.answered
  assert !judged.kept
  assert !judged.right
  assert judged.value == local_tier.unanswered
}

pub fn the_report_names_the_models_that_clear_test() {
  let clears =
    local.summarise(
      "gemma4:e2b",
      list.repeat(row("gemma4:e2b", True, True, 300, True), 10),
      0.8,
    )
  let fails =
    local.summarise(
      "qwen3.5:4b",
      list.repeat(row("qwen3.5:4b", True, False, 700, True), 10),
      0.8,
    )

  let text = local.report("e1", 10, [clears, fails])
  assert string.contains(text, "Clears the threshold: gemma4:e2b.")
  assert string.contains(text, "| qwen3.5:4b |")

  let none = local.report("e1", 10, [fails])
  assert string.contains(none, "No local model clears the threshold.")
}
