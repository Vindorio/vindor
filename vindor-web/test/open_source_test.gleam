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
    total: 30,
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
      ),
    ],
  )
}

fn rendered(state: remote.Remote(open_candidates.Listing)) -> String {
  element.to_string(open_source.view(state))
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
