//// The finder's public queries, as XRPC: `GET /xrpc/<method>?...`.
//// Read-only and open to everyone; there is nothing here to sign in for.

import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None}
import gleam/string
import sqlight.{type Connection}
import vindor/clock
import vindor/finder
import vindor/model2vec.{type Model}
import wisp.{type Request, type Response}

pub fn handle(
  req: Request,
  method: String,
  conn: Connection,
  model: Model,
) -> Response {
  case method {
    "io.vindor.breakin.findNotices" -> find_notices(req, conn, model)
    _ -> error(404, "MethodNotImplemented", "unknown method")
  }
}

/// The search a request asks for. Words are cut to the lexicon's 200
/// characters; arrays arrive as repeated keys (`?naics=541512&naics=541519`).
pub fn params(req: Request, default_limit: Int) -> finder.Params {
  let query = wisp.get_query(req)
  finder.Params(
    q: first(query, "q") |> option.unwrap("") |> string.slice(0, 200),
    naics: all(query, "naics") |> list.take(10),
    state: first(query, "state")
      |> option.map(string.uppercase)
      |> option.map(string.slice(_, 0, 2)),
    certifications: all(query, "certifications")
      |> list.map(string.lowercase)
      |> list.take(10),
    limit: first(query, "limit")
      |> option.then(fn(s) { option.from_result(int.parse(s)) })
      |> option.unwrap(default_limit)
      |> int.clamp(1, 100),
  )
}

fn find_notices(req: Request, conn: Connection, model: Model) -> Response {
  let params = params(req, 25)
  case finder.search_terms(params.q), params.naics {
    [], [] -> error(400, "InvalidRequest", "q or naics is required")
    _, _ ->
      finder.find(conn, model, params, clock.today())
      |> finder.results_json
      |> json.to_string
      |> wisp.json_response(200)
  }
}

pub fn error(status: Int, name: String, message: String) -> Response {
  json.object([
    #("error", json.string(name)),
    #("message", json.string(message)),
  ])
  |> json.to_string
  |> wisp.json_response(status)
}

fn first(query: List(#(String, String)), key: String) -> Option(String) {
  case list.key_find(query, key) {
    Ok("") | Error(Nil) -> None
    Ok(value) -> option.Some(value)
  }
}

fn all(query: List(#(String, String)), key: String) -> List(String) {
  list.filter_map(query, fn(kv) {
    case kv.0 == key && kv.1 != "" {
      True -> Ok(kv.1)
      False -> Error(Nil)
    }
  })
}
