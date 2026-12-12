//// The first-timer finder: wording signals, search words, scoring, the
//// NAICS index, and a search end to end. See docs/prd/finder-and-graph.md.
//// The scoring tests came over from vindor-atproto, without the price ones.

import gleam/dict
import gleam/dynamic/decode
import gleam/http
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import simplifile
import sqlight
import vindor/atproto/going
import vindor/db.{type Contract, Contract}
import vindor/finder
import vindor/finder/awards
import vindor/finder/breakin.{
  type Candidate, type Query, AllWords, Candidate, NoWords, Query, SomeWords,
}
import vindor/finder/naics
import vindor/finder/notice.{type Notice, Notice}
import vindor/finder/setaside
import vindor/finder/signals
import vindor/finder/store
import vindor/ingest
import vindor/model2vec.{type Model}
import vindor/router
import vindor/vectors
import wisp
import wisp/simulate

const today = "2026-11-15"

// --- text signals (snippets from real SAM.gov notices) --------------------------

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

// --- set-asides -----------------------------------------------------------------

pub fn set_aside_codes_are_read_however_the_file_writes_them_test() {
  assert setaside.normalize("[\"SBA\"]") == Ok("SBA")
  assert setaside.normalize(" SDVOSBC ") == Ok("SDVOSBC")
  assert setaside.normalize("NONE") == Error(Nil)
  assert setaside.normalize("[\"\"]") == Error(Nil)
  assert setaside.normalize("") == Error(Nil)
}

// --- search words ---------------------------------------------------------------

pub fn search_terms_drop_filler_and_punctuation_test() {
  assert finder.search_terms("Janitorial services, and floor-care!")
    == ["janitorial", "floor", "care"]
}

pub fn search_terms_spell_out_it_test() {
  assert finder.search_terms("IT support") == ["information", "technology"]
}

pub fn search_terms_keep_filler_when_it_is_all_there_is_test() {
  assert finder.search_terms("support services") == ["support", "services"]
  assert finder.search_terms("  ") == []
}

// --- scoring --------------------------------------------------------------------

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

// --- a database with a few notices ---------------------------------------------

const far = "2099-01-01"

fn work(id: String, title: String, naics: String, about: String) -> Contract {
  Contract(
    ..contract(),
    id:,
    title:,
    naics:,
    set_aside: "SBA",
    state: "TX",
    deadline: far,
    description: about,
  )
}

fn sample() -> List(Contract) {
  let clean =
    "The contractor shall clean offices, restrooms and floors, empty trash and restock supplies five days a week at the federal building."
  let grounds =
    "Mowing, edging, trimming, weeding, leaf removal and irrigation repair for the lawns and planted beds around the facility."
  [
    work(
      "jan-1",
      "Janitorial Services, Pikes Peak National Cemetery",
      "561720",
      clean,
    ),
    work(
      "jan-2",
      "Custodial Services for the Federal Building",
      "561720",
      clean,
    ),
    work("gr-1", "Grounds Maintenance, Fort Sam Houston", "561730", grounds),
    work(
      "gr-2",
      "Mowing and Lawn Care at the Reserve Center",
      "561730",
      grounds,
    ),
    work("gr-3", "Landscape Maintenance for the Courthouse", "561730", grounds),
    work(
      "food-1",
      "Food Services for the Marine Security Guard Detachment",
      "722310",
      "Prepare and serve three meals a day in the detachment dining room.",
    ),
    Contract(
      ..work(
        "jan-old",
        "Janitorial Services, Closed Last Month",
        "561720",
        clean,
      ),
      deadline: "2026-11-01",
    ),
  ]
}

/// A fresh database for one test: the sample notices, embedded and indexed,
/// and the NAICS index.
fn database(name: String) -> #(String, sqlight.Connection, Model) {
  let path = "build/finder-" <> name <> ".db"
  list.each(["", "-wal", "-shm"], fn(suffix) {
    simplifile.delete(path <> suffix)
  })
  let assert Ok(priv) = wisp.priv_directory("server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = db.open(path)
  let assert Ok(Nil) = db.migrate(conn)
  let assert Ok(Nil) = naics.ensure(conn, priv)
  list.each(sample(), fn(c) { db.put_contract(conn, c, "h", "2026-11-10") })
  let _ = db.embed_missing(conn, model)
  let assert 7 = store.sync(conn, None)
  #(path, conn, model)
}

fn search(q: String, codes: List(String)) -> finder.Params {
  finder.Params(q:, naics: codes, state: None, certifications: [], limit: 25)
}

fn ids(results: finder.Results) -> List(String) {
  list.map(results.found, fn(f) { f.notice.contract.id })
}

pub fn the_naics_index_turns_plain_words_into_codes_test() {
  let #(_, conn, _) = database("naics")
  assert db.count(conn, "naics_titles") > 1000
  assert db.count(conn, "naics_index") > 20_000
  assert list.contains(
    naics.indexed_codes(conn, ["office", "cleaning"]),
    "561720",
  )
  // Words are matched by stem: "landscaping" finds "landscape".
  assert list.contains(naics.indexed_codes(conn, ["landscaping"]), "561730")
  assert naics.titled(conn, ["561720", "000000"])
    == [#("561720", "Janitorial Services"), #("000000", "000000")]
  assert naics.indexed_codes(conn, []) == []
  // Loading twice adds nothing.
  let before = db.count(conn, "naics_index")
  let assert Ok(priv) = wisp.priv_directory("server")
  let assert Ok(Nil) = naics.ensure(conn, priv)
  assert db.count(conn, "naics_index") == before
}

pub fn a_search_finds_the_word_and_the_industry_test() {
  let #(_, conn, model) = database("words")
  let results =
    finder.find(conn, model, search("janitorial services", []), today)
  assert results.terms == ["janitorial"]
  assert list.contains(results.industries, #("561720", "Janitorial Services"))
  let found = ids(results)
  // The title says it; and "custodial" is found through the industry code.
  assert list.contains(found, "jan-1")
  assert list.contains(found, "jan-2")
  // Closed, and about something else.
  assert !list.contains(found, "jan-old")
  assert !list.contains(found, "food-1")
  let assert [best, ..] = results.found
  assert best.notice.contract.id == "jan-1"
  assert has(
    best.reasons,
    "Title matches \"janitorial\", and it's classed as Janitorial Services (561720)",
  )
}

pub fn a_search_by_code_alone_needs_no_words_test() {
  let #(_, conn, model) = database("codes")
  let results = finder.find(conn, model, search("", ["561730"]), today)
  assert results.terms == []
  assert results.industries == []
  // Codes are matched on the 4-digit industry group, so the janitorial
  // notices (561720) come too, after the ones in the code asked for.
  let assert [a, b, c, d, e] = results.found
  assert list.sort(
      list.map([a, b, c], fn(f) { f.notice.contract.id }),
      string.compare,
    )
    == ["gr-1", "gr-2", "gr-3"]
  assert has(a.reasons, "same NAICS 561730")
  assert has(d.reasons, "related NAICS 561720 (same industry group as 561730)")
  assert list.sort([d.notice.contract.id, e.notice.contract.id], string.compare)
    == ["jan-1", "jan-2"]
  assert !list.contains(ids(results), "food-1")
}

pub fn a_search_finds_work_by_meaning_when_no_word_matches_test() {
  let #(_, conn, model) = database("meaning")
  // No title has "lawn" and "mowing" together with "weeding"; the meaning
  // of the three grounds notices is what answers.
  let results =
    finder.find(conn, model, search("weeding and leaf removal", []), today)
  let found = ids(results)
  assert list.contains(found, "gr-1")
  assert list.contains(found, "gr-3")
  assert !list.contains(found, "food-1")
}

pub fn the_answer_has_the_lexicon_shape_and_no_prices_test() {
  let #(path, conn, model) = database("shape")
  // Two members have said they are going for jan-1; one account is gone.
  let post = fn(did, active) {
    let assert Ok(_) =
      sqlight.exec(
        "insert into net_looking_for (uri, did, cid, notice_id, expires_at, created_at, json)
         values ('at://"
          <> did
          <> "/io.vindor.teaming.lookingFor/1', '"
          <> did
          <> "', 'c', 'jan-1', '', '2026-11-12', '{}');
         insert into net_accounts (did, handle, handle_time_us, active, active_time_us)
         values ('"
          <> did
          <> "', '', 0, "
          <> active
          <> ", 0)",
        conn,
      )
    Nil
  }
  post("did:plc:one", "1")
  post("did:plc:two", "1")
  post("did:plc:gone", "0")
  let results = finder.find(conn, model, search("janitorial", []), today)
  assert dict.get(results.teammates, "jan-1") == Ok(2)
  let body = finder.results_json(results) |> json.to_string
  assert string.contains(body, "\"noticeId\":\"jan-1\"")
  assert string.contains(body, "\"setAside\":\"SBA\"")
  assert string.contains(body, "\"stage\":\"bidNow\"")
  assert string.contains(body, "\"teammates\":2")
  assert string.contains(body, "\"daysLeft\":")
  assert !string.contains(string.lowercase(body), "price")
  assert !string.contains(body, "$")

  // And over HTTP, as another app would ask.
  let _ = sqlight.close(conn)
  let ctx = context(path, model)
  let ask = fn(path) { router.handle(simulate.request(http.Get, path), ctx) }
  let ok = ask("/xrpc/io.vindor.breakin.findNotices?q=janitorial&state=tx")
  assert ok.status == 200
  let said = simulate.read_body(ok)
  assert string.contains(said, "\"noticeId\":\"jan-1\"")
  assert string.contains(said, "Work is in TX")
  assert ask("/xrpc/io.vindor.breakin.findNotices").status == 400
  assert ask("/xrpc/io.vindor.breakin.findNotices?q=%20").status == 400
  assert ask("/xrpc/io.vindor.nothing").status == 404
}

fn context(path: String, model: Model) -> router.Context {
  let assert Ok(priv) = wisp.priv_directory("server")
  router.Context(
    db_path: path,
    static: priv <> "/static",
    assets: priv <> "/assets",
    model:,
    jev_key: fn() { None },
    readonly: True,
    outreach: None,
    atproto: None,
    pds: going.pds,
  )
}

// --- facts from the notices file ------------------------------------------------

pub fn the_ingest_file_gives_each_notice_its_facts_test() {
  let #(_, conn, _) = database("facts")
  // Before any file, the wording comes from the description we kept.
  let assert Ok(before) = store.notice(conn, "jan-1")
  assert before.posted == ""
  assert before.signals.text_length > 100
  assert !before.signals.past_performance

  // The file says more: when it was posted, where, and text past the part
  // we keep, which mentions past performance.
  let file = "build/finder-facts.jsonl"
  let assert Ok(Nil) =
    simplifile.write(
      file,
      "{\"id\":\"jan-1\",\"title\":\"Janitorial Services\",\"description\":\"Clean the offices.\",\"more\":\" Offers are judged on past performance.\",\"posted\":\"2026-11-10\",\"solicitation\":\"36C78627Q0001\",\"city\":\"Colorado Springs\",\"psc\":\"S201\"}\n"
        <> "{\"id\":\"jan-2\",\"title\":\"Custodial Services\",\"description\":\"An older file: no extras.\"}\n",
    )
  let assert 7 = store.sync(conn, Some(file))
  let assert Ok(after) = store.notice(conn, "jan-1")
  assert after.posted == "2026-11-10"
  assert after.solicitation == "36C78627Q0001"
  assert after.city == "Colorado Springs"
  assert after.psc == "S201"
  assert after.signals.past_performance
  let assert Ok(older) = store.notice(conn, "jan-2")
  assert older.posted == ""
  assert store.notice(conn, "nothing") == Error(Nil)
  // Asked for in an order, returned in that order; unknown ids are skipped.
  assert list.map(store.notices(conn, ["gr-2", "nope", "jan-1"]), fn(n) {
      n.contract.id
    })
    == ["gr-2", "jan-1"]
}

// --- award notices --------------------------------------------------------------

fn award_line(
  id: String,
  office: String,
  naics: String,
  date: String,
) -> String {
  "{\"id\":\""
  <> id
  <> "\",\"title\":\"Janitorial Services\",\"solicitation\":\"SOL-"
  <> id
  <> "\",\"agency\":\"VETERANS AFFAIRS, DEPARTMENT OF\",\"office\":\""
  <> office
  <> "\",\"naics\":\""
  <> naics
  <> "\",\"state\":\"CO\",\"awardee\":\"CLEAN SWEEP LLC Denver CO 80202 USA\",\"award_date\":\""
  <> date
  <> "\",\"award_number\":\"36C78627P0001\",\"link\":\"https://sam.gov/opp/"
  <> id
  <> "/view\"}\n"
}

pub fn award_notices_are_kept_and_say_who_won_similar_work_test() {
  let #(_, conn, _) = database("awards")
  let folder = "build/finder-awards"
  let _ = simplifile.create_directory_all(folder)
  let file = folder <> "/awards.jsonl"
  let assert "build/finder-awards/awards.jsonl" =
    ingest.awards_path(folder <> "/notices.jsonl")
  let office = contract().office
  let assert Ok(Nil) =
    simplifile.write(
      file,
      award_line("a1", "SOME OTHER OFFICE", "561720", "2026-11-01")
        <> award_line("a2", office, "561720", "2026-10-01")
        <> award_line("a3", "SOME OTHER OFFICE", "561720", "2026-11-09")
        <> award_line("a4", office, "722310", "2026-11-09"),
    )
  let assert Ok(read) = awards.read(file)
  assert awards.apply(conn, read, "2026-11-10T06:00:00Z") == 4
  // Tomorrow's file repeats three of them and adds one: nothing is lost,
  // nothing is doubled.
  let assert Ok(Nil) =
    simplifile.write(
      file,
      award_line("a2", office, "561720", "2026-10-01")
        <> award_line("a5", office, "561720", "2026-11-10"),
    )
  let assert Ok(read) = awards.read(file)
  assert awards.apply(conn, read, "2026-11-11T06:00:00Z") == 1
  assert db.count(conn, "award_notices") == 5

  // Same industry as the notice; its own office first, then newest first.
  let assert Ok(jan) = store.notice(conn, "jan-1")
  let similar = awards.similar(conn, jan.contract, 6)
  assert list.map(similar, fn(row) { #({ row.0 }.id, row.1) })
    == [#("a5", True), #("a2", True), #("a3", False), #("a1", False)]
  assert list.length(awards.similar(conn, jan.contract, 2)) == 2
  let assert Ok(won) = awards.for_solicitation(conn, "SOL-a3")
  assert won.awardee == "CLEAN SWEEP LLC Denver CO 80202 USA"
  assert awards.for_solicitation(conn, "") == Error(Nil)
  assert awards.for_solicitation(conn, "SOL-nothing") == Error(Nil)

  // Nothing about an award is an amount.
  let said = string.lowercase(json.to_string(awards.to_json(won)))
  assert !string.contains(said, "amount")
  assert !string.contains(said, "price")
  assert !string.contains(said, "$")
  let assert Ok(columns) =
    sqlight.query(
      "select group_concat(name) from pragma_table_info('award_notices')",
      on: conn,
      with: [],
      expecting: decode.at([0], decode.string),
    )
  assert columns
    == [
      "id,title,solicitation,agency,office,naics,state,awardee,award_date,award_number,link,first_seen",
    ]
}

pub fn a_missing_or_bad_awards_file_is_no_awards_test() {
  let assert Error(_) = awards.read("build/finder-awards/nothing.jsonl")
  let file = "build/finder-awards-bad.jsonl"
  let assert Ok(Nil) = simplifile.write(file, "{\"id\":\"a1\"}\n")
  let assert Error(_) = awards.read(file)
}
