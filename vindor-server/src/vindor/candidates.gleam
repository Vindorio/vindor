//// Open candidates: the live federal software contracts the public could
//// build in the open, and the reasons why (docs/prd/open-candidates.md).
////
//// The daily refresh reads the contract graph (`graph.db`, read-only), keeps
//// the live software awards, gives each the signals `vindor_core/candidates`
//// finds, and replaces the `open_candidates` table in the server's own
//// database with them in one transaction. GET /api/open-candidates reads
//// that table. The SQL here only narrows the awards down; the rules in
//// `vindor_core/candidates` decide. No amount of any award is read.
////
//// The shared-need signal (5) reads the graph's `text_neighbours` table
//// (`vindor/graph/neighbours`, `make graph-neighbours`): the other offices
//// with a live software award whose text is close to this one's. A graph
//// without that table gives no signal 5, and the build says so once. For
//// each candidate with signal 5, up to `max_buyers` of those offices,
//// closest first, go into `candidate_buyers` with it, for the page to name.

import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/alternatives
import vindor/db
import vindor/graph
import vindor_core/api/open_candidates.{
  type Candidate, type Listing, Candidate, Counts, Listing,
}
import vindor_core/candidates.{type CitedEntry, type Kind}
import vindor_core/clock

/// How many candidates a page holds unless it asks, and at most.
pub const default_limit = 50

pub const max_limit = 200

/// How many agencies the listing names for the page's agency filter.
const max_agencies = 40

/// How many of the other offices that buy similar work a candidate names.
pub const max_buyers = 10

/// How many rows go into one insert.
const chunk = 1000

/// The awards in the graph that might be live software work, for a query
/// over `awards a` with the day as `?1`: it ends after today and its codes
/// are the ones `candidates.is_software` reads (the rule itself still runs
/// on each row). `vindor/graph/neighbours` compares the texts of the same
/// awards.
pub const live_software_sql = "a.current_end_date > ?1
       and (a.naics like '5415%' or a.naics in ('513210', '518210')
         or a.psc like 'D%' or a.psc like '7%')"

/// One live award as the graph gives it, before the rules run.
type Row {
  Row(
    piid: String,
    office_code: String,
    office_name: String,
    agency: String,
    text: String,
    text_id: Int,
    uei: String,
    company: String,
    award: candidates.Award,
    first_start: String,
  )
}

/// An office with a live software award whose text is close to some text:
/// its code, name and agency, and the closest of those texts' cosine.
pub type Buyer {
  Buyer(code: String, name: String, agency: String, cos: Float)
}

/// For each text, the offices with a live software award whose text is a
/// close neighbour of it (the text itself included), each once.
type Buyers =
  dict.Dict(Int, List(Buyer))

/// Build the table from the graph at `graph_path`, as of `today`
/// (YYYY-MM-DD). Returns how many candidates it holds. On any failure the
/// rows built before stay.
pub fn build(
  conn: Connection,
  graph_path: String,
  today: String,
) -> Result(Int, String) {
  use read <- result.try(
    graph.with(graph_path, fn(graph) { read_graph(graph, today) })
    |> result.replace_error("no contract graph at " <> graph_path),
  )
  use #(rows, data_from, data_to, buyers) <- result.try(read)
  let kept =
    list.filter(rows, fn(row) {
      candidates.is_software(row.award.naics, row.award.psc)
    })
  let cited = cited_entries(conn)
  use _ <- result.try(
    store(conn, kept, today, data_from, data_to, cited, buyers)
    |> result.map_error(fn(e) {
      "could not store the candidates: " <> e.message
    }),
  )
  Ok(list.length(kept))
}

/// Every alternatives-feed entry where a source names the vendor for one of
/// its events, with its UEIs: the cited-record signal (6) can only ever
/// come from one of these. Empty without a stored feed.
fn cited_entries(conn: Connection) -> List(CitedEntry) {
  case alternatives.latest(conn) {
    Some(feed) ->
      list.filter_map(feed.entries, fn(entry) {
        case entry.company, list.any(entry.record, fn(e) { e.vendor_named }) {
          Some(company), True ->
            Ok(candidates.CitedEntry(
              entry_id: entry.id,
              entry_title: entry.title,
              ueis: company.ueis,
            ))
          _, _ -> Error(Nil)
        }
      })
    None -> []
  }
}

/// The live awards whose codes might be software, with what the rules need,
/// the first and last action date in the graph, and who else buys each text.
fn read_graph(
  graph: Connection,
  today: String,
) -> Result(#(List(Row), String, String, Buyers), String) {
  use dates <- result.try(
    sqlight.query(
      "select coalesce(min(last_action_date), ''),
              coalesce(max(last_action_date), '')
       from awards",
      on: graph,
      with: [],
      expecting: {
        use from <- decode.field(0, decode.string)
        use to <- decode.field(1, decode.string)
        decode.success(#(from, to))
      },
    )
    |> result.map_error(fn(e) { e.message }),
  )
  let #(data_from, data_to) = case dates {
    [first, ..] -> first
    [] -> #("", "")
  }
  // first_start: the same company's earliest start at this office, over
  // every award in the graph, live or not. No company or no office: none.
  use rows <- result.try(
    sqlight.query(
      "select a.piid, a.office_code, coalesce(o.name, ''), coalesce(o.agency, ''),
       coalesce(t.text, ''), coalesce(a.text_id, 0), a.recipient_uei,
       coalesce(nullif(c.name, ''), a.recipient_name, ''),
       a.naics, a.psc, a.extent_competed, a.offers,
       a.current_end_date, a.potential_end_date,
       case when a.recipient_uei = '' or a.office_code = '' then ''
         else coalesce((select min(b.start_date) from awards b
           where b.office_code = a.office_code
             and b.recipient_uei = a.recipient_uei
             and b.start_date != ''), '')
       end
     from awards a
     left join offices o on o.code = a.office_code
     left join texts t on t.id = a.text_id
     left join companies c on c.uei = a.recipient_uei
     where "
        <> live_software_sql
        <> "
     order by a.piid, a.key",
      on: graph,
      with: [sqlight.text(today)],
      expecting: row_decoder(),
    )
    |> result.map_error(fn(e) { e.message }),
  )
  Ok(#(rows, data_from, data_to, buyers(graph, today)))
}

/// Who else buys each text: for every pair in `text_neighbours` at or above
/// the shown cosine (a text is its own neighbour at 1.0), the offices with a
/// live software award for the neighbour. Empty, with one line said, when
/// the graph has no `text_neighbours` table yet.
fn buyers(graph: Connection, today: String) -> Buyers {
  let pairs = sqlight.query("select n.text_id, a.office_code,
         coalesce(nullif(o.name, ''), a.office_code), coalesce(o.agency, ''),
         max(n.cos)
       from text_neighbours n
       join awards a on a.text_id = n.neighbour_id
       left join offices o on o.code = a.office_code
       where n.cos >= ?2 and a.office_code != ''
         and " <> live_software_sql <> "
       group by n.text_id, a.office_code", on: graph, with: [
      sqlight.text(today),
      sqlight.float(candidates.shared_need_cosine),
    ], expecting: {
      use text_id <- decode.field(0, decode.int)
      use code <- decode.field(1, decode.string)
      use name <- decode.field(2, decode.string)
      use agency <- decode.field(3, decode.string)
      use cos <- decode.field(4, decode.float)
      decode.success(#(text_id, Buyer(code:, name:, agency:, cos:)))
    })
  case pairs {
    Ok(pairs) ->
      list.fold(pairs, dict.new(), fn(acc, pair) {
        dict.upsert(acc, pair.0, fn(offices) {
          [pair.1, ..option.unwrap(offices, [])]
        })
      })
    Error(e) -> {
      io.println(
        "open candidates: no shared-need signal, the graph has no text_neighbours ("
        <> e.message
        <> "): run make graph-neighbours",
      )
      dict.new()
    }
  }
}

/// The offices other than the award's own that buy work close to its text.
fn other_offices(row: Row, buyers: Buyers) -> List(Buyer) {
  dict.get(buyers, row.text_id)
  |> result.unwrap([])
  |> list.filter(fn(buyer) { buyer.code != row.office_code })
}

/// The offices a candidate names: never its own office, closest first, then
/// by name, at most `max_buyers`.
pub fn closest_buyers(buyers: List(Buyer), own: String) -> List(Buyer) {
  buyers
  |> list.filter(fn(buyer) { buyer.code != own })
  |> list.sort(fn(a, b) {
    case float.compare(b.cos, a.cos) {
      order.Eq -> string.compare(a.name, b.name)
      other -> other
    }
  })
  |> list.take(max_buyers)
}

fn row_decoder() -> decode.Decoder(Row) {
  use piid <- decode.field(0, decode.string)
  use office_code <- decode.field(1, decode.string)
  use office_name <- decode.field(2, decode.string)
  use agency <- decode.field(3, decode.string)
  use text <- decode.field(4, decode.string)
  use text_id <- decode.field(5, decode.int)
  use uei <- decode.field(6, decode.string)
  use company <- decode.field(7, decode.string)
  use naics <- decode.field(8, decode.string)
  use psc <- decode.field(9, decode.string)
  use extent_competed <- decode.field(10, decode.string)
  use offers <- decode.field(11, decode.optional(decode.int))
  use current_end <- decode.field(12, decode.string)
  use potential_end <- decode.field(13, decode.string)
  use first_start <- decode.field(14, decode.string)
  decode.success(Row(
    piid:,
    office_code:,
    office_name:,
    agency:,
    text: first_line(text),
    text_id:,
    uei:,
    company:,
    award: candidates.Award(
      naics:,
      psc:,
      extent_competed:,
      offers:,
      current_end:,
      potential_end:,
    ),
    first_start:,
  ))
}

fn first_line(text: String) -> String {
  text
  |> string.trim
  |> string.split("\n")
  |> list.first
  |> result.unwrap("")
  |> string.trim
}

/// A row's signals, in the order the page shows them.
fn row_signals(
  row: Row,
  today: String,
  cited: List(CitedEntry),
  buyers: Buyers,
) -> List(candidates.Signal) {
  list.flatten([
    candidates.signals(row.award, row.first_start, today),
    candidates.shared_signal(list.length(other_offices(row, buyers))),
    candidates.cited_signal(row.uei, cited),
  ])
}

/// The `candidate_buyers` rows of one candidate, as the JSON the insert
/// reads: none without the shared-need signal.
fn buyer_rows(
  row: Row,
  signals: List(candidates.Signal),
  buyers: Buyers,
) -> List(json.Json) {
  case list.any(signals, fn(s) { candidates.kind(s) == candidates.Shared }) {
    False -> []
    True ->
      closest_buyers(other_offices(row, buyers), row.office_code)
      |> list.index_map(fn(buyer, rank) {
        json.preprocessed_array([
          json.string(row.piid),
          json.string(row.office_code),
          json.string(buyer.code),
          json.string(buyer.name),
          json.string(buyer.agency),
          json.int(rank),
        ])
      })
  }
}

/// One row of the table, as the JSON the insert reads.
fn row_json(row: Row, signals: List(candidates.Signal)) -> json.Json {
  let has = fn(kind: Kind) {
    case list.any(signals, fn(s) { candidates.kind(s) == kind }) {
      True -> 1
      False -> 0
    }
  }
  let flag = fn(yes: Bool) {
    case yes {
      True -> 1
      False -> 0
    }
  }
  let cited_entry =
    list.find(signals, fn(s) { candidates.kind(s) == candidates.Cited })
    |> result.map(fn(s) {
      case s {
        candidates.CitedRecord(entry_id:, ..) -> entry_id
        _ -> ""
      }
    })
    |> result.unwrap("")
  json.preprocessed_array([
    json.string(row.piid),
    json.string(row.office_code),
    json.string(row.office_name),
    json.string(row.agency),
    json.string(row.text),
    json.string(row.uei),
    json.string(row.company),
    json.string(string.trim(row.award.naics)),
    json.string(string.trim(row.award.psc)),
    json.string(string.slice(
      candidates.end_date(row.award.current_end, row.award.potential_end),
      0,
      10,
    )),
    json.int(list.length(signals)),
    json.int(has(candidates.Custom)),
    json.int(has(candidates.OneWay)),
    json.int(has(candidates.Hold)),
    json.int(has(candidates.Rebid)),
    json.int(has(candidates.Shared)),
    json.int(has(candidates.Cited)),
    json.string(cited_entry),
    json.int(flag(candidates.is_not_competed(row.award.extent_competed))),
    json.int(flag(candidates.is_one_offer(row.award.offers))),
    json.string(
      json.to_string(
        json.array(signals, fn(s) {
          open_candidates.signal_to_json(#(
            candidates.code(s),
            candidates.words(s),
          ))
        }),
      ),
    ),
  ])
}

const columns = "piid, office_code, office_name, agency, text, uei, company,
  naics, psc, end_date, signal_count, custom, one_way_in, long_hold,
  rebid_soon, shared_need, cited, cited_entry, not_competed, one_offer, signals"

const buyer_columns = "piid, office_code, buyer_code, buyer_name, buyer_agency,
  rank"

/// Replace every row, and the build's dates, in one transaction.
fn store(
  conn: Connection,
  rows: List(Row),
  today: String,
  data_from: String,
  data_to: String,
  cited: List(CitedEntry),
  buyers: Buyers,
) -> Result(Nil, sqlight.Error) {
  use _ <- result.try(sqlight.exec("begin immediate", conn))
  let written = {
    use _ <- result.try(sqlight.exec("delete from open_candidates", conn))
    use _ <- result.try(sqlight.exec("delete from candidate_buyers", conn))
    use _ <- result.try(
      list.sized_chunk(rows, chunk)
      |> list.try_each(fn(rows) {
        let signed =
          list.map(rows, fn(row) {
            #(row, row_signals(row, today, cited, buyers))
          })
        let body =
          json.to_string(
            json.array(signed, fn(pair) { row_json(pair.0, pair.1) }),
          )
        use _ <- result.try(sqlight.query(
          "insert into open_candidates (" <> columns <> ")
           select " <> extracts(columns) <> " from json_each(?1)",
          on: conn,
          with: [
            sqlight.text(body),
          ],
          expecting: decode.success(Nil),
        ))
        let named =
          list.flat_map(signed, fn(pair) { buyer_rows(pair.0, pair.1, buyers) })
        case named {
          [] -> Ok([])
          named ->
            sqlight.query(
              "insert or ignore into candidate_buyers (" <> buyer_columns <> ")
               select " <> extracts(buyer_columns) <> " from json_each(?1)",
              on: conn,
              with: [
                sqlight.text(json.to_string(json.preprocessed_array(named))),
              ],
              expecting: decode.success(Nil),
            )
        }
      }),
    )
    [
      #("open_candidates_built", clock.now()),
      #("open_candidates_data_from", data_from),
      #("open_candidates_data_to", data_to),
      #("open_candidates_rules", candidates.rules_version),
    ]
    |> list.try_each(fn(pair) {
      sqlight.query(
        "insert into settings (key, value) values (?1, ?2)
         on conflict (key) do update set value = excluded.value",
        on: conn,
        with: [sqlight.text(pair.0), sqlight.text(pair.1)],
        expecting: decode.success(Nil),
      )
    })
  }
  case written {
    Ok(_) -> sqlight.exec("commit", conn)
    Error(e) -> {
      let _ = sqlight.exec("rollback", conn)
      Error(e)
    }
  }
}

/// `json_extract(value, '$[0]'), …` for every column.
fn extracts(columns: String) -> String {
  string.split(columns, ",")
  |> list.index_map(fn(_, i) {
    "json_extract(value, '$[" <> int.to_string(i) <> "]')"
  })
  |> string.join(", ")
}

/// The column that holds a signal. The codes are fixed words, and the
/// columns are named after them.
fn column(kind: Kind) -> String {
  candidates.kind_code(kind)
}

/// The candidates as the page asks for them: at one agency, held by one
/// alternatives-feed entry's companies, with one signal, ranked by how
/// many signals they have, then soonest to end. An unknown `entry` id
/// matches no row, not an error.
pub fn listing(
  conn: Connection,
  agency agency: Option(String),
  entry entry: Option(String),
  signal signal: Option(Kind),
  limit limit: Int,
  offset offset: Int,
) -> Listing {
  let agency = option.unwrap(agency, "")
  let entry = option.unwrap(entry, "")
  let where =
    "where (?1 = '' or agency = ?1) and (?2 = '' or cited_entry = ?2) and "
    <> case signal {
      Some(kind) -> column(kind) <> " = 1"
      None -> "1"
    }
  let found =
    sqlight.query(
      "select piid, office_code, office_name, agency, text, uei, company,
         naics, psc, end_date, signals, cited_entry
       from open_candidates " <> where <> "
       order by signal_count desc, end_date, rowid
       limit ?3 offset ?4",
      on: conn,
      with: [
        sqlight.text(agency),
        sqlight.text(entry),
        sqlight.int(int.clamp(limit, 1, max_limit)),
        sqlight.int(int.max(offset, 0)),
      ],
      expecting: candidate_decoder(),
    )
    |> result.unwrap([])
    |> with_buyers(conn, _)
  let total =
    db.scalar(conn, "select count(*) from open_candidates " <> where, [
      sqlight.text(agency),
      sqlight.text(entry),
    ])
  let counts =
    sqlight.query(
      "select count(*), coalesce(sum(not_competed), 0),
         coalesce(sum(one_offer), 0), count(distinct office_code),
         coalesce(sum(rebid_soon), 0),
         coalesce(sum(signal_count >= 2), 0)
       from open_candidates",
      on: conn,
      with: [],
      expecting: {
        use live_software <- decode.field(0, decode.int)
        use not_competed <- decode.field(1, decode.int)
        use one_offer <- decode.field(2, decode.int)
        use offices <- decode.field(3, decode.int)
        use rebid_soon <- decode.field(4, decode.int)
        use two_or_more <- decode.field(5, decode.int)
        decode.success(Counts(
          live_software:,
          not_competed:,
          one_offer:,
          offices:,
          rebid_soon:,
          two_or_more:,
        ))
      },
    )
  let counts = case counts {
    Ok([counts, ..]) -> counts
    _ -> Counts(0, 0, 0, 0, 0, 0)
  }
  let agencies =
    sqlight.query(
      "select agency, count(*) as n from open_candidates
       where agency != ''
       group by agency
       order by n desc, agency
       limit ?1",
      on: conn,
      with: [sqlight.int(max_agencies)],
      expecting: {
        use name <- decode.field(0, decode.string)
        use count <- decode.field(1, decode.int)
        decode.success(#(name, count))
      },
    )
    |> result.unwrap([])
  Listing(
    rules_version: db.setting(
      conn,
      "open_candidates_rules",
      candidates.rules_version,
    ),
    data_from: db.setting(conn, "open_candidates_data_from", ""),
    data_to: db.setting(conn, "open_candidates_data_to", ""),
    built: db.setting(conn, "open_candidates_built", ""),
    counts:,
    agencies:,
    total:,
    candidates: found,
  )
}

/// The page's candidates, each with the other offices it names, read in one
/// query for the whole page.
fn with_buyers(conn: Connection, found: List(Candidate)) -> List(Candidate) {
  let keys =
    json.to_string(
      json.array(found, fn(c) {
        json.preprocessed_array([
          json.string(c.piid),
          json.string(c.office_code),
        ])
      }),
    )
  let named =
    sqlight.query(
      "select b.piid, b.office_code, b.buyer_name, b.buyer_agency
       from json_each(?1) k
       join candidate_buyers b
         on b.piid = json_extract(k.value, '$[0]')
        and b.office_code = json_extract(k.value, '$[1]')
       order by b.piid, b.office_code, b.rank",
      on: conn,
      with: [sqlight.text(keys)],
      expecting: {
        use piid <- decode.field(0, decode.string)
        use office_code <- decode.field(1, decode.string)
        use name <- decode.field(2, decode.string)
        use agency <- decode.field(3, decode.string)
        decode.success(#(#(piid, office_code), #(name, agency)))
      },
    )
    |> result.unwrap([])
  let by_key =
    list.fold(list.reverse(named), dict.new(), fn(acc, pair) {
      dict.upsert(acc, pair.0, fn(have) { [pair.1, ..option.unwrap(have, [])] })
    })
  list.map(found, fn(c) {
    Candidate(
      ..c,
      buyers: dict.get(by_key, #(c.piid, c.office_code)) |> result.unwrap([]),
    )
  })
}

fn candidate_decoder() -> decode.Decoder(Candidate) {
  use piid <- decode.field(0, decode.string)
  use office_code <- decode.field(1, decode.string)
  use office_name <- decode.field(2, decode.string)
  use agency <- decode.field(3, decode.string)
  use text <- decode.field(4, decode.string)
  use uei <- decode.field(5, decode.string)
  use company <- decode.field(6, decode.string)
  use naics <- decode.field(7, decode.string)
  use psc <- decode.field(8, decode.string)
  use end_date <- decode.field(9, decode.string)
  use signals <- decode.field(10, decode.string)
  use cited_entry <- decode.field(11, decode.string)
  decode.success(
    Candidate(
      piid:,
      office_code:,
      office_name:,
      agency:,
      text:,
      uei:,
      company:,
      naics:,
      psc:,
      end_date:,
      signals: json.parse(
        signals,
        decode.list(open_candidates.signal_decoder()),
      )
        |> result.unwrap([]),
      cited_entry:,
      buyers: [],
    ),
  )
}
