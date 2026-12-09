//// Simulation helpers shared by the disclosure widget tests.

import gleam/json
import gleam/list
import lustre/dev/query.{type Query}
import lustre/dev/simulate.{type Simulation}

/// Simulate a keydown with the given `key`.
pub fn key(
  sim: Simulation(model, msg),
  on target: Query,
  key key: String,
) -> Simulation(model, msg) {
  simulate.event(sim, on: target, name: "keydown", data: [
    #("key", json.string(key)),
  ])
}

/// Whether the last simulated event found a handler that accepted it. The
/// simulation logs a Problem when none did.
pub fn last_was_handled(sim: Simulation(model, msg)) -> Bool {
  case list.last(simulate.history(sim)) {
    Ok(simulate.Problem(..)) -> False
    _ -> True
  }
}
