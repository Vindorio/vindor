//// San Francisco supplier contracts: a Socrata row with every optional
//// field left out still decodes, no amount column ever reaches the table
//// or the pull, team lines fold into their contract, the departments
//// chip, and a failed pull keeps what was stored before.

import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/option.{None}
import gleam/string
import sqlight
import vindor/db
import vindor/sf_contracts

fn context() -> sqlight.Connection {
  let assert Ok(conn) = sqlight.open(":memory:")
  let assert Ok(Nil) = db.migrate(conn)
  conn
}

pub fn a_socrata_row_without_optional_fields_still_decodes_test() {
  let assert Ok(row) =
    json.parse("{\"contract_no\": \"CS-100\"}", sf_contracts.row_decoder())
  assert row.contract_no == "CS-100"
  assert row.title == ""
  assert row.term_start == ""
  assert row.term_end == ""
  assert row.department == ""
  assert row.sole_source == False
}

pub fn the_sf_contracts_table_has_no_amount_columns_test() {
  let conn = context()
  let assert Ok(columns) =
    sqlight.query(
      "select name from pragma_table_info('sf_contracts')",
      on: conn,
      with: [],
      expecting: decode.at([0], decode.string),
    )
  assert !list.any(columns, fn(name) { string.contains(name, "amt") })
  assert columns != []
}

pub fn the_sf_pull_never_asks_for_an_amount_column_test() {
  assert !string.contains(sf_contracts.select_fields(), "amt")
  let url =
    sf_contracts.page_url(
      "https://data.sf.gov/resource/cqi5-hm2d.json",
      "2026-12-26",
      0,
    )
  assert string.contains(url, "%24select") || string.contains(url, "$select")
  assert !string.contains(url, "amt")
}

fn software_row(
  contract_no: String,
  constituent: String,
  supplier: String,
  department: String,
) -> sf_contracts.Row {
  sf_contracts.Row(
    contract_no:,
    title: "Software license",
    term_start: "2026-01-01",
    term_end: "2027-06-30",
    contract_type: "",
    authority: "",
    department_code: "",
    department:,
    prime_contractor: "Acme Software",
    supplier:,
    lbe_status: "",
    constituent:,
    scope: "",
    sole_source: False,
    software: True,
  )
}

pub fn subcontractor_lines_fold_into_their_contract_row_test() {
  let conn = context()
  let rows = [
    software_row("CS-200", "Prime Contractor", "Acme Software", "ADM"),
    software_row("CS-200", "Subcontractor", "Sub One", "ADM"),
    software_row("CS-200", "Subcontractor", "Sub Two", "ADM"),
  ]
  let assert Ok(Nil) = sf_contracts.store(conn, rows, "2026-12-01")
  let assert Ok(listing) =
    sf_contracts.listing(conn, "2026-12-26", None, None, 50, 0)
  assert listing.total == 1
  let assert [contract] = listing.contracts
  assert contract.prime == "Acme Software"
  assert list.sort(contract.team, string.compare) == ["Sub One", "Sub Two"]
}

pub fn a_supplier_at_two_departments_carries_the_departments_chip_test() {
  let conn = context()
  let rows = [
    software_row("CS-300", "Prime Contractor", "Acme Software", "ADM"),
    software_row("CS-301", "Prime Contractor", "Acme Software", "DPW"),
  ]
  let assert Ok(Nil) = sf_contracts.store(conn, rows, "2026-12-01")
  let assert Ok(listing) =
    sf_contracts.listing(conn, "2026-12-26", None, None, 50, 0)
  assert listing.total == 2
  assert list.all(listing.contracts, fn(c) {
    list.any(c.signals, fn(s) { s.0 == "several-departments" })
  })
}

pub fn a_failed_pull_keeps_the_contracts_stored_before_test() {
  let conn = context()
  let rows = [
    software_row("CS-400", "Prime Contractor", "Acme Software", "ADM"),
  ]
  let assert Ok(Nil) = sf_contracts.store(conn, rows, "2026-12-01")
  let assert Error(_) = sf_contracts.pull("http://127.0.0.1:9/x", "2026-12-26")
  let assert Ok(listing) =
    sf_contracts.listing(conn, "2026-12-26", None, None, 50, 0)
  assert listing.total == 1
}
