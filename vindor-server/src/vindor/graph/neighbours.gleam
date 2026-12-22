//// Find, for every live software award's description in the contract
//// graph, the other descriptions whose vectors are close: `make
//// graph-neighbours`, after `make graph-vectors`.
////
//// The pairs go in the graph's `text_neighbours` table (text_id,
//// neighbour_id, cos): for each text, its own closest
//// `candidates.shared_need_kept` (50) at a cosine of at least
//// `candidates.shared_need_cosine` (0.80), one way round. The cap keeps the
//// table near 2M rows; a text with more close neighbours than that counts
//// "at least" so many offices. A text is also its own neighbour at 1.0:
//// that row is the mark that it was compared, and it is how the same
//// description bought at another office counts.
////
//// A run picks up where the last one stopped: only the texts not yet in
//// the table are compared, against every live software text that has a
//// vector. So a text compared earlier does not learn of texts added after
//// it until the table is cleared and filled again: `make
//// graph-neighbours-fresh` (`VINDOR_NEIGHBOURS_FRESH=1`) does that. One new
//// text against all of them takes tens of milliseconds; the first fill
//// over every text takes minutes.

import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import gleam/set.{type Set}
import simplifile
import sqlight.{type Connection}
import vindor/candidates
import vindor/config
import vindor/graph
import vindor_core/candidates as rules
import vindor_core/clock

/// How many texts are compared, then written, at a time.
const batch = 400

/// How many processes share a batch.
const parts = 4

@external(erlang, "vindor_graph_ffi", "neighbours")
fn hits(
  query: BitArray,
  rows: List(#(Int, BitArray)),
  min: Float,
) -> List(#(Int, Float))

@external(erlang, "vindor_graph_ffi", "pmap")
fn pmap(f: fn(a) -> b, items: List(a)) -> List(b)

pub fn main() -> Nil {
  let path = graph.path()
  case simplifile.is_file(path) {
    Ok(True) -> {
      let assert Ok(conn) = sqlight.open(path)
      case fresh() {
        True -> clear(conn)
        False -> Nil
      }
      let added =
        fill(conn, clock.today(), rules.shared_need_kept, fn(done) {
          io.println("compared " <> int.to_string(done) <> " texts")
        })
      let _ = sqlight.close(conn)
      io.println("graph neighbours: " <> int.to_string(added) <> " texts added")
    }
    _ ->
      io.println_error(
        "no graph at "
        <> path
        <> ": run make graph and make graph-vectors first",
      )
  }
}

/// `VINDOR_NEIGHBOURS_FRESH=1` clears the table first, so every text is
/// compared again and learns of the texts added after it.
fn fresh() -> Bool {
  case config.get("VINDOR_NEIGHBOURS_FRESH") {
    Ok("") | Error(Nil) -> False
    Ok(_) -> True
  }
}

/// Every row of `text_neighbours` deleted.
fn clear(conn: Connection) -> Nil {
  create(conn)
  let _ = sqlight.exec("delete from text_neighbours", conn)
  Nil
}

fn create(conn: Connection) -> Nil {
  let _ =
    sqlight.exec(
      "create table if not exists text_neighbours (
         text_id integer not null, neighbour_id integer not null,
         cos real not null, primary key (text_id, neighbour_id)) without rowid",
      conn,
    )
  Nil
}

/// Compare every live software text (as of `today`, YYYY-MM-DD) that has a
/// vector and no row in `text_neighbours` yet, and store its closest `kept`
/// neighbours. Returns how many texts were compared; `progress` hears the
/// running count after each batch.
pub fn fill(
  conn: Connection,
  today: String,
  kept: Int,
  progress: fn(Int) -> Nil,
) -> Int {
  create(conn)
  let all = live_texts(conn, today)
  let done = compared(conn)
  let pending = list.filter(all, fn(row) { !set.contains(done, row.0) })
  let added = fill_from(conn, all, pending, kept, 0, progress)
  let _ =
    sqlight.exec(
      "insert or replace into meta
         select 'text_neighbours', cast(count(distinct text_id) as text)
         from text_neighbours",
      conn,
    )
  added
}

/// Every live software award's text that has a vector, with the vector.
fn live_texts(conn: Connection, today: String) -> List(#(Int, BitArray)) {
  sqlight.query("select v.text_id, v.vec from vectors v
     where v.text_id in (select a.text_id from awards a where " <> candidates.live_software_sql <> ")", on: conn, with: [
    sqlight.text(today),
  ], expecting: {
    use id <- decode.field(0, decode.int)
    use vec <- decode.field(1, decode.bit_array)
    decode.success(#(id, vec))
  })
  |> result.unwrap([])
}

fn fill_from(
  conn: Connection,
  all: List(#(Int, BitArray)),
  pending: List(#(Int, BitArray)),
  kept: Int,
  added: Int,
  progress: fn(Int) -> Nil,
) -> Int {
  case pending {
    [] -> added
    _ -> {
      let #(now, rest) = list.split(pending, batch)
      let found =
        now
        |> list.sized_chunk(int.max(1, list.length(now) / parts))
        |> pmap(
          fn(part) {
            list.flat_map(part, fn(row: #(Int, BitArray)) {
              [#(row.0, row.0, 1.0), ..closest(row, all, kept)]
            })
          },
          _,
        )
        |> list.flatten
      let _ = sqlight.exec("begin", conn)
      list.each(found, fn(pair) {
        sqlight.query(
          "insert or ignore into text_neighbours values (?, ?, ?)",
          on: conn,
          with: [
            sqlight.int(pair.0),
            sqlight.int(pair.1),
            sqlight.float(pair.2),
          ],
          expecting: decode.success(Nil),
        )
      })
      let _ = sqlight.exec("commit", conn)
      let added = added + list.length(now)
      progress(added)
      fill_from(conn, all, rest, kept, added, progress)
    }
  }
}

/// A text's closest `kept` other texts at `shared_need_cosine` or more.
fn closest(
  row: #(Int, BitArray),
  all: List(#(Int, BitArray)),
  kept: Int,
) -> List(#(Int, Int, Float)) {
  hits(row.1, all, rules.shared_need_cosine)
  |> list.filter(fn(hit) { hit.0 != row.0 })
  |> list.sort(fn(a, b) { float.compare(b.1, a.1) })
  |> list.take(kept)
  |> list.map(fn(hit) { #(row.0, hit.0, hit.1) })
}

/// The texts that already have their rows (a text's own row at 1.0 says so).
fn compared(conn: Connection) -> Set(Int) {
  sqlight.query(
    "select text_id from text_neighbours where text_id = neighbour_id",
    on: conn,
    with: [],
    expecting: decode.at([0], decode.int),
  )
  |> result.unwrap([])
  |> set.from_list
}
