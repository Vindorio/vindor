//// The published vectors: anyone can download what Vindor searches over
//// and check it against vectors they make themselves from the public data
//// and the open model (docs/vectors.md).
////
//// `GET /vectors/<kind>.jsonl` → the recipe on the first line, then one
//// vector a line, a page at a time. A `Link: <…?after=…>; rel="next"`
//// header points at the next page. Kinds: `notice` (open notices, keyed by
//// notice id) and `evidence` (the contract graph's award and subaward
//// descriptions, keyed by the md5 of the description).

import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri
import sqlight.{type Connection}
import vindor/embed/vectors
import vindor/finder/store
import vindor/graph
import vindor/graph/embed
import vindor_core/clock
import wisp.{type Request, type Response}

pub const kinds = ["notice", "evidence"]

/// Vectors a page. A notice's line is about 2.5 KB, a description's 1 KB.
pub const notice_page = 1000

pub const evidence_page = 5000

pub type Page {
  Page(lines: List(String), next: Option(String))
}

@external(erlang, "vindor_graph_ffi", "bytes")
fn bytes(vector: BitArray) -> List(Int)

@external(erlang, "vindor_graph_ffi", "md5_hex")
pub fn md5_hex(text: String) -> String

/// The recipe line: everything needed to make the same vectors.
pub fn header(kind: String) -> String {
  json.object([
    #(
      "recipe",
      json.string(case kind {
        "notice" -> vectors.recipe
        _ -> embed.recipe
      }),
    ),
    #("kind", json.string(kind)),
    #(
      "text",
      json.string(case kind {
        "notice" ->
          "The notice's title, agency, 'NAICS <code>' and the first 2000 characters of its description, joined by '. ' (vindor/db.contract_text). id = SAM.gov notice id."
        _ ->
          "An award's or subaward's description as USAspending reports it, runs of whitespace made one space, trimmed, first 2000 characters. id = md5 of that text, lowercase hex."
      }),
    ),
    #(
      "model",
      json.string(
        "Model2Vec blink-8M (MIT): WordPiece tokens, the mean of their rows, the first 256 dimensions, scaled to unit length. Files and sha256s: scripts/fetch-model.sh",
      ),
    ),
    #(
      "storage",
      json.string(case kind {
        "notice" -> "32-bit floats, printed to 6 places; compare by dot product"
        _ ->
          "one signed byte a dimension: round(x * 127); compare by dot product with a unit vector, divided by 127"
      }),
    ),
    #("howto", json.string("docs/vectors.md in the Vindor repository")),
  ])
  |> json.to_string
}

/// Open notices' vectors after notice id `after`, in id order.
pub fn notices(
  app: Connection,
  today: String,
  after: String,
  size: Int,
) -> Page {
  let rows =
    sqlight.query("select c.id, v.vec from vectors v
       join contracts c on c.id = v.id
       where v.kind = 'contract' and v.recipe = ? and " <> store.open <> "
         and c.id > ? order by c.id limit ?", on: app, with: [
      sqlight.text(vectors.recipe),
      sqlight.text(today),
      sqlight.text(after),
      sqlight.int(size),
    ], expecting: {
      use id <- decode.field(0, decode.string)
      use vec <- decode.field(1, decode.bit_array)
      decode.success(#(id, vec))
    })
    |> result.unwrap([])
  Page(
    lines: list.map(rows, fn(row) {
      json.object([
        #("id", json.string(row.0)),
        #(
          "vec",
          json.array(vectors.from_blob(row.1), fn(x) {
            json.float(float.to_precision(x, 6))
          }),
        ),
      ])
      |> json.to_string
    }),
    next: next(rows, size, fn(row) { row.0 }),
  )
}

/// The graph's description vectors after the cursor `after` (a number this
/// build of the graph gave the description; it means nothing elsewhere).
pub fn evidence(graph: Connection, after: Int, size: Int) -> Page {
  let rows =
    sqlight.query(
      "select v.text_id, t.text, v.vec from vectors v
       join texts t on t.id = v.text_id
       where v.text_id > ? order by v.text_id limit ?",
      on: graph,
      with: [sqlight.int(after), sqlight.int(size)],
      expecting: {
        use id <- decode.field(0, decode.int)
        use text <- decode.field(1, decode.string)
        use vec <- decode.field(2, decode.bit_array)
        decode.success(#(id, text, vec))
      },
    )
    |> result.unwrap([])
  Page(
    lines: list.map(rows, fn(row) {
      json.object([
        #("id", json.string(md5_hex(row.1))),
        #("vec", json.array(bytes(row.2), json.int)),
      ])
      |> json.to_string
    }),
    next: next(rows, size, fn(row) { int.to_string(row.0) }),
  )
}

/// A full page may have more after it; a short one is the last.
fn next(rows: List(a), size: Int, cursor: fn(a) -> String) -> Option(String) {
  case list.length(rows) == size, list.last(rows) {
    True, Ok(last) -> Some(cursor(last))
    _, _ -> None
  }
}

/// GET /vectors/<kind>.jsonl[?after=…]
pub fn respond(
  req: Request,
  app: Connection,
  graph_path: String,
  file: String,
) -> Response {
  let after = list.key_find(wisp.get_query(req), "after") |> result.unwrap("")
  let page = case file {
    "notice.jsonl" -> Ok(notices(app, clock.today(), after, notice_page))
    "evidence.jsonl" ->
      graph.with(graph_path, evidence(
        _,
        int.parse(after) |> result.unwrap(0),
        evidence_page,
      ))
    _ -> Error(Nil)
  }
  case page {
    Error(Nil) -> wisp.not_found()
    Ok(page) -> {
      let kind = string.replace(file, ".jsonl", "")
      let response =
        wisp.response(200)
        |> wisp.set_header(
          "content-type",
          "application/x-ndjson; charset=utf-8",
        )
        |> wisp.set_header("access-control-allow-origin", "*")
        |> wisp.set_header("cache-control", "public, max-age=300")
        |> wisp.string_body(
          string.join([header(kind), ..page.lines], "\n") <> "\n",
        )
      case page.next {
        Some(after) ->
          wisp.set_header(
            response,
            "link",
            "</vectors/"
              <> file
              <> "?after="
              <> uri.percent_encode(after)
              <> ">; rel=\"next\"",
          )
        None -> response
      }
    }
  }
}
