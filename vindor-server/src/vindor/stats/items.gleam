//// TxDOT bid tabulations, item by item: every bidder's unit price for every
//// pay item, pulled one letting month at a time.
////
//// Each month is read once and digested: the rows are stored for the letting
//// pages, each bid is scored against the engineer's estimate, and first
//// digits and price ratios are counted. A month whose row count and dollar
//// sum have not changed at the source is not fetched again.

import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/config
import vindor/db
import vindor/stats/http
import vindor/stats/store.{Finding}
import vindor/stats/txdot
import vindor_core/clock
import vindor_core/stats/math

/// Findings from the item rows are filed under this name.
pub const findings_source = "txdot-items"

/// Most rows one request may return. A month has at most about 70,000.
const page_limit = 200_000

// --- the pull -------------------------------------------------------------------

/// One bidder's price for one pay item.
pub type ItemRow {
  ItemRow(
    ccsj: String,
    let_date: String,
    rank: Int,
    seq: Int,
    code: String,
    description: String,
    unit: String,
    quantity: Float,
    price: Float,
    est_price: Float,
  )
}

/// What the source holds for one letting month.
pub type MonthCount {
  MonthCount(
    /// "2025-03"
    month: String,
    rows: Int,
    /// The sum of quantity times unit price, as the source prints it.
    dollars: String,
  )
}

const bidders_only = "bid_rank_sequence_number != 'EE'"

/// Rows and dollars per letting month, bidder rows only.
pub fn month_query() -> List(#(String, String)) {
  [
    #(
      "$select",
      "date_trunc_ym(project_actual_let_date) as month,"
        <> "count(*) as n,"
        <> "sum(bid_item_quantity*bid_item_unit_price_amount) as dollars",
    ),
    #("$where", bidders_only),
    #("$group", "month"),
    #("$order", "month"),
  ]
}

/// "2025-12" -> "2026-01".
pub fn next_month(month: String) -> Result(String, Nil) {
  case string.split(month, "-") |> list.map(int.parse) {
    [Ok(year), Ok(12)] -> Ok(int.to_string(year + 1) <> "-01")
    [Ok(year), Ok(m)] if m >= 1 && m < 12 ->
      Ok(
        int.to_string(year)
        <> "-"
        <> string.pad_start(int.to_string(m + 1), 2, "0"),
      )
    _ -> Error(Nil)
  }
}

/// Every bidder row of the lettings in one month.
pub fn item_query(month: String) -> Result(List(#(String, String)), Nil) {
  use next <- result.try(next_month(month))
  Ok([
    #(
      "$select",
      "controlling_project_id_ccsj as ccsj,"
        <> "project_actual_let_date as let_date,"
        <> "bid_rank_sequence_number as rank,"
        <> "bid_item_sequence_number as seq,"
        <> "bid_code as code,"
        <> "bid_item_description as description,"
        <> "measurement_unit as unit,"
        <> "bid_item_quantity as quantity,"
        <> "bid_item_unit_price_amount as price,"
        <> "engineer_s_estimate_unit as est_price",
    ),
    #(
      "$where",
      bidders_only
        <> " AND project_actual_let_date >= '"
        <> month
        <> "-01T00:00:00' AND project_actual_let_date < '"
        <> next
        <> "-01T00:00:00'",
    ),
    #("$limit", int.to_string(page_limit)),
  ])
}

pub fn parse_months(body: String) -> Result(List(MonthCount), String) {
  let text =
    decode.one_of(decode.string, [
      decode.float |> decode.map(float.to_string),
      decode.int |> decode.map(int.to_string),
    ])
  json.parse(
    body,
    decode.list({
      use month <- decode.field("month", decode.string)
      use rows <- decode.field("n", txdot.number())
      use dollars <- decode.optional_field("dollars", "", text)
      decode.success(MonthCount(
        month: string.slice(month, 0, 7),
        rows: float.round(rows),
        dollars:,
      ))
    }),
  )
  |> result.map_error(fn(e) {
    "the month counts did not decode: " <> string.inspect(e)
  })
}

pub fn parse_items(body: String) -> Result(List(ItemRow), String) {
  json.parse(
    body,
    decode.list({
      use ccsj <- decode.field("ccsj", decode.string)
      use let_date <- decode.field("let_date", decode.string)
      use rank <- decode.field("rank", txdot.number())
      use seq <- decode.field("seq", txdot.number())
      use code <- decode.optional_field("code", "", decode.string)
      use description <- decode.optional_field("description", "", decode.string)
      use unit <- decode.optional_field("unit", "", decode.string)
      use quantity <- decode.optional_field("quantity", 0.0, txdot.number())
      use price <- decode.optional_field("price", 0.0, txdot.number())
      use est_price <- decode.optional_field("est_price", 0.0, txdot.number())
      decode.success(ItemRow(
        ccsj:,
        let_date: string.slice(let_date, 0, 10),
        rank: float.round(rank),
        seq: float.round(seq),
        code:,
        description:,
        unit:,
        quantity:,
        price:,
        est_price:,
      ))
    }),
  )
  |> result.map_error(fn(e) {
    "the item rows did not decode: " <> string.inspect(e)
  })
}

// --- digesting one month ------------------------------------------------------

/// One bid scored against the engineer's estimate.
pub type Score {
  Score(
    ccsj: String,
    let_date: String,
    rank: Int,
    /// Item rows the bid has.
    items: Int,
    /// Of those, the ones with a quantity, a price and an estimate.
    scored: Int,
    /// The bid over the estimate, on the scored items.
    overall: Float,
    unbalance: Float,
  )
}

/// One month, ready to store.
pub type Month {
  Month(
    month: String,
    items: List(ItemRow),
    scores: List(Score),
    /// #(kind, key, count)
    tallies: List(#(String, String, Int)),
  )
}

/// Lower bounds of the bins for unit price ÷ estimate unit price.
pub const ratio_edges = [0.0, 0.25, 0.5, 0.8, 1.25, 2.0, 4.0]

pub const ratio_labels = [
  "under 0.25", "0.25–0.5", "0.5–0.8", "0.8–1.25", "1.25–2", "2–4", "4 and over",
]

/// Whether a row has a price to read: an alternate the bidder did not take
/// has quantity 0 and price 0.
fn priced(row: ItemRow) -> Bool {
  row.quantity >. 0.0 && row.price >. 0.0
}

/// Whether a row prices time, not work. Its unit is dollars per day and it
/// is described as a number of days, so its numbers are not a unit price
/// for anything built.
pub fn timed(unit: String) -> Bool {
  unit == time_unit
}

const time_unit = "$/D"

pub fn digest(month: String, rows: List(ItemRow)) -> Month {
  // A joint bid lists every item once per vendor name: keep one.
  let #(kept, duplicates) =
    list.fold(rows, #(dict.new(), 0), fn(acc, row) {
      let key = #(row.ccsj, row.let_date, row.rank, row.seq)
      case dict.has_key(acc.0, key) {
        True -> #(acc.0, acc.1 + 1)
        False -> #(dict.insert(acc.0, key, row), acc.1)
      }
    })
  let items = dict.values(kept)
  // Rows priced per day are stored, and left out of everything computed.
  let #(time_rows, work) = list.partition(items, fn(row) { timed(row.unit) })
  let bids =
    list.group(work, fn(row) { #(row.ccsj, row.let_date, row.rank) })
    |> dict.to_list
  let scores =
    list.filter_map(bids, fn(bid) {
      let #(#(ccsj, let_date, rank), group) = bid
      use #(overall, unbalance) <- result.try(
        math.unbalance(
          list.map(group, fn(r) { #(r.quantity, r.price, r.est_price) }),
        ),
      )
      Ok(Score(
        ccsj:,
        let_date:,
        rank:,
        items: list.length(group),
        scored: list.count(group, fn(r) { priced(r) && r.est_price >. 0.0 }),
        overall:,
        unbalance:,
      ))
    })

  let with_price = list.filter(work, priced)
  let comparable = list.filter(with_price, fn(r) { r.est_price >. 0.0 })
  let digits =
    list.filter_map(with_price, fn(r) { math.first_digit(r.price) })
    |> list.group(fn(d) { d })
  let digit_tallies =
    math.upto(1, 9)
    |> list.map(fn(d) {
      let n = dict.get(digits, d) |> result.map(list.length) |> result.unwrap(0)
      #("digit", int.to_string(d), n)
    })
  let ratio_tallies =
    math.histogram(
      list.map(comparable, fn(r) { r.price /. r.est_price }),
      ratio_edges,
    )
    |> list.index_map(fn(n, i) { #("ratio", int.to_string(i), n) })

  Month(
    month:,
    items:,
    scores:,
    tallies: list.flatten([
      [
        #("rows", "all", list.length(items)),
        #("duplicate", "all", duplicates),
        #("time", "all", list.length(time_rows)),
        #("unpriced", "all", list.length(work) - list.length(with_price)),
        #(
          "no-estimate",
          "all",
          list.length(with_price) - list.length(comparable),
        ),
        #("unscored", "all", list.length(bids) - list.length(scores)),
      ],
      digit_tallies,
      ratio_tallies,
    ]),
  )
}

fn meta_key(month: String) -> String {
  "txdot_items:" <> month
}

/// What a stored month was built from: the source's row count and dollar
/// sum, and the version of the rules in `digest`. Raise the version when
/// `digest` changes, so every stored month is built again.
fn fingerprint(count: MonthCount) -> String {
  "2|" <> int.to_string(count.rows) <> "|" <> count.dollars
}

fn forget_month(conn: Connection, month: String) -> Nil {
  let days = [sqlight.text(month <> "-%")]
  let run = fn(sql: String, with: List(sqlight.Value)) {
    let _ = sqlight.query(sql, on: conn, with:, expecting: decode.success(Nil))
    Nil
  }
  run("delete from txdot_item where let_date like ?", days)
  run("delete from txdot_line where let_date like ?", days)
  run("delete from txdot_score where let_date like ?", days)
  run("delete from txdot_tally where month = ?", [sqlight.text(month)])
  run("delete from meta where key = ?", [sqlight.text(meta_key(month))])
}

/// Replace what is stored for one month. All of it or none: a failed write
/// rolls the month back.
pub fn store_month(
  conn: Connection,
  month: Month,
  mark: String,
) -> Result(Nil, String) {
  let lines =
    list.fold(month.items, dict.new(), fn(seen, row) {
      let key = #(row.ccsj, row.let_date, row.seq)
      case dict.has_key(seen, key) {
        True -> seen
        False -> dict.insert(seen, key, row)
      }
    })
    |> dict.values
  let _ = sqlight.exec("begin immediate", conn)
  forget_month(conn, month.month)
  let written = {
    use _ <- result.try(store.insert_many(
      conn,
      "txdot_item",
      ["ccsj", "let_date", "rank", "seq", "quantity", "price"],
      list.map(month.items, fn(r) {
        [
          sqlight.text(r.ccsj),
          sqlight.text(r.let_date),
          sqlight.int(r.rank),
          sqlight.int(r.seq),
          sqlight.float(r.quantity),
          sqlight.float(r.price),
        ]
      }),
    ))
    use _ <- result.try(store.insert_many(
      conn,
      "txdot_line",
      ["ccsj", "let_date", "seq", "code", "description", "unit", "est_price"],
      list.map(lines, fn(r) {
        [
          sqlight.text(r.ccsj),
          sqlight.text(r.let_date),
          sqlight.int(r.seq),
          sqlight.text(r.code),
          sqlight.text(r.description),
          sqlight.text(r.unit),
          sqlight.float(r.est_price),
        ]
      }),
    ))
    use _ <- result.try(store.insert_many(
      conn,
      "txdot_score",
      ["ccsj", "let_date", "rank", "items", "scored", "overall", "unbalance"],
      list.map(month.scores, fn(s) {
        [
          sqlight.text(s.ccsj),
          sqlight.text(s.let_date),
          sqlight.int(s.rank),
          sqlight.int(s.items),
          sqlight.int(s.scored),
          sqlight.float(s.overall),
          sqlight.float(s.unbalance),
        ]
      }),
    ))
    store.insert_many(
      conn,
      "txdot_tally",
      ["month", "kind", "key", "n"],
      list.map(month.tallies, fn(t) {
        [
          sqlight.text(month.month),
          sqlight.text(t.0),
          sqlight.text(t.1),
          sqlight.int(t.2),
        ]
      }),
    )
  }
  case written {
    Ok(Nil) -> {
      store.set_meta(conn, meta_key(month.month), mark)
      let _ = sqlight.exec("commit", conn)
      Ok(Nil)
    }
    Error(message) -> {
      let _ = sqlight.exec("rollback", conn)
      Error(message)
    }
  }
}

pub type Pulled {
  Pulled(months: Int, fetched: Int, rows: Int, findings: Int)
}

/// `VINDOR_STATS_FRESH=1` fetches every month again, changed or not.
fn fresh() -> Bool {
  case config.get("VINDOR_STATS_FRESH") {
    Ok("") | Error(Nil) -> False
    Ok(_) -> True
  }
}

fn stored_months(conn: Connection) -> List(String) {
  sqlight.query(
    "select distinct month from txdot_tally order by month",
    on: conn,
    with: [],
    expecting: decode.at([0], decode.string),
  )
  |> result.unwrap([])
}

/// Fetch every month that changed at the source. `say` gets one line of
/// progress per month.
pub fn pull(
  conn: Connection,
  say: fn(String) -> Nil,
) -> Result(Pulled, String) {
  use reply <- result.try(http.get(txdot.endpoint, month_query()))
  use months <- result.try(parse_months(reply.body))
  use fetched <- result.try(
    list.try_fold(months, 0, fn(fetched, count) {
      case
        !fresh()
        && store.meta(conn, meta_key(count.month)) == Some(fingerprint(count))
      {
        True -> {
          say(count.month <> ": unchanged, kept")
          Ok(fetched)
        }
        False -> {
          use query <- result.try(
            item_query(count.month)
            |> result.replace_error("not a month: " <> count.month),
          )
          use reply <- result.try(http.get(txdot.endpoint, query))
          use rows <- result.try(parse_items(reply.body))
          let got = list.length(rows)
          use _ <- result.try(case got == count.rows && got < page_limit {
            True -> Ok(Nil)
            False ->
              Error(
                count.month
                <> ": the source counts "
                <> int.to_string(count.rows)
                <> " rows and sent "
                <> int.to_string(got)
                <> ". Kept what was stored.",
              )
          })
          use _ <- result.try(store_month(
            conn,
            digest(count.month, rows),
            fingerprint(count),
          ))
          say(count.month <> ": " <> txdot.thousands(got) <> " item prices")
          Ok(fetched + 1)
        }
      }
    }),
  )
  // A month the source no longer has.
  let current = list.map(months, fn(m) { m.month })
  stored_months(conn)
  |> list.filter(fn(month) { !list.contains(current, month) })
  |> list.each(fn(month) {
    db.transaction(conn, fn() { forget_month(conn, month) })
  })

  use _ <- result.try(refresh_vendor_digits(conn))
  store.set_meta(conn, "txdot_items_fetched_at", clock.now())
  store.set_meta(conn, "txdot_items_source_modified", reply.last_modified)
  let found = findings(conn)
  store.replace_findings(conn, findings_source, found)
  Ok(Pulled(
    months: list.length(months),
    fetched:,
    rows: total(conn, "rows"),
    findings: list.length(found),
  ))
}

// --- reading it back -------------------------------------------------------------

/// Counts of one kind over every month, by key.
pub fn tally(conn: Connection, kind: String) -> Dict(String, Int) {
  sqlight.query(
    "select key, sum(n) from txdot_tally where kind = ? group by key",
    on: conn,
    with: [sqlight.text(kind)],
    expecting: {
      use key <- decode.field(0, decode.string)
      use n <- decode.field(1, decode.int)
      decode.success(#(key, n))
    },
  )
  |> result.unwrap([])
  |> dict.from_list
}

pub fn total(conn: Connection, kind: String) -> Int {
  dict.get(tally(conn, kind), "all") |> result.unwrap(0)
}

/// How many unit prices start with 1, 2, … 9.
pub fn digit_counts(conn: Connection) -> List(Int) {
  let counts = tally(conn, "digit")
  math.upto(1, 9)
  |> list.map(fn(d) { dict.get(counts, int.to_string(d)) |> result.unwrap(0) })
}

/// How many unit prices fall in each bin of `ratio_edges`.
pub fn ratio_counts(conn: Connection) -> List(Int) {
  let counts = tally(conn, "ratio")
  list.index_map(ratio_edges, fn(_, i) {
    dict.get(counts, int.to_string(i)) |> result.unwrap(0)
  })
}

/// Count each vendor's first digits again from the stored rows: the same
/// rows the first-digit count for all prices uses, less the joint bids,
/// whose prices belong to no single vendor.
pub fn refresh_vendor_digits(conn: Connection) -> Result(Nil, String) {
  sqlight.exec("begin immediate;
     delete from txdot_vendor_digit;
     insert into txdot_vendor_digit (vendor, digit, n)
     select json_extract(b.vendors, '$[0]'),
            cast(substr(printf('%.15e', i.price), 1, 1) as integer),
            count(*)
     from txdot_item i
     join txdot_bid b using (ccsj, let_date, rank)
     join txdot_line l using (ccsj, let_date, seq)
     where i.quantity > 0 and i.price > 0 and l.unit != '" <> time_unit <> "'
       and json_array_length(b.vendors) = 1
     group by 1, 2;
     commit;", conn)
  |> result.map_error(fn(e) {
    let _ = sqlight.exec("rollback", conn)
    "counting first digits by vendor: " <> e.message
  })
}

/// Each vendor that bid alone, with how many of its unit prices start with
/// 1, 2, … 9.
pub fn vendor_digits(conn: Connection) -> List(#(String, List(Int))) {
  sqlight.query(
    "select vendor, digit, n from txdot_vendor_digit order by vendor, digit",
    on: conn,
    with: [],
    expecting: {
      use vendor <- decode.field(0, decode.string)
      use digit <- decode.field(1, decode.int)
      use n <- decode.field(2, decode.int)
      decode.success(#(vendor, digit, n))
    },
  )
  |> result.unwrap([])
  |> list.chunk(fn(row) { row.0 })
  |> list.filter_map(fn(rows) {
    use first <- result.try(list.first(rows))
    let counts = dict.from_list(list.map(rows, fn(r) { #(r.1, r.2) }))
    Ok(#(
      first.0,
      math.upto(1, 9)
        |> list.map(fn(d) { dict.get(counts, d) |> result.unwrap(0) }),
    ))
  })
}

/// One letting's lump-sum mobilization item, as shares of a total.
pub type Mobilization {
  Mobilization(
    ccsj: String,
    let_date: String,
    /// The engineer's lump sum over the engineer's estimate for the
    /// contract, when both are there.
    estimate: Result(Float, Nil),
    /// The low bid's price for the item over its stated total.
    low: Result(Float, Nil),
    /// The same for every other bid.
    others: List(Float),
  )
}

/// Every letting with one item described as MOBILIZATION and priced as a
/// lump sum. Call-out and emergency mobilization, priced per each, are not
/// this item.
pub fn mobilization(conn: Connection) -> List(Mobilization) {
  sqlight.query(
    "select l.ccsj, l.let_date, l.est_price, t.estimate, b.rank, b.total,
            i.quantity * i.price,
            (select x.rank from txdot_bid x
             where x.ccsj = l.ccsj and x.let_date = l.let_date
             order by x.total, x.rank limit 1)
     from txdot_line l
     join txdot_letting t using (ccsj, let_date)
     join txdot_item i using (ccsj, let_date, seq)
     join txdot_bid b using (ccsj, let_date, rank)
     where l.description = 'MOBILIZATION' and l.unit = 'LS'
     order by l.ccsj, l.let_date, b.total, b.rank",
    on: conn,
    with: [],
    expecting: {
      use ccsj <- decode.field(0, decode.string)
      use let_date <- decode.field(1, decode.string)
      use lump <- decode.field(2, txdot.real())
      use estimate <- decode.field(3, txdot.real())
      use rank <- decode.field(4, decode.int)
      use total <- decode.field(5, txdot.real())
      use amount <- decode.field(6, txdot.real())
      use low_rank <- decode.field(7, decode.int)
      decode.success(#(
        #(ccsj, let_date),
        #(lump, estimate),
        #(rank, total, amount),
        low_rank,
      ))
    },
  )
  |> result.unwrap([])
  |> list.chunk(fn(row) { row.0 })
  |> list.filter_map(fn(rows) {
    use first <- result.try(list.first(rows))
    let #(#(ccsj, let_date), #(lump, estimate), _, low_rank) = first
    let share = fn(row: #(a, b, #(Int, Float, Float), Int)) {
      let #(_, total, amount) = row.2
      case total >. 0.0 && amount >. 0.0 {
        True -> Ok(amount /. total)
        False -> Error(Nil)
      }
    }
    let #(low, rest) = list.partition(rows, fn(row) { row.2.0 == low_rank })
    Ok(Mobilization(
      ccsj:,
      let_date:,
      estimate: case lump >. 0.0 && estimate >. 0.0 {
        True -> Ok(lump /. estimate)
        False -> Error(Nil)
      },
      low: list.first(low) |> result.try(share),
      others: list.filter_map(rest, share),
    ))
  })
}

/// What the stored item rows hold that the pages handle by a rule.
pub fn findings(conn: Connection) -> List(store.Finding) {
  [
    #(
      "txdot-items-unpriced",
      "unbalanced-bidding",
      total(conn, "unpriced"),
      "Item rows with no quantity or no price",
      "Mostly alternates a bidder did not take: quantity 0 and price 0. They are left out of every price ratio and of the first-digit count.",
    ),
    #(
      "txdot-items-duplicate",
      "",
      total(conn, "duplicate"),
      "Item rows listed more than once",
      "Rows that share a letting, a rank and an item sequence number. A joint bid lists every item once under each vendor name, and some bids by one vendor list every row twice. One copy is kept.",
    ),
    #(
      "txdot-items-time",
      "unbalanced-bidding",
      total(conn, "time"),
      "Item rows priced per day",
      "Their unit is $/D and they are described as a number of days. They price time, not work, so they are left out of every price ratio, of the first-digit count and of the unbalance index.",
    ),
    #(
      "txdot-items-no-estimate",
      "unbalanced-bidding",
      total(conn, "no-estimate"),
      "Priced items with no engineer's unit estimate",
      "There is nothing to compare the bid price with, so they are left out of the ratios.",
    ),
    #(
      "txdot-items-unscored",
      "unbalanced-bidding",
      total(conn, "unscored"),
      "Bids with no item that can be compared",
      "No row of the bid has a quantity, a price and an estimate, so the bid has no unbalance index.",
    ),
  ]
  |> list.filter(fn(f) { f.2 > 0 })
  |> list.map(fn(f) {
    Finding(
      id: f.0,
      problem: f.1,
      title: f.3,
      reason: f.4,
      source: findings_source,
      count: f.2,
    )
  })
}

/// A scored bid with its place in the letting.
pub type Scored {
  Scored(
    ccsj: String,
    let_date: String,
    rank: Int,
    /// 1 for the lowest total in the letting.
    position: Int,
    /// Bids in the letting.
    bids: Int,
    total: Float,
    estimate: Float,
    scored: Int,
    overall: Float,
    unbalance: Float,
  )
}

/// Every scored bid. Position is by stated total, as on the other pages.
pub fn scored(conn: Connection) -> List(Scored) {
  sqlight.query(
    "select b.ccsj, b.let_date, b.rank, b.total, l.estimate,
            s.scored, s.overall, s.unbalance
     from txdot_bid b
     join txdot_letting l using (ccsj, let_date)
     left join txdot_score s using (ccsj, let_date, rank)
     order by b.ccsj, b.let_date, b.total, b.rank",
    on: conn,
    with: [],
    expecting: {
      use ccsj <- decode.field(0, decode.string)
      use let_date <- decode.field(1, decode.string)
      use rank <- decode.field(2, decode.int)
      use total <- decode.field(3, txdot.real())
      use estimate <- decode.field(4, txdot.real())
      use scored <- decode.field(5, decode.optional(decode.int))
      use overall <- decode.field(6, decode.optional(txdot.real()))
      use unbalance <- decode.field(7, decode.optional(txdot.real()))
      decode.success(#(
        #(ccsj, let_date),
        rank,
        total,
        estimate,
        scored,
        overall,
        unbalance,
      ))
    },
  )
  |> result.unwrap([])
  |> list.chunk(fn(row) { row.0 })
  |> list.flat_map(fn(letting) {
    let bids = list.length(letting)
    list.index_map(letting, fn(row, i) {
      case row.4, row.5, row.6 {
        Some(scored), Some(overall), Some(unbalance) ->
          Ok(Scored(
            ccsj: row.0.0,
            let_date: row.0.1,
            rank: row.1,
            position: i + 1,
            bids:,
            total: row.2,
            estimate: row.3,
            scored:,
            overall:,
            unbalance:,
          ))
        _, _, _ -> Error(Nil)
      }
    })
    |> result.values
  })
}

/// One bidder's price for one pay item of a letting, with the item beside it.
pub type Priced {
  Priced(
    rank: Int,
    seq: Int,
    code: String,
    description: String,
    unit: String,
    quantity: Float,
    price: Float,
    est_price: Float,
  )
}

pub fn letting_items(
  conn: Connection,
  ccsj: String,
  let_date: String,
) -> List(Priced) {
  sqlight.query(
    "select i.rank, i.seq, l.code, l.description, l.unit,
            i.quantity, i.price, l.est_price
     from txdot_item i join txdot_line l using (ccsj, let_date, seq)
     where i.ccsj = ? and i.let_date = ?
     order by i.seq, i.rank",
    on: conn,
    with: [sqlight.text(ccsj), sqlight.text(let_date)],
    expecting: {
      use rank <- decode.field(0, decode.int)
      use seq <- decode.field(1, decode.int)
      use code <- decode.field(2, decode.string)
      use description <- decode.field(3, decode.string)
      use unit <- decode.field(4, decode.string)
      use quantity <- decode.field(5, txdot.real())
      use price <- decode.field(6, txdot.real())
      use est_price <- decode.field(7, txdot.real())
      decode.success(Priced(
        rank:,
        seq:,
        code:,
        description:,
        unit:,
        quantity:,
        price:,
        est_price:,
      ))
    },
  )
  |> result.unwrap([])
}
