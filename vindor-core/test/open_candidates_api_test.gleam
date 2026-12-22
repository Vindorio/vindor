//// The open-candidates listing reads back as it was sent, on both targets.

import gleam/json
import vindor_core/api/open_candidates.{Candidate, Counts, Listing}

pub fn an_open_candidates_listing_reads_back_whole_test() {
  let sent =
    Listing(
      rules_version: "2026-12-22",
      data_from: "2021-10-01",
      data_to: "2026-10-31",
      built: "2026-12-22T11:15:00Z",
      counts: Counts(
        live_software: 47_216,
        not_competed: 9000,
        one_offer: 12_000,
        offices: 1430,
        rebid_soon: 19_466,
        two_or_more: 17_600,
      ),
      agencies: [
        #("Department of Health and Human Services (HHS)", 1),
        #("Department of Testing", 0),
      ],
      total: 1,
      candidates: [
        Candidate(
          piid: "75N98021C00001",
          office_code: "75N980",
          office_name: "NIH OD",
          agency: "Department of Health and Human Services (HHS)",
          text: "Case management system maintenance",
          uei: "EXAMPLEUEI01",
          company: "Example Co",
          naics: "541511",
          psc: "DA01",
          end_date: "2027-09-30",
          signals: [
            #("custom", "Custom software work (NAICS 541511)"),
            #("rebid_soon", "Ends 2027-09: rebid likely in 2027"),
          ],
          cited_entry: "",
          buyers: [
            #("NIH NCI", "Department of Health and Human Services (HHS)"),
            #("Test Office Two", "Department of Testing"),
          ],
        ),
      ],
    )
  let assert Ok(back) =
    sent
    |> open_candidates.listing_to_json
    |> json.to_string
    |> json.parse(open_candidates.listing_decoder())
  assert back == sent
}

pub fn an_empty_listing_reads_back_test() {
  let sent =
    Listing(
      rules_version: "2026-12-22",
      data_from: "",
      data_to: "",
      built: "",
      counts: Counts(0, 0, 0, 0, 0, 0),
      agencies: [],
      total: 0,
      candidates: [],
    )
  let assert Ok(back) =
    sent
    |> open_candidates.listing_to_json
    |> json.to_string
    |> json.parse(open_candidates.listing_decoder())
  assert back == sent
}
