//// The yardstick: `make eval`.
////
//// `priv/eval/golden.jsonl` holds profile × contract pairs with the route a
//// person would choose (prime, team or pass) and why. This runs the rules and,
//// when `TYPESAFE_API_KEY` is set, Jev over the same pairs and prints:
////
//// - how many routes each gets right;
//// - how often Jev and the rules agree;
//// - whether `matcher.rank` orders each business's contracts the way the
////   labels do (prime above team above pass). That number is what to watch
////   when changing the ranking weights.
////
//// `priv/eval/notices.jsonl` holds yes-or-no labels for the questions the
//// lead board asks of a notice alone (`matcher.notice_questions`). With a key
//// it asks Jev about each labelled notice and counts the answers that are
//// right (70% or more for a yes, 30% or less for a no), wrong, and unsettled.

import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import simplifile
import vindor/config
import vindor/db
import vindor/embed/vectors
import vindor/matching/jev
import vindor/matching/leads
import vindor/matching/matcher.{type Match}
import vindor_core/clock
import wisp

pub type Golden {
  Golden(business: String, contract: String, expect: String, why: String)
}

pub type Row {
  Row(golden: Golden, title: String, rules: Match, jev: Option(Match))
}

pub fn main() -> Nil {
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let key =
    config.get("TYPESAFE_API_KEY")
    |> result.map(string.trim)
    |> result.try(fn(k) {
      case k {
        "" -> Error(Nil)
        _ -> Ok(k)
      }
    })
    |> option.from_result
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(conn)
  let assert Ok(_) = db.seed(conn, priv)
  let _ = db.embed_missing(conn, model)
  let assert Ok(golden) = read_golden(priv <> "/eval/golden.jsonl")

  let contracts = db.every_contract(conn)
  let partners = db.partners(conn)
  let rows =
    list.filter_map(golden, fn(g) {
      use profile <- result.try(
        list.find(partners, fn(p) { p.name == g.business }),
      )
      use contract <- result.try(
        list.find(contracts, fn(c) { string.starts_with(c.id, g.contract) }),
      )
      let judge = fn(key) {
        matcher.judge(
          conn,
          profile,
          contract,
          model,
          matcher.Options(
            db_path:,
            key:,
            limit: 1,
            only: None,
            today: clock.today(),
          ),
        )
      }
      let jev = case key {
        None -> None
        Some(_) ->
          case judge(key) {
            matcher.Match(source: matcher.FromJev(_), ..) as m -> Some(m)
            // The call failed and the matcher fell back to the rules.
            _ -> None
          }
      }
      Ok(Row(golden: g, title: contract.title, rules: judge(None), jev:))
    })

  io.println(
    pad("business", 28)
    <> pad("contract", 44)
    <> pad("expect", 8)
    <> pad("rules", 8)
    <> "jev",
  )
  list.each(rows, fn(r) {
    io.println(
      pad(r.golden.business, 28)
      <> pad(string.slice(r.title, 0, 42), 44)
      <> pad(r.golden.expect, 8)
      <> pad(mark(matcher.route_of(r.rules), r.golden.expect), 8)
      <> case r.jev {
        Some(m) -> mark(matcher.route_of(m), r.golden.expect)
        None -> "-"
      },
    )
  })
  io.println("")

  let total = list.length(rows)
  let skipped = list.length(golden) - total
  case skipped {
    0 -> Nil
    n ->
      io.println(
        int.to_string(n)
        <> " golden rows name a business or contract not in the seed",
      )
  }
  let rules = list.map(rows, fn(r) { #(r.golden, r.rules) })
  io.println("rules   " <> summary(rules, total))
  let jev =
    list.filter_map(rows, fn(r) {
      option.to_result(r.jev, Nil) |> result.map(fn(m) { #(r.golden, m) })
    })
  case key, jev {
    None, _ -> io.println("jev     off: set TYPESAFE_API_KEY (make key)")
    Some(_), [] -> io.println("jev     every call failed; check the key")
    Some(_), _ -> {
      io.println("jev     " <> summary(jev, list.length(jev)))
      let agree =
        list.count(rows, fn(r) {
          case r.jev {
            Some(m) -> matcher.route_of(m) == matcher.route_of(r.rules)
            None -> False
          }
        })
      io.println(
        "jev and the rules agree on "
        <> int.to_string(agree)
        <> " of "
        <> int.to_string(list.length(jev)),
      )
    }
  }

  io.println("")
  let assert Ok(labels) = read_notice_golden(priv <> "/eval/notices.jsonl")
  case key {
    None ->
      io.println(
        "notice questions: "
        <> int.to_string(list.length(labels))
        <> " labels, not asked without TYPESAFE_API_KEY",
      )
    Some(key) -> {
      let verdicts =
        list.map(labels, fn(label) {
          let asked = {
            use contract <- result.try(
              list.find(contracts, fn(c) {
                string.starts_with(c.id, label.contract)
              })
              |> result.replace_error("not in the database"),
            )
            use reply <- result.try(leads.ask_notice(conn, key, contract))
            case dict.get(reply.answers, label.question) {
              Ok(jev.NoulAnswer(p)) -> Ok(p)
              _ -> Error("no answer")
            }
          }
          io.println(
            pad(label.contract, 14)
            <> pad(label.question, 22)
            <> pad(
              case label.expect {
                True -> "yes"
                False -> "no"
              },
              5,
            )
            <> case asked {
              Ok(p) ->
                int.to_string(float.round(p *. 100.0))
                <> "% "
                <> verdict_name(notice_verdict(label.expect, p))
              Error(why) -> "- " <> why
            },
          )
          asked |> result.map(notice_verdict(label.expect, _))
        })
      let how_many = fn(v) { list.count(verdicts, fn(got) { got == Ok(v) }) }
      io.println(
        "notice questions: "
        <> int.to_string(how_many(Right))
        <> " right, "
        <> int.to_string(how_many(Wrong))
        <> " wrong, "
        <> int.to_string(how_many(Undecided))
        <> " unsettled, of "
        <> int.to_string(list.length(labels)),
      )
    }
  }
}

// --- the notice questions -------------------------------------------------------

/// A hand label: what one notice question should answer for one notice.
pub type NoticeGolden {
  NoticeGolden(contract: String, question: String, expect: Bool, why: String)
}

pub type Verdict {
  Right
  Wrong
  /// Between 30% and 70%: Jev did not settle it.
  Undecided
}

pub fn notice_verdict(expect: Bool, p: Float) -> Verdict {
  case leads.settled(p), expect {
    leads.Yes, True | leads.No, False -> Right
    leads.Unsettled, _ -> Undecided
    _, _ -> Wrong
  }
}

fn verdict_name(verdict: Verdict) -> String {
  case verdict {
    Right -> ""
    Wrong -> "✗"
    Undecided -> "?"
  }
}

pub fn read_notice_golden(path: String) -> Result(List(NoticeGolden), String) {
  use text <- result.try(
    simplifile.read(path) |> result.replace_error("cannot read " <> path),
  )
  text
  |> string.split("\n")
  |> list.filter(fn(line) { string.trim(line) != "" })
  |> list.try_map(fn(line) {
    json.parse(line, {
      use contract <- decode.field("contract", decode.string)
      use question <- decode.field("question", decode.string)
      use expect <- decode.field("expect", decode.bool)
      use why <- decode.optional_field("why", "", decode.string)
      decode.success(NoticeGolden(contract:, question:, expect:, why:))
    })
    |> result.replace_error("bad line in " <> path <> ": " <> line)
  })
}

fn summary(judged: List(#(Golden, Match)), total: Int) -> String {
  let right =
    list.count(judged, fn(pair) {
      matcher.route_of(pair.1) == { pair.0 }.expect
    })
  let #(ordered, pairs) = ordering(judged)
  "routes right "
  <> int.to_string(right)
  <> " of "
  <> int.to_string(total)
  <> " · rank order right "
  <> int.to_string(ordered)
  <> " of "
  <> int.to_string(pairs)
}

/// Among one business's contracts, every pair with different labels should
/// rank the better label higher. Returns #(pairs ordered right, pairs).
pub fn ordering(judged: List(#(Golden, Match))) -> #(Int, Int) {
  let pairs =
    list.combination_pairs(judged)
    |> list.filter(fn(pair) {
      let #(#(a, _), #(b, _)) = pair
      a.business == b.business && worth(a.expect) != worth(b.expect)
    })
  let ordered =
    list.count(pairs, fn(pair) {
      let #(#(a, ma), #(b, mb)) = pair
      case worth(a.expect) > worth(b.expect) {
        True -> ma.rank >. mb.rank
        False -> mb.rank >. ma.rank
      }
    })
  #(ordered, list.length(pairs))
}

fn worth(route: String) -> Int {
  case route {
    "prime" -> 2
    "team" -> 1
    _ -> 0
  }
}

fn mark(got: String, expect: String) -> String {
  case got == expect {
    True -> got
    False -> got <> " ✗"
  }
}

fn pad(text: String, width: Int) -> String {
  string.pad_end(text, width, " ")
}

pub fn read_golden(path: String) -> Result(List(Golden), String) {
  use text <- result.try(
    simplifile.read(path) |> result.replace_error("cannot read " <> path),
  )
  text
  |> string.split("\n")
  |> list.filter(fn(line) { string.trim(line) != "" })
  |> list.try_map(fn(line) {
    json.parse(line, {
      use business <- decode.field("business", decode.string)
      use contract <- decode.field("contract", decode.string)
      use expect <- decode.field("expect", decode.string)
      use why <- decode.optional_field("why", "", decode.string)
      decode.success(Golden(business:, contract:, expect:, why:))
    })
    |> result.replace_error("bad line in " <> path <> ": " <> line)
  })
}
