//// A model on this computer as a tier of the tier engine
//// (`vindor/matching/tier_engine`, `docs/prd/model-evals.md`, tier 2).
////
//// The engine races tiers, each a plain `fn() -> tier_engine.Answer`, and
//// keeps the first answer whose score clears the E4 threshold. This module
//// turns one yes/no question for one local model (`vindor/matching/local_model`,
//// Gemma 4 E2B or Qwen3.5 4B behind Ollama) into such a function.
////
//// The model replies with a percentage: the probability that the answer is
//// yes. The engine wants how sure the tier is, whichever way it leans, so
//// the score is the distance from a coin flip, `max(p, 1 - p)`, and the
//// value says which way: "yes" at 50% or more, "no" below. A call that
//// fails or a reply with no number scores 0, so it never clears.
////
//// Only one of the two models fits on this machine's 4 GB card at a time
//// (`docs/local-model-server.md`): racing both at once makes Ollama swap
//// them on every question. Give a race one local tier, the one
//// `make eval-local` (`vindor/matching/eval/local`) shows clears the bar.

import gleam/list
import gleam/string
import sqlight.{type Connection}
import vindor/matching/local_model
import vindor/matching/tier_engine

/// The value of an answer whose model could not be asked or gave no number.
pub const unanswered = "unanswered"

/// Room for a percentage and nothing else, the same cap E1 used.
pub const max_tokens = 16

/// A probability of yes, as the engine's answer for tier `tier`.
pub fn to_answer(tier: Int, p: Float) -> tier_engine.Answer {
  case p >=. 0.5 {
    True -> tier_engine.Answer(tier:, score: p, value: "yes")
    False -> tier_engine.Answer(tier:, score: 1.0 -. p, value: "no")
  }
}

/// Tier `tier` of a race: `model` at `url` asked one yes/no question
/// (`system` says what to reply, `user` is the case). The answer is cached
/// by its request, so asking again costs nothing.
pub fn yes_no(
  app: Connection,
  url: String,
  model: String,
  tier: Int,
  system: String,
  user: String,
) -> fn() -> tier_engine.Answer {
  fn() {
    case local_model.ask(app, url, model, max_tokens, system, user) {
      Ok(local_model.Answer(score: Ok(p), ..)) -> to_answer(tier, p)
      _ -> tier_engine.Answer(tier:, score: 0.0, value: unanswered)
    }
  }
}

/// The model names in `VINDOR_LOCAL_MODELS`: comma-separated, blanks dropped.
pub fn model_names(text: String) -> List(String) {
  string.split(text, ",")
  |> list.map(string.trim)
  |> list.filter(fn(name) { name != "" })
}
