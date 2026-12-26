//// Matches: which contracts are worth your time, and how to go after each one.
////
//// 1. Vector search narrows ~150 contracts to the closest few to your profile.
//// 2. For each, vector search picks the partners closest to that contract.
//// 3. Jev reads your profile, the notice and those partners, and answers five
////    typed questions: how well the work fits, whether you can bid under the
////    set-aside, whether you could deliver it alone, prime / team / pass, and
////    which partner fills the gap.
//// 4. The ranking is ours, in `rank`: weights in code, not in the model.
////
//// Without `TYPESAFE_API_KEY` the same questions are answered by simple rules,
//// marked `rules`, so the screen still works.

import gleam/dict
import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import sqlight.{type Connection}
import vindor/db.{type Partner, type Profile}
import vindor/embed/model2vec.{type Model}
import vindor/embed/vectors
import vindor/matching/jev.{type Answer, ChoiceAnswer, NoulAnswer, ScoreAnswer}
import vindor_core/contract.{type Contract}

pub type Source {
  FromJev(model: String)
  FromRules(why: String)
}

pub type Match {
  Match(
    contract: Contract,
    similarity: Float,
    source: Source,
    fit: Answer,
    capacity: Answer,
    eligible: Float,
    route: Answer,
    partner: Option(#(Partner, Float)),
    rank: Float,
    /// What the simple rules would do with the same contract: the yardstick
    /// Jev's `route` is shown against.
    rules_route: String,
    /// What vector search added for a matching NAICS code, where this
    /// contract came in that search (1 = closest) and out of how many.
    boost: Float,
    position: Int,
    pool: Int,
    /// The partners Jev chose between (`p1`…), and its whole answer.
    candidates: List(#(String, Partner)),
    partner_answer: Option(Answer),
    /// Input tokens Jev read for this card.
    tokens: Int,
  )
}

pub const fit_levels = [
  "The notice buys work the business does not do at all.",
  "The business does related work, but the core of the notice is outside what it describes.",
  "The business does most of the work in the notice; one major piece is outside what it describes.",
  "The notice buys exactly the kind of work the business describes.",
]

pub const capacity_levels = [
  "The size, location or past performance the notice needs is far beyond the business.",
  "The business could deliver it only with help on a major part, or with past performance it lacks.",
  "The business could deliver all of it on its own.",
]

pub const route_options = [
  #(
    "prime",
    "Bid alone as prime: the work fits, the business may bid under the set-aside, and it can deliver the work itself.",
  ),
  #(
    "team",
    "Bid with a partner: the business fits part of the work, or needs a partner's certification, capacity, location or past performance.",
  ),
  #("pass", "Pass: the work is outside what the business does."),
]

pub const eligible_question = "The business may bid as prime under the notice's set-aside. An empty `set_aside` means anyone may bid. Otherwise it needs the matching entry in `certifications`: SBA or SBP = any small business (small); WOSB or WOSBSS = wosb or edwosb; EDWOSB or EDWOSBSS = edwosb; SDVOSBC or SDVOSBS = sdvosb; VSA or VSS = vosb or sdvosb; 8A or 8AN = 8a; HZC or HZS = hubzone."

const fit_question = "How well does the work the notice buys match what the business says it does (`business.capabilities` and `business.naics`)?"

const capacity_question = "Could the business deliver everything the notice asks for on its own, given its size, location (`business.states` vs `notice.place_of_performance`) and whether this would be its first federal contract?"

const route_question = "What should the business do about this notice?"

const partner_question = "Which listed partner best fills what the business is missing for this notice: work it doesn't do, a certification the set-aside needs, capacity, location or past performance?"

// --- questions about the notice alone (`vindor/matching/leads`) ----------------
//
// These ask what the notice says, whoever reads it. The business is not in
// their state, so one answer serves every profile and is cached once.

pub const work_size_question = "How much labour does the work described in `notice` need?"

pub const work_size_levels = [
  "One person could finish the work in a few weeks.",
  "A team of two to five people would work on it for some months.",
  "It needs a larger team, or more than a year of work.",
]

pub const software_question = "The main thing `notice` buys is people writing or maintaining software. Buying software licences, hardware or help desk staff does not count."

pub const past_performance_question = "`notice` asks offerors to show past performance on similar contracts."

pub const clearance_question = "`notice` requires the firm or its staff to hold a security clearance."

pub const onsite_question = "`notice` requires the work to be done in person at a government site or another named location."

pub const capability_statement_question = "`notice` asks interested firms to send a capability statement or a description of their capabilities."

pub const sole_source_question = "`notice` says the award will go to one named firm without competition."

/// The seven questions asked of a notice on its own.
pub fn notice_questions() -> List(#(String, jev.Question)) {
  [
    #("work_size", jev.Score(work_size_question, work_size_levels)),
    #("software", jev.Noul(software_question)),
    #("past_performance", jev.Noul(past_performance_question)),
    #("clearance", jev.Noul(clearance_question)),
    #("onsite", jev.Noul(onsite_question)),
    #("capability_statement", jev.Noul(capability_statement_question)),
    #("sole_source", jev.Noul(sole_source_question)),
  ]
}

/// What those questions are asked about: the notice's own words. Type,
/// deadline, set-aside and NAICS are read in code, so they are left out.
pub fn notice_state(contract: Contract) -> Json {
  json.object([
    #(
      "notice",
      json.object([
        #("title", json.string(contract.title)),
        #("agency", json.string(contract.agency)),
        #("description", json.string(contract.description)),
      ]),
    ),
  ])
}

pub type Options {
  Options(
    db_path: String,
    key: Option(String),
    limit: Int,
    /// Look only at these contracts (the alert passes the new ones). `None`
    /// means every open contract.
    only: Option(List(String)),
    /// Today's date (YYYY-MM-DD): a notice past its deadline is not a
    /// candidate.
    today: String,
  )
}

/// A contract that made the shortlist, with what vector search found.
pub type Candidate {
  Candidate(
    contract: Contract,
    similarity: Float,
    /// What a matching NAICS code added to the similarity.
    boost: Float,
    /// The partners closest to this contract.
    partners: List(Partner),
  )
}

/// How many contracts are judged at once. Jev allows 80 requests a second;
/// this stays well under it however long the shortlist is.
pub const parallel = 24

/// The shortlist: the `options.limit` open contracts closest to `profile`,
/// closest first, and how many were searched. Nothing is asked of Jev here.
pub fn candidates(
  conn: Connection,
  profile: Profile,
  model: Model,
  options: Options,
) -> #(List(Candidate), Int) {
  let partners =
    db.partners(conn)
    |> list.filter(fn(p) { p.did != profile.did && p.name != profile.name })
  let profile_vector = vectors.encode_or_zero(model, db.partner_text(profile))
  let partner_vectors = db.vectors_of(conn, "partner")

  // Rank every open contract by similarity without loading its text: an
  // id and a NAICS code each, and the vectors as SQLite stores them.
  let index = case options.only {
    None -> db.contract_index(conn, options.today)
    Some(ids) -> {
      let wanted = set.from_list(ids)
      db.contract_index(conn, options.today)
      |> list.filter(fn(row) { set.contains(wanted, row.0) })
    }
  }
  let pool = list.length(index)
  let naics_of = dict.from_list(index)
  let blobs = db.contract_blobs(conn, options.today)
  let closest =
    vectors.scores(profile_vector, blobs)
    |> list.filter_map(fn(hit) {
      dict.get(naics_of, hit.0)
      |> result.map(fn(naics) {
        #(hit.0, hit.1, hit.1 +. naics_boost(profile, naics))
      })
    })
    |> list.sort(fn(a, b) { float.compare(b.2, a.2) })
    |> list.take(options.limit)

  // Only now load the few that made it.
  let chosen =
    db.contracts_by_ids(conn, list.map(closest, fn(hit) { hit.0 }))
    |> list.map(fn(c) { #(c.id, c) })
    |> dict.from_list
  let blob_of = dict.from_list(blobs)
  let found =
    list.filter_map(closest, fn(hit) {
      use contract <- result.try(dict.get(chosen, hit.0))
      use blob <- result.map(dict.get(blob_of, hit.0))
      Candidate(
        contract:,
        similarity: hit.1,
        boost: hit.2 -. hit.1,
        partners: nearest_partners(
          vectors.from_blob(blob),
          partner_vectors,
          partners,
        ),
      )
    })
  #(found, pool)
}

/// Rank contracts for `profile`. Calls to Jev run in parallel, one per
/// contract, `parallel` at a time.
pub fn run(
  conn: Connection,
  profile: Profile,
  model: Model,
  options: Options,
) -> List(Match) {
  let started = timestamp.system_time()
  let #(chosen, pool) = candidates(conn, profile, model, options)
  let found =
    list.index_map(chosen, fn(candidate, i) { #(i, candidate) })
    |> list.sized_chunk(parallel)
    |> list.flat_map(fn(chunk) {
      let subject = process.new_subject()
      list.each(chunk, fn(pair) {
        let #(i, c) = pair
        process.spawn(fn() {
          let match =
            decide(options, profile, c.contract, c.similarity, c.partners)
          process.send(subject, #(
            i,
            Match(..match, boost: c.boost, position: i + 1, pool:),
          ))
        })
      })
      list.filter_map(chunk, fn(_) { process.receive(subject, 90_000) })
    })
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
    |> list.map(fn(pair) { pair.1 })
    |> list.sort(fn(a, b) { float.compare(b.rank, a.rank) })
  let ms =
    timestamp.difference(started, timestamp.system_time())
    |> duration.to_milliseconds
  log_run(conn, profile, found, ms)
  found
}

/// What the log calls this business. The Monitor page shows the log to
/// everyone, so only the owner's business is named: a profile someone else
/// sent is matched and forgotten, and the log keeps no trace of who it was.
pub fn in_the_log(profile: Profile) -> String {
  case profile.did == db.local_did {
    True -> profile.name
    False -> "a sent profile"
  }
}

/// One `matches` event per run: who decided, what was decided, and how
/// often Jev and the rules chose the same route.
fn log_run(
  conn: Connection,
  profile: Profile,
  found: List(Match),
  ms: Int,
) -> Nil {
  let routes = list.map(found, route_of)
  let how_many = fn(route) { list.count(routes, fn(r) { r == route }) }
  let by_jev =
    list.filter(found, fn(m) {
      case m.source {
        FromJev(_) -> True
        FromRules(_) -> False
      }
    })
  let agree = list.count(by_jev, fn(m) { route_of(m) == m.rules_route })
  let total = list.length(found)
  let jev_count = list.length(by_jev)
  let whose = in_the_log(profile)
  db.log_event(
    conn,
    kind: "matches",
    ok: True,
    ms:,
    cached: False,
    tokens: 0,
    summary: int.to_string(total)
      <> " contracts for "
      <> whose
      <> ": "
      <> int.to_string(jev_count)
      <> " by Jev, "
      <> int.to_string(total - jev_count)
      <> " by rules · "
      <> int.to_string(how_many("prime"))
      <> " prime, "
      <> int.to_string(how_many("team"))
      <> " team, "
      <> int.to_string(how_many("pass"))
      <> " pass",
    detail: json.object([
      #("business", json.string(whose)),
      #("contracts", json.int(total)),
      #("by_jev", json.int(jev_count)),
      #("by_rules", json.int(total - jev_count)),
      #("agree", json.int(agree)),
      #("prime", json.int(how_many("prime"))),
      #("team", json.int(how_many("team"))),
      #("pass", json.int(how_many("pass"))),
    ]),
  )
}

/// Decide one profile × contract pair, the same way `run` does for each of
/// its candidates. The eval uses this.
pub fn judge(
  conn: Connection,
  profile: Profile,
  contract: Contract,
  model: Model,
  options: Options,
) -> Match {
  let #(similarity, near) = neighbours(conn, profile, contract, model)
  Match(
    ..decide(options, profile, contract, similarity, near),
    boost: naics_boost(profile, contract.naics),
  )
}

/// What `judge` sends Jev for one pair: the state and the questions. The
/// eval prices a run with it before asking.
pub fn jev_request(
  conn: Connection,
  profile: Profile,
  contract: Contract,
  model: Model,
) -> #(Json, List(#(String, jev.Question))) {
  let ids = partner_ids(neighbours(conn, profile, contract, model).1)
  #(state(profile, contract, ids), questions(ids))
}

/// How close the business is to the contract, and the partners closest to it.
fn neighbours(
  conn: Connection,
  profile: Profile,
  contract: Contract,
  model: Model,
) -> #(Float, List(Partner)) {
  let partners =
    db.partners(conn)
    |> list.filter(fn(p) { p.did != profile.did && p.name != profile.name })
  let vector = vectors.encode_or_zero(model, db.contract_text(contract))
  let similarity =
    vectors.cosine(
      vectors.encode_or_zero(model, db.partner_text(profile)),
      vector,
    )
  #(
    similarity,
    nearest_partners(vector, db.vectors_of(conn, "partner"), partners),
  )
}

/// The 4 partners whose profiles are closest to a contract.
fn nearest_partners(
  contract_vector: List(Float),
  partner_vectors: List(#(String, List(Float))),
  partners: List(Partner),
) -> List(Partner) {
  vectors.nearest(
    contract_vector,
    list.filter(partner_vectors, fn(p) {
      list.any(partners, fn(x) { x.did == p.0 })
    }),
    4,
  )
  |> list.filter_map(fn(hit) { list.find(partners, fn(p) { p.did == hit.0 }) })
}

fn naics_boost(profile: Profile, naics: String) -> Float {
  case
    list.contains(profile.naics, naics),
    list.any(profile.naics, fn(n) {
      string.slice(n, 0, 4) == string.slice(naics, 0, 4)
    })
  {
    True, _ -> 0.15
    False, True -> 0.08
    False, False -> 0.0
  }
}

fn decide(
  options: Options,
  profile: Profile,
  contract: Contract,
  similarity: Float,
  partners: List(Partner),
) -> Match {
  let ids = partner_ids(partners)
  let rules = fn(why) { by_rules(profile, contract, similarity, partners, why) }
  case options.key {
    None -> rules("Jev is off")
    Some(key) -> {
      let asked = {
        use conn <- result.try(
          db.open(options.db_path)
          |> result.map_error(fn(e) { jev.Unreachable(string.inspect(e)) }),
        )
        let reply =
          jev.ask(
            conn,
            key,
            in_the_log(profile) <> " × " <> string.slice(contract.title, 0, 48),
            state(profile, contract, ids),
            questions(ids),
          )
        let _ = sqlight.close(conn)
        reply
      }
      case asked {
        Ok(reply) ->
          from_reply(reply, contract, similarity, ids)
          |> result.map(fn(match) {
            Match(..match, rules_route: route_of(rules("")))
          })
          |> result.lazy_unwrap(fn() { rules("Jev skipped a question") })
        Error(e) -> rules(jev.describe_error(e))
      }
    }
  }
}

/// The ids Jev chooses between in the `partner` question: `p1`, `p2`…
pub fn partner_ids(partners: List(Partner)) -> List(#(String, Partner)) {
  list.index_map(partners, fn(p, i) { #("p" <> int.to_string(i + 1), p) })
}

pub fn route_of(match: Match) -> String {
  case match.route {
    ChoiceAnswer(choice:, ..) -> choice
    _ -> "pass"
  }
}

pub fn questions(
  ids: List(#(String, Partner)),
) -> List(#(String, jev.Question)) {
  let partner_options =
    list.map(ids, fn(pair) {
      let #(id, p) = pair
      #(
        id,
        p.name
          <> ": "
          <> p.capabilities
          <> " Certifications: "
          <> string.join(p.certifications, ", ")
          <> ". States: "
          <> string.join(p.states, ", ")
          <> ".",
      )
    })
    |> list.append([#("none", "No listed partner helps with this notice.")])
  // With nobody to choose from there is no question to pay for.
  let partner = case ids {
    [] -> []
    _ -> [#("partner", jev.Choice(partner_question, partner_options))]
  }
  [
    #("fit", jev.Score(fit_question, fit_levels)),
    #("eligible", jev.Noul(eligible_question)),
    #("capacity", jev.Score(capacity_question, capacity_levels)),
    #("route", jev.Choice(route_question, route_options)),
    ..partner
  ]
}

pub fn state(
  profile: Profile,
  contract: Contract,
  ids: List(#(String, Partner)),
) -> Json {
  json.object([
    #(
      "business",
      json.object([
        #("name", json.string(profile.name)),
        #("capabilities", json.string(profile.capabilities)),
        #("naics", json.array(profile.naics, json.string)),
        #("certifications", json.array(profile.certifications, json.string)),
        #("states", json.array(profile.states, json.string)),
        #("first_federal_contract", json.bool(profile.first_contract)),
      ]),
    ),
    #(
      "notice",
      json.object([
        #("title", json.string(contract.title)),
        #("agency", json.string(contract.agency)),
        #("type", json.string(contract.kind)),
        #("naics", json.string(contract.naics)),
        #("set_aside", json.string(contract.set_aside)),
        #("set_aside_label", json.string(contract.set_aside_label)),
        #("place_of_performance", json.string(contract.state)),
        #("deadline", json.string(contract.deadline)),
        #(
          "description",
          json.string(string.slice(contract.description, 0, 1500)),
        ),
      ]),
    ),
    #(
      "partners",
      json.array(ids, fn(pair) {
        let #(id, p) = pair
        json.object([
          #("id", json.string(id)),
          #("name", json.string(p.name)),
          #("capabilities", json.string(p.capabilities)),
          #("naics", json.array(p.naics, json.string)),
          #("certifications", json.array(p.certifications, json.string)),
          #("states", json.array(p.states, json.string)),
        ])
      }),
    ),
  ])
}

fn from_reply(
  reply: jev.Reply,
  contract: Contract,
  similarity: Float,
  ids: List(#(String, Partner)),
) -> Result(Match, Nil) {
  use fit <- result.try(dict.get(reply.answers, "fit"))
  use capacity <- result.try(dict.get(reply.answers, "capacity"))
  use eligible <- result.try(dict.get(reply.answers, "eligible"))
  use route <- result.try(dict.get(reply.answers, "route"))
  let partner = case dict.get(reply.answers, "partner") {
    Ok(ChoiceAnswer(choice:, probabilities:, ..)) ->
      list.key_find(ids, choice)
      |> result.map(fn(p) {
        #(p, dict.get(probabilities, choice) |> result.unwrap(0.0))
      })
      |> option.from_result
    _ -> None
  }
  let eligible = jev.normalized(eligible)
  Ok(Match(
    contract:,
    similarity:,
    source: FromJev(reply.model),
    fit:,
    capacity:,
    eligible:,
    route:,
    partner:,
    rank: rank(fit, capacity, eligible, route),
    rules_route: "",
    boost: 0.0,
    position: 0,
    pool: 0,
    candidates: ids,
    partner_answer: dict.get(reply.answers, "partner") |> option.from_result,
    tokens: reply.input_tokens,
  ))
}

/// Our weights: fit counts most, then whether you may bid at all, then
/// whether you could do it alone. A "pass" sinks to the bottom.
pub fn rank(
  fit: Answer,
  capacity: Answer,
  eligible: Float,
  route: Answer,
) -> Float {
  let base =
    fit_weight
    *. jev.normalized(fit)
    +. eligible_weight
    *. eligible
    +. capacity_weight
    *. jev.normalized(capacity)
  base *. pass_factor(route)
}

pub const fit_weight = 0.5

pub const eligible_weight = 0.3

pub const capacity_weight = 0.2

/// What a rank is multiplied by: 0.4 for a pass, 1 otherwise.
pub fn pass_factor(route: Answer) -> Float {
  case route {
    ChoiceAnswer(choice: "pass", ..) -> 0.4
    _ -> 1.0
  }
}

// --- the stand-in -------------------------------------------------------------

fn by_rules(
  profile: Profile,
  contract: Contract,
  similarity: Float,
  partners: List(Partner),
  why: String,
) -> Match {
  let fit_score = case
    list.contains(profile.naics, contract.naics),
    naics_boost(profile, contract.naics) >. 0.0
  {
    True, _ -> float.min(3.0, 2.0 +. similarity)
    False, True -> 1.4 +. similarity
    False, False -> float.min(3.0, float.max(0.0, similarity *. 4.0 -. 0.8))
  }
  let eligible = case may_bid(contract.set_aside, profile.certifications) {
    True -> 1.0
    False -> 0.0
  }
  let capacity_score = case profile.first_contract {
    True -> 1.0
    False -> 1.7
  }
  let choice = case fit_score >=. 2.0, eligible >. 0.5, capacity_score >=. 1.5 {
    True, True, True -> "prime"
    _, _, _ if fit_score >=. 1.0 -> "team"
    _, _, _ -> "pass"
  }
  let partner =
    list.find(partners, fn(p) {
      may_bid(contract.set_aside, p.certifications)
      && { list.contains(p.naics, contract.naics) || eligible <. 0.5 }
    })
    |> result.map(fn(p) { #(p, 0.0) })
    |> option.from_result
  let fit = ScoreAnswer(fit_score, 3, 0.0, dict.new())
  let capacity = ScoreAnswer(capacity_score, 2, 0.0, dict.new())
  let route = ChoiceAnswer(choice, 0.0, dict.new())
  Match(
    contract:,
    similarity:,
    source: FromRules(why),
    fit:,
    capacity:,
    eligible:,
    route:,
    partner: case choice {
      "team" -> partner
      _ -> None
    },
    rank: rank(fit, capacity, eligible, route),
    rules_route: choice,
    boost: 0.0,
    position: 0,
    pool: 0,
    candidates: [],
    partner_answer: None,
    tokens: 0,
  )
}

/// May a business with these certifications bid under this set-aside code?
pub fn may_bid(code: String, certifications: List(String)) -> Bool {
  let has = fn(c) { list.contains(certifications, c) }
  case string.uppercase(code) {
    "" | "NONE" -> True
    "SBA" | "SBP" -> has("small")
    "WOSB" | "WOSBSS" -> has("wosb") || has("edwosb")
    "EDWOSB" | "EDWOSBSS" -> has("edwosb")
    "SDVOSBC" | "SDVOSBS" -> has("sdvosb")
    "VSA" | "VSS" -> has("vosb") || has("sdvosb")
    "8A" | "8AN" -> has("8a")
    "HZC" | "HZS" -> has("hubzone")
    _ -> has("small")
  }
}

// --- JSON -------------------------------------------------------------------

pub fn to_json(m: Match) -> Json {
  json.object([
    #("contract", db.contract_to_json(m.contract)),
    #("similarity", json.float(m.similarity)),
    #("rank", json.float(m.rank)),
    #("rules_route", json.string(m.rules_route)),
    #("source", case m.source {
      FromJev(model) ->
        json.object([
          #("kind", json.string("jev")),
          #("detail", json.string(model)),
        ])
      FromRules(why) ->
        json.object([
          #("kind", json.string("rules")),
          #("detail", json.string(why)),
        ])
    }),
    #("fit", score_json(m.fit, fit_levels)),
    #("capacity", score_json(m.capacity, capacity_levels)),
    #("eligible", json.float(m.eligible)),
    #("route", case m.route {
      ChoiceAnswer(choice:, confidence:, probabilities:) ->
        json.object([
          #("choice", json.string(choice)),
          #("confidence", json.float(confidence)),
          #("probabilities", json.dict(probabilities, fn(k) { k }, json.float)),
        ])
      _ -> json.null()
    }),
    #("evidence", evidence_json(m)),
    #("partner", case m.partner {
      Some(#(p, probability)) ->
        json.object([
          #("did", json.string(p.did)),
          #("name", json.string(p.name)),
          #("capabilities", json.string(p.capabilities)),
          #("certifications", json.array(p.certifications, json.string)),
          #("probability", json.float(probability)),
        ])
      None -> json.null()
    }),
  ])
}

fn score_json(answer: Answer, levels: List(String)) -> Json {
  case answer {
    ScoreAnswer(score:, top:, confidence:, ..) ->
      json.object([
        #("score", json.float(score)),
        #("top", json.int(top)),
        #("confidence", json.float(confidence)),
        #(
          "label",
          json.string(
            list.drop(levels, likeliest(answer))
            |> list.first
            |> result.unwrap(""),
          ),
        ),
      ])
    NoulAnswer(p) -> json.float(p)
    ChoiceAnswer(..) -> json.null()
  }
}

// --- the numbers behind a card -------------------------------------------------

/// Everything Jev returned for a card, question by question, with the rank
/// arithmetic and what vector search found. The page shows it as is.
fn evidence_json(m: Match) -> Json {
  let questions = case m.source {
    FromRules(_) -> []
    FromJev(_) -> [
      choice_json("route", "What to do", m.route, [
        #("prime", "Bid as prime"),
        #("team", "Team up"),
        #("pass", "Pass"),
      ]),
      levels_json("fit", "Fit", m.fit, fit_levels),
      json.object([
        #("id", json.string("eligible")),
        #("title", json.string("May bid as prime")),
        #("kind", json.string("noul")),
        #("confidence", json.null()),
        #("score", json.null()),
        #(
          "rows",
          json.preprocessed_array([
            row_json("yes", "Yes", "", m.eligible, m.eligible >=. 0.5),
            row_json("no", "No", "", 1.0 -. m.eligible, m.eligible <. 0.5),
          ]),
        ),
      ]),
      levels_json("capacity", "Can deliver alone", m.capacity, capacity_levels),
      ..case m.partner_answer {
        Some(answer) -> [
          choice_json(
            "partner",
            "Which partner",
            answer,
            list.map(m.candidates, fn(c) { #(c.0, { c.1 }.name) })
              |> list.append([#("none", "No partner needed")]),
          ),
        ]
        None -> []
      }
    ]
  }
  let term = fn(name: String, weight: Float, value: Float) {
    json.object([
      #("name", json.string(name)),
      #("weight", json.float(weight)),
      #("value", json.float(value)),
      #("points", json.float(weight *. value)),
    ])
  }
  let factor = pass_factor(m.route)
  json.object([
    #("questions", json.preprocessed_array(questions)),
    #(
      "terms",
      json.preprocessed_array([
        term("Fit", fit_weight, jev.normalized(m.fit)),
        term("May bid as prime", eligible_weight, m.eligible),
        term("Can deliver alone", capacity_weight, jev.normalized(m.capacity)),
      ]),
    ),
    #("pass_factor", json.float(factor)),
    #("boost", json.float(m.boost)),
    #("position", json.int(m.position)),
    #("pool", json.int(m.pool)),
    #("tokens", json.int(m.tokens)),
  ])
}

/// The rubric level Jev thinks most likely. A score is the average level,
/// and rounding it can land on a level Jev gave little weight (half "1" and
/// a third "3" averages to "2"), so read the probabilities when there are
/// any. The rules give none: then it is the score, rounded.
pub fn likeliest(answer: Answer) -> Int {
  case answer {
    ScoreAnswer(probabilities:, ..) ->
      dict.to_list(probabilities)
      |> list.filter_map(fn(pair) {
        int.parse(pair.0) |> result.map(fn(level) { #(level, pair.1) })
      })
      |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
      |> list.fold(Error(Nil), fn(best, pair) {
        case best {
          Ok(#(_, p)) if p >=. pair.1 -> best
          _ -> Ok(pair)
        }
      })
      |> result.map(fn(pair) { pair.0 })
      |> result.unwrap(jev.level(answer))
    _ -> 0
  }
}

fn row_json(
  key: String,
  label: String,
  text: String,
  p: Float,
  chosen: Bool,
) -> Json {
  json.object([
    #("key", json.string(key)),
    #("label", json.string(label)),
    #("text", json.string(text)),
    #("probability", json.float(p)),
    #("chosen", json.bool(chosen)),
  ])
}

/// A choice question: one row per option, in the order asked.
fn choice_json(
  id: String,
  title: String,
  answer: Answer,
  options: List(#(String, String)),
) -> Json {
  let #(choice, confidence, probabilities) = case answer {
    ChoiceAnswer(choice:, confidence:, probabilities:) -> #(
      choice,
      confidence,
      probabilities,
    )
    _ -> #("", 0.0, dict.new())
  }
  json.object([
    #("id", json.string(id)),
    #("title", json.string(title)),
    #("kind", json.string("choice")),
    #("confidence", json.float(confidence)),
    #("score", json.null()),
    #(
      "rows",
      json.array(options, fn(option) {
        row_json(
          option.0,
          option.1,
          "",
          dict.get(probabilities, option.0) |> result.unwrap(0.0),
          option.0 == choice,
        )
      }),
    ),
  ])
}

/// A score question: one row per rubric level, lowest first. Jev's score is
/// the average level weighted by these probabilities, so the row marked is
/// the most likely level, which is not always the average rounded.
fn levels_json(
  id: String,
  title: String,
  answer: Answer,
  levels: List(String),
) -> Json {
  let #(score, top, confidence, probabilities) = case answer {
    ScoreAnswer(score:, top:, confidence:, probabilities:) -> #(
      score,
      top,
      confidence,
      probabilities,
    )
    _ -> #(0.0, 1, 0.0, dict.new())
  }
  let p = fn(i: Int) {
    dict.get(probabilities, int.to_string(i)) |> result.unwrap(0.0)
  }
  let likeliest = likeliest(answer)
  json.object([
    #("id", json.string(id)),
    #("title", json.string(title)),
    #("kind", json.string("score")),
    #("confidence", json.float(confidence)),
    #(
      "score",
      json.object([#("value", json.float(score)), #("top", json.int(top))]),
    ),
    #(
      "rows",
      json.preprocessed_array(
        list.index_map(levels, fn(text, i) {
          row_json(
            int.to_string(i),
            "Level " <> int.to_string(i),
            text,
            p(i),
            i == likeliest,
          )
        }),
      ),
    ),
  ])
}
