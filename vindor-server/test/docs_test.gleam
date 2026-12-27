//// The docs at `/docs` and `/docs/<slug>`: the index lists every page,
//// every slug answers with its title and status tag, the page list and
//// the files on disk agree, an unknown slug is a 404, and the docs join
//// the sitemap.

import gleam/http
import gleam/list
import gleam/option.{None}
import gleam/string
import simplifile
import vindor/docs
import vindor/embed/vectors
import vindor/web/router
import wisp
import wisp/simulate

/// A context the docs routes never need a database for: every docs
/// handler reads only `priv/docs/`.
fn context() -> router.Context {
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  router.Context(
    db_path: "build/docs-test.db",
    static: priv <> "/static",
    assets: priv <> "/assets",
    model:,
    jev_key: fn() { None },
    readonly: True,
    outreach: None,
    atproto: None,
    pds: fn(_) { panic as "docs pages never touch a member's server" },
    graph: "build/docs-test-no-graph.db",
  )
}

fn get(req: wisp.Request) -> #(Int, String) {
  let res = router.handle(req, context())
  #(res.status, simulate.read_body(res))
}

pub fn the_docs_home_lists_every_page_test() {
  let #(status, page) = get(simulate.request(http.Get, "/docs"))
  assert status == 200
  list.each(docs.entries, fn(e) {
    assert string.contains(page, "href=\"" <> docs.url(e.slug) <> "\"")
  })
}

pub fn every_page_answers_with_its_title_and_status_tag_test() {
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  list.each(docs.entries, fn(e) {
    let assert Ok(doc) = docs.read(priv, e.slug)
    let #(status, page) = get(simulate.request(http.Get, docs.url(e.slug)))
    assert status == 200
    // The title is escaped on the page: "Who it's for" becomes an HTML
    // entity for the apostrophe, so it's compared escaped too.
    assert string.contains(page, wisp.escape_html(doc.title))
    assert string.contains(page, docs.status_tag(doc.status))
  })
}

pub fn every_page_in_the_list_has_a_file_and_every_file_is_listed_test() {
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  list.each(docs.entries, fn(e) {
    assert simplifile.is_file(priv <> "/docs/" <> e.slug <> ".md") == Ok(True)
  })
  let assert Ok(files) = simplifile.read_directory(priv <> "/docs")
  let slugs = list.map(docs.entries, fn(e) { e.slug })
  list.each(files, fn(file) {
    case string.ends_with(file, ".md") {
      True -> {
        let slug = string.drop_end(file, 3)
        assert list.contains(slugs, slug)
      }
      False -> Nil
    }
  })
}

pub fn an_unknown_slug_is_not_found_test() {
  let #(status, page) = get(simulate.request(http.Get, "/docs/no-such-page"))
  assert status == 404
  assert string.contains(page, "href=\"/docs\"")
}

pub fn docs_tests_still_opens_the_app_test() {
  let #(status, page) = get(simulate.request(http.Get, "/docs/tests"))
  assert status == 200
  assert !string.contains(page, "docs-prose")
}

pub fn the_sitemap_lists_the_docs_pages_test() {
  let #(_, index) = get(simulate.request(http.Get, "/sitemap.xml"))
  assert string.contains(index, "/sitemaps/docs.xml")
  let #(status, docs_sitemap) =
    get(simulate.request(http.Get, "/sitemaps/docs.xml"))
  assert status == 200
  list.each(docs.entries, fn(e) {
    assert string.contains(docs_sitemap, docs.url(e.slug))
  })
}

pub fn a_header_with_script_in_the_title_is_escaped_test() {
  let assert Ok(doc) =
    docs.parse(
      "title: <script>bad</script>\ndescription: d\nstatus: live\n---\nBody\n",
    )
  assert doc.title == "<script>bad</script>"
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let html = docs.page_html(priv, "https://vindor.io", "what-is-vindor", doc)
  assert !string.contains(html, "<script>bad</script>")
  assert string.contains(html, "&lt;script&gt;bad&lt;/script&gt;")
}
