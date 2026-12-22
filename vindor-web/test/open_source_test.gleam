//// The Build in the open screen: its path, and what its view says for a
//// small hand-made listing.

import gleam/string
import gleam/uri
import lustre/element
import remote
import route
import stats/open_source
import vindor_core/api/open_candidates

fn parse(path: String) -> route.Route {
  let assert Ok(uri) = uri.parse(path)
  route.parse(uri)
}

pub fn the_build_in_the_open_screen_survives_a_trip_through_its_url_test() {
  let screen = route.Stats(route.OpenSource)
  assert route.to_path(screen) == "/stats/open-source"
  assert parse("/stats/open-source") == screen
}

fn listing(built: String) -> open_candidates.Listing {
  listing_of(built, 30)
}

fn listing_of(built: String, total: Int) -> open_candidates.Listing {
  open_candidates.Listing(
    rules_version: "1",
    data_from: "2021-10-01",
    data_to: "2026-10-31",
    built:,
    counts: open_candidates.Counts(
      live_software: 200,
      not_competed: 81,
      one_offer: 50,
      offices: 12,
      rebid_soon: 40,
      two_or_more: 30,
    ),
    agencies: [#("Example Agency", 120), #("Department of Testing & Co", 80)],
    total:,
    candidates: [
      open_candidates.Candidate(
        piid: "P1",
        office_code: "O1",
        office_name: "Example Office",
        agency: "Example Agency",
        text: "Case management system maintenance",
        uei: "EXAMPLEUEI01",
        company: "Example Co",
        naics: "541511",
        psc: "DA01",
        end_date: "2027-09-30",
        signals: [
          #("custom", "Custom software work (NAICS 541511)"),
          #("one-way-in", "Not competed"),
        ],
        cited_entry: "",
        buyers: [],
      ),
    ],
  )
}

fn rendered(state: remote.Remote(open_candidates.Listing)) -> String {
  rendered_with(state, open_source.no_filters)
}

fn rendered_with(
  state: remote.Remote(open_candidates.Listing),
  filters: open_source.Filters,
) -> String {
  element.to_string(
    open_source.view(
      state,
      filters,
      on_agency: fn(agency) { agency },
      on_signal: fn(signal) { signal },
    ),
  )
}

pub fn the_list_shows_its_counts_signals_and_incumbent_test() {
  let html = rendered(remote.Loaded(listing("2026-12-22T03:00:00Z")))
  assert string.contains(html, "Contracts the public could build in the open")
  assert string.contains(html, "Live software contracts")
  assert string.contains(html, "41%")
  assert string.contains(html, "25%")
  assert string.contains(html, "Custom software work (NAICS 541511)")
  assert string.contains(html, "href=\"/company/EXAMPLEUEI01\"")
  assert string.contains(html, "Example Co")
  assert string.contains(html, "Showing 1 of 30.")
  assert !string.contains(html, "$")
}

pub fn a_list_never_built_says_so_test() {
  let html = rendered(remote.Loaded(listing("")))
  // The apostrophe may be escaped, so the check starts after it.
  assert string.contains(html, "t been built yet.")
  assert string.contains(html, "It is built each night from the contract data.")
  assert !string.contains(html, "Showing")
}

pub fn a_failed_load_says_to_try_later_test() {
  let html = rendered(remote.Failed("boom"))
  assert string.contains(html, "Try again later.")
}

pub fn a_share_of_nothing_is_zero_test() {
  assert open_source.percent(81, 200) == "41%"
  assert open_source.percent(5, 0) == "0%"
}

pub fn the_filters_offer_each_agency_with_its_count_and_each_signal_test() {
  let html =
    rendered_with(
      remote.Loaded(listing("2026-12-22T03:00:00Z")),
      open_source.Filters(
        agency: "Example Agency",
        signal: "rebid_soon",
        entry: "",
      ),
    )
  assert string.contains(html, "All agencies")
  assert string.contains(html, "Example Agency (120)")
  assert string.contains(html, "Department of Testing &amp; Co (80)")
  assert string.contains(html, "All signals")
  assert string.contains(html, "Custom software work")
  assert string.contains(html, "Not competed or one offer")
  assert string.contains(html, "Same company there 8 years or more")
  assert string.contains(html, "Ends in 6 to 18 months")
  assert string.contains(html, "Other offices buy similar work")
  assert string.contains(html, "<option selected value=\"rebid_soon\">")
  assert string.contains(html, "<option selected value=\"Example Agency\">")
}

pub fn the_filters_ask_the_server_for_the_narrowed_list_test() {
  assert open_source.path(open_source.no_filters)
    == "/api/open-candidates?limit=50"
  assert open_source.path(open_source.Filters(
      agency: "Department of Testing",
      signal: "rebid_soon",
      entry: "",
    ))
    == "/api/open-candidates?limit=50&agency=Department%20of%20Testing&signal=rebid_soon"
  assert open_source.path(open_source.Filters(
      agency: "",
      signal: "cited",
      entry: "example-co",
    ))
    == "/api/open-candidates?limit=50&signal=cited&entry=example-co"
}

pub fn the_url_query_is_read_into_filters_test() {
  assert open_source.filters_from_query("") == open_source.no_filters
  assert open_source.filters_from_query("signal=cited&entry=example-co")
    == open_source.Filters(agency: "", signal: "cited", entry: "example-co")
  assert open_source.filters_from_query("entry=example-co")
    == open_source.Filters(agency: "", signal: "", entry: "example-co")
}

pub fn how_it_was_counted_shows_the_codes_dates_and_the_json_test() {
  let html = rendered(remote.Loaded(listing("2026-12-22T03:00:00Z")))
  assert string.contains(html, "How it was counted")
  assert string.contains(html, "541511, 541512, 541519, 513210, 518210")
  assert string.contains(html, "from 2021-10-01 to 2026-10-31")
  assert string.contains(html, "built on 2026-12-22")
  assert string.contains(html, "the rules of 1.")
  assert string.contains(html, "href=\"/api/open-candidates\"")
  assert !string.contains(html, "$")
}

pub fn the_shared_need_chip_opens_to_the_offices_that_buy_similar_work_test() {
  let plain = listing("2026-12-22T03:00:00Z")
  assert !string.contains(rendered(remote.Loaded(plain)), "<details")
  let assert [candidate] = plain.candidates
  let shared =
    open_candidates.Listing(..plain, candidates: [
      open_candidates.Candidate(
        ..candidate,
        signals: [#("shared_need", "3 other offices buy similar work")],
        buyers: [
          #("Test Office Two", "Department of Testing"),
          #("Test Office Four", "Department of Testing"),
        ],
      ),
    ])
  let html = rendered(remote.Loaded(shared))
  assert string.contains(html, "<details")
  assert string.contains(html, "3 other offices buy similar work")
  assert string.contains(html, "Test Office Two — Department of Testing")
  assert string.contains(html, "Test Office Four")
}

pub fn a_filter_that_matches_nothing_says_so_test() {
  let empty =
    open_candidates.Listing(
      ..listing_of("2026-12-22T03:00:00Z", 0),
      candidates: [],
    )
  let html =
    rendered_with(
      remote.Loaded(empty),
      open_source.Filters(
        agency: "Example Agency",
        signal: "long_hold",
        entry: "",
      ),
    )
  assert string.contains(html, "No contracts match these filters.")
  assert !string.contains(html, "Showing")
  // The filters stay, so the reader can widen them again.
  assert string.contains(html, "All agencies")
}
