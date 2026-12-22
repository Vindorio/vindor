//// What a pursuit needs next, worked out by code from narrow answers about the
//// notice text.
////
//// Jev is asked seven true-or-false statements about the notice (does it
//// require a site visit, a bond, past-performance references…). It is never
//// asked what to do. This module turns its answers, or the phrase rules when
//// Jev is off, into a checklist and one next step for the pursuit's stage.

import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import vindor_core/api/pursuit.{type Guide, type Item, Guide, Item}
import vindor_core/api/wire.{number}

/// One statement about the notice, and what goes on the checklist when it
/// holds.
pub type Requirement {
  Requirement(
    id: String,
    /// The statement Jev judges true or false.
    statement: String,
    /// The checklist item.
    item: String,
    /// Lower-case phrases the rules look for in the notice text.
    phrases: List(String),
  )
}

pub const requirements = [
  Requirement(
    id: "site_visit",
    statement: "The notice requires or offers a site visit, walkthrough or pre-bid conference.",
    item: "Go to the site visit or pre-bid conference",
    phrases: [
      "site visit", "site-visit", "walkthrough", "walk-through", "walk through",
      "pre-bid conference", "prebid conference", "pre-bid meeting",
      "pre-proposal conference", "preproposal conference", "site inspection",
    ],
  ),
  Requirement(
    id: "bonding",
    statement: "The notice requires a bid bond, a performance bond or a payment bond.",
    item: "Line up a surety for the bonds it asks for",
    phrases: [
      "bid bond", "performance bond", "payment bond", "bid guarantee",
      "performance and payment bond", "surety",
    ],
  ),
  Requirement(
    id: "past_performance",
    statement: "The notice asks for past-performance references or examples of similar work done before.",
    item: "Gather past-performance references",
    phrases: [
      "past performance", "past-performance", "similar projects", "similar work",
      "project references", "customer references", "relevant experience",
    ],
  ),
  Requirement(
    id: "questions_due",
    statement: "The notice sets a date by which questions must be sent.",
    item: "Send your questions before the questions date",
    phrases: [
      "questions are due", "questions must be", "questions shall be",
      "deadline for questions", "questions due", "questions no later than",
      "rfis are due", "questions should be submitted",
    ],
  ),
  Requirement(
    id: "license",
    statement: "The notice requires a license, registration or certification beyond registration in SAM.",
    item: "Check you hold the license or certification it names",
    phrases: [
      "license", "licensed", "licensure", "licence", "must be certified",
      "certification is required", "certification required",
    ],
  ),
  Requirement(
    id: "clearance",
    statement: "The notice requires a facility or personnel security clearance.",
    item: "Confirm the security clearance it needs",
    phrases: [
      "security clearance", "facility clearance", "secret clearance",
      "top secret", "dd form 254", "dd 254",
    ],
  ),
  Requirement(
    id: "key_personnel",
    statement: "The notice asks for resumes or qualifications of key personnel.",
    item: "Pick key personnel and gather their resumes",
    phrases: ["key personnel", "resume", "résumé"],
  ),
]

pub fn requirement(id: String) -> Result(Requirement, Nil) {
  list.find(requirements, fn(r) { r.id == id })
}

/// What was said about one requirement: by Jev, or by the phrase rules.
pub type Answer {
  Answer(
    requirement: String,
    /// The probability that the statement holds. The rules say 1.0 or 0.0.
    probability: Float,
    /// "jev" or "rules".
    source: String,
    /// Jev's versioned model name, or "" for the rules.
    model: String,
    /// For the rules: the phrase found, and why Jev was not asked.
    why: String,
  )
}

/// On the checklist at this probability or above.
pub const needed_at = 0.7

/// On the checklist as "check the notice" at this probability or above.
pub const check_at = 0.3

/// The phrase rules' answers about a notice. `why_not_jev` says why Jev was
/// not asked ("Jev is off", or what failed), and goes with every answer.
pub fn rules_answers(text: String, why_not_jev: String) -> List(Answer) {
  let text = string.lowercase(text)
  list.map(requirements, fn(r) {
    case list.find(r.phrases, string.contains(text, _)) {
      Ok(phrase) ->
        Answer(
          requirement: r.id,
          probability: 1.0,
          source: "rules",
          model: "",
          why: "The notice says \"" <> phrase <> "\". " <> why_not_jev,
        )
      Error(Nil) ->
        Answer(
          requirement: r.id,
          probability: 0.0,
          source: "rules",
          model: "",
          why: "None of its phrases are in the notice. " <> why_not_jev,
        )
    }
  })
}

/// Which answer counts when a requirement has two: Jev's over the rules',
/// and the newer of two from the same source.
pub fn prefer(old: Answer, new: Answer) -> Answer {
  case old.source, new.source {
    "jev", "rules" -> old
    _, _ -> new
  }
}

/// The checklist and the next step for a pursuit at `stage` (its slug).
/// `days_left` is whole days to the deadline, negative once it has passed.
/// `done` holds the ids of the items the owner ticked.
pub fn guide(
  stage stage: String,
  role role: String,
  days_left days_left: Option(Int),
  answers answers: List(Answer),
  done done: List(String),
) -> Guide {
  let items = checklist(answers, done)
  let source = case list.unique(list.map(answers, fn(a) { a.source })) {
    [] -> ""
    [one] -> one
    _ -> "jev"
  }
  Guide(next: next(stage, role, days_left, items), items:, source:)
}

fn checklist(answers: List(Answer), done: List(String)) -> List(Item) {
  list.filter_map(requirements, fn(r) {
    case list.find(answers, fn(a) { a.requirement == r.id }) {
      Ok(a) if a.probability >=. check_at ->
        Ok(Item(
          id: r.id,
          text: r.item,
          status: case a.probability >=. needed_at {
            True -> "needed"
            False -> "check"
          },
          probability: a.probability,
          source: a.source,
          why: a.why,
          done: list.contains(done, r.id),
        ))
      _ -> Error(Nil)
    }
  })
  // The sure ones first, then the ones to check, each in the table's order.
  |> list.partition(fn(item) { item.status == "needed" })
  |> fn(parts) { list.append(parts.0, parts.1) }
}

const past_deadline = "The deadline has passed. Move it to Passed."

fn next(
  stage: String,
  role: String,
  days_left: Option(Int),
  items: List(Item),
) -> String {
  let past = case days_left {
    Some(days) -> days < 0
    None -> False
  }
  case stage, past {
    "tracking", True | "pursuing", True | "bid_ready", True -> past_deadline
    "tracking", False ->
      case list.length(items) {
        0 -> "Read the notice and decide whether to pursue it."
        1 ->
          "Read the notice and decide whether to pursue it. It asks for one thing on the list below."
        n ->
          "Read the notice and decide whether to pursue it. It asks for "
          <> int.to_string(n)
          <> " things on the list below."
      }
    "pursuing", False ->
      case role, list.find(items, fn(item) { !item.done }) {
        "", _ -> "Say whether you bid as the prime or as a sub."
        _, Ok(item) -> "Next on the list: " <> item.text <> "."
        _, Error(Nil) -> "Everything on the list is done. Move it to Bid ready."
      }
    "bid_ready", False ->
      case days_left {
        Some(0) -> "Submit the bid today, then move it to Submitted."
        Some(1) -> "Submit the bid by tomorrow, then move it to Submitted."
        Some(days) ->
          "Submit the bid within "
          <> int.to_string(days)
          <> " days, then move it to Submitted."
        None -> "Submit the bid, then move it to Submitted."
      }
    "submitted", _ -> "Wait for the award, then record Won or Lost."
    "won", _ -> "Won. Nothing left to do here."
    "lost", _ -> "Lost. Nothing left to do here."
    "passed", _ -> "Passed. Move it back to Tracking if you change your mind."
    _, _ -> ""
  }
}

/// How an answer is kept in the pursuit's log.
pub fn answer_to_json(answer: Answer) -> Json {
  json.object([
    #("requirement", json.string(answer.requirement)),
    #("probability", json.float(answer.probability)),
    #("source", json.string(answer.source)),
    #("model", json.string(answer.model)),
    #("why", json.string(answer.why)),
  ])
}

pub fn answer_decoder() -> decode.Decoder(Answer) {
  use requirement <- decode.field("requirement", decode.string)
  use probability <- decode.field("probability", number())
  use source <- decode.field("source", decode.string)
  use model <- decode.field("model", decode.string)
  use why <- decode.field("why", decode.string)
  decode.success(Answer(requirement:, probability:, source:, model:, why:))
}

/// A line for the history: "Jev: bonding 82%" or "Rules: bonding found".
pub fn describe(answer: Answer) -> String {
  let name = case requirement(answer.requirement) {
    Ok(r) -> r.item
    Error(Nil) -> answer.requirement
  }
  case answer.source {
    "jev" ->
      "Jev: "
      <> name
      <> ", "
      <> int.to_string(float.round(answer.probability *. 100.0))
      <> "%"
    _ ->
      "Rules: "
      <> name
      <> case answer.probability >=. needed_at {
        True -> ", found"
        False -> ", not found"
      }
  }
}
