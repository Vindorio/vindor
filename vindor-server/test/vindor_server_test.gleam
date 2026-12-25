import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import gleam/time/timestamp
import gleeunit
import sqlight
import vindor/alerts/alert
import vindor/alerts/mailer
import vindor/config
import vindor/db
import vindor/embed/vectors
import vindor/matching/eval
import vindor/matching/eval/requirements
import vindor/matching/jev
import vindor/matching/leads
import vindor/matching/matcher
import vindor/ops/health
import vindor/ops/ingest
import vindor/ops/monitor
import vindor/pursuit
import vindor/stats/federal
import vindor/stats/federal_pages
import vindor/stats/items
import vindor/stats/ledger
import vindor/stats/names
import vindor/stats/review_pages
import vindor/stats/screens
import vindor/stats/store
import vindor/stats/suggest
import vindor/stats/supply
import vindor/stats/timing
import vindor/stats/txdot
import vindor_core/contract.{type Contract, Contract}
import vindor_core/stats/catalog
import vindor_core/stats/doc
import waggle
import wisp

pub fn main() -> Nil {
  gleeunit.main()
}

// --- set-asides ---------------------------------------------------------------

pub fn anyone_may_bid_without_a_set_aside_test() {
  assert matcher.may_bid("", [])
  assert matcher.may_bid("NONE", [])
}

pub fn set_aside_needs_its_certification_test() {
  assert matcher.may_bid("SBA", ["small"])
  assert !matcher.may_bid("SBA", [])
  assert matcher.may_bid("WOSB", ["wosb"])
  assert matcher.may_bid("WOSB", ["edwosb"])
  assert !matcher.may_bid("EDWOSB", ["wosb"])
  assert matcher.may_bid("SDVOSBC", ["sdvosb"])
  assert !matcher.may_bid("SDVOSBC", ["vosb"])
  assert matcher.may_bid("VSA", ["sdvosb"])
  assert matcher.may_bid("8A", ["8a"])
  assert matcher.may_bid("HZC", ["hubzone"])
  assert !matcher.may_bid("HZC", ["small", "wosb"])
}

pub fn set_aside_code_case_does_not_matter_test() {
  assert matcher.may_bid("sdvosbc", ["sdvosb"])
}

// --- vectors ------------------------------------------------------------------

pub fn vector_blob_round_trip_test() {
  let vector = [0.5, -0.25, 0.0, 1.0]
  assert vectors.from_blob(vectors.to_blob(vector)) == vector
}

pub fn nearest_is_best_first_and_limited_test() {
  let rows = [
    #("far", [0.0, 1.0]),
    #("near", [1.0, 0.0]),
    #("mid", [0.7071, 0.7071]),
  ]
  let hits = vectors.nearest([1.0, 0.0], rows, 2)
  assert list.map(hits, fn(hit) { hit.0 }) == ["near", "mid"]
}

// --- Jev ----------------------------------------------------------------------

/// The response from TypeSafe's quick start
/// (https://docs.typesafe.ai/introduction/quickstart).
const quickstart_reply = "{
  \"model\": \"jev-1.14.0\",
  \"answers\": {
    \"department\": {\"type\": \"choice\", \"choice\": \"technical\", \"confidence\": 1.0,
      \"probabilities\": {\"billing\": 0.0, \"technical\": 1.0, \"sales\": 0.0}},
    \"frustration\": {\"type\": \"score\", \"score\": 0.59, \"confidence\": 0.38,
      \"legend\": {\"0\": \"Calm\", \"1\": \"Frustrated\", \"2\": \"Very angry\"},
      \"probabilities\": {\"0\": 0.41, \"1\": 0.59, \"2\": 0.0}},
    \"is_urgent\": {\"type\": \"noul\", \"noul\": 0.99}
  },
  \"usage\": {\"input_tokens\": 428, \"output_tokens\": 73}
}"

pub fn jev_reply_parses_test() {
  let assert Ok(reply) = jev.parse_reply(quickstart_reply)
  assert reply.model == "jev-1.14.0"
  assert reply.input_tokens == 428

  let assert Ok(jev.ChoiceAnswer(choice:, confidence:, ..)) =
    dict.get(reply.answers, "department")
  assert choice == "technical"
  assert confidence == 1.0

  let assert Ok(jev.ScoreAnswer(score:, top:, ..) as frustration) =
    dict.get(reply.answers, "frustration")
  assert score == 0.59
  // Three levels, so the top level number is 2.
  assert top == 2
  assert jev.level(frustration) == 1
  assert jev.normalized(frustration) == 0.295

  let assert Ok(jev.NoulAnswer(probability)) =
    dict.get(reply.answers, "is_urgent")
  assert probability == 0.99
}

pub fn jev_reply_without_answers_is_an_error_test() {
  let assert Error(jev.BadReply(_)) = jev.parse_reply("{\"error\": \"nope\"}")
}

pub fn jev_request_has_the_documented_shape_test() {
  let body =
    jev.request_body(json.string("a ticket"), [
      #("fit", jev.Score("How well?", ["not at all", "exactly"])),
      #("route", jev.Choice("Which?", [#("prime", "alone"), #("pass", "skip")])),
      #("eligible", jev.Noul("May bid.")),
    ])
  assert string.contains(body, "\"model\":\"jev-latest\"")
  assert string.contains(body, "\"state\":\"a ticket\"")
  assert string.contains(
    body,
    "\"fit\":{\"type\":\"score\",\"instructions\":\"How well?\",\"criteria\":[\"not at all\",\"exactly\"]}",
  )
  assert string.contains(
    body,
    "\"route\":{\"type\":\"choice\",\"instructions\":\"Which?\",\"criteria\":{\"prime\":\"alone\",\"pass\":\"skip\"}}",
  )
  assert string.contains(
    body,
    "\"eligible\":{\"type\":\"noul\",\"instructions\":\"May bid.\"}",
  )
}

// --- ranking ------------------------------------------------------------------

pub fn a_pass_ranks_below_the_same_scores_as_a_bid_test() {
  let fit = jev.ScoreAnswer(3.0, 3, 1.0, dict.new())
  let capacity = jev.ScoreAnswer(2.0, 2, 1.0, dict.new())
  let prime = jev.ChoiceAnswer("prime", 1.0, dict.new())
  let pass = jev.ChoiceAnswer("pass", 1.0, dict.new())
  assert matcher.rank(fit, capacity, 1.0, prime) == 1.0
  assert matcher.rank(fit, capacity, 1.0, pass) <. 0.5
}

// --- eval ---------------------------------------------------------------------

pub fn golden_set_reads_and_uses_known_routes_test() {
  let assert Ok(golden) = eval.read_golden("priv/eval/golden.jsonl")
  assert golden != []
  assert list.all(golden, fn(g) {
    list.contains(["prime", "team", "pass"], g.expect)
  })
}

pub fn the_route_and_notice_sets_hold_about_fifty_rows_each_test() {
  let assert Ok(golden) = eval.read_golden("priv/eval/golden.jsonl")
  let assert Ok(labels) = eval.read_notice_golden("priv/eval/notices.jsonl")
  assert list.length(golden) >= 50
  assert list.length(labels) >= 50
  // No pair or label is asked twice.
  assert list.length(
      list.unique(list.map(golden, fn(g) { #(g.business, g.contract) })),
    )
    == list.length(golden)
  assert list.length(
      list.unique(list.map(labels, fn(l) { #(l.contract, l.question) })),
    )
    == list.length(labels)
}

pub fn a_route_is_read_from_a_model_reply_test() {
  assert eval.parse_route("Team") == Ok("team")
  assert eval.parse_route("**prime**.") == Ok("prime")
  assert eval.parse_route("I would pass on this one") == Ok("pass")
  assert eval.parse_route("teamwork") == Error(Nil)
  assert eval.parse_route("") == Error(Nil)
}

pub fn every_labelled_notice_question_has_a_plain_statement_test() {
  let assert Ok(labels) = eval.read_notice_golden("priv/eval/notices.jsonl")
  assert list.all(labels, fn(l) {
    case eval.notice_statement(l.question) {
      Ok(text) -> text != "" && !string.contains(text, "`notice`")
      Error(Nil) -> False
    }
  })
  assert eval.notice_statement("work_size") == Error(Nil)
}

fn route_reading(business, contract, route, rank) {
  eval.RouteReading(business:, contract:, route:, rank:, tokens: 10, ms: 4)
}

pub fn route_scores_count_right_routes_and_rank_order_test() {
  let golden = [
    eval.Golden("A", "c1", "prime", ""),
    eval.Golden("A", "c2", "team", ""),
    eval.Golden("A", "c3", "pass", ""),
    eval.Golden("B", "c1", "pass", ""),
  ]
  let readings = [
    route_reading("A", "c1", "prime", 0.9),
    route_reading("A", "c2", "pass", 0.2),
    route_reading("A", "c3", "pass", 0.3),
  ]
  let judged = eval.join_routes(golden, readings)
  // B has no reading, so it is left out rather than counted wrong.
  assert list.length(judged) == 3
  let scores = eval.score_routes(judged)
  assert scores.right == 2
  assert scores.by_label == [#("prime", 1, 1), #("team", 0, 1), #("pass", 1, 1)]
  // c1 above c2 and above c3 are ordered; c2 (team) below c3 (pass) is not.
  assert #(scores.ordered, scores.pairs) == #(2, 3)
  assert scores.tokens == 30
  let rules = eval.join_routes(golden, [route_reading("A", "c2", "team", 0.5)])
  assert eval.agreement(judged, rules) == #(0, 1)
}

pub fn notice_scores_count_right_wrong_and_unsettled_test() {
  let labels = [
    eval.NoticeGolden("c1", "software", True, ""),
    eval.NoticeGolden("c1", "onsite", False, ""),
    eval.NoticeGolden("c2", "software", False, ""),
  ]
  let readings = [
    eval.NoticeReading("c1", "software", 0.9, 5, 1),
    eval.NoticeReading("c1", "onsite", 0.5, 5, 1),
    eval.NoticeReading("c2", "software", 0.8, 5, 1),
  ]
  let scores = eval.score_notices(eval.join_notices(labels, readings))
  assert #(scores.right, scores.wrong, scores.unsettled) == #(1, 1, 1)
  assert scores.by_question == [#("software", 1, 2), #("onsite", 0, 1)]
  assert float.loosely_equals(scores.brier, 0.3, 0.000001)
}

pub fn the_task_report_names_every_contender_and_the_bar_test() {
  let golden = [eval.Golden("A", "c1", "prime", "")]
  let labels = [eval.NoticeGolden("c1", "software", True, "")]
  let routes = [
    #(
      "rules",
      eval.join_routes(golden, [route_reading("A", "c1", "prime", 0.9)]),
    ),
  ]
  let answers = [
    #(
      "jev",
      eval.join_notices(labels, [
        eval.NoticeReading("c1", "software", 0.2, 1000, 3),
      ]),
    ),
  ]
  let text =
    eval.report(
      golden,
      labels,
      routes,
      answers,
      dict.from_list([#("jev", 0.042)]),
    )
  assert string.contains(text, "| rules | 1 | 1/1 | 100.0% |")
  assert string.contains(text, "Reaching 95.0%: **rules**.")
  assert string.contains(text, "| jev | 1 | 0 | 1 | 0 | 0.0% |")
  assert string.contains(text, "No contender reaches 95.0%.")
}

// --- monitor ------------------------------------------------------------------

/// A fresh database in memory, with the tables.
fn memory(run: fn(sqlight.Connection) -> a) -> a {
  use conn <- sqlight.with_connection(":memory:")
  let assert Ok(Nil) = db.migrate(conn)
  run(conn)
}

fn log_jev(conn, ok: Bool, cached: Bool, ms: Int, tokens: Int) -> Nil {
  db.log_event(
    conn,
    kind: "jev",
    ok:,
    ms:,
    cached:,
    tokens:,
    summary: "a call",
    detail: json.object([]),
  )
}

pub fn percentile_is_nearest_rank_test() {
  assert monitor.percentile([], 50) == 0
  assert monitor.percentile([7], 95) == 7
  assert monitor.percentile([40, 10, 30, 20], 50) == 20
  assert monitor.percentile([40, 10, 30, 20], 95) == 40
  assert monitor.percentile([40, 10, 30, 20], 100) == 40
}

pub fn events_come_back_newest_first_and_after_an_id_test() {
  use conn <- memory
  log_jev(conn, True, False, 100, 10)
  log_jev(conn, True, True, 0, 10)
  log_jev(conn, False, False, 5, 0)
  let all = db.events_after(conn, 0, 10)
  assert list.map(all, fn(e) { e.id }) == [3, 2, 1]
  assert list.map(db.events_after(conn, 2, 10), fn(e) { e.id }) == [3]
  assert list.map(db.events_after(conn, 0, 2), fn(e) { e.id }) == [3, 2]
  let assert [last, ..] = all
  assert !last.ok
  assert last.kind == "jev"
}

pub fn jev_stats_split_live_cached_and_failed_test() {
  use conn <- memory
  log_jev(conn, True, False, 150, 1000)
  log_jev(conn, True, False, 250, 2000)
  log_jev(conn, True, True, 0, 1000)
  log_jev(conn, False, False, 30, 0)
  let stats = monitor.jev_stats(db.events_of(conn, "jev"))
  assert stats.calls == 4
  assert stats.live == 2
  assert stats.cached == 1
  assert stats.failed == 1
  assert stats.tokens_spent == 3000
  assert stats.tokens_saved == 1000
  // Oldest first, successful live calls only.
  assert stats.latencies == [150, 250]
}

pub fn clearing_the_jev_cache_says_how_many_test() {
  use conn <- memory
  db.cache(conn, "a", "{}")
  db.cache(conn, "b", "{}")
  assert db.clear_jev_cache(conn) == 2
  assert db.cached(conn, "a") == Error(Nil)
  assert db.clear_jev_cache(conn) == 0
}

// --- health -------------------------------------------------------------------

fn check(name: String, status: String) -> db.Check {
  db.Check(name:, status:, ms: 1, detail: "because", at: "")
}

pub fn overall_health_is_the_worst_check_test() {
  assert health.overall([check("a", "ok"), check("b", "ok")]) == "ok"
  // A part that is switched off is not a failure.
  assert health.overall([check("a", "ok"), check("jev", "off")]) == "ok"
  assert health.overall([check("a", "slow"), check("b", "ok")]) == "degraded"
  assert health.overall([check("a", "slow"), check("b", "fail")]) == "down"
}

pub fn the_fake_feature_does_what_it_is_told_test() {
  use conn <- memory
  assert health.fake_feature(conn).0 == "ok"
  assert health.set_fake_mode(conn, "failing") == Ok("failing")
  assert health.fake_feature(conn).0 == "fail"
  assert health.set_fake_mode(conn, "on fire") == Error(Nil)
  assert health.fake_feature(conn).0 == "fail"
  assert health.set_fake_mode(conn, "healthy") == Ok("healthy")
  assert health.fake_feature(conn).0 == "ok"
}

pub fn a_change_of_health_is_an_event_and_no_change_is_not_test() {
  use conn <- memory
  health.record(conn, check("fake feature", "ok"))
  health.record(conn, check("fake feature", "ok"))
  assert db.events_of(conn, "health") == []
  health.record(conn, check("fake feature", "fail"))
  let assert [event] = db.events_of(conn, "health")
  assert !event.ok
  assert event.summary == "fake feature: OK → failing (because)"
  assert list.length(db.check_history(conn, "fake feature", 10)) == 3
}

// --- the numbers behind a card ------------------------------------------------

pub fn the_likeliest_level_is_read_from_the_probabilities_test() {
  // Half "1" and a third "3" average to 1.82, which rounds to "2": a level
  // Jev gave 15%.
  let split =
    jev.ScoreAnswer(
      1.82,
      3,
      0.16,
      dict.from_list([#("0", 0.01), #("1", 0.5), #("2", 0.15), #("3", 0.34)]),
    )
  assert jev.level(split) == 2
  assert matcher.likeliest(split) == 1
  // The rules give no probabilities: the score, rounded.
  assert matcher.likeliest(jev.ScoreAnswer(2.4, 3, 0.0, dict.new())) == 2
}

pub fn only_a_pass_is_marked_down_test() {
  assert matcher.pass_factor(jev.ChoiceAnswer("pass", 1.0, dict.new())) == 0.4
  assert matcher.pass_factor(jev.ChoiceAnswer("team", 1.0, dict.new())) == 1.0
  assert matcher.fit_weight
    +. matcher.eligible_weight
    +. matcher.capacity_weight
    == 1.0
}

// --- ingest -------------------------------------------------------------------

fn notice(id: String, deadline: String, description: String) -> Contract {
  Contract(
    id:,
    title: "Notice " <> id,
    agency: "AGENCY",
    office: "OFFICE",
    kind: "Solicitation",
    naics: "541512",
    set_aside: "",
    set_aside_label: "None",
    state: "VA",
    deadline:,
    link: "https://sam.gov/" <> id,
    description:,
  )
}

/// The notices open on the first day of these tests.
fn open_ids(conn: sqlight.Connection) -> List(String) {
  open_ids_on(conn, "2026-12-01")
}

fn open_ids_on(conn: sqlight.Connection, today: String) -> List(String) {
  db.contract_index(conn, today)
  |> list.map(fn(row) { row.0 })
  |> list.sort(string.compare)
}

pub fn ingest_adds_changes_and_closes_test() {
  use conn <- memory
  let day1 = "2026-12-01T06:00:00Z"
  let first =
    ingest.apply(
      conn,
      [
        notice("a", "2026-12-20", "one"),
        notice("b", "2026-12-20", "two"),
        notice("c", "2026-12-02", "three"),
        notice("d", "2026-12-20", "four"),
        notice("e", "2026-12-20", "five"),
        notice("f", "2026-12-20", "six"),
      ],
      day1,
    )
  assert first.added == 6
  assert first.changed == 0
  assert open_ids(conn) == ["a", "b", "c", "d", "e", "f"]

  // Two days on: `a` has new text, `c` is past its deadline, `f` was
  // withdrawn, `g` is new.
  let second =
    ingest.apply(
      conn,
      [
        notice("a", "2026-12-20", "one, amended"),
        notice("b", "2026-12-20", "two"),
        notice("d", "2026-12-20", "four"),
        notice("e", "2026-12-20", "five"),
        notice("g", "2026-12-28", "seven"),
      ],
      "2026-12-03T06:00:00Z",
    )
  assert second.added == 1
  assert second.changed == 1
  assert second.expired == 1
  assert second.withdrawn == 1
  assert !second.guarded
  assert open_ids(conn) == ["a", "b", "d", "e", "g"]

  // The same file again changes nothing.
  let third =
    ingest.apply(
      conn,
      [
        notice("a", "2026-12-20", "one, amended"),
        notice("b", "2026-12-20", "two"),
        notice("d", "2026-12-20", "four"),
        notice("e", "2026-12-20", "five"),
        notice("g", "2026-12-28", "seven"),
      ],
      "2026-12-03T09:00:00Z",
    )
  assert third.added == 0
  assert third.changed == 0
  assert third.withdrawn == 0
}

/// A notice stays `active` until an ingest runs. Its deadline closes it
/// on the day, ingest or not.
pub fn a_notice_past_its_deadline_is_not_open_test() {
  use conn <- memory
  ingest.apply(
    conn,
    [notice("soon", "2026-12-05", "one"), notice("later", "2026-12-20", "two")],
    "2026-12-01T06:00:00Z",
  )
  assert open_ids_on(conn, "2026-12-05") == ["later", "soon"]
  assert db.open_contracts(conn, "2026-12-05") == 2
  // The next day, with no ingest in between.
  assert open_ids_on(conn, "2026-12-06") == ["later"]
  assert db.open_contracts(conn, "2026-12-06") == 1
  // It is still known, for a pursuit or a post that names it.
  assert list.length(db.contracts_by_ids(conn, ["soon"])) == 1
}

pub fn ingest_closes_nothing_when_too_many_go_missing_test() {
  use conn <- memory
  let all =
    ["a", "b", "c", "d", "e"]
    |> list.map(notice(_, "2026-12-20", "text"))
  ingest.apply(conn, all, "2026-12-01T06:00:00Z")
  // Two of five gone at once is a bad download, not two withdrawals.
  let report = ingest.apply(conn, list.take(all, 3), "2026-12-02T06:00:00Z")
  assert report.guarded
  assert report.withdrawn == 0
  assert open_ids(conn) == ["a", "b", "c", "d", "e"]
}

/// On an empty volume the only open rows are the seed sample. The first
/// real file lists few of them; that is not a bad download.
pub fn first_ingest_closes_the_seed_sample_test() {
  use conn <- memory
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(#(seeded, _)) = db.seed(conn, priv)
  let assert [kept, ..] = open_ids(conn)
  let report =
    ingest.apply(
      conn,
      [
        notice(kept, "2026-12-20", "a seed notice, still open"),
        notice("new-1", "2026-12-20", "one"),
        notice("new-2", "2026-12-20", "two"),
      ],
      "2026-12-01T06:00:00Z",
    )
  assert !report.guarded
  assert report.added == 2
  assert report.withdrawn == seeded - 1
  assert open_ids(conn) == [kept, "new-1", "new-2"] |> list.sort(string.compare)
}

pub fn blob_scan_agrees_with_the_list_scan_test() {
  let rows = [#("far", [0.0, 1.0]), #("near", [1.0, 0.0]), #("mid", [0.6, 0.8])]
  let blobs = list.map(rows, fn(row) { #(row.0, vectors.to_blob(row.1)) })
  let hits = vectors.nearest_blobs([1.0, 0.0], blobs, 2)
  assert list.map(hits, fn(hit) { hit.0 }) == ["near", "mid"]
  let assert [#(_, best), #(_, second)] = hits
  assert best == 1.0
  // f32 storage: close to 0.6, not exactly.
  assert second >. 0.599 && second <. 0.601
}

// --- the alert ------------------------------------------------------------------

fn judged(
  contract: Contract,
  route: String,
  rank: Float,
  odds: List(#(String, Float)),
) -> matcher.Match {
  matcher.Match(
    contract:,
    similarity: 0.5,
    source: matcher.FromJev("test"),
    fit: jev.ScoreAnswer(3.0, 3, 1.0, dict.new()),
    capacity: jev.ScoreAnswer(2.0, 2, 1.0, dict.new()),
    eligible: 1.0,
    route: jev.ChoiceAnswer(route, 0.9, dict.from_list(odds)),
    partner: option.None,
    rank:,
    rules_route: route,
    boost: 0.0,
    position: 1,
    pool: 1,
    candidates: [],
    partner_answer: option.None,
    tokens: 0,
  )
}

fn mail(to: option.Option(String)) -> mailer.Config {
  mailer.Config(
    key: option.None,
    from: mailer.default_from,
    to:,
    public_url: "http://vindor.test",
    out_dir: ".",
  )
}

pub fn alert_keeps_the_best_that_are_not_a_pass_test() {
  let n = fn(id) { notice(id, "2026-12-20", "text") }
  let kept =
    alert.pick(
      [
        judged(n("low"), "prime", 0.44, []),
        judged(n("pass"), "pass", 0.9, []),
        judged(n("b"), "team", 0.6, []),
        judged(n("a"), "prime", 0.8, []),
        judged(n("edge"), "team", 0.45, []),
      ],
      0.45,
      2,
    )
  assert list.map(kept, fn(m) { m.contract.id }) == ["a", "b"]
}

pub fn days_and_day_names_test() {
  assert alert.days_until("2026-12-04", "2026-12-11") == Ok(7)
  assert alert.days_until("2026-12-30", "2027-01-02") == Ok(3)
  assert alert.days_until("2026-12-04", "2026-12-01") == Ok(-3)
  assert alert.days_until("2026-12-04", "soon") == Error(Nil)
  // 2026-12-04 is a Friday.
  assert alert.day_name("2026-12-04", 0) == "today"
  assert alert.day_name("2026-12-04", 1) == "tomorrow"
  assert alert.day_name("2026-12-04", 3) == "Monday"
  assert alert.due_text("2026-12-04", "2026-12-18") == "Dec 18 (in 14 days)"
}

pub fn reminders_come_at_7_days_and_at_2_days_once_each_test() {
  let star = fn(id, deadline, seven, two) {
    alert.Tracked(
      notice(id, deadline, "text"),
      seven,
      two,
      pursuit.Tracking,
      "next step",
    )
  }
  let due =
    alert.due_reminders(
      [
        star("far", "2026-12-20", False, False),
        star("week", "2026-12-10", False, False),
        star("week-told", "2026-12-10", True, False),
        star("soon", "2026-12-06", True, False),
        star("soon-told", "2026-12-06", True, True),
        // Tracked late: only the 2-day reminder still applies.
        star("late", "2026-12-05", False, False),
        star("gone", "2026-12-01", False, False),
      ],
      "2026-12-04",
    )
  assert list.map(due, fn(r) { #(r.contract.id, r.which, r.days) })
    == [#("late", 2, 1), #("soon", 2, 2), #("week", 7, 6)]
}

pub fn a_reminder_shows_the_pursuits_stage_and_its_next_step_test() {
  let reminder =
    alert.Reminder(
      notice("a", "2026-12-20", "text"),
      6,
      7,
      pursuit.BidReady,
      "Write the proposal.",
    )
  let digest =
    alert.Digest(
      today: "2026-12-14",
      fresh: [],
      reminders: [reminder],
      new_notices: 0,
      judged: 0,
      cutoff: 0.45,
    )
  let email = alert.render(digest, "http://vindor.test")
  assert string.contains(email.html, "Bid ready")
  assert string.contains(email.html, "Write the proposal.")
  assert string.contains(email.text, "Bid ready")
  assert string.contains(email.text, "Write the proposal.")
}

pub fn tracked_carries_the_pursuits_stage_and_the_guides_next_step_test() {
  use conn <- memory
  let today = "2026-12-04"
  let a = notice("a", "2026-12-20", "text")
  ingest.apply(conn, [a], "2026-12-01T06:00:00Z")
  let assert Ok(#(_, True)) = pursuit.track(conn, "a", "2026-12-02T09:00:00Z")
  let assert Ok(p) =
    pursuit.move(conn, "a", pursuit.Pursuing, "2026-12-03T09:00:00Z")
  let assert [found] = alert.tracked(conn, today)
  assert found.stage == pursuit.Pursuing
  assert found.next == pursuit.guide(conn, p, today).next
}

pub fn nothing_is_emailed_twice_and_a_failed_send_is_retried_test() {
  use conn <- memory
  let today = "2026-12-04"
  let a = notice("a", "2026-12-20", "one")
  let b = notice("b", "2026-12-20", "two")
  ingest.apply(conn, [a, b], "2026-12-04T06:00:00Z")
  assert list.sort(alert.candidate_ids(conn, today), string.compare)
    == ["a", "b"]

  let digest =
    alert.Digest(
      today:,
      fresh: [judged(a, "prime", 0.8, [])],
      reminders: [],
      new_notices: 2,
      judged: 2,
      cutoff: 0.45,
    )
  let email = alert.render(digest, "http://vindor.test")
  let sent = option.Some(#(digest, email))
  let to = mail(option.Some("me@example.com"))

  // Refused by the mail provider: everything is still waiting.
  let refused =
    alert.record(conn, sent, to, mailer.Refused("no"), "2026-12-04T07:00:00Z")
  assert refused == alert.NotSent("no")
  assert list.length(alert.candidate_ids(conn, today)) == 2

  // A dry run sends nothing, so it records nothing as sent either.
  let assert alert.DryRun(..) =
    alert.record(conn, sent, to, mailer.Written("f"), "2026-12-04T07:01:00Z")
  assert list.length(alert.candidate_ids(conn, today)) == 2

  // Accepted: `a` was emailed, and `b` was looked at and not kept.
  let accepted =
    alert.record(
      conn,
      sent,
      to,
      mailer.Accepted("re_1"),
      "2026-12-04T07:02:00Z",
    )
  assert accepted == alert.Sent("re_1", 1, 0)
  assert alert.candidate_ids(conn, today) == []
  assert db.count(conn, "alert_items") == 1

  // Tomorrow's ingest brings `c`: only `c` is a candidate.
  ingest.apply(
    conn,
    [a, b, notice("c", "2026-12-22", "three")],
    "2026-12-05T06:00:00Z",
  )
  assert alert.candidate_ids(conn, "2026-12-05") == ["c"]
}

pub fn a_sent_reminder_is_not_sent_again_test() {
  use conn <- memory
  let today = "2026-12-04"
  let a = notice("a", "2026-12-10", "one")
  ingest.apply(conn, [a], "2026-12-01T06:00:00Z")
  let assert Ok(#(_, True)) = pursuit.track(conn, "a", "2026-12-02T09:00:00Z")
  let assert [reminder] = alert.due_reminders(alert.tracked(conn, today), today)
  assert reminder.which == 7
  let digest =
    alert.Digest(
      today:,
      fresh: [],
      reminders: [reminder],
      new_notices: 0,
      judged: 0,
      cutoff: 0.45,
    )
  let email = alert.render(digest, "http://vindor.test")
  assert email.subject == "Vindor: 1 tracked notice is due soon"
  alert.record(
    conn,
    option.Some(#(digest, email)),
    mail(option.Some("me@example.com")),
    mailer.Accepted("re_2"),
    "2026-12-04T07:00:00Z",
  )
  assert alert.due_reminders(alert.tracked(conn, today), today) == []
  // Four days later the 2-day reminder is due.
  let assert [later] =
    alert.due_reminders(alert.tracked(conn, "2026-12-08"), "2026-12-08")
  assert later.which == 2
  // Once the bid is in, or the notice is passed on, no reminder is due.
  let at = "2026-12-07T09:00:00Z"
  let assert Ok(_) = pursuit.move(conn, "a", pursuit.Passed, at)
  assert alert.due_reminders(alert.tracked(conn, "2026-12-08"), "2026-12-08")
    == []
}

// --- pursuits -------------------------------------------------------------------

/// The stages and the moves between them are a table: every pair of stages
/// is either in it or refused.
pub fn a_pursuit_moves_only_along_the_table_test() {
  let allowed = [
    #(pursuit.Tracking, [pursuit.Pursuing, pursuit.Passed]),
    #(pursuit.Pursuing, [pursuit.BidReady, pursuit.Tracking, pursuit.Passed]),
    #(pursuit.BidReady, [pursuit.Submitted, pursuit.Pursuing, pursuit.Passed]),
    #(pursuit.Submitted, [pursuit.Won, pursuit.Lost, pursuit.BidReady]),
    #(pursuit.Won, [pursuit.Submitted]),
    #(pursuit.Lost, [pursuit.Submitted]),
    #(pursuit.Passed, [pursuit.Tracking]),
  ]
  assert list.map(pursuit.stages, fn(stage) { #(stage, pursuit.moves(stage)) })
    == allowed
  // No stage moves to itself, and every slug reads back.
  assert list.all(pursuit.stages, fn(stage) {
    !list.contains(pursuit.moves(stage), stage)
    && pursuit.parse(pursuit.slug(stage)) == Ok(stage)
  })
  assert pursuit.parse("board") == Error(Nil)

  use conn <- memory
  ingest.apply(conn, [notice("a", "2026-12-20", "one")], "2026-12-01T06:00:00Z")
  assert pursuit.track(conn, "nope", "t0") == Error(pursuit.NoSuchNotice)
  assert pursuit.move(conn, "a", pursuit.Pursuing, "t0")
    == Error(pursuit.NotTracked)
  let assert Ok(#(started, True)) = pursuit.track(conn, "a", "t1")
  assert started.stage == pursuit.Tracking
  // Tracking again changes nothing.
  let assert Ok(#(_, False)) = pursuit.track(conn, "a", "t2")
  // Every pair of stages: the move works exactly when the table lists it.
  list.each(pursuit.stages, fn(from) {
    list.each(pursuit.stages, fn(to) {
      let _ =
        sqlight.query(
          "update pursuits set stage = ? where contract_id = 'a'",
          on: conn,
          with: [sqlight.text(pursuit.slug(from))],
          expecting: decode.success(Nil),
        )
      let moved = pursuit.move(conn, "a", to, "t3")
      case list.contains(pursuit.moves(from), to) {
        True -> {
          let assert Ok(after) = moved
          assert after.stage == to
          let assert Ok(stored) = pursuit.get(conn, "a")
          assert stored.stage == to
        }
        False -> {
          assert moved == Error(pursuit.NotAllowed(from, to))
          let assert Ok(stored) = pursuit.get(conn, "a")
          assert stored.stage == from
        }
      }
    })
  })
  assert pursuit.describe(pursuit.NotAllowed(pursuit.Won, pursuit.Tracking))
    == "A pursuit at Won cannot move to Tracking. From Won it can go to: Submitted."
}

/// A pursuit keeps its history in order: the stage moves, the facts that
/// changed, the notes. Saving the same facts twice writes nothing.
pub fn a_pursuit_keeps_its_history_test() {
  use conn <- memory
  ingest.apply(conn, [notice("a", "2026-12-20", "one")], "2026-12-01T06:00:00Z")
  let assert Ok(_) = pursuit.track(conn, "a", "2026-12-02T09:00:00Z")
  let assert Ok(_) =
    pursuit.move(conn, "a", pursuit.Pursuing, "2026-12-03T09:00:00Z")
  let facts =
    pursuit.Facts(
      role: "sub",
      partner: "  Acme Paving  ",
      partner_secured: True,
      held_before: "no",
    )
  let assert Ok(with_facts) =
    pursuit.set_facts(conn, "a", facts, "2026-12-03T10:00:00Z")
  assert with_facts.partner == "Acme Paving"
  assert with_facts.partner_secured
  // The same facts again: no new line.
  let assert Ok(_) = pursuit.set_facts(conn, "a", facts, "2026-12-03T11:00:00Z")
  // One fact changes: only that one is written.
  let assert Ok(_) =
    pursuit.set_facts(
      conn,
      "a",
      pursuit.Facts(..facts, partner_secured: False),
      "2026-12-03T12:00:00Z",
    )
  assert pursuit.note(conn, "a", "  Called the contracting officer.  ", "t5")
    == Ok(Nil)
  assert pursuit.note(conn, "a", "   ", "t6")
    == Error(pursuit.Invalid("A note needs some text."))
  // A partner cannot be secured without a name, and a role is one of three.
  let assert Ok(nameless) =
    pursuit.set_facts(
      conn,
      "a",
      pursuit.Facts(
        role: "sub",
        partner: "",
        partner_secured: True,
        held_before: "no",
      ),
      "t7",
    )
  assert !nameless.partner_secured
  let assert Error(pursuit.Invalid(_)) =
    pursuit.set_facts(conn, "a", pursuit.Facts(..facts, role: "boss"), "t8")

  assert list.reverse(pursuit.events(conn, "a"))
    |> list.map(fn(e) { #(e.kind, e.from, e.to, e.text) })
    == [
      #("stage", "", "tracking", ""),
      #("stage", "tracking", "pursuing", ""),
      #(
        "facts",
        "",
        "",
        "Role: subcontractor. Partner: Acme Paving, secured. Held this work before: no.",
      ),
      #("facts", "", "", "Partner: Acme Paving, not secured yet."),
      #("note", "", "", "Called the contracting officer."),
      #("facts", "", "", "Partner: none."),
    ]
  // A pursuit that has moved on keeps its history: it cannot be dropped.
  let assert Error(pursuit.Invalid(_)) = pursuit.untrack(conn, "a")
  let assert Ok(_) = pursuit.move(conn, "a", pursuit.Tracking, "t9")
  assert pursuit.untrack(conn, "a") == Ok(Nil)
  assert pursuit.get(conn, "a") == Error(Nil)
  assert pursuit.events(conn, "a") == []
  assert pursuit.ids(conn) == []
}

/// The first reading is saved with the pursuit: who gave it (Jev with its
/// versioned name, or the rules with the reason Jev was not asked), the
/// route and its probability. A rules answer is never stored as Jev's.
pub fn a_reading_is_saved_with_its_source_test() {
  use conn <- memory
  let a = notice("a", "2026-12-20", "one")
  ingest.apply(conn, [a], "2026-12-01T06:00:00Z")
  let assert Ok(_) = pursuit.track(conn, "a", "2026-12-02T09:00:00Z")
  let by_jev =
    matcher.Match(
      ..judged(a, "team", 0.8, [#("team", 0.62), #("prime", 0.3)]),
      source: matcher.FromJev("jev-9.9.9"),
    )
  let read = pursuit.reading_of(by_jev, "2026-12-02T09:00:01Z")
  assert read.source == "jev"
  assert read.detail == "jev-9.9.9"
  assert read.route == "team"
  assert read.route_probability == 0.62
  assert pursuit.save_reading(conn, "a", read) == Ok(Nil)
  // Jev is off, or its call failed: the rules answer, and it says so.
  let by_rules =
    matcher.Match(
      ..judged(a, "pass", 0.2, [#("pass", 1.0)]),
      source: matcher.FromRules("TYPESAFE_API_KEY not set"),
    )
  assert pursuit.save_reading(
      conn,
      "a",
      pursuit.reading_of(by_rules, "2026-12-03T09:00:00Z"),
    )
    == Ok(Nil)
  let assert [newest, first] = pursuit.readings(conn, "a")
  assert #(first.source, first.detail, first.route, first.route_probability)
    == #("jev", "jev-9.9.9", "team", 0.62)
  assert #(newest.source, newest.detail, newest.route)
    == #("rules", "TYPESAFE_API_KEY not set", "pass")
  assert pursuit.events(conn, "a")
    |> list.filter(fn(e) { e.kind == "reading" })
    |> list.map(fn(e) { e.text })
    == [
      "The rules read this notice as: Pass. Jev was not asked: TYPESAFE_API_KEY not set.",
      "Jev (jev-9.9.9) read this notice as: Team up, 62%.",
    ]
  // A reading for a notice that is not tracked is refused.
  assert pursuit.save_reading(conn, "zzz", read) == Error(pursuit.NotTracked)
  // What the page gets: the stage, the days left and the moves on offer.
  let assert Ok(found) = pursuit.get(conn, "a")
  let shown = json.to_string(pursuit.to_json(found, "2026-12-10"))
  assert string.contains(shown, "\"stage\":\"tracking\"")
  assert string.contains(shown, "\"days_left\":10")
  assert string.contains(shown, "\"stage\":\"pursuing\",\"label\":\"Pursuing\"")
}

/// The guide comes from the pursuit's log: with nothing asked, the rules
/// read the notice on the fly and nothing is written; asking writes the
/// answers; ticks are decisions in the log; and the guide at any earlier
/// event reads back as it stood then.
pub fn a_pursuit_is_guided_from_its_log_test() {
  use conn <- memory
  ingest.apply(
    conn,
    [
      notice(
        "a",
        "2026-12-20",
        "A bid bond is required. Past performance: three similar projects.",
      ),
    ],
    "2026-12-01T06:00:00Z",
  )
  let assert Ok(#(p, True)) = pursuit.track(conn, "a", "2026-12-02T09:00:00Z")
  // Nothing asked yet: the rules read the notice now, and write nothing.
  let first = pursuit.guide(conn, p, "2026-12-02")
  assert list.map(first.items, fn(i) { #(i.id, i.status, i.source) })
    == [
      #("bonding", "needed", "rules"),
      #("past_performance", "needed", "rules"),
    ]
  assert string.starts_with(first.next, "Read the notice and decide")
  assert list.length(pursuit.events(conn, "a")) == 1
  // Asking with no key: the rules answer, the log says why Jev was not asked.
  assert pursuit.ask(conn, "a", option.None, "2026-12-03T09:00:00Z") == Ok(Nil)
  let assert [asked, ..] = pursuit.events(conn, "a")
  assert asked.kind == "answer"
  assert asked.text
    == "The rules read the notice for the checklist. Jev is off: TYPESAFE_API_KEY is not set. Rules: Line up a surety for the bonds it asks for, found; Rules: Gather past-performance references, found."
  // Pursuing with a role: the next step is the first item not done.
  let assert Ok(_) =
    pursuit.move(conn, "a", pursuit.Pursuing, "2026-12-04T09:00:00Z")
  let assert Ok(p) =
    pursuit.set_facts(
      conn,
      "a",
      pursuit.Facts(
        role: "prime",
        partner: "",
        partner_secured: False,
        held_before: "",
      ),
      "2026-12-04T10:00:00Z",
    )
  assert pursuit.guide(conn, p, "2026-12-04").next
    == "Next on the list: Line up a surety for the bonds it asks for."
  // A tick is a decision in the log; the same tick again writes nothing.
  assert pursuit.tick(conn, "a", "bonding", True, "2026-12-05T09:00:00Z")
    == Ok(Nil)
  assert pursuit.tick(conn, "a", "bonding", True, "2026-12-05T09:01:00Z")
    == Ok(Nil)
  assert pursuit.tick(conn, "a", "pricing", True, "2026-12-05T09:02:00Z")
    == Error(pursuit.Invalid("There is no checklist item pricing."))
  let ticked = pursuit.guide(conn, p, "2026-12-05")
  assert ticked.next == "Next on the list: Gather past-performance references."
  assert list.filter(ticked.items, fn(i) { i.done })
    |> list.map(fn(i) { i.id })
    == ["bonding"]
  let assert Ok(_) =
    pursuit.tick(conn, "a", "past_performance", True, "2026-12-06T09:00:00Z")
  assert pursuit.guide(conn, p, "2026-12-06").next
    == "Everything on the list is done. Move it to Bid ready."
  // The history, oldest first: every event is in the log, numbered.
  let history = list.reverse(pursuit.events(conn, "a"))
  assert list.map(history, fn(e) { #(e.id, e.kind) })
    == [
      #(1, "stage"),
      #(2, "answer"),
      #(3, "stage"),
      #(4, "facts"),
      #(5, "decision"),
      #(6, "decision"),
    ]
  // The guide as it stood after the move to Pursuing: no role yet, nothing
  // ticked, on that day.
  let assert Ok(then) = pursuit.guide_at(conn, "a", 3)
  assert then.next == "Say whether you bid as the prime or as a sub."
  assert list.all(then.items, fn(i) { !i.done })
  let assert Ok(later) = pursuit.guide_at(conn, "a", 5)
  assert later.next == "Next on the list: Gather past-performance references."
  assert pursuit.guide_at(conn, "a", 7)
    == Error(pursuit.Invalid("This pursuit's history has no event 7."))
  assert pursuit.guide_at(conn, "a", 0)
    == Error(pursuit.Invalid("This pursuit's history has no event 0."))
  // Past the deadline the next step says so, whatever is on the list.
  assert pursuit.guide(conn, p, "2026-12-21").next
    == "The deadline has passed. Move it to Passed."
}

/// Events written before the log kept its own fields still fold: a facts
/// line's role is read from its text, and a row of an unknown kind is
/// skipped, not fatal.
pub fn old_history_rows_still_fold_test() {
  use conn <- memory
  ingest.apply(conn, [notice("a", "2026-12-20", "one")], "2026-12-01T06:00:00Z")
  let assert Ok(#(p, True)) = pursuit.track(conn, "a", "2026-12-02T09:00:00Z")
  let assert Ok(Nil) =
    sqlight.exec(
      "insert into pursuit_events (owner, contract_id, at, kind, from_stage, to_stage, text)
       values ('local', 'a', 't1', 'stage', 'tracking', 'pursuing', ''),
              ('local', 'a', 't2', 'facts', '', '', 'Role: subcontractor. Partner: none.'),
              ('local', 'a', 't3', 'mystery', '', '', 'From some later version.')",
      conn,
    )
  let assert Ok(state) =
    waggle.state_at(
      pursuit.log(conn, "a", "t9"),
      pursuit.start(),
      pursuit.apply,
      3,
    )
  assert #(state.stage, state.role) == #("pursuing", "sub")
  let assert Ok(contents) = waggle.read_contents(pursuit.log(conn, "a", "t9"))
  assert list.length(contents.events) == 3
  assert list.map(contents.skipped, fn(s) { s.n }) == [4]
  // The guide still reads.
  assert pursuit.guide(conn, p, "2026-12-02").next
    == "Read the notice and decide whether to pursue it."
}

/// Stars came before pursuits: each one becomes a pursuit at Tracking that
/// keeps its reminder flags, and the old table goes.
pub fn a_star_becomes_a_pursuit_test() {
  use conn <- memory
  ingest.apply(
    conn,
    [notice("a", "2026-12-10", "one"), notice("b", "2026-12-20", "two")],
    "2026-12-01T06:00:00Z",
  )
  let assert Ok(Nil) =
    sqlight.exec(
      "create table stars (
         contract_id text primary key, at text not null,
         reminded_7 integer not null default 0,
         reminded_2 integer not null default 0);
       insert into stars values ('a', '2026-12-02T08:00:00Z', 1, 0);",
      conn,
    )
  let assert Ok(Nil) = db.migrate(conn)
  let assert [only] = pursuit.all(conn)
  assert #(only.contract.id, only.stage, only.reminded_7, only.reminded_2)
    == #("a", pursuit.Tracking, True, False)
  assert only.created_at == "2026-12-02T08:00:00Z"
  let assert [event] = pursuit.events(conn, "a")
  assert event.text == "Starred before pursuits existed."
  assert db.scalar(
      conn,
      "select count(*) from sqlite_master where name = 'stars'",
      [],
    )
    == 0
  // The 7-day reminder already went out, so only the 2-day one is still due.
  assert alert.due_reminders(alert.tracked(conn, "2026-12-04"), "2026-12-04")
    == []
  let assert [due] =
    alert.due_reminders(alert.tracked(conn, "2026-12-09"), "2026-12-09")
  assert due.which == 2
  // Migrating again is harmless.
  let assert Ok(Nil) = db.migrate(conn)
  assert list.length(pursuit.all(conn)) == 1
}

pub fn the_email_links_every_notice_and_has_a_text_part_test() {
  let a = notice("a", "2026-12-07", "one")
  let b = Contract(..notice("b", "2026-12-20", "two"), title: "R&D <phase 2>")
  let digest =
    alert.Digest(
      today: "2026-12-04",
      fresh: [
        judged(a, "team", 0.8, [#("team", 0.5), #("prime", 0.4)]),
        judged(b, "prime", 0.6, [#("prime", 0.9), #("team", 0.1)]),
      ],
      reminders: [],
      new_notices: 30,
      judged: 12,
      cutoff: 0.45,
    )
  let email = alert.render(digest, "http://vindor.test")
  assert email.subject == "Vindor: 2 new notices worth a look (1 closes Monday)"
  list.each([a, b], fn(c) {
    assert string.contains(email.html, "href=\"" <> c.link <> "\"")
    assert string.contains(email.text, c.link)
  })
  // Only the first was a close call.
  assert list.length(string.split(email.html, "close call")) == 2
  // Titles from SAM.gov are escaped in HTML and left alone in text.
  assert string.contains(email.html, "R&amp;D &lt;phase 2&gt;")
  assert !string.contains(email.html, "<phase 2>")
  assert string.contains(email.text, "R&D <phase 2>")
  assert string.contains(email.html, "http://vindor.test")
}

pub fn mail_is_a_dry_run_without_a_key_or_a_recipient_test() {
  assert !mailer.live(mail(option.Some("me@example.com")))
  assert mailer.mode(mail(option.None)) == "dry run: no RESEND_API_KEY"
  let ready =
    mailer.Config(..mail(option.Some("me@example.com")), key: option.Some("k"))
  assert mailer.live(ready)
  assert !mailer.live(mailer.Config(..ready, to: option.None))
  let body =
    mailer.request_body(
      "Vindor <a@b.c>",
      "me@example.com",
      mailer.Email("Subject", "<p>hi</p>", "hi"),
    )
  assert string.contains(body, "\"to\":[\"me@example.com\"]")
  assert string.contains(body, "\"text\":\"hi\"")
  assert mailer.refusal(
      403,
      "{\"statusCode\":403,\"name\":\"validation_error\",\"message\":\"Not allowed\"}",
    )
    == "Resend refused it (403): Not allowed"
}

pub fn a_daily_job_is_off_then_ok_then_late_test() {
  let assert Ok(now) = timestamp.parse_rfc3339("2026-12-04T12:00:00Z")
  let check = fn(at, ok) {
    health.daily(now, at, ok, "what went wrong", "never ran", "ran").0
  }
  assert check("", True) == "off"
  assert check("2026-12-04T06:00:00Z", True) == "ok"
  assert check("2026-12-03T09:00:00Z", True) == "fail"
  assert check("2026-12-04T06:00:00Z", False) == "fail"
}

// --- stats: the arithmetic ------------------------------------------------------

/// Close enough for a statistic printed to four places.
fn near(got: Result(Float, Nil), want: Float) -> Bool {
  case got {
    Ok(x) -> float.absolute_value(x -. want) <. 0.000001
    Error(Nil) -> False
  }
}

fn stats_memory(run: fn(sqlight.Connection) -> a) -> a {
  use conn <- sqlight.with_connection(":memory:")
  let assert Ok(Nil) = store.migrate(conn)
  run(conn)
}

/// Socrata's shape: numbers as text, null keys left out.
const txdot_sample = "[
  {\"ccsj\":\"0001-01-001\",\"let_date\":\"2026-01-08T13:00:00.000\",\"rank\":\"1\",\"vendor_name\":\"ALPHA\",\"total\":\"100.0\",\"estimate\":\"125.0\",\"item_rows\":\"2\",\"item_sum\":\"100.004\",\"county\":\"Travis\"},
  {\"ccsj\":\"0001-01-001\",\"let_date\":\"2026-01-08T13:00:00.000\",\"rank\":\"2\",\"vendor_name\":\"BETA\",\"total\":\"110.0\",\"estimate\":\"125.0\",\"item_rows\":\"2\",\"item_sum\":\"110.0\"},
  {\"ccsj\":\"0001-01-001\",\"let_date\":\"2026-01-08T13:00:00.000\",\"rank\":\"2\",\"vendor_name\":\"GAMMA\",\"total\":\"110.0\",\"estimate\":\"125.0\",\"item_rows\":\"2\",\"item_sum\":\"110.0\"},
  {\"ccsj\":\"0001-01-001\",\"let_date\":\"2026-01-08T13:00:00.000\",\"rank\":\"3\",\"vendor_name\":\"DELTA\",\"total\":\"120.0\",\"estimate\":\"125.0\",\"item_rows\":\"4\",\"item_sum\":\"240.0\"},
  {\"ccsj\":\"0002-02-002\",\"let_date\":\"2026-02-05T13:00:00.000\",\"rank\":\"1\",\"vendor_name\":\"ALPHA\",\"total\":\"50\",\"item_rows\":\"1\",\"item_sum\":\"50\"}
]"

pub fn txdot_pull_groups_bids_test() {
  use conn <- stats_memory
  let assert Ok(rows) = txdot.parse_bids(txdot_sample)
  assert list.length(rows) == 5
  let assert Ok(pulled) = txdot.store_bids(conn, rows, "now", "then")
  // The joint bid (two names, rank 2) is one bid.
  assert pulled.lettings == 2
  assert pulled.bids == 4

  let assert [first, second] = txdot.lettings(conn)
  assert first.ccsj == "0001-01-001"
  assert first.let_date == "2026-01-08"
  assert first.totals == [100.0, 110.0, 120.0]
  assert first.estimate == 125.0
  // A missing estimate is 0, never a guess.
  assert second.estimate == 0.0

  // The doubled item rows and the joint bid are both reported for review;
  // four tenths of a cent of rounding is not.
  let found = store.findings(conn)
  let count = fn(id: String) {
    list.find(found, fn(f) { f.id == id })
    |> option.from_result
    |> option.map(fn(f) { f.count })
  }
  assert count("txdot-item-sum") == option.Some(1)
  assert count("txdot-joint-bids") == option.Some(1)
  assert count("txdot-rank-order") == option.None

  // Running it again replaces; it does not add.
  let assert Ok(again) = txdot.store_bids(conn, rows, "later", "then")
  assert again.bids == 4
  assert list.length(txdot.lettings(conn)) == 2
}

/// A source that suddenly returns almost nothing is an outage: keep the data.
pub fn txdot_pull_keeps_data_through_an_outage_test() {
  use conn <- stats_memory
  let row = fn(n: Int) {
    txdot.BidRow(
      ccsj: "0001-01-00" <> int_text(n),
      let_date: "2026-01-08",
      rank: 1,
      vendor: "ALPHA",
      total: 10.0,
      estimate: 12.0,
      item_rows: 1,
      item_sum: 10.0,
      county: "",
      district: "",
      project_type: "",
      project_class: "",
    )
  }
  let assert Ok(_) =
    txdot.store_bids(conn, list.map([1, 2, 3, 4, 5, 6], row), "now", "")
  let assert Error(_) = txdot.store_bids(conn, [], "later", "")
  assert list.length(txdot.lettings(conn)) == 6
}

fn int_text(n: Int) -> String {
  string.inspect(n)
}

pub fn winners_curse_page_test() {
  use conn <- stats_memory
  // No data: the page says how to load it and prints no numbers.
  let empty = txdot.winners_curse(conn)
  assert empty.tiles == []
  assert empty.state == doc.NoData(how: txdot.how_to_load)

  let assert Ok(rows) = txdot.parse_bids(txdot_sample)
  let assert Ok(_) = txdot.store_bids(conn, rows, "now", "then")
  let page = txdot.winners_curse(conn)
  assert page.state == doc.Live
  let tile = fn(label: String) {
    let assert Ok(t) = list.find(page.tiles, fn(t) { t.label == label })
    t.value
  }
  assert tile("Lettings") == doc.Count(2)
  assert tile("Bids") == doc.Count(4)
  // One letting has two or more bids: (110 - 100) / 100.
  assert tile("Money left on the table") == doc.Share(0.1)
  // Only the letting with an estimate counts: 100 / 125.
  assert tile("Low bid ÷ estimate") == doc.Ratio(0.8)
  assert tile("One bid only") == doc.Share(0.5)
}

// --- stats: item prices ----------------------------------------------------------

/// Bid 1 prices three items unevenly. Bid 2 is a joint bid, so each of its
/// rows comes twice; it doubles every estimate and skips an alternate.
const txdot_item_sample = "[
  {\"ccsj\":\"0001-01-001\",\"let_date\":\"2026-01-08T13:00:00.000\",\"rank\":\"1\",\"seq\":\"1.0\",\"code\":\"100-7001\",\"description\":\"ITEM 1\",\"unit\":\"CY\",\"quantity\":\"100.0\",\"price\":\"12.0\",\"est_price\":\"10.0\"},
  {\"ccsj\":\"0001-01-001\",\"let_date\":\"2026-01-08T13:00:00.000\",\"rank\":\"1\",\"seq\":\"2.0\",\"code\":\"100-7002\",\"description\":\"ITEM 2\",\"unit\":\"CY\",\"quantity\":\"50.0\",\"price\":\"30.0\",\"est_price\":\"40.0\"},
  {\"ccsj\":\"0001-01-001\",\"let_date\":\"2026-01-08T13:00:00.000\",\"rank\":\"1\",\"seq\":\"3.0\",\"code\":\"100-7003\",\"description\":\"ITEM 3\",\"unit\":\"CY\",\"quantity\":\"10.0\",\"price\":\"500.0\",\"est_price\":\"100.0\"},
  {\"ccsj\":\"0001-01-001\",\"let_date\":\"2026-01-08T13:00:00.000\",\"rank\":\"2\",\"seq\":\"1.0\",\"code\":\"100-7001\",\"description\":\"ITEM 1\",\"unit\":\"CY\",\"quantity\":\"100.0\",\"price\":\"20.0\",\"est_price\":\"10.0\"},
  {\"ccsj\":\"0001-01-001\",\"let_date\":\"2026-01-08T13:00:00.000\",\"rank\":\"2\",\"seq\":\"2.0\",\"code\":\"100-7002\",\"description\":\"ITEM 2\",\"unit\":\"CY\",\"quantity\":\"50.0\",\"price\":\"80.0\",\"est_price\":\"40.0\"},
  {\"ccsj\":\"0001-01-001\",\"let_date\":\"2026-01-08T13:00:00.000\",\"rank\":\"2\",\"seq\":\"3.0\",\"code\":\"100-7003\",\"description\":\"ITEM 3\",\"unit\":\"CY\",\"quantity\":\"0.0\",\"price\":\"0.0\",\"est_price\":\"100.0\"},
  {\"ccsj\":\"0001-01-001\",\"let_date\":\"2026-01-08T13:00:00.000\",\"rank\":\"2\",\"seq\":\"1.0\",\"code\":\"100-7001\",\"description\":\"ITEM 1\",\"unit\":\"CY\",\"quantity\":\"100.0\",\"price\":\"20.0\",\"est_price\":\"10.0\"},
  {\"ccsj\":\"0001-01-001\",\"let_date\":\"2026-01-08T13:00:00.000\",\"rank\":\"2\",\"seq\":\"2.0\",\"code\":\"100-7002\",\"description\":\"ITEM 2\",\"unit\":\"CY\",\"quantity\":\"50.0\",\"price\":\"80.0\",\"est_price\":\"40.0\"},
  {\"ccsj\":\"0001-01-001\",\"let_date\":\"2026-01-08T13:00:00.000\",\"rank\":\"2\",\"seq\":\"3.0\",\"code\":\"100-7003\",\"description\":\"ITEM 3\",\"unit\":\"CY\",\"quantity\":\"0.0\",\"price\":\"0.0\",\"est_price\":\"100.0\"}
]"

pub fn next_month_test() {
  assert items.next_month("2025-03") == Ok("2025-04")
  assert items.next_month("2025-12") == Ok("2026-01")
  assert items.next_month("2025-13") == Error(Nil)
  assert items.next_month("soon") == Error(Nil)
}

pub fn item_rows_are_digested_test() {
  let assert Ok(rows) = items.parse_items(txdot_item_sample)
  assert list.length(rows) == 9
  let month = items.digest("2026-01", rows)
  let tally = fn(kind: String, key: String) {
    let assert Ok(t) =
      list.find(month.tallies, fn(t) { t.0 == kind && t.1 == key })
    t.2
  }
  // The joint bid's repeats are dropped, and counted.
  assert list.length(month.items) == 6
  assert tally("rows", "all") == 6
  assert tally("duplicate", "all") == 3
  // The alternate nobody priced is in no ratio and no digit count.
  assert tally("unpriced", "all") == 1
  assert tally("no-estimate", "all") == 0
  assert tally("unscored", "all") == 0
  // Prices 12, 30, 500, 20, 80.
  assert list.map(["1", "2", "3", "5", "8", "9"], tally("digit", _))
    == [1, 1, 1, 1, 1, 0]
  // Ratios 1.2, 0.75, 5, 2, 2 in the bins 0.5–0.8, 0.8–1.25, 2–4, 4 and over.
  assert list.map(["0", "1", "2", "3", "4", "5", "6"], tally("ratio", _))
    == [0, 0, 1, 1, 0, 2, 1]

  let assert Ok(uneven) = list.find(month.scores, fn(s) { s.rank == 1 })
  assert near(Ok(uneven.overall), 1.925)
  assert near(Ok(uneven.unbalance), 0.828083)
  assert uneven.items == 3 && uneven.scored == 3
  let assert Ok(even) = list.find(month.scores, fn(s) { s.rank == 2 })
  assert near(Ok(even.unbalance), 0.0)
  assert even.items == 3 && even.scored == 2
}

pub fn item_pages_test() {
  use conn <- stats_memory
  // Nothing fetched: no numbers.
  assert screens.unbalanced(conn).tiles == []
  assert screens.bid_rigging(conn).tiles == []
  assert screens.letting(conn, "0001-01-001", "2026-01-08") == Error(Nil)

  let assert Ok(bids) = txdot.parse_bids(txdot_sample)
  let assert Ok(_) = txdot.store_bids(conn, bids, "now", "then")
  let assert Ok(rows) = items.parse_items(txdot_item_sample)
  let month = items.digest("2026-01", rows)
  let assert Ok(Nil) = items.store_month(conn, month, "9|x")
  // Storing the month again replaces it.
  let assert Ok(Nil) = items.store_month(conn, month, "9|x")
  assert items.total(conn, "rows") == 6
  assert items.digit_counts(conn) == [1, 1, 1, 0, 1, 0, 0, 1, 0]
  assert items.ratio_counts(conn) == [0, 0, 1, 1, 0, 2, 1]

  // Position is by total: bid 1 (100) is lowest, the joint bid (110) second.
  let assert [first, second] = items.scored(conn)
  assert first.rank == 1 && first.position == 1 && first.bids == 3
  assert second.rank == 2 && second.position == 2

  let tile = fn(page: doc.Document, label: String) {
    let assert Ok(t) = list.find(page.tiles, fn(t) { t.label == label })
    t.value
  }
  let page = screens.unbalanced(conn)
  assert page.state == doc.Live
  assert tile(page, "Unit prices") == doc.Count(5)
  assert tile(page, "Bids scored") == doc.Count(2)
  let assert doc.Ratio(low) = tile(page, "Index of the low bid")
  assert near(Ok(low), 0.828083)
  assert tile(page, "Priced near the estimate") == doc.Share(0.2)

  // One letting has three bids: 100, 110, 120.
  let page = screens.bid_rigging(conn)
  assert tile(page, "Lettings screened") == doc.Count(1)
  let assert doc.Share(spread) = tile(page, "Spread of bids")
  assert near(Ok(spread), 0.090909)
  let assert doc.Ratio(distance) = tile(page, "Relative distance")
  assert near(Ok(distance), 1.414214)
  assert tile(page, "Unit prices read") == doc.Count(5)

  let assert Ok(page) = screens.letting(conn, "0001-01-001", "2026-01-08")
  assert tile(page, "Bids") == doc.Count(3)
  assert tile(page, "Low bid") == doc.Dollars(100.0)
  assert tile(page, "Money left on the table") == doc.Share(0.1)
  let assert [bidders, low_items] = page.tables
  assert list.length(bidders.rows) == 3
  assert list.length(low_items.rows) == 3
  // The largest item by estimated cost comes first: 50 at $40.
  let assert [[first_item, ..], ..] = low_items.rows
  assert first_item.value == doc.Words("ITEM 2")
  // A letting with no item rows still shows its bidders.
  let assert Ok(bare) = screens.letting(conn, "0002-02-002", "2026-02-05")
  assert list.length(bare.tables) == 1
  assert bare.figures == []
}

// --- stats: federal awards -------------------------------------------------------

const award_sample = "{\"piid\": \"X1\", \"date_signed\": \"2020-11-03\", \"total_obligation\": 150.0, \"subaward_count\": 0, \"recipient\": {\"recipient_name\": \"ACME\", \"recipient_uei\": \"U1\", \"parent_recipient_uei\": null}, \"awarding_agency\": {\"toptier_agency\": {\"name\": \"Department of X\"}, \"subtier_agency\": {\"name\": \"Bureau Y\"}}, \"latest_transaction_contract_data\": {\"type_of_contract_pricing\": \"J\", \"type_of_contract_pricing_description\": \"FIRM FIXED PRICE\", \"extent_competed\": \"F\", \"extent_competed_description\": \"COMPETED UNDER SAP\", \"solicitation_procedures_description\": \"SIMPLIFIED ACQUISITION\", \"number_of_offers_received\": \"2\"}}"

const actions_sample = "{\"results\": [{\"modification_number\": \"0\", \"action_date\": \"2020-11-03\", \"action_type\": null, \"action_type_description\": null, \"federal_action_obligation\": 100.0}, {\"modification_number\": \"P00001\", \"action_date\": \"2021-02-01\", \"action_type\": \"B\", \"action_type_description\": \"SUPPLEMENTAL AGREEMENT FOR WORK WITHIN SCOPE\", \"federal_action_obligation\": 50}, {\"modification_number\": \"P00002\", \"action_date\": \"2021-03-01\", \"action_type\": \"F\", \"action_type_description\": \"TERMINATE FOR CONVENIENCE (COMPLETE OR PARTIAL)\", \"federal_action_obligation\": null}], \"page_metadata\": {\"hasNext\": false}}"

/// The search sends only keys the API documents: it ignores any other key
/// without an error, and the numbers would then be unfiltered.
pub fn federal_filters_use_documented_keys_test() {
  let sent = json.to_string(federal.filters(["D"], ["237310"]))
  let assert Ok(keys) =
    json.parse(sent, decode.dict(decode.string, decode.dynamic))
    |> result.map(dict.keys)
  assert list.sort(keys, string.compare)
    == ["award_type_codes", "naics_codes", "time_period"]
  assert string.contains(sent, "new_awards_only")
}

pub fn federal_award_and_actions_decode_test() {
  let assert Ok(award) = json.parse(award_sample, federal.award_decoder("A1"))
  assert award.piid == "X1"
  assert award.pricing == "FIRM FIXED PRICE"
  assert award.offers == option.Some(2)
  // A null is "", never a guess.
  assert award.parent_uei == ""
  let assert Ok(#(actions, more)) =
    json.parse(actions_sample, federal.actions_decoder())
  assert !more
  let assert [base, _, last] = actions
  assert base.modification == "0" && base.action_type == ""
  assert last.obligation == 0.0
}

pub fn federal_pages_test() {
  use conn <- stats_memory
  assert federal_pages.cost_overrun(conn).tiles == []
  assert federal_pages.contract_risk(conn).tiles == []

  let assert Ok(award) = json.parse(award_sample, federal.award_decoder("A1"))
  let assert Ok(#(actions, _)) =
    json.parse(actions_sample, federal.actions_decoder())
  let assert Ok(Nil) = federal.store_award(conn, award, actions, "now")
  // A second award with no base action and no offers stated.
  let other = federal.Award(..award, id: "A2", piid: "X2", offers: option.None)
  let assert Ok(Nil) =
    federal.store_award(conn, other, list.drop(actions, 1), "now")
  // Storing an award again replaces it.
  let assert Ok(Nil) = federal.store_award(conn, award, actions, "now")

  let assert [first, second] = federal.records(conn)
  assert list.map(first.actions, fn(a) { a.modification })
    == ["0", "P00001", "P00002"]
  assert federal.base(first) == Ok(100.0)
  assert federal.obligated(first) == 150.0
  assert federal.growth(first) == Ok(0.5)
  assert federal.terminated(first)
  // No base action: no growth, not a guess.
  assert federal.growth(second) == Error(Nil)

  let tile = fn(page: doc.Document, label: String) {
    let assert Ok(t) = list.find(page.tiles, fn(t) { t.label == label })
    t.value
  }
  let page = federal_pages.cost_overrun(conn)
  assert page.state == doc.Live
  assert tile(page, "Awards") == doc.Count(2)
  assert tile(page, "Obligated at award") == doc.Dollars(100.0)
  assert tile(page, "Obligated to date") == doc.Dollars(150.0)
  assert tile(page, "Obligation growth") == doc.Share(0.5)
  assert tile(page, "Awards that grew") == doc.Share(1.0)
  let assert Ok(basis) = option.to_result(page.basis, Nil)
  assert list.map(basis.excluded, fn(e) { e.count }) == [1, 0]

  // No ceiling at award is stored yet: no ceiling figures, not a guess.
  assert list.all(page.tiles, fn(t) { t.label != "Ceiling growth" })
  assert federal.ceiling_growth(first) == Error(Nil)

  let page = federal_pages.contract_risk(conn)
  assert tile(page, "One offer") == doc.Share(0.0)
  assert tile(page, "Terminated") == doc.Count(2)
  assert tile(page, "Firm fixed price") == doc.Share(1.0)
}

fn table_rows(page: doc.Document, title: String) -> List(List(doc.Value)) {
  let assert Ok(table) = list.find(page.tables, fn(t) { t.title == title })
  list.map(table.rows, fn(row) { list.map(row, fn(c) { c.value }) })
}

/// Growth is split by the reason recorded on each modification, over the
/// awards whose growth is defined, and the types add up to the whole.
pub fn growth_is_split_by_the_type_of_modification_test() {
  use conn <- stats_memory
  let assert Ok(award) = json.parse(award_sample, federal.award_decoder("A1"))
  let assert Ok(#(actions, _)) =
    json.parse(actions_sample, federal.actions_decoder())
  let assert Ok(Nil) = federal.store_award(conn, award, actions, "now")
  // No base action: its modifications are left out of the split.
  let other = federal.Award(..award, id: "A2", piid: "X2")
  let assert Ok(Nil) =
    federal.store_award(conn, other, list.drop(actions, 1), "now")

  let page = federal_pages.cost_overrun(conn)
  assert table_rows(page, "Obligation growth, by type of modification")
    == [
      [
        doc.Words("Supplemental agreement for work within scope"),
        doc.Count(1),
        doc.Count(1),
        doc.Dollars(50.0),
        doc.Share(0.5),
      ],
      [
        doc.Words("Terminate for convenience (complete or partial)"),
        doc.Count(1),
        doc.Count(1),
        doc.Dollars(0.0),
        doc.Share(0.0),
      ],
      [
        doc.Words("All modifications"),
        doc.Count(2),
        doc.Count(1),
        doc.Dollars(50.0),
        doc.Share(0.5),
      ],
    ]
}

/// Terminations are counted by kind, a kind with none shows zero, and each
/// terminated award is listed with the date it was first terminated.
pub fn terminations_are_counted_by_kind_test() {
  use conn <- stats_memory
  let assert Ok(award) = json.parse(award_sample, federal.award_decoder("A1"))
  let assert Ok(#(actions, _)) =
    json.parse(actions_sample, federal.actions_decoder())
  let assert Ok(Nil) = federal.store_award(conn, award, actions, "now")
  let other = federal.Award(..award, id: "A2", piid: "X2")
  let assert Ok(Nil) =
    federal.store_award(conn, other, list.drop(actions, 1), "now")
  // A third award with no termination is not listed.
  let assert Ok(Nil) =
    federal.store_award(
      conn,
      federal.Award(..award, id: "A3", piid: "X3"),
      list.take(actions, 2),
      "now",
    )

  let page = federal_pages.contract_risk(conn)
  assert table_rows(page, "Terminations, by kind")
    == [
      [
        doc.Words("For default"),
        doc.Words("E"),
        doc.Count(0),
        doc.Count(0),
        doc.Dollars(0.0),
      ],
      [
        doc.Words("For convenience"),
        doc.Words("F"),
        doc.Count(2),
        doc.Count(2),
        doc.Dollars(0.0),
      ],
      [
        doc.Words("For cause"),
        doc.Words("X"),
        doc.Count(0),
        doc.Count(0),
        doc.Dollars(0.0),
      ],
    ]
  let listed = table_rows(page, "Terminated awards")
  assert list.map(listed, fn(row) { list.first(row) })
    == [Ok(doc.Words("X1")), Ok(doc.Words("X2"))]
  let assert [_, [_, _, _, kind, date, at_award, to_date]] = listed
  assert kind == doc.Words("For convenience")
  assert date == doc.Words("2021-03-01")
  // No base action: nothing at award, not a guess.
  assert at_award == doc.Words("—")
  assert to_date == doc.Dollars(50.0)
  let assert Ok(t) = list.find(page.tiles, fn(t) { t.label == "Terminated" })
  assert string.contains(t.sub, "0 for default, 2 for convenience, 0 for cause")

  // A cohort with no terminations has no termination tables.
  use conn <- stats_memory
  let assert Ok(Nil) =
    federal.store_award(conn, award, list.take(actions, 2), "now")
  let page = federal_pages.contract_risk(conn)
  assert list.all(page.tables, fn(t) { t.title != "Terminated awards" })
}

/// The transaction file gives each award's ceiling at award: the value its
/// one base action set.
pub fn ceilings_come_from_the_base_action_test() {
  let sent = json.to_string(federal.ceiling_request())
  assert string.contains(sent, "\"date_type\":\"action_date\"")
  assert string.contains(sent, "base_and_all_options_value")

  let header =
    "contract_award_unique_key,modification_number,base_and_all_options_value"
  let file =
    header
    <> "\r\nA1,0,200.00\r\nA1,P00001,50.00\r\nA2,0,80\r\nA2,0,90.00\r\nZ9,0,5.00\r\n"
  let assert Ok(rows) = federal.parse_ceilings(file)
  assert list.length(rows) == 5
  // Another layout is refused, not read on a guess.
  let assert Error(_) = federal.parse_ceilings("a,b,c\r\nA1,0,1.00\r\n")
  let assert Error(_) =
    federal.parse_ceilings(header <> "\r\n\"A1\",0,1.00\r\n")
  let assert Error(_) = federal.parse_ceilings(header <> "\r\nA1,0\r\n")
  let assert Error(_) = federal.parse_ceilings("")

  use conn <- stats_memory
  let assert Ok(award) = json.parse(award_sample, federal.award_decoder("A1"))
  let assert Ok(#(actions, _)) =
    json.parse(actions_sample, federal.actions_decoder())
  let assert Ok(Nil) =
    federal.store_award(
      conn,
      federal.Award(..award, ceiling: 250.0),
      actions,
      "now",
    )
  let assert Ok(Nil) =
    federal.store_award(
      conn,
      federal.Award(..award, id: "A2", piid: "X2", ceiling: 90.0),
      actions,
      "now",
    )
  // A1 has one base action. A2 has two, so it gets no ceiling at award.
  assert federal.store_ceilings(conn, rows) == Ok(1)
  let assert [first, second] = federal.records(conn)
  assert first.ceiling_at_award == Ok(200.0)
  assert federal.ceiling_growth(first) == Ok(0.25)
  assert second.ceiling_at_award == Error(Nil)
  assert federal.ceiling_growth(second) == Error(Nil)
  // Storing an award again keeps the ceiling it had at award.
  let assert Ok(Nil) =
    federal.store_award(
      conn,
      federal.Award(..award, ceiling: 300.0),
      actions,
      "later",
    )
  let assert [first, _] = federal.records(conn)
  assert federal.ceiling_growth(first) == Ok(0.5)
  // A file that names none of the stored awards is an error.
  let assert Error(_) = federal.store_ceilings(conn, [#("Z9", "0", 5.0)])

  let page = federal_pages.cost_overrun(conn)
  let tile = fn(label: String) {
    let assert Ok(t) = list.find(page.tiles, fn(t) { t.label == label })
    t.value
  }
  assert tile("Ceiling growth") == doc.Share(0.5)
  assert tile("Ceilings that rose") == doc.Share(1.0)
}

/// Where a source publishes no request limit, the page says what the data
/// pulls on record sent, and nothing before a pull has run.
pub fn request_limits_are_observed_test() {
  use conn <- stats_memory
  let limit = fn() {
    let assert Ok(source) =
      list.find(ledger.sources(conn), fn(s) { s.id == "usaspending-api" })
    let assert Ok(fact) =
      list.find(source.facts, fn(f) { f.label == "Request limit" })
    fact.value
  }
  let item = fn() {
    let assert Ok(r) = ledger.find(conn, "fact-usaspending-api-request-limit")
    r
  }
  let assert catalog.Observed(seen: Error(Nil), ..) = limit()
  assert item().outcome == catalog.LeftOut
  assert list.length(item().reasons) == 2

  store.log_pull(conn, "2026-12-01T10:00:00Z", [
    #("api.usaspending.gov", 12, 1, 9),
    #("data.texas.gov", 40, 0, 30),
  ])
  store.log_pull(conn, "2026-12-02T10:00:00Z", [
    #("api.usaspending.gov", 1400, 0, 380),
  ])
  let assert catalog.Observed(seen: Ok(seen), ..) = limit()
  assert seen
    == catalog.Seen(
      at: "2026-12-02T10:00:00Z",
      requests: 1400,
      refused: 0,
      seconds: 380,
      pulls: 2,
      refused_ever: 1,
    )
  assert catalog.seen_text(seen)
    == "The largest of the 2 data pulls recorded here, on 2026-12-02, sent 1,400 requests in 380 seconds. None was refused in that pull. Across all pulls, 1 request was refused with status 429 and sent again."
  assert item().outcome == catalog.InApp
  assert string.contains(item().reason, "1,400 requests")
  assert catalog.seen_text(catalog.Seen(
      at: "2026-12-01T10:00:00Z",
      requests: 1,
      refused: 0,
      seconds: 1,
      pulls: 1,
      refused_ever: 0,
    ))
    == "The one data pull recorded here, on 2026-12-01, sent 1 request in 1 second. None was refused."
}

/// With no override, questions go to TypeSafe.
pub fn jev_endpoint_default_test() {
  assert jev.endpoint_url() == jev.endpoint
}

// --- stats: the ledger ------------------------------------------------------------

/// What a pull finds is filed with how it was handled, shown on its page,
/// and flagged on the letting it touches.
pub fn findings_get_an_outcome_and_a_page_test() {
  use conn <- stats_memory
  let assert Ok(rows) = txdot.parse_bids(txdot_sample)
  let assert Ok(_) = txdot.store_bids(conn, rows, "now", "then")

  let assert Ok(entry) = ledger.find(conn, "txdot-item-sum")
  assert entry.outcome == catalog.Handled && entry.detail && entry.count == 1
  assert entry.problem == "winners-curse"
  assert list.contains(
    list.map(ledger.for_page(conn, "winners-curse"), fn(r) { r.id }),
    "txdot-joint-bids",
  )
  let counts = ledger.counts(ledger.entries(conn))
  // The two found in the bids, and the catalog's rule on joining companies.
  assert counts.handled == 3
  assert counts.in_app + counts.handled + counts.left_out + counts.yours
    == list.length(ledger.entries(conn))

  let tile = fn(page: doc.Document, label: String) {
    let assert Ok(t) = list.find(page.tiles, fn(t) { t.label == label })
    t.value
  }
  let assert Ok(page) = review_pages.page(conn, "txdot-item-sum")
  assert tile(page, "Bids") == doc.Count(1)
  // DELTA: items add up to 240 against a stated 120.
  assert tile(page, "Median gap") == doc.Share(1.0)
  // No item rows are stored for it, so neither test explains the gap.
  assert tile(page, "Not explained") == doc.Count(1)
  assert tile(page, "The gap is rows priced per day") == doc.Count(0)
  let assert [table] = page.tables
  let assert [[letting, ..]] = table.rows
  assert letting.href == "/stats/lettings/0001-01-001/2026-01-08"

  let assert Ok(page) = review_pages.page(conn, "txdot-joint-bids")
  assert tile(page, "Joint bids") == doc.Count(1)
  // An item with no rows of its own has no page.
  assert review_pages.page(conn, "method-thresholds") == Error(Nil)
  assert review_pages.page(conn, "txdot-rank-order") == Error(Nil)

  let assert Ok(letting) = screens.letting(conn, "0001-01-001", "2026-01-08")
  assert list.map(letting.deferred, fn(r) { r.id })
    == ["txdot-item-sum", "txdot-joint-bids"]
  let assert Ok(other) = screens.letting(conn, "0002-02-002", "2026-02-05")
  assert other.deferred == []
}

/// A gap between a bid's rows and its total is put down to rows priced per
/// day, to repeated rows, or to neither.
pub fn gaps_are_explained_from_the_rows_test() {
  use conn <- stats_memory
  let bid = fn(ccsj: String, total: Float, item_sum: Float) {
    txdot.BidRow(
      ccsj:,
      let_date: "2026-01-08",
      rank: 1,
      vendor: "ALPHA",
      total:,
      estimate: 0.0,
      item_rows: 2,
      item_sum:,
      county: "",
      district: "",
      project_type: "",
      project_class: "",
    )
  }
  let assert Ok(_) =
    txdot.store_bids(
      conn,
      [
        // Work of 100 and 30 of time: the total leaves the time out.
        bid("0001-01-001", 100.0, 130.0),
        // One row of 50, listed twice at the source.
        bid("0002-02-002", 50.0, 100.0),
        // Rows of 80 against a stated 60.
        bid("0003-03-003", 60.0, 80.0),
        // Rows and total agree.
        bid("0004-04-004", 70.0, 70.0),
      ],
      "now",
      "",
    )
  let row = fn(ccsj: String, seq: Int, unit: String, quantity: Float) {
    items.ItemRow(
      ccsj:,
      let_date: "2026-01-08",
      rank: 1,
      seq:,
      code: "100-7001",
      description: "ITEM",
      unit:,
      quantity:,
      price: 10.0,
      est_price: 10.0,
    )
  }
  let month =
    items.digest("2026-01", [
      row("0001-01-001", 1, "CY", 10.0),
      row("0001-01-001", 2, "$/D", 3.0),
      row("0002-02-002", 1, "CY", 5.0),
      row("0002-02-002", 1, "CY", 5.0),
      row("0003-03-003", 1, "CY", 8.0),
      row("0004-04-004", 1, "CY", 7.0),
    ])
  let assert Ok(Nil) = items.store_month(conn, month, "6|x")

  // The row priced per day is stored and counted, and scored nowhere: the
  // bid is its one row of work, priced at the estimate.
  assert items.total(conn, "time") == 1
  assert items.total(conn, "rows") == 5
  assert items.total(conn, "unpriced") == 0
  assert list.fold(items.digit_counts(conn), 0, fn(sum, n) { sum + n }) == 4
  let assert Ok(timed) =
    list.find(month.scores, fn(s) { s.ccsj == "0001-01-001" })
  assert timed.items == 1 && timed.scored == 1
  assert timed.overall == 1.0 && timed.unbalance == 0.0
  let Nil =
    store.replace_findings(conn, items.findings_source, items.findings(conn))
  let assert Ok(page) = review_pages.page(conn, "txdot-items-time")
  let assert [rows, bids, lettings] = page.tiles
  assert rows.value == doc.Count(1)
  assert bids.value == doc.Count(1)
  assert lettings.value == doc.Count(1)

  // Each vendor's first digits: every price above starts with 1.
  let assert Ok(Nil) = items.refresh_vendor_digits(conn)
  assert items.vendor_digits(conn) == [#("ALPHA", [4, 0, 0, 0, 0, 0, 0, 0, 0])]

  let assert Ok(page) = review_pages.page(conn, "txdot-item-sum")
  let tile = fn(label: String) {
    let assert Ok(t) = list.find(page.tiles, fn(t) { t.label == label })
    t.value
  }
  assert tile("Bids") == doc.Count(3)
  assert tile("The gap is rows priced per day") == doc.Count(1)
  assert tile("The gap is rows listed twice") == doc.Count(1)
  assert tile("Not explained") == doc.Count(1)
}

// --- stats: the supply chain -----------------------------------------------------

fn report(
  prime: String,
  sub_id: String,
  sub_uei: String,
  sub_name: String,
  day: String,
  amount: Float,
) -> federal.Report {
  federal.Report(
    prime_award: "AWARD-" <> prime,
    prime_piid: prime,
    prime_name: "Prime " <> prime <> ", Inc.",
    prime_uei: "P" <> prime,
    sub_id:,
    sub_name:,
    sub_uei:,
    sub_date: day,
    amount:,
    sub_agency: "Bureau Y",
  )
}

pub fn names_are_normalised_test() {
  assert supply.normalise("Conway Construction Co.") == "CONWAY CONSTRUCTION"
  assert supply.normalise("CONWAY CONSTRUCTION COMPANY")
    == "CONWAY CONSTRUCTION"
  assert supply.normalise("Pruhs Construction Co., L.L.C.")
    == "PRUHS CONSTRUCTION"
  assert supply.normalise("4-M Hydro Seeding & Erosion Control Inc")
    == "4 M HYDRO SEEDING AND EROSION CONTROL"
  assert supply.normalise("O'Brien & Sons") == "OBRIEN AND SONS"
  // A different word is a different name.
  assert supply.normalise("Conway Paving Co.") != supply.normalise("Conway Co.")
}

pub fn fiscal_year_test() {
  assert supply.fiscal_year("2020-10-01") == Ok(2021)
  assert supply.fiscal_year("2021-09-30") == Ok(2021)
  assert supply.fiscal_year("") == Error(Nil)
}

pub fn subawards_are_counted_once_test() {
  let reports = [
    // One subaward reported three times with one amount.
    report("1", "S1", "U1", "ACME PAVING, INC.", "2021-03-02", 100.0),
    report("1", "S1", "U1", "ACME PAVING INC", "2021-03-02", 100.0),
    report("1", "S1", "U1", "ACME PAVING, INC.", "2021-01-05", 100.0),
    // The same number to another company is another subaward.
    report("1", "S1", "U2", "BEST STRIPING LLC", "2021-03-02", 40.0),
    // Reports that disagree: counted, no amount.
    report("1", "S2", "U2", "BEST STRIPING LLC", "2021-04-01", 10.0),
    report("1", "S2", "U2", "BEST STRIPING LLC", "2021-04-01", 12.0),
    // A second prime, and a look-alike name under another identifier.
    report("2", "S1", "U1", "ACME PAVING, INC.", "2021-11-01", 5.0),
    report("2", "S9", "U3", "Best Striping, L.L.C.", "2021-11-02", 7.0),
  ]
  let all = supply.subawards(reports)
  assert list.length(all) == 5
  let assert Ok(first) =
    list.find(all, fn(s) {
      s.sub_id == "S1" && s.sub_uei == "U1" && s.prime_uei == "P1"
    })
  assert first.reports == 3
  assert first.amount == Ok(100.0)
  assert first.first_date == "2021-01-05"
  assert list.count(all, fn(s) { s.amount == Error(Nil) }) == 1

  let assert [top, ..] = supply.pairs(all)
  assert top.prime_uei == "P1" && top.sub_uei == "U1"
  assert top.dollars == 100.0
  let assert Ok(mixed) =
    list.find(supply.pairs(all), fn(p) {
      p.prime_uei == "P1" && p.sub_uei == "U2"
    })
  assert mixed.subawards == 2 && mixed.dollars == 40.0 && mixed.unsettled == 1

  let names = supply.spellings(reports)
  // The most used spelling comes first.
  let assert Ok([#("ACME PAVING, INC.", 3), #("ACME PAVING INC", 1)]) =
    dict.get(names, "U1")
  assert supply.lookalikes(names) == [#("BEST STRIPING", ["U2", "U3"])]
  assert list.map(supply.findings(reports), fn(f) { #(f.id, f.count) })
    == [#("sub-amounts-differ", 1), #("sub-names-alike", 1)]

  let page = supply.build(reports, "now")
  let tile = fn(label: String) {
    let assert Ok(t) = list.find(page.tiles, fn(t) { t.label == label })
    t.value
  }
  assert tile("Subawards") == doc.Count(5)
  assert tile("Subcontracted") == doc.Dollars(152.0)
  assert tile("Prime contractors") == doc.Count(2)
  assert tile("Subcontractors") == doc.Count(3)
  // Only U1 works for both primes.
  assert tile("Work for several primes") == doc.Share(1.0 /. 3.0)
  let assert Ok(basis) = option.to_result(page.basis, Nil)
  assert list.map(basis.excluded, fn(e) { e.count }) == [3, 1]
}

fn recipient(
  uei: String,
  level: String,
  parent: String,
  address: String,
  city: String,
) -> federal.Recipient {
  federal.Recipient(
    uei:,
    recipient_id: "id-" <> uei <> "-" <> level,
    name: "BEST STRIPING LLC",
    level:,
    parent_uei: parent,
    parent_name: case parent {
      "" -> ""
      _ -> "BEST HOLDINGS INC"
    },
    address:,
    city:,
    state: "TX",
    zip: "750010000",
    alternate_names: [],
  )
}

/// Two UEIs are one company only when a person says so: the answer joins
/// them, and taking it back counts them apart again.
pub fn a_verdict_joins_two_identifiers_test() {
  let reports = [
    report("1", "S1", "U2", "BEST STRIPING LLC", "2021-03-02", 40.0),
    report("1", "S2", "U2", "BEST STRIPING LLC", "2021-04-01", 10.0),
    report("1", "S2", "U2", "BEST STRIPING LLC", "2021-04-01", 12.0),
    report("2", "S9", "U3", "Best Striping, L.L.C.", "2021-11-02", 7.0),
  ]
  assert supply.match_id(["U3", "U2"]) == "U2-U3"

  // What the records share.
  let a = recipient("U2", "C", "PARENT", "1 Main St.", "DALLAS")
  let b = recipient("U3", "C", "PARENT", "1 MAIN ST", "DALLAS")
  assert supply.shared([a, b], 2)
    == [
      "The same parent company on record: BEST HOLDINGS INC (PARENT).",
      "The same street address on record.",
    ]
  let elsewhere = recipient("U3", "R", "", "9 Oak Ave", "AUSTIN")
  assert supply.shared([a, elsewhere], 2)
    == [
      "At least one has no parent company on record.",
      "Different cities on record.",
    ]
  assert supply.shared([a], 2)
    == ["USAspending has no profile for one of these identifiers."]
  let own = fn(uei, city) { recipient(uei, "C", uei, "1 Main St", city) }
  assert supply.shared([own("U2", "DALLAS"), own("U3", "AUSTIN")], 2)
    == [
      "Each is recorded as its own parent company; none points to another.",
      "Different cities on record.",
    ]
  // A company recorded as a parent is its own parent.
  let parent = recipient("PARENT", "P", "", "1 Main St", "DALLAS")
  assert supply.families(
      [
        report("1", "S1", "PARENT", "BEST HOLDINGS INC", "2021-03-02", 1.0),
        ..reports
      ],
      [a, b, parent],
    )
    == [#("PARENT", "BEST STRIPING LLC", ["PARENT", "U2", "U3"])]

  // Nobody has answered: two companies.
  let page = supply.build_with(reports, "now", [a, b], [], [])
  let tile = fn(page: doc.Document, label: String) {
    let assert Ok(t) = list.find(page.tiles, fn(t) { t.label == label })
    t.value
  }
  assert tile(page, "Subcontractors") == doc.Count(2)
  let assert [card] = page.matches
  assert card.id == "U2-U3"
    && card.verdict == ""
    && card.name == "BEST STRIPING"
  assert list.map(card.records, fn(r) { #(r.uei, r.reports) })
    == [#("U2", 3), #("U3", 1)]
  let assert [first, ..] = card.records
  assert first.parent == "BEST HOLDINGS INC (PARENT)"
  assert first.address == "1 Main St., DALLAS, TX 750010000"
  assert first.url == "https://www.usaspending.gov/recipient/id-U2-C/latest"
  // The subawards that disagree are a range, not a number.
  let assert Ok(t) = list.find(page.tiles, fn(t) { t.label == "Subcontracted" })
  assert t.value == doc.Dollars(47.0)
  assert string.contains(t.sub, "between $10 and $12")

  // "Different" changes nothing. "Same" files U3's reports under U2, the
  // UEI most reports use.
  let said = fn(answer) {
    [store.Verdict("U2-U3", answer, "2026-12-06T09:00:00Z")]
  }
  let apart = supply.build_with(reports, "now", [a, b], said("different"), [])
  assert tile(apart, "Subcontractors") == doc.Count(2)
  let joined = supply.build_with(reports, "now", [a, b], said("same"), [])
  assert tile(joined, "Subcontractors") == doc.Count(1)
  assert tile(joined, "Subcontracted") == doc.Dollars(47.0)
  let assert [card] = joined.matches
  assert card.verdict == "same" && card.decided_at == "2026-12-06T09:00:00Z"
  assert list.any(joined.tables, fn(t) { t.title == "Joined by you" })
  assert !list.any(apart.tables, fn(t) { t.title == "Joined by you" })
  assert list.all(supply.merged(reports, [["U2", "U3"]]), fn(r) {
    r.sub_uei == "U2"
  })
  // Two answers that share a UEI file all three together.
  let chain = [
    report("1", "S1", "A", "ONE", "2021-03-02", 1.0),
    report("1", "S2", "A", "ONE", "2021-03-02", 1.0),
    report("1", "S3", "B", "ONE", "2021-03-02", 1.0),
    report("1", "S4", "C", "ONE", "2021-03-02", 1.0),
    report("1", "S5", "C", "ONE", "2021-03-02", 1.0),
    report("1", "S6", "C", "ONE", "2021-03-02", 1.0),
  ]
  assert list.all(supply.merged(chain, [["A", "B"], ["B", "C"]]), fn(r) {
    r.sub_uei == "C"
  })
  // A suggestion is shown and changes no number. These two records share a
  // parent, so the rule decides and the model's reading is not needed.
  let guessed =
    supply.build_with(reports, "now", [a, b], [], [#("U2-U3", 0.83, "m")])
  let assert [card] = guessed.matches
  assert card.suggestion
    == Ok(doc.Suggestion(
      names.same,
      [
        "The records point to the same parent company on record: BEST HOLDINGS INC (PARENT).",
      ],
      "",
    ))
  assert guessed.tiles == page.tiles
}

/// The suggestion on a card comes from a printed table: rules read from the
/// records first, and a model's reading of the name only where they are
/// silent. Each row says what it rests on.
pub fn a_suggestion_follows_the_table_test() {
  let named = fn(uei, name, parent) {
    federal.Recipient(
      ..recipient(uei, "C", parent, "1 Main St", "DALLAS"),
      name:,
    )
  }
  let own = fn(uei, name) { named(uei, name, uei) }
  let llc = [own("U2", "BEST STRIPING LLC"), own("U3", "Best Striping, L.L.C.")]
  let matching = "The registered names match, legal form included (LLC)."

  // 1. A record with no profile: the evidence is missing, whatever the model says.
  assert names.suggestion([own("U2", "BEST STRIPING LLC")], 2, Ok(#(0.9, "m")))
    == Ok(doc.Suggestion(
      names.unsure,
      [
        "USAspending has no profile for one of these identifiers, so the records cannot be compared.",
      ],
      "",
    ))
  // 2. One parent on record.
  let assert Ok(doc.Suggestion(reading, [reason], "")) =
    names.suggestion(
      [
        named("U2", "BEST STRIPING LLC", "PARENT"),
        named("U3", "BEST STRIPING INC", "PARENT"),
      ],
      2,
      Error(Nil),
    )
  assert reading == names.same
  assert string.contains(reason, "BEST HOLDINGS INC (PARENT)")
  // 3. Different kinds of company.
  assert names.suggestion(
      [own("U2", "BEST STRIPING INC"), own("U3", "BEST STRIPING LLC")],
      2,
      Ok(#(0.9, "m")),
    )
    == Ok(doc.Suggestion(
      names.different,
      ["The registered names state different kinds of company: Inc. and LLC."],
      "",
    ))
  // 4. One legal form and a distinctive name. The cutoff itself counts.
  assert names.suggestion(llc, 2, Ok(#(0.88, "m")))
    == Ok(doc.Suggestion(
      names.same,
      [
        matching,
        "The model reads the name as distinctive (88%), so two unrelated businesses are unlikely to share it.",
      ],
      "m",
    ))
  let assert Ok(doc.Suggestion(at_yes, _, _)) =
    names.suggestion(llc, 2, Ok(#(names.yes, "m")))
  assert at_yes == names.same
  // 5. One legal form and a common name: not called either way.
  assert names.suggestion(llc, 2, Ok(#(0.21, "m")))
    == Ok(doc.Suggestion(
      names.unsure,
      [
        matching,
        "The model reads the name as one that unrelated businesses could share (21% distinctive).",
      ],
      "m",
    ))
  let assert Ok(doc.Suggestion(_, [_, at_no], _)) =
    names.suggestion(llc, 2, Ok(#(names.no, "m")))
  assert string.contains(at_no, "could share")
  // 6. A reading between the cutoffs settles nothing.
  assert names.suggestion(llc, 2, Ok(#(0.5, "m")))
    == Ok(doc.Suggestion(
      names.unsure,
      [
        matching,
        "The model does not call the name distinctive or common (50% distinctive).",
      ],
      "m",
    ))
  // "Co." fits more than one kind of company, so Inc. beside Co. is neither
  // the same form nor a different kind: a distinctive name does not decide.
  let assert Ok(doc.Suggestion(mixed, [ends, _], "m")) =
    names.suggestion(
      [own("U2", "BEST STRIPING INC"), own("U3", "BEST STRIPING CO.")],
      2,
      Ok(#(0.9, "m")),
    )
  assert mixed == names.unsure
  assert ends
    == "The registered names end differently (Inc., Co.), which does not settle it."
  // No rule fits and no model was asked: nothing is suggested.
  assert names.suggestion(llc, 2, Error(Nil)) == Error(Nil)

  assert names.legal_form("KIEWIT INFRASTRUCTURE WEST CO.") == "Co."
  assert names.legal_form("FAHRNER ASPHALT SEALERS, L.L.C.") == "LLC"
  assert names.legal_form("JACK WAYTE CONSTRUCTION CO., INC") == "Inc."
  assert names.legal_form("MILES SAND & GRAVEL COMPANY") == "Co."
  assert names.legal_form("ROMERO GENERAL CONSTRUCTION CORP.") == "Corp."
  assert names.legal_form("IREX ARGUS CONTRACTING LP") == "LP"
  assert names.legal_form("TERRACON CONSULTANTS") == ""
}

/// An answer is stored only for a group the last pull found, and the menu
/// counts the groups still waiting.
pub fn verdicts_are_stored_and_counted_test() {
  use conn <- stats_memory
  let reports = [
    report("1", "S1", "U2", "BEST STRIPING LLC", "2021-03-02", 40.0),
    report("2", "S9", "U3", "Best Striping, L.L.C.", "2021-11-02", 7.0),
  ]
  store.replace_findings(conn, supply.findings_source, supply.findings(reports))
  supply.file_matches(conn, reports)
  assert store.undecided(conn) == 1
  let waiting = fn() {
    let assert Ok(item) = ledger.find(conn, "sub-names-alike")
    #(item.outcome, ledger.counts(ledger.entries(conn)).yours)
  }
  assert waiting() == #(catalog.Yours, 1)

  assert store.set_verdict(conn, "NOT-A-GROUP", "same", "t") == Error(Nil)
  assert store.set_verdict(conn, "U2-U3", "maybe", "t") == Error(Nil)
  assert store.set_verdict(conn, "U2-U3", "same", "t1") == Ok(Nil)
  assert store.verdicts(conn) == [store.Verdict("U2-U3", "same", "t1")]
  assert waiting() == #(catalog.Handled, 0)
  // A second answer replaces the first; "" takes it back.
  assert store.set_verdict(conn, "U2-U3", "different", "t2") == Ok(Nil)
  assert store.verdicts(conn) == [store.Verdict("U2-U3", "different", "t2")]
  assert store.set_verdict(conn, "U2-U3", "", "t3") == Ok(Nil)
  assert store.verdicts(conn) == []
  assert waiting() == #(catalog.Yours, 1)

  // Profiles are stored whole and read back.
  let r = recipient("U2", "C", "PARENT", "1 Main St.", "DALLAS")
  let assert Ok(Nil) = federal.store_recipient(conn, r, "now")
  assert federal.recipients(conn) == [r]
  assert federal.pick_profile(
      [#("a-P", "U2", "P"), #("a-C", "U2", "C"), #("b-C", "OTHER", "C")],
      "U2",
    )
    == Ok("a-C")
  assert federal.pick_profile([#("b-C", "OTHER", "C")], "U2") == Error(Nil)
}

/// A model's suggestion is stored beside the group. It is asked of TypeSafe's
/// Jev or of a model on this computer, and of nothing else.
pub fn suggestions_go_to_jev_or_this_computer_test() {
  assert suggest.local("http://127.0.0.1:8080/v1/systemone")
  assert suggest.local("http://localhost:8080")
  assert !suggest.local("https://api.typesafe.ai/v1/systemone")
  assert !suggest.local("not a url")

  // No endpoint: TypeSafe's Jev when there is a key, nothing without one.
  assert suggest.target("", option.Some("k")) == suggest.Hosted("k")
  assert suggest.target("  ", option.Some("k")) == suggest.Hosted("k")
  assert suggest.target("", option.None) == suggest.NoKey
  // An endpoint on this computer is asked, with or without a key.
  let here = "http://127.0.0.1:8080/v1/systemone"
  assert suggest.target(here, option.None) == suggest.Local(here)
  assert suggest.target(here, option.Some("k")) == suggest.Local(here)
  // Any other endpoint is refused, key or not.
  let there = "https://example.com/v1/systemone"
  assert suggest.target(there, option.Some("k")) == suggest.Refused(there)
  assert suggest.target(there, option.None) == suggest.Refused(there)

  use conn <- stats_memory
  let assert Ok(Nil) =
    federal.store_reports(conn, [
      report("1", "S1", "U2", "BEST STRIPING LLC", "2021-03-02", 40.0),
      report("2", "S9", "U3", "Best Striping, L.L.C.", "2021-11-02", 7.0),
    ])
  let before = supply.page(conn)
  // The model sees one name and nothing else: no identifier, no address.
  let assert [group] = before.matches
  assert json.to_string(suggest.state(group))
    == "{\"company_name\":\"BEST STRIPING\"}"
  let body =
    jev.request_body(suggest.state(group), [
      #("distinctive", jev.Noul(names.question)),
    ])
  assert string.contains(body, "Is `company_name` a distinctive company name")
  assert !string.contains(body, "U2")
  // The name asked about is the registered one on the identifier most
  // reports use.
  let record = fn(uei, reports, registered) {
    doc.MatchRecord(
      uei:,
      spellings: [],
      reports:,
      registered:,
      parent: "",
      address: "",
      url: "",
    )
  }
  assert suggest.asked_name(
      doc.Match(..group, records: [
        record("U2", 1, "BEST STRIPING INC"),
        record("U3", 8, "BEST STRIPING, LLC"),
        record("U4", 9, ""),
      ]),
    )
    == "BEST STRIPING, LLC"

  assert suggest.run(conn, fn(_) { Ok(#(0.83, "stub")) }, "now") == Ok(1)
  assert store.readings(conn) == [#("U2-U3", 0.83, "stub")]
  let after = supply.page(conn)
  let assert [group] = after.matches
  // Neither identifier has a profile here, so the table says the evidence
  // is missing and the reading decides nothing.
  let assert Ok(doc.Suggestion(reading, _, "")) = group.suggestion
  assert reading == names.unsure
  // A suggestion changes no number and is not an answer.
  assert after.tiles == before.tiles
  assert group.verdict == ""
  // A model that fails, or answers outside 0 to 1, stores nothing new: a
  // failed call is not read as a "no".
  let assert Error(_) = suggest.run(conn, fn(_) { Error("down") }, "later")
  let assert Error(_) = suggest.run(conn, fn(_) { Ok(#(1.5, "stub")) }, "later")
  assert store.readings(conn) == [#("U2-U3", 0.83, "stub")]
}

// --- stats: when each item's work is done ----------------------------------------

fn item_timing(
  description: String,
  label: String,
  confidence: Float,
  reversed_label: String,
  reversed_confidence: Float,
) -> store.ItemTiming {
  store.ItemTiming(
    description:,
    unit: "CY",
    label:,
    confidence:,
    reversed_label:,
    reversed_confidence:,
    model: "stub",
    at: "now",
  )
}

/// The fixture's bids and items, with one item paid by the day.
fn timing_fixture(conn: sqlight.Connection) -> Nil {
  let assert Ok(bids) = txdot.parse_bids(txdot_sample)
  let assert Ok(_) = txdot.store_bids(conn, bids, "now", "then")
  let assert Ok(rows) = items.parse_items(txdot_item_sample)
  let assert Ok(Nil) =
    items.store_month(conn, items.digest("2026-01", rows), "9|x")
  let assert Ok(Nil) =
    sqlight.exec(
      "insert into txdot_line values ('0001-01-001', '2026-01-08', 4, '1-1', 'WORKING DAYS', '$/D', 1000.0);
       insert into txdot_item values ('0001-01-001', '2026-01-08', 1, 4, 30.0, 1000.0);",
      conn,
    )
  Nil
}

/// An answer is used only when both orders agree, each at the cutoff or
/// above; a changed answer is dropped even when the model was sure.
pub fn a_timing_label_is_used_only_when_both_orders_agree_with_confidence_test() {
  assert timing.label(item_timing("A", "early", 0.7, "early", 0.95))
    == Ok("early")
  assert timing.label(item_timing("A", "early", 0.9, "late", 0.9))
    == Error(timing.Flipped)
  assert timing.label(item_timing("A", "early", 0.5, "late", 0.5))
    == Error(timing.Flipped)
  assert timing.label(item_timing("A", "early", 0.69, "early", 0.9))
    == Error(timing.Unsure)
  assert timing.label(item_timing("A", "early", 0.9, "early", 0.69))
    == Error(timing.Unsure)
}

/// The largest items by bid dollars come first, and the list stops once
/// their dollars reach the share asked for. Items paid by the day are out.
pub fn timing_items_are_the_biggest_first_up_to_a_share_test() {
  use conn <- stats_memory
  timing_fixture(conn)
  // ITEM 2: 1,500 + 4,000; ITEM 3: 5,000; ITEM 1: 1,200 + 2,000.
  let all = timing.items(conn, 1.0)
  assert list.map(all, fn(i) { i.description })
    == ["ITEM 2", "ITEM 3", "ITEM 1"]
  assert list.map(all, fn(i) { i.dollars }) == [5500.0, 5000.0, 3200.0]
  assert list.map(timing.items(conn, 0.4), fn(i) { i.description })
    == ["ITEM 2"]
  assert list.map(timing.items(conn, 0.5), fn(i) { i.description })
    == ["ITEM 2", "ITEM 3"]
  assert timing.total_dollars(conn) == 13_700.0
  // Only the item and its unit are sent.
  assert json.to_string(timing.state("ITEM 2", "CY"))
    == "{\"item\":\"ITEM 2\",\"unit\":\"CY\"}"
}

/// Each answer is stored beside its item; an answer that is not an option,
/// or a failed call, stores nothing.
pub fn timing_answers_are_stored_and_bad_ones_refused_test() {
  use conn <- stats_memory
  let asked = [
    timing.Item("ITEM 1", "CY", 10.0),
    timing.Item("ITEM 2", "CY", 5.0),
  ]
  let stub = fn(item: timing.Item) {
    Ok(timing.Asked(
      forward: #("early", 0.9),
      reversed: #(
        case item.description {
          "ITEM 1" -> "early"
          _ -> "late"
        },
        0.8,
      ),
      model: "stub",
    ))
  }
  assert timing.run(conn, asked, stub, "now") == Ok(2)
  let assert [one, two] = store.timings(conn)
  assert one == item_timing("ITEM 1", "early", 0.9, "early", 0.8)
  assert two == item_timing("ITEM 2", "early", 0.9, "late", 0.8)

  let made_up = fn(_) {
    Ok(timing.Asked(
      forward: #("soon", 0.9),
      reversed: #("early", 0.9),
      model: "stub",
    ))
  }
  let assert Error(_) =
    timing.run(conn, [timing.Item("ITEM 3", "CY", 1.0)], made_up, "later")
  let too_sure = fn(_) {
    Ok(timing.Asked(
      forward: #("early", 1.5),
      reversed: #("early", 0.9),
      model: "stub",
    ))
  }
  let assert Error(_) =
    timing.run(conn, [timing.Item("ITEM 3", "CY", 1.0)], too_sure, "later")
  let assert Error(_) =
    timing.run(
      conn,
      [timing.Item("ITEM 3", "CY", 1.0)],
      fn(_) { Error("down") },
      "later",
    )
  assert list.length(store.timings(conn)) == 2
}

pub fn timing_agreement_counts_only_items_with_a_used_label_test() {
  let timings = [
    item_timing("A", "early", 0.9, "early", 0.9),
    item_timing("B", "late", 0.9, "late", 0.9),
    item_timing("C", "late", 0.9, "early", 0.9),
  ]
  assert timing.agreement(timings, []) == #(0, 0)
  assert timing.agreement(timings, [
      #("A", "CY", "early"),
      #("B", "CY", "throughout"),
      // C's answer changed, so it has no label to agree with.
      #("C", "CY", "late"),
      #("D", "CY", "late"),
    ])
    == #(1, 2)
}

/// `timing.reading` is the schema every view uses, never the raw row:
/// a resolved label, the lower of the two confidences, whether it may
/// enter a share, and a reason built in the order the spec lists.
pub fn a_label_agreeing_both_ways_at_the_cutoff_or_above_is_used_test() {
  let r = timing.reading(item_timing("A", "early", 0.93, "early", 0.88))
  assert r.label == "early"
  assert r.used
  assert r.confidence == 0.88
  assert r.reason == "Early both ways (93%, 88%)."
  assert timing.shown(r) == "Early"
}

pub fn a_flipped_answer_is_never_used_whatever_the_confidence_test() {
  let r = timing.reading(item_timing("A", "early", 0.95, "late", 0.95))
  assert !r.used
  assert r.label == "unclear"
  assert r.reason
    == "Changed when the options were reversed: early 95%, then late 95%."
  assert timing.shown(r) == "unclear / needs a person — " <> r.reason
}

pub fn either_confidence_under_the_cutoff_is_not_used_test() {
  let forward_low = timing.reading(item_timing("A", "late", 0.6, "late", 0.9))
  assert !forward_low.used
  assert forward_low.reason == "Under the 0.7 cutoff: late 60%, reversed 90%."
  let reversed_low = timing.reading(item_timing("A", "late", 0.9, "late", 0.5))
  assert !reversed_low.used
  assert reversed_low.reason == "Under the 0.7 cutoff: late 90%, reversed 50%."
}

pub fn a_confident_unclear_both_ways_reads_as_too_thin_to_tell_test() {
  let r = timing.reading(item_timing("A", "unclear", 0.8, "unclear", 0.75))
  assert !r.used
  assert r.label == "unclear"
  assert r.reason
    == "The model read the description as too thin to tell (80%, 75%)."
}

/// Early/late/throughout are the only used labels: a confident `unclear`
/// never enters a share, and never counts as agreement with a person's
/// own "unclear" answer.
pub fn agreement_by_label_breaks_out_each_label_and_drops_unclear_test() {
  let timings = [
    item_timing("A", "early", 0.9, "early", 0.9),
    item_timing("B", "early", 0.9, "early", 0.9),
    item_timing("C", "late", 0.9, "late", 0.9),
    item_timing("D", "unclear", 0.9, "unclear", 0.9),
  ]
  let checks = [
    #("A", "CY", "early"),
    #("B", "CY", "late"),
    #("C", "CY", "late"),
    #("D", "CY", "unclear"),
  ]
  assert timing.agreement_by_label(timings, checks)
    == [#("early", 1, 2), #("late", 1, 1), #("throughout", 0, 0)]
}

pub fn the_hand_check_floor_is_thirty_test() {
  assert timing.check_floor == 30
}

/// Nothing in this suite may reach Jev: every `ask` is a stub, and this
/// guards that no one left a real key in the environment the tests run
/// in.
pub fn jev_keys_are_unset_while_tests_run_test() {
  assert option.is_none(jev.env_key())
  assert config.get("TYPESAFE_API_KEY") == Error(Nil)
  assert config.get("VINDOR_JEV_ENDPOINT") == Error(Nil)
  assert config.get("VGJ_JEV_ENDPOINT") == Error(Nil)
}

/// The dry run (`make stats-timing`): a count, a covering share and an
/// estimated cost, computed from the local answer cache alone. It never
/// reaches the network.
pub fn the_dry_run_counts_items_and_estimates_a_cost_without_asking_test() {
  use conn <- stats_memory
  let items = [
    timing.Item("MOBILIZATION", "LS", 100.0),
    timing.Item("SEEDING", "SY", 10.0),
  ]
  let planned = timing.plan(conn, items, 1.0)
  assert planned.items == 2
  assert planned.answered_before == 0
  assert planned.tokens > 0
  assert planned.cost >=. 0.0
  assert string.contains(
    timing.describe_plan(planned, suggest.Hosted("k")),
    "2 items covering 100%",
  )
  assert string.contains(
    timing.describe_plan(planned, suggest.Local("http://localhost:1")),
    "if billed; a model on this computer is not.",
  )
}

/// The early-work figures are a model reading: shown only once items are
/// labelled, with the question as asked and how far the labels can be
/// trusted. Every share is computed from the bids.
pub fn early_work_is_a_model_reading_beside_the_question_test() {
  use conn <- stats_memory
  timing_fixture(conn)
  let page = screens.unbalanced(conn)
  assert page.readings == []

  store.set_timing(conn, item_timing("ITEM 1", "early", 0.9, "early", 0.8))
  store.set_timing(conn, item_timing("ITEM 2", "late", 0.95, "late", 0.9))
  store.set_timing(conn, item_timing("ITEM 3", "early", 0.9, "late", 0.9))
  let page = screens.unbalanced(conn)
  let assert [reading] = page.readings
  assert reading.question == timing.instructions
  assert reading.options == timing.options()
  assert reading.model == "stub"
  let assert [unsure, flipped, cover, checked] = reading.checks
  assert string.contains(unsure, "0.7")
  assert string.contains(unsure, "; 0 items fell short")
  assert string.contains(flipped, "1 items whose answer changed")
  // ITEM 1 and ITEM 2: 8,700 of 13,700 dollars.
  assert string.contains(cover, "64%")
  // Below the 30-item floor, the figures stay hidden; the checks just say
  // how many of 30 have been checked so far.
  assert checked
    == "Waiting for the hand check: 0 of 30 checked (make stats-timing-check)."
  assert reading.figures == []

  store.set_timing_check(conn, "ITEM 1", "CY", "early", "now")
  let assert [reading] = screens.unbalanced(conn).readings
  let assert [_, _, _, checked] = reading.checks
  assert checked
    == "Waiting for the hand check: 1 of 30 checked (make stats-timing-check)."
  assert reading.figures == []

  // 29 more agreeing, used items (not tied to any bid) cross the 30-item
  // floor: now the figures show, and so does a per-label agreement line.
  list.repeat(Nil, 29)
  |> list.index_map(fn(_, i) {
    let d = "FILLER " <> int.to_string(i)
    store.set_timing(conn, item_timing(d, "early", 0.9, "early", 0.9))
    store.set_timing_check(conn, d, "CY", "early", "now")
  })
  let assert [reading] = screens.unbalanced(conn).readings
  let assert [_, _, _, checked, by_label] = reading.checks
  assert checked == "A person checked 30 items by hand: 30 agree (100%)."
  assert by_label == "early: 30 of 30"
  let assert [doc.Ranges(rows: rows, ..), doc.Columns(bars: bars, ..)] =
    reading.figures
  // Low bid: 1,200 of 2,700 early; the estimate at its quantities: 1,000
  // of 3,000; the other bid: 2,000 of 6,000. The filler items are not tied
  // to any bid, so they do not move these shares.
  let mid = fn(label: String) {
    list.find(rows, fn(r) { r.label == label })
    |> result.map(fn(r) { r.mid })
  }
  assert near(mid("Low bid"), 0.444444)
  assert near(mid("Engineer's estimate"), 0.333333)
  assert near(mid("Other bids"), 0.333333)
  // 0.444 ÷ 0.333 = 1.33.
  assert bars
    == [
      #("Under 0.5", 0.0),
      #("0.5–0.8", 0.0),
      #("0.8–1.25", 0.0),
      #("1.25–2", 1.0),
      #("2 and over", 0.0),
    ]
}

pub fn supply_page_without_data_test() {
  use conn <- stats_memory
  assert supply.page(conn).tiles == []
  let assert Ok(Nil) =
    federal.store_reports(conn, [
      report("1", "S1", "U1", "ACME PAVING, INC.", "2021-03-02", 100.0),
    ])
  let assert [stored] = federal.reports(conn)
  assert stored.sub_name == "ACME PAVING, INC." && stored.amount == 100.0
  assert supply.page(conn).state == doc.Live
}

// --- stats: the catalog -------------------------------------------------------------

const notice_reply = "{
  \"model\": \"jev-1.14.0\",
  \"answers\": {
    \"work_size\": {\"type\": \"score\", \"score\": 0.0, \"confidence\": 1.0,
      \"probabilities\": {\"0\": 1.0, \"1\": 0.0, \"2\": 0.0}},
    \"software\": {\"type\": \"noul\", \"noul\": 1.0},
    \"past_performance\": {\"type\": \"noul\", \"noul\": 0.0},
    \"clearance\": {\"type\": \"noul\", \"noul\": 0.0},
    \"onsite\": {\"type\": \"noul\", \"noul\": 0.0},
    \"capability_statement\": {\"type\": \"noul\", \"noul\": 0.9},
    \"sole_source\": {\"type\": \"noul\", \"noul\": 0.02}
  },
  \"usage\": {\"input_tokens\": 700}
}"

pub fn the_stage_is_read_from_the_notice_type_test() {
  assert leads.stage_of("Sources Sought") == leads.Asking
  assert leads.stage_of("Presolicitation") == leads.Coming
  assert leads.stage_of("Solicitation") == leads.Open
  assert leads.stage_of("Combined Synopsis/Solicitation") == leads.Open
}

pub fn a_probability_between_30_and_70_is_unsettled_test() {
  assert leads.settled(0.7) == leads.Yes
  assert leads.settled(0.3) == leads.No
  assert leads.settled(0.5) == leads.Unsettled
}

pub fn the_notice_questions_see_the_notice_and_not_the_business_test() {
  let contract = notice("a", "2026-12-20", "Maintain the grants portal.")
  let body =
    jev.request_body(matcher.notice_state(contract), matcher.notice_questions())
  assert string.contains(body, "Maintain the grants portal.")
  assert !string.contains(body, "business")
  assert !string.contains(body, "partners")
  assert list.map(matcher.notice_questions(), fn(q) { q.0 })
    == [
      "work_size", "software", "past_performance", "clearance", "onsite",
      "capability_statement", "sole_source",
    ]
}

pub fn reach_is_one_for_the_easiest_notice_and_zero_for_the_hardest_test() {
  let assert Ok(reply) = jev.parse_reply(notice_reply)
  let assert Ok(easy) = leads.reading_from(reply)
  assert easy.tokens == 700
  assert float.loosely_equals(leads.reach(easy), 1.0, 0.0001)

  let hard =
    leads.Reading(
      work_size: jev.ScoreAnswer(2.0, 2, 1.0, dict.new()),
      software: 0.0,
      past_performance: 1.0,
      clearance: 1.0,
      onsite: 1.0,
      capability_statement: 0.0,
      sole_source: 0.0,
      tokens: 0,
    )
  assert float.loosely_equals(leads.reach(hard), 0.0, 0.0001)
  // A notice going to one named firm is marked down, like a pass.
  let wired = leads.Reading(..easy, sole_source: 0.95)
  assert float.loosely_equals(leads.reach(wired), 0.4, 0.0001)
  assert float.loosely_equals(
    leads.reach(leads.Reading(..easy, sole_source: 0.5)),
    1.0,
    0.0001,
  )
  // Half the matcher's rank, half the reach.
  assert float.loosely_equals(leads.score(1.0, 0.5), 0.75, 0.0001)
}

pub fn a_reply_missing_a_question_is_not_a_reading_test() {
  let assert Ok(reply) = jev.parse_reply(notice_reply)
  let short =
    jev.Reply(..reply, answers: dict.delete(reply.answers, "clearance"))
  assert leads.reading_from(short) == Error(Nil)
}

pub fn the_stage_decides_who_to_contact_test() {
  let asked =
    leads.next_step(leads.Asking, "team", leads.Yes, leads.No, "2026-12-18")
  assert string.contains(asked.who, "contracting officer")
  assert asked.ask == "Send a capability statement by 2026-12-18."

  let coming = leads.next_step(leads.Coming, "team", leads.No, leads.No, "")
  assert string.contains(coming.ask, "interested vendors list")

  // An open solicitation you would not bid alone: the people to reach are
  // the likely bidders, not the government.
  let open =
    leads.next_step(leads.Open, "team", leads.No, leads.No, "2026-12-18")
  assert string.contains(open.who, "Likely bidders")
  let prime =
    leads.next_step(leads.Open, "prime", leads.No, leads.No, "2026-12-18")
  assert string.contains(prime.who, "contracting officer")
}

pub fn the_board_puts_read_leads_first_best_score_first_test() {
  let assert Ok(reply) = jev.parse_reply(notice_reply)
  let assert Ok(reading) = leads.reading_from(reply)
  let sought =
    Contract(..notice("a", "2026-12-20", "one"), kind: "Sources Sought")
  let board =
    leads.arrange(
      [
        #(
          judged(notice("c", "2026-12-20", "three"), "prime", 0.9, []),
          Error("down"),
        ),
        #(
          judged(notice("b", "2026-12-20", "two"), "team", 0.2, []),
          Ok(reading),
        ),
        #(judged(sought, "team", 0.8, []), Ok(reading)),
      ],
      "2026-12-10",
    )
  assert list.map(board, fn(lead) { lead.match.contract.id }) == ["a", "b", "c"]

  let assert [first, _, unread] = board
  assert first.stage == leads.Asking
  assert first.days_left == Ok(10)
  assert leads.score_of(first) == Ok(leads.score(0.8, 1.0))
  // A failed call is not an answer: no score, and it says why.
  assert leads.score_of(unread) == Error(Nil)
  assert string.contains(leads.describe(board, 3), "notice not read: down")
  assert string.contains(
    leads.describe(board, 3),
    "Send a capability statement by 2026-12-20.",
  )
}

pub fn a_dry_run_counts_what_is_already_answered_test() {
  use conn <- memory
  let state = json.object([#("a", json.int(1))])
  let questions = [#("q", jev.Noul("It holds."))]
  assert !jev.answered_before(conn, state, questions)
  assert jev.estimate_tokens(state, questions) > jev.request_overhead
  assert leads.dollars(leads.usd(1_000_000)) == "$0.042"
}

pub fn a_notice_going_to_one_firm_points_at_that_firm_test() {
  let step =
    leads.next_step(leads.Coming, "team", leads.No, leads.Yes, "2026-12-18")
  assert step.who == "The firm named in the notice"
}

pub fn the_notice_labels_read_and_name_real_questions_test() {
  let assert Ok(labels) = eval.read_notice_golden("priv/eval/notices.jsonl")
  assert list.length(labels) >= 10
  let asked = list.map(matcher.notice_questions(), fn(q) { q.0 })
  assert list.all(labels, fn(label) { list.contains(asked, label.question) })
  // Only yes-or-no questions are labelled: the size question is a score.
  assert !list.any(labels, fn(label) { label.question == "work_size" })
}

pub fn a_notice_answer_is_right_wrong_or_unsettled_test() {
  assert eval.notice_verdict(True, 0.9) == eval.Right
  assert eval.notice_verdict(False, 0.1) == eval.Right
  assert eval.notice_verdict(True, 0.1) == eval.Wrong
  assert eval.notice_verdict(False, 0.9) == eval.Wrong
  assert eval.notice_verdict(True, 0.5) == eval.Undecided
}

pub fn the_checklist_labels_read_and_name_real_requirements_test() {
  let assert Ok(labels) =
    requirements.read_labels("priv/eval/requirements.jsonl")
  assert list.length(labels) >= 20
  // Every requirement has a label, and some say no.
  let named = list.map(labels, fn(label) { label.requirement }) |> list.unique
  assert list.length(named) == 7
  assert list.any(labels, fn(label) { !label.expect })
}

pub fn the_checklist_score_counts_right_wrong_and_unsettled_test() {
  assert requirements.tally([
      Ok(eval.Right),
      Ok(eval.Right),
      Ok(eval.Wrong),
      Ok(eval.Undecided),
      Error("not in the database"),
    ])
    == "2 right, 1 wrong, 1 unsettled, of 5"
  // About two cents for half a million tokens.
  assert requirements.dollars(500_000) == 0.021
  assert requirements.cents(requirements.dollars(8959)) == "0.04 cents"
}

pub fn a_profile_file_stands_in_for_the_saved_profile_test() {
  let assert Ok(profile) = leads.profile_from_file("priv/profile.example.json")
  assert profile.name == "Example Software LLC"
  assert profile.naics == ["541511", "541512"]
  assert profile.first_contract
  let assert Error(why) = leads.profile_from_file("priv/no-such-profile.json")
  assert string.contains(why, "priv/no-such-profile.json")
  // A file that is not a profile says so, and names what it needs.
  let assert Error(why) = leads.profile_from_file("priv/eval/notices.jsonl")
  assert string.contains(why, "`name` and `capabilities`")
}

pub fn a_board_for_another_firm_is_filed_under_its_name_test() {
  assert leads.slug("Nitid Bit, LLC") == "nitid-bit-llc"
  assert leads.slug("  Sür Haus ") == "s-r-haus"
  assert leads.slug("") == ""
}

pub fn only_a_settled_yes_is_a_blocker_test() {
  let assert Ok(reply) = jev.parse_reply(notice_reply)
  let assert Ok(easy) = leads.reading_from(reply)
  assert leads.blockers(easy) == #([], [])
  let #(yes, unclear) =
    leads.blockers(
      leads.Reading(..easy, clearance: 0.9, onsite: 0.5, sole_source: 0.71),
    )
  assert yes
    == [
      "it requires a security clearance",
      "it says the award is going to one named firm",
    ]
  assert unclear == ["the work is tied to a named site"]
}

pub fn the_one_page_keeps_what_a_firm_can_act_on_test() {
  let assert Ok(reply) = jev.parse_reply(notice_reply)
  let assert Ok(reading) = leads.reading_from(reply)
  let sought =
    Contract(..notice("a", "2026-12-20", "one"), kind: "Sources Sought")
  let board =
    leads.arrange(
      [
        // Not read, a pass, and past its deadline: none belongs on the page.
        #(
          judged(notice("c", "2026-12-20", "three"), "prime", 0.9, []),
          Error("down"),
        ),
        #(
          judged(notice("d", "2026-12-20", "four"), "pass", 0.9, []),
          Ok(reading),
        ),
        #(
          judged(notice("e", "2026-12-01", "five"), "team", 0.9, []),
          Ok(reading),
        ),
        #(
          judged(notice("b", "2026-12-20", "two"), "team", 0.2, []),
          Ok(leads.Reading(..reading, clearance: 0.95, onsite: 0.5)),
        ),
        #(judged(sought, "team", 0.8, []), Ok(reading)),
      ],
      "2026-12-10",
    )
  assert list.map(leads.page_leads(board), fn(lead) { lead.match.contract.id })
    == ["a", "b"]

  let page = leads.one_page("Example Software LLC", board, 5, "2026-12-10")
  assert string.contains(page, "# Open notices for Example Software LLC")
  assert string.contains(page, "2 open federal notices, best first.")
  assert string.contains(page, "## 1. Notice a")
  assert string.contains(page, "due 2026-12-20 (10 days left)")
  assert string.contains(page, "Send a capability statement by 2026-12-20.")
  assert string.contains(
    page,
    "**In the way:** Nothing the notice text states.",
  )
  assert string.contains(
    page,
    "**In the way:** It requires a security clearance.",
  )
  assert string.contains(
    page,
    "**Unclear, check the notice:** whether the work is tied to a named site.",
  )
  assert string.contains(page, "https://sam.gov/a")
  assert !string.contains(page, "Notice c")
  assert !string.contains(page, "Notice d")
  assert !string.contains(page, "Notice e")
  // It says how it was made and makes no promise.
  assert string.contains(page, "5 open SAM.gov notices")
  assert string.contains(page, "not a forecast of who wins")

  // One lead when one is asked for; an honest line when there are none.
  assert !string.contains(
    leads.one_page("Example Software LLC", board, 1, "2026-12-10"),
    "Notice b",
  )
  assert string.contains(
    leads.one_page("Example Software LLC", [], 5, "2026-12-10"),
    "No open notice passed the checks this time.",
  )
}
