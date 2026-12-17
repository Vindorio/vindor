//// Give every description in the contract graph its vector: `make
//// graph-vectors`, after `make graph`.
////
//// The same model and recipe as the notices' vectors (`vindor/embed/vectors`),
//// stored as one signed byte a dimension. Only descriptions used as
//// evidence get one (an award's, or a subaward's). A run picks up where
//// the last one stopped.

import gleam/dynamic/decode
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import simplifile
import sqlight.{type Connection}
import vindor/embed/model2vec.{type Model}
import vindor/embed/vectors
import vindor/graph
import wisp

/// What went into a stored vector: the notices' recipe, then how it is kept.
pub const recipe = vectors.recipe <> "/i8"

/// How many descriptions are read, embedded and written at a time.
const batch = 20_000

@external(erlang, "vindor_graph_ffi", "quantize")
pub fn quantize(vector: List(Float)) -> BitArray

@external(erlang, "vindor_graph_ffi", "pmap")
fn pmap(f: fn(a) -> b, items: List(a)) -> List(b)

pub fn main() -> Nil {
  let path = graph.path()
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  case simplifile.is_file(path), vectors.load(priv) {
    Ok(True), Ok(model) -> {
      let assert Ok(conn) = sqlight.open(path)
      let added =
        fill(conn, model, fn(done) {
          io.println("embedded " <> int.to_string(done) <> " descriptions")
        })
      let _ = sqlight.close(conn)
      io.println(
        "graph vectors: " <> int.to_string(added) <> " added, recipe " <> recipe,
      )
    }
    Ok(True), Error(why) -> io.println_error("no model: " <> why)
    _, _ -> io.println_error("no graph at " <> path <> ": run make graph first")
  }
}

/// Embed every evidence description that has no vector yet. Returns how
/// many were added; `progress` hears the running count after each batch.
pub fn fill(conn: Connection, model: Model, progress: fn(Int) -> Nil) -> Int {
  let added = fill_from(conn, model, 0, 0, progress)
  let _ = sqlight.exec("insert or replace into meta
         select 'vectors', cast(count(*) as text) from vectors;
       insert or replace into meta values ('vectors_recipe', '" <> recipe <> "');", conn)
  added
}

fn fill_from(
  conn: Connection,
  model: Model,
  after: Int,
  added: Int,
  progress: fn(Int) -> Nil,
) -> Int {
  let rows =
    sqlight.query(
      "select t.id, t.text from texts t
       where t.id > ? and t.kind > 0
         and not exists (select 1 from vectors v where v.text_id = t.id)
       order by t.id limit ?",
      on: conn,
      with: [sqlight.int(after), sqlight.int(batch)],
      expecting: {
        use id <- decode.field(0, decode.int)
        use text <- decode.field(1, decode.string)
        decode.success(#(id, text))
      },
    )
    |> result.unwrap([])
  case list.last(rows) {
    Error(Nil) -> added
    Ok(#(last, _)) -> {
      let embedded =
        rows
        |> list.sized_chunk(batch / 4)
        |> pmap(
          fn(part) {
            list.filter_map(part, fn(row: #(Int, String)) {
              use vector <- result.map(vectors.encode(model, row.1))
              #(row.0, quantize(vector))
            })
          },
          _,
        )
        |> list.flatten
      let _ = sqlight.exec("begin", conn)
      list.each(embedded, fn(row) {
        sqlight.query(
          "insert or replace into vectors values (?, ?)",
          on: conn,
          with: [sqlight.int(row.0), sqlight.blob(row.1)],
          expecting: decode.success(Nil),
        )
      })
      let _ = sqlight.exec("commit", conn)
      let added = added + list.length(embedded)
      progress(added)
      fill_from(conn, model, last, added, progress)
    }
  }
}
