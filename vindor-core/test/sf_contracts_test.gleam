//// SF contracts: which supplier contracts are software work, and the three
//// signals (sole source, rebid soon, several departments) with their words.

import gleam/json
import vindor_core/api/sf_contracts as api_sf_contracts
import vindor_core/sf_contracts

const today = "2026-12-26"

pub fn a_chapter_21_30_contract_counts_as_software_test() {
  assert sf_contracts.is_software(
    "Chapter 21.30 (Sole Source)",
    "Janitorial supplies",
    "Mops and buckets",
  )
}

pub fn a_janitorial_contract_does_not_count_as_software_test() {
  assert !sf_contracts.is_software(
    "Chapter 21.1 (Competitive)",
    "Janitorial services",
    "Cleaning of city offices",
  )
}

pub fn a_contract_ending_in_a_year_carries_the_rebid_chip_test() {
  let found = sf_contracts.signals("", "2027-09-30", today, 1)
  assert found == [sf_contracts.RebidSoon(ends: "2027-09-30")]
}

pub fn a_sole_source_flag_of_x_carries_the_sole_source_chip_test() {
  let found = sf_contracts.signals("X", "", today, 1)
  assert found == [sf_contracts.SoleSource]
}

pub fn a_supplier_at_two_departments_carries_the_departments_chip_test() {
  let found = sf_contracts.signals("", "", today, 2)
  assert found == [sf_contracts.SeveralDepartments(count: 2)]
}

pub fn listing_round_trips_through_json_test() {
  let sent =
    api_sf_contracts.Listing(
      as_of: "2026-12-26",
      departments: ["Technology (TIS)", "Public Works (DPW)"],
      total: 1,
      contracts: [
        api_sf_contracts.Contract(
          contract_no: "CS12345",
          title: "Case management system",
          department: "Technology (TIS)",
          department_code: "TIS",
          prime: "Example Co",
          team: ["Example Subco"],
          term_start: "2022-01-01",
          term_end: "2027-09-30",
          authority: "Chapter 21.30 (Sole Source)",
          signals: [
            #("sole-source", "Sole source"),
            #("rebid-soon", "Ends in 6 to 18 months"),
          ],
        ),
      ],
    )
  let assert Ok(back) =
    sent
    |> api_sf_contracts.listing_to_json
    |> json.to_string
    |> json.parse(api_sf_contracts.listing_decoder())
  assert back == sent
}
