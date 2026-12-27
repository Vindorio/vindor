//// The docs at `/docs` and `/docs/<slug>`: one Markdown file per page in
//// `priv/docs/`, read fresh on each request. A file opens with three
//// lines, `title:`, `description:` and `status:`, then a `---` line and
//// the body in Markdown. `status` is one of `live`, `building`, `planned`
//// or `mixed`, shown as a tag; a section whose own tag differs from the
//// page's opens with `> **Planned.** …` and the same four words, which
//// becomes a tagged blockquote once rendered.
////
//// The page list below is the data: every slug, its group and the order
//// the sidebar and the index's card grid show them in. `index` is Docs'
//// own home, served at `/docs` rather than `/docs/index`. A slug with no
//// file, or a file whose header doesn't parse, answers like an unknown
//// slug: a 404 that links back to `/docs`, never a crash.

import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import mork
import simplifile
import vindor/finder/pages.{esc}
import vindor_core/finder/text
import wisp.{type Response}

pub type Status {
  Live
  Building
  Planned
  Mixed
}

pub type Doc {
  Doc(title: String, description: String, status: Status, body: String)
}

pub type Entry {
  Entry(group: String, slug: String)
}

/// Every page, in the order the sidebar and the index's card grid show
/// them.
pub const entries = [
  Entry("Start here", "index"),
  Entry("Start here", "what-is-vindor"),
  Entry("Start here", "quick-start"),
  Entry("Start here", "who-its-for"),
  Entry("For businesses", "finding-contracts"),
  Entry("For businesses", "reading-a-match"),
  Entry("For businesses", "teaming-up"),
  Entry("For businesses", "your-company-account"),
  Entry("For businesses", "pursuits-and-alerts"),
  Entry("For developers", "build-in-the-open"),
  Entry("For developers", "credit-and-pay"),
  Entry("For agencies and the public", "for-agencies"),
  Entry("For agencies and the public", "the-public-record"),
  Entry("Build on Vindor", "records-and-lexicons"),
  Entry("Build on Vindor", "public-queries"),
  Entry("Build on Vindor", "data-and-vectors"),
  Entry("Build on Vindor", "run-your-own-copy"),
  Entry("About", "principles"),
  Entry("About", "faq"),
]

/// The groups, in the order the sidebar shows them.
const groups = [
  "Start here", "For businesses", "For developers",
  "For agencies and the public", "Build on Vindor", "About",
]

/// Where a slug lives: `/docs` for the index, `/docs/<slug>` for the rest.
pub fn url(slug: String) -> String {
  case slug {
    "index" -> "/docs"
    _ -> "/docs/" <> slug
  }
}

fn path_of(priv: String, slug: String) -> String {
  priv <> "/docs/" <> slug <> ".md"
}

/// Read and parse one page's file. `Error(Nil)` for no file, a header
/// that doesn't parse, or a status that isn't one of the four words.
pub fn read(priv: String, slug: String) -> Result(Doc, Nil) {
  use content <- result.try(
    simplifile.read(path_of(priv, slug)) |> result.replace_error(Nil),
  )
  parse(content)
}

/// The three-line header, a `---` line, then the body.
pub fn parse(content: String) -> Result(Doc, Nil) {
  use #(header, body) <- result.try(
    string.split_once(content, "\n---\n") |> result.replace_error(Nil),
  )
  use title <- result.try(field(header, "title"))
  use description <- result.try(field(header, "description"))
  use status_raw <- result.try(field(header, "status"))
  use status <- result.try(status_from_string(status_raw))
  Ok(Doc(title:, description:, status:, body:))
}

fn field(header: String, key: String) -> Result(String, Nil) {
  header
  |> string.split("\n")
  |> list.find_map(fn(line) {
    case string.split_once(line, ":") {
      Ok(#(k, v)) if k == key -> Ok(string.trim(v))
      _ -> Error(Nil)
    }
  })
  |> result.map(string.trim)
}

fn status_from_string(raw: String) -> Result(Status, Nil) {
  case raw {
    "live" -> Ok(Live)
    "building" -> Ok(Building)
    "planned" -> Ok(Planned)
    "mixed" -> Ok(Mixed)
    _ -> Error(Nil)
  }
}

pub fn status_label(status: Status) -> String {
  case status {
    Live -> "Live"
    Building -> "Being built"
    Planned -> "Planned"
    Mixed -> "Mixed"
  }
}

fn status_class(status: Status) -> String {
  case status {
    Live -> "live"
    Building -> "building"
    Planned -> "planned"
    Mixed -> "mixed"
  }
}

pub fn status_tag(status: Status) -> String {
  "<span class=\"docs-status docs-status-"
  <> status_class(status)
  <> "\">"
  <> status_label(status)
  <> "</span>"
}

/// Markdown to HTML, with tables on (`records-and-lexicons`,
/// `public-queries`), and every `> **Live.** …` style blockquote turned
/// into a tagged one so the CSS can draw it as a section tag.
pub fn render_markdown(body: String) -> String {
  mork.configure()
  |> mork.tables(True)
  |> mork.parse_with_options(body)
  |> mork.to_html
  |> tag_status_blockquotes
}

const status_markers = [
  #("Live.", "live"),
  #("Being built.", "building"),
  #("Planned.", "planned"),
  #("Mixed.", "mixed"),
]

fn tag_status_blockquotes(html: String) -> String {
  list.fold(status_markers, html, fn(acc, marker) {
    let #(label, class) = marker
    string.replace(
      acc,
      "<blockquote>\n<p><strong>" <> label <> "</strong>",
      "<blockquote class=\"docs-status-block docs-status-block-"
        <> class
        <> "\">\n<p><strong>"
        <> label
        <> "</strong>",
    )
  })
}

// --- handlers ---------------------------------------------------------------

/// GET /docs: the docs home, built from `index.md`. `site` is this site's
/// own address (`vindor/finder/http.site`), for the canonical link.
pub fn index_response(site: String) -> Response {
  let priv = priv_dir()
  case read(priv, "index") {
    Error(Nil) -> missing(priv, site)
    Ok(doc) -> wisp.html_response(index_html(priv, site, doc), 200)
  }
}

/// GET /docs/<slug>, for every slug but `tests` (which stays the app's).
pub fn page_response(site: String, slug: String) -> Response {
  let priv = priv_dir()
  case list.any(entries, fn(e) { e.slug == slug }) {
    False -> missing(priv, site)
    True ->
      case read(priv, slug) {
        Error(Nil) -> missing(priv, site)
        Ok(doc) -> wisp.html_response(page_html(priv, site, slug, doc), 200)
      }
  }
}

fn priv_dir() -> String {
  let assert Ok(dir) = wisp.priv_directory("vindor_server")
  dir
}

/// The page, in the app's frame with the docs sidebar. Exposed without a
/// request so the parser and the renderer can be tested on their own.
pub fn page_html(priv: String, site: String, slug: String, doc: Doc) -> String {
  pages.layout_with(
    title: doc.title,
    description: doc.description,
    canonical: Some(site <> url(slug)),
    index: True,
    sidebar: sidebar(priv, slug),
    body: head(doc) <> prose(doc.body),
  )
}

/// `index.md`'s own text, then the card grid of every other page, grouped.
pub fn index_html(priv: String, site: String, doc: Doc) -> String {
  pages.layout_with(
    title: doc.title,
    description: doc.description,
    canonical: Some(site <> url("index")),
    index: True,
    sidebar: sidebar(priv, "index"),
    body: head(doc) <> prose(doc.body) <> grid(priv),
  )
}

fn head(doc: Doc) -> String {
  "<header class=\"page-head\"><p class=\"page-eyebrow\">Docs</p>"
  <> "<h1 class=\"page-title\">"
  <> esc(doc.title)
  <> " "
  <> status_tag(doc.status)
  <> "</h1></header>\n"
}

fn prose(body: String) -> String {
  "<div class=\"docs-prose\">" <> render_markdown(body) <> "</div>\n"
}

fn grid(priv: String) -> String {
  string.concat(
    list.map(groups, fn(group) {
      let items =
        list.filter(entries, fn(e) { e.group == group && e.slug != "index" })
      case items {
        [] -> ""
        _ ->
          "<section class=\"docs-grid-group\"><h2>"
          <> esc(group)
          <> "</h2><div class=\"docs-grid\">"
          <> string.concat(list.map(items, fn(e) { card(priv, e) }))
          <> "</div></section>\n"
      }
    }),
  )
}

fn card(priv: String, e: Entry) -> String {
  let #(title, description) = case read(priv, e.slug) {
    Ok(doc) -> #(doc.title, doc.description)
    Error(Nil) -> #(prettify(e.slug), "")
  }
  "<a class=\"ui-card ui-card-square ui-card-interactive docs-card\" href=\""
  <> url(e.slug)
  <> "\"><h3 class=\"ui-card-title\">"
  <> esc(title)
  <> "</h3><p class=\"ui-card-content\">"
  <> esc(description)
  <> "</p></a>"
}

/// The docs sidebar: every page, grouped, the current one marked. A plain
/// link to the Test cases page closes the About group: its data is the
/// app's, so it stays there.
fn sidebar(priv: String, current: String) -> String {
  "<nav class=\"shell-sidebar\" aria-label=\"Docs\">\n"
  <> string.concat(
    list.map(groups, fn(group) { section(priv, group, current) }),
  )
  <> "</nav>\n"
}

fn section(priv: String, group: String, current: String) -> String {
  let links =
    entries
    |> list.filter(fn(e) { e.group == group })
    |> list.map(fn(e) {
      link(url(e.slug), label_of(priv, e.slug), e.slug == current)
    })
  let links = case group {
    "About" -> list.append(links, [link("/docs/tests", "Test cases", False)])
    _ -> links
  }
  "<section class=\"shell-group\"><h2 class=\"shell-group-label\">"
  <> esc(group)
  <> "</h2><ul>"
  <> string.concat(links)
  <> "</ul></section>\n"
}

fn link(href: String, text: String, current: Bool) -> String {
  "<li><a class=\"shell-link\" href=\""
  <> href
  <> "\""
  <> case current {
    True -> " aria-current=\"page\""
    False -> ""
  }
  <> ">"
  <> esc(text)
  <> "</a></li>"
}

fn label_of(priv: String, slug: String) -> String {
  case read(priv, slug) {
    Ok(doc) -> doc.title
    Error(Nil) -> prettify(slug)
  }
}

/// "quick-start" → "Quick start": a plain stand-in for a page whose file
/// isn't written yet, so the sidebar and the index still show something.
fn prettify(slug: String) -> String {
  slug |> string.replace("-", " ") |> text.capitalise
}

/// The page for an unknown slug, or one whose file is missing or
/// malformed: a 404 that still carries the docs sidebar and a way back.
fn missing(priv: String, _site: String) -> Response {
  let body =
    "<header class=\"page-head\"><p class=\"page-eyebrow\">Docs</p>"
    <> "<h1 class=\"page-title\">No such page</h1>"
    <> "<p class=\"page-lede\">There's no docs page at this address.</p></header>\n"
    <> "<p><a class=\"button\" href=\"/docs\">Back to the docs</a></p>\n"
  pages.layout_with(
    title: "No such docs page",
    description: "Vindor has no docs page at this address.",
    canonical: None,
    index: False,
    sidebar: sidebar(priv, ""),
    body:,
  )
  |> wisp.html_response(404)
}
