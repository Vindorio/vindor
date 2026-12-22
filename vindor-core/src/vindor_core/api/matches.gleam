//// What /api/status, /api/profile, /api/matches and /api/search send, as the
//// page reads it. The server's encoders are checked against these decoders
//// in vindor-server's api_test.

import gleam/dynamic/decode
import gleam/json.{type Json}
import gleam/option.{type Option}
import vindor_core/api/wire.{number}

pub type Status {
  Status(jev: String, recipe: String, contracts: Int, partners: Int)
}

pub type Profile {
  Profile(
    name: String,
    capabilities: String,
    naics: List(String),
    certifications: List(String),
    states: List(String),
    first_contract: Bool,
    /// False while this is still the sample business, not one you saved.
    own: Bool,
  )
}

pub type Score {
  Score(score: Float, top: Int, label: String)
}

pub type Partner {
  Partner(
    name: String,
    capabilities: String,
    certifications: List(String),
    probability: Float,
  )
}

pub type Contract {
  Contract(
    id: String,
    title: String,
    agency: String,
    kind: String,
    naics: String,
    set_aside_label: String,
    state: String,
    deadline: String,
    link: String,
    excerpt: String,
  )
}

pub type Match {
  Match(
    contract: Contract,
    similarity: Float,
    rank: Float,
    source: String,
    source_detail: String,
    fit: Score,
    capacity: Score,
    eligible: Float,
    route: String,
    route_confidence: Float,
    /// What the simple rules would do: the yardstick next to Jev's route.
    rules_route: String,
    partner: Option(Partner),
    evidence: Evidence,
  )
}

/// The numbers behind a card: every probability Jev returned, the rank
/// arithmetic, and what vector search found.
pub type Evidence {
  Evidence(
    questions: List(Question),
    terms: List(Term),
    pass_factor: Float,
    boost: Float,
    position: Int,
    pool: Int,
    tokens: Int,
  )
}

pub type Question {
  Question(
    id: String,
    title: String,
    /// `choice`, `score` or `noul`.
    kind: String,
    confidence: Option(Float),
    /// For a score: the average level and the top level.
    score: Option(#(Float, Int)),
    rows: List(Row),
  )
}

pub type Row {
  Row(
    key: String,
    label: String,
    text: String,
    probability: Float,
    chosen: Bool,
  )
}

/// One part of the rank: weight × value = points.
pub type Term {
  Term(name: String, weight: Float, value: Float, points: Float)
}

pub type Matches {
  Matches(took_ms: Int, matches: List(Match), tracked: List(String))
}

pub type Hit {
  Hit(
    id: String,
    title: String,
    text: String,
    meta: String,
    link: String,
    score: Float,
  )
}

pub type Results {
  Results(
    query: String,
    kind: String,
    took_ms: Int,
    hits: List(Hit),
    tracked: List(String),
  )
}

/// The body the page sends with PUT /api/profile. `own` is the server's to
/// say, so it is not sent.
pub fn profile_body(p: Profile) -> Json {
  json.object([
    #("name", json.string(p.name)),
    #("capabilities", json.string(p.capabilities)),
    #("naics", json.array(p.naics, json.string)),
    #("certifications", json.array(p.certifications, json.string)),
    #("states", json.array(p.states, json.string)),
    #("first_contract", json.bool(p.first_contract)),
  ])
}

pub fn status_decoder() -> decode.Decoder(Status) {
  use jev <- decode.field("jev", decode.string)
  use recipe <- decode.field("recipe", decode.string)
  use contracts <- decode.field("contracts", decode.int)
  use partners <- decode.field("partners", decode.int)
  decode.success(Status(jev:, recipe:, contracts:, partners:))
}

pub fn profile_decoder() -> decode.Decoder(Profile) {
  use name <- decode.field("name", decode.string)
  use capabilities <- decode.field("capabilities", decode.string)
  use naics <- decode.field("naics", decode.list(decode.string))
  use certifications <- decode.field(
    "certifications",
    decode.list(decode.string),
  )
  use states <- decode.field("states", decode.list(decode.string))
  use first_contract <- decode.optional_field(
    "first_contract",
    False,
    decode.bool,
  )
  use own <- decode.optional_field("own", True, decode.bool)
  decode.success(Profile(
    name:,
    capabilities:,
    naics:,
    certifications:,
    states:,
    first_contract:,
    own:,
  ))
}

pub fn score_decoder() -> decode.Decoder(Score) {
  use score <- decode.field("score", number())
  use top <- decode.field("top", decode.int)
  use label <- decode.field("label", decode.string)
  decode.success(Score(score:, top:, label:))
}

pub fn contract_decoder() -> decode.Decoder(Contract) {
  use id <- decode.field("id", decode.string)
  use title <- decode.field("title", decode.string)
  use agency <- decode.field("agency", decode.string)
  use kind <- decode.field("type", decode.string)
  use naics <- decode.field("naics", decode.string)
  use set_aside_label <- decode.field("set_aside_label", decode.string)
  use state <- decode.field("state", decode.string)
  use deadline <- decode.field("deadline", decode.string)
  use link <- decode.field("link", decode.string)
  use excerpt <- decode.field("excerpt", decode.string)
  decode.success(Contract(
    id:,
    title:,
    agency:,
    kind:,
    naics:,
    set_aside_label:,
    state:,
    deadline:,
    link:,
    excerpt:,
  ))
}

pub fn partner_decoder() -> decode.Decoder(Partner) {
  use name <- decode.field("name", decode.string)
  use capabilities <- decode.field("capabilities", decode.string)
  use certifications <- decode.field(
    "certifications",
    decode.list(decode.string),
  )
  use probability <- decode.field("probability", number())
  decode.success(Partner(name:, capabilities:, certifications:, probability:))
}

pub fn match_decoder() -> decode.Decoder(Match) {
  use contract <- decode.field("contract", contract_decoder())
  use similarity <- decode.field("similarity", number())
  use rank <- decode.field("rank", number())
  use source <- decode.subfield(["source", "kind"], decode.string)
  use source_detail <- decode.subfield(["source", "detail"], decode.string)
  use fit <- decode.field("fit", score_decoder())
  use capacity <- decode.field("capacity", score_decoder())
  use eligible <- decode.field("eligible", number())
  use route <- decode.subfield(["route", "choice"], decode.string)
  use route_confidence <- decode.subfield(["route", "confidence"], number())
  use rules_route <- decode.optional_field("rules_route", "", decode.string)
  use partner <- decode.field("partner", decode.optional(partner_decoder()))
  // A server from before the numbers existed sends none: show the card
  // without them.
  use evidence <- decode.optional_field(
    "evidence",
    Evidence([], [], 1.0, 0.0, 0, 0, 0),
    evidence_decoder(),
  )
  decode.success(Match(
    contract:,
    similarity:,
    rank:,
    source:,
    source_detail:,
    fit:,
    capacity:,
    eligible:,
    route:,
    route_confidence:,
    rules_route:,
    partner:,
    evidence:,
  ))
}

pub fn evidence_decoder() -> decode.Decoder(Evidence) {
  use questions <- decode.field(
    "questions",
    decode.list({
      use id <- decode.field("id", decode.string)
      use title <- decode.field("title", decode.string)
      use kind <- decode.field("kind", decode.string)
      use confidence <- decode.field("confidence", decode.optional(number()))
      use score <- decode.field(
        "score",
        decode.optional({
          use value <- decode.field("value", number())
          use top <- decode.field("top", decode.int)
          decode.success(#(value, top))
        }),
      )
      use rows <- decode.field(
        "rows",
        decode.list({
          use key <- decode.field("key", decode.string)
          use label <- decode.field("label", decode.string)
          use text <- decode.field("text", decode.string)
          use probability <- decode.field("probability", number())
          use chosen <- decode.field("chosen", decode.bool)
          decode.success(Row(key:, label:, text:, probability:, chosen:))
        }),
      )
      decode.success(Question(id:, title:, kind:, confidence:, score:, rows:))
    }),
  )
  use terms <- decode.field(
    "terms",
    decode.list({
      use name <- decode.field("name", decode.string)
      use weight <- decode.field("weight", number())
      use value <- decode.field("value", number())
      use points <- decode.field("points", number())
      decode.success(Term(name:, weight:, value:, points:))
    }),
  )
  use pass_factor <- decode.field("pass_factor", number())
  use boost <- decode.field("boost", number())
  use position <- decode.field("position", decode.int)
  use pool <- decode.field("pool", decode.int)
  use tokens <- decode.field("tokens", decode.int)
  decode.success(Evidence(
    questions:,
    terms:,
    pass_factor:,
    boost:,
    position:,
    pool:,
    tokens:,
  ))
}

pub fn matches_decoder() -> decode.Decoder(Matches) {
  use took_ms <- decode.field("took_ms", decode.int)
  use matches <- decode.field("matches", decode.list(match_decoder()))
  use tracked <- decode.optional_field(
    "tracked",
    [],
    decode.list(decode.string),
  )
  decode.success(Matches(took_ms:, matches:, tracked:))
}

pub fn results_decoder() -> decode.Decoder(Results) {
  use query <- decode.field("query", decode.string)
  use kind <- decode.field("kind", decode.string)
  use took_ms <- decode.field("took_ms", decode.int)
  use tracked <- decode.optional_field(
    "tracked",
    [],
    decode.list(decode.string),
  )
  use hits <- decode.field(
    "results",
    decode.list({
      use id <- decode.field("id", decode.string)
      use title <- decode.field("title", decode.string)
      use text <- decode.field("text", decode.string)
      use meta <- decode.field("meta", decode.string)
      use link <- decode.field("link", decode.string)
      use score <- decode.field("score", number())
      decode.success(Hit(id:, title:, text:, meta:, link:, score:))
    }),
  )
  decode.success(Results(query:, kind:, took_ms:, hits:, tracked:))
}
