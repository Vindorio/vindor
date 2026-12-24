//// Which posts bring members. Links we post carry `?from=reddit` or
//// `?from=bluesky`; the first tag a visitor arrives with is kept in a
//// cookie and recorded when they first sign in.
////
//// What is kept: a count per day and source, and one source per member.
//// No address, no browser, no page: nothing that follows a visitor.
////
//// Like sign-in sessions, these two tables record what happened on this
//// site, so `make replay` can't rebuild them from the event log.

import gleam/dynamic/decode
import gleam/int
import gleam/io
import gleam/list
import gleam/order
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/config
import vindor/db

pub const cookie = "vindor_from"

/// How long the cookie remembers where a visitor first came from.
pub const cookie_age = 2_592_000

/// Recorded for a member who arrived without a tagged link.
pub const direct = "direct"

/// A source tag is a short lowercase word. Anything else is ignored, so a
/// crafted link can't put arbitrary text into the report.
pub fn clean(raw: String) -> Result(String, Nil) {
  let tag = string.lowercase(string.trim(raw))
  let allowed = "abcdefghijklmnopqrstuvwxyz0123456789-"
  let length = string.length(tag)
  case
    length >= 1
    && length <= 24
    && list.all(string.to_graphemes(tag), string.contains(allowed, _))
  {
    True -> Ok(tag)
    False -> Error(Nil)
  }
}

/// Someone arrived on a tagged link.
pub fn record_landing(
  conn: Connection,
  source: String,
  day: String,
) -> Result(Nil, sqlight.Error) {
  sqlight.query(
    "insert into landings (day, source, hits) values (?, ?, 1)
     on conflict (day, source) do update set hits = hits + 1",
    on: conn,
    with: [sqlight.text(day), sqlight.text(source)],
    expecting: decode.success(Nil),
  )
  |> result.replace(Nil)
}

/// A member signed in. Only their first sign-in counts: True when this was
/// it (a new row), False when they had signed in before.
pub fn record_signup(
  conn: Connection,
  did: String,
  source: String,
  now: String,
) -> Result(Bool, sqlight.Error) {
  sqlight.query(
    "insert into signups (did, source, signed_up_at) values (?, ?, ?)
     on conflict (did) do nothing
     returning did",
    on: conn,
    with: [sqlight.text(did), sqlight.text(source), sqlight.text(now)],
    expecting: decode.at([0], decode.string),
  )
  |> result.map(fn(rows) { rows != [] })
}

pub type Row {
  Row(
    source: String,
    /// Arrivals on a tagged link.
    landings: Int,
    /// Members whose first sign-in came from this source.
    members: Int,
    /// "I'm going for this" posts those members have up now.
    posts: Int,
  )
}

/// One row per source: most members first, then most arrivals.
pub fn report(conn: Connection) -> List(Row) {
  let pairs = fn(sql) {
    sqlight.query(sql, on: conn, with: [], expecting: {
      use source <- decode.field(0, decode.string)
      use a <- decode.field(1, decode.int)
      use b <- decode.field(2, decode.int)
      decode.success(#(source, a, b))
    })
    |> result.unwrap([])
  }
  let landed =
    pairs("select source, sum(hits), 0 from landings group by source")
  let joined =
    pairs(
      "select s.source, count(distinct s.did), count(l.uri)
       from signups s left join net_looking_for l on l.did = s.did
       group by s.source",
    )
  list.append(list.map(landed, fn(r) { r.0 }), list.map(joined, fn(r) { r.0 }))
  |> list.unique
  |> list.map(fn(source) {
    let landings =
      list.find(landed, fn(r) { r.0 == source })
      |> result.map(fn(r) { r.1 })
      |> result.unwrap(0)
    let #(members, posts) =
      list.find(joined, fn(r) { r.0 == source })
      |> result.map(fn(r) { #(r.1, r.2) })
      |> result.unwrap(#(0, 0))
    Row(source:, landings:, members:, posts:)
  })
  |> list.sort(fn(a, b) {
    int.compare(b.members, a.members)
    |> order_then(int.compare(b.landings, a.landings))
    |> order_then(string.compare(a.source, b.source))
  })
}

fn order_then(first, second) {
  case first {
    order.Eq -> second
    _ -> first
  }
}

/// The report as a table of plain text.
pub fn table(rows: List(Row)) -> String {
  let cell = fn(text: String, width: Int) { string.pad_end(text, width, " ") }
  let head =
    cell("source", 16) <> cell("arrivals", 10) <> cell("members", 10) <> "posts"
  case rows {
    [] -> head <> "\n(nothing recorded yet)"
    _ ->
      [
        head,
        ..list.map(rows, fn(row) {
          cell(row.source, 16)
          <> cell(int.to_string(row.landings), 10)
          <> cell(int.to_string(row.members), 10)
          <> int.to_string(row.posts)
        })
      ]
      |> string.join("\n")
  }
}

/// `make sources`: print the report for the database in `VINDOR_DB`.
pub fn main() -> Nil {
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let assert Ok(conn) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(conn)
  io.println(table(report(conn)))
}
