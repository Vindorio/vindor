//// `make leads`: the lead board. Which open notices could this business
//// reach, and who to contact about each one.
////
//// 1. Vector search shortlists the notices closest to your profile
////    (`matcher.candidates`).
//// 2. Jev answers the matcher's five questions about you and each notice,
////    and seven more about the notice alone (`matcher.notice_questions`):
////    how much labour it needs, whether it is software work, whether it asks
////    for past performance, a clearance or work on site, whether it invites
////    a capability statement, and whether it is going to one named firm.
//// 3. Code does the rest. `reach` adds those answers up with weights written
////    here. `stage_of` reads the notice type. `next_step` says who to
////    contact. Jev is never asked who to contact or whether to bother.
////
//// `make leads` is a dry run: it prints how many requests it would send and
//// what they would cost, and sends nothing. `make leads-go` asks. A run that
//// would cost more than `VINDOR_LEADS_MAX_USD` (0.25 unless set) is refused.
////
//// `VINDOR_LEADS_PROFILE` names a JSON profile to use in place of the saved
//// one, so the board can be made for another firm; its files are named
//// after that firm. Each live run also writes a one-page Markdown version
//// with the best `VINDOR_LEADS_PAGE` (5) leads.
////
//// Two limits to keep in mind when reading the board. A notice's text is
//// stored cut to 2,000 characters, and requirements often sit in attachments
//// this never sees: an answer between 30% and 70% is marked `?` and means
//// the text does not say. And the weights in `reach` suit a software firm,
//// the owner's own case; they are a first guess until a person has judged a
//// board by hand.

import gleam/bool
import gleam/dict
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
import vindor/db.{type Profile}
import vindor/embed/model2vec.{type Model}
import vindor/embed/vectors
import vindor/matching/jev.{type Answer, NoulAnswer}
import vindor/matching/matcher.{type Match}
import vindor/ops/monitor
import vindor_core/clock
import vindor_core/contract.{type Contract}
import wisp

// --- stage: read from the notice type, in code ---------------------------------

/// Where a notice is in its life. Each stage has a different person to
/// contact and a different thing to ask.
pub type Stage {
  /// A sources sought notice or RFI: the agency is asking who could do this.
  Asking
  /// A presolicitation: the agency has said a solicitation is coming.
  Coming
  /// A solicitation is out and offers are due.
  Open
}

pub fn stage_of(kind: String) -> Stage {
  case kind {
    "Sources Sought" -> Asking
    "Presolicitation" -> Coming
    _ -> Open
  }
}

pub fn stage_name(stage: Stage) -> String {
  case stage {
    Asking -> "asking"
    Coming -> "coming"
    Open -> "open"
  }
}

// --- what Jev read in the notice ----------------------------------------------

pub type Reading {
  Reading(
    work_size: Answer,
    software: Float,
    past_performance: Float,
    clearance: Float,
    onsite: Float,
    capability_statement: Float,
    sole_source: Float,
    tokens: Int,
  )
}

/// A reply to `matcher.notice_questions`. Every question must be answered: a
/// reply missing one is not a reading.
pub fn reading_from(reply: jev.Reply) -> Result(Reading, Nil) {
  let noul = fn(id) {
    case dict.get(reply.answers, id) {
      Ok(NoulAnswer(p)) -> Ok(p)
      _ -> Error(Nil)
    }
  }
  use work_size <- result.try(dict.get(reply.answers, "work_size"))
  use software <- result.try(noul("software"))
  use past_performance <- result.try(noul("past_performance"))
  use clearance <- result.try(noul("clearance"))
  use onsite <- result.try(noul("onsite"))
  use capability_statement <- result.try(noul("capability_statement"))
  use sole_source <- result.map(noul("sole_source"))
  Reading(
    work_size:,
    software:,
    past_performance:,
    clearance:,
    onsite:,
    capability_statement:,
    sole_source:,
    tokens: reply.input_tokens,
  )
}

/// How to read a probability: 70% or more is yes, 30% or less is no, and
/// anything between means the text does not settle it.
pub type Settled {
  Yes
  No
  Unsettled
}

pub fn settled(p: Float) -> Settled {
  case p >=. 0.7, p <=. 0.3 {
    True, _ -> Yes
    _, True -> No
    _, _ -> Unsettled
  }
}

// --- reach: our weights, in code ----------------------------------------------

pub const software_weight = 0.3

pub const small_weight = 0.25

pub const past_performance_weight = 0.2

pub const clearance_weight = 0.15

pub const onsite_weight = 0.1

/// The terms of `reach`: a name, its weight, and a value from 0 to 1 where 1
/// is easiest for a small software firm. They add up to `reach`.
pub fn reach_terms(r: Reading) -> List(#(String, Float, Float)) {
  [
    #("Software work", software_weight, r.software),
    #("Small enough", small_weight, 1.0 -. jev.normalized(r.work_size)),
    #(
      "No past performance asked",
      past_performance_weight,
      1.0 -. r.past_performance,
    ),
    #("No clearance", clearance_weight, 1.0 -. r.clearance),
    #("Not tied to a site", onsite_weight, 1.0 -. r.onsite),
  ]
}

/// What `reach` is multiplied by: 0.4 when the notice says the award is going
/// to one named firm without competition, 1 otherwise. Such a notice is not
/// one to bid on; it is a reason to talk to that firm.
pub fn sole_source_factor(r: Reading) -> Float {
  case settled(r.sole_source) {
    Yes -> 0.4
    _ -> 1.0
  }
}

/// 0 to 1: how reachable the notice is for a small software firm.
pub fn reach(r: Reading) -> Float {
  list.fold(reach_terms(r), 0.0, fn(sum, term) { sum +. term.1 *. term.2 })
  *. sole_source_factor(r)
}

/// A lead's place on the board: half the matcher's rank (does the work fit
/// you, may you bid, could you deliver) and half the notice's reach.
pub fn score(rank: Float, reach: Float) -> Float {
  0.5 *. rank +. 0.5 *. reach
}

// --- who to contact -----------------------------------------------------------

pub type Step {
  Step(who: String, ask: String)
}

const officer = "The contracting officer named on the notice"

/// Who to contact and what to ask, from the stage, the matcher's route,
/// whether the notice invites a capability statement and whether it is going
/// to one named firm.
pub fn next_step(
  stage: Stage,
  route: String,
  invites: Settled,
  sole_source: Settled,
  deadline: String,
) -> Step {
  use <- bool.guard(
    sole_source == Yes,
    Step(
      "The firm named in the notice",
      "Offer one slice of the work: the award is going to them without competition.",
    ),
  )
  let by = case string.slice(deadline, 0, 10) {
    "" -> ""
    date -> " by " <> date
  }
  case stage, route, invites {
    Asking, _, Yes -> Step(officer, "Send a capability statement" <> by <> ".")
    Asking, _, _ ->
      Step(
        officer,
        "Ask whether a capability statement is welcome, and send one"
          <> by
          <> ".",
      )
    Coming, _, _ ->
      Step(
        officer,
        "Ask to be added to the interested vendors list, and watch for the solicitation.",
      )
    Open, "prime", _ ->
      Step(
        officer,
        "Questions go only to them, in writing. An offer is due" <> by <> ".",
      )
    Open, _, _ ->
      Step(
        "Likely bidders: past winners at this office (not in the data yet)",
        "Offer one slice of the work.",
      )
  }
}

// --- a lead --------------------------------------------------------------------

pub type Lead {
  Lead(
    match: Match,
    stage: Stage,
    /// Jev's reading of the notice, or why there is none. A failed call is
    /// not an answer, so such a lead has no reach and no score.
    reading: Result(Reading, String),
    /// Whole days from today to the deadline; an error when there is none.
    days_left: Result(Int, Nil),
  )
}

pub fn score_of(lead: Lead) -> Result(Float, Nil) {
  lead.reading
  |> result.map(fn(r) { score(lead.match.rank, reach(r)) })
  |> result.replace_error(Nil)
}

pub fn step_of(lead: Lead) -> Step {
  next_step(
    lead.stage,
    matcher.route_of(lead.match),
    lead.reading
      |> result.map(fn(r) { settled(r.capability_statement) })
      |> result.unwrap(Unsettled),
    lead.reading
      |> result.map(fn(r) { settled(r.sole_source) })
      |> result.unwrap(Unsettled),
    lead.match.contract.deadline,
  )
}

/// Put matches and readings together and order the board: leads with a
/// reading first, best score first, then the rest by the matcher's rank.
pub fn arrange(
  judged: List(#(Match, Result(Reading, String))),
  today: String,
) -> List(Lead) {
  let leads =
    list.map(judged, fn(pair) {
      let #(match, reading) = pair
      Lead(
        match:,
        stage: stage_of(match.contract.kind),
        reading:,
        days_left: clock.days_until(today, match.contract.deadline),
      )
    })
  let #(read, unread) =
    list.partition(leads, fn(lead) { result.is_ok(lead.reading) })
  let by_score = fn(a: Lead, b: Lead) {
    float.compare(
      score_of(b) |> result.unwrap(0.0),
      score_of(a) |> result.unwrap(0.0),
    )
  }
  let by_rank = fn(a: Lead, b: Lead) {
    float.compare(b.match.rank, a.match.rank)
  }
  list.append(list.sort(read, by_score), list.sort(unread, by_rank))
}

// --- the dry run ---------------------------------------------------------------

pub type Plan {
  Plan(
    /// Open notices searched, and how many made the shortlist.
    pool: Int,
    shortlist: Int,
    /// Requests Jev has not answered before, and those it has (free).
    to_ask: Int,
    answered: Int,
    /// Estimated input tokens for the requests still to ask.
    tokens: Int,
    /// For the requests answered before: what this estimate says they cost
    /// and what Jev billed. Their ratio shows how far to trust `tokens`.
    check_estimated: Int,
    check_billed: Int,
  )
}

/// What a run would send, without sending anything: two requests a notice,
/// less the ones already in the cache.
pub fn plan(
  conn: Connection,
  profile: Profile,
  model: Model,
  options: matcher.Options,
) -> Plan {
  let #(shortlist, pool) = matcher.candidates(conn, profile, model, options)
  let requests =
    list.flat_map(shortlist, fn(c) {
      let ids = matcher.partner_ids(c.partners)
      [
        #(matcher.state(profile, c.contract, ids), matcher.questions(ids)),
        #(matcher.notice_state(c.contract), matcher.notice_questions()),
      ]
    })
    |> list.map(fn(r) {
      #(jev.estimate_tokens(r.0, r.1), jev.cached_tokens(conn, r.0, r.1))
    })
  let #(answered, to_ask) =
    list.partition(requests, fn(r) { result.is_ok(r.1) })
  Plan(
    pool:,
    shortlist: list.length(shortlist),
    to_ask: list.length(to_ask),
    answered: list.length(answered),
    tokens: list.fold(to_ask, 0, fn(sum, r) { sum + r.0 }),
    check_estimated: list.fold(answered, 0, fn(sum, r) { sum + r.0 }),
    check_billed: list.fold(answered, 0, fn(sum, r) {
      sum + result.unwrap(r.1, 0)
    }),
  )
}

pub fn usd(tokens: Int) -> Float {
  int.to_float(tokens) /. 1_000_000.0 *. monitor.usd_per_million_tokens
}

pub fn describe_plan(plan: Plan, business: String) -> String {
  "Lead board for "
  <> business
  <> ": the "
  <> int.to_string(plan.shortlist)
  <> " nearest of "
  <> int.to_string(plan.pool)
  <> " open notices.\n"
  <> int.to_string(plan.to_ask)
  <> " requests to send, "
  <> int.to_string(plan.answered)
  <> " answered before (free). About "
  <> int.to_string(plan.tokens)
  <> " input tokens, "
  <> dollars(usd(plan.tokens))
  <> " (an estimate)."
  <> case plan.check_billed {
    0 -> ""
    billed ->
      "\nCheck: for the "
      <> int.to_string(plan.answered)
      <> " answered before, this estimate says "
      <> int.to_string(plan.check_estimated)
      <> " tokens and Jev billed "
      <> int.to_string(billed)
      <> "."
  }
}

// --- the run -------------------------------------------------------------------

/// Judge the shortlist and read each notice. Without a key the matcher falls
/// back to its rules and no notice is read.
pub fn run(
  conn: Connection,
  profile: Profile,
  model: Model,
  options: matcher.Options,
  today: String,
) -> List(Lead) {
  let matches = matcher.run(conn, profile, model, options)
  let judged =
    list.sized_chunk(matches, matcher.parallel)
    |> list.flat_map(fn(chunk) {
      let subject = process.new_subject()
      list.each(chunk, fn(match) {
        process.spawn(fn() {
          process.send(subject, #(match, read(options, match)))
        })
      })
      list.filter_map(chunk, fn(_) { process.receive(subject, 90_000) })
    })
  let leads = arrange(judged, today)
  let read_count = list.count(leads, fn(l) { result.is_ok(l.reading) })
  db.log_event(
    conn,
    kind: "leads",
    ok: True,
    ms: 0,
    cached: False,
    tokens: 0,
    summary: int.to_string(list.length(leads))
      <> " leads for "
      <> profile.name
      <> ": "
      <> int.to_string(read_count)
      <> " notices read by Jev",
    detail: json.object([
      #("business", json.string(profile.name)),
      #("leads", json.int(list.length(leads))),
      #("read", json.int(read_count)),
    ]),
  )
  leads
}

/// Ask the notice questions about one match. Each call opens its own
/// connection, as it runs in its own process.
fn read(options: matcher.Options, match: Match) -> Result(Reading, String) {
  use key <- result.try(option.to_result(
    options.key,
    "TYPESAFE_API_KEY is not set",
  ))
  use conn <- result.try(
    db.open(options.db_path) |> result.map_error(string.inspect),
  )
  let reply = ask_notice(conn, key, match.contract)
  let _ = sqlight.close(conn)
  use reply <- result.try(reply)
  reading_from(reply) |> result.replace_error("Jev skipped a question")
}

/// Ask Jev the notice questions about one notice. The eval uses this too.
pub fn ask_notice(
  conn: Connection,
  key: String,
  contract: Contract,
) -> Result(jev.Reply, String) {
  jev.ask(
    conn,
    key,
    "Notice: " <> string.slice(contract.title, 0, 48),
    matcher.notice_state(contract),
    matcher.notice_questions(),
  )
  |> result.map_error(jev.describe_error)
}

// --- what is printed and saved --------------------------------------------------

const size_names = ["one person, weeks", "small team, months", "larger team"]

fn size_name(answer: Answer) -> String {
  list.drop(size_names, matcher.likeliest(answer))
  |> list.first
  |> result.unwrap("size unknown")
}

fn percent(p: Float) -> String {
  int.to_string(float.round(p *. 100.0))
  <> "%"
  <> case settled(p) {
    Unsettled -> "?"
    _ -> ""
  }
}

fn two(x: Float) -> String {
  float.to_string(float.to_precision(x, 2))
}

pub fn dollars(x: Float) -> String {
  "$" <> float.to_string(float.to_precision(x, 4))
}

fn days(lead: Lead) -> String {
  case lead.days_left {
    Ok(1) -> "1 day left"
    Ok(n) if n >= 0 -> int.to_string(n) <> " days left"
    Ok(_) -> "deadline passed"
    Error(Nil) -> "no deadline"
  }
}

/// The board as text: the best `top` leads, each with its numbers, who to
/// contact and the link.
pub fn describe(leads: List(Lead), top: Int) -> String {
  list.take(leads, top)
  |> list.index_map(fn(lead, i) {
    let c = lead.match.contract
    let step = step_of(lead)
    let head = case score_of(lead) {
      Ok(s) -> two(s)
      Error(Nil) -> "  - "
    }
    let numbers = case lead.reading {
      Ok(r) ->
        "reach "
        <> two(reach(r))
        <> ": software "
        <> percent(r.software)
        <> " · "
        <> size_name(r.work_size)
        <> " · past performance "
        <> percent(r.past_performance)
        <> " · clearance "
        <> percent(r.clearance)
        <> " · on site "
        <> percent(r.onsite)
        <> case settled(r.sole_source) {
          No -> ""
          _ -> " · going to one firm " <> percent(r.sole_source)
        }
      Error(why) -> "notice not read: " <> why
    }
    string.pad_start(int.to_string(i + 1), 3, " ")
    <> ". "
    <> head
    <> "  "
    <> c.kind
    <> " · "
    <> days(lead)
    <> " · "
    <> matcher.route_of(lead.match)
    <> "\n     "
    <> string.slice(c.title, 0, 90)
    <> "\n     rank "
    <> two(lead.match.rank)
    <> " · "
    <> numbers
    <> "\n     → "
    <> step.who
    <> ". "
    <> step.ask
    <> "\n     "
    <> c.link
  })
  |> string.join("\n")
}

pub fn to_json(lead: Lead, position: Int) -> Json {
  let step = step_of(lead)
  json.object([
    #("position", json.int(position)),
    #("score", json.nullable(score_of(lead) |> option.from_result, json.float)),
    #("stage", json.string(stage_name(lead.stage))),
    #(
      "days_left",
      json.nullable(lead.days_left |> option.from_result, json.int),
    ),
    #("route", json.string(matcher.route_of(lead.match))),
    #("rank", json.float(lead.match.rank)),
    #("contract", db.contract_to_json(lead.match.contract)),
    #("reading", case lead.reading {
      Ok(r) ->
        json.object([
          #("reach", json.float(reach(r))),
          #("work_size", json.string(size_name(r.work_size))),
          #("software", json.float(r.software)),
          #("past_performance", json.float(r.past_performance)),
          #("clearance", json.float(r.clearance)),
          #("onsite", json.float(r.onsite)),
          #("capability_statement", json.float(r.capability_statement)),
          #("sole_source", json.float(r.sole_source)),
        ])
      Error(why) -> json.object([#("not_read", json.string(why))])
    }),
    #("who", json.string(step.who)),
    #("ask", json.string(step.ask)),
  ])
}

// --- one page for one firm -------------------------------------------------------

/// A profile read from a JSON file, in place of the saved one, so the board
/// can be made for another firm. Same shape as a saved profile: `name` and
/// `capabilities` are required; `naics`, `certifications`, `states` and
/// `first_contract` are optional.
pub fn profile_from_file(path: String) -> Result(Profile, String) {
  use text <- result.try(
    simplifile.read(path)
    |> result.map_error(fn(e) {
      "Could not read " <> path <> ": " <> simplifile.describe_error(e)
    }),
  )
  json.parse(text, db.partner_decoder())
  |> result.replace_error(
    path <> " is not a profile: it needs at least `name` and `capabilities`",
  )
}

/// A file name made from a business name: lower case, letters and digits,
/// one hyphen between words.
pub fn slug(name: String) -> String {
  string.lowercase(name)
  |> string.to_graphemes
  |> list.map(fn(g) {
    case string.contains("abcdefghijklmnopqrstuvwxyz0123456789", g) {
      True -> g
      False -> " "
    }
  })
  |> string.concat
  |> string.split(" ")
  |> list.filter(fn(word) { word != "" })
  |> string.join("-")
}

/// What the notice says that stands in a small firm's way, and what it
/// leaves unclear. Only a settled yes is a blocker; an answer between 30%
/// and 70% is something to check, never a blocker.
pub fn blockers(r: Reading) -> #(List(String), List(String)) {
  let facts = [
    #(r.past_performance, "it asks for past performance on similar contracts"),
    #(r.clearance, "it requires a security clearance"),
    #(r.onsite, "the work is tied to a named site"),
    #(r.sole_source, "it says the award is going to one named firm"),
  ]
  let said = fn(want: Settled) {
    list.filter(facts, fn(fact) { settled(fact.0) == want })
    |> list.map(fn(fact) { fact.1 })
  }
  #(said(Yes), said(Unsettled))
}

/// The leads worth a page: read by Jev, not a pass, deadline not passed.
/// They keep the board's order.
pub fn page_leads(leads: List(Lead)) -> List(Lead) {
  list.filter(leads, fn(lead) {
    result.is_ok(lead.reading)
    && matcher.route_of(lead.match) != "pass"
    && case lead.days_left {
      Ok(n) -> n >= 0
      Error(Nil) -> True
    }
  })
}

/// One page of Markdown for one firm: the best `top` leads, each with why
/// it is there, what is in the way, who to contact and the link. It says
/// how it was made, and promises nothing.
pub fn one_page(
  business: String,
  leads: List(Lead),
  top: Int,
  today: String,
) -> String {
  let chosen = list.take(page_leads(leads), top)
  let entries =
    list.index_map(chosen, fn(lead, i) {
      let c = lead.match.contract
      let step = step_of(lead)
      let fit =
        list.drop(matcher.fit_levels, jev.level(lead.match.fit))
        |> list.first
        |> result.unwrap("Fit unknown.")
      let #(size, in_the_way, to_check) = case lead.reading {
        Ok(r) -> {
          let #(yes, unclear) = blockers(r)
          #(size_name(r.work_size), yes, unclear)
        }
        Error(_) -> #("size unknown", [], [])
      }
      let due = case string.slice(c.deadline, 0, 10) {
        "" -> "no deadline given"
        date -> "due " <> date <> " (" <> days(lead) <> ")"
      }
      let sentence = fn(parts: List(String), none: String) {
        case parts {
          [] -> none
          _ -> string.capitalise(string.join(parts, "; ")) <> "."
        }
      }
      [
        "## " <> int.to_string(i + 1) <> ". " <> c.title,
        "",
        c.agency <> " · " <> c.kind <> " · " <> due,
        "",
        "- **Why it is here:** " <> fit <> " Work size: " <> size <> ".",
        "- **In the way:** "
          <> sentence(in_the_way, "Nothing the notice text states."),
        ..list.append(
          case to_check {
            [] -> []
            _ -> [
              "- **Unclear, check the notice:** whether "
              <> string.join(to_check, "; whether ")
              <> ".",
            ]
          },
          [
            "- **Who to contact:** " <> step.who <> ". " <> step.ask,
            "- " <> c.link,
          ],
        )
      ]
      |> string.join("\n")
    })
  let head = case chosen {
    [] -> "No open notice passed the checks this time."
    _ ->
      int.to_string(list.length(chosen)) <> " open federal notices, best first."
  }
  [
    "# Open notices for " <> business,
    "",
    today <> " · " <> head,
    "",
    string.join(entries, "\n\n"),
    "",
    "---",
    "",
    "**How this was made.** "
      <> int.to_string(list.length(leads))
      <> " open SAM.gov notices closest to what "
      <> business
      <> " does were read by a model (Jev), which answered twelve questions about each: five about the fit with the business and seven about the notice. Code ranked the answers. The model read the notice text only, cut to its first 2,000 characters; it did not read attachments. These are a model's readings, not advice and not a forecast of who wins. Read each notice before acting on it.",
    "",
  ]
  |> string.join("\n")
}

// --- the command ----------------------------------------------------------------

pub fn main() -> Nil {
  let env = fn(name, default) {
    config.get(name) |> result.map(string.trim) |> result.unwrap(default)
  }
  let db_path = env("VINDOR_DB", "vindor.db")
  let limit = env("VINDOR_LEADS_POOL", "400") |> int.parse |> result.unwrap(400)
  let top = env("VINDOR_LEADS_TOP", "20") |> int.parse |> result.unwrap(20)
  let max_usd =
    env("VINDOR_LEADS_MAX_USD", "0.25") |> float.parse |> result.unwrap(0.25)
  let go = env("VINDOR_LEADS_GO", "") == "1"
  let out = env("VINDOR_LEADS_OUT", "../data")
  let page_size = env("VINDOR_LEADS_PAGE", "5") |> int.parse |> result.unwrap(5)

  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(conn)
  let key = jev.env_key()
  let options =
    matcher.Options(db_path:, key:, limit:, only: None, today: clock.today())

  // Whose board: the saved profile, or another firm's from a JSON file. A
  // board for another firm is saved under that firm's name.
  let from_file = env("VINDOR_LEADS_PROFILE", "")
  let chosen = case from_file {
    "" ->
      db.profile(conn)
      |> result.replace_error(
        "No profile is saved yet. Run `make`, save your business on the page, then run this again",
      )
      |> result.map(fn(profile) { #(profile, "leads") })
    path ->
      profile_from_file(path)
      |> result.map(fn(profile) { #(profile, "leads-" <> slug(profile.name)) })
  }
  case chosen {
    Error(why) -> io.println(why <> ". Nothing was asked.")
    Ok(#(profile, file)) -> {
      let planned = plan(conn, profile, model, options)
      io.println(describe_plan(planned, profile.name))
      case go, key, usd(planned.tokens) >. max_usd {
        False, _, _ ->
          io.println(
            "Dry run: nothing was sent. `make leads-go` asks Jev and prints the board.",
          )
        True, None, _ ->
          io.println(
            "TYPESAFE_API_KEY is not set, so there is no model to ask. Nothing was asked.",
          )
        True, Some(_), True ->
          io.println(
            "That is more than the limit of "
            <> dollars(max_usd)
            <> " (VINDOR_LEADS_MAX_USD). Nothing was asked. Lower VINDOR_LEADS_POOL or raise the limit.",
          )
        True, Some(_), False -> {
          let before =
            db.scalar(conn, "select coalesce(max(id), 0) from events", [])
          let leads = run(conn, profile, model, options, clock.today())
          let spent =
            db.scalar(
              conn,
              "select coalesce(sum(tokens), 0) from events
               where kind = 'jev' and ok = 1 and cached = 0 and id > ?",
              [sqlight.int(before)],
            )
          io.println("")
          io.println(describe(leads, top))
          io.println("")
          let lines =
            list.index_map(leads, fn(lead, i) {
              json.to_string(to_json(lead, i + 1))
            })
            |> string.join("\n")
          let path = out <> "/" <> file <> ".jsonl"
          let page_path = out <> "/" <> file <> ".md"
          let page = one_page(profile.name, leads, page_size, clock.today())
          let saved = case
            simplifile.create_directory_all(out)
            |> result.try(fn(_) {
              simplifile.write(to: path, contents: lines <> "\n")
            })
            |> result.try(fn(_) {
              simplifile.write(to: page_path, contents: page)
            })
          {
            Ok(Nil) ->
              "All "
              <> int.to_string(list.length(leads))
              <> " leads are in "
              <> path
              <> ". The one-page version is "
              <> page_path
              <> "."
            Error(e) ->
              "Could not write to "
              <> out
              <> ": "
              <> simplifile.describe_error(e)
          }
          io.println(
            saved
            <> " Jev was billed "
            <> int.to_string(spent)
            <> " input tokens, "
            <> dollars(usd(spent))
            <> ".",
          )
        }
      }
    }
  }
}
