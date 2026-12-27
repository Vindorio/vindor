//// The Stats screens: an overview of six procurement statistics problems,
//// one page per problem, the open-source candidates (`stats/open_source`),
//// the list of sources and the review queue.
////
//// Every problem page is the same renderer over a document the server
//// builds (`stats/doc`). A value the server could not state arrives as
//// `Deferred` and is shown as "Left out", never as a number.

import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import gleam/uri
import lustre/attribute.{class}
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import remote.{type Remote, Failed, Loaded, Loading, NotAsked}
import route.{type StatsRoute}
import rsvp
import site
import stats/open_source
import stats/sf_contracts
import ui/chart
import ui/kit
import ui_system/alert
import ui_system/breadcrumb
import ui_system/button
import ui_system/card
import ui_system/eyebrow
import ui_system/icon
import ui_system/layout/cluster
import ui_system/layout/stack
import ui_system/prose
import ui_system/role
import ui_system/table
import ui_system/tag
import vindor_core/api/open_candidates.{type Listing}
import vindor_core/api/sf_contracts as sf_contracts_api
import vindor_core/api/stats.{
  type Card, type Document, type Figure, type Index, type Review, type Source,
  type Unit, type Value,
} as doc

pub type Model {
  Model(
    screen: StatsRoute,
    index: Remote(Index),
    /// Problem pages by slug.
    pages: Dict(String, Remote(Document)),
    sources: Remote(List(Source)),
    review: Remote(List(Review)),
    /// The contracts the public could build in the open.
    open_source: Remote(Listing),
    /// What the open-source list is narrowed to.
    open_filters: open_source.Filters,
    /// San Francisco city software contracts.
    sf_contracts: Remote(sf_contracts_api.Listing),
    /// What the San Francisco list is narrowed to.
    sf_filters: sf_contracts.Filters,
    /// The review page shows one page's items, or all of them when "".
    filter: String,
    /// The group whose answer is on its way to the server, or "".
    saving: String,
    /// Why the last answer was not saved, or "".
    not_saved: String,
    /// Counts the answers saved, so that a page fetched before the latest
    /// answer is not shown over one fetched after it.
    answers: Int,
  )
}

pub type Msg {
  UserPickedFilter(String)
  /// "same", "different", or "none" to take an answer back.
  UserGaveVerdict(id: String, answer: String)
  ApiSavedVerdict(Result(Bool, rsvp.Error(String)))
  /// Something fetched again after the answer numbered `after`.
  ApiRefreshed(after: Int, what: Msg)
  ApiReturnedIndex(Result(Index, rsvp.Error(String)))
  ApiReturnedPage(String, Result(Document, rsvp.Error(String)))
  ApiReturnedSources(Result(List(Source), rsvp.Error(String)))
  ApiReturnedReview(Result(List(Review), rsvp.Error(String)))
  /// The reader picked an agency ("" for all) on the open-source list.
  UserPickedOpenAgency(String)
  /// The reader picked a signal code ("" for all) on the open-source list.
  UserPickedOpenSignal(String)
  /// The open-source list, for the filters it was asked with.
  ApiReturnedOpenSource(
    open_source.Filters,
    Result(Listing, rsvp.Error(String)),
  )
  /// The reader picked a department ("" for all) on the SF contracts list.
  UserPickedSfDepartment(String)
  /// The reader picked a signal code ("" for all) on the SF contracts list.
  UserPickedSfSignal(String)
  /// The SF contracts list, for the filters it was asked with.
  ApiReturnedSfContracts(
    sf_contracts.Filters,
    Result(sf_contracts_api.Listing, rsvp.Error(String)),
  )
}

pub fn init() -> Model {
  Model(
    screen: route.Overview,
    index: NotAsked,
    pages: dict.new(),
    sources: NotAsked,
    review: NotAsked,
    open_source: NotAsked,
    open_filters: open_source.no_filters,
    sf_contracts: NotAsked,
    sf_filters: sf_contracts.no_filters,
    filter: "",
    saving: "",
    not_saved: "",
    answers: 0,
  )
}

/// Whether to fetch: yes unless it is here or already on its way.
fn wanted(state: Remote(a)) -> Bool {
  case state {
    NotAsked | Failed(_) -> True
    Loading | Loaded(_) -> False
  }
}

/// Called whenever the URL names a Stats screen: fetch what it shows.
pub fn enter(model: Model, screen: StatsRoute) -> #(Model, Effect(Msg)) {
  let model = Model(..model, screen:)
  // The index feeds the overview and the counts in the section menu.
  let #(model, load_index) = case wanted(model.index) {
    True -> #(
      Model(..model, index: Loading),
      rsvp.get(
        "/api/stats/index",
        rsvp.expect_json(doc.index_decoder(), ApiReturnedIndex),
      ),
    )
    False -> #(model, effect.none())
  }
  let #(model, load_screen) = case screen {
    route.Problem(problem) -> {
      let slug = route.slug(problem)
      case wanted(page_state(model, slug)) {
        True -> #(
          Model(..model, pages: dict.insert(model.pages, slug, Loading)),
          rsvp.get(
            "/api/stats/problem/" <> slug,
            rsvp.expect_json(doc.document_decoder(), ApiReturnedPage(slug, _)),
          ),
        )
        False -> #(model, effect.none())
      }
    }
    route.Sources ->
      case wanted(model.sources) {
        True -> #(
          Model(..model, sources: Loading),
          rsvp.get(
            "/api/stats/sources",
            rsvp.expect_json(doc.sources_decoder(), ApiReturnedSources),
          ),
        )
        False -> #(model, effect.none())
      }
    route.OpenSource ->
      case wanted(model.open_source) {
        True -> #(
          Model(..model, open_source: Loading),
          fetch_open_source(model.open_filters),
        )
        False -> #(model, effect.none())
      }
    route.SfContracts ->
      case wanted(model.sf_contracts) {
        True -> #(
          Model(..model, sf_contracts: Loading),
          fetch_sf_contracts(model.sf_filters),
        )
        False -> #(model, effect.none())
      }
    route.Review ->
      case wanted(model.review) {
        True -> #(
          Model(..model, review: Loading),
          rsvp.get(
            "/api/stats/review",
            rsvp.expect_json(doc.review_decoder(), ApiReturnedReview),
          ),
        )
        False -> #(model, effect.none())
      }
    route.Letting(ccsj:, date:) -> {
      let key = letting_key(ccsj, date)
      case wanted(page_state(model, key)) {
        True -> #(
          Model(..model, pages: dict.insert(model.pages, key, Loading)),
          rsvp.get(
            "/api/stats/letting?ccsj="
              <> uri.percent_encode(ccsj)
              <> "&let="
              <> uri.percent_encode(date),
            rsvp.expect_json(doc.document_decoder(), ApiReturnedPage(key, _)),
          ),
        )
        False -> #(model, effect.none())
      }
    }
    route.ReviewItem(id:) -> {
      let key = review_key(id)
      case wanted(page_state(model, key)) {
        True -> #(
          Model(..model, pages: dict.insert(model.pages, key, Loading)),
          rsvp.get(
            "/api/stats/review/" <> uri.percent_encode(id),
            rsvp.expect_json(doc.document_decoder(), ApiReturnedPage(key, _)),
          ),
        )
        False -> #(model, effect.none())
      }
    }
    route.Overview -> #(model, effect.none())
  }
  #(model, effect.batch([load_index, load_screen]))
}

/// Where a letting's document is kept among the pages.
fn letting_key(ccsj: String, date: String) -> String {
  "letting/" <> ccsj <> "/" <> date
}

/// Where a review item's document is kept among the pages.
fn review_key(id: String) -> String {
  "review/" <> id
}

fn page_state(model: Model, slug: String) -> Remote(Document) {
  case dict.get(model.pages, slug) {
    Ok(state) -> state
    Error(Nil) -> NotAsked
  }
}

/// Ask for the open-source list under `filters`.
fn fetch_open_source(filters: open_source.Filters) -> Effect(Msg) {
  rsvp.get(
    open_source.path(filters),
    rsvp.expect_json(open_candidates.listing_decoder(), ApiReturnedOpenSource(
      filters,
      _,
    )),
  )
}

/// Ask for the San Francisco city contracts under `filters`.
fn fetch_sf_contracts(filters: sf_contracts.Filters) -> Effect(Msg) {
  rsvp.get(
    sf_contracts.path(filters),
    rsvp.expect_json(sf_contracts_api.listing_decoder(), ApiReturnedSfContracts(
      filters,
      _,
    )),
  )
}

fn settle(result: Result(a, rsvp.Error(String))) -> Remote(a) {
  case result {
    Ok(value) -> Loaded(value)
    Error(e) -> Failed(remote.describe(e))
  }
}

pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    UserPickedFilter(filter) -> #(Model(..model, filter:), effect.none())
    ApiReturnedIndex(result) -> #(
      Model(..model, index: settle(result)),
      effect.none(),
    )
    ApiReturnedPage(slug, result) -> #(
      Model(
        ..model,
        pages: dict.insert(model.pages, slug, settle(result)),
        saving: "",
      ),
      effect.none(),
    )
    ApiReturnedSources(result) -> #(
      Model(..model, sources: settle(result)),
      effect.none(),
    )
    ApiReturnedReview(result) -> #(
      Model(..model, review: settle(result)),
      effect.none(),
    )
    // A new filter fetches again; the list on screen stays until the
    // answer comes, and an answer for filters since changed is dropped.
    UserPickedOpenAgency(agency) -> {
      let filters = open_source.Filters(..model.open_filters, agency:)
      #(Model(..model, open_filters: filters), fetch_open_source(filters))
    }
    UserPickedOpenSignal(signal) -> {
      let filters = open_source.Filters(..model.open_filters, signal:)
      #(Model(..model, open_filters: filters), fetch_open_source(filters))
    }
    ApiReturnedOpenSource(filters, result) ->
      case filters == model.open_filters {
        True -> #(Model(..model, open_source: settle(result)), effect.none())
        False -> #(model, effect.none())
      }
    UserPickedSfDepartment(department) -> {
      let filters = sf_contracts.Filters(..model.sf_filters, department:)
      #(Model(..model, sf_filters: filters), fetch_sf_contracts(filters))
    }
    UserPickedSfSignal(signal) -> {
      let filters = sf_contracts.Filters(..model.sf_filters, signal:)
      #(Model(..model, sf_filters: filters), fetch_sf_contracts(filters))
    }
    ApiReturnedSfContracts(filters, result) ->
      case filters == model.sf_filters {
        True -> #(Model(..model, sf_contracts: settle(result)), effect.none())
        False -> #(model, effect.none())
      }
    UserGaveVerdict(id:, answer:) -> #(
      Model(..model, saving: id, not_saved: ""),
      rsvp.post(
        "/api/stats/verdict/" <> uri.percent_encode(id) <> "/" <> answer,
        json.object([]),
        rsvp.expect_json(decode.at(["saved"], decode.bool), ApiSavedVerdict),
      ),
    )
    // The answer changes the numbers on the page, the counts in the menu
    // and the review list: fetch all three again. What is on screen stays
    // until the new page arrives.
    ApiSavedVerdict(Ok(_)) -> {
      let answers = model.answers + 1
      #(
        Model(..model, answers:),
        effect.batch([
          rsvp.get(
            "/api/stats/problem/" <> names_page,
            rsvp.expect_json(doc.document_decoder(), ApiReturnedPage(
              names_page,
              _,
            )),
          ),
          rsvp.get(
            "/api/stats/index",
            rsvp.expect_json(doc.index_decoder(), ApiReturnedIndex),
          ),
          rsvp.get(
            "/api/stats/review",
            rsvp.expect_json(doc.review_decoder(), ApiReturnedReview),
          ),
        ])
          |> effect.map(ApiRefreshed(answers, _)),
      )
    }
    // Only what was fetched after the latest answer is shown.
    ApiRefreshed(after:, what:) ->
      case after == model.answers {
        True -> update(model, what)
        False -> #(model, effect.none())
      }
    ApiSavedVerdict(Error(e)) -> #(
      Model(
        ..model,
        saving: "",
        not_saved: "The answer was not saved: " <> remote.describe(e),
      ),
      effect.none(),
    )
  }
}

/// The page the groups of matching names are on.
const names_page = "supply-chain"

// --- numbers as text --------------------------------------------------------

fn value_text(value: Value) -> String {
  case value {
    doc.Count(n) -> kit.thousands(n)
    doc.Share(x) -> kit.pct1(x)
    doc.Ratio(x) -> kit.two(x)
    doc.Dollars(x) -> kit.dollars(x)
    doc.Words(text) -> text
    doc.Deferred(_) -> "Left out"
  }
}

/// How a figure's values read in a tooltip or a table.
fn in_full(unit: Unit) -> fn(Float) -> String {
  case unit {
    doc.Counts -> fn(x) { kit.thousands(float.round(x)) }
    doc.Shares -> kit.pct1
    doc.Ratios -> kit.two
    doc.DollarAmounts -> kit.dollars
  }
}

/// Dollars to the dollar, for a table: "$1,118,074", "-$52,300".
fn whole_dollars(x: Float) -> String {
  let n = float.round(x)
  case n < 0 {
    True -> "-$" <> kit.thousands(-n)
    False -> "$" <> kit.thousands(n)
  }
}

/// How a figure's values read in its table of values: dollars in full.
fn table_number(unit: Unit) -> fn(Float) -> String {
  case unit {
    doc.DollarAmounts -> whole_dollars
    _ -> in_full(unit)
  }
}

/// How they read on an axis: shorter.
fn on_axis(unit: Unit) -> fn(Float) -> String {
  case unit {
    doc.Counts -> fn(x) { kit.compact(float.round(x)) }
    doc.Shares -> kit.pct
    doc.Ratios -> kit.two
    doc.DollarAmounts -> kit.dollars
  }
}

/// "2026-12-05T10:33:50.41Z" -> "2026-12-05 10:33 UTC".
fn when(iso: String) -> String {
  case string.length(iso) >= 16 {
    True ->
      string.slice(iso, 0, 10) <> " " <> string.slice(iso, 11, 5) <> " UTC"
    False -> iso
  }
}

// --- view -------------------------------------------------------------------

pub fn view(model: Model) -> Element(Msg) {
  stack.of(html.div, [class("stats"), stack.relaxed()], [
    case model.screen {
      route.Overview -> overview(model)
      route.Problem(problem) ->
        stack.stack([stack.relaxed()], [
          switcher(titles(model), route.slug(problem)),
          remote_view(page_state(model, route.slug(problem)), problem_page(
            _,
            "Stats · " <> problem_number(model, route.slug(problem)),
            [stats_crumb],
            model,
          )),
          neighbours(titles(model), route.slug(problem)),
        ])
      route.OpenSource ->
        open_source.view(
          model.open_source,
          model.open_filters,
          on_agency: UserPickedOpenAgency,
          on_signal: UserPickedOpenSignal,
        )
      route.SfContracts ->
        sf_contracts.view(
          model.sf_contracts,
          model.sf_filters,
          on_department: UserPickedSfDepartment,
          on_signal: UserPickedSfSignal,
        )
      route.Sources -> remote_view(model.sources, sources_page)
      route.Review ->
        remote_view(model.review, review_page(_, model.filter, titles(model)))
      route.ReviewItem(id:) ->
        remote_view(page_state(model, review_key(id)), problem_page(
          _,
          "Stats · Review",
          [
            stats_crumb,
            #("Review", "/stats/review"),
          ],
          model,
        ))
      route.Letting(ccsj:, date:) ->
        stack.stack([stack.relaxed()], [
          switcher(titles(model), ""),
          remote_view(page_state(model, letting_key(ccsj, date)), problem_page(
            _,
            "Stats · Letting",
            [stats_crumb],
            model,
          )),
        ])
    },
  ])
}

/// "01", "02", …: a page's place among the six.
fn ordinal(index: Int) -> String {
  string.pad_start(int.to_string(index + 1), 2, "0")
}

/// "01" to "06" for a page among the six, "" when it is not one of them.
fn problem_number(model: Model, slug: String) -> String {
  list.index_map(titles(model), fn(page, i) { #(page.0, ordinal(i)) })
  |> list.key_find(slug)
  |> result.unwrap("")
}

/// `aria-current` for a link: "page" on the page itself, nothing elsewhere.
fn current_if(on: Bool) -> attribute.Attribute(msg) {
  case on {
    True -> attribute.attribute("aria-current", "page")
    False -> attribute.none()
  }
}

/// The six pages as one segmented row of links (ui_system's toggle group
/// look), so one is always a click from another. They are routes, so they
/// stay links.
fn switcher(titles: List(#(String, String)), current: String) -> Element(Msg) {
  case titles {
    [] -> element.none()
    _ ->
      html.nav(
        [
          class("stats-switcher"),
          attribute.attribute("aria-label", "The six pages"),
        ],
        [
          html.div(
            [class("ui-toggle-group-root")],
            list.index_map(titles, fn(page, i) {
              html.a(
                [
                  class("ui-toggle-group-item"),
                  attribute.href("/stats/" <> page.0),
                  current_if(page.0 == current),
                ],
                [
                  html.span([class("switcher-no")], [html.text(ordinal(i))]),
                  html.text(page.1),
                ],
              )
            }),
          ),
        ],
      )
  }
}

/// The page before and the page after, at the foot of a page.
fn neighbours(
  titles: List(#(String, String)),
  current: String,
) -> Element(Msg) {
  let numbered = list.index_map(titles, fn(page, i) { #(i, page) })
  let step = fn(by: Int, label: String, side: String) {
    let found = {
      use here <- result.try(list.find(numbered, fn(p) { p.1.0 == current }))
      list.find(numbered, fn(p) { p.0 == here.0 + by })
    }
    case found {
      Ok(#(i, page)) ->
        card.card([card.interactive(), class("neighbour " <> side)], [
          card.header([], [
            card.eyebrow([], [html.text(label <> " · " <> ordinal(i))]),
            card.title_link([attribute.href("/stats/" <> page.0)], [
              html.text(page.1),
            ]),
          ]),
        ])
      Error(Nil) -> html.span([], [])
    }
  }
  case titles {
    [] -> element.none()
    _ ->
      html.nav(
        [
          class("neighbours"),
          attribute.attribute("aria-label", "Previous and next page"),
        ],
        [step(-1, "Previous", "prev"), step(1, "Next", "next")],
      )
  }
}

const stats_crumb = #("Stats", "/stats")

/// The six pages' titles by slug, once the index is here.
fn titles(model: Model) -> List(#(String, String)) {
  case model.index {
    Loaded(index) -> list.map(index.problems, fn(c) { #(c.slug, c.title) })
    // Until the server answers, the six pages under the names kept here, so
    // the switcher is in place from the first frame.
    _ -> list.map(route.problems, fn(p) { #(route.slug(p), route.title(p)) })
  }
}

fn remote_view(state: Remote(a), show: fn(a) -> Element(Msg)) -> Element(Msg) {
  case state {
    Loaded(value) -> show(value)
    Failed(message) ->
      alert.alert([role.danger()], [
        alert.indicator(icon.exclamation_triangle([])),
        alert.content([], [html.text(message)]),
      ])
    NotAsked | Loading -> html.p([class("muted")], [html.text("Loading…")])
  }
}

/// A card title that is a link, as an `<h2>`: ui_system's `title_link` is an
/// `<h3>`, and these cards sit right under the page's `<h1>`.
fn title_link(href: String, text: String) -> Element(Msg) {
  html.h2([class("ui-card-title")], [
    html.a([class("ui-card-title-link"), attribute.href(href)], [
      html.text(text),
      html.span(
        [class("ui-card-arrow"), attribute.attribute("aria-hidden", "true")],
        [html.text("→")],
      ),
    ]),
  ])
}

/// The top of a page in the playground look (kit.page_head): the trail and
/// the badge, the eyebrow, the title and the question.
fn page_head(
  crumbs: List(#(String, String)),
  current: String,
  badge: Element(Msg),
  eyebrow: String,
  title: String,
  lede: String,
) -> Element(Msg) {
  kit.page_head(eyebrow, title, lede, case crumbs {
    [] -> []
    _ -> [
      cluster.cluster([class("page-head-top"), cluster.tight()], [
        breadcrumb.breadcrumb(
          [],
          list.append(
            list.map(crumbs, fn(crumb) {
              breadcrumb.link([attribute.href(crumb.1)], [
                html.text(crumb.0),
              ])
            }),
            [breadcrumb.current([], [html.text(current)])],
          ),
        ),
        badge,
      ]),
    ]
  })
}

// Overview

fn overview(model: Model) -> Element(Msg) {
  stack.stack([stack.relaxed()], [
    kit.page_head(
      "Stats",
      "Six questions public data can answer",
      "Each page shows the numbers, how they are computed and where the data comes from. Anything that cannot be stated precisely is left out, with the reasons.",
      [],
    ),
    remote_view(model.index, fn(index) {
      stack.stack([], [
        html.div(
          [class("problem-grid")],
          list.index_map(index.problems, problem_card),
        ),
        case index.fetched {
          [] -> element.none()
          fetched ->
            kit.panel("Fetched", [
              cluster.of(
                html.dl,
                [class("fetched"), cluster.space("4px 28px")],
                list.map(fetched, fn(pull) {
                  html.div([], [
                    html.dt([class("ui-eyebrow")], [html.text(pull.0)]),
                    html.dd([], [
                      html.text(case pull.1 {
                        "" -> "not fetched yet"
                        at -> "fetched " <> when(at)
                      }),
                    ]),
                  ])
                }),
              ),
            ])
        },
        html.div([class("problem-grid aside")], [
          card.card([card.interactive(), card.soft()], [
            card.header([], [
              card.eyebrow([], [html.text("Build in the open")]),
              title_link(
                "/stats/open-source",
                "Contracts the public could build",
              ),
            ]),
            card.content([], [
              html.text(
                "Live federal software contracts, ranked by how much of an opening they leave for an open-source replacement.",
              ),
            ]),
          ]),
          card.card([card.interactive(), card.soft()], [
            card.header([], [
              card.eyebrow([], [html.text("Open alternatives")]),
              title_link("/alternatives", "Failed software, open replacements"),
            ]),
            card.content([], [
              html.text(
                "Government software that failed, and the open-source projects that could replace it.",
              ),
            ]),
          ]),
          card.card([card.interactive(), card.soft()], [
            card.header([], [
              card.eyebrow([], [html.text("Sources")]),
              title_link(
                "/stats/sources",
                int.to_string(index.sources) <> " sources checked",
              ),
            ]),
            card.content([], [
              html.text(
                int.to_string(index.live_sources)
                <> " feed live numbers. The rest are described, with what was confirmed and what was wrong. Checked "
                <> index.checked_on
                <> ".",
              ),
            ]),
          ]),
          card.card([card.interactive(), card.soft()], [
            card.header([], [
              card.eyebrow([], [html.text("Review")]),
              title_link("/stats/review", case index.review.yours {
                0 -> "Nothing waits for you"
                1 -> "1 answer waits for you"
                n -> int.to_string(n) <> " answers wait for you"
              }),
            ]),
            card.content([], [
              html.text(
                "Everything that could not simply be stated, and how it ended up: "
                <> int.to_string(index.review.in_app)
                <> " in the app, "
                <> int.to_string(index.review.handled)
                <> " handled by a rule, "
                <> int.to_string(index.review.left_out)
                <> " left out with the reasons.",
              ),
            ]),
          ]),
          card.card([card.interactive(), card.soft()], [
            card.header([], [
              card.eyebrow([], [html.text("San Francisco")]),
              title_link("/stats/sf-contracts", "Local software contracts"),
            ]),
            card.content([], [
              html.text(
                "San Francisco city supplier contracts, filtered to software work, with signals for sole-source awards, rebids coming up, and suppliers holding contracts at several departments.",
              ),
            ]),
          ]),
        ]),
      ])
    }),
  ])
}

fn state_badge(state: String) -> Element(Msg) {
  case state {
    "live" -> kit.badge("info", "●", "Live data")
    "no-data" -> kit.badge("warn", "↓", "Data not fetched")
    _ -> kit.badge("quiet", "", "Sources only")
  }
}

fn problem_card(problem: Card, index: Int) -> Element(Msg) {
  card.card([card.interactive(), class("problem-card")], [
    card.header([], [
      html.div([class("card-top")], [
        card.eyebrow([], [html.text("0" <> int.to_string(index + 1))]),
        state_badge(problem.state),
      ]),
      title_link("/stats/" <> problem.slug, problem.title),
    ]),
    card.content([], [html.text(problem.question)]),
    case problem.headline {
      Some(tile) ->
        card.footer([class("card-figure")], [
          html.span([class("card-number")], [html.text(value_text(tile.value))]),
          html.span([class("card-caption")], [html.text(tile.label)]),
        ])
      None -> element.none()
    },
  ])
}

// A problem page

fn problem_page(
  page: Document,
  eyebrow: String,
  crumbs: List(#(String, String)),
  model: Model,
) -> Element(Msg) {
  stack.of(html.article, [stack.relaxed()], [
    page_head(
      crumbs,
      page.title,
      state_badge(page.state),
      eyebrow,
      page.title,
      page.question,
    ),
    case page.state {
      "no-data" ->
        callout("The data for this page has not been fetched yet.", page.how)
      "planned" ->
        callout(
          "Live numbers for this page are not built yet.",
          "The sources it will use, and what is deferred, are below.",
        )
      _ -> element.none()
    },
    case page.tiles {
      [] -> element.none()
      tiles ->
        stack.of(html.section, [class("kpis"), stack.tight()], [
          html.div([class("tiles")], list.map(tiles, tile_view)),
          case page.basis {
            Some(basis) -> basis_view(basis, page.sources)
            None -> element.none()
          },
        ])
    },
    case page.figures {
      [] -> element.none()
      figures ->
        html.div(
          [class("figures")],
          list.map(alone(figures, False), fn(f) { figure_view(f.0, f.1) }),
        )
    },
    case page.tables {
      [] -> element.none()
      tables -> stack.stack([], list.map(tables, table_view))
    },
    stack.stack([], list.map(page.readings, reading_view)),
    case page.matches {
      [] -> element.none()
      matches -> {
        let waiting = list.count(matches, fn(m) { m.verdict == "" })
        section("Names that match: your answer", [
          html.p([class("section-lede")], [
            html.text(
              case waiting {
                0 -> "You have answered every group."
                1 -> "1 group waits for your answer."
                n -> int.to_string(n) <> " groups wait for your answer."
              }
              <> " Each is one name filed under several identifiers, with what USAspending has on record for each. Same company joins them in every number on this page; your answer is kept on this computer and can be undone.",
            ),
          ]),
          case model.not_saved {
            "" -> element.none()
            message ->
              alert.alert([role.danger()], [
                alert.indicator(icon.exclamation_triangle([])),
                alert.content([], [html.text(message)]),
              ])
          },
          html.ul(
            [class("matches")],
            list.map(matches, match_card(_, model.saving)),
          ),
        ])
      }
    },
    case page.definitions {
      [] -> element.none()
      definitions ->
        section("How this is computed", [
          html.dl([class("defs")], list.flat_map(definitions, definition_view)),
        ])
    },
    case page.references {
      [] -> element.none()
      references ->
        section("References", [
          html.dl(
            [class("defs")],
            list.flat_map(references, fn(r) {
              [
                html.dt([], [html.text(r.used_for)]),
                html.dd([], [
                  prose.prose([prose.full()], [
                    html.p([], [html.text(r.citation)]),
                    html.p([class("muted")], [
                      html.text(r.read <> " "),
                      html.a(
                        [
                          attribute.href(r.url),
                          attribute.target("_blank"),
                          attribute.rel("noopener"),
                        ],
                        [html.text("Open what was read")],
                      ),
                    ]),
                  ]),
                ]),
              ]
            }),
          ),
        ])
    },
    case page.deferred {
      [] -> element.none()
      entries ->
        section("What to know about these numbers", [
          html.ul(
            [class("entries")],
            list.map(by_outcome(entries), entry_card(_, [])),
          ),
          html.p([class("small")], [
            html.a([attribute.href("/stats/review")], [
              html.text("Everything that is left out, across all pages"),
            ]),
          ]),
        ])
    },
    case page.sources {
      [] -> element.none()
      sources ->
        section("Where the data can come from", [
          html.div([class("sources")], list.map(sources, source_card)),
        ])
    },
  ])
}

/// One group of matching names: the records side by side, what they share,
/// and the answer.
fn match_card(match: doc.Match, saving: String) -> Element(Msg) {
  let busy = saving == match.id
  let answer = fn(word: String, to: String, primary: Bool) {
    button.button(
      [
        case primary {
          True -> button.solid()
          False -> button.outline()
        },
        button.small(),
        attribute.disabled(busy),
        event.on_click(UserGaveVerdict(id: match.id, answer: to)),
      ],
      [html.text(word)],
    )
  }
  let day = string.slice(match.decided_at, 0, 10)
  let line = fn(label: String, value: String) {
    case value {
      "" -> []
      _ -> [
        html.dt([], [html.text(label)]),
        html.dd([attribute.classes([#("caps", kit.shouts(value))])], [
          html.text(value),
        ]),
      ]
    }
  }
  card.of(html.li, [class("match")], [
    cluster.cluster([class("entry-head"), cluster.tight()], [
      case match.verdict {
        "same" -> kit.badge("good", "✓", "Same company")
        "different" -> kit.badge("quiet", "", "Different companies")
        _ -> kit.badge("warn", "?", "Yours to decide")
      },
      html.strong([class("caps")], [html.text(match.name)]),
      case match.verdict {
        "" -> element.none()
        "same" ->
          html.span([class("match-when")], [
            html.text("joined by you on " <> day),
          ])
        _ ->
          html.span([class("match-when")], [
            html.text("your answer on " <> day),
          ])
      },
    ]),
    html.div(
      [class("match-records")],
      list.map(match.records, fn(r) {
        card.card([card.soft(), class("match-record")], [
          html.div([class("match-uei")], [
            html.text(r.uei),
            case r.url {
              "" -> element.none()
              url ->
                html.a(
                  [
                    attribute.href(url),
                    attribute.target("_blank"),
                    attribute.rel("noopener"),
                  ],
                  [html.text("profile")],
                )
            },
          ]),
          html.dl(
            [class("match-facts")],
            list.flatten([
              line("On the reports", string.join(r.spellings, " · ")),
              line("Reports", kit.thousands(r.reports)),
              case r.registered {
                "" -> line("On record", "No profile on USAspending")
                name ->
                  list.flatten([
                    line("Registered as", name),
                    line("Parent", r.parent),
                    line("Address", r.address),
                  ])
              },
            ]),
          ),
        ])
      }),
    ),
    case match.shared {
      [] -> element.none()
      shared ->
        html.div([class("entry-why")], [
          eyebrow.eyebrow([], [html.text("What the records share")]),
          html.ul([], list.map(shared, fn(s) { html.li([], [html.text(s)]) })),
        ])
    },
    case match.suggestion {
      Some(doc.Suggestion(reading:, reasons:, model:)) ->
        html.div([class("match-guess")], [
          html.p([], [
            kit.badge("quiet", "", "Suggestion"),
            html.text(" " <> reading),
          ]),
          html.ul([], list.map(reasons, fn(r) { html.li([], [html.text(r)]) })),
          html.p([class("match-guess-note")], [
            html.text(
              case model {
                "" -> "From the records alone."
                model -> "The model is " <> model <> "."
              }
              <> " A guess, not a fact: it changes no number.",
            ),
          ]),
        ])
      None -> element.none()
    },
    // The read-only copy shows the answer but takes none.
    case site.readonly(), match.verdict {
      True, _ -> element.none()
      False, "" ->
        card.footer([class("match-actions")], [
          answer("Same company", "same", True),
          answer("Different companies", "different", False),
        ])
      False, _ ->
        card.footer([class("match-actions")], [answer("Undo", "none", False)])
    },
  ])
}

/// A model reading: its figures rest on labels a model gave, so the question
/// and its options are printed as asked, with how far the labels go and how
/// often a person agreed. No number on it is the model's.
fn reading_view(reading: doc.Reading) -> Element(Msg) {
  section(reading.title, [
    html.p([], [
      kit.badge("quiet", "", "Model reading"),
      html.text(
        " These figures use labels "
        <> reading.model
        <> " gave each item. Every dollar figure is computed from the bid tabs; the model only sorted the items.",
      ),
    ]),
    html.div([class("entry-why")], [
      eyebrow.eyebrow([], [html.text("The question, as asked")]),
      html.p([], [html.text(reading.question)]),
      html.dl(
        [class("defs")],
        list.flat_map(reading.options, fn(o) {
          [html.dt([], [html.text(o.0)]), html.dd([], [html.text(o.1)])]
        }),
      ),
    ]),
    html.div([class("entry-why")], [
      eyebrow.eyebrow([], [html.text("How far to trust it")]),
      html.ul(
        [],
        list.map(reading.checks, fn(c) { html.li([], [html.text(c)]) }),
      ),
    ]),
    case reading.figures {
      [] -> element.none()
      figures ->
        html.div(
          [class("figures")],
          list.map(alone(figures, False), fn(f) { figure_view(f.0, f.1) }),
        )
    },
  ])
}

/// A section of a page: a playground panel with its title as the eyebrow.
fn section(title: String, children: List(Element(Msg))) -> Element(Msg) {
  kit.panel(title, [stack.stack([class("block")], children)])
}

fn callout(title: String, text: String) -> Element(Msg) {
  alert.polite([role.warning(), alert.soft()], [
    alert.indicator(icon.exclamation_triangle([])),
    alert.title([], [html.text(title)]),
    alert.content([], [html.text(text)]),
  ])
}

fn tile_view(tile: doc.Tile) -> Element(Msg) {
  case tile.value {
    // ui_system's stat, with a badge where the number would be.
    doc.Deferred(reason) ->
      html.dl([class("ui-stat kit-tile stat-deferred")], [
        html.dt([class("ui-stat-label")], [html.text(tile.label)]),
        html.dd([class("ui-stat-value")], [kit.badge("quiet", "", "Left out")]),
        html.dd([class("ui-stat-foot")], [
          html.span([class("kit-tile-sub")], [html.text(reason)]),
        ]),
      ])
    value -> kit.tile(tile.label, value_text(value), tile.sub)
  }
}

/// Where the tiles' numbers come from: a quiet card of labelled lines.
fn basis_view(basis: doc.Basis, sources: List(Source)) -> Element(Msg) {
  let name = case list.find(sources, fn(s) { s.id == basis.source }) {
    Ok(source) -> source.name
    Error(Nil) -> basis.source
  }
  let dropped =
    list.filter(basis.excluded, fn(e) { e.count > 0 })
    |> list.map(fn(e) { kit.thousands(e.count) <> " " <> e.why })
  let line = fn(key: String, text: String) {
    html.div([class("basis-line")], [
      html.dt([class("ui-eyebrow")], [html.text(key)]),
      html.dd([], [html.text(text)]),
    ])
  }
  card.of(html.dl, [card.soft(), class("basis")], [
    line("Built on", name <> ": " <> basis.rows <> "."),
    line(
      "Fetched",
      when(basis.fetched_at)
        <> case basis.source_modified {
        "" -> ""
        changed -> ". The source last changed " <> changed <> "."
      },
    ),
    case dropped {
      [] -> element.none()
      _ -> line("Left out", string.join(dropped, "; ") <> ".")
    },
  ])
}

fn is_wide(figure: Figure) -> Bool {
  case figure {
    doc.Steps(..) | doc.Links(..) -> True
    _ -> False
  }
}

/// Each figure with whether it sits alone on its row: a half-width figure
/// with no partner beside it. It then takes the whole row, its values
/// beside it. `right` says the next half-width figure goes on the right.
fn alone(figures: List(Figure), right: Bool) -> List(#(Figure, Bool)) {
  case figures {
    [] -> []
    [figure, ..rest] ->
      case is_wide(figure), right, rest {
        True, _, _ -> [#(figure, False), ..alone(rest, False)]
        False, True, _ -> [#(figure, False), ..alone(rest, False)]
        False, False, [next, ..] ->
          case is_wide(next) {
            True -> [#(figure, True), ..alone(rest, False)]
            False -> [#(figure, False), ..alone(rest, True)]
          }
        False, False, [] -> [#(figure, True)]
      }
  }
}

fn figure_view(figure: Figure, solo: Bool) -> Element(Msg) {
  let #(title, note, plot, columns, rows) = case figure {
    doc.Columns(
      title:,
      x_label:,
      y_label:,
      unit:,
      bars:,
      expected:,
      expected_label:,
      note:,
    ) -> #(
      title,
      note,
      chart.columns(
        bars:,
        expected:,
        x_label:,
        y_label:,
        tick: on_axis(unit),
        value: in_full(unit),
        describe: title,
      ),
      case expected {
        [] -> [x_label, y_label]
        _ -> [x_label, y_label, expected_label]
      },
      case list.length(expected) == list.length(bars) {
        True ->
          list.map(list.zip(bars, expected), fn(pair) {
            [pair.0.0, in_full(unit)(pair.0.1), in_full(unit)(pair.1)]
          })
        False -> list.map(bars, fn(b) { [b.0, in_full(unit)(b.1)] })
      },
    )
    doc.Ranges(title:, x_label:, y_label:, unit:, rows:, reference:, note:) -> #(
      title,
      note,
      chart.bands(
        rows: list.map(rows, fn(r) {
          chart.Band(
            label: r.label,
            low: r.low,
            mid: r.mid,
            high: r.high,
            detail: "n = " <> kit.thousands(r.n),
          )
        }),
        reference:,
        x_label:,
        y_label:,
        tick: on_axis(unit),
        value: in_full(unit),
        describe: title,
      ),
      [x_label, "25th percentile", "Median", "75th percentile", "Count"],
      list.map(rows, fn(r) {
        [
          r.label,
          in_full(unit)(r.low),
          in_full(unit)(r.mid),
          in_full(unit)(r.high),
          kit.thousands(r.n),
        ]
      }),
    )
    doc.Steps(title:, unit:, series:, note:) -> #(
      title,
      note,
      chart.steps(
        lines: list.map(series, fn(s) {
          chart.Line(
            label: s.label,
            href: s.href,
            detail: s.detail,
            points: list.map(s.points, fn(p) { chart.Step(at: p.0, value: p.1) }),
          )
        }),
        value: in_full(unit),
      ),
      ["Award", "Date", "Running total"],
      list.flat_map(series, fn(s) {
        list.map(s.points, fn(p) { [s.label, p.0, table_number(unit)(p.1)] })
      }),
    )
    doc.Links(title:, from_label:, to_label:, unit:, rows:, note:) -> #(
      title,
      note,
      chart.links(
        rows: list.map(rows, fn(l) {
          chart.Flow(from: l.from, to: l.to, value: l.value, detail: l.detail)
        }),
        from_label:,
        to_label:,
        value: in_full(unit),
        describe: title,
      ),
      [from_label <> " to " <> string.lowercase(to_label), "Value", ""],
      list.map(rows, fn(l) {
        [l.from <> " to " <> l.to, table_number(unit)(l.value), l.detail]
      }),
    )
    doc.Bars(title:, unit:, rows:, note:) -> #(
      title,
      note,
      chart.bars(rows:, value: in_full(unit)),
      ["", "Value"],
      list.map(rows, fn(r) { [r.0, in_full(unit)(r.1)] }),
    )
  }
  // Which columns of the table of values hold text, not numbers.
  let text_columns = case figure {
    doc.Steps(..) -> [0, 1]
    doc.Links(..) -> [0, 2]
    _ -> [0]
  }
  let numeric = fn(i: Int) { !list.contains(text_columns, i) }
  let numeric_if = fn(i: Int) {
    case numeric(i) {
      True -> table.numeric()
      False -> attribute.none()
    }
  }
  card.of(
    html.figure,
    [
      attribute.classes([
        #("figure", True),
        #("wide", is_wide(figure)),
        #("solo", solo),
      ]),
    ],
    [
      html.figcaption([class("ui-card-title figure-title")], [
        html.text(title),
      ]),
      case figure {
        doc.Columns(expected: [_, ..], expected_label:, y_label:, ..) ->
          cluster.cluster([class("legend"), cluster.space("6px 16px")], [
            html.span([class("key")], [
              html.span([class("swatch")], []),
              html.text(y_label),
            ]),
            html.span([class("key")], [
              html.span([class("swatch line")], []),
              html.text(expected_label),
            ]),
          ])
        _ -> element.none()
      },
      html.div([class("figure-plot")], [plot]),
      stack.stack([class("figure-side"), stack.tight()], [
        case note {
          "" -> element.none()
          text -> html.p([class("figure-note")], [html.text(text)])
        },
        // The same values as a table, for reading without hovering. A figure
        // alone on its row has the room to show them at once.
        html.details([class("values"), attribute.open(solo)], [
          html.summary([], [html.text("Show the values")]),
          table.scroll(
            [class("values-scroll"), attribute.attribute("aria-label", title)],
            [
              table.table([table.compact(), table.sticky_header()], [
                table.head([], [
                  table.row(
                    [],
                    list.index_map(columns, fn(c, i) {
                      table.header([numeric_if(i)], [html.text(c)])
                    }),
                  ),
                ]),
                table.body(
                  [],
                  list.map(rows, fn(row) {
                    table.row(
                      [],
                      list.index_map(row, fn(cell, i) {
                        table.cell(
                          [
                            numeric_if(i),
                            attribute.classes([
                              #("caps", !numeric(i) && kit.shouts(cell)),
                            ]),
                          ],
                          [html.text(cell)],
                        )
                      }),
                    )
                  }),
                ),
              ]),
            ],
          ),
        ]),
      ]),
    ],
  )
}

fn table_view(data: doc.Table) -> Element(Msg) {
  card.of(html.section, [class("data-table")], [
    card.header([], [card.eyebrow([], [html.text(data.title)])]),
    table.scroll(
      [class("table-scroll"), attribute.attribute("aria-label", data.title)],
      [
        table.table([table.compact(), table.sticky_header()], [
          table.head([], [
            table.row(
              [],
              list.map(data.columns, fn(c) {
                table.header(
                  [
                    case c.numeric {
                      True -> table.numeric()
                      False -> attribute.none()
                    },
                  ],
                  [html.text(c.label)],
                )
              }),
            ),
          ]),
          table.body(
            [],
            list.map(data.rows, fn(row) {
              table.row(
                [],
                list.map(list.zip(row, data.columns), fn(pair) {
                  let #(cell, column) = pair
                  let text =
                    html.text(case cell.value {
                      doc.Dollars(x) -> whole_dollars(x)
                      value -> value_text(value)
                    })
                  table.cell(
                    [
                      case column.numeric {
                        True -> table.numeric()
                        False -> attribute.none()
                      },
                      attribute.classes([#("caps", shouts(cell.value))]),
                    ],
                    [
                      case cell.href {
                        "" -> text
                        "http" <> _ as href ->
                          html.a(
                            [
                              attribute.href(href),
                              attribute.target("_blank"),
                              attribute.rel("noopener"),
                            ],
                            [text],
                          )
                        href -> html.a([attribute.href(href)], [text])
                      },
                    ],
                  )
                }),
              )
            }),
          ),
        ]),
      ],
    ),
    case data.note {
      "" -> element.none()
      note -> html.p([class("figure-note")], [html.text(note)])
    },
  ])
}

/// Whether a cell is a name the source prints in capitals.
fn shouts(value: Value) -> Bool {
  case value {
    doc.Words(text) -> kit.shouts(text)
    _ -> False
  }
}

fn definition_view(d: doc.Definition) -> List(Element(Msg)) {
  [
    html.dt([], [html.text(d.term)]),
    html.dd([], [
      stack.stack([stack.tight()], [
        prose.prose([prose.full()], [
          html.p([], [html.text(d.formula)]),
          case d.note {
            "" -> element.none()
            note -> html.p([class("muted")], [html.text(note)])
          },
        ]),
        case d.columns {
          [] -> element.none()
          columns ->
            cluster.cluster(
              [class("columns"), cluster.space("6px")],
              list.map(columns, fn(c) { tag.tag([], [html.text(c)]) }),
            )
        },
      ]),
    ]),
  ]
}

// Sources

fn verdict_badge(source: Source) -> Element(Msg) {
  case source.verdict {
    "confirmed" -> kit.badge("good", "✓", "Confirmed")
    "corrected" -> kit.badge("warn", "!", "Corrected")
    "partly" -> kit.badge("warn", "~", "Partly right")
    "self-described" -> kit.badge("warn", "~", "Self-described")
    _ -> kit.badge("bad", "?", "Not verified")
  }
}

fn access_badge(source: Source) -> Element(Msg) {
  case source.access {
    "open" -> kit.badge("quiet", "", "Open")
    "key" -> kit.badge("quiet", "", "Needs a key")
    "paid" -> kit.badge("quiet", "", "Paid")
    _ -> kit.badge("quiet", "", "Not public")
  }
}

fn read_here(url: String) -> Element(Msg) {
  html.a(
    [
      class("read-at"),
      attribute.href(url),
      attribute.target("_blank"),
      attribute.rel("noopener"),
    ],
    [html.text("read here")],
  )
}

fn source_card(source: Source) -> Element(Msg) {
  card.of(html.article, [class("source")], [
    card.header([], [
      html.div([class("source-top")], [
        card.title([], [html.text(source.name)]),
        cluster.cluster([cluster.space("6px")], [
          case source.live {
            True -> kit.badge("info", "●", "Live here")
            False -> element.none()
          },
          verdict_badge(source),
          access_badge(source),
        ]),
      ]),
      html.p([class("source-meta")], [
        html.text(source.publisher <> " · " <> source.format),
      ]),
    ]),
    html.p([class("source-summary")], [html.text(source.summary)]),
    case source.verdict_note {
      "" -> element.none()
      note ->
        alert.polite([role.warning(), alert.soft(), class("verdict-note")], [
          alert.content([], [html.text(note)]),
        ])
    },
    html.p([class("small muted")], [html.text(source.access_note)]),
    case source.facts {
      [] -> element.none()
      facts ->
        html.dl(
          [class("facts")],
          list.flat_map(facts, fn(fact) {
            case fact {
              doc.Checked(label:, value:, source_url:) -> [
                html.dt([], [html.text(label)]),
                html.dd([], [html.text(value <> " "), read_here(source_url)]),
              ]
              doc.Seen(label:, value:, source_url:, observed:) -> [
                html.dt([], [html.text(label)]),
                html.dd([], [
                  html.text(value <> " "),
                  read_here(source_url),
                  html.div([class("observed")], [
                    kit.badge("info", "●", "Observed"),
                    html.text(" " <> observed),
                  ]),
                ]),
              ]
              doc.Unchecked(label:, reason:) -> [
                html.dt([], [html.text(label)]),
                html.dd([class("unchecked")], [
                  kit.badge("quiet", "", "Left out"),
                  html.text(" " <> reason),
                ]),
              ]
            }
          }),
        )
    },
    card.footer([class("small")], [
      html.a(
        [
          attribute.href(source.url),
          attribute.target("_blank"),
          attribute.rel("noopener"),
        ],
        [html.text("Open the source")],
      ),
      html.span([class("muted")], [
        html.text(" · checked " <> source.checked_on),
      ]),
    ]),
  ])
}

fn sources_page(sources: List(Source)) -> Element(Msg) {
  let live = list.filter(sources, fn(s) { s.live })
  let rest = list.filter(sources, fn(s) { !s.live })
  let wrong =
    list.count(sources, fn(s) {
      s.verdict == "corrected" || s.verdict == "partly"
    })
  stack.stack([stack.relaxed()], [
    page_head(
      [],
      "",
      element.none(),
      "Stats",
      "Sources",
      int.to_string(list.length(sources))
        <> " sources, each checked against its own documentation or a live response. "
        <> int.to_string(wrong)
        <> " were described wrongly or only partly right in the list this started from.",
    ),
    section("Feeding live numbers", [
      html.div([class("sources")], list.map(live, source_card)),
    ]),
    section("Described, not pulled", [
      html.div([class("sources")], list.map(rest, source_card)),
    ]),
  ])
}

// Review

// The review page and its cards

/// The four outcomes in the order they are shown, each with its badge tone,
/// its name and what it means.
const outcomes = [
  #(
    "yours",
    "warn",
    "Yours to decide",
    "The evidence is on the page. The verdict is yours.",
  ),
  #(
    "left-out",
    "quiet",
    "Left out",
    "Not shown as a number anywhere. Each says why, and what would change that.",
  ),
  #(
    "handled",
    "info",
    "Handled by a rule",
    "Found in the data. A stated rule decides what the pages do with it.",
  ),
  #(
    "in-app",
    "good",
    "In the app",
    "Once left out, now a number, figure or table.",
  ),
]

fn outcome_badge(outcome: String) -> Element(Msg) {
  case list.find(outcomes, fn(o) { o.0 == outcome }) {
    Ok(#(_, tone, name, _)) -> kit.badge(tone, "", name)
    Error(Nil) -> element.none()
  }
}

/// Items in the order of `outcomes`, keeping their own order within one.
fn by_outcome(items: List(Review)) -> List(Review) {
  list.flat_map(outcomes, fn(o) {
    list.filter(items, fn(r) { r.outcome == o.0 })
  })
}

/// One item, the same wherever it appears. `titles` names the page it
/// belongs to; pass [] on that page itself.
fn entry_card(item: Review, titles: List(#(String, String))) -> Element(Msg) {
  let page_link = case list.key_find(titles, item.problem) {
    Ok(title) -> [#("On the " <> title <> " page", "/stats/" <> item.problem)]
    Error(Nil) -> []
  }
  let detail = case item.detail {
    True -> [
      #(
        case item.count {
          0 -> "See the rows"
          n -> "See all " <> kit.thousands(n)
        },
        "/stats/review/" <> item.id,
      ),
    ]
    False -> []
  }
  card.of(html.li, [class("entry " <> item.outcome)], [
    cluster.cluster([class("entry-head"), cluster.tight()], [
      outcome_badge(item.outcome),
      html.strong([], [html.text(item.title)]),
      case item.count {
        0 -> element.none()
        n -> html.span([class("entry-count")], [html.text(kit.thousands(n))])
      },
    ]),
    case item.reason {
      "" -> element.none()
      text -> html.p([class("entry-reason")], [html.text(text)])
    },
    case item.reasons {
      [] -> element.none()
      reasons ->
        html.div([class("entry-why")], [
          eyebrow.eyebrow([], [
            html.text(case item.outcome {
              "in-app" -> "What is still left out"
              _ -> "Why it is left out"
            }),
          ]),
          html.ul([], list.map(reasons, fn(r) { html.li([], [html.text(r)]) })),
        ])
    },
    case item.needs {
      "" -> element.none()
      needs ->
        html.div([class("entry-why")], [
          eyebrow.eyebrow([], [html.text("What would change this")]),
          html.p([], [html.text(needs)]),
        ])
    },
    case list.flatten([detail, item.links, page_link]) {
      [] -> element.none()
      links ->
        card.footer(
          [class("entry-links")],
          list.map(links, fn(link) {
            html.a([attribute.href(link.1)], [html.text(link.0)])
          }),
        )
    },
  ])
}

fn review_page(
  items: List(Review),
  filter: String,
  titles: List(#(String, String)),
) -> Element(Msg) {
  // The filter chips: every page that has an item, then the sources.
  let pages =
    list.filter(titles, fn(t) { list.any(items, fn(r) { r.problem == t.0 }) })
    |> list.append(case list.any(items, fn(r) { r.kind == "source" }) {
      True -> [#("sources", "Sources")]
      False -> []
    })
  let belongs = fn(r: Review, page: String) {
    case page {
      "" -> True
      "sources" -> r.kind == "source"
      slug -> r.problem == slug
    }
  }
  let shown = list.filter(items, belongs(_, filter))
  // A segmented row of toggle buttons in ui_system's toggle group look.
  let chip = fn(page: String, label: String) {
    html.button(
      [
        class("ui-toggle-group-item"),
        attribute.type_("button"),
        attribute.attribute("aria-pressed", case filter == page {
          True -> "true"
          False -> "false"
        }),
        event.on_click(UserPickedFilter(page)),
      ],
      [
        html.text(
          label <> " · " <> int.to_string(list.count(items, belongs(_, page))),
        ),
      ],
    )
  }
  stack.stack([stack.relaxed()], [
    page_head(
      [stats_crumb],
      "Review",
      element.none(),
      "Stats",
      "Review",
      "Everything that could not simply be stated as a number, and how each one ended up.",
    ),
    html.section([class("kpis")], [
      html.div(
        [class("tiles")],
        list.map(outcomes, fn(o) {
          let mine = list.filter(items, fn(r) { r.outcome == o.0 })
          kit.tile(o.2, int.to_string(list.length(mine)), case o.0 {
            // What waits for a person is counted in answers, as in the menu.
            "yours" ->
              case list.fold(mine, 0, fn(n, r) { n + int.max(r.count, 1) }) {
                0 -> "Nothing waits for you."
                1 -> "1 answer to give. " <> o.3
                n -> int.to_string(n) <> " answers to give. " <> o.3
              }
            _ -> o.3
          })
        }),
      ),
    ]),
    html.div(
      [
        class("stats-filter"),
        attribute.role("group"),
        attribute.attribute("aria-label", "Show"),
      ],
      [
        html.div([class("ui-toggle-group-root")], [
          chip("", "All"),
          ..list.map(pages, fn(p) { chip(p.0, p.1) })
        ]),
      ],
    ),
    stack.stack(
      [stack.relaxed()],
      list.map(outcomes, fn(o) {
        case list.filter(shown, fn(r) { r.outcome == o.0 }) {
          [] -> element.none()
          found ->
            section(o.2 <> " · " <> int.to_string(list.length(found)), [
              html.p([class("section-lede")], [html.text(o.3)]),
              html.ul(
                [class("entries")],
                list.map(found, entry_card(_, titles)),
              ),
            ])
        }
      }),
    ),
  ])
}
