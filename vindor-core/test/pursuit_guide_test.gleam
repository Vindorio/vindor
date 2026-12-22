//// The guide: phrase rules read the notice, and code turns the answers into a
//// checklist and one next step for the stage.

import gleam/list
import gleam/option.{None, Some}
import gleam/string
import vindor_core/api/pursuit
import vindor_core/pursuit_guide.{Answer}

const notice = "A mandatory site visit will be held on 5 January. Offerors shall provide a bid bond of 20%. Questions are due by 10 January."

fn ids(guide: pursuit.Guide) -> List(String) {
  list.map(guide.items, fn(item) { item.id })
}

pub fn the_rules_put_what_the_notice_says_on_the_checklist_test() {
  let answers = pursuit_guide.rules_answers(notice, "Jev is off.")
  let guide =
    pursuit_guide.guide(
      stage: "tracking",
      role: "",
      days_left: Some(20),
      answers:,
      done: [],
    )
  assert ids(guide) == ["site_visit", "bonding", "questions_due"]
  assert guide.source == "rules"
  assert guide.next
    == "Read the notice and decide whether to pursue it. It asks for 3 things on the list below."
}

pub fn a_rules_answer_says_the_phrase_and_why_jev_was_not_asked_test() {
  let assert [site, ..] = pursuit_guide.rules_answers(notice, "Jev is off.")
  assert site.why == "The notice says \"site visit\". Jev is off."
  assert site.source == "rules"
}

pub fn jev_between_the_two_lines_means_check_the_notice_test() {
  let guide =
    pursuit_guide.guide(
      stage: "tracking",
      role: "",
      days_left: None,
      answers: [
        Answer("clearance", 0.5, "jev", "jev-1", ""),
        Answer("bonding", 0.9, "jev", "jev-1", ""),
        Answer("license", 0.1, "jev", "jev-1", ""),
      ],
      done: [],
    )
  // The sure item comes first; the unlikely one is left off.
  assert list.map(guide.items, fn(item) { #(item.id, item.status) })
    == [#("bonding", "needed"), #("clearance", "check")]
}

pub fn pursuing_asks_for_the_role_then_the_first_item_not_ticked_test() {
  let answers = pursuit_guide.rules_answers(notice, "")
  let at = fn(role, done) {
    pursuit_guide.guide(
      stage: "pursuing",
      role:,
      days_left: Some(9),
      answers:,
      done:,
    ).next
  }
  assert at("", []) == "Say whether you bid as the prime or as a sub."
  assert at("prime", ["site_visit"])
    == "Next on the list: Line up a surety for the bonds it asks for."
  assert at("prime", ["site_visit", "bonding", "questions_due"])
    == "Everything on the list is done. Move it to Bid ready."
}

pub fn an_open_pursuit_past_its_deadline_is_told_to_pass_test() {
  let next = fn(stage) {
    pursuit_guide.guide(
      stage:,
      role: "sub",
      days_left: Some(-1),
      answers: [],
      done: [],
    ).next
  }
  assert next("bid_ready") == "The deadline has passed. Move it to Passed."
  assert next("submitted") == "Wait for the award, then record Won or Lost."
}

pub fn jev_answer_is_kept_over_a_later_rules_answer_test() {
  let jev = Answer("bonding", 0.2, "jev", "jev-1", "")
  let rules = Answer("bonding", 1.0, "rules", "", "")
  assert pursuit_guide.prefer(jev, rules) == jev
  assert pursuit_guide.prefer(rules, jev) == jev
}

pub fn no_question_is_about_price_test() {
  let words = ["price", "rate", "cost", "subcontracting limit"]
  assert list.all(pursuit_guide.requirements, fn(r) {
    let text = string.lowercase(r.statement <> " " <> r.item)
    !list.any(words, string.contains(text, _))
  })
}
