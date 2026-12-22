//// What Jev is asked about each open candidate, which candidates are asked
//// about, and how the reading is checked against the hand-labelled sample.
//// Nothing here calls Jev or needs a key.

import gleam/dict
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/string
import simplifile
import sqlight
import vindor/candidates
import vindor/candidates/reading.{Award, Checked}
import vindor/db
import vindor/finder/naics
import vindor/matching/jev
import vindor_core/candidates as core
import wisp

fn award() -> reading.Award {
  Award(
    piid: "PIID-7",
    office_code: "OFF-1",
    text: "Case management system",
    naics_title: "Custom Computer Programming Services",
    psc_title: "IT AND TELECOM - BUSINESS APPLICATION SOFTWARE",
    office: "Test Office One",
  )
}

// --- the question ------------------------------------------------------------------

pub fn the_question_offers_six_answers_with_short_keys_test() {
  let assert jev.Choice(instructions:, options:) = reading.question()
  assert instructions == "What is this contract mainly for?"
  assert list.map(options, fn(option) { option.0 })
    == ["custom", "licences", "hosting", "staff", "hardware", "other"]
  assert list.map(options, fn(option) { option.1 })
    == [
      "custom software built or maintained for this agency",
      "commercial software licences or subscriptions",
      "hosting or cloud services",
      "IT staff, help desk or training",
      "hardware or telecom",
      "something else",
    ]
  assert reading.questions() == [#("mainly_for", reading.question())]
}

pub fn the_state_carries_the_text_both_titles_and_the_office_only_test() {
  assert json.to_string(reading.state(award()))
    == json.to_string(
      json.object([
        #("award", json.string("Case management system")),
        #("naics", json.string("Custom Computer Programming Services")),
        #("psc", json.string("IT AND TELECOM - BUSINESS APPLICATION SOFTWARE")),
        #("office", json.string("Test Office One")),
      ]),
    )
}

pub fn awards_that_read_the_same_are_one_request_test() {
  let twin = Award(..award(), piid: "PIID-8")
  let other = Award(..award(), piid: "PIID-9", text: "Help desk")
  let piids =
    reading.requests([award(), twin, other])
    |> list.map(fn(request) {
      list.map(request.1, fn(a) { a.piid }) |> list.sort(string.compare)
    })
    |> list.sort(fn(a, b) { int.compare(list.length(a), list.length(b)) })
  assert piids == [["PIID-9"], ["PIID-7", "PIID-8"]]
}

pub fn a_reply_counts_only_when_it_picks_an_option_test() {
  let reply = fn(choice) {
    jev.Reply(
      model: "jev-latest",
      answers: dict.from_list([
        #(
          "mainly_for",
          jev.ChoiceAnswer(choice:, confidence: 0.8, probabilities: dict.new()),
        ),
      ]),
      input_tokens: 300,
    )
  }
  assert reading.answer_of(reply("hosting")) == Ok(#("hosting", 0.8))
  assert reading.answer_of(reply("cloud")) == Error(Nil)
  assert reading.answer_of(jev.Reply("jev-latest", dict.new(), 0)) == Error(Nil)
}

// --- which awards are asked about ------------------------------------------------------

pub fn a_live_award_with_two_of_signals_one_to_four_is_asked_about_test() {
  assert reading.is_eligible(
    [core.Custom, core.Rebid],
    "2027-09-30",
    "2026-12-22",
  )
  assert reading.is_eligible(
    [core.OneWay, core.Hold, core.Cited],
    "2027-09-30",
    "2026-12-22",
  )
}

pub fn fewer_than_two_of_signals_one_to_four_is_not_asked_about_test() {
  assert !reading.is_eligible([core.Custom], "2027-09-30", "2026-12-22")
  // The cited-record signal is not one of the four.
  assert !reading.is_eligible(
    [core.Custom, core.Cited],
    "2027-09-30",
    "2026-12-22",
  )
  assert !reading.is_eligible(
    [core.Custom, core.Custom],
    "2027-09-30",
    "2026-12-22",
  )
  assert !reading.is_eligible([], "2027-09-30", "2026-12-22")
}

pub fn an_award_that_is_not_live_is_not_asked_about_test() {
  let four = [core.Custom, core.OneWay, core.Hold, core.Rebid]
  assert !reading.is_eligible(four, "2026-12-22", "2026-12-22")
  assert !reading.is_eligible(four, "2025-01-31", "2026-12-22")
  assert !reading.is_eligible(four, "", "2026-12-22")
}

/// A graph of five live software awards as of 2026-12-22: OC-ALL4 has all
/// four signals, OC-TWO two, OC-ONE one, OC-NONE none.
fn graph() -> String {
  let path = "build/graph-reading.db"
  let _ = simplifile.delete(path)
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(schema) = simplifile.read(priv <> "/graph/schema.sql")
  let assert Ok(conn) = sqlight.open(path)
  let assert Ok(Nil) = sqlight.exec(schema, conn)
  let assert Ok(Nil) =
    sqlight.exec(
      "insert into offices (code, name, agency) values
         ('OFF1', 'Test Office One', 'Department of Testing'),
         ('OFF2', 'Test Office Two', 'Department of Examples');
       insert into texts (id, text, kind) values
         (1, 'Case management system', 1);
       insert into awards
         (id, key, piid, last_action_date, start_date, current_end_date,
          potential_end_date, office_code, recipient_uei, naics, psc,
          extent_competed, offers, text_id) values
       (1, 'k1', 'OC-ALL4', '2026-10-01', '2022-01-01', '2027-09-30', '', 'OFF1', 'HOLDERUEI001', '541511', 'DA01', 'C', 1, 1),
       (2, 'k2', 'OC-ENDED', '2021-10-01', '2014-05-01', '2020-01-31', '', 'OFF1', 'HOLDERUEI001', '541511', 'DA01', 'A', 3, null),
       (3, 'k3', 'OC-TWO', '2025-01-01', '2024-01-01', '2028-01-31', '', 'OFF2', 'OTHERUEI0002', '541512', '7030', 'A', 1, null),
       (4, 'k4', 'OC-ONE', '2025-01-01', '2025-01-01', '2031-01-01', '', 'OFF1', 'OTHERUEI0002', '541519', 'R408', 'B', null, null),
       (5, 'k5', 'OC-NONE', '2025-01-01', '2025-01-01', '2030-12-31', '', 'OFF2', 'OTHERUEI0002', '518210', 'R499', 'A', 3, null);",
      conn,
    )
  let _ = sqlight.close(conn)
  path
}

fn with_candidates(name: String) -> sqlight.Connection {
  let path = "build/reading-" <> name <> ".db"
  list.each(["", "-wal", "-shm"], fn(suffix) {
    simplifile.delete(path <> suffix)
  })
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(conn) = db.open(path)
  let assert Ok(Nil) = db.migrate(conn)
  let assert Ok(Nil) = naics.ensure(conn, priv)
  let assert Ok(4) = candidates.build(conn, graph(), "2026-12-22")
  conn
}

pub fn only_live_candidates_with_two_signals_are_read_from_the_table_test() {
  let conn = with_candidates("eligible")
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let titles = reading.psc_titles(priv)
  let found = reading.eligible(conn, "2026-12-22", titles)
  assert list.map(found, fn(a) { a.piid }) == ["OC-ALL4", "OC-TWO"]
  let assert [first, ..] = found
  assert first.text == "Case management system"
  assert first.naics_title == "Custom Computer Programming Services"
  assert first.psc_title
    == "IT AND TELECOM - BUSINESS APPLICATION/APPLICATION DEVELOPMENT SUPPORT SERVICES (LABOR)"
  assert first.office == "Test Office One"
  // Once OC-ALL4 has ended, only OC-TWO is live.
  assert list.map(reading.eligible(conn, "2027-10-01", titles), fn(a) { a.piid })
    == ["OC-TWO"]
  let _ = sqlight.close(conn)
}

pub fn an_answer_outlives_the_daily_rebuild_test() {
  let conn = with_candidates("store")
  let assert [first, ..] = reading.eligible(conn, "2026-12-22", dict.new())
  reading.store(conn, first, "licences", 0.5)
  reading.store(conn, first, "custom", 0.9)
  let assert Ok(_) = sqlight.exec("delete from open_candidates", conn)
  let assert Ok([#("OC-ALL4", "custom", 0.9)]) =
    sqlight.query(
      "select piid, mainly_for, confidence from candidate_readings",
      on: conn,
      with: [],
      expecting: {
        use piid <- decode.field(0, decode.string)
        use choice <- decode.field(1, decode.string)
        use confidence <- decode.field(2, decode.float)
        decode.success(#(piid, choice, confidence))
      },
    )
  let _ = sqlight.close(conn)
}

// --- the hand check -----------------------------------------------------------------

fn checked(award_id: String, answer: String) -> reading.Checked {
  Checked(
    award_id:,
    text: "",
    naics_title: "",
    psc_title: "",
    office: "",
    answer:,
    checked_by: "proposed",
  )
}

pub fn agreement_counts_the_awards_jev_answered_the_same_test() {
  let sample = [
    checked("A", "custom"),
    checked("B", "licences"),
    checked("C", "hosting"),
    checked("D", "other"),
  ]
  let answers =
    dict.from_list([
      #("A", "custom"),
      #("B", "hosting"),
      #("C", "hosting"),
      #("E", "other"),
    ])
  // A and C agree; B does not; D was not answered.
  assert reading.agreement(sample, answers) == 2
  assert reading.agreement(sample, dict.new()) == 0
}

pub fn below_forty_of_fifty_the_reading_is_not_shown_test() {
  assert reading.agreement_threshold == 40
  assert reading.is_shown(40)
  assert reading.is_shown(50)
  assert !reading.is_shown(39)
}

pub fn the_hand_check_parses_into_fifty_labelled_awards_test() {
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(sample) = reading.load_sample(priv)
  assert list.length(sample) == 50
  assert list.all(sample, fn(c) {
    c.award_id != "" && c.text != "" && c.office != ""
  })
  assert list.all(sample, fn(c) { reading.is_option(c.answer) })
  assert list.all(sample, fn(c) {
    c.checked_by == "proposed" || c.checked_by == "owner"
  })
  // Every option has some awards, so agreement is not won by one answer.
  assert list.all(reading.options, fn(option) {
    list.any(sample, fn(c) { c.answer == option.0 })
  })
  assert list.length(list.unique(list.map(sample, fn(c) { c.award_id }))) == 50
}

pub fn a_quoted_field_keeps_its_commas_quotes_and_newlines_test() {
  let csv =
    "award_id,text,naics_title,psc_title,office,answer,checked_by\r\n"
    <> "X1,\"Help desk, tier 1 \"\"and 2\"\"\nsecond line\",N,P,O,staff,proposed\n"
    <> "\n"
  assert reading.parse_sample(csv)
    == Ok([
      Checked(
        award_id: "X1",
        text: "Help desk, tier 1 \"and 2\"\nsecond line",
        naics_title: "N",
        psc_title: "P",
        office: "O",
        answer: "staff",
        checked_by: "proposed",
      ),
    ])
}

pub fn a_hand_check_with_an_unknown_answer_does_not_parse_test() {
  let csv =
    "award_id,text,naics_title,psc_title,office,answer,checked_by\n"
    <> "X1,Text,N,P,O,software,proposed\n"
  let assert Error(_) = reading.parse_sample(csv)
  let assert Error(_) = reading.parse_sample("id,text\nX1,Text\n")
}
