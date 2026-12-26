//// Open alternatives: government software that failed, who sold it when a
//// source names them, and open-source projects that could replace it.
////
//// - `/alternatives` lists every entry, filtered by one tag at a time.
//// - `/alternatives/<id>` is one entry: its record, the open alternatives,
////   the company's live contracts, how to join, and the sources.
////
//// The entries come from We Could've Built That's public feed (CC BY 4.0);
//// the server adds each company's live federal contracts. No amounts are
//// shown, only how many contracts there are and how many come up for rebid.
////
//// A signed-in member can follow an entry, or offer to team up to bid on
//// it: a public `io.vindor.alternatives.follow` record in their own atproto
//// repository, which the server writes for them. Above the list, a
//// signed-in member sees what is new on the entries they follow: a new event
//// in the record, or a contract coming up for rebid.

import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri
import lustre/attribute.{class}
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import remote.{type Remote, Failed, Loaded, Loading, NotAsked, describe}
import rsvp
import ui/kit
import ui_system/alert
import ui_system/breadcrumb
import ui_system/button
import ui_system/icon
import ui_system/layout/stack
import ui_system/role
import vindor_core/api/alternatives.{
  type Alternative, type Award, type Event, type Listing, type News,
  type NewsList, type Shown, type Source, NewEvent, RebidWindow, listing_decoder,
  news_list_decoder, shown_decoder,
}

/// Where to suggest an entry when the feed does not name its own site.
const default_site = "https://wecouldhavebuiltthat.github.io"

/// We Could've Built That's issue templates: one to suggest an entry, one to
/// correct one. Both open a GitHub issue that a person reviews.
const issues = "https://github.com/wecouldhavebuiltthat/wecouldhavebuiltthat.github.io/issues/new?template="

// --- model ------------------------------------------------------------------

pub type Model {
  Model(
    list: Remote(Listing),
    /// The tag the list is filtered by, if any.
    tag: Option(String),
    entry: Remote(Shown),
    /// A follow or team-up, or its withdrawal, is on its way to the server.
    busy: Bool,
    /// Why the last of those failed, in the server's words.
    error: String,
    /// What is new on the entries the member follows, newest first. Empty
    /// when signed out or when it could not be loaded.
    news: List(News),
  )
}

pub fn init() -> Model {
  Model(
    list: NotAsked,
    tag: None,
    entry: NotAsked,
    busy: False,
    error: "",
    news: [],
  )
}

/// Who is looking, for the Follow and Team up buttons.
pub type Signin {
  /// This copy has sign-in off: no button and no link.
  SigninOff
  SignedOut
  SignedIn
}

/// Load the list (`None`) or one entry. The list is kept once loaded; a
/// signed-in member's news is asked for each time the list is shown.
pub fn enter(
  model: Model,
  id: Option(String),
  signin: Signin,
) -> #(Model, Effect(Msg)) {
  case id {
    None -> {
      let news = case signin {
        SignedIn -> load_news()
        SigninOff | SignedOut -> effect.none()
      }
      case model.list {
        Loaded(_) -> #(model, news)
        _ -> #(
          Model(..model, list: Loading),
          effect.batch([
            rsvp.get(
              "/api/alternatives",
              rsvp.expect_json(listing_decoder(), ApiReturnedList),
            ),
            news,
          ]),
        )
      }
    }
    Some(id) -> #(
      Model(..model, entry: Loading, error: ""),
      rsvp.get(
        "/api/alternatives/" <> id,
        rsvp.expect_json(shown_decoder(), ApiReturnedEntry),
      ),
    )
  }
}

/// Ask for what is new on the entries the signed-in member follows.
pub fn load_news() -> Effect(Msg) {
  rsvp.get(
    "/api/alternatives/news",
    rsvp.expect_json(news_list_decoder(), ApiReturnedNews),
  )
}

// --- update -----------------------------------------------------------------

pub type Msg {
  ApiReturnedList(Result(Listing, rsvp.Error(String)))
  ApiReturnedEntry(Result(Shown, rsvp.Error(String)))
  /// A tag chip was pressed: filter by it, or clear it if it was on.
  UserClickedTag(String)
  /// Hold `intent` ("follow" or "team") on the entry with this id, or
  /// withdraw it.
  UserClickedIntent(id: String, intent: String, on: Bool)
  ApiIntent(Result(Shown, rsvp.Error(String)))
  ApiReturnedNews(Result(NewsList, rsvp.Error(String)))
}

pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ApiReturnedList(Ok(listing)) -> #(
      Model(..model, list: Loaded(listing)),
      effect.none(),
    )
    ApiReturnedList(Error(e)) -> #(
      Model(..model, list: Failed(describe(e))),
      effect.none(),
    )
    ApiReturnedEntry(Ok(shown)) -> #(
      Model(..model, entry: Loaded(shown)),
      effect.none(),
    )
    ApiReturnedEntry(Error(e)) -> #(
      Model(..model, entry: Failed(describe(e))),
      effect.none(),
    )
    UserClickedTag(tag) -> #(
      Model(..model, tag: case model.tag == Some(tag) {
        True -> None
        False -> Some(tag)
      }),
      effect.none(),
    )
    UserClickedIntent(id:, intent:, on:) -> {
      let url = "/api/alternatives/" <> id <> "/" <> intent
      let handler = rsvp.expect_json(shown_decoder(), ApiIntent)
      #(Model(..model, busy: True, error: ""), case on {
        True -> rsvp.post(url, json.object([]), handler)
        False -> rsvp.delete(url, json.object([]), handler)
      })
    }
    ApiIntent(Ok(shown)) -> #(
      Model(
        ..model,
        entry: Loaded(shown),
        // The list shows the new count too.
        list: case model.list {
          Loaded(listing) ->
            Loaded(
              alternatives.Listing(
                ..listing,
                entries: list.map(listing.entries, fn(old) {
                  case old.entry.id == shown.entry.id {
                    True -> alternatives.Shown(..shown, mine: [])
                    False -> old
                  }
                }),
              ),
            )
          other -> other
        },
        busy: False,
        error: "",
      ),
      effect.none(),
    )
    ApiIntent(Error(e)) -> #(
      Model(..model, busy: False, error: describe(e)),
      effect.none(),
    )
    ApiReturnedNews(Ok(news)) -> #(
      Model(..model, news: news.items),
      effect.none(),
    )
    // No news is shown rather than an error: the list still works.
    ApiReturnedNews(Error(_)) -> #(Model(..model, news: []), effect.none())
  }
}

// --- words ------------------------------------------------------------------

/// Every tag the entries use, once each, in alphabetical order.
pub fn all_tags(entries: List(Shown)) -> List(String) {
  entries
  |> list.flat_map(fn(shown) { shown.entry.tags })
  |> list.unique
  |> list.sort(string.compare)
}

/// The entries carrying `tag`, or all of them when no tag is picked.
pub fn with_tag(entries: List(Shown), tag: Option(String)) -> List(Shown) {
  case tag {
    None -> entries
    Some(tag) ->
      list.filter(entries, fn(shown) { list.contains(shown.entry.tags, tag) })
  }
}

/// The date of the newest event in the record (ISO dates sort as text).
pub fn newest_date(record: List(Event)) -> Option(String) {
  record
  |> list.map(fn(event) { event.date })
  |> list.sort(fn(a, b) { string.compare(b, a) })
  |> list.first
  |> option.from_result
}

/// How many live contracts the company holds and how many end 6 to 18 months
/// from now, when a rebid is likely:
/// "3 live contracts, 1 ending in 6 to 18 months". Never an amount.
pub fn awards_text(awards: List(Award)) -> String {
  let live = list.length(awards)
  let rebid = list.count(awards, fn(award) { award.rebid_window })
  let held = case live {
    0 -> "No live contracts on record"
    1 -> "1 live contract"
    n -> int.to_string(n) <> " live contracts"
  }
  case rebid {
    0 -> held
    n -> held <> ", " <> int.to_string(n) <> " ending in 6 to 18 months"
  }
}

/// One piece of news in words: "Outage: down a week" for an event, or
/// "Contract P1 ends 2027-12-31, 6 to 18 months out: a rebid is likely".
pub fn news_line(news: News) -> String {
  case news.what {
    NewEvent(event) -> kind_words(event.kind) <> ": " <> event.text
    RebidWindow(award) ->
      "Contract "
      <> award.piid
      <> case award.current_end {
        Some(date) -> " ends " <> date <> ", 6 to 18 months out"
        None -> " ends in 6 to 18 months"
      }
      <> ": a rebid is likely"
  }
}

/// Where to suggest a new entry: the feed's own site, or the default one.
pub fn suggest_url(site: String) -> String {
  case site {
    "" -> default_site <> "/alternatives/"
    site ->
      case string.ends_with(site, "/") {
        True -> site <> "alternatives/"
        False -> site <> "/alternatives/"
      }
  }
}

// --- view -------------------------------------------------------------------

pub fn view(model: Model, id: Option(String), signin: Signin) -> Element(Msg) {
  case id {
    None -> list_view(model, signin)
    Some(_) -> entry_view(model, signin)
  }
}

fn list_view(model: Model, signin: Signin) -> Element(Msg) {
  stack.of(html.main, [class("alternatives"), stack.relaxed()], [
    kit.page_head(
      "Find",
      "Open alternatives",
      "Government software that failed, who sold it when a source names them, and open-source projects that could replace it. From We Could've Built That; data CC BY 4.0.",
      [],
    ),
    case signin {
      SignedIn -> news_panel(model.news)
      SigninOff | SignedOut -> element.none()
    },
    case model.list {
      NotAsked | Loading -> loading()
      Failed(why) -> problem(why)
      Loaded(listing) ->
        case listing.entries {
          [] ->
            kit.panel("Entries", [
              html.p([], [
                html.text("No entries yet. "),
                html.a([attribute.href(suggest_url(listing.site))], [
                  html.text("Suggest an entry"),
                ]),
              ]),
            ])
          entries ->
            html.div([], [
              tag_chips(all_tags(entries), model.tag),
              html.div(
                [class("alternatives-list")],
                list.map(with_tag(entries, model.tag), entry_panel),
              ),
            ])
        }
    },
  ])
}

/// The newest news on the entries the member follows, at most ten; nothing
/// at all when there is none.
pub fn news_panel(news: List(News)) -> Element(Msg) {
  case news {
    [] -> element.none()
    _ ->
      kit.panel("New on what you follow", [
        html.ul(
          [class("alternatives-news")],
          list.take(news, 10)
            |> list.map(fn(item) {
              html.li([class("alternatives-news-item")], [
                html.p([class("alternatives-event-head")], [
                  html.span([class("alternatives-event-date")], [
                    html.text(item.found),
                  ]),
                  html.a([attribute.href("/alternatives/" <> item.entry)], [
                    html.text(item.title),
                  ]),
                ]),
                html.p([class("alternatives-event-text")], [
                  html.text(news_line(item)),
                ]),
              ])
            }),
        ),
      ])
  }
}

/// One button per tag; the picked one is solid ink.
fn tag_chips(tags: List(String), picked: Option(String)) -> Element(Msg) {
  case tags {
    [] -> element.none()
    _ ->
      html.div([class("seg alternatives-tags"), attribute.role("group")], [
        html.span([class("seg-label")], [html.text("Tags")]),
        ..list.map(tags, fn(tag) {
          html.button(
            [
              class("seg-item"),
              attribute.type_("button"),
              attribute.aria_pressed(case picked == Some(tag) {
                True -> "true"
                False -> "false"
              }),
              event.on_click(UserClickedTag(tag)),
            ],
            [html.text(tag)],
          )
        })
      ])
  }
}

fn entry_panel(shown: Shown) -> Element(Msg) {
  let entry = shown.entry
  let #(eyebrow, held) = case entry.company {
    Some(company) -> #(company.name, [
      html.p([class("alternatives-awards")], [
        html.text(awards_text(shown.awards)),
      ]),
    ])
    None -> #("Agency system", [])
  }
  kit.panel(eyebrow, [
    html.h2([class("alternatives-title")], [
      html.a([attribute.href("/alternatives/" <> entry.id)], [
        html.text(entry.title),
      ]),
    ]),
    case newest_date(entry.record) {
      Some(date) ->
        html.p([class("alternatives-date")], [
          html.text("Newest record " <> date),
        ])
      None -> element.none()
    },
    ..held
  ])
}

fn entry_view(model: Model, signin: Signin) -> Element(Msg) {
  let #(title, lede) = case model.entry {
    Loaded(shown) -> #(shown.entry.title, case shown.entry.company {
      Some(company) -> company.name
      None -> "Agency system"
    })
    _ -> #("Loading…", "")
  }
  let trail = [
    breadcrumb.breadcrumb([breadcrumb.separators(breadcrumb.Slash)], [
      breadcrumb.link([attribute.href("/alternatives")], [
        html.text("Open alternatives"),
      ]),
      breadcrumb.current([], [html.text(title)]),
    ]),
  ]
  stack.of(html.main, [class("alternatives"), stack.relaxed()], [
    kit.page_head("Open alternatives", title, lede, trail),
    case model.entry {
      NotAsked | Loading -> loading()
      Failed(why) -> problem(why)
      Loaded(shown) -> entry_body(model, shown, signin)
    },
  ])
}

/// One entry's panels: its record, the open alternatives, the company's live
/// contracts when a source names the company, how to join, and the sources.
pub fn entry_body(model: Model, shown: Shown, signin: Signin) -> Element(Msg) {
  let entry = shown.entry
  stack.of(html.div, [class("alternatives-entry"), stack.relaxed()], [
    record_panel(entry.record, entry.sources),
    alternatives_panel(entry.alternatives, entry.sources),
    case entry.company, shown.named {
      Some(_), _ -> awards_panel(shown.awards)
      None, [] -> element.none()
      None, named -> named_panel(named)
    },
    join_panel(model, shown, signin),
    sources_panel(entry.sources, entry.last_checked),
  ])
}

/// What the record says happened, newest first, in the source's words.
fn record_panel(record: List(Event), sources: List(Source)) -> Element(Msg) {
  kit.panel("Record", case record {
    [] -> [quiet("Nothing on record yet.")]
    _ -> [
      html.ol(
        [class("alternatives-record")],
        list.map(record, fn(event) {
          html.li([class("alternatives-event")], [
            html.p([class("alternatives-event-head")], [
              html.span([class("alternatives-event-date")], [
                html.text(event.date),
              ]),
              html.span([class("alternatives-event-kind")], [
                html.text(kind_words(event.kind)),
              ]),
            ]),
            html.p([class("alternatives-event-text")], [html.text(event.text)]),
            case event.vendor_named {
              True -> element.none()
              False ->
                html.p([class("alternatives-unnamed")], [
                  html.text("No vendor named in this source."),
                ])
            },
            cites(sources, event.sources, event.page),
          ])
        }),
      ),
    ]
  })
}

/// The open projects that do the same job, or an invitation to start one.
fn alternatives_panel(
  alternatives: List(Alternative),
  sources: List(Source),
) -> Element(Msg) {
  kit.panel("Open alternatives", case alternatives {
    [] -> [
      html.p([], [
        html.text("None yet. "),
        html.a([attribute.href(issues <> "alternative.yml")], [
          html.text("Suggest one"),
        ]),
      ]),
    ]
    _ -> [
      html.ul(
        [class("alternatives-projects")],
        list.map(alternatives, fn(alternative) {
          html.li([class("alternatives-project")], [
            html.p([class("alternatives-project-name")], [
              html.a([attribute.href(alternative.repo)], [
                html.text(alternative.name),
              ]),
            ]),
            html.p([class("alternatives-meta")], [
              html.text(
                "License "
                <> alternative.license
                <> " · Maturity "
                <> alternative.maturity,
              ),
            ]),
            case alternative.good_first_issues {
              Some(issues) ->
                html.p([], [
                  html.a([attribute.href(issues)], [
                    html.text("Good first issues"),
                  ]),
                ])
              None -> element.none()
            },
            case alternative.used_by {
              [] -> element.none()
              claims ->
                html.ul(
                  [class("alternatives-used-by")],
                  list.map(claims, fn(claim) {
                    html.li([], [
                      html.text(claim.text),
                      cites(sources, claim.sources, None),
                    ])
                  }),
                )
            },
          ])
        }),
      ),
    ]
  })
}

/// The company's live federal contracts, found by its UEI. Never an amount.
fn awards_panel(awards: List(Award)) -> Element(Msg) {
  kit.panel("Live contracts", [
    quiet(
      "These contracts are listed by the company's UEI. They are not claimed to be part of the record above.",
    ),
    case awards {
      [] ->
        html.p([], [
          html.text("No live federal contracts found for this company's UEI."),
        ])
      _ ->
        html.ul([class("alternatives-contracts")], list.map(awards, award_item))
    },
  ])
}

/// Live awards whose own description names one of the entry's systems, for an
/// entry whose sources name no company. Nothing here says who holds them.
fn named_panel(named: List(Award)) -> Element(Msg) {
  kit.panel("Awards whose description names this system", [
    quiet(
      "Found because the award's own description names this system. This does not say the holder is responsible for anything in the record above.",
    ),
    html.ul([class("alternatives-contracts")], list.map(named, award_item)),
  ])
}

/// One award: its PIID, the rebid chip, and the office, NAICS and end date.
fn award_item(award: Award) -> Element(Msg) {
  let ends = case award.current_end, award.potential_end {
    Some(date), _ | None, Some(date) -> Some("Ends " <> date)
    None, None -> None
  }
  let facts =
    [award.office, option.map(award.naics, fn(code) { "NAICS " <> code }), ends]
    |> option.values
  html.li([class("alternatives-contract")], [
    html.p([class("alternatives-contract-head")], [
      html.span([class("alternatives-piid")], [html.text(award.piid)]),
      case award.rebid_window {
        True -> kit.chip("Ends in 6 to 18 months")
        False -> element.none()
      },
    ]),
    case facts {
      [] -> element.none()
      _ ->
        html.p([class("alternatives-meta")], [
          html.text(string.join(facts, " · ")),
        ])
    },
  ])
}

/// Where to help: the projects, the entry on We Could've Built That, and
/// how many people follow it and who wants to team up, with the buttons to
/// do either yourself.
fn join_panel(model: Model, shown: Shown, signin: Signin) -> Element(Msg) {
  let entry = shown.entry
  let projects =
    list.flat_map(entry.alternatives, fn(alternative) {
      [
        Some(link(alternative.repo, alternative.name)),
        option.map(alternative.good_first_issues, fn(issues) {
          link(issues, alternative.name <> ": good first issues")
        }),
      ]
      |> option.values
    })
  kit.panel("Join", [
    html.ul(
      [class("alternatives-join")],
      list.append(projects, [
        link(entry.url, "This entry on We Could've Built That"),
        link(issues <> "correction.yml", "Suggest a correction"),
      ])
        |> list.map(fn(item) { html.li([], [item]) }),
    ),
    follow_line(model, shown, signin),
    team_line(model, shown, signin),
    case entry.company {
      Some(_) ->
        quiet(
          "If you work for a company on this list: contributing to an open project on your own time, with public information, is your right. Check your own employment contract.",
        )
      None -> element.none()
    },
  ])
}

/// "N following", and Follow / Following when signed in, or a link to sign
/// in when not.
fn follow_line(model: Model, shown: Shown, signin: Signin) -> Element(Msg) {
  let id = shown.entry.id
  let following = list.contains(shown.mine, "follow")
  let action = case signin, following {
    SigninOff, _ -> element.none()
    SignedOut, _ ->
      html.a(
        [
          attribute.href(
            "/oauth/login?return_to="
            <> uri.percent_encode("/alternatives/" <> id),
          ),
        ],
        [html.text("Sign in to follow")],
      )
    SignedIn, False ->
      button.button(
        [
          button.outline(),
          button.small(),
          role.base(),
          attribute.disabled(model.busy),
          attribute.title(
            "Follow in public: a record in your own atproto repository.",
          ),
          event.on_click(UserClickedIntent(id:, intent: "follow", on: True)),
        ],
        [html.text("Follow")],
      )
    SignedIn, True ->
      button.button(
        [
          button.small(),
          role.base(),
          attribute.disabled(model.busy),
          attribute.title("Stop following: deletes the record."),
          attribute.aria_pressed("true"),
          event.on_click(UserClickedIntent(id:, intent: "follow", on: False)),
        ],
        [html.text("Following")],
      )
  }
  html.div([class("alternatives-follow")], [
    html.p([class("pursuit-quiet")], [
      html.text(int.to_string(shown.followers) <> " following "),
      action,
    ]),
    case model.error {
      "" -> element.none()
      why -> problem(why)
    },
  ])
}

/// Who wants to team up to bid on the open alternative, by handle, and
/// Team up / Teaming up when signed in, or a link to sign in when not.
fn team_line(model: Model, shown: Shown, signin: Signin) -> Element(Msg) {
  let id = shown.entry.id
  let teaming = list.contains(shown.mine, "team")
  let who = case shown.teammates {
    [] -> "Nobody has offered to team up yet. "
    handles ->
      "Wants to team: "
      <> string.join(list.map(handles, fn(h) { "@" <> h }), ", ")
      <> " "
  }
  let action = case signin, teaming {
    SigninOff, _ -> element.none()
    SignedOut, _ ->
      html.a(
        [
          attribute.href(
            "/oauth/login?return_to="
            <> uri.percent_encode("/alternatives/" <> id),
          ),
        ],
        [html.text("Sign in to team up")],
      )
    SignedIn, False ->
      button.button(
        [
          button.outline(),
          button.small(),
          role.base(),
          attribute.disabled(model.busy),
          attribute.title(
            "Offer to team up in public: a record in your own atproto repository.",
          ),
          event.on_click(UserClickedIntent(id:, intent: "team", on: True)),
        ],
        [html.text("Team up")],
      )
    SignedIn, True ->
      button.button(
        [
          button.small(),
          role.base(),
          attribute.disabled(model.busy),
          attribute.title("Withdraw the offer: deletes the record."),
          attribute.aria_pressed("true"),
          event.on_click(UserClickedIntent(id:, intent: "team", on: False)),
        ],
        [html.text("Teaming up")],
      )
  }
  html.p([class("pursuit-quiet alternatives-team")], [html.text(who), action])
}

/// Every document the entry cites, and when it was last checked.
fn sources_panel(sources: List(Source), last_checked: String) -> Element(Msg) {
  kit.panel("Sources", [
    html.ul(
      [class("alternatives-sources")],
      list.map(sources, fn(source) {
        let published = case source.published {
          Some(date) -> ", " <> date
          None -> ""
        }
        html.li([], [
          link(source.url, source.title),
          html.span([class("alternatives-meta")], [
            html.text(
              " "
              <> source.publisher
              <> published
              <> ", accessed "
              <> source.accessed,
            ),
          ]),
        ])
      }),
    ),
    quiet("Last checked " <> last_checked),
  ])
}

/// "p. 12" and a link to each cited source, found by id.
fn cites(
  sources: List(Source),
  ids: List(String),
  page: Option(String),
) -> Element(Msg) {
  let links =
    list.filter_map(ids, fn(id) {
      list.find(sources, fn(source) { source.id == id })
      |> result.map(fn(source) { link(source.url, source.title) })
    })
  let page = case page {
    Some(page) -> [html.span([], [html.text("p. " <> page)])]
    None -> []
  }
  case list.append(page, links) {
    [] -> element.none()
    parts -> html.p([class("alternatives-cites")], parts)
  }
}

/// The feed's event kinds, in words.
pub fn kind_words(kind: String) -> String {
  case kind {
    "overbudget" -> "Over budget"
    _ -> string.capitalise(kind)
  }
}

fn link(href: String, text: String) -> Element(Msg) {
  html.a([attribute.href(href)], [html.text(text)])
}

fn quiet(text: String) -> Element(Msg) {
  html.p([class("pursuit-quiet")], [html.text(text)])
}

fn loading() -> Element(Msg) {
  html.p([class("pursuit-quiet")], [html.text("Loading…")])
}

/// Why the server refused, in its words.
fn problem(why: String) -> Element(Msg) {
  alert.alert([role.danger()], [
    alert.indicator(icon.exclamation_triangle([])),
    alert.content([], [html.text(why)]),
  ])
}
