//// The pages built on TxDOT bids beyond the first: bid rigging screens,
//// unbalanced bidding, and one letting in full.
////
//// Every number here describes the data. None is a verdict: no cutoff says
//// which letting or bid is suspicious, and the tables name lettings, not
//// companies.

import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/stats/items.{type Priced, type Scored}
import vindor/stats/ledger
import vindor/stats/store
import vindor/stats/timing
import vindor/stats/txdot.{type Letting, thousands}
import vindor_core/stats/catalog
import vindor_core/stats/doc.{
  type Document, Bars, Basis, Cell, Column, Columns, Count, Definition, Document,
  Dollars, Excluded, Range, Ranges, Ratio, Share, Table, Tile, Words,
}
import vindor_core/stats/math
import vindor_core/stats/papers

// --- shared ---------------------------------------------------------------------

const band_definition = Definition(
  term: "Band and dot",
  formula: "The band runs from the 25th to the 75th percentile of the group; the dot is the median.",
  columns: [],
  note: "",
)

fn letting_link(ccsj: String, let_date: String) -> doc.Cell {
  Cell(value: Words(ccsj), href: "/stats/lettings/" <> ccsj <> "/" <> let_date)
}

fn band(label: String, values: List(Float)) -> Result(doc.Range, Nil) {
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

fn median_or(values: List(Float), make: fn(Float) -> doc.Value) -> doc.Value {
  case math.median(values) {
    Ok(x) -> make(x)
    Error(Nil) -> Words("—")
  }
}

/// "0", "0.5", "1", "1.5": a bin bound without a trailing ".0".
fn bound(x: Float) -> String {
  case x == int.to_float(float.round(x)) {
    True -> int.to_string(float.round(x))
    False -> float.to_string(float.to_precision(x, 2))
  }
}

/// Bars for a histogram with equal bins and an open last one. `label` turns
/// a bin's two bounds into its name; the last bin gets `last`.
fn bins(
  values: List(Float),
  edges: List(Float),
  label: fn(Float, Float) -> String,
  last: String,
) -> List(#(String, Float)) {
  let counts = math.histogram(values, edges)
  let uppers = list.drop(edges, 1)
  list.index_map(list.zip(edges, counts), fn(bin, i) {
    let name = case list.drop(uppers, i) {
      [upper, ..] -> label(bin.0, upper)
      [] -> last
    }
    #(name, int.to_float(bin.1))
  })
}

fn dates(of: List(String)) -> String {
  let sorted = list.sort(of, string.compare)
  case list.first(sorted), list.last(sorted) {
    Ok(first), Ok(last) -> ", let " <> first <> " to " <> last
    _, _ -> ""
  }
}

fn meta(conn: Connection, key: String) -> String {
  store.meta(conn, key) |> option.unwrap("")
}

fn group_label(group: Int, open: Int) -> String {
  case group == open {
    True -> int.to_string(group) <> "+"
    False -> int.to_string(group)
  }
}

// --- page 2: bid rigging screens ------------------------------------------------

const rigging_slug = "bid-rigging"

const rigging_title = "Bid rigging screens"

/// The fewest unit prices a vendor needs before its first digits are
/// compared with Benford's law. Below it, chance alone moves the gap by
/// more than the ranges used to read it.
const benford_floor = 1000

/// How many vendors the table lists.
const vendors_shown = 40

type VendorDigits {
  VendorDigits(
    name: String,
    benford: math.Benford,
    /// The gap chance alone would give that many prices.
    chance: Float,
  )
}

const rigging_question = "Do the bids in a letting look like they were made independently?"

fn rigging_definitions() -> List(doc.Definition) {
  [
    Definition(
      term: "Spread of bids",
      formula: "s ÷ mean: the sample standard deviation of the bid totals in a letting over their mean. Also called the coefficient of variation.",
      columns: ["bid_total_amount"],
      note: "Computed for lettings with three or more bids.",
    ),
    Definition(
      term: "Relative distance",
      formula: "(b2 − b1) ÷ s(b2 … bn): the gap between the two lowest bids over the sample standard deviation of the losing bids.",
      columns: ["bid_total_amount"],
      note: "Needs three bids, and losing bids that are not all equal.",
    ),
    Definition(
      term: "First digit",
      formula: "The first non-zero digit of each bidder's unit price. Benford's law expects digit d in a share log10(1 + 1/d) of numbers.",
      columns: ["bid_item_unit_price_amount"],
      note: "Rows with no quantity or no price are left out.",
    ),
    Definition(
      term: "Gap from Benford's law",
      formula: "The mean, over the nine digits, of |observed share − expected share|.",
      columns: [],
      note: "",
    ),
    Definition(
      term: "Gap by chance",
      formula: "The mean, over the nine digits, of √(2·p·(1 − p) ÷ (π·n)), where p is Benford's share for the digit and n is the number of prices.",
      columns: [],
      note: "About the gap that n numbers drawn from Benford's law itself would show. It assumes the prices are independent, which a vendor's prices are not, so it is a floor.",
    ),
    Definition(
      term: "Vendor",
      formula: "A vendor name as TxDOT prints it, over every bid it made alone. Compared only with 1,000 or more unit prices.",
      columns: ["vendor_name"],
      note: "Two spellings of one company count as two vendors. Prices in joint bids belong to no single vendor and are left out.",
    ),
    Definition(
      term: "Tighter than",
      formula: "The share of screened lettings whose spread of bids is wider than this letting's.",
      columns: [],
      note: "",
    ),
    band_definition,
  ]
}

pub fn bid_rigging(conn: Connection) -> Document {
  case txdot.lettings(conn) {
    [] ->
      txdot.without_data(
        rigging_slug,
        rigging_title,
        rigging_question,
        doc.NoData(how: txdot.how_to_load),
        rigging_definitions(),
      )
    all -> {
      let screened = list.filter(all, fn(l) { list.length(l.totals) >= 3 })
      let too_few = list.length(all) - list.length(screened)
      let spreads = list.filter_map(screened, fn(l) { math.cv(l.totals) })
      let distances =
        list.filter_map(screened, fn(l) { math.relative_distance(l.totals) })
      let no_distance = list.length(screened) - list.length(distances)
      let bids = list.fold(all, 0, fn(n, l) { n + list.length(l.totals) })
      let benford = math.benford(items.digit_counts(conn))

      let spread_bins =
        bins(
          spreads,
          math.upto(0, 10) |> list.map(fn(i) { int.to_float(i) *. 0.05 }),
          fn(low, high) {
            int.to_string(float.round(low *. 100.0))
            <> "–"
            <> int.to_string(float.round(high *. 100.0))
            <> "%"
          },
          "50%+",
        )
      let distance_bins =
        bins(
          distances,
          math.upto(0, 10) |> list.map(fn(i) { int.to_float(i) *. 0.5 }),
          fn(low, high) { bound(low) <> "–" <> bound(high) },
          "5+",
        )
      let spread_bands =
        list.group(screened, fn(l) { int.min(list.length(l.totals), 11) })
        |> dict.to_list
        |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
        |> list.filter_map(fn(g) {
          band(
            group_label(g.0, 11),
            list.filter_map(g.1, fn(l) { math.cv(l.totals) }),
          )
        })

      let tightest =
        list.filter_map(screened, fn(l) {
          use spread <- result.try(math.cv(l.totals))
          Ok(#(spread, l))
        })
        |> list.sort(fn(a, b) { float.compare(a.0, b.0) })
        |> list.take(15)
        |> list.map(fn(pair) {
          let #(spread, l) = pair
          [
            letting_link(l.ccsj, l.let_date),
            doc.cell(Words(l.let_date)),
            doc.cell(Count(list.length(l.totals))),
            doc.cell(Share(spread)),
            doc.cell(case math.share_above(spreads, spread) {
              Ok(share) -> Share(share)
              Error(Nil) -> Words("—")
            }),
            doc.cell(case math.relative_distance(l.totals) {
              Ok(d) -> Ratio(d)
              Error(Nil) -> Words("—")
            }),
            doc.cell(low_over_estimate(l)),
          ]
        })

      // How many lettings sit above the value the paper behind the screen
      // reads as "no difference between the winner and the rest".
      let above_one = list.count(distances, fn(d) { d >. 1.0 })

      // Each vendor that bid alone and has enough unit prices to compare.
      let alone = items.vendor_digits(conn)
      let vendors =
        list.filter_map(alone, fn(vendor) {
          use b <- result.try(math.benford(vendor.1))
          use chance <- result.try(math.benford_chance_mad(b.n))
          case b.n >= benford_floor {
            True -> Ok(VendorDigits(name: vendor.0, benford: b, chance:))
            False -> Error(Nil)
          }
        })
        |> list.sort(fn(a, b) { int.compare(b.benford.n, a.benford.n) })
      let against_chance = fn(v: VendorDigits) { v.benford.mad /. v.chance }
      let beyond_chance =
        list.count(vendors, fn(v) { against_chance(v) >. 1.0 })

      let benford_tiles = case benford {
        Ok(b) ->
          list.append(
            [
              Tile(
                label: "Unit prices read",
                value: Count(b.n),
                sub: "bidders' unit prices, for the first-digit count",
              ),
              Tile(
                label: "Gap from Benford's law",
                value: Share(b.mad),
                sub: "mean gap between observed and expected first-digit shares, in percentage points: \""
                  <> math.nigrini_band(b.mad)
                  <> "\" on the ranges attributed to Nigrini",
              ),
            ],
            case vendors {
              [] -> []
              _ -> [
                Tile(
                  label: "Vendor gap ÷ chance",
                  value: median_or(list.map(vendors, against_chance), Ratio),
                  sub: "median over "
                    <> thousands(list.length(vendors))
                    <> " vendors with "
                    <> thousands(benford_floor)
                    <> " or more unit prices; 1 is what chance alone gives",
                ),
              ]
            },
          )
        Error(Nil) -> []
      }
      let vendor_figures = case vendors {
        [] -> []
        _ -> [
          Columns(
            title: "Vendors, by gap from Benford's law against chance",
            x_label: "A vendor's gap ÷ the gap chance alone would give it",
            y_label: "Vendors",
            unit: doc.Counts,
            bars: list.zip(
              ["Under 1", "1–2", "2–3", "3–4", "4–6", "6+"],
              math.histogram(list.map(vendors, against_chance), [
                0.0, 1.0, 2.0, 3.0, 4.0, 6.0,
              ])
                |> list.map(int.to_float),
            ),
            expected: [],
            expected_label: "",
            note: thousands(beyond_chance)
              <> " of "
              <> thousands(list.length(vendors))
              <> " vendors sit further from Benford's law than chance alone would put them. Unit prices are quoted in round figures and reused from bid to bid, so they are not independent draws: a gap is the ordinary state of a price list, not evidence of wrongdoing.",
          ),
        ]
      }
      let vendor_tables = case vendors {
        [] -> []
        _ -> [
          Table(
            title: "First digits, vendor by vendor",
            columns: [
              Column("Vendor", False),
              Column("Unit prices", True),
              Column("Gap", True),
              Column("Gap by chance", True),
              Column("Gap ÷ chance", True),
              Column("Chi-square", True),
            ],
            rows: list.take(vendors, vendors_shown)
              |> list.map(fn(v) {
                [
                  doc.cell(Words(v.name)),
                  doc.cell(Count(v.benford.n)),
                  doc.cell(Share(v.benford.mad)),
                  doc.cell(Share(v.chance)),
                  doc.cell(Ratio(against_chance(v))),
                  doc.cell(Count(float.round(v.benford.chi_square))),
                ]
              }),
            note: "The "
              <> int.to_string(int.min(vendors_shown, list.length(vendors)))
              <> " vendors with the most unit prices, of "
              <> thousands(list.length(vendors))
              <> " with "
              <> thousands(benford_floor)
              <> " or more and "
              <> thousands(list.length(alone))
              <> " that bid alone. They are in order of size, not of gap. A gap from Benford's law is not evidence of wrongdoing; prices in joint bids are left out.",
          ),
        ]
      }
      let benford_figures = case benford {
        Ok(b) -> [
          Columns(
            title: "First digit of unit prices",
            x_label: "First digit",
            y_label: "Share of unit prices",
            unit: doc.Shares,
            bars: list.index_map(b.observed, fn(share, i) {
              #(int.to_string(i + 1), share)
            }),
            expected: math.upto(1, 9) |> list.map(math.benford_expected),
            expected_label: "Benford's law",
            note: "Chi-square against Benford's shares: "
              <> thousands(float.round(b.chi_square))
              <> ", on 8 degrees of freedom and "
              <> thousands(b.n)
              <> " prices. With this many prices even a small gap gives a large chi-square, so it is reported and not judged.",
          ),
        ]
        Error(Nil) -> []
      }

      Document(
        slug: rigging_slug,
        title: rigging_title,
        question: rigging_question,
        state: doc.Live,
        basis: Some(
          Basis(
            source: txdot.source_id,
            rows: thousands(bids)
              <> " bids in "
              <> thousands(list.length(all))
              <> " lettings"
              <> dates(list.map(all, fn(l) { l.let_date }))
              <> case benford {
              Ok(b) -> "; " <> thousands(b.n) <> " unit prices"
              Error(Nil) -> ""
            },
            fetched_at: meta(conn, "txdot_bids_fetched_at"),
            source_modified: meta(conn, "txdot_bids_source_modified"),
            excluded: [
              Excluded(
                count: too_few,
                why: txdot.lettings_word(too_few)
                  <> " with fewer than three bids: no spread and no relative distance",
              ),
              Excluded(
                count: no_distance,
                why: txdot.lettings_word(no_distance)
                  <> " whose losing bids are all equal: no relative distance",
              ),
            ],
          ),
        ),
        tiles: list.append(
          [
            Tile(
              label: "Lettings screened",
              value: Count(list.length(screened)),
              sub: "with three or more bids, of " <> thousands(list.length(all)),
            ),
            Tile(
              label: "Spread of bids",
              value: median_or(spreads, Share),
              sub: "median coefficient of variation of the bid totals",
            ),
            Tile(
              label: "Relative distance",
              value: median_or(distances, Ratio),
              sub: "median; the low bid's lead over the spread of the losing bids",
            ),
          ],
          benford_tiles,
        ),
        figures: list.flatten([
          [
            Columns(
              title: "Spread of bids within a letting",
              x_label: "Coefficient of variation",
              y_label: "Lettings",
              unit: doc.Counts,
              bars: spread_bins,
              expected: [],
              expected_label: "",
              note: "",
            ),
            Columns(
              title: "Relative distance",
              x_label: "Gap between the two lowest bids ÷ spread of the losing bids",
              y_label: "Lettings",
              unit: doc.Counts,
              bars: distance_bins,
              expected: [],
              expected_label: "",
              note: thousands(above_one)
                <> " of "
                <> thousands(list.length(distances))
                <> " lettings are above 1. The paper that defines this screen reads a value near 1 as no difference between the winner and the rest, in Swiss road tenders. No cutoff is applied here.",
            ),
          ],
          benford_figures,
          vendor_figures,
          [
            Ranges(
              title: "Spread of bids, by number of bids",
              x_label: "Bids received",
              y_label: "Coefficient of variation",
              unit: doc.Shares,
              rows: spread_bands,
              reference: None,
              note: "",
            ),
          ],
        ]),
        tables: [
          Table(
            title: "Lettings with the tightest spread",
            columns: [
              Column("Letting", False),
              Column("Let", False),
              Column("Bids", True),
              Column("Spread", True),
              Column("Tighter than", True),
              Column("Relative distance", True),
              Column("Low bid ÷ estimate", True),
            ],
            rows: tightest,
            note: "\"Tighter than\" is the share of screened lettings with a wider spread. A tight spread is not evidence of collusion: bidders pricing the same simple job land close together too. No cutoff is applied.",
          ),
          ..vendor_tables
        ],
        definitions: rigging_definitions(),
        references: papers.bid_rigging(),
        matches: [],
        readings: [],
        sources: catalog.for_problem(rigging_slug),
        deferred: txdot.deferrals(rigging_slug),
      )
    }
  }
}

fn low_over_estimate(l: Letting) -> doc.Value {
  case l.totals, l.estimate >. 0.0 {
    [b1, ..], True -> Ratio(b1 /. l.estimate)
    _, _ -> Words("—")
  }
}

// --- page 5: unbalanced bidding -------------------------------------------------

const unbalanced_slug = "unbalanced-bidding"

const unbalanced_title = "Unbalanced bidding"

const unbalanced_question = "Which bids price pay items far from the engineer's estimate?"

fn unbalanced_definitions() -> List(doc.Definition) {
  [
    Definition(
      term: "Price ratio",
      formula: "p ÷ e for one pay item: the bidder's unit price over the engineer's unit estimate.",
      columns: ["bid_item_unit_price_amount", "engineer_s_estimate_unit"],
      note: "Rows whose unit is $/D are left out of this and of everything below: they are described as a number of days, not as work.",
    ),
    Definition(
      term: "Bid ÷ estimate",
      formula: "R = Σ q·p ÷ Σ q·e, over the bid's items that have a quantity, a price and an estimate.",
      columns: ["bid_item_quantity"],
      note: "",
    ),
    Definition(
      term: "Unbalance index",
      formula: "Σ w · |ln(r ÷ R)|, where r is an item's price ratio and w is the item's share of the estimate, q·e ÷ Σ q·e.",
      columns: [],
      note: "0 means every item is priced at the same multiple of the estimate. It is defined here to describe a bid; it is not a published test.",
    ),
    Definition(
      term: "Mobilization share",
      formula: "For a bid: its price for the item MOBILIZATION ÷ its stated total. For the estimate: the engineer's price for the item ÷ the engineer's estimate for the contract.",
      columns: ["bid_item_description", "measurement_unit", "bid_total_amount"],
      note: "Only the item described exactly as MOBILIZATION and priced as a lump sum (unit LS). Call-out and emergency mobilization are priced per each and are left out.",
    ),
    Definition(
      term: "Position",
      formula: "Bids in a letting in order of TxDOT's stated total. The lowest is first.",
      columns: ["bid_total_amount"],
      note: "",
    ),
    band_definition,
  ]
}

/// The fewest compared items a low bid needs to be listed in the table.
const table_floor = 20

/// Which group a bid falls in by how many items it compares.
fn item_group(items: Int) -> Int {
  case items {
    n if n < 5 -> 0
    n if n < 10 -> 1
    n if n < 20 -> 2
    n if n < 50 -> 3
    n if n < 100 -> 4
    _ -> 5
  }
}

fn item_group_label(group: Int) -> String {
  case group {
    0 -> "1–4"
    1 -> "5–9"
    2 -> "10–19"
    3 -> "20–49"
    4 -> "50–99"
    _ -> "100+"
  }
}

fn position_label(position: Int) -> String {
  case position {
    1 -> "Lowest"
    2 -> "2nd"
    3 -> "3rd"
    4 -> "4th"
    _ -> "5th+"
  }
}

pub fn unbalanced(conn: Connection) -> Document {
  case items.scored(conn) {
    [] ->
      txdot.without_data(
        unbalanced_slug,
        unbalanced_title,
        unbalanced_question,
        doc.NoData(how: txdot.how_to_load),
        unbalanced_definitions(),
      )
    all -> {
      let index = fn(s: Scored) { s.unbalance }
      let low = list.filter(all, fn(s) { s.position == 1 })
      let ratio_counts = items.ratio_counts(conn)
      let prices = int.sum(ratio_counts)
      let share = fn(n: Int) {
        case prices {
          0 -> 0.0
          _ -> int.to_float(n) /. int.to_float(prices)
        }
      }
      let near =
        list.zip(items.ratio_labels, ratio_counts)
        |> list.key_find("0.8–1.25")
        |> result.unwrap(0)

      let index_bins =
        bins(
          list.map(all, index),
          math.upto(0, 10) |> list.map(fn(i) { int.to_float(i) *. 0.1 }),
          fn(low, high) { bound(low) <> "–" <> bound(high) },
          "1+",
        )
      let by_position =
        list.group(all, fn(s) { int.min(s.position, 5) })
        |> dict.to_list
        |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
        |> list.filter_map(fn(g) {
          band(position_label(g.0), list.map(g.1, index))
        })
      // A bid with few items has little room to be uneven, so the index is
      // shown against how many items it compares.
      let by_items =
        list.group(low, fn(s) { item_group(s.scored) })
        |> dict.to_list
        |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
        |> list.filter_map(fn(g) {
          band(item_group_label(g.0), list.map(g.1, index))
        })
      let highest =
        list.filter(low, fn(s) { s.scored >= table_floor })
        |> list.sort(fn(a, b) { float.compare(b.unbalance, a.unbalance) })
        |> list.take(15)
        |> list.map(fn(s) {
          [
            letting_link(s.ccsj, s.let_date),
            doc.cell(Words(s.let_date)),
            doc.cell(Count(s.bids)),
            doc.cell(Count(s.scored)),
            doc.cell(Ratio(s.overall)),
            doc.cell(Ratio(s.unbalance)),
          ]
        })

      let dropped = fn(kind: String, why: String) {
        Excluded(count: items.total(conn, kind), why:)
      }

      // Mobilization: the one lump-sum item nearly every contract has, so
      // its share of the total can be compared without quantities.
      let mobilization = items.mobilization(conn)
      let low_shares = list.filter_map(mobilization, fn(m) { m.low })
      let estimate_shares = list.filter_map(mobilization, fn(m) { m.estimate })
      let other_shares = list.flat_map(mobilization, fn(m) { m.others })
      let against_estimate =
        list.filter_map(mobilization, fn(m) {
          use low <- result.try(m.low)
          use estimate <- result.try(m.estimate)
          Ok(low /. estimate)
        })
      let heavier = list.count(against_estimate, fn(r) { r >. 1.0 })
      let readings = timing_readings(conn)
      let mobilization_tiles = case low_shares {
        [] -> []
        _ -> [
          Tile(
            label: "Mobilization in the low bid",
            value: median_or(low_shares, Share),
            sub: "median share of the low bid's total, over "
              <> thousands(list.length(low_shares))
              <> " lettings with a lump-sum mobilization item",
          ),
        ]
      }
      let mobilization_figures = case against_estimate {
        [] -> []
        _ -> [
          Ranges(
            title: "Mobilization as a share of the total",
            x_label: "",
            y_label: "Share of the total",
            unit: doc.Shares,
            rows: [
              band("Engineer's estimate", estimate_shares),
              band("Low bid", low_shares),
              band("Other bids", other_shares),
            ]
              |> result.values,
            reference: None,
            note: "In "
              <> thousands(heavier)
              <> " of "
              <> thousands(list.length(against_estimate))
              <> " lettings the low bid puts a larger share of its total into mobilization than the engineer's estimate does.",
          ),
          Columns(
            title: "The low bid's mobilization share against the estimate's",
            x_label: "Low bid's share ÷ the estimate's share",
            y_label: "Lettings",
            unit: doc.Counts,
            bars: list.zip(
              ["Under 0.5", "0.5–0.8", "0.8–1.25", "1.25–2", "2 and over"],
              math.histogram(against_estimate, [0.0, 0.5, 0.8, 1.25, 2.0])
                |> list.map(int.to_float),
            ),
            expected: [],
            expected_label: "",
            note: case readings {
              [] ->
                "Above 1, the low bid loads more of its price onto mobilization than the estimate does. Whether that is front-loading depends on when the item is paid, which the bid tabs do not say."
              _ ->
                "Above 1, the low bid loads more of its price onto mobilization than the estimate does. The bid tabs do not say when an item is paid; the model reading below labels each item's work as early, late or throughout and compares the low bid's early-work share with the estimate's."
            },
          ),
        ]
      }
      Document(
        slug: unbalanced_slug,
        title: unbalanced_title,
        question: unbalanced_question,
        state: doc.Live,
        basis: Some(
          Basis(
            source: txdot.source_id,
            rows: thousands(prices)
              <> " unit prices in "
              <> thousands(list.length(all))
              <> " bids"
              <> dates(list.map(all, fn(s) { s.let_date })),
            fetched_at: meta(conn, "txdot_items_fetched_at"),
            source_modified: meta(conn, "txdot_items_source_modified"),
            excluded: [
              dropped(
                "unpriced",
                "item rows with no quantity or no price, mostly alternates a bidder did not take",
              ),
              dropped(
                "no-estimate",
                "priced rows with no engineer's unit estimate",
              ),
              dropped("duplicate", "rows listed more than once"),
              dropped(
                "time",
                "rows priced per day (unit $/D): they price time, not work",
              ),
              dropped("unscored", "bids with no item that can be compared"),
            ],
          ),
        ),
        tiles: [
          Tile(
            label: "Unit prices",
            value: Count(prices),
            sub: "each compared with the engineer's unit estimate",
          ),
          Tile(
            label: "Bids scored",
            value: Count(list.length(all)),
            sub: "in " <> thousands(list.length(low)) <> " lettings",
          ),
          Tile(
            label: "Unbalance index",
            value: median_or(list.map(all, index), Ratio),
            sub: "median over all bids; 0 is the same markup on every item",
          ),
          Tile(
            label: "Index of the low bid",
            value: median_or(list.map(low, index), Ratio),
            sub: "median over the lowest bid in each letting",
          ),
          Tile(
            label: "Priced near the estimate",
            value: Share(share(near)),
            sub: "unit prices between 0.8 and 1.25 times the estimate",
          ),
          ..mobilization_tiles
        ],
        figures: [
          Columns(
            title: "Unit price against the engineer's unit estimate",
            x_label: "Bid unit price ÷ estimate unit price",
            y_label: "Share of unit prices",
            unit: doc.Shares,
            bars: list.zip(items.ratio_labels, list.map(ratio_counts, share)),
            expected: [],
            expected_label: "",
            note: "The bins are uneven on purpose: each step is a larger multiple of the estimate.",
          ),
          Columns(
            title: "Unbalance index, all bids",
            x_label: "Unbalance index",
            y_label: "Bids",
            unit: doc.Counts,
            bars: index_bins,
            expected: [],
            expected_label: "",
            note: "",
          ),
          Ranges(
            title: "Unbalance index, by where the bid finished",
            x_label: "Position by total",
            y_label: "Unbalance index",
            unit: doc.Ratios,
            rows: by_position,
            reference: None,
            note: "",
          ),
          Ranges(
            title: "Index of the low bid, by number of items",
            x_label: "Items compared",
            y_label: "Unbalance index",
            unit: doc.Ratios,
            rows: by_items,
            reference: None,
            note: "A bid with few items has little room to be uneven: with one item the index is 0.",
          ),
          ..mobilization_figures
        ],
        tables: [
          Table(
            title: "Low bids with the highest index, among those with "
              <> int.to_string(table_floor)
              <> " or more items",
            columns: [
              Column("Letting", False),
              Column("Let", False),
              Column("Bids", True),
              Column("Items compared", True),
              Column("Bid ÷ estimate", True),
              Column("Unbalance index", True),
            ],
            rows: highest,
            note: "A high index is not a finding of unbalancing: it also rises when the estimate is off on a few large items. Bids with fewer items are left out of this table only, because one odd price can set their whole index. What counts as unbalanced is in the review queue.",
          ),
        ],
        definitions: unbalanced_definitions(),
        references: [],
        matches: [],
        readings:,
        sources: catalog.for_problem(unbalanced_slug),
        deferred: txdot.deferrals(unbalanced_slug),
      )
    }
  }
}

/// The early-work reading: each item's work labelled early, late or
/// throughout by a model, and every share computed here from the bids. None
/// until a letting has labelled items.
fn timing_readings(conn: Connection) -> List(doc.Reading) {
  case timing.shares(conn) {
    [] -> []
    lettings -> {
      let timings = store.timings(conn)
      let dropped = fn(why: timing.Dropped) {
        list.count(timings, fn(t) { timing.label(t) == Error(why) })
      }
      let estimate_shares = list.filter_map(lettings, fn(l) { l.estimate })
      let low_shares = list.map(lettings, fn(l) { l.low })
      let other_shares = list.flat_map(lettings, fn(l) { l.others })
      let against_estimate =
        list.filter_map(lettings, fn(l) {
          use estimate <- result.try(l.estimate)
          case estimate >. 0.0 {
            True -> Ok(l.low /. estimate)
            False -> Error(Nil)
          }
        })
      let labelled =
        timing.labelled_dollars(conn)
        /. float.max(timing.total_dollars(conn), 1.0)
      let checks = store.timing_checks(conn)
      let #(agree, checked) = timing.agreement(timings, checks)
      let below_floor = checked < timing.check_floor
      let agreement_checks = case below_floor {
        True -> [
          "Waiting for the hand check: "
          <> thousands(checked)
          <> " of "
          <> thousands(timing.check_floor)
          <> " checked (make stats-timing-check).",
        ]
        False -> [
          "A person checked "
            <> thousands(checked)
            <> case checked {
            1 -> " item"
            _ -> " items"
          }
            <> " by hand: "
            <> thousands(agree)
            <> " agree ("
            <> timing.percent(int.to_float(agree) /. int.to_float(checked))
            <> ").",
          ..list.filter_map(timing.agreement_by_label(timings, checks), fn(row) {
            let #(label, a, n) = row
            case n {
              0 -> Error(Nil)
              _ -> Ok(label <> ": " <> thousands(a) <> " of " <> thousands(n))
            }
          })
        ]
      }
      [
        doc.Reading(
          title: "When the work is done: early-work share (model reading)",
          model: models(timings),
          question: timing.instructions,
          options: timing.options(),
          checks: [
            "Only answers the model gave with confidence 0.7 or more are used; "
              <> thousands(dropped(timing.Unsure))
              <> " items fell short.",
            "Each item was asked twice, with the options in reverse order; "
              <> thousands(dropped(timing.Flipped))
              <> " items whose answer changed were dropped.",
            "The labels used cover "
              <> timing.percent(labelled)
              <> " of the bid dollars (items paid by the day are left out).",
            ..agreement_checks
          ],
          figures: case below_floor {
            True -> []
            False -> [
              Ranges(
                title: "Early work as a share of the labelled dollars",
                x_label: "",
                y_label: "Share of the labelled dollars",
                unit: doc.Shares,
                rows: [
                  band("Engineer's estimate", estimate_shares),
                  band("Low bid", low_shares),
                  band("Other bids", other_shares),
                ]
                  |> result.values,
                reference: None,
                note: "Each share is the dollars on items labelled early over the dollars on items labelled early, late or throughout. Only items with a used label count; the estimate prices the low bid's quantities at the engineer's unit estimates.",
              ),
              Columns(
                title: "The low bid's early-work share against the estimate's",
                x_label: "Low bid's share ÷ the estimate's share",
                y_label: "Lettings",
                unit: doc.Counts,
                bars: list.zip(
                  ["Under 0.5", "0.5–0.8", "0.8–1.25", "1.25–2", "2 and over"],
                  math.histogram(against_estimate, [0.0, 0.5, 0.8, 1.25, 2.0])
                    |> list.map(int.to_float),
                ),
                expected: [],
                expected_label: "",
                note: "Above 1.25, the low bid put noticeably more of its money on early work than the estimate did, which is what front-loading looks like. It is a reading, not proof: the labels are a model's, and the bid tabs do not say when an item is paid.",
              ),
            ]
          },
        ),
      ]
    }
  }
}

/// The model behind the labels: the most common first when there are several.
fn models(timings: List(store.ItemTiming)) -> String {
  list.group(timings, fn(t) { t.model })
  |> dict.to_list
  |> list.sort(fn(a, b) {
    int.compare(list.length(b.1), list.length(a.1))
    |> order.lazy_break_tie(fn() { string.compare(a.0, b.0) })
  })
  |> list.map(fn(pair) { pair.0 })
  |> string.join(", ")
}

// --- one letting ----------------------------------------------------------------

type Bidder {
  Bidder(
    rank: Int,
    vendors: List(String),
    total: Float,
    /// What the bid's item rows add up to.
    item_sum: Float,
    /// #(items compared, bid ÷ estimate, unbalance index)
    score: option.Option(#(Int, Float, Float)),
  )
}

fn bidders(conn: Connection, ccsj: String, let_date: String) -> List(Bidder) {
  sqlight.query(
    "select b.rank, b.vendors, b.total, s.scored, s.overall, s.unbalance,
            b.item_sum
     from txdot_bid b left join txdot_score s using (ccsj, let_date, rank)
     where b.ccsj = ? and b.let_date = ?
     order by b.total, b.rank",
    on: conn,
    with: [sqlight.text(ccsj), sqlight.text(let_date)],
    expecting: {
      use rank <- decode.field(0, decode.int)
      use vendors <- decode.field(1, decode.string)
      use total <- decode.field(2, txdot.real())
      use scored <- decode.field(3, decode.optional(decode.int))
      use overall <- decode.field(4, decode.optional(txdot.real()))
      use unbalance <- decode.field(5, decode.optional(txdot.real()))
      use item_sum <- decode.field(6, txdot.real())
      decode.success(
        Bidder(
          rank:,
          item_sum:,
          vendors: json.parse(vendors, decode.list(decode.string))
            |> result.unwrap([vendors]),
          total:,
          score: case scored, overall, unbalance {
            Some(n), Some(r), Some(u) -> Some(#(n, r, u))
            _, _, _ -> None
          },
        ),
      )
    },
  )
  |> result.unwrap([])
}

/// "$1,234.56"
fn money(x: Float) -> String {
  let cents = float.round(float.absolute_value(x) *. 100.0)
  case x <. 0.0 {
    True -> "-"
    False -> ""
  }
  <> "$"
  <> thousands(cents / 100)
  <> "."
  <> string.pad_start(int.to_string(cents % 100), 2, "0")
}

/// A price ratio: two decimals, or four when it is under a tenth, so a
/// one-dollar price on a $2,000 item reads 0.0005 and not 0.00.
fn ratio_text(x: Float) -> String {
  let places = case x <. 0.1 {
    True -> 4
    False -> 2
  }
  let scale = case places {
    4 -> 10_000
    _ -> 100
  }
  let scaled = float.round(x *. int.to_float(scale))
  thousands(scaled / scale)
  <> "."
  <> string.pad_start(int.to_string(scaled % scale), places, "0")
}

/// "194,028" or "17.42"
fn quantity(x: Float) -> String {
  let hundredths = float.round(x *. 100.0)
  case hundredths % 100 {
    0 -> thousands(hundredths / 100)
    part ->
      thousands(hundredths / 100)
      <> "."
      <> string.pad_start(int.to_string(part), 2, "0")
  }
}

/// A letting in full: who bid what, and the low bid item by item. `Error`
/// when no such letting is stored.
pub fn letting(
  conn: Connection,
  ccsj: String,
  let_date: String,
) -> Result(Document, Nil) {
  use #(place, estimate) <- result.try(
    sqlight.query(
      "select county, district, project_class, estimate
       from txdot_letting where ccsj = ? and let_date = ?",
      on: conn,
      with: [sqlight.text(ccsj), sqlight.text(let_date)],
      expecting: {
        use county <- decode.field(0, decode.string)
        use district <- decode.field(1, decode.string)
        use class <- decode.field(2, decode.string)
        use estimate <- decode.field(3, txdot.real())
        decode.success(#(#(county, district, class), estimate))
      },
    )
    |> result.replace_error(Nil)
    |> result.try(list.first),
  )
  let #(county, district, class) = place
  let bids = bidders(conn, ccsj, let_date)
  use low <- result.try(list.first(bids))
  let prices = items.letting_items(conn, ccsj, let_date)
  let over_estimate = fn(total: Float) {
    case estimate >. 0.0 {
      True -> Ratio(total /. estimate)
      False -> Words("—")
    }
  }

  // What the data pull flagged about this letting's bids.
  let joint = fn(b: Bidder) {
    case b.vendors {
      [_, _, ..] -> True
      _ -> False
    }
  }
  let off = fn(b: Bidder) { float.absolute_value(b.item_sum -. b.total) >. 1.0 }
  let out_of_order =
    list.map(bids, fn(b) { b.rank })
    != list.sort(list.map(bids, fn(b) { b.rank }), int.compare)
  let flagged =
    ledger.entries(conn)
    |> list.filter(fn(entry) {
      case entry.id {
        "txdot-joint-bids" -> list.any(bids, joint)
        "txdot-item-sum" -> list.any(bids, off)
        "txdot-rank-order" -> out_of_order
        _ -> False
      }
    })
  // What each bid's rows priced per day add up to, by rank.
  let time_amounts =
    list.filter(prices, fn(p) { items.timed(p.unit) })
    |> list.group(fn(p) { p.rank })
    |> dict.map_values(fn(_, rows) {
      math.sum(list.map(rows, fn(p) { p.quantity *. p.price }))
    })
  let gap_note = fn(b: Bidder) {
    case off(b), dict.get(time_amounts, b.rank) {
      False, _ -> ""
      True, Ok(time) ->
        case float.absolute_value(b.item_sum -. b.total -. time) <=. 1.0 {
          True -> "Total leaves out " <> money(time) <> " priced per day"
          False -> "Items add up to " <> money(b.item_sum)
        }
      True, Error(Nil) -> "Items add up to " <> money(b.item_sum)
    }
  }
  let bidder_rows =
    list.index_map(bids, fn(b, i) {
      [
        doc.cell(Count(i + 1)),
        doc.cell(Words(string.join(b.vendors, " / "))),
        doc.cell(Dollars(b.total)),
        doc.cell(over_estimate(b.total)),
        doc.cell(case b.score {
          Some(#(_, _, unbalance)) -> Ratio(unbalance)
          None -> Words("—")
        }),
        doc.cell(Count(b.rank)),
        doc.cell(Words(
          [
            case joint(b) {
              True -> "Joint bid"
              False -> ""
            },
            gap_note(b),
          ]
          |> list.filter(fn(note) { note != "" })
          |> string.join(" · "),
        )),
      ]
    })

  // The low bid, item by item, largest estimated cost first.
  // Rows priced per day are time, not work: they are in the total the
  // items add up to, and in nothing else.
  let time_rows =
    list.count(prices, fn(p) { p.rank == low.rank && items.timed(p.unit) })
  let prices = list.filter(prices, fn(p) { !items.timed(p.unit) })
  let comparable = fn(p: Priced) {
    p.quantity >. 0.0 && p.price >. 0.0 && p.est_price >. 0.0
  }
  let low_items =
    list.filter(prices, fn(p) { p.rank == low.rank && comparable(p) })
    |> list.sort(fn(a, b) {
      float.compare(b.quantity *. b.est_price, a.quantity *. a.est_price)
    })
  let others =
    list.filter(prices, fn(p) { p.rank != low.rank && p.price >. 0.0 })
    |> list.group(fn(p) { p.seq })
  let shown = 40
  let item_rows =
    list.take(low_items, shown)
    |> list.map(fn(p) {
      let rest =
        dict.get(others, p.seq)
        |> result.unwrap([])
        |> list.map(fn(o) { o.price })
        |> list.sort(float.compare)
      [
        doc.cell(Words(p.description)),
        doc.cell(Words(p.unit)),
        doc.cell(Words(quantity(p.quantity))),
        doc.cell(Words(money(p.est_price))),
        doc.cell(Words(money(p.price))),
        doc.cell(Words(ratio_text(p.price /. p.est_price))),
        doc.cell(
          Words(case list.first(rest), list.last(rest) {
            Ok(least), Ok(most) if least != most ->
              money(least) <> " to " <> money(most)
            Ok(only), _ -> money(only)
            _, _ -> "—"
          }),
        ),
      ]
    })

  // Each item's part of the low bid's unbalance index.
  let est_total =
    math.sum(list.map(low_items, fn(p) { p.quantity *. p.est_price }))
  let bid_total = math.sum(list.map(low_items, fn(p) { p.quantity *. p.price }))
  let parts = case est_total >. 0.0 && bid_total >. 0.0 {
    False -> []
    True -> {
      let overall = bid_total /. est_total
      list.filter_map(low_items, fn(p) {
        use ln <- result.try(float.logarithm(p.price /. p.est_price /. overall))
        Ok(#(
          p.description,
          p.quantity *. p.est_price /. est_total *. float.absolute_value(ln),
        ))
      })
      |> list.sort(fn(a, b) { float.compare(b.1, a.1) })
      |> list.take(8)
    }
  }

  // Where this letting sits among all lettings with three or more bids.
  let totals = list.map(bids, fn(b) { b.total })
  let screened =
    txdot.lettings(conn) |> list.filter(fn(l) { list.length(l.totals) >= 3 })
  let percent = fn(share: Float) {
    int.to_string(float.round(share *. 100.0)) <> "%"
  }
  let screen_tiles =
    case totals {
      [_, _, _, ..] -> [
        {
          use spread <- result.try(math.cv(totals))
          use share <- result.try(math.share_above(
            list.filter_map(screened, fn(l) { math.cv(l.totals) }),
            spread,
          ))
          Ok(Tile(
            label: "Spread of bids",
            value: Share(spread),
            sub: "tighter than "
              <> percent(share)
              <> " of lettings with three or more bids",
          ))
        },
        {
          use distance <- result.try(math.relative_distance(totals))
          use share <- result.try(math.share_below(
            list.filter_map(screened, fn(l) { math.relative_distance(l.totals) }),
            distance,
          ))
          Ok(Tile(
            label: "Relative distance",
            value: Ratio(distance),
            sub: "larger than " <> percent(share) <> " of those lettings",
          ))
        },
      ]
      _ -> []
    }
    |> result.values

  let where =
    [
      class,
      case county {
        "" -> ""
        _ -> county <> " County"
      },
      case district {
        "" -> ""
        _ -> district <> " district"
      },
      "let " <> let_date,
    ]
    |> list.filter(fn(part) { part != "" })
    |> string.join(" · ")

  Ok(Document(
    slug: "letting",
    title: "Letting " <> ccsj,
    question: where,
    state: doc.Live,
    basis: Some(
      Basis(
        source: txdot.source_id,
        rows: thousands(list.length(bids))
          <> " "
          <> case list.length(bids) {
          1 -> "bid"
          _ -> "bids"
        }
          <> case prices {
          [] -> ". Item prices are not fetched yet"
          _ -> " and " <> thousands(list.length(prices)) <> " item prices"
        },
        fetched_at: meta(conn, "txdot_bids_fetched_at"),
        source_modified: meta(conn, "txdot_bids_source_modified"),
        excluded: [],
      ),
    ),
    tiles: [
      Tile(
        label: "Bids",
        value: Count(list.length(bids)),
        sub: "in order of stated total",
      ),
      Tile(
        label: "Engineer's estimate",
        value: case estimate >. 0.0 {
          True -> Dollars(estimate)
          False -> Words("—")
        },
        sub: "sealed estimate for the contract",
      ),
      Tile(
        label: "Low bid",
        value: Dollars(low.total),
        sub: string.join(low.vendors, " / "),
      ),
      Tile(
        label: "Low bid ÷ estimate",
        value: over_estimate(low.total),
        sub: "under 1 is below the estimate",
      ),
      Tile(
        label: "Money left on the table",
        value: case math.money_left(list.map(bids, fn(b) { b.total })) {
          Ok(x) -> Share(x)
          Error(Nil) -> Words("—")
        },
        sub: case bids {
          [_] -> "one bid, so no second bid to compare"
          _ -> "gap to the second-lowest bid"
        },
      ),
      ..screen_tiles
    ],
    figures: case parts {
      [] -> []
      _ -> [
        Bars(
          title: "Items that move the low bid's unbalance index most",
          unit: doc.Ratios,
          rows: parts,
          note: "Each bar is one item's part of the index: its share of the estimate times how far its price ratio sits from the whole bid's.",
        ),
      ]
    },
    tables: list.flatten([
      [
        Table(
          title: "Bidders",
          columns: [
            Column("Position", False),
            Column("Bidder", False),
            Column("Total", True),
            Column("÷ estimate", True),
            Column("Unbalance index", True),
            Column("TxDOT rank", True),
            Column("Notes", False),
          ],
          rows: bidder_rows,
          note: case out_of_order {
            True ->
              "TxDOT's ranks do not follow the totals in this letting. Bidders are listed by total, so the low bid here may not be the awarded bid."
            False -> ""
          },
        ),
      ],
      case item_rows {
        [] -> []
        _ -> [
          Table(
            title: "The low bid, item by item",
            columns: [
              Column("Pay item", False),
              Column("Unit", False),
              Column("Quantity", True),
              Column("Estimate", True),
              Column("Low bid", True),
              Column("Ratio", True),
              Column("Other bidders", True),
            ],
            rows: item_rows,
            note: [
              case list.length(low_items) > shown {
                True ->
                  "The "
                  <> int.to_string(shown)
                  <> " largest items by estimated cost, of "
                  <> thousands(list.length(low_items))
                  <> "."
                False -> ""
              },
              case time_rows {
                0 -> ""
                1 -> "1 row priced per day is left out."
                n -> int.to_string(n) <> " rows priced per day are left out."
              },
            ]
              |> list.filter(fn(part) { part != "" })
              |> string.join(" "),
          ),
        ]
      },
    ]),
    definitions: unbalanced_definitions(),
    references: [],
    matches: [],
    readings: [],
    sources: list.filter(catalog.sources(), fn(s) { s.id == txdot.source_id }),
    deferred: flagged,
  ))
}
