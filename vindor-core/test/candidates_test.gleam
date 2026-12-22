//// Open candidates: which awards are software work, and the four signals
//// (custom work, one way in, long hold, rebid soon) with their words.

import gleam/list
import gleam/option.{None, Some}
import vindor_core/candidates.{
  Award, CitedEntry, CitedRecord, CustomWork, LongHold, OneWayIn, RebidSoon,
  SharedNeed,
}

const today = "2026-12-22"

fn award() -> candidates.Award {
  Award(
    naics: "236220",
    psc: "Z1AA",
    extent_competed: "A",
    offers: Some(3),
    current_end: "",
    potential_end: "",
  )
}

pub fn each_software_naics_is_software_test() {
  assert list.all(
    ["541511", "541512", "541519", "513210", "518210", "541513"],
    candidates.is_software(_, "Z1AA"),
  )
}

pub fn a_psc_starting_d_or_7_is_software_test() {
  assert candidates.is_software("236220", "D302")
  assert candidates.is_software("236220", "7030")
}

pub fn construction_is_not_software_test() {
  assert !candidates.is_software("236220", "Z1AA")
}

pub fn a_custom_programming_award_is_custom_work_test() {
  assert candidates.is_custom("541511", "R425")
}

pub fn a_software_development_psc_is_custom_work_test() {
  assert candidates.is_custom("541512", "DA01")
  assert candidates.is_custom("541512", "D307")
  assert !candidates.is_custom("541512", "DF01")
  assert !candidates.is_custom("541512", "7030")
}

pub fn not_competed_codes_are_one_way_in_test() {
  assert candidates.is_not_competed("C")
  assert candidates.is_not_competed("B")
  assert candidates.is_not_competed("G")
  assert !candidates.is_not_competed("A")
}

pub fn not_competed_is_one_way_in_test() {
  let found =
    candidates.signals(Award(..award(), extent_competed: "C"), "", today)
  assert found == [OneWayIn(not_competed: True, one_offer: False)]
}

pub fn one_offer_is_one_way_in_test() {
  let found = candidates.signals(Award(..award(), offers: Some(1)), "", today)
  assert found == [OneWayIn(not_competed: False, one_offer: True)]
}

pub fn not_competed_with_one_offer_is_one_signal_test() {
  let found =
    candidates.signals(
      Award(..award(), extent_competed: "B", offers: Some(1)),
      "",
      today,
    )
  assert found == [OneWayIn(not_competed: True, one_offer: True)]
}

pub fn competed_with_several_offers_or_none_known_is_no_signal_test() {
  assert candidates.signals(award(), "", today) == []
  assert candidates.signals(Award(..award(), offers: None), "", today) == []
}

pub fn a_first_start_exactly_eight_years_back_is_a_long_hold_test() {
  assert candidates.long_hold_cutoff(today) == Ok("2018-12-22")
  assert candidates.is_long_hold("2018-12-22", today)
  assert candidates.signals(award(), "2018-12-22", today)
    == [LongHold(since: "2018-12-22")]
}

pub fn a_first_start_one_day_after_the_cutoff_is_not_a_long_hold_test() {
  assert !candidates.is_long_hold("2018-12-23", today)
}

pub fn a_bad_first_start_is_not_a_long_hold_test() {
  assert !candidates.is_long_hold("", today)
  assert !candidates.is_long_hold("someday", today)
  assert !candidates.is_long_hold("2016-13-45", today)
  assert !candidates.is_long_hold("2010-01-01", "not a date")
}

pub fn rebid_soon_runs_from_180_to_540_days_test() {
  // 2026-12-22 plus 179, 180, 540 and 541 days.
  assert !candidates.is_rebid_soon("2027-06-19", today)
  assert candidates.is_rebid_soon("2027-06-20", today)
  assert candidates.is_rebid_soon("2028-06-14", today)
  assert !candidates.is_rebid_soon("2028-06-15", today)
}

pub fn a_bad_end_date_is_not_rebid_soon_test() {
  assert !candidates.is_rebid_soon("", today)
  assert !candidates.is_rebid_soon("2027-02-30", today)
}

pub fn the_potential_end_is_used_when_the_current_end_is_empty_test() {
  let found =
    candidates.signals(
      Award(..award(), current_end: "", potential_end: "2027-09-30"),
      "",
      today,
    )
  assert found == [RebidSoon(ends: "2027-09-30")]
}

pub fn the_current_end_wins_over_the_potential_end_test() {
  let found =
    candidates.signals(
      Award(..award(), current_end: "2030-01-01", potential_end: "2027-09-30"),
      "",
      today,
    )
  assert found == []
}

pub fn all_four_signals_come_in_order_test() {
  let full =
    Award(
      naics: "541511",
      psc: "DA01",
      extent_competed: "C",
      offers: Some(1),
      current_end: "2027-09-30",
      potential_end: "",
    )
  assert candidates.signals(full, "2016-04-01", today)
    == [
      CustomWork(naics: "541511", psc: "DA01"),
      OneWayIn(not_competed: True, one_offer: True),
      LongHold(since: "2016-04-01"),
      RebidSoon(ends: "2027-09-30"),
    ]
}

pub fn each_signal_has_its_words_test() {
  assert candidates.words(CustomWork(naics: "541511", psc: "DA01"))
    == "Custom software work (NAICS 541511)"
  assert candidates.words(CustomWork(naics: "541512", psc: "D307"))
    == "Custom software work (PSC D307)"
  assert candidates.words(OneWayIn(not_competed: True, one_offer: False))
    == "Not competed"
  assert candidates.words(OneWayIn(not_competed: False, one_offer: True))
    == "One offer"
  assert candidates.words(OneWayIn(not_competed: True, one_offer: True))
    == "Not competed, one offer"
  assert candidates.words(LongHold(since: "2016-04-01"))
    == "Same company at this office since 2016"
  assert candidates.words(RebidSoon(ends: "2027-09-30"))
    == "Ends 2027-09: rebid likely in 2027"
}

pub fn a_signal_code_reads_back_as_its_kind_test() {
  let all = [
    CustomWork(naics: "541511", psc: ""),
    OneWayIn(not_competed: True, one_offer: False),
    LongHold(since: "2016-04-01"),
    RebidSoon(ends: "2027-09-30"),
    SharedNeed(offices: 12),
    CitedRecord(entry_id: "example-co", entry_title: "Example Co"),
  ]
  assert list.map(all, candidates.code)
    == [
      "custom", "one_way_in", "long_hold", "rebid_soon", "shared_need", "cited",
    ]
  assert list.all(all, fn(signal) {
    candidates.from_code(candidates.code(signal)) == Ok(candidates.kind(signal))
  })
  assert candidates.from_code("cheap") == Error(Nil)
}

pub fn a_cited_record_has_words_that_name_no_failure_test() {
  let words =
    candidates.words(CitedRecord(
      entry_id: "example-co",
      entry_title: "Example Co",
    ))
  assert words
    == "This company has a cited record on We Could've Built That. That record does not name this contract."
}

const cited_entries = [
  CitedEntry(
    entry_id: "example-co",
    entry_title: "Example Co",
    ueis: [
      "EXAMPLEUEI01",
    ],
  ),
]

pub fn an_award_whose_uei_is_cited_gets_the_signal_test() {
  assert candidates.cited_signal("EXAMPLEUEI01", cited_entries)
    == [CitedRecord(entry_id: "example-co", entry_title: "Example Co")]
}

pub fn an_award_whose_uei_is_not_cited_gets_no_signal_test() {
  assert candidates.cited_signal("OTHERUEI0002", cited_entries) == []
  assert candidates.cited_signal("", cited_entries) == []
}

pub fn a_shared_need_says_how_many_other_offices_buy_similar_work_test() {
  assert candidates.words(SharedNeed(offices: 12))
    == "12 other offices buy similar work"
}

pub fn three_other_offices_are_a_shared_need_and_two_are_not_test() {
  assert candidates.shared_signal(3) == [SharedNeed(offices: 3)]
  assert candidates.shared_signal(12) == [SharedNeed(offices: 12)]
  assert candidates.shared_signal(2) == []
  assert candidates.shared_signal(0) == []
}
