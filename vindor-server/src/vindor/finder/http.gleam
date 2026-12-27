//// The finder over HTTP: its public queries as XRPC
//// (`GET /xrpc/<method>?...`), and its plain pages. Read-only and open to
//// everyone; there is nothing here to sign in for.

import gleam/http
import gleam/http/request
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/calendar
import gleam/time/timestamp
import gleam/uri
import sqlight.{type Connection}
import vindor/atproto/board
import vindor/config
import vindor/embed/model2vec.{type Model}
import vindor/finder
import vindor/finder/awards
import vindor/finder/pages
import vindor/finder/partners
import vindor/finder/seo
import vindor/graph/http as graph_http
import vindor_core/clock
import wisp.{type Request, type Response}

/// How long a browser or a cache may keep a public page: the notices change
/// once a day, and a post should show up soon.
const page_max_age = 300

/// Where an address of the old site (find.vindor.io) lives now, with its
/// query kept: `/notice/<id>` and `/trade/<code>` gained an `s`, the search
/// that was the old site's front page is `/find`, its "for you" page is
/// Matches, and its sign-up page is the overview at `/`. `None` for an address that never moved.
pub fn moved(req: Request) -> Option(String) {
  let old_host =
    request.get_header(req, "host")
    |> result.map(string.starts_with(_, "find."))
    |> result.unwrap(False)
  let to = case wisp.path_segments(req) {
    ["notice", id] -> Some("/notices/" <> uri.percent_encode(id))
    ["trade", code] -> Some("/trades/" <> uri.percent_encode(code))
    ["for-you"] -> Some("/matches")
    ["join"] -> Some("/")
    [] if old_host -> Some("/find")
    _ -> None
  }
  use path <- option.map(to)
  case req.query {
    Some(query) if query != "" -> path <> "?" <> query
    _ -> path
  }
}

/// Where this site lives, for canonical links and sitemaps:
/// `VINDOR_PUBLIC_URL`, or else the address the request came to.
pub fn site(req: Request) -> String {
  case config.get("VINDOR_PUBLIC_URL") |> result.map(string.trim) {
    Ok(url) if url != "" ->
      case string.ends_with(url, "/") {
        True -> string.drop_end(url, 1)
        False -> url
      }
    _ ->
      case request.get_header(req, "host") {
        Ok(host) -> "http://" <> host
        Error(Nil) -> "http://127.0.0.1:3000"
      }
  }
}

/// GET /find: the finder as a page.
pub fn find_page(req: Request, conn: Connection, model: Model) -> Response {
  let params = params(req, 25)
  let today = clock.today()
  let searched = finder.search_terms(params.q) != [] || params.naics != []
  pages.find(pages.FindPage(
    params:,
    results: case searched {
      True -> Some(finder.find(conn, model, params, today))
      False -> None
    },
    trades: case searched {
      True -> []
      False -> finder.trades(conn, today, min: pages.trade_min)
    },
    site: site(req),
  ))
  |> wisp.html_response(200)
  |> cacheable
}

/// GET /notices/:id: one notice, why a first-timer has a shot, who is going
/// for it and who has won work like it.
pub fn notice_page(
  req: Request,
  conn: Connection,
  model: Model,
  graph: String,
  id: String,
) -> Response {
  let params = params(req, 25)
  let today = clock.today()
  let now = timestamp.to_rfc3339(timestamp.system_time(), calendar.utc_offset)
  case finder.detail(conn, id, params, today) {
    Error(Nil) -> wisp.html_response(pages.missing(), 404)
    Ok(#(notice, found)) ->
      pages.notice(pages.NoticePage(
        notice:,
        found:,
        posts: board.posts(conn, Some(id), Some(now)),
        awards: awards.similar(conn, notice.contract, 6),
        doers: graph_http.doers(conn, model, graph, notice),
        context: list.filter(wisp.get_query(req), fn(kv) {
          { kv.0 == "state" || kv.0 == "certifications" } && kv.1 != ""
        }),
        site: site(req),
      ))
      |> wisp.html_response(200)
      |> cacheable
  }
}

/// GET /trades/:code: one industry's listed notices.
pub fn trade_page(req: Request, conn: Connection, code: String) -> Response {
  case finder.trade(conn, code, clock.today()) {
    Error(Nil) -> wisp.html_response(pages.missing(), 404)
    Ok(#(trade, found)) ->
      pages.trade(pages.TradePage(
        trade:,
        found:,
        nearby: finder.nearby(conn, code, clock.today()),
        site: site(req),
      ))
      |> wisp.html_response(200)
      |> cacheable
  }
}

/// robots.txt and the sitemaps. `Error` when the path is none of them.
pub fn seo(
  req: Request,
  path: List(String),
  conn: Connection,
) -> Result(Response, Nil) {
  let site = site(req)
  let today = clock.today()
  case path {
    ["robots.txt"] -> Ok(seo.robots_response(site))
    ["sitemap.xml"] -> Ok(seo.index_response(conn, site, today))
    ["sitemaps", "trades.xml"] -> Ok(seo.trades_response(conn, site, today))
    ["sitemaps", "docs.xml"] -> Ok(seo.docs_response(site))
    ["sitemaps", "notices-" <> file] ->
      Ok(seo.notices_response(conn, site, today, file))
    _ -> Error(Nil)
  }
}

fn cacheable(response: Response) -> Response {
  wisp.set_header(
    response,
    "cache-control",
    "public, max-age=" <> int.to_string(page_max_age),
  )
}

pub fn handle(
  req: Request,
  method: String,
  conn: Connection,
  model: Model,
  graph: String,
) -> Response {
  // These are public answers built from public data, so a page on any
  // site may read them.
  use <- cors
  case req.method, method {
    http.Get, "io.vindor.breakin.findNotices" -> find_notices(req, conn, model)
    http.Get, "io.vindor.teaming.searchPartners" ->
      search_partners(req, conn, model, graph)
    http.Get, "io.vindor.gov." <> query ->
      graph_http.handle(req, query, conn, model, graph)
    http.Get, "io.vindor.teaming.getNotice" -> get_notice(req, conn)
    http.Options, _ ->
      wisp.response(204)
      |> wisp.set_header("access-control-allow-methods", "GET, OPTIONS")
      |> wisp.set_header("access-control-max-age", "86400")
    _, "io.vindor.breakin.findNotices"
    | _, "io.vindor.teaming.searchPartners"
    | _, "io.vindor.teaming.getNotice"
    | _, "io.vindor.gov." <> _
    -> error(405, "InvalidRequest", "these are queries: use GET")
    _, _ -> error(404, "MethodNotImplemented", "unknown method")
  }
}

fn cors(next: fn() -> Response) -> Response {
  next() |> wisp.set_header("access-control-allow-origin", "*")
}

fn search_partners(
  req: Request,
  conn: Connection,
  model: Model,
  graph: String,
) -> Response {
  let query = wisp.get_query(req)
  let found =
    partners.search(
      conn,
      partners.Params(
        notice: first(query, "notice"),
        naics: all(query, "naics"),
        states: all(query, "states"),
        seeking: first(query, "seeking") |> option.map(string.lowercase),
        certifications: all(query, "certifications")
          |> list.map(string.lowercase),
        q: first(query, "q"),
        limit: limit(query, 25),
      ),
      clock.now(),
    )
  // Primes that sub out this kind of work, from public subaward reports.
  let primes =
    graph_http.primes_for(conn, model, graph, found.notice, first(query, "q"))
  partners.found_json(found, primes)
  |> json.to_string
  |> wisp.json_response(200)
}

fn get_notice(req: Request, conn: Connection) -> Response {
  case first(wisp.get_query(req), "notice") {
    None -> error(400, "InvalidRequest", "notice is required")
    Some(id) ->
      case partners.notice_json(conn, id) {
        Ok(body) -> wisp.json_response(json.to_string(body), 200)
        Error(Nil) -> error(400, "NotFound", "no such notice")
      }
  }
}

fn limit(query: List(#(String, String)), default: Int) -> Int {
  first(query, "limit")
  |> option.then(fn(s) { option.from_result(int.parse(s)) })
  |> option.unwrap(default)
  |> int.clamp(1, 100)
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
    Ok(value) -> Some(value)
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
