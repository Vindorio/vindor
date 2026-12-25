//// The tier engine (`vindor/matching/tier_engine`, T366), with fake tiers
//// that never call a model.

import gleam/int
import gleam/option.{Some}
import sqlight
import vindor/matching/tier_engine.{type Answer, Answer, Chosen, NoneCleared}
import waggle

fn low(tier: Int) -> fn() -> Answer {
  fn() { Answer(tier:, score: 0.2, value: "tier " <> int.to_string(tier)) }
}

fn high(tier: Int) -> fn() -> Answer {
  fn() { Answer(tier:, score: 0.95, value: "tier " <> int.to_string(tier)) }
}

pub fn first_above_threshold_wins_test() {
  use conn <- sqlight.with_connection(":memory:")
  let assert Ok(Nil) = sqlight.exec(tier_engine.schema, conn)
  let log = tier_engine.log(conn, "run-1")
  let tiers = [low(1), high(2), high(3)]

  let assert Ok(Some(Chosen(answer))) =
    tier_engine.decide(log, tiers, tier_engine.threshold(0.8), 1000)

  assert answer.score >=. 0.8
  assert answer.value == "tier 2" || answer.value == "tier 3"
}

pub fn all_below_threshold_falls_through_test() {
  use conn <- sqlight.with_connection(":memory:")
  let assert Ok(Nil) = sqlight.exec(tier_engine.schema, conn)
  let log = tier_engine.log(conn, "run-2")
  let tiers = [low(1), low(2), low(3)]

  let assert Ok(Some(NoneCleared)) =
    tier_engine.decide(log, tiers, tier_engine.threshold(0.8), 1000)
}

pub fn the_log_records_each_run_test() {
  use conn <- sqlight.with_connection(":memory:")
  let assert Ok(Nil) = sqlight.exec(tier_engine.schema, conn)

  let assert Ok(_) =
    tier_engine.decide(
      tier_engine.log(conn, "run-a"),
      [high(1)],
      tier_engine.threshold(0.8),
      1000,
    )
  let assert Ok(_) =
    tier_engine.decide(
      tier_engine.log(conn, "run-b"),
      [low(1)],
      tier_engine.threshold(0.8),
      1000,
    )

  let assert Ok([a_event]) = waggle.read(tier_engine.log(conn, "run-a"))
  let assert Ok([b_event]) = waggle.read(tier_engine.log(conn, "run-b"))
  assert a_event.n == 1
  assert a_event.event == Chosen(Answer(tier: 1, score: 0.95, value: "tier 1"))
  assert b_event.n == 1
  assert b_event.event == NoneCleared
}
