//// A model on this computer as a tier of the engine
//// (`vindor/matching/local_tier`, T366). Replies are seeded in the cache,
//// so nothing here calls a model.

import gleam/option.{Some}
import sqlight
import vindor/db
import vindor/matching/local_model
import vindor/matching/local_tier
import vindor/matching/tier_engine.{Answer, Chosen, NoneCleared}
import waggle

const url = "http://127.0.0.1:1/v1/chat/completions"

const system = "Reply with a number from 0 to 100."

fn seed(conn, model: String, user: String, reply: String) -> Nil {
  let body = local_model.chat_body(model, local_tier.max_tokens, system, user)
  db.cache(
    conn,
    local_model.cache_key(url, body),
    "{\"choices\":[{\"message\":{\"content\":\"" <> reply <> "\"}}]}",
  )
}

pub fn a_probability_becomes_how_sure_the_tier_is_either_way_test() {
  assert local_tier.to_answer(2, 0.9)
    == Answer(tier: 2, score: 0.9, value: "yes")
  assert local_tier.to_answer(2, 0.25)
    == Answer(tier: 2, score: 0.75, value: "no")
  assert local_tier.to_answer(2, 0.5)
    == Answer(tier: 2, score: 0.5, value: "yes")
}

pub fn a_sure_local_answer_is_kept_by_the_engine_and_logged_test() {
  use conn <- sqlight.with_connection(":memory:")
  let assert Ok(Nil) = db.migrate(conn)
  seed(conn, "gemma4:e2b", "A: ACME INC\nB: ACME", "8")
  let tier =
    local_tier.yes_no(
      conn,
      url,
      "gemma4:e2b",
      2,
      system,
      "A: ACME INC\nB: ACME",
    )

  let assert Ok(Some(Chosen(answer))) =
    tier_engine.decide(
      tier_engine.log(conn, "local-1"),
      [tier],
      tier_engine.threshold(0.8),
      5000,
    )

  assert answer == Answer(tier: 2, score: 0.92, value: "no")
  let assert Ok([logged]) = waggle.read(tier_engine.log(conn, "local-1"))
  assert logged.event == Chosen(answer)
}

pub fn an_unsure_local_answer_is_handed_on_test() {
  use conn <- sqlight.with_connection(":memory:")
  let assert Ok(Nil) = db.migrate(conn)
  seed(conn, "qwen3.5:4b", "A: ACME\nB: ACME SYSTEMS", "60")
  let tier =
    local_tier.yes_no(
      conn,
      url,
      "qwen3.5:4b",
      2,
      system,
      "A: ACME\nB: ACME SYSTEMS",
    )

  let assert Ok(Some(NoneCleared)) =
    tier_engine.decide(
      tier_engine.log(conn, "local-2"),
      [tier],
      tier_engine.threshold(0.8),
      5000,
    )
}

pub fn a_model_that_cannot_be_reached_never_clears_test() {
  use conn <- sqlight.with_connection(":memory:")
  let assert Ok(Nil) = db.migrate(conn)
  let tier = local_tier.yes_no(conn, url, "gemma4:e2b", 2, system, "not cached")

  assert tier() == Answer(tier: 2, score: 0.0, value: local_tier.unanswered)
}

pub fn model_names_reads_a_comma_separated_list_test() {
  assert local_tier.model_names(" gemma4:e2b, qwen3.5:4b ,,")
    == ["gemma4:e2b", "qwen3.5:4b"]
}
