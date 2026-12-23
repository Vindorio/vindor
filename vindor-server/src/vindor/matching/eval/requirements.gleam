//// The checklist eval: `make eval-guide`.
////
//// `priv/eval/requirements.jsonl` holds hand labels: whether a notice asks
//// for one of the checklist's requirements (`vindor_core/pursuit_guide`),
//// and why. This scores the phrase rules against them every time, and Jev
//// only when `JEV=1` and `TYPESAFE_API_KEY` are both set: Jev costs money,
//// so without `JEV=1` it prints what asking would cost and stops there.
//// Jev is asked once per notice, all seven questions at once, the way a
//// pursuit asks; answers already in the cache are free.
////
//// An answer is right at 70% or more for a yes and 30% or less for a no,
//// the checklist's own lines between "likely asked for" and "not listed".

import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/result
import gleam/string
import simplifile
import vindor/config
import vindor/db
import vindor/matching/eval.{type Verdict, Right, Undecided, Wrong}
import vindor/matching/jev
import vindor/pursuit
import vindor_core/pursuit_guide
import wisp

/// One hand label: what the notice should say about one requirement.
pub type Label {
  Label(contract: String, requirement: String, expect: Bool, why: String)
}

/// Dollars per million input tokens, as `make eval-names` counts them.
const jev_price = 0.042

pub fn main() -> Nil {
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let key = config.get("TYPESAFE_API_KEY") |> result.map(string.trim)
  let ask = config.get("JEV") == Ok("1")
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(labels) = read_labels(priv <> "/eval/requirements.jsonl")
  let assert Ok(conn) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(conn)
  let contracts = db.every_contract(conn)
  let notice = fn(label: Label) {
    list.find(contracts, fn(c) { string.starts_with(c.id, label.contract) })
    |> result.replace_error("not in the database")
  }

  io.println("rules")
  let rules =
    list.map(labels, fn(label) {
      use c <- result.try(notice(label))
      pursuit_guide.rules_answers(pursuit.notice_text(c), "")
      |> probability_of(label.requirement)
    })
  report(labels, rules)

  io.println("")
  let notices =
    labels
    |> list.filter_map(notice)
    |> list.unique
  let unasked =
    list.filter(notices, fn(c) {
      !jev.answered_before(conn, pursuit.notice_state(c), pursuit.questions())
    })
  let tokens =
    unasked
    |> list.map(fn(c) {
      jev.estimate_tokens(pursuit.notice_state(c), pursuit.questions())
    })
    |> int.sum
  let cost =
    int.to_string(list.length(unasked))
    <> " of "
    <> int.to_string(list.length(notices))
    <> " notices not in the cache, about "
    <> int.to_string(tokens)
    <> " tokens, "
    <> cents(dollars(tokens))
  case ask, key {
    True, Ok(key) if key != "" -> {
      io.println("jev: " <> cost)
      let answers =
        list.map(notices, fn(c) {
          #(
            c.id,
            pursuit.ask_jev(conn, key, c) |> result.map(fn(got) { got.1 }),
          )
        })
        |> dict.from_list
      let jev =
        list.map(labels, fn(label) {
          use c <- result.try(notice(label))
          case dict.get(answers, c.id) {
            Ok(Ok(found)) -> probability_of(found, label.requirement)
            Ok(Error(e)) -> Error(jev.describe_error(e))
            Error(Nil) -> Error("not asked")
          }
        })
      report(labels, jev)
    }
    _, _ ->
      io.println(
        "jev: not asked. Asking would send "
        <> cost
        <> ". Run with JEV=1 and TYPESAFE_API_KEY set to ask.",
      )
  }
}

/// What one contender said about one requirement.
fn probability_of(
  answers: List(pursuit_guide.Answer),
  requirement: String,
) -> Result(Float, String) {
  list.find(answers, fn(a) { a.requirement == requirement })
  |> result.map(fn(a) { a.probability })
  |> result.replace_error("no answer about " <> requirement)
}

fn report(labels: List(Label), got: List(Result(Float, String))) -> Nil {
  let verdicts =
    list.map2(labels, got, fn(label, got) {
      io.println(
        pad(label.contract, 14)
        <> pad(label.requirement, 18)
        <> pad(
          case label.expect {
            True -> "yes"
            False -> "no"
          },
          5,
        )
        <> case got {
          Ok(p) ->
            int.to_string(float.round(p *. 100.0))
            <> "% "
            <> case eval.notice_verdict(label.expect, p) {
              Right -> ""
              Wrong -> "✗ " <> label.why
              Undecided -> "? " <> label.why
            }
          Error(why) -> "- " <> why
        },
      )
      result.map(got, eval.notice_verdict(label.expect, _))
    })
  io.println(tally(verdicts))
}

/// The score line: right, wrong and unsettled, of all the labels.
pub fn tally(verdicts: List(Result(Verdict, String))) -> String {
  let count = fn(v) { list.count(verdicts, fn(got) { got == Ok(v) }) }
  int.to_string(count(Right))
  <> " right, "
  <> int.to_string(count(Wrong))
  <> " wrong, "
  <> int.to_string(count(Undecided))
  <> " unsettled, of "
  <> int.to_string(list.length(verdicts))
}

pub fn dollars(tokens: Int) -> Float {
  int.to_float(tokens) /. 1_000_000.0 *. jev_price
}

/// Dollars as cents, to two places: Jev is cheap enough that dollars read
/// as `3.7e-4`.
pub fn cents(dollars: Float) -> String {
  float.to_string(float.to_precision(dollars *. 100.0, 2)) <> " cents"
}

pub fn read_labels(path: String) -> Result(List(Label), String) {
  use text <- result.try(
    simplifile.read(path) |> result.replace_error("cannot read " <> path),
  )
  text
  |> string.split("\n")
  |> list.filter(fn(line) { string.trim(line) != "" })
  |> list.try_map(fn(line) {
    use label <- result.try(
      json.parse(line, {
        use contract <- decode.field("contract", decode.string)
        use requirement <- decode.field("requirement", decode.string)
        use expect <- decode.field("expect", decode.bool)
        use why <- decode.optional_field("why", "", decode.string)
        decode.success(Label(contract:, requirement:, expect:, why:))
      })
      |> result.replace_error("bad line in " <> path <> ": " <> line),
    )
    case pursuit_guide.requirement(label.requirement) {
      Ok(_) -> Ok(label)
      Error(Nil) ->
        Error("no requirement " <> label.requirement <> " in " <> path)
    }
  })
}

fn pad(text: String, width: Int) -> String {
  string.pad_end(text, width, " ")
}
