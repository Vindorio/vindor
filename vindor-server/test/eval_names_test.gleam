//// The name-match eval's arithmetic. Nothing here calls a model.

import gleam/list
import gleam/option.{None, Some}
import gleam/string
import vindor/matching/eval/names.{type Pair, type Reading, Pair, Reading}

fn pair(a: String, expect: Bool) -> Pair {
  Pair(a:, b: "b", expect:, kind: "near", sample: False, checked: False)
}

fn reading(a: String, p: Float) -> Reading {
  Reading(a:, b: "b", p:, tokens: 100, ms: 10)
}

fn judged(rows: List(#(String, Bool, Float))) -> List(#(Pair, Reading)) {
  list.map(rows, fn(row) { #(pair(row.0, row.1), reading(row.0, row.2)) })
}

// --- baselines ----------------------------------------------------------------

pub fn words_drop_legal_endings_and_punctuation_test() {
  assert names.words("Acme Holdings, L.L.C.") == ["ACME", "HOLDINGS"]
  assert names.words("PUGET PAVING & CONSTRUCTION, INC.")
    == ["PUGET", "PAVING", "AND", "CONSTRUCTION"]
  assert names.words("PAPE' MACHINERY, INC.") == ["PAPE", "MACHINERY"]
}

pub fn overlap_is_one_for_two_spellings_test() {
  assert names.overlap("ACME HOLDINGS LLC", "Acme Holdings, L.L.C.") == 1.0
}

pub fn overlap_counts_shared_words_test() {
  // KIEWIT, INFRASTRUCTURE shared; WEST only in one: 2 of 3.
  let got =
    names.overlap("KIEWIT INFRASTRUCTURE CO", "KIEWIT INFRASTRUCTURE WEST CO")
  assert got >. 0.66 && got <. 0.67
  assert names.overlap("C & J", "") == 0.0
}

// --- a local model's reply ------------------------------------------------------

pub fn parse_percent_reads_the_first_number_test() {
  assert names.parse_percent("85") == Ok(0.85)
  assert names.parse_percent("Probability: 7.5%") == Ok(0.075)
  assert names.parse_percent(" 100\n") == Ok(1.0)
}

pub fn parse_percent_refuses_what_is_not_a_percentage_test() {
  assert names.parse_percent("same") == Error(Nil)
  assert names.parse_percent("250") == Error(Nil)
}

pub fn parse_chat_reads_content_and_tokens_test() {
  let body =
    "{\"choices\":[{\"message\":{\"role\":\"assistant\",\"content\":\"92\"}}],\"usage\":{\"prompt_tokens\":88}}"
  assert names.parse_chat(body) == Ok(#("92", 88))
  assert names.parse_chat("{\"choices\":[{\"message\":{\"content\":\"3\"}}]}")
    == Ok(#("3", 0))
  assert names.parse_chat("{\"error\":\"no\"}") == Error(Nil)
}

// --- a hosted model's reply -----------------------------------------------------

pub fn hosted_body_asks_for_both_names_test() {
  let body = names.hosted_body(pair("Acme Inc", True))
  assert string.contains(body, "Acme Inc")
  assert string.contains(body, names.hosted_model)
  assert string.contains(body, "\"disabled\"")
}

pub fn parse_message_reads_text_and_input_tokens_test() {
  let body =
    "{\"stop_reason\":\"end_turn\",\"content\":[{\"type\":\"text\",\"text\":\"92\"}],\"usage\":{\"input_tokens\":120,\"output_tokens\":1}}"
  assert names.parse_message(body) == Ok(#("92", 120))
}

pub fn parse_message_defaults_tokens_when_usage_is_missing_test() {
  let body =
    "{\"stop_reason\":\"end_turn\",\"content\":[{\"type\":\"text\",\"text\":\"3\"}]}"
  assert names.parse_message(body) == Ok(#("3", 0))
}

pub fn parse_message_refuses_a_refusal_test() {
  let body =
    "{\"stop_reason\":\"refusal\",\"content\":[{\"type\":\"text\",\"text\":\"\"}]}"
  assert names.parse_message(body) == Error(Nil)
}

pub fn parse_message_refuses_an_unexpected_shape_test() {
  assert names.parse_message("{\"error\":\"no\"}") == Error(Nil)
}

// --- scoring ------------------------------------------------------------------

pub fn join_drops_readings_for_pairs_no_longer_in_the_set_test() {
  let got =
    names.join([pair("kept", True)], [
      reading("kept", 0.9),
      reading("gone", 0.1),
    ])
  assert list.length(got) == 1
}

pub fn score_counts_right_brier_and_unsettled_test() {
  let scores =
    names.score(
      judged([
        #("a", True, 1.0),
        #("b", False, 0.0),
        #("c", True, 0.5),
        #("d", False, 0.5),
      ]),
    )
  assert scores.n == 4
  // 0.5 reads as "same": right for c, wrong for d.
  assert scores.right == 3
  assert scores.unsettled == 2
  // (0 + 0 + 0.25 + 0.25) / 4
  assert scores.brier == 0.125
  assert scores.tokens == 400
  assert scores.by_kind == [#("near", 3, 4)]
}

pub fn a_confident_wrong_bin_is_not_calibrated_test() {
  // Six pairs stated at 90%, half of them really the same.
  let overconfident =
    names.score(
      judged([
        #("a", True, 0.9),
        #("b", True, 0.9),
        #("c", True, 0.9),
        #("d", False, 0.9),
        #("e", False, 0.9),
        #("f", False, 0.9),
      ]),
    )
  assert !names.calibrated(overconfident)
  assert !names.clears_bar(overconfident)
}

pub fn a_bin_with_few_pairs_does_not_count_against_calibration_test() {
  let scores = names.score(judged([#("a", False, 0.9), #("b", True, 0.95)]))
  assert names.calibrated(scores)
}

pub fn right_and_calibrated_clears_the_bar_test() {
  let rows =
    list.flatten([
      list.map(["a", "b", "c", "d", "e", "f"], fn(a) { #(a, True, 0.98) }),
      list.map(["g", "h", "i", "j", "k", "l"], fn(a) { #(a, False, 0.02) }),
    ])
  assert names.clears_bar(names.score(judged(rows)))
  assert !names.clears_bar(names.score([]))
}

// --- the sweep ----------------------------------------------------------------

fn first_tier() -> List(#(Pair, Reading)) {
  judged([
    // Confident and right.
    #("a", True, 0.99),
    #("b", False, 0.02),
    // Unsure: 0.62 reads "same", and it is wrong.
    #("c", False, 0.62),
    // Fairly sure and right.
    #("d", True, 0.83),
  ])
}

pub fn sweep_keeps_what_reaches_the_threshold_test() {
  let assert Ok(at_80) =
    names.sweep(first_tier(), None)
    |> list.find(fn(step) { step.threshold == 0.8 })
  assert at_80.kept == 3
  assert at_80.kept_right == 3
  assert names.escalated(at_80) == 0.25
  // With no second tier, the pair handed on is assumed right.
  assert names.final_accuracy(at_80) == 1.0

  let assert Ok(at_60) =
    names.sweep(first_tier(), None)
    |> list.find(fn(step) { step.threshold == 0.6 })
  assert at_60.kept == 4
  assert at_60.kept_right == 3
  assert names.final_accuracy(at_60) == 0.75
}

pub fn sweep_scores_handed_pairs_with_the_second_tier_test() {
  let second_right = judged([#("c", False, 0.1)])
  let second_wrong = judged([#("c", False, 0.9)])
  let at = fn(second) {
    let assert Ok(step) =
      names.sweep(first_tier(), Some(second))
      |> list.find(fn(step) { step.threshold == 0.8 })
    names.final_accuracy(step)
  }
  assert at(second_right) == 1.0
  assert at(second_wrong) == 0.75
  // A pair the second tier never answered counts as wrong.
  assert at([]) == 0.75
}

pub fn choose_threshold_takes_the_lowest_inside_both_limits_test() {
  // 20 pairs: 18 confident and right, two unsure and wrong at 0.62.
  let rows =
    list.flatten([
      list.map(string.to_graphemes("abcdefghijklmnopqr"), fn(a) {
        #(a, True, 0.97)
      }),
      [#("x", False, 0.62), #("y", False, 0.62)],
    ])
  let assert Ok(step) =
    names.sweep(judged(rows), None) |> names.choose_threshold
  // At 0.60 both wrong pairs are kept: 90%. At 0.65 they are handed on (10%).
  assert step.threshold == 0.65
}

pub fn choose_threshold_fails_when_too_much_is_handed_on_test() {
  let rows = [#("a", True, 0.97), #("b", False, 0.62), #("c", False, 0.62)]
  assert names.sweep(judged(rows), None) |> names.choose_threshold == Error(Nil)
}

// --- the report ---------------------------------------------------------------

pub fn fixed_pads_decimals_test() {
  assert names.fixed(0.5, 3) == "0.500"
  assert names.fixed(95.0, 1) == "95.0"
  assert names.fixed(0.0031, 4) == "0.0031"
}
