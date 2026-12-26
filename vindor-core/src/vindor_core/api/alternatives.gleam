//// Open alternatives: the public `alternatives.json` feed another site
//// publishes (which vendor holds which public system, what the record says,
//// and which open projects could replace it), and what Vindor's own
//// /api/alternatives sends the page on top of it, including the news a
//// member gets about the entries they follow. Kinds, maturities and tags
//// stay plain strings so a value added to the feed later still decodes.

import gleam/dynamic/decode
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}

// --- the feed ------------------------------------------------------------------

/// The whole `alternatives.json` file.
pub type Feed {
  Feed(license: String, generated: String, site: String, entries: List(Entry))
}

/// One vendor or agency system and the open projects that could replace it.
pub type Entry {
  Entry(
    id: String,
    url: String,
    title: String,
    /// Absent when the entry is about an agency's system, not a company.
    company: Option(Company),
    systems: List(System),
    record: List(Event),
    alternatives: List(Alternative),
    tags: List(String),
    sources: List(Source),
    last_checked: String,
  )
}

/// The company behind the systems, with its SAM.gov UEIs.
pub type Company {
  Company(name: String, ueis: List(String), sources: List(String))
}

/// A product the company sells and who buys it.
pub type System {
  System(
    product: String,
    kind: String,
    buyers: List(String),
    sources: List(String),
  )
}

/// Something the public record says happened, in the source's words.
pub type Event {
  Event(
    date: String,
    kind: String,
    text: String,
    /// Whether the source itself names the vendor.
    vendor_named: Bool,
    page: Option(String),
    sources: List(String),
    wcbt_project: Option(String),
  )
}

/// An open project that does the same job.
pub type Alternative {
  Alternative(
    name: String,
    repo: String,
    license: String,
    maturity: String,
    good_first_issues: Option(String),
    used_by: List(Claim),
  )
}

/// A sourced statement, such as who already uses an alternative.
pub type Claim {
  Claim(text: String, sources: List(String))
}

/// A document the entry cites; other fields refer to it by `id`.
pub type Source {
  Source(
    id: String,
    url: String,
    title: String,
    publisher: String,
    published: Option(String),
    accessed: String,
  )
}

/// Both absent and null read as None.
fn optional(
  name: String,
  inner: decode.Decoder(a),
  next: fn(Option(a)) -> decode.Decoder(b),
) -> decode.Decoder(b) {
  decode.optional_field(name, None, decode.optional(inner), next)
}

pub fn feed_decoder() -> decode.Decoder(Feed) {
  use license <- decode.field("license", decode.string)
  use generated <- decode.field("generated", decode.string)
  use site <- decode.field("site", decode.string)
  use entries <- decode.field("entries", decode.list(entry_decoder()))
  decode.success(Feed(license:, generated:, site:, entries:))
}

pub fn entry_decoder() -> decode.Decoder(Entry) {
  use id <- decode.field("id", decode.string)
  use url <- decode.field("url", decode.string)
  use title <- decode.field("title", decode.string)
  use company <- optional("company", company_decoder())
  use systems <- decode.field("systems", decode.list(system_decoder()))
  use record <- decode.field("record", decode.list(event_decoder()))
  use alternatives <- decode.field(
    "alternatives",
    decode.list(alternative_decoder()),
  )
  use tags <- decode.field("tags", decode.list(decode.string))
  use sources <- decode.field("sources", decode.list(source_decoder()))
  use last_checked <- decode.field("last_checked", decode.string)
  decode.success(Entry(
    id:,
    url:,
    title:,
    company:,
    systems:,
    record:,
    alternatives:,
    tags:,
    sources:,
    last_checked:,
  ))
}

fn company_decoder() -> decode.Decoder(Company) {
  use name <- decode.field("name", decode.string)
  use ueis <- decode.field("ueis", decode.list(decode.string))
  use sources <- decode.field("sources", decode.list(decode.string))
  decode.success(Company(name:, ueis:, sources:))
}

fn system_decoder() -> decode.Decoder(System) {
  use product <- decode.field("product", decode.string)
  use kind <- decode.field("kind", decode.string)
  use buyers <- decode.field("buyers", decode.list(decode.string))
  use sources <- decode.field("sources", decode.list(decode.string))
  decode.success(System(product:, kind:, buyers:, sources:))
}

fn event_decoder() -> decode.Decoder(Event) {
  use date <- decode.field("date", decode.string)
  use kind <- decode.field("kind", decode.string)
  use text <- decode.field("text", decode.string)
  use vendor_named <- decode.field("vendor_named", decode.bool)
  use page <- optional("page", decode.string)
  use sources <- decode.field("sources", decode.list(decode.string))
  use wcbt_project <- optional("wcbt_project", decode.string)
  decode.success(Event(
    date:,
    kind:,
    text:,
    vendor_named:,
    page:,
    sources:,
    wcbt_project:,
  ))
}

fn alternative_decoder() -> decode.Decoder(Alternative) {
  use name <- decode.field("name", decode.string)
  use repo <- decode.field("repo", decode.string)
  use license <- decode.field("license", decode.string)
  use maturity <- decode.field("maturity", decode.string)
  use good_first_issues <- optional("good_first_issues", decode.string)
  use used_by <- optional("used_by", decode.list(claim_decoder()))
  decode.success(Alternative(
    name:,
    repo:,
    license:,
    maturity:,
    good_first_issues:,
    used_by: option.unwrap(used_by, []),
  ))
}

fn claim_decoder() -> decode.Decoder(Claim) {
  use text <- decode.field("text", decode.string)
  use sources <- decode.field("sources", decode.list(decode.string))
  decode.success(Claim(text:, sources:))
}

fn source_decoder() -> decode.Decoder(Source) {
  use id <- decode.field("id", decode.string)
  use url <- decode.field("url", decode.string)
  use title <- decode.field("title", decode.string)
  use publisher <- decode.field("publisher", decode.string)
  use published <- optional("published", decode.string)
  use accessed <- decode.field("accessed", decode.string)
  decode.success(Source(id:, url:, title:, publisher:, published:, accessed:))
}

fn strings(values: List(String)) -> Json {
  json.array(values, json.string)
}

fn maybe(value: Option(String)) -> Json {
  json.nullable(value, json.string)
}

/// One entry in the feed's own shape.
pub fn entry_to_json(entry: Entry) -> Json {
  json.object([
    #("id", json.string(entry.id)),
    #("url", json.string(entry.url)),
    #("title", json.string(entry.title)),
    #("company", json.nullable(entry.company, company_to_json)),
    #("systems", json.array(entry.systems, system_to_json)),
    #("record", json.array(entry.record, event_to_json)),
    #("alternatives", json.array(entry.alternatives, alternative_to_json)),
    #("tags", strings(entry.tags)),
    #("sources", json.array(entry.sources, source_to_json)),
    #("last_checked", json.string(entry.last_checked)),
  ])
}

fn company_to_json(company: Company) -> Json {
  json.object([
    #("name", json.string(company.name)),
    #("ueis", strings(company.ueis)),
    #("sources", strings(company.sources)),
  ])
}

fn system_to_json(system: System) -> Json {
  json.object([
    #("product", json.string(system.product)),
    #("kind", json.string(system.kind)),
    #("buyers", strings(system.buyers)),
    #("sources", strings(system.sources)),
  ])
}

fn event_to_json(event: Event) -> Json {
  json.object([
    #("date", json.string(event.date)),
    #("kind", json.string(event.kind)),
    #("text", json.string(event.text)),
    #("vendor_named", json.bool(event.vendor_named)),
    #("page", maybe(event.page)),
    #("sources", strings(event.sources)),
    #("wcbt_project", maybe(event.wcbt_project)),
  ])
}

fn alternative_to_json(alternative: Alternative) -> Json {
  json.object([
    #("name", json.string(alternative.name)),
    #("repo", json.string(alternative.repo)),
    #("license", json.string(alternative.license)),
    #("maturity", json.string(alternative.maturity)),
    #("good_first_issues", maybe(alternative.good_first_issues)),
    #(
      "used_by",
      json.array(alternative.used_by, fn(claim) {
        json.object([
          #("text", json.string(claim.text)),
          #("sources", strings(claim.sources)),
        ])
      }),
    ),
  ])
}

fn source_to_json(source: Source) -> Json {
  json.object([
    #("id", json.string(source.id)),
    #("url", json.string(source.url)),
    #("title", json.string(source.title)),
    #("publisher", json.string(source.publisher)),
    #("published", maybe(source.published)),
    #("accessed", json.string(source.accessed)),
  ])
}

// --- what /api/alternatives sends ----------------------------------------------

/// A live federal contract held by the entry's company.
pub type Award {
  Award(
    piid: String,
    office: Option(String),
    naics: Option(String),
    current_end: Option(String),
    potential_end: Option(String),
    /// True when the end date is 180 to 540 days out.
    rebid_window: Bool,
  )
}

/// An entry as the page shows it: the feed entry plus what Vindor adds.
/// GET /api/alternatives/:id sends one.
pub type Shown {
  Shown(
    entry: Entry,
    awards: List(Award),
    named: List(Award),
    /// How many members follow the entry.
    followers: Int,
    teammates: List(String),
    /// The intents ("follow", "team") the signed-in viewer holds on this
    /// entry; empty when signed out.
    mine: List(String),
  )
}

/// The body of GET /api/alternatives.
pub type Listing {
  Listing(
    site: String,
    license: String,
    generated: String,
    entries: List(Shown),
  )
}

fn award_to_json(award: Award) -> Json {
  json.object([
    #("piid", json.string(award.piid)),
    #("office", maybe(award.office)),
    #("naics", maybe(award.naics)),
    #("current_end", maybe(award.current_end)),
    #("potential_end", maybe(award.potential_end)),
    #("rebid_window", json.bool(award.rebid_window)),
  ])
}

pub fn shown_to_json(shown: Shown) -> Json {
  json.object([
    #("entry", entry_to_json(shown.entry)),
    #("awards", json.array(shown.awards, award_to_json)),
    #("named", json.array(shown.named, award_to_json)),
    #("followers", json.int(shown.followers)),
    #("teammates", strings(shown.teammates)),
    #("mine", strings(shown.mine)),
  ])
}

pub fn listing_to_json(listing: Listing) -> Json {
  json.object([
    #("site", json.string(listing.site)),
    #("license", json.string(listing.license)),
    #("generated", json.string(listing.generated)),
    #("entries", json.array(listing.entries, shown_to_json)),
  ])
}

fn award_decoder() -> decode.Decoder(Award) {
  use piid <- decode.field("piid", decode.string)
  use office <- optional("office", decode.string)
  use naics <- optional("naics", decode.string)
  use current_end <- optional("current_end", decode.string)
  use potential_end <- optional("potential_end", decode.string)
  use rebid_window <- decode.field("rebid_window", decode.bool)
  decode.success(Award(
    piid:,
    office:,
    naics:,
    current_end:,
    potential_end:,
    rebid_window:,
  ))
}

pub fn shown_decoder() -> decode.Decoder(Shown) {
  use entry <- decode.field("entry", entry_decoder())
  use awards <- decode.field("awards", decode.list(award_decoder()))
  use named_opt <- optional("named", decode.list(award_decoder()))
  use followers <- decode.field("followers", decode.int)
  use teammates <- decode.field("teammates", decode.list(decode.string))
  use mine <- decode.field("mine", decode.list(decode.string))
  let named = case named_opt {
    Some(n) -> n
    None -> []
  }
  decode.success(Shown(entry:, awards:, named:, followers:, teammates:, mine:))
}

pub fn listing_decoder() -> decode.Decoder(Listing) {
  use site <- decode.field("site", decode.string)
  use license <- decode.field("license", decode.string)
  use generated <- decode.field("generated", decode.string)
  use entries <- decode.field("entries", decode.list(shown_decoder()))
  decode.success(Listing(site:, license:, generated:, entries:))
}

// --- news for followers --------------------------------------------------------

/// Something that happened on an entry a member follows.
pub type Happening {
  /// A new cited event in the entry's record.
  NewEvent(Event)
  /// One of the entry company's federal awards ends 180 to 540 days out.
  RebidWindow(Award)
}

/// One piece of news for a member who follows an entry.
pub type News {
  News(
    /// The entry's id in the feed.
    entry: String,
    url: String,
    title: String,
    /// What makes this happening the same one from day to day.
    key: String,
    /// The day it was first seen, "YYYY-MM-DD".
    found: String,
    what: Happening,
  )
}

/// The body of GET /api/alternatives/news.
pub type NewsList {
  NewsList(items: List(News))
}

/// Everything an entry has to tell its followers today, each with a key that
/// stays the same while the happening does: every event in its record, and
/// every award of `awards` in its rebid window.
pub fn happenings(
  entry: Entry,
  awards: List(Award),
) -> List(#(String, Happening)) {
  let events =
    list.map(entry.record, fn(event) {
      #(
        "event:" <> event.date <> ":" <> event.kind <> ":" <> event.text,
        NewEvent(event),
      )
    })
  let rebids =
    awards
    |> list.filter(fn(award) { award.rebid_window })
    |> list.map(fn(award) {
      #(
        "rebid:" <> award.piid <> ":" <> option.unwrap(award.current_end, ""),
        RebidWindow(award),
      )
    })
  list.append(events, rebids)
}

pub fn news_to_json(news: News) -> Json {
  let what = case news.what {
    NewEvent(event) -> [
      #("kind", json.string("event")),
      #("event", event_to_json(event)),
    ]
    RebidWindow(award) -> [
      #("kind", json.string("rebid")),
      #("award", award_to_json(award)),
    ]
  }
  json.object([
    #("entry", json.string(news.entry)),
    #("url", json.string(news.url)),
    #("title", json.string(news.title)),
    #("key", json.string(news.key)),
    #("found", json.string(news.found)),
    ..what
  ])
}

pub fn news_decoder() -> decode.Decoder(News) {
  use entry <- decode.field("entry", decode.string)
  use url <- decode.field("url", decode.string)
  use title <- decode.field("title", decode.string)
  use key <- decode.field("key", decode.string)
  use found <- decode.field("found", decode.string)
  use kind <- decode.field("kind", decode.string)
  use what <- decode.then(case kind {
    "event" -> decode.at(["event"], event_decoder()) |> decode.map(NewEvent)
    "rebid" -> decode.at(["award"], award_decoder()) |> decode.map(RebidWindow)
    _ -> decode.failure(NewEvent(no_event), "a news kind")
  })
  decode.success(News(entry:, url:, title:, key:, found:, what:))
}

/// Only a placeholder for `decode.failure`; never sent.
const no_event = Event(
  date: "",
  kind: "",
  text: "",
  vendor_named: False,
  page: None,
  sources: [],
  wcbt_project: None,
)

pub fn news_list_to_json(news: NewsList) -> Json {
  json.object([#("items", json.array(news.items, news_to_json))])
}

pub fn news_list_decoder() -> decode.Decoder(NewsList) {
  use items <- decode.field("items", decode.list(news_decoder()))
  decode.success(NewsList(items:))
}
