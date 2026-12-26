//// What GET /api/sf-contracts sends: San Francisco city supplier contracts
//// that are software work, with the reasons the public could watch them
//// (the signals of `vindor_core/sf_contracts`, each as a code and the words
//// the page shows), the departments the page can filter by, and how many
//// contracts match. No amount, price, rate or value of any contract is
//// in it.

import gleam/dynamic/decode
import gleam/json.{type Json}

/// One software contract and its signals.
pub type Contract {
  Contract(
    contract_no: String,
    title: String,
    department: String,
    department_code: String,
    prime: String,
    /// The other companies named on the award, if any.
    team: List(String),
    term_start: String,
    term_end: String,
    authority: String,
    /// Each signal as `#(code, words)`, in the order sole source, rebid
    /// soon, several departments. Codes are `sf_contracts.code`'s.
    signals: List(#(String, String)),
  )
}

/// The body of GET /api/sf-contracts.
pub type Listing {
  Listing(
    /// When the table was built, YYYY-MM-DD.
    as_of: String,
    /// Every department with a matching contract, for the page's filter.
    departments: List(String),
    /// How many contracts match the filter.
    total: Int,
    contracts: List(Contract),
  )
}

pub fn signal_to_json(signal: #(String, String)) -> Json {
  json.object([
    #("code", json.string(signal.0)),
    #("words", json.string(signal.1)),
  ])
}

pub fn contract_to_json(contract: Contract) -> Json {
  json.object([
    #("contract_no", json.string(contract.contract_no)),
    #("title", json.string(contract.title)),
    #("department", json.string(contract.department)),
    #("department_code", json.string(contract.department_code)),
    #("prime", json.string(contract.prime)),
    #("team", json.array(contract.team, json.string)),
    #("term_start", json.string(contract.term_start)),
    #("term_end", json.string(contract.term_end)),
    #("authority", json.string(contract.authority)),
    #("signals", json.array(contract.signals, signal_to_json)),
  ])
}

pub fn listing_to_json(listing: Listing) -> Json {
  json.object([
    #("as_of", json.string(listing.as_of)),
    #("departments", json.array(listing.departments, json.string)),
    #("total", json.int(listing.total)),
    #("contracts", json.array(listing.contracts, contract_to_json)),
  ])
}

pub fn signal_decoder() -> decode.Decoder(#(String, String)) {
  use code <- decode.field("code", decode.string)
  use words <- decode.field("words", decode.string)
  decode.success(#(code, words))
}

pub fn contract_decoder() -> decode.Decoder(Contract) {
  use contract_no <- decode.field("contract_no", decode.string)
  use title <- decode.field("title", decode.string)
  use department <- decode.field("department", decode.string)
  use department_code <- decode.field("department_code", decode.string)
  use prime <- decode.field("prime", decode.string)
  use team <- decode.field("team", decode.list(decode.string))
  use term_start <- decode.field("term_start", decode.string)
  use term_end <- decode.field("term_end", decode.string)
  use authority <- decode.field("authority", decode.string)
  use signals <- decode.field("signals", decode.list(signal_decoder()))
  decode.success(Contract(
    contract_no:,
    title:,
    department:,
    department_code:,
    prime:,
    team:,
    term_start:,
    term_end:,
    authority:,
    signals:,
  ))
}

pub fn listing_decoder() -> decode.Decoder(Listing) {
  use as_of <- decode.field("as_of", decode.string)
  use departments <- decode.field("departments", decode.list(decode.string))
  use total <- decode.field("total", decode.int)
  use contracts <- decode.field("contracts", decode.list(contract_decoder()))
  decode.success(Listing(as_of:, departments:, total:, contracts:))
}
