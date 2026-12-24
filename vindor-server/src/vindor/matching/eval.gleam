//// The route and notice-question evals: `make eval` (E2 and E3 in
//// docs/prd/model-evals.md).
////
//// `priv/eval/golden.jsonl` holds profile × contract pairs with the route a
//// person would choose (prime, team or pass) and why. `priv/eval/notices.jsonl`
//// holds yes-or-no labels for the questions the lead board asks of a notice
//// alone (`matcher.notice_questions`).
////
//// Every contender it can reach answers both: the rules, which need nothing;
//// Jev when `TYPESAFE_API_KEY` is set; and the models on this computer named
//// by `VINDOR_LOCAL_ENDPOINT` and `VINDOR_LOCAL_MODELS`, as in
//// `vindor/matching/eval/names`. Readings are saved under
//// `priv/eval/results/` (`routes-…` and `notices-…`), and
//// `docs/eval-report-tasks.md` is written from every saved reading:
////
//// - E2: how many routes each gets right, how often it agrees with the rules,
////   and whether its ranks order each business's contracts the way the labels
////   do (prime above team above pass). That number is what to watch when
////   changing the ranking weights;
//// - E3: answers that are right (70% or more for a yes, 30% or less for a
////   no), wrong and unsettled, question by question.
////
//// Model answers are cached by request, so a rerun costs nothing.

import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import simplifile
import sqlight.{type Connection}
import vindor/config
import vindor/db.{type Profile}
import vindor/embed/model2vec.{type Model}
import vindor/embed/vectors
import vindor/matching/eval/names
import vindor/matching/jev
import vindor/matching/leads
import vindor/matching/matcher
import vindor_core/clock
import vindor_core/contract.{type Contract}
import wisp

// --- the data -----------------------------------------------------------------

pub type Golden {
  Golden(business: String, contract: String, expect: String, why: String)
}

/// A hand label: what one notice question should answer for one notice.
pub type NoticeGolden {
  NoticeGolden(contract: String, question: String, expect: Bool, why: String)
}

/// One contender's route for one golden pair, and the rank it gives it.
pub type RouteReading {
  RouteReading(
    business: String,
    contract: String,
    route: String,
    rank: Float,
    tokens: Int,
    ms: Int,
  )
}

/// One contender's probability that a notice question is true.
pub type NoticeReading {
  NoticeReading(
    contract: String,
    question: String,
    p: Float,
    tokens: Int,
    ms: Int,
  )
}

/// A golden pair with the profile and contract it names.
type Case {
  Case(golden: Golden, profile: Profile, contract: Contract)
}

type Contender(item, answer) {
  Contender(
    name: String,
    /// Dollars per million input tokens; 0 for anything that runs here.
    price: Float,
    ask: fn(item) -> Result(#(answer, Int), String),
  )
}

pub type Verdict {
  Right
  Wrong
  /// Between 30% and 70%: the contender did not settle it.
  Undecided
}

pub fn notice_verdict(expect: Bool, p: Float) -> Verdict {
  case leads.settled(p), expect {
    leads.Yes, True | leads.No, False -> Right
    leads.Unsettled, _ -> Undecided
    _, _ -> Wrong
  }
}

// --- the contenders: routes ----------------------------------------------------

fn options(db_path: String, key: Option(String)) -> matcher.Options {
  matcher.Options(db_path:, key:, limit: 1, only: None, today: clock.today())
}

fn rules_routes(conn: Connection, db_path: String, model: Model) {
  Contender(name: "rules", price: 0.0, ask: fn(c: Case) {
    let m =
      matcher.judge(conn, c.profile, c.contract, model, options(db_path, None))
    Ok(#(#(matcher.route_of(m), m.rank), 0))
  })
}

fn jev_routes(conn: Connection, db_path: String, model: Model, key: String) {
  Contender(name: "jev", price: names.jev_price, ask: fn(c: Case) {
    case
      matcher.judge(
        conn,
        c.profile,
        c.contract,
        model,
        options(db_path, Some(key)),
      )
    {
      matcher.Match(source: matcher.FromJev(_), ..) as m ->
        Ok(#(#(matcher.route_of(m), m.rank), m.tokens))
      matcher.Match(source: matcher.FromRules(why), ..) ->
        Error("fell back to the rules: " <> why)
    }
  })
}

const route_system = "You advise a small US business on one federal contract notice. Reply with exactly one word: prime, team or pass.\nprime: bid alone as prime. The work fits, the business may bid under the set-aside, and it can deliver the work itself.\nteam: bid with a partner. The business fits part of the work, or needs a partner's certification, capacity, location or past performance.\npass: the work is outside what the business does."

pub fn route_body(
  model: String,
  profile: Profile,
  contract: Contract,
) -> String {
  local_body(
    model,
    8,
    route_system <> "\nSet-asides: " <> matcher.eligible_question,
    json.to_string(matcher.state(profile, contract, [])),
  )
}

/// The route in a chat reply: the first of prime, team or pass it says.
pub fn parse_route(text: String) -> Result(String, Nil) {
  string.lowercase(text)
  |> string.to_graphemes
  |> list.map(fn(g) {
    case string.contains("abcdefghijklmnopqrstuvwxyz", g) {
      True -> g
      False -> " "
    }
  })
  |> string.concat
  |> string.split(" ")
  |> list.find(fn(word) { list.contains(["prime", "team", "pass"], word) })
}

fn local_routes(conn: Connection, url: String, model: String) {
  Contender(name: model, price: 0.0, ask: fn(c: Case) {
    use #(content, tokens) <- result.try(names.local_chat(
      conn,
      url,
      route_body(model, c.profile, c.contract),
    ))
    case parse_route(content) {
      // A one-word answer has no confidence, so its rank is the route's worth.
      Ok(route) -> Ok(#(#(route, int.to_float(worth(route))), tokens))
      Error(Nil) -> Error("no route in: " <> string.slice(content, 0, 60))
    }
  })
}

// --- the contenders: notice questions -----------------------------------------

fn jev_notices(conn: Connection, key: String, labels: List(NoticeGolden)) {
  Contender(name: "jev", price: names.jev_price, ask: fn(item) {
    let #(label, contract): #(NoticeGolden, Contract) = item
    use reply <- result.try(leads.ask_notice(conn, key, contract))
    // One request answers every question about a notice; its tokens are
    // shared among that notice's labels.
    let share = list.count(labels, fn(l) { l.contract == label.contract })
    case dict.get(reply.answers, label.question) {
      Ok(jev.NoulAnswer(p)) -> Ok(#(p, reply.input_tokens / int.max(share, 1)))
      _ -> Error("no answer")
    }
  })
}

const notice_system = "You read a US federal contract notice. Reply with only a number from 0 to 100: the probability that this statement about the notice is true."

/// The statement a notice question asks about, as plain words.
pub fn notice_statement(question: String) -> Result(String, Nil) {
  case list.key_find(matcher.notice_questions(), question) {
    Ok(jev.Noul(text)) -> Ok(string.replace(text, "`notice`", "the notice"))
    _ -> Error(Nil)
  }
}

pub fn notice_body(
  model: String,
  statement: String,
  contract: Contract,
) -> String {
  local_body(
    model,
    16,
    notice_system <> "\nStatement: " <> statement,
    json.to_string(matcher.notice_state(contract)),
  )
}

fn local_notices(conn: Connection, url: String, model: String) {
  Contender(name: model, price: 0.0, ask: fn(item) {
    let #(label, contract): #(NoticeGolden, Contract) = item
    use statement <- result.try(
      notice_statement(label.question)
      |> result.replace_error("not a yes-or-no question: " <> label.question),
    )
    use #(content, tokens) <- result.try(names.local_chat(
      conn,
      url,
      notice_body(model, statement, contract),
    ))
    names.parse_percent(content)
    |> result.map(fn(p) { #(p, tokens) })
    |> result.replace_error("no number in: " <> string.slice(content, 0, 60))
  })
}

fn local_body(
  model: String,
  max_tokens: Int,
  system: String,
  user: String,
) -> String {
  json.object([
    #("model", json.string(model)),
    #("temperature", json.float(0.0)),
    #("max_tokens", json.int(max_tokens)),
    // Thinking used up every token before the answer (see `names.local_body`).
    #("reasoning_effort", json.string("none")),
    #(
      "messages",
      json.preprocessed_array([
        json.object([
          #("role", json.string("system")),
          #("content", json.string(system)),
        ]),
        json.object([
          #("role", json.string("user")),
          #("content", json.string(user)),
        ]),
      ]),
    ),
  ])
  |> json.to_string
}

/// What asking Jev the route and notice questions not yet in the cache would
/// cost, in dollars.
fn jev_estimate(
  conn: Connection,
  model: Model,
  cases: List(Case),
  notices: List(Contract),
) -> Float {
  let requests =
    list.append(
      list.map(cases, fn(c) {
        matcher.jev_request(conn, c.profile, c.contract, model)
      }),
      list.map(notices, fn(contract) {
        #(matcher.notice_state(contract), matcher.notice_questions())
      }),
    )
  let tokens =
    requests
    |> list.filter(fn(r) { !jev.answered_before(conn, r.0, r.1) })
    |> list.map(fn(r) { jev.estimate_tokens(r.0, r.1) })
    |> int.sum
  int.to_float(tokens) /. 1_000_000.0 *. names.jev_price
}

// --- the run ------------------------------------------------------------------

fn run(
  contender: Contender(item, answer),
  items: List(item),
  reading: fn(item, answer, Int, Int) -> reading,
) -> List(reading) {
  io.print(string.pad_end(contender.name, 28, " "))
  let outcomes =
    list.map(items, fn(item) {
      let started = timestamp.system_time()
      let asked = contender.ask(item)
      let ms =
        timestamp.difference(started, timestamp.system_time())
        |> duration.to_milliseconds
      result.map(asked, fn(answer) { reading(item, answer.0, answer.1, ms) })
    })
  let readings = result.values(outcomes)
  let failed = list.length(outcomes) - list.length(readings)
  io.println(
    int.to_string(list.length(readings))
    <> " answered"
    <> case failed, list.find(outcomes, result.is_error) {
      0, _ -> ""
      n, Ok(Error(why)) ->
        ", " <> int.to_string(n) <> " failed (first: " <> why <> ")"
      n, _ -> ", " <> int.to_string(n) <> " failed"
    },
  )
  readings
}

pub fn main() -> Nil {
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(conn)
  let assert Ok(_) = db.seed(conn, priv)
  let _ = db.embed_missing(conn, model)
  let assert Ok(golden) = read_golden(priv <> "/eval/golden.jsonl")
  let assert Ok(labels) = read_notice_golden(priv <> "/eval/notices.jsonl")
  let results = priv <> "/eval/results"
  let assert Ok(Nil) = simplifile.create_directory_all(results)

  let contracts = db.every_contract(conn)
  let partners = db.partners(conn)
  let find = fn(prefix) {
    list.find(contracts, fn(c) { string.starts_with(c.id, prefix) })
  }
  let cases =
    list.filter_map(golden, fn(g) {
      use profile <- result.try(
        list.find(partners, fn(p) { p.name == g.business }),
      )
      use contract <- result.try(find(g.contract))
      Ok(Case(golden: g, profile:, contract:))
    })
  let notices =
    list.filter_map(labels, fn(label) {
      find(label.contract) |> result.map(fn(c) { #(label, c) })
    })
  report_missing(list.length(golden) - list.length(cases), "golden rows")
  report_missing(list.length(labels) - list.length(notices), "notice labels")

  let jev = case names.env("TYPESAFE_API_KEY") {
    None -> {
      io.println("jev: off, set TYPESAFE_API_KEY (make key)")
      None
    }
    Some(key) -> {
      let unique =
        list.map(notices, fn(n) { n.1 })
        |> list.unique
      let dollars = jev_estimate(conn, model, cases, unique)
      io.println(
        "jev: new questions would cost about $" <> names.fixed(dollars, 4),
      )
      case
        dollars <=. names.spend_ceiling
        || names.env("VINDOR_EVAL_SPEND") == Some("1")
      {
        True -> Some(key)
        False -> {
          io.println(
            "jev: over the $"
            <> names.fixed(names.spend_ceiling, 2)
            <> " ceiling, not asked. VINDOR_EVAL_SPEND=1 allows it",
          )
          None
        }
      }
    }
  }
  let local = case
    names.env("VINDOR_LOCAL_ENDPOINT"),
    names.env("VINDOR_LOCAL_MODELS")
  {
    Some(url), Some(models) ->
      string.split(models, ",")
      |> list.map(string.trim)
      |> list.filter(fn(name) { name != "" })
      |> list.map(fn(name) { #(url, name) })
    _, _ -> {
      io.println(
        "local models: off, set VINDOR_LOCAL_ENDPOINT and VINDOR_LOCAL_MODELS",
      )
      []
    }
  }

  io.println("")
  io.println("E2: routes")
  let route_contenders =
    list.flatten([
      [rules_routes(conn, db_path, model)],
      option.map(jev, jev_routes(conn, db_path, model, _)) |> option_list,
      list.map(local, fn(l) { local_routes(conn, l.0, l.1) }),
    ])
  list.each(route_contenders, fn(contender) {
    run(contender, cases, fn(c, answer, tokens, ms) {
      let #(route, rank) = answer
      RouteReading(
        business: c.golden.business,
        contract: c.golden.contract,
        route:,
        rank:,
        tokens:,
        ms:,
      )
    })
    |> save(
      results <> "/routes-" <> names.slug(contender.name) <> ".jsonl",
      _,
      route_json,
    )
  })

  io.println("")
  io.println("E3: notice questions")
  let notice_contenders =
    list.flatten([
      option.map(jev, jev_notices(conn, _, labels)) |> option_list,
      list.map(local, fn(l) { local_notices(conn, l.0, l.1) }),
    ])
  list.each(notice_contenders, fn(contender) {
    run(contender, notices, fn(item, p, tokens, ms) {
      let #(label, _) = item
      NoticeReading(
        contract: label.contract,
        question: label.question,
        p:,
        tokens:,
        ms:,
      )
    })
    |> save(
      results <> "/notices-" <> names.slug(contender.name) <> ".jsonl",
      _,
      notice_json,
    )
  })

  let prices = dict.from_list([#("rules", 0.0), #("jev", names.jev_price)])
  let routes =
    saved(results, "routes-", read_route_readings)
    |> list.map(fn(s) { #(s.0, join_routes(golden, s.1)) })
  let answers =
    saved(results, "notices-", read_notice_readings)
    |> list.map(fn(s) { #(s.0, join_notices(labels, s.1)) })
  let text = report(golden, labels, routes, answers, prices)
  let assert Ok(Nil) = simplifile.write("../docs/eval-report-tasks.md", text)
  io.println("")
  io.println(text)
  io.println("wrote docs/eval-report-tasks.md")
}

fn report_missing(n: Int, what: String) -> Nil {
  case n {
    0 -> Nil
    n ->
      io.println(
        int.to_string(n)
        <> " "
        <> what
        <> " name a business or contract not in the database",
      )
  }
}

/// A run where every call failed must not wipe an earlier good one.
fn save(path: String, readings: List(a), to_json: fn(a) -> json.Json) -> Nil {
  case readings {
    [] -> Nil
    _ -> {
      let text =
        list.map(readings, fn(r) { json.to_string(to_json(r)) })
        |> string.join("\n")
      let assert Ok(Nil) = simplifile.write(path, text <> "\n")
      Nil
    }
  }
}

/// Every saved reading file with this prefix, by contender name.
fn saved(
  results: String,
  prefix: String,
  read: fn(String) -> Result(List(a), String),
) -> List(#(String, List(a))) {
  let assert Ok(files) = simplifile.read_directory(results)
  list.sort(files, string.compare)
  |> list.filter_map(fn(file) {
    case string.starts_with(file, prefix), string.ends_with(file, ".jsonl") {
      True, True -> {
        let name =
          file |> string.drop_start(string.length(prefix)) |> string.drop_end(6)
        read(results <> "/" <> file)
        |> result.map(fn(readings) { #(name, readings) })
        |> result.replace_error(Nil)
      }
      _, _ -> Error(Nil)
    }
  })
}

// --- scoring ------------------------------------------------------------------

/// Each golden pair with this contender's reading of it, if it has one.
pub fn join_routes(
  golden: List(Golden),
  readings: List(RouteReading),
) -> List(#(Golden, RouteReading)) {
  let by_key =
    list.map(readings, fn(r) { #(#(r.business, r.contract), r) })
    |> dict.from_list
  list.filter_map(golden, fn(g) {
    dict.get(by_key, #(g.business, g.contract)) |> result.map(fn(r) { #(g, r) })
  })
}

/// Each label with this contender's reading of it, if it has one.
pub fn join_notices(
  labels: List(NoticeGolden),
  readings: List(NoticeReading),
) -> List(#(NoticeGolden, NoticeReading)) {
  let by_key =
    list.map(readings, fn(r) { #(#(r.contract, r.question), r) })
    |> dict.from_list
  list.filter_map(labels, fn(l) {
    dict.get(by_key, #(l.contract, l.question)) |> result.map(fn(r) { #(l, r) })
  })
}

/// Among one business's contracts, every pair with different labels should
/// rank the better label higher. Returns #(pairs ordered right, pairs).
pub fn ordering(judged: List(#(Golden, Float))) -> #(Int, Int) {
  let pairs =
    list.combination_pairs(judged)
    |> list.filter(fn(pair) {
      let #(#(a, _), #(b, _)) = pair
      a.business == b.business && worth(a.expect) != worth(b.expect)
    })
  let ordered =
    list.count(pairs, fn(pair) {
      let #(#(a, ra), #(b, rb)) = pair
      case worth(a.expect) > worth(b.expect) {
        True -> ra >. rb
        False -> rb >. ra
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

pub type RouteScores {
  RouteScores(
    n: Int,
    right: Int,
    /// Right answers by label: #(label, right, of).
    by_label: List(#(String, Int, Int)),
    ordered: Int,
    pairs: Int,
    tokens: Int,
    mean_ms: Float,
  )
}

pub fn score_routes(judged: List(#(Golden, RouteReading))) -> RouteScores {
  let right = fn(pair: #(Golden, RouteReading)) {
    { pair.1 }.route == { pair.0 }.expect
  }
  let by_label =
    list.map(["prime", "team", "pass"], fn(label) {
      let these = list.filter(judged, fn(pair) { { pair.0 }.expect == label })
      #(label, list.count(these, right), list.length(these))
    })
  let #(ordered, pairs) =
    ordering(list.map(judged, fn(pair) { #(pair.0, { pair.1 }.rank) }))
  RouteScores(
    n: list.length(judged),
    right: list.count(judged, right),
    by_label:,
    ordered:,
    pairs:,
    tokens: int.sum(list.map(judged, fn(pair) { { pair.1 }.tokens })),
    mean_ms: mean_ms(list.map(judged, fn(pair) { { pair.1 }.ms })),
  )
}

/// How many pairs two contenders both answered, and on how many they chose
/// the same route.
pub fn agreement(
  a: List(#(Golden, RouteReading)),
  b: List(#(Golden, RouteReading)),
) -> #(Int, Int) {
  let routes =
    list.map(b, fn(pair) {
      #(#({ pair.1 }.business, { pair.1 }.contract), { pair.1 }.route)
    })
    |> dict.from_list
  let both =
    list.filter_map(a, fn(pair) {
      dict.get(routes, #({ pair.1 }.business, { pair.1 }.contract))
      |> result.map(fn(route) { route == { pair.1 }.route })
    })
  #(list.count(both, fn(same) { same }), list.length(both))
}

pub type NoticeScores {
  NoticeScores(
    n: Int,
    right: Int,
    wrong: Int,
    unsettled: Int,
    brier: Float,
    /// Right answers by question: #(question, right, of).
    by_question: List(#(String, Int, Int)),
    tokens: Int,
    mean_ms: Float,
  )
}

pub fn score_notices(
  judged: List(#(NoticeGolden, NoticeReading)),
) -> NoticeScores {
  let verdict = fn(pair: #(NoticeGolden, NoticeReading)) {
    notice_verdict({ pair.0 }.expect, { pair.1 }.p)
  }
  let questions =
    list.map(judged, fn(pair) { { pair.0 }.question }) |> list.unique
  let by_question =
    list.map(questions, fn(q) {
      let these = list.filter(judged, fn(pair) { { pair.0 }.question == q })
      #(
        q,
        list.count(these, fn(pair) { verdict(pair) == Right }),
        list.length(these),
      )
    })
  let squares =
    list.map(judged, fn(pair) {
      let truth = case { pair.0 }.expect {
        True -> 1.0
        False -> 0.0
      }
      let gap = { pair.1 }.p -. truth
      gap *. gap
    })
  NoticeScores(
    n: list.length(judged),
    right: list.count(judged, fn(pair) { verdict(pair) == Right }),
    wrong: list.count(judged, fn(pair) { verdict(pair) == Wrong }),
    unsettled: list.count(judged, fn(pair) { verdict(pair) == Undecided }),
    brier: mean(squares),
    by_question:,
    tokens: int.sum(list.map(judged, fn(pair) { { pair.1 }.tokens })),
    mean_ms: mean_ms(list.map(judged, fn(pair) { { pair.1 }.ms })),
  )
}

fn mean(values: List(Float)) -> Float {
  case values {
    [] -> 0.0
    _ -> float.sum(values) /. int.to_float(list.length(values))
  }
}

fn mean_ms(values: List(Int)) -> Float {
  mean(list.map(values, int.to_float))
}

fn ratio(part: Int, whole: Int) -> Float {
  case whole {
    0 -> 0.0
    _ -> int.to_float(part) /. int.to_float(whole)
  }
}

// --- the report ---------------------------------------------------------------

pub fn report(
  golden: List(Golden),
  labels: List(NoticeGolden),
  routes: List(#(String, List(#(Golden, RouteReading)))),
  answers: List(#(String, List(#(NoticeGolden, NoticeReading)))),
  prices: Dict(String, Float),
) -> String {
  let dollars = fn(name, tokens) {
    "$"
    <> names.fixed(
      int.to_float(tokens)
        /. 1_000_000.0
        *. { dict.get(prices, name) |> result.unwrap(0.0) },
      4,
    )
  }
  let row = fn(cells) { "| " <> string.join(cells, " | ") <> " |" }
  let of = fn(part, whole) {
    int.to_string(part) <> "/" <> int.to_string(whole)
  }
  let rules = list.key_find(routes, "rules")

  let route_scores = list.map(routes, fn(s) { #(s.0, s.1, score_routes(s.1)) })
  let route_table =
    [
      "| Contender | Pairs | Routes right | Accuracy | Rank order | Agrees with rules | Tokens | Dollars | Mean ms |",
      "|---|---|---|---|---|---|---|---|---|",
      ..list.map(route_scores, fn(s) {
        let #(name, judged, scores) = s
        row([
          name,
          int.to_string(scores.n),
          of(scores.right, scores.n),
          percent(ratio(scores.right, scores.n)),
          of(scores.ordered, scores.pairs),
          case rules {
            Ok(rules) -> {
              let #(same, both) = agreement(judged, rules)
              of(same, both)
            }
            Error(Nil) -> "-"
          },
          int.to_string(scores.tokens),
          dollars(name, scores.tokens),
          names.fixed(scores.mean_ms, 1),
        ])
      })
    ]
    |> string.join("\n")
  let route_labels =
    list.map(route_scores, fn(s) {
      "- **"
      <> s.0
      <> ":** "
      <> string.join(
        list.map({ s.2 }.by_label, fn(l) { l.0 <> " " <> of(l.1, l.2) }),
        ", ",
      )
    })
    |> string.join("\n")

  let notice_scores = list.map(answers, fn(s) { #(s.0, score_notices(s.1)) })
  let notice_table =
    [
      "| Contender | Labels | Right | Wrong | Unsettled | Accuracy | Brier | Tokens | Dollars | Mean ms |",
      "|---|---|---|---|---|---|---|---|---|---|",
      ..list.map(notice_scores, fn(s) {
        let #(name, scores) = s
        row([
          name,
          int.to_string(scores.n),
          int.to_string(scores.right),
          int.to_string(scores.wrong),
          int.to_string(scores.unsettled),
          percent(ratio(scores.right, scores.n)),
          names.fixed(scores.brier, 3),
          int.to_string(scores.tokens),
          dollars(name, scores.tokens),
          names.fixed(scores.mean_ms, 1),
        ])
      })
    ]
    |> string.join("\n")
  let notice_questions =
    list.map(notice_scores, fn(s) {
      "- **"
      <> s.0
      <> ":** "
      <> string.join(
        list.map({ s.1 }.by_question, fn(q) { q.0 <> " " <> of(q.1, q.2) }),
        ", ",
      )
    })
    |> string.join("\n")

  let bar = names.accuracy_bar
  let reaching = fn(scored: List(#(String, Int, Int))) {
    case list.filter(scored, fn(s) { ratio(s.1, s.2) >=. bar }) {
      [] -> "No contender reaches " <> percent(bar) <> "."
      found ->
        "Reaching "
        <> percent(bar)
        <> ": "
        <> string.join(list.map(found, fn(s) { "**" <> s.0 <> "**" }), ", ")
        <> "."
    }
  }
  let route_verdict =
    reaching(list.map(route_scores, fn(s) { #(s.0, { s.2 }.right, { s.2 }.n) }))
  let notice_verdict_text =
    reaching(
      list.map(notice_scores, fn(s) { #(s.0, { s.1 }.right, { s.1 }.n) }),
    )

  let count = fn(expect) {
    list.count(golden, fn(g) { g.expect == expect }) |> int.to_string
  }
  string.join(
    [
      "# Eval report: routes and notice questions",
      "Written by `make eval`. The rules are in [`prd/model-evals.md`](prd/model-evals.md); the name match (E1, E4) is in [`eval-report.md`](eval-report.md). Tiers are chosen on E1; these two say whether a contender that clears E1 also does the app's other tasks.",
      "## E2: prime, team or pass",
      int.to_string(list.length(golden))
        <> " business × notice pairs in `vindor-server/priv/eval/golden.jsonl`: "
        <> count("prime")
        <> " prime, "
        <> count("team")
        <> " team, "
        <> count("pass")
        <> " pass.",
      route_table,
      "Rank order counts, within each business, the pairs of notices with different labels that the contender ranks the better label higher. The rules and Jev rank by fit, eligibility and capacity; a model on this computer answers one word, so its rank is the route alone and two notices with the same route tie, which counts as wrong.",
      "### Right answers by label",
      route_labels,
      route_verdict,
      "## E3: what a notice says",
      int.to_string(list.length(labels))
        <> " yes-or-no labels in `vindor-server/priv/eval/notices.jsonl`.",
      notice_table,
      "Right means 70% or more for a yes and 30% or less for a no; unsettled is anything between. Jev answers every question about a notice in one request, so its tokens are shared among that notice's labels. The rules ask no notice questions.",
      "### Right answers by question",
      notice_questions,
      notice_verdict_text,
    ],
    "\n\n",
  )
  <> "\n"
}

fn percent(value: Float) -> String {
  names.fixed(value *. 100.0, 1) <> "%"
}

// --- files --------------------------------------------------------------------

fn route_json(r: RouteReading) -> json.Json {
  json.object([
    #("business", json.string(r.business)),
    #("contract", json.string(r.contract)),
    #("route", json.string(r.route)),
    #("rank", json.float(r.rank)),
    #("tokens", json.int(r.tokens)),
    #("ms", json.int(r.ms)),
  ])
}

fn notice_json(r: NoticeReading) -> json.Json {
  json.object([
    #("contract", json.string(r.contract)),
    #("question", json.string(r.question)),
    #("p", json.float(r.p)),
    #("tokens", json.int(r.tokens)),
    #("ms", json.int(r.ms)),
  ])
}

pub fn read_route_readings(path: String) -> Result(List(RouteReading), String) {
  read_lines(path, {
    use business <- decode.field("business", decode.string)
    use contract <- decode.field("contract", decode.string)
    use route <- decode.field("route", decode.string)
    use rank <- decode.field("rank", decode.float)
    use tokens <- decode.optional_field("tokens", 0, decode.int)
    use ms <- decode.optional_field("ms", 0, decode.int)
    decode.success(RouteReading(
      business:,
      contract:,
      route:,
      rank:,
      tokens:,
      ms:,
    ))
  })
}

pub fn read_notice_readings(
  path: String,
) -> Result(List(NoticeReading), String) {
  read_lines(path, {
    use contract <- decode.field("contract", decode.string)
    use question <- decode.field("question", decode.string)
    use p <- decode.field("p", decode.float)
    use tokens <- decode.optional_field("tokens", 0, decode.int)
    use ms <- decode.optional_field("ms", 0, decode.int)
    decode.success(NoticeReading(contract:, question:, p:, tokens:, ms:))
  })
}

pub fn read_golden(path: String) -> Result(List(Golden), String) {
  read_lines(path, {
    use business <- decode.field("business", decode.string)
    use contract <- decode.field("contract", decode.string)
    use expect <- decode.field("expect", decode.string)
    use why <- decode.optional_field("why", "", decode.string)
    decode.success(Golden(business:, contract:, expect:, why:))
  })
}

pub fn read_notice_golden(path: String) -> Result(List(NoticeGolden), String) {
  read_lines(path, {
    use contract <- decode.field("contract", decode.string)
    use question <- decode.field("question", decode.string)
    use expect <- decode.field("expect", decode.bool)
    use why <- decode.optional_field("why", "", decode.string)
    decode.success(NoticeGolden(contract:, question:, expect:, why:))
  })
}

fn read_lines(
  path: String,
  decoder: decode.Decoder(a),
) -> Result(List(a), String) {
  use text <- result.try(
    simplifile.read(path) |> result.replace_error("cannot read " <> path),
  )
  string.split(text, "\n")
  |> list.filter(fn(line) { string.trim(line) != "" })
  |> list.try_map(fn(line) {
    json.parse(line, decoder)
    |> result.replace_error("bad line in " <> path <> ": " <> line)
  })
}

fn option_list(value: Option(a)) -> List(a) {
  case value {
    Some(a) -> [a]
    None -> []
  }
}
