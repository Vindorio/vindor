//// What /api/look and /api/look/companies send while someone writes what
//// their business does: how well the words fit the closest notices, those
//// notices as a small graph, and companies on public record for such work.

import gleam/dynamic/decode
import gleam/json.{type Json}
import vindor_core/api/wire.{number}

pub type Look {
  Look(score: Float, words: List(Word), nodes: List(Node))
}

/// A word they typed, and how many of the closest notices use it.
pub type Word {
  Word(text: String, found: Int)
}

/// One of the closest notices, best match first. `words` are theirs that it
/// uses; `alike` are the ids of the notices here that are most like it.
pub type Node {
  Node(
    id: String,
    title: String,
    agency: String,
    similarity: Float,
    words: List(String),
    alike: List(String),
  )
}

pub type Companies {
  Companies(
    /// False on a copy without the contract graph.
    loaded: Bool,
    /// They hire others for work like this.
    primes: List(Company),
    /// They win work like this themselves.
    winners: List(Company),
  )
}

pub type Company {
  Company(uei: String, name: String, reasons: List(String))
}

/// What the page sends. The text goes in the body, never the address, so it
/// stays out of any access log.
pub fn ask_body(text: String, naics: List(String)) -> Json {
  json.object([
    #("capabilities", json.string(text)),
    #("naics", json.array(naics, json.string)),
  ])
}

pub fn ask_decoder() -> decode.Decoder(#(String, List(String))) {
  use text <- decode.field("capabilities", decode.string)
  use naics <- decode.optional_field("naics", [], decode.list(decode.string))
  decode.success(#(text, naics))
}

pub fn look_to_json(look: Look) -> Json {
  json.object([
    #("score", json.float(look.score)),
    #(
      "words",
      json.array(look.words, fn(w) {
        json.object([
          #("text", json.string(w.text)),
          #("found", json.int(w.found)),
        ])
      }),
    ),
    #(
      "nodes",
      json.array(look.nodes, fn(n) {
        json.object([
          #("id", json.string(n.id)),
          #("title", json.string(n.title)),
          #("agency", json.string(n.agency)),
          #("similarity", json.float(n.similarity)),
          #("words", json.array(n.words, json.string)),
          #("alike", json.array(n.alike, json.string)),
        ])
      }),
    ),
  ])
}

pub fn look_decoder() -> decode.Decoder(Look) {
  use score <- decode.field("score", number())
  use words <- decode.field(
    "words",
    decode.list({
      use text <- decode.field("text", decode.string)
      use found <- decode.field("found", decode.int)
      decode.success(Word(text:, found:))
    }),
  )
  use nodes <- decode.field(
    "nodes",
    decode.list({
      use id <- decode.field("id", decode.string)
      use title <- decode.field("title", decode.string)
      use agency <- decode.field("agency", decode.string)
      use similarity <- decode.field("similarity", number())
      use words <- decode.field("words", decode.list(decode.string))
      use alike <- decode.field("alike", decode.list(decode.string))
      decode.success(Node(id:, title:, agency:, similarity:, words:, alike:))
    }),
  )
  decode.success(Look(score:, words:, nodes:))
}

pub fn companies_to_json(found: Companies) -> Json {
  let company = fn(c: Company) {
    json.object([
      #("uei", json.string(c.uei)),
      #("name", json.string(c.name)),
      #("reasons", json.array(c.reasons, json.string)),
    ])
  }
  json.object([
    #("loaded", json.bool(found.loaded)),
    #("primes", json.array(found.primes, company)),
    #("winners", json.array(found.winners, company)),
  ])
}

pub fn companies_decoder() -> decode.Decoder(Companies) {
  let company = {
    use uei <- decode.field("uei", decode.string)
    use name <- decode.field("name", decode.string)
    use reasons <- decode.field("reasons", decode.list(decode.string))
    decode.success(Company(uei:, name:, reasons:))
  }
  use loaded <- decode.field("loaded", decode.bool)
  use primes <- decode.field("primes", decode.list(company))
  use winners <- decode.field("winners", decode.list(company))
  decode.success(Companies(loaded:, primes:, winners:))
}
