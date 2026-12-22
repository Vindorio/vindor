//// What GET /api/open-candidates sends: live federal software contracts
//// with the reasons the public could build them in the open (the signals of
//// `vindor_core/candidates`, each as a code and the words the page shows),
//// the headline counts, the data dates and the rules' version. No amount,
//// price, rate or value of any award is in it.

import gleam/dynamic/decode
import gleam/json.{type Json}

/// One live software award and its signals.
pub type Candidate {
  Candidate(
    piid: String,
    office_code: String,
    office_name: String,
    /// The office's agency, as the contract graph names it.
    agency: String,
    /// The first line of what the award says it buys.
    text: String,
    /// The incumbent: the company that holds the award.
    uei: String,
    company: String,
    naics: String,
    psc: String,
    /// The current end date, or the potential one when that is empty.
    end_date: String,
    /// Each signal as `#(code, words)`, in the order custom work, one way
    /// in, long hold, rebid soon, shared need, cited record. Codes are
    /// `candidates.kind_code`'s.
    signals: List(#(String, String)),
    /// The alternatives-feed entry id behind the cited-record signal, for
    /// its link; "" without that signal.
    cited_entry: String,
    /// With the shared-need signal, up to ten of the other offices that buy
    /// similar work as `#(office name, agency)`, closest first; [] without.
    buyers: List(#(String, String)),
  )
}

/// Counts over every live software award, whatever the filter.
pub type Counts {
  Counts(
    live_software: Int,
    not_competed: Int,
    one_offer: Int,
    offices: Int,
    rebid_soon: Int,
    two_or_more: Int,
  )
}

/// The body of GET /api/open-candidates.
pub type Listing {
  Listing(
    rules_version: String,
    /// The first and last action date of the awards the table was built
    /// from, YYYY-MM-DD.
    data_from: String,
    data_to: String,
    /// When the table was built, RFC 3339; "" when it never was.
    built: String,
    counts: Counts,
    /// Each agency with how many candidates it has, whatever the filter:
    /// most first, then by name, at most 40. For the page's agency filter.
    agencies: List(#(String, Int)),
    /// How many candidates match the filter.
    total: Int,
    candidates: List(Candidate),
  )
}

pub fn signal_to_json(signal: #(String, String)) -> Json {
  json.object([
    #("code", json.string(signal.0)),
    #("words", json.string(signal.1)),
  ])
}

pub fn agency_to_json(agency: #(String, Int)) -> Json {
  json.object([
    #("name", json.string(agency.0)),
    #("count", json.int(agency.1)),
  ])
}

pub fn candidate_to_json(candidate: Candidate) -> Json {
  json.object([
    #("piid", json.string(candidate.piid)),
    #("office_code", json.string(candidate.office_code)),
    #("office_name", json.string(candidate.office_name)),
    #("agency", json.string(candidate.agency)),
    #("text", json.string(candidate.text)),
    #("uei", json.string(candidate.uei)),
    #("company", json.string(candidate.company)),
    #("naics", json.string(candidate.naics)),
    #("psc", json.string(candidate.psc)),
    #("end_date", json.string(candidate.end_date)),
    #("signals", json.array(candidate.signals, signal_to_json)),
    #("cited_entry", json.string(candidate.cited_entry)),
    #("buyers", json.array(candidate.buyers, buyer_to_json)),
  ])
}

pub fn buyer_to_json(buyer: #(String, String)) -> Json {
  json.object([
    #("name", json.string(buyer.0)),
    #("agency", json.string(buyer.1)),
  ])
}

pub fn counts_to_json(counts: Counts) -> Json {
  json.object([
    #("live_software", json.int(counts.live_software)),
    #("not_competed", json.int(counts.not_competed)),
    #("one_offer", json.int(counts.one_offer)),
    #("offices", json.int(counts.offices)),
    #("rebid_soon", json.int(counts.rebid_soon)),
    #("two_or_more", json.int(counts.two_or_more)),
  ])
}

pub fn listing_to_json(listing: Listing) -> Json {
  json.object([
    #("rules_version", json.string(listing.rules_version)),
    #("data_from", json.string(listing.data_from)),
    #("data_to", json.string(listing.data_to)),
    #("built", json.string(listing.built)),
    #("counts", counts_to_json(listing.counts)),
    #("agencies", json.array(listing.agencies, agency_to_json)),
    #("total", json.int(listing.total)),
    #("candidates", json.array(listing.candidates, candidate_to_json)),
  ])
}

pub fn signal_decoder() -> decode.Decoder(#(String, String)) {
  use code <- decode.field("code", decode.string)
  use words <- decode.field("words", decode.string)
  decode.success(#(code, words))
}

pub fn agency_decoder() -> decode.Decoder(#(String, Int)) {
  use name <- decode.field("name", decode.string)
  use count <- decode.field("count", decode.int)
  decode.success(#(name, count))
}

pub fn candidate_decoder() -> decode.Decoder(Candidate) {
  use piid <- decode.field("piid", decode.string)
  use office_code <- decode.field("office_code", decode.string)
  use office_name <- decode.field("office_name", decode.string)
  use agency <- decode.field("agency", decode.string)
  use text <- decode.field("text", decode.string)
  use uei <- decode.field("uei", decode.string)
  use company <- decode.field("company", decode.string)
  use naics <- decode.field("naics", decode.string)
  use psc <- decode.field("psc", decode.string)
  use end_date <- decode.field("end_date", decode.string)
  use signals <- decode.field("signals", decode.list(signal_decoder()))
  use cited_entry <- decode.optional_field("cited_entry", "", decode.string)
  use buyers <- decode.optional_field(
    "buyers",
    [],
    decode.list(buyer_decoder()),
  )
  decode.success(Candidate(
    piid:,
    office_code:,
    office_name:,
    agency:,
    text:,
    uei:,
    company:,
    naics:,
    psc:,
    end_date:,
    signals:,
    cited_entry:,
    buyers:,
  ))
}

pub fn buyer_decoder() -> decode.Decoder(#(String, String)) {
  use name <- decode.field("name", decode.string)
  use agency <- decode.field("agency", decode.string)
  decode.success(#(name, agency))
}

pub fn counts_decoder() -> decode.Decoder(Counts) {
  use live_software <- decode.field("live_software", decode.int)
  use not_competed <- decode.field("not_competed", decode.int)
  use one_offer <- decode.field("one_offer", decode.int)
  use offices <- decode.field("offices", decode.int)
  use rebid_soon <- decode.field("rebid_soon", decode.int)
  use two_or_more <- decode.field("two_or_more", decode.int)
  decode.success(Counts(
    live_software:,
    not_competed:,
    one_offer:,
    offices:,
    rebid_soon:,
    two_or_more:,
  ))
}

pub fn listing_decoder() -> decode.Decoder(Listing) {
  use rules_version <- decode.field("rules_version", decode.string)
  use data_from <- decode.field("data_from", decode.string)
  use data_to <- decode.field("data_to", decode.string)
  use built <- decode.field("built", decode.string)
  use counts <- decode.field("counts", counts_decoder())
  use agencies <- decode.field("agencies", decode.list(agency_decoder()))
  use total <- decode.field("total", decode.int)
  use candidates <- decode.field("candidates", decode.list(candidate_decoder()))
  decode.success(Listing(
    rules_version:,
    data_from:,
    data_to:,
    built:,
    counts:,
    agencies:,
    total:,
    candidates:,
  ))
}
