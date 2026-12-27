//// What search engines read: robots.txt and the sitemaps.
////
//// The overview page at `/` is listed first. After it, only notice pages
//// worth landing on are listed: open, reserved for small business, and not
//// already promised to one company (`finder.listed`).
//// Industry pages are listed once they have enough of those to be useful.
//// Closed notices drop out of the sitemap on the next request, and their
//// pages say `noindex`.

import gleam/int
import gleam/list
import gleam/string
import sqlight.{type Connection}
import vindor/docs
import vindor/finder
import vindor/finder/pages
import wisp.{type Response}

/// The most URLs one sitemap file may hold (sitemaps.org).
pub const max_urls = 50_000

/// How long a sitemap may be cached: the notice list changes daily.
const sitemap_max_age = 86_400

/// Everything under /api, /oauth and /xrpc is data for programs, and the
/// alert preview is one person's email.
pub fn robots(site: String) -> String {
  string.join(
    [
      "User-agent: *",
      "Allow: /",
      "Disallow: /api/",
      "Disallow: /oauth/",
      "Disallow: /xrpc/",
      "Disallow: /alert/",
      "Disallow: /unsubscribe/",
      "",
      "Sitemap: " <> site <> "/sitemap.xml",
      "",
    ],
    "\n",
  )
}

/// How many notice sitemap files `count` notices need. Always at least one,
/// so the index never points at nothing.
pub fn files_needed(count: Int, size: Int) -> Int {
  int.max(1, { count + size - 1 } / size)
}

/// The sitemap index: one file per `max_urls` notices, then industries.
pub fn index(site: String, notice_files: Int, today: String) -> String {
  let entry = fn(path) {
    "<sitemap><loc>"
    <> xml(site <> path)
    <> "</loc><lastmod>"
    <> today
    <> "</lastmod></sitemap>"
  }
  string.concat([
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n",
    "<sitemapindex xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">",
    string.concat(
      int.range(from: notice_files, to: 0, with: [], run: fn(acc, n) {
        [entry("/sitemaps/notices-" <> int.to_string(n) <> ".xml"), ..acc]
      }),
    ),
    entry("/sitemaps/trades.xml"),
    entry("/sitemaps/docs.xml"),
    "</sitemapindex>\n",
  ])
}

/// A sitemap file: absolute URLs, each with the day it last changed when
/// that is a real date.
pub fn urlset(entries: List(#(String, String))) -> String {
  string.concat([
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n",
    "<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">",
    string.concat(
      list.map(entries, fn(entry) {
        string.concat([
          "<url><loc>",
          xml(entry.0),
          "</loc>",
          case day(entry.1) {
            Ok(d) -> "<lastmod>" <> d <> "</lastmod>"
            Error(Nil) -> ""
          },
          "</url>",
        ])
      }),
    ),
    "</urlset>\n",
  ])
}

// --- handlers -------------------------------------------------------------------

pub fn robots_response(site: String) -> Response {
  wisp.response(200)
  |> wisp.set_header("content-type", "text/plain; charset=utf-8")
  |> wisp.set_header("cache-control", "public, max-age=86400")
  |> wisp.string_body(robots(site))
}

pub fn index_response(
  conn: Connection,
  site: String,
  today: String,
) -> Response {
  index(site, files_needed(finder.listed_count(conn, today), max_urls), today)
  |> xml_response
}

/// `file` is the part of `notices-<n>.xml` after the dash. A number past
/// the last file is a 404, so a stale index never serves an empty file.
pub fn notices_response(
  conn: Connection,
  site: String,
  today: String,
  file: String,
) -> Response {
  let number = case string.split_once(file, ".xml") {
    Ok(#(n, "")) -> int.parse(n)
    _ -> Error(Nil)
  }
  case number {
    Ok(n) if n >= 1 ->
      case finder.listed(conn, today, page: n, size: max_urls) {
        [] if n > 1 -> wisp.not_found()
        rows ->
          rows
          |> list.map(fn(row) { #(pages.notice_url(site, row.0), row.1) })
          |> home_first(n, site, today)
          |> urlset
          |> xml_response
      }
    _ -> wisp.not_found()
  }
}

/// The overview page at `/` heads the first notices file: the index may
/// only name files, and every site has at least that one.
fn home_first(
  entries: List(#(String, String)),
  file: Int,
  site: String,
  today: String,
) -> List(#(String, String)) {
  case file {
    1 -> [#(site <> "/", today), ..entries]
    _ -> entries
  }
}

pub fn trades_response(
  conn: Connection,
  site: String,
  today: String,
) -> Response {
  finder.trades(conn, today, min: pages.trade_min)
  |> list.map(fn(t) { #(pages.trade_url(site, t.code), t.latest) })
  |> urlset
  |> xml_response
}

/// Every docs page, as a flat list: there is no "modified" date to give,
/// so none is sent.
pub fn docs_response(site: String) -> Response {
  docs.entries
  |> list.map(fn(e) { #(site <> docs.url(e.slug), "") })
  |> urlset
  |> xml_response
}

fn xml_response(body: String) -> Response {
  wisp.response(200)
  |> wisp.set_header("content-type", "application/xml; charset=utf-8")
  |> wisp.set_header(
    "cache-control",
    "public, max-age=" <> int.to_string(sitemap_max_age),
  )
  |> wisp.string_body(body)
}

// --- helpers --------------------------------------------------------------------

/// A YYYY-MM-DD day, or nothing: a malformed lastmod makes a search engine
/// reject the whole file.
fn day(value: String) -> Result(String, Nil) {
  let d = string.slice(value, 0, 10)
  case string.to_graphemes(d) {
    [y1, y2, y3, y4, "-", m1, m2, "-", d1, d2] ->
      case
        list.all([y1, y2, y3, y4, m1, m2, d1, d2], fn(g) {
          string.contains("0123456789", g)
        })
      {
        True -> Ok(d)
        False -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}

/// Escape text for an XML element.
pub fn xml(text: String) -> String {
  text
  |> string.replace("&", "&amp;")
  |> string.replace("<", "&lt;")
  |> string.replace(">", "&gt;")
  |> string.replace("\"", "&quot;")
  |> string.replace("'", "&apos;")
}
