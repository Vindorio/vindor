//// TxDOT bid tabulations: the pull into SQLite and the pages built on it.
////
//// A letting is a controlling CCSJ on the day it was let; a bid is a letting
//// and a rank. One aggregate query returns a row per bid (two for a joint
//// bid, which lists two vendor names under one rank).

import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/db
import vindor/stats/http
import vindor/stats/store.{Finding}
import vindor_core/clock
import vindor_core/stats/catalog
import vindor_core/stats/doc.{
  type Document, Basis, Column, Columns, Count, Definition, Document, Excluded,
  Range, Ranges, Ratio, Share, Table, Tile, Words,
}
import vindor_core/stats/math
import vindor_core/stats/papers

pub const source_id = "txdot-bid-tabs"

pub const endpoint = "https://data.texas.gov/resource/de7b-7dna.json"

/// How to fetch it, shown on a page that has no data yet.
pub const how_to_load = "Run `make stats-data` in the project folder. The first run takes about three minutes; later runs fetch only the months that changed."

// --- the pull -------------------------------------------------------------------

/// One row of the aggregate query: a vendor's name on a bid.
pub type BidRow {
  BidRow(
    ccsj: String,
    /// The day, as YYYY-MM-DD.
    let_date: String,
    rank: Int,
    vendor: String,
    total: Float,
    estimate: Float,
    item_rows: Int,
    item_sum: Float,
    county: String,
    district: String,
    project_type: String,
    project_class: String,
  )
}

/// One row per bidder and letting. The engineer's estimate rows (rank EE) are
/// left out: every bidder row carries the contract's sealed estimate.
pub fn bid_query() -> List(#(String, String)) {
  [
    #(
      "$select",
      "controlling_project_id_ccsj as ccsj,"
        <> "project_actual_let_date as let_date,"
        <> "bid_rank_sequence_number as rank,"
        <> "vendor_name,"
        <> "max(bid_total_amount) as total,"
        <> "max(sealed_engineer_s_estimate) as estimate,"
        <> "count(*) as item_rows,"
        <> "sum(bid_item_quantity*bid_item_unit_price_amount) as item_sum,"
        <> "max(county) as county,"
        <> "max(district_division) as district,"
        <> "max(project_type) as project_type,"
        <> "max(project_classification) as project_class",
    ),
    #("$where", "bid_rank_sequence_number != 'EE'"),
    #(
      "$group",
      "controlling_project_id_ccsj,project_actual_let_date,"
        <> "bid_rank_sequence_number,vendor_name",
    ),
    #(
      "$order",
      "controlling_project_id_ccsj,project_actual_let_date,"
        <> "bid_rank_sequence_number",
    ),
    #("$limit", "50000"),
  ]
}

/// Socrata sends numbers as text and leaves out keys that are null.
pub fn number() -> decode.Decoder(Float) {
  decode.one_of(decode.float, [
    decode.int |> decode.map(int.to_float),
    decode.string
      |> decode.then(fn(text) {
        case float.parse(text), int.parse(text) {
          Ok(x), _ -> decode.success(x)
          _, Ok(n) -> decode.success(int.to_float(n))
          _, _ -> decode.failure(0.0, "a number")
        }
      }),
  ])
}

fn bid_row_decoder() -> decode.Decoder(BidRow) {
  use ccsj <- decode.field("ccsj", decode.string)
  use let_date <- decode.field("let_date", decode.string)
  use rank <- decode.field("rank", number())
  use vendor <- decode.optional_field("vendor_name", "", decode.string)
  use total <- decode.optional_field("total", 0.0, number())
  use estimate <- decode.optional_field("estimate", 0.0, number())
  use item_rows <- decode.optional_field("item_rows", 0.0, number())
  use item_sum <- decode.optional_field("item_sum", 0.0, number())
  use county <- decode.optional_field("county", "", decode.string)
  use district <- decode.optional_field("district", "", decode.string)
  use project_type <- decode.optional_field("project_type", "", decode.string)
  use project_class <- decode.optional_field("project_class", "", decode.string)
  decode.success(BidRow(
    ccsj:,
    let_date: string.slice(let_date, 0, 10),
    rank: float.round(rank),
    vendor:,
    total:,
    estimate:,
    item_rows: float.round(item_rows),
    item_sum:,
    county:,
    district:,
    project_type:,
    project_class:,
  ))
}

pub fn parse_bids(body: String) -> Result(List(BidRow), String) {
  json.parse(body, decode.list(bid_row_decoder()))
  |> result.map_error(fn(e) {
    "the bid rows did not decode: " <> string.inspect(e)
  })
}

pub type Pulled {
  Pulled(lettings: Int, bids: Int, findings: Int)
}

/// Fetch every bid and replace what is stored.
pub fn pull_bids(conn: Connection) -> Result(Pulled, String) {
  use reply <- result.try(http.get(endpoint, bid_query()))
  use rows <- result.try(parse_bids(reply.body))
  store_bids(conn, rows, clock.now(), reply.last_modified)
}

type Bid {
  Bid(
    ccsj: String,
    let_date: String,
    rank: Int,
    vendors: List(String),
    total: Float,
    item_rows: Int,
    item_sum: Float,
  )
}

/// Write the rows: bids, lettings, and what looked wrong on the way. If the
/// source suddenly returns under a fifth of what is stored, nothing is
/// replaced: that is an outage, not a change.
pub fn store_bids(
  conn: Connection,
  rows: List(BidRow),
  fetched_at: String,
  source_modified: String,
) -> Result(Pulled, String) {
  let bids =
    rows
    |> list.group(fn(r) { #(r.ccsj, r.let_date, r.rank) })
    |> dict.values
    |> list.filter_map(fn(group) {
      use first <- result.try(list.first(group))
      Ok(Bid(
        ccsj: first.ccsj,
        let_date: first.let_date,
        rank: first.rank,
        vendors: list.map(group, fn(r) { r.vendor })
          |> list.sort(string.compare),
        total: list.fold(group, 0.0, fn(top, r) { float.max(top, r.total) }),
        item_rows: list.fold(group, 0, fn(top, r) { int.max(top, r.item_rows) }),
        item_sum: list.fold(group, 0.0, fn(top, r) {
          float.max(top, r.item_sum)
        }),
      ))
    })
  let lettings = list.group(rows, fn(r) { #(r.ccsj, r.let_date) })
  let stored = db.scalar(conn, "select count(*) from txdot_bid", [])
  let fetched = list.length(bids)
  case fetched * 5 < stored {
    True ->
      Error(
        "the source returned "
        <> int.to_string(fetched)
        <> " bids and "
        <> int.to_string(stored)
        <> " are stored: kept what was stored",
      )
    False -> {
      db.transaction(conn, fn() {
        let _ = sqlight.exec("delete from txdot_bid", conn)
        let _ = sqlight.exec("delete from txdot_letting", conn)
        list.each(bids, fn(b) {
          sqlight.query(
            "insert into txdot_bid
               (ccsj, let_date, rank, vendors, total, item_rows, item_sum)
             values (?, ?, ?, ?, ?, ?, ?)",
            on: conn,
            with: [
              sqlight.text(b.ccsj),
              sqlight.text(b.let_date),
              sqlight.int(b.rank),
              sqlight.text(json.to_string(json.array(b.vendors, json.string))),
              sqlight.float(b.total),
              sqlight.int(b.item_rows),
              sqlight.float(b.item_sum),
            ],
            expecting: decode.success(Nil),
          )
        })
        dict.each(lettings, fn(key, group) {
          let assert [first, ..] = group
          let ranks =
            list.map(group, fn(r) { r.rank }) |> list.unique |> list.length
          sqlight.query(
            "insert into txdot_letting
               (ccsj, let_date, county, district, project_type, project_class,
                estimate, bids)
             values (?, ?, ?, ?, ?, ?, ?, ?)",
            on: conn,
            with: [
              sqlight.text(key.0),
              sqlight.text(key.1),
              sqlight.text(first.county),
              sqlight.text(first.district),
              sqlight.text(first.project_type),
              sqlight.text(first.project_class),
              sqlight.float(
                list.fold(group, 0.0, fn(top, r) { float.max(top, r.estimate) }),
              ),
              sqlight.int(ranks),
            ],
            expecting: decode.success(Nil),
          )
        })
        store.set_meta(conn, "txdot_bids_fetched_at", fetched_at)
        store.set_meta(conn, "txdot_bids_source_modified", source_modified)
      })
      let findings = bid_findings(bids)
      store.replace_findings(conn, source_id, findings)
      Ok(Pulled(
        lettings: dict.size(lettings),
        bids: fetched,
        findings: list.length(findings),
      ))
    }
  }
}

/// A bid's item rows should add up to its stated total. Rounding each line
/// to the cent leaves pennies, so only a gap over a dollar counts.
fn consistent(bid: Bid) -> Bool {
  float.absolute_value(bid.item_sum -. bid.total) <=. 1.0
}

fn bid_findings(bids: List(Bid)) -> List(store.Finding) {
  let inconsistent = list.count(bids, fn(b) { !consistent(b) })
  let joint = list.count(bids, fn(b) { list.length(b.vendors) > 1 })
  let out_of_order =
    bids
    |> list.group(fn(b) { #(b.ccsj, b.let_date) })
    |> dict.values
    |> list.count(fn(group) {
      let by_rank =
        list.sort(group, fn(a, b) { int.compare(a.rank, b.rank) })
        |> list.map(fn(b) { b.total })
      by_rank != list.sort(by_rank, float.compare)
    })
  [
    #(
      "txdot-item-sum",
      "",
      inconsistent,
      "Bids whose item rows do not add up to the stated total",
      "Quantity times unit price over the bid's rows differs from bid_total_amount by more than $1. The pages use TxDOT's stated total. In most, the gap is the bid's rows priced per day.",
    ),
    #(
      "txdot-joint-bids",
      "",
      joint,
      "Joint bids",
      "Two vendor names share one rank. They are counted as one bid.",
    ),
    #(
      "txdot-rank-order",
      "winners-curse",
      out_of_order,
      "Lettings where rank order is not price order",
      "The lowest total is not rank 1. The pages sort by total, so \"low bid\" here may not be the awarded bid.",
    ),
  ]
  |> list.filter(fn(f) { f.2 > 0 })
  |> list.map(fn(f) {
    Finding(
      id: f.0,
      problem: f.1,
      title: f.3,
      reason: f.4,
      source: source_id,
      count: f.2,
    )
  })
}

// --- reading it back -------------------------------------------------------------

/// A letting as the pages need it: its estimate and its bid totals, ascending.
pub type Letting {
  Letting(ccsj: String, let_date: String, estimate: Float, totals: List(Float))
}

pub fn lettings(conn: Connection) -> List(Letting) {
  sqlight.query(
    "select b.ccsj, b.let_date, l.estimate, b.total
     from txdot_bid b join txdot_letting l using (ccsj, let_date)
     order by b.ccsj, b.let_date, b.total",
    on: conn,
    with: [],
    expecting: {
      use ccsj <- decode.field(0, decode.string)
      use let_date <- decode.field(1, decode.string)
      use estimate <- decode.field(2, real())
      use total <- decode.field(3, real())
      decode.success(#(ccsj, let_date, estimate, total))
    },
  )
  |> result.unwrap([])
  |> list.chunk(fn(row) { #(row.0, row.1) })
  |> list.filter_map(fn(group) {
    use first <- result.try(list.first(group))
    Ok(Letting(
      ccsj: first.0,
      let_date: first.1,
      estimate: first.2,
      totals: list.map(group, fn(row) { row.3 }),
    ))
  })
}

/// SQLite hands back a whole-number real as an integer.
pub fn real() -> decode.Decoder(Float) {
  decode.one_of(decode.float, [decode.int |> decode.map(int.to_float)])
}

fn basis(conn: Connection, all: List(Letting), excluded: List(doc.Excluded)) {
  let bids = list.fold(all, 0, fn(n, l) { n + list.length(l.totals) })
  let dates = list.map(all, fn(l) { l.let_date }) |> list.sort(string.compare)
  let span = case list.first(dates), list.last(dates) {
    Ok(first), Ok(last) -> ", let " <> first <> " to " <> last
    _, _ -> ""
  }
  Basis(
    source: source_id,
    rows: thousands(bids)
      <> " bids in "
      <> thousands(list.length(all))
      <> " lettings"
      <> span,
    fetched_at: store.meta(conn, "txdot_bids_fetched_at") |> option.unwrap(""),
    source_modified: store.meta(conn, "txdot_bids_source_modified")
      |> option.unwrap(""),
    excluded:,
  )
}

pub fn lettings_word(n: Int) -> String {
  case n {
    1 -> "letting"
    _ -> "lettings"
  }
}

pub fn thousands(n: Int) -> String {
  case n < 1000 {
    True -> int.to_string(n)
    False ->
      thousands(n / 1000)
      <> ","
      <> string.pad_start(int.to_string(n % 1000), 3, "0")
  }
}

pub fn deferrals(slug: String) -> List(catalog.Review) {
  catalog.reviews()
  |> list.filter(fn(r) { r.problem == slug })
}

/// A page whose data is not there yet: the question, how it will be
/// computed, the sources and what is deferred, but no numbers.
pub fn without_data(
  slug: String,
  title: String,
  question: String,
  state: doc.State,
  definitions: List(doc.Definition),
) -> Document {
  Document(
    slug:,
    title:,
    question:,
    state:,
    basis: None,
    tiles: [],
    figures: [],
    tables: [],
    definitions:,
    references: [],
    matches: [],
    readings: [],
    sources: catalog.for_problem(slug),
    deferred: deferrals(slug),
  )
}

// --- page 1: winner's curse --------------------------------------------------------

const winners_title = "Winner's curse"

const winners_question = "How much do winners leave on the table, and does it change with the number of bidders?"

fn winners_definitions() -> List(doc.Definition) {
  [
    Definition(
      term: "Letting",
      formula: "One contract put out to bid on one day.",
      columns: ["controlling_project_id_ccsj", "project_actual_let_date"],
      note: "",
    ),
    Definition(
      term: "Bid total",
      formula: "TxDOT's stated total for one bidder on the whole contract.",
      columns: ["bid_total_amount", "bid_rank_sequence_number"],
      note: "",
    ),
    Definition(
      term: "Money left on the table",
      formula: "(b2 − b1) ÷ b1, where b1 and b2 are the two lowest bid totals in a letting.",
      columns: ["bid_total_amount"],
      note: "Lettings with one bid have no second bid and are left out.",
    ),
    Definition(
      term: "Low bid ÷ estimate",
      formula: "b1 ÷ E, where E is the sealed engineer's estimate for the contract.",
      columns: ["bid_total_amount", "sealed_engineer_s_estimate"],
      note: "Below 1 means the low bid came in under the estimate.",
    ),
    Definition(
      term: "Band and dot",
      formula: "The band runs from the 25th to the 75th percentile of the lettings in that group; the dot is the median.",
      columns: [],
      note: "",
    ),
  ]
}

/// "1" … "10", then "11+": enough lettings in each group to summarise.
fn bidder_group(n: Int) -> Int {
  int.min(n, 11)
}

fn group_label(group: Int) -> String {
  case group {
    11 -> "11+"
    n -> int.to_string(n)
  }
}

pub fn winners_curse(conn: Connection) -> Document {
  let slug = "winners-curse"
  case lettings(conn) {
    [] ->
      without_data(
        slug,
        winners_title,
        winners_question,
        doc.NoData(how: how_to_load),
        winners_definitions(),
      )
    all -> {
      let count = list.length(all)
      let sizes = list.map(all, fn(l) { list.length(l.totals) })
      let bids = int.sum(sizes)
      let one_bid = list.count(sizes, fn(n) { n == 1 })
      let left = list.filter_map(all, fn(l) { math.money_left(l.totals) })
      let no_estimate = list.count(all, fn(l) { l.estimate <=. 0.0 })
      let low_ratio = fn(l: Letting) {
        case l.totals, l.estimate >. 0.0 {
          [b1, ..], True -> Ok(b1 /. l.estimate)
          _, _ -> Error(Nil)
        }
      }
      let ratios = list.filter_map(all, low_ratio)

      // Lettings by number of bids: 1 … 15, then 16 and over.
      let by_count =
        math.upto(1, 16)
        |> list.map(fn(n) {
          let label = case n {
            16 -> "16+"
            _ -> int.to_string(n)
          }
          let lettings = case n {
            16 -> list.count(sizes, fn(size) { size >= 16 })
            _ -> list.count(sizes, fn(size) { size == n })
          }
          #(label, int.to_float(lettings))
        })

      // Money left, in bins two points wide up to 30%, then the rest.
      let edges =
        math.upto(0, 15) |> list.map(fn(i) { int.to_float(i) *. 0.02 })
      let left_bins =
        list.zip(edges, math.histogram(left, edges))
        |> list.map(fn(bin) {
          let start = float.round(bin.0 *. 100.0)
          let label = case start {
            30 -> "30%+"
            _ -> int.to_string(start) <> "–" <> int.to_string(start + 2) <> "%"
          }
          #(label, int.to_float(bin.1))
        })

      let groups =
        list.group(all, fn(l) { bidder_group(list.length(l.totals)) })
      let group_rows =
        dict.to_list(groups)
        |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
      let band = fn(label: String, values: List(Float)) {
        case
          math.quantile(values, 0.25),
          math.median(values),
          math.quantile(values, 0.75)
        {
          Ok(low), Ok(mid), Ok(high) ->
            Ok(Range(label:, low:, mid:, high:, n: list.length(values)))
          _, _, _ -> Error(Nil)
        }
      }
      let ratio_bands =
        list.filter_map(group_rows, fn(g) {
          band(group_label(g.0), list.filter_map(g.1, low_ratio))
        })
      let left_bands =
        list.filter_map(group_rows, fn(g) {
          band(
            group_label(g.0),
            list.filter_map(g.1, fn(l) { math.money_left(l.totals) }),
          )
        })

      let median_or = fn(values: List(Float), make: fn(Float) -> doc.Value) {
        case math.median(values) {
          Ok(x) -> make(x)
          Error(Nil) -> Words("—")
        }
      }
      let table_rows =
        list.map(group_rows, fn(g) {
          [
            doc.cell(Words(group_label(g.0))),
            doc.cell(Count(list.length(g.1))),
            doc.cell(median_or(list.filter_map(g.1, low_ratio), Ratio)),
            doc.cell(median_or(
              list.filter_map(g.1, fn(l) { math.money_left(l.totals) }),
              Share,
            )),
          ]
        })

      Document(
        slug:,
        title: winners_title,
        question: winners_question,
        state: doc.Live,
        basis: Some(
          basis(conn, all, [
            Excluded(
              count: one_bid,
              why: lettings_word(one_bid)
                <> " with one bid: no second bid, so no money left on the table",
            ),
            Excluded(
              count: no_estimate,
              why: lettings_word(no_estimate)
                <> " with no engineer's estimate: no low bid ÷ estimate",
            ),
          ]),
        ),
        tiles: [
          Tile(
            label: "Lettings",
            value: Count(count),
            sub: "contracts that drew at least one bid",
          ),
          Tile(
            label: "Bids",
            value: Count(bids),
            sub: case math.median(list.map(sizes, int.to_float)) {
              Ok(m) ->
                "median " <> int.to_string(float.round(m)) <> " per letting"
              Error(Nil) -> ""
            },
          ),
          Tile(
            label: "Money left on the table",
            value: median_or(left, Share),
            sub: "median gap between the two lowest bids, over "
              <> thousands(list.length(left))
              <> " lettings",
          ),
          Tile(
            label: "Low bid ÷ estimate",
            value: median_or(ratios, Ratio),
            sub: "median; under 1 is below the engineer's estimate",
          ),
          Tile(
            label: "One bid only",
            value: Share(int.to_float(one_bid) /. int.to_float(count)),
            sub: thousands(one_bid) <> " lettings had no competing bid",
          ),
        ],
        figures: [
          Columns(
            title: "Lettings by number of bids",
            x_label: "Bids received",
            y_label: "Lettings",
            unit: doc.Counts,
            bars: by_count,
            expected: [],
            expected_label: "",
            note: "",
          ),
          Columns(
            title: "Money left on the table",
            x_label: "Gap above the low bid",
            y_label: "Lettings",
            unit: doc.Counts,
            bars: left_bins,
            expected: [],
            expected_label: "",
            note: "How far the second-lowest bid sits above the lowest, as a share of the lowest.",
          ),
          Ranges(
            title: "Low bid against the estimate, by number of bids",
            x_label: "Bids received",
            y_label: "Low bid ÷ estimate",
            unit: doc.Ratios,
            rows: ratio_bands,
            reference: Some(#(1.0, "Engineer's estimate")),
            note: "",
          ),
          Ranges(
            title: "Money left on the table, by number of bids",
            x_label: "Bids received",
            y_label: "Gap to the second-lowest bid",
            unit: doc.Shares,
            rows: left_bands,
            reference: None,
            note: "",
          ),
        ],
        tables: [
          Table(
            title: "By number of bids",
            columns: [
              Column("Bids received", False),
              Column("Lettings", True),
              Column("Median low bid ÷ estimate", True),
              Column("Median money left", True),
            ],
            rows: table_rows,
            note: "",
          ),
        ],
        definitions: winners_definitions(),
        references: papers.winners_curse(),
        matches: [],
        readings: [],
        sources: catalog.for_problem(slug),
        deferred: deferrals(slug),
      )
    }
  }
}
