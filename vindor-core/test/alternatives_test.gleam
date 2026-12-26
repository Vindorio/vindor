//// The open-alternatives wire format: the public feed decodes, optional
//// parts may be left out, unknown kinds still read, and what Vindor's API
//// writes reads back unchanged.

import gleam/json
import gleam/option.{None, Some}
import gleam/string
import vindor_core/alternatives as phrases
import vindor_core/api/alternatives.{
  type Entry, Alternative, Award, Claim, Company, Entry, Event, Listing,
  NewEvent, News, NewsList, RebidWindow, Shown, Source, System,
}

const fixture = "{ \"license\": \"CC-BY-4.0\", \"generated\": \"2026-12-21\",
  \"site\": \"https://wecouldhavebuiltthat.github.io\",
  \"entries\": [ {
    \"id\": \"example-co\", \"url\": \"https://wecouldhavebuiltthat.github.io/alternatives/example-co/\",
    \"title\": \"Example Co\",
    \"company\": { \"name\": \"Example Co\", \"ueis\": [\"ABC123DEF456\"], \"sources\": [\"sam-example\"] },
    \"systems\": [ { \"product\": \"Example Payroll\", \"kind\": \"payroll\", \"buyers\": [\"Example County\"], \"sources\": [\"a\"] } ],
    \"record\": [ { \"date\": \"2022-01\", \"kind\": \"dropped\", \"text\": \"the source's words\",
                  \"vendor_named\": true, \"page\": \"12\", \"sources\": [\"a\"], \"wcbt_project\": \"some-project\" } ],
    \"alternatives\": [ { \"name\": \"OpenPay\", \"repo\": \"https://example.org/openpay\", \"license\": \"AGPL-3.0\",
                        \"maturity\": \"partial\", \"good_first_issues\": \"https://example.org/openpay/issues\",
                        \"used_by\": [ { \"text\": \"a town\", \"sources\": [\"a\"] } ] } ],
    \"tags\": [\"payroll\", \"opendata\"],
    \"sources\": [ { \"id\": \"a\", \"url\": \"https://example.org/a\", \"title\": \"A\", \"publisher\": \"Example\",
                   \"published\": \"2024-03\", \"accessed\": \"2026-12-21\" } ],
    \"last_checked\": \"2026-12-21\" } ] }"

const agency_entry = "{
  \"id\": \"county-permits\", \"url\": \"https://example.org/county-permits/\",
  \"title\": \"County permits\",
  \"systems\": [ { \"product\": \"Permits\", \"kind\": \"permitting\", \"buyers\": [], \"sources\": [] } ],
  \"record\": [ { \"date\": \"2023\", \"kind\": \"outage\", \"text\": \"down a week\",
                \"vendor_named\": false, \"sources\": [\"a\"] } ],
  \"alternatives\": [ { \"name\": \"OpenPermit\", \"repo\": \"https://example.org/op\",
                      \"license\": \"MIT\", \"maturity\": \"mature\" } ],
  \"tags\": [],
  \"sources\": [ { \"id\": \"a\", \"url\": \"https://example.org/a\", \"title\": \"A\",
                 \"publisher\": \"Example\", \"accessed\": \"2026-12-21\" } ],
  \"last_checked\": \"2026-12-21\" }"

fn sample_entry() -> Entry {
  Entry(
    id: "example-co",
    url: "https://example.org/example-co/",
    title: "Example Co",
    company: Some(
      Company(name: "Example Co", ueis: ["ABC123DEF456"], sources: ["sam"]),
    ),
    systems: [
      System(product: "Pay", kind: "payroll", buyers: ["X"], sources: ["a"]),
    ],
    record: [
      Event(
        date: "2022-01",
        kind: "dropped",
        text: "words",
        vendor_named: True,
        page: None,
        sources: ["a"],
        wcbt_project: Some("p"),
      ),
    ],
    alternatives: [
      Alternative(
        name: "OpenPay",
        repo: "https://example.org/openpay",
        license: "AGPL-3.0",
        maturity: "partial",
        good_first_issues: None,
        used_by: [Claim(text: "a town", sources: ["a"])],
      ),
    ],
    tags: ["payroll"],
    sources: [
      Source(
        id: "a",
        url: "https://example.org/a",
        title: "A",
        publisher: "Example",
        published: None,
        accessed: "2026-12-21",
      ),
    ],
    last_checked: "2026-12-21",
  )
}

fn sample_shown() -> alternatives.Shown {
  Shown(
    entry: sample_entry(),
    awards: [
      Award(
        piid: "W91234-24-C-0001",
        office: None,
        naics: Some("541511"),
        current_end: Some("2027-09-30"),
        potential_end: None,
        rebid_window: True,
      ),
    ],
    named: [],
    followers: 3,
    teammates: ["alice.example"],
    mine: ["follow"],
  )
}

pub fn the_published_feed_decodes_with_every_field_test() {
  let assert Ok(feed) = json.parse(fixture, alternatives.feed_decoder())
  assert feed.license == "CC-BY-4.0"
  assert feed.site == "https://wecouldhavebuiltthat.github.io"
  let assert [entry] = feed.entries
  let assert Some(company) = entry.company
  assert company.ueis == ["ABC123DEF456"]
  let assert [event] = entry.record
  assert event.vendor_named
  assert event.page == Some("12")
  assert event.wcbt_project == Some("some-project")
  assert entry.tags == ["payroll", "opendata"]
  let assert [alternative] = entry.alternatives
  assert alternative.good_first_issues
    == Some("https://example.org/openpay/issues")
  assert alternative.used_by == [Claim(text: "a town", sources: ["a"])]
  let assert [source] = entry.sources
  assert source.published == Some("2024-03")
}

pub fn an_agency_entry_without_a_company_or_optional_parts_decodes_test() {
  let assert Ok(entry) = json.parse(agency_entry, alternatives.entry_decoder())
  assert entry.company == None
  let assert [event] = entry.record
  assert event.page == None
  assert event.wcbt_project == None
  let assert [alternative] = entry.alternatives
  assert alternative.good_first_issues == None
  assert alternative.used_by == []
  let assert [source] = entry.sources
  assert source.published == None
}

pub fn optional_parts_written_as_null_decode_as_none_test() {
  let body =
    agency_entry
    |> string.replace("\"tags\": []", "\"company\": null, \"tags\": []")
    |> string.replace(
      "\"maturity\": \"mature\"",
      "\"maturity\": \"mature\", \"good_first_issues\": null, \"used_by\": null",
    )
  let assert Ok(entry) = json.parse(body, alternatives.entry_decoder())
  assert entry.company == None
  let assert [alternative] = entry.alternatives
  assert alternative.good_first_issues == None
  assert alternative.used_by == []
}

pub fn an_unknown_record_kind_or_maturity_still_decodes_test() {
  let body =
    agency_entry
    |> string.replace("\"outage\"", "\"something-new\"")
    |> string.replace("\"mature\"", "\"brand-new-level\"")
  let assert Ok(entry) = json.parse(body, alternatives.entry_decoder())
  let assert [event] = entry.record
  assert event.kind == "something-new"
  let assert [alternative] = entry.alternatives
  assert alternative.maturity == "brand-new-level"
}

pub fn an_entry_written_out_reads_back_as_the_feed_shape_test() {
  let body = alternatives.entry_to_json(sample_entry()) |> json.to_string
  assert json.parse(body, alternatives.entry_decoder()) == Ok(sample_entry())
}

pub fn a_listing_survives_the_trip_unchanged_test() {
  let listing =
    Listing(
      site: "https://wecouldhavebuiltthat.github.io",
      license: "CC-BY-4.0",
      generated: "2026-12-21",
      entries: [sample_shown()],
    )
  let body = alternatives.listing_to_json(listing) |> json.to_string
  assert json.parse(body, alternatives.listing_decoder()) == Ok(listing)
}

pub fn a_shown_entry_with_a_rebid_window_award_survives_the_trip_test() {
  let body = alternatives.shown_to_json(sample_shown()) |> json.to_string
  assert json.parse(body, alternatives.shown_decoder()) == Ok(sample_shown())
  assert string.contains(body, "\"office\":null")
}

pub fn an_event_missing_vendor_named_fails_to_decode_test() {
  let body = string.replace(agency_entry, "\"vendor_named\": false,", "")
  let assert Error(_) = json.parse(body, alternatives.entry_decoder())
}

fn award(piid: String, rebid_window: Bool) -> alternatives.Award {
  Award(
    piid:,
    office: Some("OFF1"),
    naics: None,
    current_end: Some("2027-12-31"),
    potential_end: None,
    rebid_window:,
  )
}

pub fn happenings_are_every_record_event_and_only_awards_in_their_rebid_window_test() {
  let assert [event] = sample_entry().record
  let near = award("EX-NEAR", True)
  assert alternatives.happenings(sample_entry(), [near, award("EX-FAR", False)])
    == [
      #("event:2022-01:dropped:words", NewEvent(event)),
      #("rebid:EX-NEAR:2027-12-31", RebidWindow(near)),
    ]
  assert alternatives.happenings(Entry(..sample_entry(), record: []), []) == []
}

pub fn news_of_both_kinds_survives_the_trip_unchanged_test() {
  let assert [event] = sample_entry().record
  let list =
    NewsList(items: [
      News(
        entry: "example-co",
        url: "https://example.org/example-co/",
        title: "Example Co",
        key: "event:2022-01:dropped:words",
        found: "2026-12-22",
        what: NewEvent(event),
      ),
      News(
        entry: "example-co",
        url: "https://example.org/example-co/",
        title: "Example Co",
        key: "rebid:EX-NEAR:2027-12-31",
        found: "2026-12-21",
        what: RebidWindow(award("EX-NEAR", True)),
      ),
    ])
  let body = alternatives.news_list_to_json(list) |> json.to_string
  assert json.parse(body, alternatives.news_list_decoder()) == Ok(list)
  assert string.contains(body, "\"kind\":\"event\"")
  assert string.contains(body, "\"kind\":\"rebid\"")
}

pub fn news_of_an_unknown_kind_fails_to_decode_test() {
  let body =
    "{\"entry\":\"e\",\"url\":\"u\",\"title\":\"t\",\"key\":\"k\",\"found\":\"2026-12-22\",\"kind\":\"other\"}"
  let assert Error(_) = json.parse(body, alternatives.news_decoder())
}

pub fn a_product_with_an_acronym_searches_both_the_name_and_the_acronym_test() {
  let phrases =
    phrases.system_phrases(
      "Automated Fluid Minerals Support System 2 (AFMSS 2)",
    )
  assert phrases
    == [
      "\"Automated Fluid Minerals Support System 2\"",
      "\"AFMSS 2\"",
    ]
}

pub fn a_one_word_product_under_four_letters_is_not_searched_test() {
  let phrases = phrases.system_phrases("IT")
  assert phrases == []
}

pub fn a_quote_inside_a_product_name_does_not_break_the_search_test() {
  let phrases = phrases.system_phrases("System for \"Data\" Processing")
  assert phrases == ["\"System for \"\"Data\"\" Processing\""]
}

pub fn a_shown_entry_without_named_awards_still_decodes_test() {
  let body =
    alternatives.shown_to_json(sample_shown())
    |> json.to_string
    |> string.replace(",\"named\":[]", "")
  let assert Ok(decoded) = json.parse(body, alternatives.shown_decoder())
  assert decoded.named == []
}
