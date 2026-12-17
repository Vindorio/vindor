//// How much does a graph search miss by not comparing every description?
//// `make graph-check QUERIES=file` answers that on this machine.
////
//// A search gathers candidates by word and by industry, then ranks them
//// by meaning (`vindor/graph/search`). This runs each line of a file as a
//// search both ways, that way and against every vector in the graph, and
//// says how many of the exact closest 10 and 50 descriptions the search
//// also found, and whether one byte a dimension orders the closest ten as
//// four bytes would. It loads every vector into memory (about 250 MB), so it is
//// for a developer's computer, not the host.

import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import gleam/string
import simplifile
import sqlight
import vindor/config
import vindor/db
import vindor/embed/vectors
import vindor/graph
import vindor/graph/search.{type Role, Award, Subbed}
import vindor_core/clock
import wisp

@external(erlang, "vindor_graph_ffi", "dot_all")
fn dot_all(query: BitArray, rows: List(#(id, BitArray))) -> List(#(id, Float))

pub fn main() -> Nil {
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let app_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  case config.get("VINDOR_CHECK_ROLE"), config.get("VINDOR_CHECK_FILE") {
    Ok(role), Ok(file) -> {
      let role = case role {
        "award" -> Award
        _ -> Subbed
      }
      let assert Ok(lines) = simplifile.read(file)
      let queries =
        string.split(lines, "\n")
        |> list.map(string.trim)
        |> list.filter(fn(line) { line != "" })
      let assert Ok(app) = db.open(app_path)
      let done =
        graph.with(graph.path(), fn(conn) {
          let ctx = search.Ctx(app:, graph: conn, model:, today: clock.today())
          let every = all_vectors(conn, role)
          io.println(
            int.to_string(list.length(every))
            <> " vectors, "
            <> int.to_string(list.length(queries))
            <> " searches",
          )
          let scores =
            list.filter_map(queries, fn(q) {
              use meaning <- result.map(search.meaning(ctx, q))
              let exact =
                dot_all(vectors.to_blob(meaning.vector), every)
                // Sorting every score takes longer than computing them;
                // nothing this far from the search is in its closest 50.
                |> list.filter(fn(row) { row.1 >. 0.2 })
                |> list.sort(vectors.by_score_desc)
                |> list.take(50)
                |> list.map(fn(row) { row.0 })
              let found =
                search.near(ctx, meaning, role, search.near_texts)
                |> list.map(fn(row) { row.0 })
              #(
                share(list.take(exact, 10), found),
                share(exact, found),
                share(list.take(exact, 10), list.take(found, 10)),
                share(
                  four_byte_top(ctx, meaning.vector, list.take(found, 50)),
                  list.take(found, 10),
                ),
              )
            })
          io.println(
            "of the exact closest 10, found: "
            <> percent(mean(list.map(scores, fn(s) { s.0 }))),
          )
          io.println(
            "of the exact closest 50, found: "
            <> percent(mean(list.map(scores, fn(s) { s.1 }))),
          )
          io.println(
            "same top 10: " <> percent(mean(list.map(scores, fn(s) { s.2 }))),
          )
          io.println(
            "top 10 by one-byte vectors that four-byte vectors also put in the top 10: "
            <> percent(mean(list.map(scores, fn(s) { s.3 }))),
          )
        })
      case done {
        Ok(Nil) -> Nil
        Error(Nil) -> io.println_error("no graph at " <> graph.path())
      }
    }
    _, _ ->
      io.println_error(
        "set VINDOR_CHECK_ROLE (award or sub) and VINDOR_CHECK_FILE (a search a line)",
      )
  }
}

/// The ten closest of some descriptions when each is embedded afresh at
/// full precision, to compare with the order the stored bytes give.
fn four_byte_top(
  ctx: search.Ctx,
  query: List(Float),
  ids: List(Int),
) -> List(Int) {
  sqlight.query(
    "select id, text from texts where id in (select value from json_each(?))",
    on: ctx.graph,
    with: [
      sqlight.text("[" <> string.join(list.map(ids, int.to_string), ",") <> "]"),
    ],
    expecting: {
      use id <- decode.field(0, decode.int)
      use text <- decode.field(1, decode.string)
      decode.success(#(id, text))
    },
  )
  |> result.unwrap([])
  |> list.filter_map(fn(row) {
    use vector <- result.map(vectors.encode(ctx.model, row.1))
    #(row.0, vectors.cosine(query, vector))
  })
  |> list.sort(vectors.by_score_desc)
  |> list.take(10)
  |> list.map(fn(row) { row.0 })
}

fn all_vectors(conn: sqlight.Connection, role: Role) -> List(#(Int, BitArray)) {
  sqlight.query(
    "select v.text_id, v.vec from vectors v join texts t on t.id = v.text_id
     where t.kind & ? > 0",
    on: conn,
    with: [
      sqlight.int(case role {
        Award -> 1
        _ -> 2
      }),
    ],
    expecting: {
      use id <- decode.field(0, decode.int)
      use vec <- decode.field(1, decode.bit_array)
      decode.success(#(id, vec))
    },
  )
  |> result.unwrap([])
}

fn share(wanted: List(Int), found: List(Int)) -> Float {
  case wanted {
    [] -> 1.0
    _ ->
      int.to_float(list.count(wanted, list.contains(found, _)))
      /. int.to_float(list.length(wanted))
  }
}

fn mean(values: List(Float)) -> Float {
  case values {
    [] -> 0.0
    _ -> float.sum(values) /. int.to_float(list.length(values))
  }
}

fn percent(x: Float) -> String {
  int.to_string(float.round(x *. 100.0)) <> "%"
}
