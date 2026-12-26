//// San Francisco city supplier contracts: the pull from DataSF's Socrata
//// endpoint, storing it, and reading it back for GET /api/sf-contracts
//// (`vindor_core/api/sf_contracts`). The rules on whether a contract is
//// software work, and what signals it shows, are `vindor_core/sf_contracts`.
////
//// The dataset also carries agreed_amt, consumed_amt, pmt_amt and
//// remaining_amt. None of those are ever asked for: `select_fields` lists
//// every field this module reads, and it has no amount in it.

import gleam/dict
import gleam/dynamic/decode
import gleam/http/request
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string
import gleam/uri
import sqlight.{type Connection}
import vindor/db
import vindor/stats/http
import vindor_core/api/sf_contracts as sf_contracts_api
import vindor_core/sf_contracts as core

/// How many rows one page of the Socrata query asks for, and so the fewest
/// a page can return and still mean there is another page to fetch.
pub const page_size = 50_000

/// One row of the dataset, as read back (strings default to "" when
/// Socrata leaves the field out).
pub type Row {
  Row(
    contract_no: String,
    title: String,
    term_start: String,
    term_end: String,
    contract_type: String,
    authority: String,
    department_code: String,
    department: String,
    prime_contractor: String,
    supplier: String,
    lbe_status: String,
    constituent: String,
    scope: String,
    sole_source: Bool,
    software: Bool,
  )
}

/// The exact `$select` list: every field this module reads, and no amount.
pub fn select_fields() -> String {
  "contract_no,contract_title,term_start_date,term_end_date,contract_type,"
  <> "purchasing_authority,department_code,department,prime_contractor,"
  <> "project_team_supplier,project_team_lbe_status,"
  <> "project_team_constituent,scope_of_work,sole_source_flg,data_as_of"
}

/// The query for one page: live contracts only (`term_end_date` at or
/// after `today`), ordered by contract number, `page_size` rows at `offset`.
fn page_query(today: String, offset: Int) -> List(#(String, String)) {
  [
    #("$select", select_fields()),
    #("$where", "term_end_date >= '" <> today <> "T00:00:00'"),
    #("$order", "contract_no"),
    #("$limit", int.to_string(page_size)),
    #("$offset", int.to_string(offset)),
  ]
}

/// `page_query` as a full URL, the way `stats/http.get` would send it.
pub fn page_url(base: String, today: String, offset: Int) -> String {
  let query = page_query(today, offset)
  case request.to(base) {
    Ok(req) -> request.set_query(req, query) |> request.to_uri |> uri.to_string
    Error(Nil) -> base <> "?" <> uri.query_to_string(query)
  }
}

/// Socrata sends "X" for the sole-source flag, and leaves a field out of
/// the row entirely when it is null.
pub fn row_decoder() -> decode.Decoder(Row) {
  use contract_no <- decode.optional_field("contract_no", "", decode.string)
  use title <- decode.optional_field("contract_title", "", decode.string)
  use term_start <- decode.optional_field("term_start_date", "", decode.string)
  use term_end <- decode.optional_field("term_end_date", "", decode.string)
  use contract_type <- decode.optional_field("contract_type", "", decode.string)
  use authority <- decode.optional_field(
    "purchasing_authority",
    "",
    decode.string,
  )
  use department_code <- decode.optional_field(
    "department_code",
    "",
    decode.string,
  )
  use department <- decode.optional_field("department", "", decode.string)
  use prime_contractor <- decode.optional_field(
    "prime_contractor",
    "",
    decode.string,
  )
  use supplier <- decode.optional_field(
    "project_team_supplier",
    "",
    decode.string,
  )
  use lbe_status <- decode.optional_field(
    "project_team_lbe_status",
    "",
    decode.string,
  )
  use constituent <- decode.optional_field(
    "project_team_constituent",
    "",
    decode.string,
  )
  use scope <- decode.optional_field("scope_of_work", "", decode.string)
  use sole_source_flg <- decode.optional_field(
    "sole_source_flg",
    "",
    decode.string,
  )
  decode.success(Row(
    contract_no:,
    title:,
    term_start: string.slice(term_start, 0, 10),
    term_end: string.slice(term_end, 0, 10),
    contract_type:,
    authority:,
    department_code:,
    department:,
    prime_contractor:,
    supplier:,
    lbe_status:,
    constituent:,
    scope:,
    sole_source: string.trim(sole_source_flg) == "X",
    software: core.is_software(authority, title, scope),
  ))
}

fn parse_page(body: String) -> Result(List(Row), String) {
  json.parse(body, decode.list(row_decoder()))
  |> result.map_error(fn(e) {
    "the sf contracts rows did not decode: " <> string.inspect(e)
  })
}

/// The newest `data_as_of` any row on a page carries, or `before` when the
/// page has none (or does not decode at all, which `parse_page` would
/// already have failed on).
fn page_as_of(body: String, before: String) -> String {
  let as_of_decoder = {
    use as_of <- decode.optional_field("data_as_of", "", decode.string)
    decode.success(as_of)
  }
  case json.parse(body, decode.list(as_of_decoder)) {
    Ok(values) ->
      list.fold(values, before, fn(top, v) {
        case string.compare(v, top) {
          order.Gt -> v
          _ -> top
        }
      })
    Error(_) -> before
  }
}

/// Fetch every live SF contract, one page at a time, decoding each page
/// fully before the next is asked for. Returns the rows and the latest
/// `data_as_of` seen.
pub fn pull(
  base: String,
  today: String,
) -> Result(#(List(Row), String), String) {
  pull_from(base, today, 0, [], "")
}

fn pull_from(
  base: String,
  today: String,
  offset: Int,
  found: List(Row),
  as_of: String,
) -> Result(#(List(Row), String), String) {
  use reply <- result.try(http.get(base, page_query(today, offset)))
  use rows <- result.try(parse_page(reply.body))
  let as_of = page_as_of(reply.body, as_of)
  let found = list.append(found, rows)
  case list.length(rows) < page_size {
    True -> Ok(#(found, as_of))
    False -> pull_from(base, today, offset + page_size, found, as_of)
  }
}

/// Replace every stored row with `rows`, and record `as_of` under
/// `sf_contracts_as_of` in `settings`. One transaction: a failure leaves
/// what was stored before.
pub fn store(
  conn: Connection,
  rows: List(Row),
  as_of: String,
) -> Result(Nil, sqlight.Error) {
  use _ <- result.try(sqlight.exec("begin immediate", conn))
  let written = {
    use _ <- result.try(sqlight.exec("delete from sf_contracts", conn))
    use _ <- result.try(
      list.try_each(rows, fn(row) {
        sqlight.query(
          "insert into sf_contracts
             (contract_no, title, term_start, term_end, contract_type,
              authority, department_code, department, prime_contractor,
              supplier, lbe_status, constituent, scope, sole_source, software)
           values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
          on: conn,
          with: [
            sqlight.text(row.contract_no),
            sqlight.text(row.title),
            sqlight.text(row.term_start),
            sqlight.text(row.term_end),
            sqlight.text(row.contract_type),
            sqlight.text(row.authority),
            sqlight.text(row.department_code),
            sqlight.text(row.department),
            sqlight.text(row.prime_contractor),
            sqlight.text(row.supplier),
            sqlight.text(row.lbe_status),
            sqlight.text(row.constituent),
            sqlight.text(row.scope),
            sqlight.bool(row.sole_source),
            sqlight.bool(row.software),
          ],
          expecting: decode.success(Nil),
        )
      }),
    )
    sqlight.query(
      "insert into settings (key, value) values ('sf_contracts_as_of', ?1)
       on conflict (key) do update set value = excluded.value",
      on: conn,
      with: [sqlight.text(as_of)],
      expecting: decode.success(Nil),
    )
  }
  case written {
    Ok(_) -> sqlight.exec("commit", conn)
    Error(e) -> {
      let _ = sqlight.exec("rollback", conn)
      Error(e)
    }
  }
}

/// One software contract's stored rows, folded into one: the "Prime
/// Contractor" line (or the first line, when none is marked that), and the
/// other lines' suppliers, each once, as `team`.
fn fold_contract(rows: List(Row)) -> #(Row, List(String)) {
  let assert [first, ..] = rows
  let prime =
    list.find(rows, fn(r) { string.trim(r.constituent) == "Prime Contractor" })
    |> result.unwrap(first)
  let team =
    list.filter(rows, fn(r) { r.supplier != prime.supplier })
    |> list.map(fn(r) { r.supplier })
    |> list.unique
  #(prime, team)
}

/// Software contracts, soonest-ending first, for GET /api/sf-contracts.
/// `department` and `signal` filter; `today` is YYYY-MM-DD.
pub fn listing(
  conn: Connection,
  today: String,
  department: Option(String),
  signal: Option(String),
  limit: Int,
  offset: Int,
) -> Result(sf_contracts_api.Listing, sqlight.Error) {
  use all <- result.try(software_rows(conn))
  let by_contract =
    list.group(all, fn(r) { r.contract_no })
    |> dict.map_values(fn(_, rows) { fold_contract(rows) })
    |> dict.values
  let supplier_departments =
    list.group(all, fn(r) { r.prime_contractor })
    |> dict.map_values(fn(_, rows) {
      list.map(rows, fn(r) { r.department }) |> list.unique |> list.length
    })
  let contracts =
    by_contract
    |> list.map(fn(pair) {
      let #(prime, team) = pair
      let departments =
        dict.get(supplier_departments, prime.prime_contractor)
        |> result.unwrap(1)
      let signals =
        core.signals(
          case prime.sole_source {
            True -> "X"
            False -> ""
          },
          prime.term_end,
          today,
          departments,
        )
        |> list.map(fn(s) { #(core.code(s), core.words(s)) })
      sf_contracts_api.Contract(
        contract_no: prime.contract_no,
        title: prime.title,
        department: prime.department,
        department_code: prime.department_code,
        prime: prime.prime_contractor,
        team:,
        term_start: prime.term_start,
        term_end: prime.term_end,
        authority: prime.authority,
        signals:,
      )
    })
    |> list.filter(fn(c) {
      case department {
        Some(d) -> c.department == d
        None -> True
      }
    })
    |> list.filter(fn(c) {
      case signal {
        Some(code) -> list.any(c.signals, fn(s) { s.0 == code })
        None -> True
      }
    })
    |> list.sort(fn(a, b) {
      case string.compare(a.term_end, b.term_end) {
        order.Eq -> string.compare(a.contract_no, b.contract_no)
        other -> other
      }
    })
  let departments_shown =
    list.map(all, fn(r) { r.department })
    |> list.unique
    |> list.sort(string.compare)
  let total = list.length(contracts)
  let page =
    contracts
    |> list.drop(int.max(offset, 0))
    |> list.take(limit)
  let as_of = db.setting(conn, "sf_contracts_as_of", "")
  Ok(sf_contracts_api.Listing(
    as_of:,
    departments: departments_shown,
    total:,
    contracts: page,
  ))
}

fn software_rows(conn: Connection) -> Result(List(Row), sqlight.Error) {
  sqlight.query(
    "select contract_no, title, term_start, term_end, contract_type,
       authority, department_code, department, prime_contractor, supplier,
       lbe_status, constituent, scope, sole_source, software
     from sf_contracts where software = 1",
    on: conn,
    with: [],
    expecting: {
      use contract_no <- decode.field(0, decode.string)
      use title <- decode.field(1, decode.string)
      use term_start <- decode.field(2, decode.string)
      use term_end <- decode.field(3, decode.string)
      use contract_type <- decode.field(4, decode.string)
      use authority <- decode.field(5, decode.string)
      use department_code <- decode.field(6, decode.string)
      use department <- decode.field(7, decode.string)
      use prime_contractor <- decode.field(8, decode.string)
      use supplier <- decode.field(9, decode.string)
      use lbe_status <- decode.field(10, decode.string)
      use constituent <- decode.field(11, decode.string)
      use scope <- decode.field(12, decode.string)
      use sole_source <- decode.field(13, decode.int)
      use software <- decode.field(14, decode.int)
      decode.success(Row(
        contract_no:,
        title:,
        term_start:,
        term_end:,
        contract_type:,
        authority:,
        department_code:,
        department:,
        prime_contractor:,
        supplier:,
        lbe_status:,
        constituent:,
        scope:,
        sole_source: sole_source == 1,
        software: software == 1,
      ))
    },
  )
}
