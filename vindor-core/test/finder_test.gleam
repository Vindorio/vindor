//// The finder's rules: wording signals, set-asides and scoring. Moved from
//// vindor-server; the tests that need a database stayed there.

import gleam/list
import gleam/option.{None, Some}
import gleam/string
import vindor_core/contract.{type Contract, Contract}
import vindor_core/finder/breakin.{
  type Candidate, type Query, AllWords, Candidate, NoWords, Query, SomeWords,
}
import vindor_core/finder/notice.{type Notice, Notice}
import vindor_core/finder/setaside
import vindor_core/finder/signals

const today = "2026-11-15"

pub fn signals_find_simplified_and_site_visit_wording_test() {
  let s =
    signals.detect(
      "This is a combined synopsis/solicitation for commercial services prepared in accordance with FAR Part 13 Simplified Acquisition Procedures. A site visit is scheduled for 20 November.",
    )
  assert s.simplified
  assert s.site_visit
  assert !s.past_performance
  assert !s.brand_name
}

pub fn signals_match_a_phrase_split_across_a_line_break_test() {
  let s =
    signals.detect(
      "Offers are evaluated on quality and past\r\n   performance.",
    )
  assert s.past_performance
}

pub fn signals_find_sole_source_wording_test() {
  let s =
    signals.detect(
      "Sole Source- Naval Academy Catering. The Government intends to negotiate with only one responsible source.",
    )
  assert s.sole_source
  assert !signals.detect("Janitorial services, small business set-aside").sole_source
}

pub fn signals_on_empty_text_are_all_off_test() {
  assert signals.detect("") == signals.none
}

pub fn set_aside_codes_are_read_however_the_file_writes_them_test() {
  assert setaside.normalize("[\"SBA\"]") == Ok("SBA")
  assert setaside.normalize(" SDVOSBC ") == Ok("SDVOSBC")
  assert setaside.normalize("NONE") == Error(Nil)
  assert setaside.normalize("[\"\"]") == Error(Nil)
  assert setaside.normalize("") == Error(Nil)
}

fn contract() -> Contract {
  Contract(
    id: "n1",
    title: "Janitorial Services, Pikes Peak National Cemetery",
    agency: "VETERANS AFFAIRS, DEPARTMENT OF",
    office: "NATIONAL CEMETERY ADMIN (36C786)",
    kind: "Combined Synopsis/Solicitation",
    naics: "561720",
    set_aside: "SDVOSBC",
    set_aside_label: "Service-Disabled Veteran-Owned Small Business Set Aside",
    state: "CO",
    deadline: "2026-12-01",
    link: "https://sam.gov/opp/n1/view",
    description: "",
  )
}

fn notice() -> Notice {
  Notice(
    contract: contract(),
    posted: "2026-11-10",
    solicitation: "36C78627Q0001",
    city: "Colorado Springs",
    psc: "S201",
    signals: signals.Signals(..signals.none, text_length: 2000),
  )
}

fn with(n: Notice, change: fn(Contract) -> Contract) -> Notice {
  Notice(..n, contract: change(n.contract))
}

fn candidate(n: Notice) -> Candidate {
  Candidate(
    notice: n,
    title: AllWords,
    in_industry: False,
    industry: Some("Janitorial Services"),
    closeness: None,
  )
}

fn query(certifications: List(String)) -> Query {
  Query(
    terms: ["janitorial"],
    industry_known: False,
    naics: [],
    state: Some("CO"),
    certifications:,
    today:,
  )
}

fn has(lines: List(String), text: String) -> Bool {
  list.any(lines, string.contains(_, text))
}

pub fn eligible_first_timer_gets_reasons_test() {
  let assert Some(f) = breakin.score(query(["sdvosb"]), candidate(notice()))
  assert f.stage == breakin.BidNow
  assert f.days_left == Some(16)
  assert f.needs_partner == []
  assert has(f.reasons, "Title matches \"janitorial\"")
  assert has(f.reasons, "Reserved for businesses like yours: SDVOSB set-aside")
  assert has(f.reasons, "doesn't mention past performance")
  assert has(f.reasons, "Work is in CO")
}

pub fn no_reason_or_caution_is_about_money_test() {
  let assert Some(f) = breakin.score(query(["sdvosb"]), candidate(notice()))
  let said =
    string.lowercase(string.join(list.append(f.reasons, f.cautions), " "))
  assert !string.contains(said, "price")
  assert !string.contains(said, "$")
  assert !string.contains(said, "median")
}

pub fn ineligible_searcher_is_told_which_partner_they_need_test() {
  let assert Some(eligible) =
    breakin.score(query(["sdvosb"]), candidate(notice()))
  let assert Some(f) = breakin.score(query(["wosb"]), candidate(notice()))
  assert f.needs_partner == ["sdvosb"]
  assert has(f.cautions, "you'd need a partner who is SDVOSB to lead the bid")
  assert f.score < eligible.score
}

pub fn small_business_set_aside_partner_is_just_small_business_test() {
  // A searcher who ticked nothing can't be assumed small.
  let n = with(notice(), fn(c) { Contract(..c, set_aside: "SBA") })
  let assert Some(f) = breakin.score(query([]), candidate(n))
  assert has(f.reasons, "Reserved for certain businesses")
  assert f.needs_partner == []
}

pub fn irrelevant_notice_is_excluded_however_friendly_test() {
  let c = Candidate(..candidate(notice()), title: NoWords)
  assert breakin.score(query(["sdvosb"]), c) == None
  // ...but it can still be assessed on its own page.
  let assert Some(_) = breakin.assess(query(["sdvosb"]), c)
}

pub fn shared_industry_code_counts_as_relevant_test() {
  let c = Candidate(..candidate(notice()), title: NoWords, in_industry: True)
  let assert Some(f) = breakin.score(query(["sdvosb"]), c)
  assert has(
    f.reasons,
    "Classed as Janitorial Services (561720), the industry for \"janitorial\"",
  )
}

pub fn a_notice_close_in_meaning_is_relevant_without_shared_words_test() {
  let q = Query(..query(["sdvosb"]), terms: ["building", "cleaning"])
  let c = Candidate(..candidate(notice()), title: NoWords, closeness: Some(0.5))
  let assert Some(f) = breakin.score(q, c)
  assert has(f.reasons, "Close in meaning to \"building cleaning\"")
}

pub fn a_notice_far_in_meaning_stays_out_test() {
  let c = Candidate(..candidate(notice()), title: NoWords, closeness: Some(0.2))
  assert breakin.score(query(["sdvosb"]), c) == None
}

pub fn closer_in_meaning_ranks_higher_test() {
  let c = Candidate(..candidate(notice()), title: NoWords)
  let assert Some(close) =
    breakin.score(query(["sdvosb"]), Candidate(..c, closeness: Some(0.5)))
  let assert Some(very) =
    breakin.score(query(["sdvosb"]), Candidate(..c, closeness: Some(0.7)))
  assert very.score > close.score
  assert has(very.reasons, "Very close in meaning")
}

pub fn a_partial_title_match_ranks_below_a_full_one_and_says_which_word_test() {
  let q = Query(..query(["sdvosb"]), terms: ["office", "cleaning"])
  let n =
    with(notice(), fn(c) { Contract(..c, title: "10--ROD,CLEANING,SMALL ARM") })
  let assert Some(full) = breakin.score(q, candidate(n))
  let assert Some(partial) =
    breakin.score(q, Candidate(..candidate(n), title: SomeWords))
  assert has(full.reasons, "Title matches \"office cleaning\"")
  assert has(partial.reasons, "Title mentions \"cleaning\"")
  assert !has(partial.reasons, "office")
  assert partial.score < full.score
  // Classed in the industry the search is about, a partial match counts for more.
  let assert Some(in_code) =
    breakin.score(
      q,
      Candidate(..candidate(n), title: SomeWords, in_industry: True),
    )
  assert has(
    in_code.reasons,
    "Classed as Janitorial Services (561720); title mentions \"cleaning\"",
  )
  assert in_code.score > partial.score
}

pub fn a_title_match_outside_the_known_industry_ranks_below_one_inside_test() {
  // "Food Services for the Marine Security Guard Detachment" is not security
  // guard work, and its industry code says so.
  let q =
    Query(
      ..query(["sdvosb"]),
      terms: ["security", "guard"],
      industry_known: True,
    )
  let assert Some(outside) = breakin.score(q, candidate(notice()))
  let assert Some(inside) =
    breakin.score(
      q,
      Candidate(..candidate(notice()), title: NoWords, in_industry: True),
    )
  assert inside.score > outside.score
}

pub fn closed_and_non_actionable_notices_are_excluded_test() {
  let closed = with(notice(), fn(c) { Contract(..c, deadline: "2026-11-14") })
  assert breakin.score(query(["sdvosb"]), candidate(closed)) == None
  let award = with(notice(), fn(c) { Contract(..c, kind: "Award Notice") })
  assert breakin.score(query(["sdvosb"]), candidate(award)) == None
}

pub fn past_performance_wording_is_a_caution_not_a_reason_test() {
  let n =
    Notice(
      ..notice(),
      signals: signals.Signals(
        ..signals.none,
        text_length: 2000,
        past_performance: True,
      ),
    )
  let assert Some(f) = breakin.score(query(["sdvosb"]), candidate(n))
  assert has(f.cautions, "Mentions past performance")
  assert !has(f.reasons, "past performance")
}

pub fn short_summary_says_nothing_about_past_performance_test() {
  let n =
    Notice(
      ..notice(),
      signals: signals.Signals(..signals.none, text_length: 40),
    )
  let assert Some(f) = breakin.score(query(["sdvosb"]), candidate(n))
  assert !has(f.reasons, "past performance")
  assert !has(f.cautions, "past performance")
}

pub fn sole_source_is_flagged_and_ranked_below_a_real_competition_test() {
  let assert Some(open) = breakin.score(query(["sdvosb"]), candidate(notice()))
  let n = with(notice(), fn(c) { Contract(..c, set_aside: "SDVOSBS") })
  let assert Some(f) = breakin.score(query(["sdvosb"]), candidate(n))
  assert has(f.cautions, "one company it has already chosen")
  assert f.score < open.score
}

pub fn sole_source_wording_is_a_caution_and_costs_points_test() {
  let assert Some(plain) = breakin.score(query(["sdvosb"]), candidate(notice()))
  let n =
    Notice(
      ..notice(),
      signals: signals.Signals(..notice().signals, sole_source: True),
    )
  let assert Some(f) = breakin.score(query(["sdvosb"]), candidate(n))
  assert has(f.cautions, "may already have one company in mind")
  assert f.score < plain.score
}

pub fn undecided_sources_sought_explains_how_set_asides_happen_test() {
  let n =
    with(notice(), fn(c) {
      Contract(..c, kind: "Sources Sought", set_aside: "NONE")
    })
  let assert Some(f) = breakin.score(query(["small"]), candidate(n))
  assert f.stage == breakin.Upcoming
  assert has(f.reasons, "No set-aside decided yet")
}

pub fn a_set_aside_for_your_program_beats_a_general_one_test() {
  let general = with(notice(), fn(c) { Contract(..c, set_aside: "SBA") })
  let assert Some(narrow) =
    breakin.score(query(["sdvosb", "small"]), candidate(notice()))
  let assert Some(wide) =
    breakin.score(query(["sdvosb", "small"]), candidate(general))
  assert narrow.score > wide.score
  assert has(wide.reasons, "(you: small business)")
  assert has(narrow.reasons, "(you: SDVOSB)")
}

pub fn more_time_to_respond_ranks_higher_test() {
  let soon = with(notice(), fn(c) { Contract(..c, deadline: "2026-11-19") })
  let assert Some(later) = breakin.score(query(["sdvosb"]), candidate(notice()))
  let assert Some(f) = breakin.score(query(["sdvosb"]), candidate(soon))
  assert f.days_left == Some(4)
  assert has(f.cautions, "only realistic if you're already registered")
  assert f.score < later.score
}

pub fn closing_soon_is_a_caution_test() {
  let n = with(notice(), fn(c) { Contract(..c, deadline: "2026-11-16") })
  let assert Some(f) = breakin.score(query(["sdvosb"]), candidate(n))
  assert f.days_left == Some(1)
  assert has(f.cautions, "Closes tomorrow")
}

pub fn a_code_the_searcher_gave_counts_by_how_close_it_is_test() {
  let c = Candidate(..candidate(notice()), title: NoWords)
  let asked = fn(code) {
    breakin.score(Query(..query(["sdvosb"]), naics: [code]), c)
  }
  let assert Some(same) = asked("561720")
  let assert Some(group) = asked("561790")
  let assert Some(sector) = asked("562111")
  assert has(same.reasons, "same NAICS 561720")
  assert has(group.reasons, "related NAICS 561720")
  assert has(sector.reasons, "same NAICS sector 56")
  assert same.score > group.score && group.score > sector.score
  assert asked("236220") == None
}

pub fn rank_orders_by_score_test() {
  let assert Some(a) = breakin.score(query(["sdvosb"]), candidate(notice()))
  let assert Some(b) = breakin.score(query(["wosb"]), candidate(notice()))
  let assert [first, _] = breakin.rank([b, a], 10)
  assert first.score == a.score
  assert list.length(breakin.rank([b, a], 1)) == 1
}
