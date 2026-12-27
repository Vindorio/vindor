//// The overview page at `/`, through the router: what a visitor sees, where
//// someone signed in is sent, and that search engines are told about it.

import gleam/http
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import simplifile
import sqlight
import stand_in
import vindor/atproto/account
import vindor/db
import vindor/embed/vectors
import vindor/ops/ingest
import vindor/web/router
import vindor_core/contract.{Contract}
import wisp
import wisp/simulate

/// A fresh, seeded database with sign-in on and one notice open until 2099.
fn context(name: String) -> router.Context {
  let path = "build/landing-" <> name <> ".db"
  list.each(["", "-wal", "-shm"], fn(suffix) {
    simplifile.delete(path <> suffix)
  })
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = db.open(path)
  let assert Ok(Nil) = db.migrate(conn)
  let assert Ok(_) = db.seed(conn, priv)
  ingest.apply(conn, [open_notice()], "2026-12-01T06:00:00Z")
  let _ = db.embed_missing(conn, model)
  let _ = sqlight.close(conn)
  router.Context(
    db_path: path,
    static: priv <> "/static",
    assets: priv <> "/assets",
    model:,
    jev_key: fn() { None },
    readonly: True,
    outreach: None,
    atproto: Some(account.auth(None, 3000, "a secret only the tests know")),
    pds: fn(_) { stand_in.pds() },
    graph: "build/no-graph.db",
  )
}

fn open_notice() -> contract.Contract {
  Contract(
    id: "landing-open-notice",
    title: "Structured cabling and fiber for a federal building",
    agency: "GENERAL SERVICES ADMINISTRATION",
    office: "PBS",
    kind: "Solicitation",
    naics: "238210",
    set_aside: "SBA",
    set_aside_label: "Total Small Business Set-Aside",
    state: "VA",
    deadline: "2099-01-01",
    link: "https://sam.gov/landing-open-notice",
    description: "Install structured cabling and fiber optic lines.",
  )
}

fn get(ctx: router.Context, req: wisp.Request) -> #(Int, String) {
  let res = router.handle(req, ctx)
  #(res.status, simulate.read_body(res))
}

pub fn signed_out_home_shows_the_overview_test() {
  let ctx = context("signed-out")
  let #(status, page) = get(ctx, simulate.request(http.Get, "/"))
  assert status == 200
  assert string.contains(
    page,
    "SAM.gov tells you a contract exists. Vindor tells you whether to bid, team up or pass, and names the partner.",
  )
  assert string.contains(page, "The people can work for the people.")
  assert string.contains(page, "<meta property=\"og:title\"")
  assert string.contains(page, "<link rel=\"canonical\"")
  assert string.contains(page, "/assets/logo.svg")
  assert string.contains(page, "<b>1</b> open federal contracts")
  assert string.contains(page, "Start here")
  assert string.contains(
    page,
    "Structured cabling and fiber for a federal building",
  )
  assert string.contains(page, "href=\"/notices/landing-open-notice\"")
  assert string.contains(page, "Questions")
  assert string.contains(page, "href=\"/docs\"")
  assert string.contains(page, "href=\"/docs/tests\"")
  assert string.contains(page, "id=\"account\"")
  assert !string.contains(page, "/stats")
  assert !string.contains(page, "$")
}

pub fn a_signed_in_visit_to_home_goes_to_matches_test() {
  let ctx = context("signed-in")
  let assert Some(auth) = ctx.atproto
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    stand_in.sign_in(conn, auth, "session-home", "did:plc:home", "h.example")
  let _ = sqlight.close(conn)
  let res =
    router.handle(
      simulate.request(http.Get, "/")
        |> simulate.cookie("vindor_session", "session-home", wisp.Signed),
      ctx,
    )
  assert res.status == 303
  assert list.key_find(res.headers, "location") == Ok("/matches")
}

pub fn the_sitemap_lists_the_home_page_test() {
  let ctx = context("sitemap")
  let #(status, notices) =
    get(ctx, simulate.request(http.Get, "/sitemaps/notices-1.xml"))
  assert status == 200
  assert string.contains(notices, "/</loc>")
}

pub fn with_sign_in_on_home_offers_to_create_an_account_test() {
  let ctx = context("signin-on")
  let #(status, page) = get(ctx, simulate.request(http.Get, "/"))
  assert status == 200
  assert string.contains(
    page,
    "<input type=\"hidden\" name=\"prompt\" value=\"create\">",
  )
  assert !string.contains(page, "Company accounts open on vindor.io soon.")
}

pub fn with_sign_in_off_home_says_accounts_open_soon_test() {
  let ctx = router.Context(..context("signin-off"), atproto: None)
  let #(status, page) = get(ctx, simulate.request(http.Get, "/"))
  assert status == 200
  assert string.contains(page, "Company accounts open on vindor.io soon.")
  assert !string.contains(page, "prompt")
}
