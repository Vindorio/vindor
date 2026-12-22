//// `make candidates-read`: Jev reads each open candidate and says what the
//// contract is mainly for: custom software built for the agency, commercial
//// licences, hosting, IT staff, hardware or telecom, or something else
//// (docs/prd/open-candidates.md, "Jev").
////
//// Only live awards with at least two of signals 1–4 are asked about. Jev
//// sees the award's text, its NAICS and PSC titles and the office's name,
//// and nothing else: no company, no dates, no amounts.
////
//// `make candidates-read` is a dry run: it prints how many requests a run
//// would send and what they would cost, and sends nothing.
//// `make candidates-read-go` asks, and keeps each answer (the choice and
//// how sure Jev is) in `candidate_readings`, which the daily rebuild of the
//// candidates leaves alone. A run that would cost more than
//// `VINDOR_CANDIDATES_MAX_USD` (0.30 unless set) is refused.
////
//// Before the reading is shown it is checked against 50 awards labelled by
//// hand (`priv/candidates/hand_check.csv`): below `agreement_threshold` of
//// them, it is not shown and the question is rewritten.

import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/io
import gleam/json.{type Json}
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import simplifile
import sqlight.{type Connection}
import vindor/config
import vindor/db
import vindor/finder/naics
import vindor/matching/jev
import vindor/matching/leads
import vindor/matching/matcher
import vindor_core/candidates.{type Kind}
import vindor_core/clock
import wisp

// --- the question ----------------------------------------------------------------

/// The id the question goes by in the request and the reply.
pub const question_id = "mainly_for"

/// The options: a short key, and what it means for Jev.
pub const options = [
  #("custom", "custom software built or maintained for this agency"),
  #("licences", "commercial software licences or subscriptions"),
  #("hosting", "hosting or cloud services"),
  #("staff", "IT staff, help desk or training"),
  #("hardware", "hardware or telecom"),
  #("other", "something else"),
]

pub fn question() -> jev.Question {
  jev.Choice("What is this contract mainly for?", options)
}

pub fn questions() -> List(#(String, jev.Question)) {
  [#(question_id, question())]
}

/// Whether `key` is one of the options.
pub fn is_option(key: String) -> Bool {
  list.any(options, fn(option) { option.0 == key })
}

// --- one award ---------------------------------------------------------------------

/// One award as Jev reads it. `piid` and `office_code` say which award the
/// answer is kept for.
pub type Award {
  Award(
    piid: String,
    office_code: String,
    text: String,
    naics_title: String,
    psc_title: String,
    office: String,
  )
}

/// What Jev sees about one award: its text, the titles of its codes and the
/// office. No id, so two awards that read the same are one request.
pub fn state(award: Award) -> Json {
  json.object([
    #("award", json.string(award.text)),
    #("naics", json.string(award.naics_title)),
    #("psc", json.string(award.psc_title)),
    #("office", json.string(award.office)),
  ])
}

/// The choice and how sure Jev is, from a reply to `questions`. A reply
/// without the question, or with a choice that is not an option, is no
/// answer.
pub fn answer_of(reply: jev.Reply) -> Result(#(String, Float), Nil) {
  case dict.get(reply.answers, question_id) {
    Ok(jev.ChoiceAnswer(choice:, confidence:, ..)) ->
      case is_option(choice) {
        True -> Ok(#(choice, confidence))
        False -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}

// --- which awards are asked about ---------------------------------------------------

/// How many of signals 1–4 an award needs to be asked about.
pub const signals_needed = 2

/// The signals that count: custom work, one way in, long hold, rebid soon.
/// The cited-record signal (6) does not.
const counted = [
  candidates.Custom,
  candidates.OneWay,
  candidates.Hold,
  candidates.Rebid,
]

/// Whether an award is asked about: it ends after `today` (both
/// YYYY-MM-DD), and it shows at least `signals_needed` of signals 1–4.
pub fn is_eligible(kinds: List(Kind), end_date: String, today: String) -> Bool {
  let live = case clock.days_until(today, end_date) {
    Ok(days) -> days > 0
    Error(Nil) -> False
  }
  live
  && list.count(list.unique(kinds), list.contains(counted, _)) >= signals_needed
}

/// The PSC titles from `priv/reference/psc_titles_2025.tsv`, by code. That
/// file is converted from the PSC manual's spreadsheet (April 2025) at
/// https://www.acquisition.gov/psc-manual: each code's newest name, retired
/// codes too, since older awards still carry them.
pub fn psc_titles(priv: String) -> Dict(String, String) {
  simplifile.read(priv <> "/reference/psc_titles_2025.tsv")
  |> result.unwrap("")
  |> string.split("\n")
  |> list.filter_map(string.split_once(_, "\t"))
  |> dict.from_list
}

/// The candidates Jev is asked about, as of `today`, in the table's order.
/// NAICS titles come from the finder's table (`naics.ensure` fills it);
/// an unknown code has an empty title.
pub fn eligible(
  conn: Connection,
  today: String,
  psc_titles: Dict(String, String),
) -> List(Award) {
  let flag = fn(yes: Int, kind: Kind) {
    case yes {
      1 -> [kind]
      _ -> []
    }
  }
  sqlight.query(
    "select c.office_code, c.piid, c.text, coalesce(n.title, ''), c.psc,
       c.office_name, c.custom, c.one_way_in, c.long_hold, c.rebid_soon,
       c.end_date
     from open_candidates c
     left join naics_titles n on n.code = c.naics
     order by c.rowid",
    on: conn,
    with: [],
    expecting: {
      use office_code <- decode.field(0, decode.string)
      use piid <- decode.field(1, decode.string)
      use text <- decode.field(2, decode.string)
      use naics_title <- decode.field(3, decode.string)
      use psc <- decode.field(4, decode.string)
      use office <- decode.field(5, decode.string)
      use custom <- decode.field(6, decode.int)
      use one_way_in <- decode.field(7, decode.int)
      use long_hold <- decode.field(8, decode.int)
      use rebid_soon <- decode.field(9, decode.int)
      use end_date <- decode.field(10, decode.string)
      let kinds =
        list.flatten([
          flag(custom, candidates.Custom),
          flag(one_way_in, candidates.OneWay),
          flag(long_hold, candidates.Hold),
          flag(rebid_soon, candidates.Rebid),
        ])
      decode.success(#(
        Award(
          piid:,
          office_code:,
          text:,
          naics_title:,
          psc_title: dict.get(psc_titles, string.uppercase(string.trim(psc)))
            |> result.unwrap(""),
          office:,
        ),
        kinds,
        end_date,
      ))
    },
  )
  |> result.unwrap([])
  |> list.filter_map(fn(row) {
    let #(award, kinds, end_date) = row
    case is_eligible(kinds, end_date, today) {
      True -> Ok(award)
      False -> Error(Nil)
    }
  })
}

/// The awards grouped by what Jev would see: one request a group. Awards
/// that read the same get the same answer, and are asked about once.
pub fn requests(awards: List(Award)) -> List(#(Json, List(Award))) {
  list.fold(awards, dict.new(), fn(groups, award) {
    let state = state(award)
    dict.upsert(groups, json.to_string(state), fn(group) {
      case group {
        Some(#(state, awards)) -> #(state, [award, ..awards])
        None -> #(state, [award])
      }
    })
  })
  |> dict.values
  |> list.map(fn(group) { #(group.0, list.reverse(group.1)) })
}

// --- the dry run ----------------------------------------------------------------------

pub type Plan {
  Plan(
    /// Awards asked about, and the distinct requests they make.
    awards: Int,
    requests: Int,
    /// Requests Jev has not answered before, and those it has (free).
    to_ask: Int,
    answered: Int,
    /// Estimated input tokens for the requests still to ask.
    tokens: Int,
  )
}

/// What a run would send, without sending anything.
pub fn plan(conn: Connection, awards: List(Award)) -> Plan {
  let asked =
    requests(awards)
    |> list.map(fn(request) {
      #(
        jev.estimate_tokens(request.0, questions()),
        jev.answered_before(conn, request.0, questions()),
      )
    })
  let #(answered, to_ask) = list.partition(asked, fn(r) { r.1 })
  Plan(
    awards: list.length(awards),
    requests: list.length(asked),
    to_ask: list.length(to_ask),
    answered: list.length(answered),
    tokens: list.fold(to_ask, 0, fn(sum, r) { sum + r.0 }),
  )
}

pub fn describe_plan(plan: Plan) -> String {
  int.to_string(plan.awards)
  <> " open candidates to read ("
  <> int.to_string(plan.requests)
  <> " distinct requests).\n"
  <> int.to_string(plan.to_ask)
  <> " requests to send, "
  <> int.to_string(plan.answered)
  <> " answered before (free). About "
  <> int.to_string(plan.tokens)
  <> " input tokens, "
  <> leads.dollars(leads.usd(plan.tokens))
  <> " (an estimate)."
}

// --- the hand check ------------------------------------------------------------------

/// Below this many of the 50 hand-checked awards agreeing, the reading is
/// not shown and the question is rewritten.
pub const agreement_threshold = 40

/// One hand-checked award. `checked_by` is `proposed` until the owner has
/// checked the answer, then `owner`.
pub type Checked {
  Checked(
    award_id: String,
    text: String,
    naics_title: String,
    psc_title: String,
    office: String,
    answer: String,
    checked_by: String,
  )
}

const sample_columns = [
  "award_id", "text", "naics_title", "psc_title", "office", "answer",
  "checked_by",
]

/// Read the hand check from its CSV: a header row with `sample_columns`,
/// then one award a row. Every answer must be an option's key.
pub fn parse_sample(csv: String) -> Result(List(Checked), String) {
  case parse_csv(csv) {
    [header, ..rows] if header == sample_columns ->
      list.try_map(rows, fn(row) {
        case row {
          [award_id, text, naics_title, psc_title, office, answer, checked_by] ->
            case is_option(answer) {
              True ->
                Ok(Checked(
                  award_id:,
                  text:,
                  naics_title:,
                  psc_title:,
                  office:,
                  answer:,
                  checked_by:,
                ))
              False ->
                Error(award_id <> ": " <> answer <> " is not an option's key")
            }
          _ -> Error("a row without seven fields: " <> string.join(row, ","))
        }
      })
    _ ->
      Error(
        "the hand check does not start with "
        <> string.join(sample_columns, ","),
      )
  }
}

pub fn load_sample(priv: String) -> Result(List(Checked), String) {
  let path = priv <> "/candidates/hand_check.csv"
  simplifile.read(path)
  |> result.replace_error("cannot read " <> path)
  |> result.try(parse_sample)
}

/// How many hand-checked awards Jev agrees with. `answers` maps an award id
/// to Jev's choice; an award Jev did not answer does not agree.
pub fn agreement(sample: List(Checked), answers: Dict(String, String)) -> Int {
  list.count(sample, fn(checked) {
    dict.get(answers, checked.award_id) == Ok(checked.answer)
  })
}

/// Whether the reading may be shown, given how many awards agreed.
pub fn is_shown(agreed: Int) -> Bool {
  agreed >= agreement_threshold
}

/// Rows of fields from CSV text: fields split on commas, a field in double
/// quotes may hold commas, newlines and doubled quotes. Blank lines are
/// skipped.
fn parse_csv(text: String) -> List(List(String)) {
  csv_loop(string.to_graphemes(text), [], [], [], False)
}

fn csv_loop(
  rest: List(String),
  field: List(String),
  row: List(String),
  rows: List(List(String)),
  quoted: Bool,
) -> List(List(String)) {
  let end_field = fn() { [string.concat(list.reverse(field)), ..row] }
  let end_row = fn() {
    case field, row {
      [], [] -> rows
      _, _ -> [list.reverse(end_field()), ..rows]
    }
  }
  case rest, quoted {
    [], _ -> list.reverse(end_row())
    ["\"", "\"", ..rest], True ->
      csv_loop(rest, ["\"", ..field], row, rows, True)
    ["\"", ..rest], True -> csv_loop(rest, field, row, rows, False)
    [g, ..rest], True -> csv_loop(rest, [g, ..field], row, rows, True)
    ["\"", ..rest], False -> csv_loop(rest, field, row, rows, True)
    [",", ..rest], False -> csv_loop(rest, [], end_field(), rows, False)
    ["\n", ..rest], False | ["\r\n", ..rest], False ->
      csv_loop(rest, [], [], end_row(), False)
    [g, ..rest], False -> csv_loop(rest, [g, ..field], row, rows, False)
  }
}

// --- the run ------------------------------------------------------------------------

/// Ask about every request still unanswered, `matcher.parallel` at a time,
/// and keep each answer on its awards' rows. Returns how many awards got an
/// answer and how many did not.
fn run(conn: Connection, db_path: String, key: String, awards: List(Award)) {
  list.sized_chunk(requests(awards), matcher.parallel)
  |> list.fold(#(0, 0), fn(counts, chunk) {
    let subject = process.new_subject()
    list.each(chunk, fn(request) {
      process.spawn(fn() {
        process.send(subject, #(request.1, ask(db_path, key, request)))
      })
    })
    list.filter_map(chunk, fn(_) { process.receive(subject, 90_000) })
    |> list.fold(counts, fn(counts, done) {
      let #(awards, answer) = done
      case answer {
        Ok(#(choice, confidence)) -> {
          list.each(awards, fn(award) { store(conn, award, choice, confidence) })
          #(counts.0 + list.length(awards), counts.1)
        }
        Error(_) -> #(counts.0, counts.1 + list.length(awards))
      }
    })
  })
}

/// Ask about one request. It opens its own connection, as it runs in its
/// own process.
fn ask(
  db_path: String,
  key: String,
  request: #(Json, List(Award)),
) -> Result(#(String, Float), String) {
  let label = case request.1 {
    [award, ..] -> "Candidate: " <> string.slice(award.piid, 0, 32)
    [] -> "Candidate"
  }
  use conn <- result.try(db.open(db_path) |> result.map_error(string.inspect))
  let reply = jev.ask(conn, key, label, request.0, questions())
  let _ = sqlight.close(conn)
  use reply <- result.try(reply |> result.map_error(jev.describe_error))
  answer_of(reply) |> result.replace_error("Jev gave no option")
}

/// Keep one answer for an award, replacing an older one.
pub fn store(
  conn: Connection,
  award: Award,
  choice: String,
  confidence: Float,
) {
  let _ =
    sqlight.query(
      "insert or replace into candidate_readings
         (piid, office_code, mainly_for, confidence)
       values (?1, ?2, ?3, ?4)",
      on: conn,
      with: [
        sqlight.text(award.piid),
        sqlight.text(award.office_code),
        sqlight.text(choice),
        sqlight.float(confidence),
      ],
      expecting: decode.success(Nil),
    )
  Nil
}

/// The award a hand-checked row describes, as Jev would read it.
pub fn checked_award(checked: Checked) -> Award {
  Award(
    piid: checked.award_id,
    office_code: "",
    text: checked.text,
    naics_title: checked.naics_title,
    psc_title: checked.psc_title,
    office: checked.office,
  )
}

/// Jev's answers on the hand-checked awards, by award id, each asked from
/// the row's own text. Most were asked in the run, so the cache answers
/// them for free.
fn sample_answers(
  db_path: String,
  key: String,
  sample: List(Checked),
) -> Dict(String, String) {
  list.filter_map(sample, fn(checked) {
    let award = checked_award(checked)
    ask(db_path, key, #(state(award), [award]))
    |> result.map(fn(answer) { #(checked.award_id, answer.0) })
    |> result.replace_error(Nil)
  })
  |> dict.from_list
}

// --- the command ----------------------------------------------------------------------

pub fn main() -> Nil {
  let env = fn(name, default) {
    config.get(name) |> result.map(string.trim) |> result.unwrap(default)
  }
  let db_path = env("VINDOR_DB", "vindor.db")
  let max_usd =
    env("VINDOR_CANDIDATES_MAX_USD", "0.30")
    |> float.parse
    |> result.unwrap(0.3)
  let go = env("VINDOR_CANDIDATES_GO", "") == "1"

  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(conn) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(conn)
  let assert Ok(Nil) = naics.ensure(conn, priv)
  let today = clock.today()
  let awards = eligible(conn, today, psc_titles(priv))
  let sample = load_sample(priv)
  let planned = plan(conn, awards)
  io.println(describe_plan(planned))
  io.println(case sample {
    Ok(sample) ->
      "Hand check: "
      <> int.to_string(list.length(sample))
      <> " awards, "
      <> int.to_string(
        list.count(sample, fn(checked) { checked.checked_by == "owner" }),
      )
      <> " checked by the owner. The reading is shown at "
      <> int.to_string(agreement_threshold)
      <> " or more in agreement."
    Error(why) -> "Hand check: " <> why <> "."
  })
  let key = jev.env_key()
  case go, key, leads.usd(planned.tokens) >. max_usd {
    _, _, _ if awards == [] ->
      io.println(
        "No open candidate has two of signals 1–4: the daily refresh builds them from graph.db. Nothing was asked.",
      )
    False, _, _ ->
      io.println(
        "Dry run: nothing was sent. `make candidates-read-go` asks Jev and keeps the answers.",
      )
    True, None, _ ->
      io.println(
        "TYPESAFE_API_KEY is not set, so there is no model to ask. Nothing was asked.",
      )
    True, Some(_), True ->
      io.println(
        "That is more than the limit of "
        <> leads.dollars(max_usd)
        <> " (VINDOR_CANDIDATES_MAX_USD). Nothing was asked.",
      )
    True, Some(key), False -> {
      let before =
        db.scalar(conn, "select coalesce(max(id), 0) from events", [])
      let #(answered, failed) = run(conn, db_path, key, awards)
      let spent =
        db.scalar(
          conn,
          "select coalesce(sum(tokens), 0) from events
           where kind = 'jev' and ok = 1 and cached = 0 and id > ?",
          [sqlight.int(before)],
        )
      io.println(
        int.to_string(answered)
        <> " candidates read, "
        <> int.to_string(failed)
        <> " not. Jev was billed "
        <> int.to_string(spent)
        <> " input tokens, "
        <> leads.dollars(leads.usd(spent))
        <> ".",
      )
      case sample {
        Ok(sample) -> {
          let agreed = agreement(sample, sample_answers(db_path, key, sample))
          io.println(
            "Agreed with the hand check on "
            <> int.to_string(agreed)
            <> " of "
            <> int.to_string(list.length(sample))
            <> case is_shown(agreed) {
              True -> "."
              False -> ": too few, so the reading is not shown."
            },
          )
        }
        Error(_) -> Nil
      }
    }
  }
}
