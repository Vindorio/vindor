//// What the finder keeps in SQLite and how it reads it back.
////
//// `notice_facts` holds, per notice, the facts the contract row lacks and
//// the wording found in the notice's full text. `notice_titles` is a word
//// index over the titles of open notices. Both are filled by `sync`, which
//// the daily ingest and the server's start call.

import gleam/dict
import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import simplifile
import sqlight.{type Connection}
import vindor/db
import vindor/embed/vectors
import vindor_core/contract.{Contract}
import vindor_core/finder/notice.{type Notice, Notice}
import vindor_core/finder/signals.{type Signals, Signals}

/// What `scripts/refresh-contracts.py --all` writes about a notice besides
/// the contract. Older files have none of these, so each one is optional.
pub type Extra {
  Extra(
    id: String,
    posted: String,
    solicitation: String,
    city: String,
    psc: String,
    /// Title and the whole description, for `signals.detect`.
    text: String,
  )
}

/// The extras in a notices file, one JSON object per line.
pub fn read_extras(path: String) -> Result(List(Extra), String) {
  use text <- result.try(
    simplifile.read(path) |> result.replace_error("cannot read " <> path),
  )
  text
  |> string.split("\n")
  |> list.filter(fn(line) { string.trim(line) != "" })
  |> list.try_map(fn(line) {
    json.parse(line, extra_decoder())
    |> result.replace_error("bad line in " <> path)
  })
}

fn extra_decoder() -> decode.Decoder(Extra) {
  let text = fn(name, next) {
    decode.optional_field(name, "", decode.string, next)
  }
  use id <- decode.field("id", decode.string)
  use title <- text("title")
  use description <- text("description")
  use more <- text("more")
  use posted <- text("posted")
  use solicitation <- text("solicitation")
  use city <- text("city")
  use psc <- text("psc")
  decode.success(Extra(
    id:,
    posted:,
    solicitation:,
    city:,
    psc:,
    text: title <> " " <> description <> more,
  ))
}

/// Bring the finder's tables in line with `contracts`: the facts of every
/// notice in `path` (when there is a file), facts for any notice still
/// without them, and the title index. Returns how many notices are indexed.
pub fn sync(conn: Connection, path: Option(String)) -> Int {
  case option.map(path, read_extras) {
    Some(Ok(extras)) -> put_facts(conn, extras)
    _ -> Nil
  }
  fill_missing(conn)
  reindex(conn)
}

pub fn put_facts(conn: Connection, extras: List(Extra)) -> Nil {
  use <- db.transaction(conn)
  list.each(extras, fn(e) { put_fact(conn, e, signals.detect(e.text)) })
}

fn put_fact(conn: Connection, e: Extra, s: Signals) -> Nil {
  let _ =
    sqlight.query(
      "insert into notice_facts
         (id, posted, solicitation, city, psc, text_length, past_performance,
          simplified, site_visit, brand_name, sole_source)
       values (?,?,?,?,?,?,?,?,?,?,?)
       on conflict (id) do update set
         posted = excluded.posted, solicitation = excluded.solicitation,
         city = excluded.city, psc = excluded.psc,
         text_length = excluded.text_length,
         past_performance = excluded.past_performance,
         simplified = excluded.simplified, site_visit = excluded.site_visit,
         brand_name = excluded.brand_name, sole_source = excluded.sole_source",
      on: conn,
      with: [
        sqlight.text(e.id),
        sqlight.text(e.posted),
        sqlight.text(e.solicitation),
        sqlight.text(e.city),
        sqlight.text(e.psc),
        sqlight.int(s.text_length),
        sqlight.bool(s.past_performance),
        sqlight.bool(s.simplified),
        sqlight.bool(s.site_visit),
        sqlight.bool(s.brand_name),
        sqlight.bool(s.sole_source),
      ],
      expecting: decode.success(Nil),
    )
  Nil
}

/// Notices no file has described (the sample the app starts with, and
/// anything read in before the finder existed) get their wording from the
/// description we kept.
fn fill_missing(conn: Connection) -> Nil {
  let missing =
    sqlight.query(
      "select c.id, c.title, c.description from contracts c
       left join notice_facts f on f.id = c.id where f.id is null",
      on: conn,
      with: [],
      expecting: {
        use id <- decode.field(0, decode.string)
        use title <- decode.field(1, decode.string)
        use description <- decode.field(2, decode.string)
        decode.success(Extra(
          id:,
          posted: "",
          solicitation: "",
          city: "",
          psc: "",
          text: title <> " " <> description,
        ))
      },
    )
    |> result.unwrap([])
  case missing {
    [] -> Nil
    _ -> put_facts(conn, missing)
  }
}

/// Rebuild the title index from the open notices.
fn reindex(conn: Connection) -> Int {
  db.transaction(conn, fn() {
    let _ = sqlight.exec("delete from notice_titles", conn)
    let _ =
      sqlight.exec(
        "insert into notice_titles (id, title)
         select id, title from contracts where active = 1",
        conn,
      )
    Nil
  })
  db.scalar(conn, "select count(*) from notice_titles", [])
}

// --- reading ------------------------------------------------------------------

const columns = "c.id, c.title, c.agency, c.office, c.kind, c.naics,
  c.set_aside, c.set_aside_label, c.state, c.deadline, c.link, c.description,
  f.posted, f.solicitation, f.city, f.psc, f.text_length, f.past_performance,
  f.simplified, f.site_visit, f.brand_name, f.sole_source
  from contracts c left join notice_facts f on f.id = c.id"

/// Notices that can still be answered: listed by SAM.gov and not past their
/// deadline. `?` is today's date.
/// An open notice, for a query that names `contracts` as `c`. Binds today.
pub const open = db.is_open

fn notice_row() -> decode.Decoder(Notice) {
  let text = decode.optional(decode.string)
  let flag = decode.optional(sqlight.decode_bool())
  use id <- decode.field(0, decode.string)
  use title <- decode.field(1, decode.string)
  use agency <- decode.field(2, decode.string)
  use office <- decode.field(3, decode.string)
  use kind <- decode.field(4, decode.string)
  use naics <- decode.field(5, decode.string)
  use set_aside <- decode.field(6, decode.string)
  use set_aside_label <- decode.field(7, decode.string)
  use state <- decode.field(8, decode.string)
  use deadline <- decode.field(9, decode.string)
  use link <- decode.field(10, decode.string)
  use description <- decode.field(11, decode.string)
  use posted <- decode.field(12, text)
  use solicitation <- decode.field(13, text)
  use city <- decode.field(14, text)
  use psc <- decode.field(15, text)
  use text_length <- decode.field(16, decode.optional(decode.int))
  use past_performance <- decode.field(17, flag)
  use simplified <- decode.field(18, flag)
  use site_visit <- decode.field(19, flag)
  use brand_name <- decode.field(20, flag)
  use sole_source <- decode.field(21, flag)
  let contract =
    Contract(
      id:,
      title:,
      agency:,
      office:,
      kind:,
      naics:,
      set_aside:,
      set_aside_label:,
      state:,
      deadline:,
      link:,
      description:,
    )
  let on = fn(x) { option.unwrap(x, False) }
  decode.success(case text_length {
    None -> notice.from_contract(contract)
    Some(text_length) ->
      Notice(
        contract:,
        posted: option.unwrap(posted, ""),
        solicitation: option.unwrap(solicitation, ""),
        city: option.unwrap(city, ""),
        psc: option.unwrap(psc, ""),
        signals: Signals(
          text_length:,
          past_performance: on(past_performance),
          simplified: on(simplified),
          site_visit: on(site_visit),
          brand_name: on(brand_name),
          sole_source: on(sole_source),
        ),
      )
  })
}

/// One notice, open or not, with its whole description.
pub fn notice(conn: Connection, id: String) -> Result(Notice, Nil) {
  sqlight.query(
    "select " <> columns <> " where c.id = ?",
    on: conn,
    with: [sqlight.text(id)],
    expecting: notice_row(),
  )
  |> result.replace_error(Nil)
  |> result.try(list.first)
}

/// These notices, in the order asked for. Ids we don't hold are skipped.
pub fn notices(conn: Connection, ids: List(String)) -> List(Notice) {
  // SQLite takes a limited number of `?` in one statement.
  let found =
    list.sized_chunk(ids, 500)
    |> list.flat_map(fn(chunk) {
      sqlight.query(
        "select "
          <> columns
          <> " where c.id in ("
          <> string.join(list.map(chunk, fn(_) { "?" }), ",")
          <> ")",
        on: conn,
        with: list.map(chunk, sqlight.text),
        expecting: notice_row(),
      )
      |> result.unwrap([])
    })
  let by_id =
    dict.from_list(list.map(found, fn(n: Notice) { #(n.contract.id, n) }))
  list.filter_map(ids, dict.get(by_id, _))
}

/// #(id, naics) of every open notice.
pub fn open_index(conn: Connection, today: String) -> List(#(String, String)) {
  sqlight.query(
    "select c.id, c.naics from contracts c where " <> open,
    on: conn,
    with: [sqlight.text(today)],
    expecting: {
      use id <- decode.field(0, decode.string)
      use naics <- decode.field(1, decode.string)
      decode.success(#(id, naics))
    },
  )
  |> result.unwrap([])
}

/// Ids of notices whose titles match a full-text query, with how well
/// (lower is better), best first. See `naics.all_words`.
pub fn title_matches(
  conn: Connection,
  query: String,
) -> List(#(String, Float)) {
  sqlight.query(
    "select id, bm25(notice_titles) from notice_titles
     where notice_titles match ? order by 2, 1",
    on: conn,
    with: [sqlight.text(query)],
    expecting: {
      use id <- decode.field(0, decode.string)
      use rank <- decode.field(1, decode.float)
      decode.success(#(id, rank))
    },
  )
  |> result.unwrap([])
}

/// The stored vector of every open notice (the matcher's, made by
/// `db.embed_missing`), with its industry code.
pub fn open_vectors(
  conn: Connection,
  today: String,
) -> List(#(#(String, String), BitArray)) {
  sqlight.query("select c.id, c.naics, v.vec from vectors v
     join contracts c on c.id = v.id
     where v.kind = 'contract' and v.recipe = ? and " <> open, on: conn, with: [
    sqlight.text(vectors.recipe),
    sqlight.text(today),
  ], expecting: {
    use id <- decode.field(0, decode.string)
    use naics <- decode.field(1, decode.string)
    use vec <- decode.field(2, decode.bit_array)
    decode.success(#(#(id, naics), vec))
  })
  |> result.unwrap([])
}

// --- what search engines and trade pages list -----------------------------------

/// A notice worth listing for a search engine and on a trade page: open,
/// reserved for small business, and not already promised to one company.
/// Binds today, then the sole-source codes.
fn listed_where(sole_source_codes: List(String)) -> String {
  open
  <> " and c.set_aside not in ('', 'NONE') and c.set_aside not in ("
  <> string.join(list.map(sole_source_codes, fn(_) { "?" }), ",")
  <> ") and coalesce(f.sole_source, 0) = 0"
}

fn listed_values(
  today: String,
  sole_source_codes: List(String),
) -> List(sqlight.Value) {
  [sqlight.text(today), ..list.map(sole_source_codes, sqlight.text)]
}

/// Listed notice ids for the sitemap, with the day each was posted ("" when
/// not known). `page` counts from 1; each page holds at most `size`.
pub fn listed(
  conn: Connection,
  today today: String,
  sole_source_codes codes: List(String),
  page page: Int,
  size size: Int,
) -> List(#(String, String)) {
  sqlight.query("select c.id, coalesce(f.posted, '') from contracts c
     left join notice_facts f on f.id = c.id
     where " <> listed_where(codes) <> " order by c.id limit ? offset ?", on: conn, with: list.append(
    listed_values(today, codes),
    [
      sqlight.int(size),
      sqlight.int({ page - 1 } * size),
    ],
  ), expecting: {
    use id <- decode.field(0, decode.string)
    use posted <- decode.field(1, decode.string)
    decode.success(#(id, posted))
  })
  |> result.unwrap([])
}

pub fn listed_count(
  conn: Connection,
  today today: String,
  sole_source_codes codes: List(String),
) -> Int {
  db.scalar(conn, "select count(*) from contracts c
     left join notice_facts f on f.id = c.id where " <> listed_where(codes), listed_values(
    today,
    codes,
  ))
}

/// Industries with at least `min` listed notices, most first: the code, how
/// many, and the latest day one was posted ("" when not known).
pub fn listed_industries(
  conn: Connection,
  today today: String,
  sole_source_codes codes: List(String),
  min min: Int,
) -> List(#(String, Int, String)) {
  sqlight.query(
    "select c.naics, count(*), coalesce(max(f.posted), '') from contracts c
     left join notice_facts f on f.id = c.id
     where " <> listed_where(codes) <> " and c.naics <> ''
     group by c.naics having count(*) >= ? order by 2 desc, 1",
    on: conn,
    with: list.append(listed_values(today, codes), [sqlight.int(min)]),
    expecting: {
      use code <- decode.field(0, decode.string)
      use count <- decode.field(1, decode.int)
      use latest <- decode.field(2, decode.string)
      decode.success(#(code, count, latest))
    },
  )
  |> result.unwrap([])
}

/// One industry's listed notices, soonest deadline first.
pub fn listed_in(
  conn: Connection,
  code code: String,
  today today: String,
  sole_source_codes codes: List(String),
) -> List(Notice) {
  sqlight.query(
    "select "
      <> columns
      <> " where "
      <> listed_where(codes)
      <> " and c.naics = ?
     order by c.deadline, c.id",
    on: conn,
    with: list.append(listed_values(today, codes), [sqlight.text(code)]),
    expecting: notice_row(),
  )
  |> result.unwrap([])
}
