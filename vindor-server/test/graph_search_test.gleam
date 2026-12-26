//// The company and graph searches (`vindor/graph/search`, `companies`,
//// `http`), over the small graph in test/fixtures/graph: Acme Cleaning won
//// a janitorial contract at Fort Hood; Bigprime won a help desk contract,
//// subbed parts of it to Acme and to Smallsub, and mentors both.
//// See docs/prd/finder-and-graph.md, stage C2.

import gleam/http
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import graph_test
import simplifile
import sqlight
import vindor/atproto/going
import vindor/db
import vindor/embed/model2vec.{type Model}
import vindor/embed/vectors
import vindor/finder/naics
import vindor/finder/store
import vindor/graph
import vindor/graph/companies
import vindor/graph/embed
import vindor/graph/published
import vindor/graph/search.{type Ctx, Ctx}
import vindor/matching/look
import vindor/web/router
import vindor_core/contract.{type Contract, Contract}
import wisp
import wisp/simulate

const today = "2026-12-11"

fn notice(id: String, title: String, naics: String, about: String) -> Contract {
  Contract(
    id:,
    title:,
    agency: "DEPT OF DEFENSE",
    office: "W6QM MICC-FT HOOD",
    kind: "Combined Synopsis/Solicitation",
    naics:,
    set_aside: "SBA",
    set_aside_label: "Total Small Business Set-Aside",
    state: "TX",
    deadline: "2099-01-01",
    link: "https://sam.gov/opp/" <> id <> "/view",
    description: about,
  )
}

/// A graph built from the fixtures with its vectors, and an app database
/// with three open notices. Returns both paths and the model.
fn world(name: String) -> #(String, String, Model) {
  let graph_path = graph_test.build("search-" <> name)
  let app_path = "build/graph-search-" <> name <> "-app.db"
  list.each(["", "-wal", "-shm"], fn(suffix) {
    simplifile.delete(app_path <> suffix)
  })
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = sqlight.open(graph_path)
  let assert 4 = embed.fill(conn, model, fn(_) { Nil })
  let assert Ok(Nil) = sqlight.close(conn)
  let assert Ok(app) = db.open(app_path)
  let assert Ok(Nil) = db.migrate(app)
  let assert Ok(Nil) = naics.ensure(app, priv)
  list.each(
    [
      notice(
        "jan-1",
        "Janitorial Services for Fort Hood Barracks",
        "561720",
        "The contractor shall clean barracks, offices and restrooms five days a week.",
      ),
      notice(
        "jan-2",
        "Custodial Services, Building 12",
        "561720",
        "Follow-on to contract W91ABC25C0001. Clean offices and floors.",
      ),
      Contract(
        ..notice(
          "it-1",
          "Help Desk and Network Support Services",
          "541512",
          "Tier 1 and tier 2 help desk for the enterprise network.",
        ),
        office: "NAVSUP FLT LOG CTR NORFOLK",
      ),
    ],
    fn(c) { db.put_contract(app, c, "h", "2026-11-10") },
  )
  let _ = db.embed_missing(app, model)
  let assert 3 = store.sync(app, None)
  let assert Ok(Nil) = sqlight.close(app)
  #(graph_path, app_path, model)
}

fn with(name: String, run: fn(Ctx) -> a) -> a {
  let #(graph_path, app_path, model) = world(name)
  let assert Ok(app) = db.open(app_path)
  let assert Ok(answer) =
    graph.with(graph_path, fn(conn) {
      run(Ctx(app:, graph: conn, model:, today:))
    })
  let _ = sqlight.close(app)
  answer
}

fn meaning(ctx: Ctx, q: String) -> search.Meaning {
  let assert Ok(m) = search.meaning(ctx, q)
  m
}

pub fn descriptions_get_a_vector_a_byte_a_dimension_test() {
  let #(graph_path, _, model) = world("vectors")
  let assert Some(status) = graph.status(graph_path)
  // Five descriptions; the one that only says what a prime award buys is
  // not evidence, so it has no vector.
  assert status.texts == 5
  assert status.vectors == 4
  let assert Ok(conn) = sqlight.open(graph_path)
  // A second run has nothing to add.
  assert embed.fill(conn, model, fn(_) { Nil }) == 0
  let assert Ok(Nil) = sqlight.close(conn)
  let assert Ok(vector) = vectors.encode(model, "janitorial services")
  let stored = embed.quantize(vector)
  assert string.length(string.inspect(stored)) > 0
  let assert <<_:bytes-size(256)>> = stored
}

pub fn a_search_names_who_wins_who_subs_out_and_who_is_hired_test() {
  use ctx <- with("roles")
  let assert [acme] =
    companies.winners(ctx, meaning(ctx, "janitorial services"), 10)
  assert acme.uei == "AAAAAAAAAAA1"
  assert acme.name == "Acme Cleaning Services LLC"
  // Small on its 2025 award, not on its 2026 one: the newest one counts.
  assert acme.small == Some(False)
  assert acme.score > 50
  assert acme.reasons
    == ["1 prime contract", "Buying offices: 1", "Last action 2026-02-01"]
  let assert [evidence] = acme.evidence
  assert evidence.ref == "CONT_AWD_A1"
  assert evidence.text == "JANITORIAL SERVICES FOR FORT HOOD BARRACKS"
  assert evidence.date == Some("2025-03-01")
  assert evidence.office == Some("W6QM Micc-Ft Hood")

  let assert [bigprime, ..] =
    companies.primes(ctx, meaning(ctx, "network cabling"), 10)
  assert bigprime.uei == "BBBBBBBBBBB2"
  assert bigprime.parent == Some("Mega Holdings Corp")
  assert bigprime.reasons
    == [
      "2 subawards reported", "50% of them went to small businesses",
      "1 small sub", "Last subaward 2026-01-15",
    ]
  let assert [closest, ..] = bigprime.evidence
  assert closest.text == "NETWORK CABLING INSTALL"

  let assert [smallsub, ..] =
    companies.subs(ctx, meaning(ctx, "network cabling"), 10)
  assert smallsub.uei == "CCCCCCCCCCC3"
  assert smallsub.reasons
    == ["2 subawards from 2 primes", "Last subaward 2026-01-18"]

  // Words nothing in the graph is about find no one.
  assert companies.winners(ctx, meaning(ctx, "dental implants"), 10) == []
}

pub fn a_recompete_names_the_incumbent_and_what_may_follow_test() {
  use ctx <- with("recompetes")
  let assert [r] = companies.recompetes(ctx, meaning(ctx, "janitorial"), 10)
  assert r.award_key == "CONT_AWD_A1"
  assert r.piid == "W91ABC25C0001"
  assert r.incumbent == "Acme Cleaning Services LLC"
  assert r.incumbent_uei == Some("AAAAAAAAAAA1")
  assert r.end_date == "2027-09-30"
  assert r.agency == Some("Department of Defense")
  // One notice cites the award's number; another is the same office buying
  // the same work.
  assert list.sort(r.notices, fn(a, b) { string.compare(a.0, b.0) })
    == [
      #("jan-1", "Janitorial Services for Fort Hood Barracks", "likely"),
      #("jan-2", "Custodial Services, Building 12", "confirmed"),
    ]
  // An award that ends outside the window is not a recompete yet.
  let ctx = Ctx(..ctx, today: "2024-01-01")
  assert companies.recompetes(ctx, meaning(ctx, "janitorial"), 10) == []
}

pub fn offices_say_how_open_they_are_without_a_dollar_test() {
  use ctx <- with("offices")
  let assert [office] = companies.offices(ctx, meaning(ctx, "janitorial"), 10)
  assert office.code == "W91ABC"
  assert office.name == "W6QM Micc-Ft Hood"
  assert office.matches == 1
  assert office.set_aside_share == Some(1.0)
  assert office.median_offers == Some(4.0)
  assert office.newcomer_share == Some(1.0)
  // jan-1 and jan-2 are open at this office.
  assert office.open_notices == 2
}

pub fn mentors_come_with_their_proteges_test() {
  use ctx <- with("mentors")
  let assert [mentor] =
    companies.mentors(ctx, meaning(ctx, "help desk network support"), 10)
  assert mentor.company.uei == "BBBBBBBBBBB2"
  let assert ["SBA-approved mentor to 2 protégés", certs] =
    mentor.company.reasons
  assert string.contains(certs, "WOSB")
  assert list.map(mentor.proteges, fn(p) { p.uei })
    |> list.sort(string.compare)
    == ["AAAAAAAAAAA1", "CCCCCCCCCCC3"]
}

pub fn the_industry_for_some_words_comes_with_what_backs_it_test() {
  use ctx <- with("industries")
  let assert [first, ..] = companies.industries(ctx, meaning(ctx, "janitorial"))
  assert first.code == "561720"
  assert first.title == "Janitorial Services"
  // Acme's award is filed under it.
  assert first.close_awards == 1
}

pub fn a_company_has_its_links_and_its_newest_awards_test() {
  use ctx <- with("profile")
  let assert Some(p) = companies.profile(ctx, " bbbbbbbbbbb2 ")
  assert p.name == "Bigprime INC"
  assert p.small == Some(False)
  assert p.parent == Some("Mega Holdings Corp")
  assert #(p.awards_won, p.subs_given, p.subs_got) == #(1, 2, 0)
  let links =
    list.map(p.edges, fn(e) {
      e.kind <> " " <> e.direction <> " " <> e.other_name
    })
  assert list.contains(links, "bought-by in Navsup Flt Log Ctr Norfolk")
  assert list.contains(links, "subbed-to out Acme Cleaning Services LLC")
  assert list.contains(links, "subbed-to out Smallsub LLC")
  assert list.contains(links, "mentor-of out Acme Cleaning Services LLC")
  assert list.contains(links, "mentor-of out Smallsub LLC")
  assert list.contains(links, "parent-of in Mega Holdings Corp")
  let assert [award] = p.awards
  assert award.text == "ENTERPRISE HELP DESK AND NETWORK SUPPORT"
  // The open notice that reads like its work.
  let assert [#("it-1", _, _), ..] = p.open_notices

  // The other side sees the same links from its end.
  let assert Some(acme) = companies.profile(ctx, "AAAAAAAAAAA1")
  let links =
    list.map(acme.edges, fn(e) {
      e.kind <> " " <> e.direction <> " " <> e.other_name
    })
  assert list.contains(links, "subbed-to in Bigprime INC")
  assert list.contains(links, "mentor-of in Bigprime INC")
  assert companies.profile(ctx, "NOSUCHUEI000") == None
}

fn context(app_path: String, graph_path: String, model: Model) {
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  router.Context(
    db_path: app_path,
    static: priv <> "/static",
    assets: priv <> "/assets",
    model:,
    jev_key: fn() { None },
    readonly: True,
    outreach: None,
    atproto: None,
    pds: going.pds,
    graph: graph_path,
  )
}

pub fn the_graph_queries_answer_any_site_and_never_with_money_test() {
  let #(graph_path, app_path, model) = world("http")
  let ctx = context(app_path, graph_path, model)
  let ask = fn(path) { router.handle(simulate.request(http.Get, path), ctx) }
  let body = fn(path) {
    let response = ask(path)
    assert response.status == 200
    assert list.key_find(response.headers, "access-control-allow-origin")
      == Ok("*")
    simulate.read_body(response)
  }
  let winners =
    body("/xrpc/io.vindor.gov.searchCompanies?q=janitorial&role=winner")
  assert string.contains(winners, "\"role\":\"winner\"")
  assert string.contains(winners, "\"uei\":\"AAAAAAAAAAA1\"")
  assert string.contains(winners, "\"ref\":\"CONT_AWD_A1\"")
  // By a notice's own meaning: who gets hired for work like it-1.
  let subs = body("/xrpc/io.vindor.gov.searchCompanies?notice=it-1&role=sub")
  assert string.contains(subs, "\"uei\":\"AAAAAAAAAAA1\"")
  let company = body("/xrpc/io.vindor.gov.getCompany?uei=BBBBBBBBBBB2")
  assert string.contains(company, "\"subawardsGiven\":2")
  assert string.contains(company, "\"kind\":\"mentor-of\"")
  let all =
    [
      winners,
      subs,
      company,
      body("/xrpc/io.vindor.gov.findRecompetes?q=janitorial"),
      body("/xrpc/io.vindor.gov.findOffices?q=janitorial"),
      body("/xrpc/io.vindor.gov.findMentors?q=help+desk+network+support"),
      body("/xrpc/io.vindor.gov.suggestNaics?q=janitorial"),
    ]
    |> string.join("\n")
  assert string.contains(all, "\"recompetes\":[{\"awardKey\":\"CONT_AWD_A1\"")
  assert string.contains(all, "\"offices\":[{\"code\":\"W91ABC\"")
  assert string.contains(
    all,
    "\"mentors\":[{\"mentor\":{\"uei\":\"BBBBBBBBBBB2\"",
  )
  assert string.contains(all, "\"industries\":[{\"code\":\"561720\"")
  // The fixtures have amounts on every award and subaward. None gets out.
  list.each(
    ["amount", "dollar", "value", "obligat", "$", "650000", "120000", "price"],
    fn(word) {
      assert !string.contains(string.lowercase(all), word)
    },
  )

  assert ask("/xrpc/io.vindor.gov.searchCompanies").status == 400
  assert ask("/xrpc/io.vindor.gov.searchCompanies?q=janitorial&role=boss").status
    == 400
  assert ask("/xrpc/io.vindor.gov.searchCompanies?notice=nope").status == 400
  assert ask("/xrpc/io.vindor.gov.getCompany?uei=NOSUCHUEI000").status == 400
  assert ask("/xrpc/io.vindor.gov.nothing?q=x").status == 404
  assert router.handle(
      simulate.request(http.Post, "/xrpc/io.vindor.gov.findOffices?q=x"),
      ctx,
    ).status
    == 405

  // The partner search now names primes that sub this kind of work out.
  let partners =
    body("/xrpc/io.vindor.teaming.searchPartners?q=network+cabling")
  assert string.contains(
    partners,
    "\"primes\":[{\"kind\":\"prime\",\"uei\":\"BBBBBBBBBBB2\",\"name\":\"Bigprime INC\"",
  )
}

pub fn without_a_graph_the_queries_say_so_and_the_rest_works_test() {
  let #(_, app_path, model) = world("none")
  let ctx = context(app_path, "build/no-such-graph.db", model)
  let ask = fn(path) { router.handle(simulate.request(http.Get, path), ctx) }
  let refused = ask("/xrpc/io.vindor.gov.searchCompanies?q=janitorial")
  assert refused.status == 503
  assert string.contains(simulate.read_body(refused), "GraphNotLoaded")
  assert ask("/company/AAAAAAAAAAA1").status == 404
  // The notice page and the partner search carry on without it.
  let page = ask("/notices/jan-1")
  assert page.status == 200
  assert !string.contains(
    simulate.read_body(page),
    "Who does this kind of work",
  )
  let partners = ask("/xrpc/io.vindor.teaming.searchPartners?q=janitorial")
  assert string.contains(simulate.read_body(partners), "\"primes\":[]")

  // A graph with no vectors yet cannot rank anything: the same answer.
  let bare = graph_test.build("search-bare")
  let ctx = context(app_path, bare, model)
  assert router.handle(
      simulate.request(
        http.Get,
        "/xrpc/io.vindor.gov.searchCompanies?q=janitorial",
      ),
      ctx,
    ).status
    == 503
}

pub fn a_company_page_shows_its_record_and_links_to_the_others_test() {
  let #(graph_path, app_path, model) = world("page")
  let ctx = context(app_path, graph_path, model)
  let ask = fn(path) { router.handle(simulate.request(http.Get, path), ctx) }
  let response = ask("/company/BBBBBBBBBBB2")
  assert response.status == 200
  let page = simulate.read_body(response)
  assert string.contains(page, "<h1 class=\"page-title\">Bigprime INC</h1>")
  assert string.contains(
    page,
    "UEI BBBBBBBBBBB2 · not a small business · part of Mega Holdings Corp",
  )
  assert string.contains(
    page,
    "<p class=\"kit-panel-eyebrow\">Subcontracted to</p>",
  )
  assert string.contains(
    page,
    "<a href=\"/company/CCCCCCCCCCC3\">Smallsub LLC</a>",
  )
  assert string.contains(
    page,
    "<p class=\"kit-panel-eyebrow\">SBA mentor to</p>",
  )
  assert string.contains(page, "<p class=\"kit-panel-eyebrow\">Owned by</p>")
  assert string.contains(page, "<a href=\"/notices/it-1\">")
  // A page about a named business is not offered to search engines.
  assert string.contains(page, "<meta name=\"robots\" content=\"noindex\">")
  list.each(["$", "dollar", "650000", "555-0100", "Home St"], fn(word) {
    assert !string.contains(page, word)
  })
  assert ask("/company/NOSUCHUEI000").status == 404

  // A notice's page names who does that kind of work.
  let notice = simulate.read_body(ask("/notices/it-1"))
  assert string.contains(
    notice,
    "<p class=\"kit-panel-eyebrow\">Who does this kind of work</p>",
  )
  assert string.contains(notice, "<h3>Won it as a prime</h3>")
  assert string.contains(
    notice,
    "<a href=\"/company/BBBBBBBBBBB2\">Bigprime INC</a>",
  )
  assert string.contains(notice, "<h3>Were hired as a sub for it</h3>")
}

pub fn the_vectors_searched_over_are_published_a_page_at_a_time_test() {
  let #(graph_path, app_path, model) = world("published")
  let ctx = context(app_path, graph_path, model)
  let ask = fn(path) { router.handle(simulate.request(http.Get, path), ctx) }

  let response = ask("/vectors/evidence.jsonl")
  assert response.status == 200
  assert list.key_find(response.headers, "access-control-allow-origin")
    == Ok("*")
  // Four vectors fit on one page, so nothing points at a next one.
  assert list.key_find(response.headers, "link") == Error(Nil)
  let assert [recipe, ..lines] =
    simulate.read_body(response) |> string.trim |> string.split("\n")
  assert string.contains(recipe, "\"recipe\":\"blink-8M/256/1/i8\"")
  assert string.contains(recipe, "\"kind\":\"evidence\"")
  assert list.length(lines) == 4
  // A vector is keyed by its description's md5, so anyone holding the same
  // public description can find it. No description, company or award is in
  // the file.
  let key = published.md5_hex("JANITORIAL SERVICES FOR FORT HOOD BARRACKS")
  assert string.length(key) == 32
  let assert Ok(line) =
    list.find(lines, string.contains(_, "\"id\":\"" <> key <> "\""))
  // 256 numbers, one for each dimension.
  let assert [_, numbers] = string.split(line, "\"vec\":[")
  assert list.length(string.split(numbers, ",")) == 256
  list.each(["JANITORIAL", "AAAAAAAAAAA1", "CONT_AWD", "Acme"], fn(word) {
    assert !string.contains(string.join(lines, "\n"), word)
  })

  // Open notices: three, keyed by notice id, as floats.
  let assert [recipe, ..lines] =
    simulate.read_body(ask("/vectors/notice.jsonl"))
    |> string.trim
    |> string.split("\n")
  assert string.contains(recipe, "\"recipe\":\"blink-8M/256/1\"")
  assert list.length(lines) == 3
  let assert [first, ..] = lines
  assert string.starts_with(first, "{\"id\":\"it-1\",\"vec\":[")
  // The next page starts after the id it is given.
  let assert [_, ..rest] =
    simulate.read_body(ask("/vectors/notice.jsonl?after=jan-1"))
    |> string.trim
    |> string.split("\n")
  let assert [only] = rest
  assert string.starts_with(only, "{\"id\":\"jan-2\"")

  assert ask("/vectors/companies.jsonl").status == 404
  // Without a graph the notices are still published; the evidence is not.
  let ctx = context(app_path, "build/no-such-graph.db", model)
  let ask = fn(path) { router.handle(simulate.request(http.Get, path), ctx) }
  assert ask("/vectors/notice.jsonl").status == 200
  assert ask("/vectors/evidence.jsonl").status == 404
}

pub fn a_full_page_of_vectors_points_at_the_next_test() {
  let #(graph_path, _, _) = world("pages")
  let assert Ok(pages) =
    graph.with(graph_path, fn(conn) {
      let first = published.evidence(conn, 0, 3)
      let assert Some(after) = first.next
      let assert Ok(after) = int.parse(after)
      #(first, published.evidence(conn, after, 3))
    })
  assert list.length({ pages.0 }.lines) == 3
  assert list.length({ pages.1 }.lines) == 1
  assert { pages.1 }.next == None
}

/// The pop-up's companies are real ones from the graph, each with a UEI and
/// a reason, and never an amount.
pub fn a_description_finds_real_companies_test() {
  let #(graph_path, app_path, model) = world("look")
  let assert Ok(app) = db.open(app_path)
  let found =
    look.companies(app, model, graph_path, "janitorial cleaning of barracks")
  let _ = sqlight.close(app)
  assert found.loaded
  assert found.winners != []
  assert list.all(list.append(found.primes, found.winners), fn(c) {
    c.uei != "" && c.reasons != [] && !string.contains(string.inspect(c), "$")
  })
}
