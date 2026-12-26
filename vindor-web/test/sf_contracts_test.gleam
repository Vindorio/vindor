//// The San Francisco city software contracts screen: its path, and what
//// its view says for a small hand-made listing.

import gleam/string
import gleam/uri
import lustre/element
import remote
import route
import stats/sf_contracts
import vindor_core/api/sf_contracts as sf_contracts_api

fn parse(path: String) -> route.Route {
  let assert Ok(uri) = uri.parse(path)
  route.parse(uri)
}

pub fn the_sf_contracts_screen_survives_a_trip_through_its_url_test() {
  let screen = route.Stats(route.SfContracts)
  assert route.to_path(screen) == "/stats/sf-contracts"
  assert parse("/stats/sf-contracts") == screen
}

fn listing(as_of: String) -> sf_contracts_api.Listing {
  sf_contracts_api.Listing(
    as_of:,
    departments: ["Department of Technology", "Public Works"],
    total: 2,
    contracts: [
      sf_contracts_api.Contract(
        contract_no: "CON001",
        title: "Case management system",
        department: "Department of Technology",
        department_code: "DT",
        prime: "Example Software Co",
        team: [],
        term_start: "2022-01-01",
        term_end: "2027-01-01",
        authority: "Chapter 21.30",
        signals: [#("sole-source", "Sole source")],
      ),
      sf_contracts_api.Contract(
        contract_no: "CON002",
        title: "Permit tracking software",
        department: "Public Works",
        department_code: "PW",
        prime: "Another Co",
        team: ["Subcontractor Inc"],
        term_start: "2021-06-01",
        term_end: "2028-06-01",
        authority: "Chapter 21.1",
        signals: [],
      ),
    ],
  )
}

fn rendered(state: remote.Remote(sf_contracts_api.Listing)) -> String {
  rendered_with(state, sf_contracts.no_filters)
}

fn rendered_with(
  state: remote.Remote(sf_contracts_api.Listing),
  filters: sf_contracts.Filters,
) -> String {
  element.to_string(
    sf_contracts.view(
      state,
      filters,
      on_department: fn(department) { department },
      on_signal: fn(signal) { signal },
    ),
  )
}

pub fn the_list_shows_titles_departments_and_signal_chips_test() {
  let html = rendered(remote.Loaded(listing("2026-12-20")))
  assert string.contains(html, "San Francisco city software contracts")
  assert string.contains(html, "Case management system")
  assert string.contains(html, "Department of Technology")
  assert string.contains(html, "Sole source")
  assert string.contains(html, "Permit tracking software")
  assert string.contains(html, "Example Software Co")
  assert string.contains(html, "Subcontractor Inc")
  assert !string.contains(html, "$")
}

pub fn a_list_never_built_says_so_test() {
  let html = rendered(remote.Loaded(listing("")))
  assert string.contains(html, "t been built yet.")
  assert string.contains(html, "It is built each night from the contract data.")
}

pub fn a_failed_load_says_to_try_later_test() {
  let html = rendered(remote.Failed("boom"))
  assert string.contains(html, "Try again later.")
}

pub fn the_filters_ask_the_server_for_the_narrowed_list_test() {
  assert sf_contracts.path(sf_contracts.no_filters)
    == "/api/sf-contracts?limit=50"
  assert sf_contracts.path(sf_contracts.Filters(
      department: "Public Works",
      signal: "sole-source",
    ))
    == "/api/sf-contracts?limit=50&department=Public%20Works&signal=sole-source"
}
