//// One page per item that the data pulls found: the rule that was applied
//// and the rows it touched. Each is an ordinary Document, so the client
//// draws it like any other Stats page.

import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{Some}
import gleam/order
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/stats/federal
import vindor/stats/items
import vindor/stats/ledger
import vindor/stats/store
import vindor/stats/txdot.{thousands}
import vindor_core/stats/catalog.{type Review}
import vindor_core/stats/doc.{
  type Document, Basis, Cell, Column, Columns, Count, Definition, Document,
  Dollars, Share, Table, Tile, Words,
}
import vindor_core/stats/math

/// How many rows a detail table shows at most.
const shown = 50

/// The page for one item, or `Error` when it has none.
pub fn page(conn: Connection, id: String) -> Result(Document, Nil) {
  use entry <- result.try(ledger.find(conn, id))
  case id {
    "txdot-item-sum" -> Ok(item_sum(conn, entry))
    "txdot-joint-bids" -> Ok(joint_bids(conn, entry))
    "txdot-rank-order" -> Ok(rank_order(conn, entry))
    "txdot-items-unpriced" ->
      Ok(
        by_month(
          conn,
          entry,
          "unpriced",
          "Rows with no quantity or no price",
          "A row counts when its quantity is 0 or its unit price is 0. It is left out of every price ratio, of the first-digit count and of the unbalance index.",
          fn(kept, _) { kept },
        ),
      )
    "txdot-items-duplicate" ->
      Ok(by_month(
        conn,
        entry,
        "duplicate",
        "Rows listed more than once",
        "Two rows are the same when they share the letting, the bid's rank and the item's sequence number. The first is kept.",
        // The share is of the rows at the source: kept plus dropped.
        fn(kept, dropped) { kept + dropped },
      ))
    "txdot-items-time" -> Ok(time_rows(conn, entry))
    "fed-zero-base" -> Ok(zero_base(conn, entry))
    "sub-amounts-differ" -> Ok(amounts_differ(conn, entry))
    _ -> Error(Nil)
  }
}

// --- shared ---------------------------------------------------------------------

fn meta(conn: Connection, key: String) -> String {
  store.meta(conn, key) |> option.unwrap("")
}

fn txdot_basis(conn: Connection, rows: String) -> doc.Basis {
  Basis(
    source: txdot.source_id,
    rows:,
    fetched_at: meta(conn, "txdot_bids_fetched_at"),
    source_modified: meta(conn, "txdot_bids_source_modified"),
    excluded: [],
  )
}

fn letting_link(ccsj: String, let_date: String) -> doc.Cell {
  Cell(value: Words(ccsj), href: "/stats/lettings/" <> ccsj <> "/" <> let_date)
}

fn share_of(part: Int, whole: Int) -> doc.Value {
  case whole {
    0 -> Words("—")
    _ -> Share(int.to_float(part) /. int.to_float(whole))
  }
}

fn document(
  entry: Review,
  basis: doc.Basis,
  tiles: List(doc.Tile),
  figures: List(doc.Figure),
  tables: List(doc.Table),
  definitions: List(doc.Definition),
) -> Document {
  Document(
    slug: "review/" <> entry.id,
    title: entry.title,
    question: entry.reason,
    state: doc.Live,
    basis: Some(basis),
    tiles:,
    figures:,
    tables:,
    definitions:,
    // The one source the rows came from, so the page can name it.
    references: [],
    matches: [],
    readings: [],
    sources: list.filter(catalog.sources(), fn(s) { s.id == basis.source }),
    deferred: [],
  )
}

fn more(total: Int) -> String {
  case total > shown {
    True ->
      "The "
      <> int.to_string(shown)
      <> " largest of "
      <> thousands(total)
      <> "."
    False -> ""
  }
}

// --- TxDOT bids -----------------------------------------------------------------

type Bid {
  Bid(
    ccsj: String,
    let_date: String,
    rank: Int,
    vendors: List(String),
    total: Float,
    item_sum: Float,
  )
}

fn bids(conn: Connection) -> List(Bid) {
  sqlight.query(
    "select ccsj, let_date, rank, vendors, total, item_sum from txdot_bid
     order by ccsj, let_date, rank",
    on: conn,
    with: [],
    expecting: {
      use ccsj <- decode.field(0, decode.string)
      use let_date <- decode.field(1, decode.string)
      use rank <- decode.field(2, decode.int)
      use vendors <- decode.field(3, decode.string)
      use total <- decode.field(4, txdot.real())
      use item_sum <- decode.field(5, txdot.real())
      decode.success(Bid(
        ccsj:,
        let_date:,
        rank:,
        vendors: json.parse(vendors, decode.list(decode.string))
          |> result.unwrap([]),
        total:,
        item_sum:,
      ))
    },
  )
  |> result.unwrap([])
}

/// A bid whose item rows do not add up to its stated total, with what the
/// stored rows say about why.
type Gap {
  Gap(
    bid: Bid,
    /// What the rows kept after dropping repeats add up to.
    kept: Float,
    /// The part of that priced per day.
    per_day: Float,
  )
}

type Cause {
  TimeRows
  Repeats
  Unexplained
}

fn gaps(conn: Connection) -> List(Gap) {
  let amount = fn(extra: String) {
    "coalesce((select sum(i.quantity * i.price) from txdot_item i"
    <> extra
    <> " where i.ccsj = b.ccsj and i.let_date = b.let_date and i.rank = b.rank"
  }
  sqlight.query(
    "select b.ccsj, b.let_date, b.rank, b.vendors, b.total, b.item_sum, "
      <> amount("")
      <> "), 0.0), "
      <> amount(" join txdot_line l using (ccsj, let_date, seq)")
      <> " and l.unit = '$/D'), 0.0)
     from txdot_bid b where abs(b.item_sum - b.total) > 1.0",
    on: conn,
    with: [],
    expecting: {
      use ccsj <- decode.field(0, decode.string)
      use let_date <- decode.field(1, decode.string)
      use rank <- decode.field(2, decode.int)
      use vendors <- decode.field(3, decode.string)
      use total <- decode.field(4, txdot.real())
      use item_sum <- decode.field(5, txdot.real())
      use kept <- decode.field(6, txdot.real())
      use per_day <- decode.field(7, txdot.real())
      decode.success(Gap(
        bid: Bid(
          ccsj:,
          let_date:,
          rank:,
          vendors: json.parse(vendors, decode.list(decode.string))
            |> result.unwrap([]),
          total:,
          item_sum:,
        ),
        kept:,
        per_day:,
      ))
    },
  )
  |> result.unwrap([])
}

/// Why a bid's rows miss its total, as far as the rows themselves show.
/// Each test allows the same $1 that defines a gap.
fn cause(gap: Gap) -> Cause {
  let near = fn(a: Float, b: Float) { float.absolute_value(a -. b) <=. 1.0 }
  let missing = gap.bid.item_sum -. gap.bid.total
  case gap.per_day >. 0.0 && near(missing, gap.per_day) {
    True -> TimeRows
    False ->
      case near(gap.kept, gap.bid.total) {
        True -> Repeats
        False -> Unexplained
      }
  }
}

fn cause_text(cause: Cause) -> String {
  case cause {
    TimeRows -> "Rows priced per day"
    Repeats -> "Rows listed twice"
    Unexplained -> "Not explained"
  }
}

fn item_sum(conn: Connection, entry: Review) -> Document {
  let all = list.length(bids(conn))
  let distance = fn(g: Gap) {
    float.absolute_value(g.bid.item_sum -. g.bid.total)
  }
  let off =
    gaps(conn)
    |> list.sort(fn(a, b) { float.compare(distance(b), distance(a)) })
  let shares =
    list.filter(off, fn(g) { g.bid.total >. 0.0 })
    |> list.map(fn(g) { distance(g) /. g.bid.total })
  let caused = fn(wanted: Cause) {
    list.count(off, fn(g) { cause(g) == wanted })
  }
  document(
    entry,
    txdot_basis(
      conn,
      thousands(list.length(off)) <> " of " <> thousands(all) <> " bids",
    ),
    [
      Tile(
        label: "Bids",
        value: Count(list.length(off)),
        sub: "whose item rows add up to something else than the stated total",
      ),
      Tile(
        label: "The gap is rows priced per day",
        value: Count(caused(TimeRows)),
        sub: "the stated total leaves out the bid's time rows, unit $/D",
      ),
      Tile(
        label: "The gap is rows listed twice",
        value: Count(caused(Repeats)),
        sub: "the rows kept after dropping repeats add up to the total",
      ),
      Tile(
        label: "Not explained",
        value: Count(caused(Unexplained)),
        sub: "neither test accounts for the gap",
      ),
      Tile(
        label: "Median gap",
        value: case math.median(shares) {
          Ok(x) -> Share(x)
          Error(Nil) -> Words("—")
        },
        sub: "the gap as a share of the stated total",
      ),
    ],
    [
      Columns(
        title: "Size of the gap",
        x_label: "Gap as a share of the stated total",
        y_label: "Bids",
        unit: doc.Counts,
        bars: list.zip(
          ["Under 0.1%", "0.1–1%", "1–10%", "10–100%", "100%+"],
          math.histogram(shares, [0.0, 0.001, 0.01, 0.1, 1.0])
            |> list.map(int.to_float),
        ),
        expected: [],
        expected_label: "",
        note: "",
      ),
    ],
    [
      Table(
        title: "The bids",
        columns: [
          Column("Letting", False),
          Column("Let", False),
          Column("Rank", True),
          Column("Stated total", True),
          Column("Items add up to", True),
          Column("Gap", True),
          Column("The gap is", False),
        ],
        rows: list.take(off, shown)
          |> list.map(fn(g) {
            [
              letting_link(g.bid.ccsj, g.bid.let_date),
              doc.cell(Words(g.bid.let_date)),
              doc.cell(Count(g.bid.rank)),
              doc.cell(Dollars(g.bid.total)),
              doc.cell(Dollars(g.bid.item_sum)),
              doc.cell(Dollars(g.bid.item_sum -. g.bid.total)),
              doc.cell(Words(cause_text(cause(g)))),
            ]
          }),
        note: more(list.length(off)),
      ),
    ],
    [
      Definition(
        term: "The rule",
        formula: "Every page uses the bid's stated total. The item rows are used only for unit prices.",
        columns: ["bid_total_amount"],
        note: "",
      ),
      Definition(
        term: "Gap",
        formula: "The sum of quantity × unit price over the bid's item rows, minus the stated total. A bid is listed when the gap is more than $1 either way.",
        columns: [
          "bid_item_quantity",
          "bid_item_unit_price_amount",
          "bid_total_amount",
        ],
        note: "",
      ),
      Definition(
        term: "Rows priced per day",
        formula: "The gap equals, within $1, the sum of quantity × unit price over the bid's rows whose unit is $/D.",
        columns: [
          "measurement_unit",
          "bid_item_quantity",
          "bid_item_unit_price_amount",
        ],
        note: "These rows price the contract's time, not work. The bid tabs do not say why the stated total leaves them out.",
      ),
      Definition(
        term: "Rows listed twice",
        formula: "Tested when the first does not hold: the rows kept after dropping repeats add up to the stated total within $1.",
        columns: ["bid_item_sequence_number"],
        note: "",
      ),
    ],
  )
}

fn joint_bids(conn: Connection, entry: Review) -> Document {
  let all = bids(conn)
  let joint =
    list.filter(all, fn(b) {
      case b.vendors {
        [_, _, ..] -> True
        _ -> False
      }
    })
  document(
    entry,
    txdot_basis(
      conn,
      thousands(list.length(joint))
        <> " of "
        <> thousands(list.length(all))
        <> " bids",
    ),
    [
      Tile(
        label: "Joint bids",
        value: Count(list.length(joint)),
        sub: "bids made under two or more vendor names",
      ),
      Tile(
        label: "Of all bids",
        value: share_of(list.length(joint), list.length(all)),
        sub: "",
      ),
    ],
    [],
    [
      Table(
        title: "The joint bids",
        columns: [
          Column("Letting", False),
          Column("Let", False),
          Column("Rank", True),
          Column("Bidders", False),
          Column("Total", True),
        ],
        rows: list.map(joint, fn(b) {
          [
            letting_link(b.ccsj, b.let_date),
            doc.cell(Words(b.let_date)),
            doc.cell(Count(b.rank)),
            doc.cell(Words(string.join(b.vendors, " / "))),
            doc.cell(Dollars(b.total)),
          ]
        }),
        note: "",
      ),
    ],
    [
      Definition(
        term: "The rule",
        formula: "Vendor names that share one letting and one rank are one bid, counted once, with one total.",
        columns: ["vendor_name", "bid_rank_sequence_number"],
        note: "The source repeats every item row once for each name; one copy is kept.",
      ),
    ],
  )
}

fn rank_order(conn: Connection, entry: Review) -> Document {
  let lettings =
    bids(conn)
    |> list.group(fn(b) { #(b.ccsj, b.let_date) })
    |> dict.values
  let out_of_order =
    list.filter_map(lettings, fn(group) {
      let by_rank = list.sort(group, fn(a, b) { int.compare(a.rank, b.rank) })
      let totals = list.map(by_rank, fn(b) { b.total })
      use first <- result.try(list.first(by_rank))
      use lowest <- result.try(
        list.sort(group, fn(a, b) { float.compare(a.total, b.total) })
        |> list.first,
      )
      case totals == list.sort(totals, float.compare) {
        True -> Error(Nil)
        False -> Ok(#(first, lowest, list.length(group)))
      }
    })
    |> list.sort(fn(a, b) {
      string.compare({ a.0 }.let_date, { b.0 }.let_date)
      |> order.break_tie(string.compare({ a.0 }.ccsj, { b.0 }.ccsj))
    })
  let low_is_first =
    list.count(out_of_order, fn(found) { { found.0 }.rank == { found.1 }.rank })
  document(
    entry,
    txdot_basis(
      conn,
      thousands(list.length(out_of_order))
        <> " of "
        <> thousands(list.length(lettings))
        <> " lettings",
    ),
    [
      Tile(
        label: "Lettings",
        value: Count(list.length(out_of_order)),
        sub: "where the ranks do not run from the lowest total to the highest",
      ),
      Tile(
        label: "Of all lettings",
        value: share_of(list.length(out_of_order), list.length(lettings)),
        sub: "",
      ),
      Tile(
        label: "Lowest total is not rank 1",
        value: Count(list.length(out_of_order) - low_is_first),
        sub: "in the other "
          <> thousands(low_is_first)
          <> ", only later ranks are out of order",
      ),
    ],
    [],
    [
      Table(
        title: "The lettings",
        columns: [
          Column("Letting", False),
          Column("Let", False),
          Column("Bids", True),
          Column("Rank 1 total", True),
          Column("Lowest total", True),
          Column("Its rank", True),
        ],
        rows: list.map(out_of_order, fn(found) {
          let #(first, lowest, count) = found
          [
            letting_link(first.ccsj, first.let_date),
            doc.cell(Words(first.let_date)),
            doc.cell(Count(count)),
            doc.cell(Dollars(first.total)),
            doc.cell(Dollars(lowest.total)),
            doc.cell(Count(lowest.rank)),
          ]
        }),
        note: "",
      ),
    ],
    [
      Definition(
        term: "The rule",
        formula: "Every page sorts a letting's bids by total. The low bid is the lowest total, whatever its rank.",
        columns: ["bid_rank_sequence_number", "bid_total_amount"],
        note: "The rank may reflect a correction or an award decision the bid tabs do not explain, so the low bid here may not be the awarded bid.",
      ),
    ],
  )
}

// --- TxDOT item rows --------------------------------------------------------------

fn by_month(
  conn: Connection,
  entry: Review,
  kind: String,
  label: String,
  rule: String,
  whole: fn(Int, Int) -> Int,
) -> Document {
  let per_month = fn(kind: String) {
    sqlight.query(
      "select month, n from txdot_tally where kind = ? and key = 'all'
       order by month",
      on: conn,
      with: [sqlight.text(kind)],
      expecting: {
        use month <- decode.field(0, decode.string)
        use n <- decode.field(1, decode.int)
        decode.success(#(month, n))
      },
    )
    |> result.unwrap([])
  }
  let found = per_month(kind)
  let count = list.fold(found, 0, fn(sum, m) { sum + m.1 })
  let kept = items.total(conn, "rows")
  let of = whole(kept, count)
  let months = list.count(found, fn(m) { m.1 > 0 })
  document(
    entry,
    txdot_basis(
      conn,
      thousands(count) <> " of " <> thousands(of) <> " item rows",
    ),
    [
      Tile(label: label, value: Count(count), sub: ""),
      Tile(label: "Of all item rows", value: share_of(count, of), sub: ""),
      Tile(
        label: "Letting months",
        value: Count(months),
        sub: "of " <> int.to_string(list.length(found)) <> " have at least one",
      ),
    ],
    [
      Columns(
        title: label <> ", by letting month",
        x_label: "Letting month",
        y_label: "Rows",
        unit: doc.Counts,
        bars: list.map(found, fn(m) { #(m.0, int.to_float(m.1)) }),
        expected: [],
        expected_label: "",
        note: "",
      ),
    ],
    [],
    [
      Definition(
        term: "The rule",
        formula: rule,
        columns: [
          "bid_item_sequence_number",
          "bid_item_quantity",
          "bid_item_unit_price_amount",
        ],
        note: "",
      ),
    ],
  )
}

fn time_rows(conn: Connection, entry: Review) -> Document {
  // One row per bid and time row: #(letting, let date, rank, amount).
  let rows =
    sqlight.query(
      "select i.ccsj, i.let_date, i.rank, i.quantity * i.price
       from txdot_item i join txdot_line l using (ccsj, let_date, seq)
       where l.unit = '$/D' order by i.let_date, i.ccsj",
      on: conn,
      with: [],
      expecting: {
        use ccsj <- decode.field(0, decode.string)
        use let_date <- decode.field(1, decode.string)
        use rank <- decode.field(2, decode.int)
        use amount <- decode.field(3, txdot.real())
        decode.success(#(ccsj, let_date, rank, amount))
      },
    )
    |> result.unwrap([])
  let per_bid =
    list.group(rows, fn(r) { #(r.0, r.1, r.2) })
    |> dict.map_values(fn(_, group) { math.sum(list.map(group, fn(r) { r.3 })) })
  let lettings =
    list.group(rows, fn(r) { #(r.0, r.1) })
    |> dict.to_list
    |> list.sort(fn(a, b) {
      string.compare(a.0.1, b.0.1)
      |> order.break_tie(string.compare(a.0.0, b.0.0))
    })
  document(
    entry,
    txdot_basis(
      conn,
      thousands(list.length(rows))
        <> " of "
        <> thousands(items.total(conn, "rows"))
        <> " item rows",
    ),
    [
      Tile(
        label: "Rows priced per day",
        value: Count(list.length(rows)),
        sub: "",
      ),
      Tile(
        label: "Bids",
        value: Count(dict.size(per_bid)),
        sub: "that have at least one",
      ),
      Tile(label: "Lettings", value: Count(list.length(lettings)), sub: ""),
    ],
    [],
    [
      Table(
        title: "The lettings",
        columns: [
          Column("Letting", False),
          Column("Let", False),
          Column("Bids", True),
          Column("Rows per bid", True),
          Column("Smallest time amount", True),
          Column("Largest", True),
        ],
        rows: list.map(lettings, fn(letting) {
          let #(#(ccsj, let_date), group) = letting
          let ranks = list.map(group, fn(r) { r.2 }) |> list.unique
          let amounts =
            list.filter_map(ranks, fn(rank) {
              dict.get(per_bid, #(ccsj, let_date, rank))
            })
            |> list.sort(float.compare)
          [
            letting_link(ccsj, let_date),
            doc.cell(Words(let_date)),
            doc.cell(Count(list.length(ranks))),
            doc.cell(case list.length(ranks) {
              0 -> Words("—")
              n -> Count(list.length(group) / n)
            }),
            doc.cell(Dollars(list.first(amounts) |> result.unwrap(0.0))),
            doc.cell(Dollars(list.last(amounts) |> result.unwrap(0.0))),
          ]
        }),
        note: "A time amount is the sum of quantity × unit price over one bid's rows priced per day.",
      ),
    ],
    [
      Definition(
        term: "The rule",
        formula: "A row whose unit is $/D is left out of every price ratio, of the first-digit count and of the unbalance index.",
        columns: ["measurement_unit", "bid_item_description"],
        note: "These rows are described as a number of days. Their numbers are not a unit price for anything built, so a ratio to the estimate would not mean what the other ratios mean.",
      ),
    ],
  )
}

// --- federal ----------------------------------------------------------------------

fn zero_base(conn: Connection, entry: Review) -> Document {
  let all = federal.records(conn)
  let found =
    list.filter(all, fn(h) {
      case federal.base(h) {
        Ok(x) -> x <=. 0.0
        Error(Nil) -> False
      }
    })
  document(
    entry,
    Basis(
      source: federal.source_id,
      rows: thousands(list.length(found))
        <> " of "
        <> thousands(list.length(all))
        <> " awards",
      fetched_at: federal.fetched_at(conn),
      source_modified: "",
      excluded: [],
    ),
    [
      Tile(
        label: "Awards",
        value: Count(list.length(found)),
        sub: "whose base action obligated nothing",
      ),
    ],
    [],
    [
      Table(
        title: "The awards",
        columns: [
          Column("Award", False),
          Column("Agency", False),
          Column("Signed", False),
          Column("At award", True),
          Column("To date", True),
          Column("Actions", True),
        ],
        rows: list.map(found, fn(h) {
          [
            Cell(
              value: Words(h.award.piid),
              href: "https://www.usaspending.gov/award/" <> h.award.id,
            ),
            doc.cell(Words(h.award.sub_agency)),
            doc.cell(Words(h.award.date_signed)),
            doc.cell(Dollars(federal.base(h) |> result.unwrap(0.0))),
            doc.cell(Dollars(federal.obligated(h))),
            doc.cell(Count(list.length(h.actions))),
          ]
        }),
        note: "Each award links to its page on USAspending.gov.",
      ),
    ],
    [
      Definition(
        term: "The rule",
        formula: "Growth is (obligated to date − base) ÷ base. With a base of zero it is undefined, so the award is counted in the cohort and left out of every growth figure.",
        columns: ["modification_number", "federal_action_obligation"],
        note: "",
      ),
    ],
  )
}

fn amounts_differ(conn: Connection, entry: Review) -> Document {
  let reports = federal.reports(conn)
  let groups =
    list.group(reports, fn(r) { #(r.prime_award, r.sub_id, r.sub_uei) })
    |> dict.values
  let found =
    list.filter_map(groups, fn(filed) {
      use first <- result.try(list.first(filed))
      let amounts =
        list.map(filed, fn(r) { r.amount })
        |> list.unique
        |> list.sort(float.compare)
      case amounts {
        [lowest, _, ..] -> {
          let highest = list.last(amounts) |> result.unwrap(lowest)
          Ok(#(first, list.length(filed), lowest, highest))
        }
        _ -> Error(Nil)
      }
    })
    |> list.sort(fn(a, b) { float.compare(b.3, a.3) })
  let low = math.sum(list.map(found, fn(f) { f.2 }))
  let high = math.sum(list.map(found, fn(f) { f.3 }))
  document(
    entry,
    Basis(
      source: federal.source_id,
      rows: thousands(list.length(found))
        <> " of "
        <> thousands(list.length(groups))
        <> " subawards",
      fetched_at: federal.subawards_fetched_at(conn),
      source_modified: "",
      excluded: [],
    ),
    [
      Tile(
        label: "Subawards",
        value: Count(list.length(found)),
        sub: "whose reports state more than one amount",
      ),
      Tile(
        label: "If the lowest report stands",
        value: Dollars(low),
        sub: "the sum of each subaward's lowest reported amount",
      ),
      Tile(
        label: "If the highest stands",
        value: Dollars(high),
        sub: "the sum of each subaward's highest reported amount",
      ),
    ],
    [],
    [
      Table(
        title: "The subawards",
        columns: [
          Column("Prime award", False),
          Column("Prime contractor", False),
          Column("Subcontractor", False),
          Column("Subaward", False),
          Column("Reports", True),
          Column("Lowest", True),
          Column("Highest", True),
        ],
        rows: list.map(found, fn(f) {
          let #(first, count, lowest, highest) = f
          [
            Cell(
              value: Words(first.prime_piid),
              href: "https://www.usaspending.gov/award/" <> first.prime_award,
            ),
            doc.cell(Words(first.prime_name)),
            doc.cell(Words(first.sub_name)),
            doc.cell(Words(first.sub_id)),
            doc.cell(Count(count)),
            doc.cell(Dollars(lowest)),
            doc.cell(Dollars(highest)),
          ]
        }),
        note: "Each prime award links to its page on USAspending.gov.",
      ),
    ],
    [
      Definition(
        term: "The rule",
        formula: "A subaward whose reports state different amounts is counted as one subaward and one link, and is left out of every dollar figure.",
        columns: ["Sub-Award ID", "Sub-Recipient UEI", "Sub-Award Amount"],
        note: "The reports do not say which amount stands: a later report may correct an earlier one, or add to it.",
      ),
    ],
  )
}
