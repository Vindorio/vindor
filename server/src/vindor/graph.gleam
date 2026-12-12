//// The contract graph: who won what, who subbed to whom, who mentors whom.
////
//// It lives in a file of its own (`graph.db`, or `VINDOR_GRAPH_DB`) that
//// `scripts/build-graph.py` builds from USAspending and SBA files and that
//// this server only reads. The tables are in `priv/graph/schema.sql`. No
//// column holds a dollar amount.
////
//// The file is replaced whole when it is rebuilt, so every use opens it
//// afresh and the next request reads the new one. A copy of Vindor without
//// the file works as before: the graph's pages and queries say it is not
//// loaded.

import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/int
import gleam/json.{type Json}
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import simplifile
import sqlight.{type Connection}
import vindor/config

/// Where the file is: `VINDOR_GRAPH_DB`, or `graph.db` beside the server.
pub fn path() -> String {
  config.get("VINDOR_GRAPH_DB") |> result.unwrap("graph.db")
}

/// Run `read` on the graph, opened read-only. `Error` when there is no
/// file, or it cannot be opened.
pub fn with(path: String, read: fn(Connection) -> a) -> Result(a, Nil) {
  case simplifile.is_file(path) {
    Ok(True) ->
      case sqlight.open(uri(path)) {
        Ok(conn) -> {
          let answer = read(conn)
          let _ = sqlight.close(conn)
          Ok(answer)
        }
        Error(_) -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}

/// A SQLite address that opens the file read-only.
fn uri(path: String) -> String {
  let escaped =
    path
    |> string.replace("%", "%25")
    |> string.replace("?", "%3f")
    |> string.replace("#", "%23")
  "file:" <> escaped <> "?mode=ro"
}

@external(erlang, "vindor_refresh_ffi", "run_script")
fn run_script(script: String) -> Result(String, #(Int, String))

/// Fetch a finished graph with `scripts/pull-graph.sh`, which reads where
/// from (`VINDOR_GRAPH_URL`, `VINDOR_GRAPH_SHA256`) and where to
/// (`VINDOR_GRAPH_DB`) from the environment. The file in use is replaced
/// only by a download that matches. Returns the script's last lines.
pub fn pull(script: String) -> Result(String, String) {
  run_script(script) |> result.map_error(fn(failed) { failed.1 })
}

/// What the file holds, as its builder wrote it down.
pub type Status {
  Status(
    /// When it was built, RFC 3339.
    built_at: String,
    awards: Int,
    sub_edges: Int,
    companies: Int,
    offices: Int,
    texts: Int,
    /// Descriptions that have a vector. Fewer than `texts` until
    /// `make graph-vectors` has run.
    vectors: Int,
    mentor_agreements: Int,
    /// The date of SBA's list, or "" when none was loaded.
    mentors_snapshot: String,
    /// The first and last month of awards and of subawards, "YYYY-MM".
    awards_from: String,
    awards_to: String,
    subawards_from: String,
    subawards_to: String,
  )
}

/// `None` when there is no graph file.
pub fn status(path: String) -> Option(Status) {
  with(path, fn(conn) {
    let meta = meta(conn)
    let text = fn(key) { dict.get(meta, key) |> result.unwrap("") }
    let number = fn(key) { int.parse(text(key)) |> result.unwrap(0) }
    Status(
      built_at: text("built_at"),
      awards: number("awards"),
      sub_edges: number("sub_edges"),
      companies: number("companies"),
      offices: number("offices"),
      texts: number("texts"),
      vectors: sqlight.query(
        "select count(*) from vectors",
        on: conn,
        with: [],
        expecting: decode.at([0], decode.int),
      )
        |> result.unwrap([0])
        |> int.sum,
      mentor_agreements: number("mentor_agreements"),
      mentors_snapshot: text("mentors_snapshot"),
      awards_from: text("awards_from"),
      awards_to: text("awards_to"),
      subawards_from: text("subawards_from"),
      subawards_to: text("subawards_to"),
    )
  })
  |> option.from_result
}

/// Everything in the `meta` table.
pub fn meta(conn: Connection) -> Dict(String, String) {
  sqlight.query("select key, value from meta", on: conn, with: [], expecting: {
    use key <- decode.field(0, decode.string)
    use value <- decode.field(1, decode.string)
    decode.success(#(key, value))
  })
  |> result.unwrap([])
  |> dict.from_list
}

/// For `/api/status`: the counts, or null when the graph is not loaded.
pub fn status_json(status: Option(Status)) -> Json {
  case status {
    None -> json.null()
    Some(s) ->
      json.object([
        #("built_at", json.string(s.built_at)),
        #("awards", json.int(s.awards)),
        #("subawards", json.int(s.sub_edges)),
        #("companies", json.int(s.companies)),
        #("offices", json.int(s.offices)),
        #("descriptions", json.int(s.texts)),
        #("vectors", json.int(s.vectors)),
        #("mentor_agreements", json.int(s.mentor_agreements)),
        #("mentors_snapshot", json.string(s.mentors_snapshot)),
        #("awards_from", json.string(s.awards_from)),
        #("awards_to", json.string(s.awards_to)),
        #("subawards_from", json.string(s.subawards_from)),
        #("subawards_to", json.string(s.subawards_to)),
      ])
  }
}
