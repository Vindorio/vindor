//// What GET and POST /api/company send, as the page reads it: the
//// member's company, as saved in their own account as the record
//// `io.vindor.bid.company/self`. The page sends the same shape to save it.
//// The server's encoder is checked against this decoder in vindor-server's
//// api_test.
////
//// This is the wire between the server and the page, not the record: the
//// server writes the record with the lexicon's own field names.

import gleam/dynamic/decode
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None}
import gleam/string

pub type Company {
  Company(
    legal_name: String,
    uei: Option(String),
    cage: Option(String),
    naics: List(String),
    website: Option(String),
    /// Where the record lives (`at://<did>/io.vindor.bid.company/self`),
    /// once it is saved. The page never sends one.
    at_uri: Option(String),
  )
}

/// No company yet: what the form starts from.
pub const empty = Company(
  legal_name: "",
  uei: None,
  cage: None,
  naics: [],
  website: None,
  at_uri: None,
)

pub fn company_to_json(c: Company) -> Json {
  json.object([
    #("legal_name", json.string(c.legal_name)),
    #("uei", json.nullable(c.uei, json.string)),
    #("cage", json.nullable(c.cage, json.string)),
    #("naics", json.array(c.naics, json.string)),
    #("website", json.nullable(c.website, json.string)),
    #("at_uri", json.nullable(c.at_uri, json.string)),
  ])
}

pub fn company_decoder() -> decode.Decoder(Company) {
  let text = decode.optional(decode.string)
  use legal_name <- decode.field("legal_name", decode.string)
  use uei <- decode.optional_field("uei", None, text)
  use cage <- decode.optional_field("cage", None, text)
  use naics <- decode.optional_field("naics", [], decode.list(decode.string))
  use website <- decode.optional_field("website", None, text)
  use at_uri <- decode.optional_field("at_uri", None, text)
  decode.success(Company(legal_name:, uei:, cage:, naics:, website:, at_uri:))
}

/// What the server answers: `{"company": …}`, or `{"company": null}` when
/// the member has not saved one yet.
pub fn answer_to_json(company: Option(Company)) -> Json {
  json.object([#("company", json.nullable(company, company_to_json))])
}

pub fn answer_decoder() -> decode.Decoder(Option(Company)) {
  decode.at(["company"], decode.optional(company_decoder()))
}

/// NAICS codes as a person types them: separated by commas or spaces.
pub fn split_naics(text: String) -> List(String) {
  text
  |> string.replace(",", " ")
  |> string.split(" ")
  |> list.map(string.trim)
  |> list.filter(fn(code) { code != "" })
}
