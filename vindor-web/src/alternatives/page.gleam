//// Open alternatives: government software that failed, who sold it when a
//// source names them, and open-source projects that could replace it.
////
//// - `/alternatives` lists every entry, filtered by one tag at a time.
//// - `/alternatives/<id>` is one entry; for now it shows only its title.
////
//// The entries come from We Could've Built That's public feed (CC BY 4.0);
//// the server adds each company's live federal contracts. No amounts are
//// shown, only how many contracts there are and how many come up for rebid.

import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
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
import ui_system/icon
import ui_system/layout/stack
import ui_system/role
import vindor_core/api/alternatives.{
  type Award, type Event, type Listing, type Shown, listing_decoder,
  shown_decoder,
}

/// Where to suggest an entry when the feed does not name its own site.
const default_site = "https://wecouldhavebuiltthat.github.io"

// --- model ------------------------------------------------------------------

pub type Model {
  Model(
    list: Remote(Listing),
    /// The tag the list is filtered by, if any.
    tag: Option(String),
    entry: Remote(Shown),
  )
}

pub fn init() -> Model {
  Model(list: NotAsked, tag: None, entry: NotAsked)
}

/// Load the list (`None`) or one entry. The list is kept once loaded.
pub fn enter(model: Model, id: Option(String)) -> #(Model, Effect(Msg)) {
  case id {
    None ->
      case model.list {
        Loaded(_) -> #(model, effect.none())
        _ -> #(
          Model(..model, list: Loading),
          rsvp.get(
            "/api/alternatives",
            rsvp.expect_json(listing_decoder(), ApiReturnedList),
          ),
        )
      }
    Some(id) -> #(
      Model(..model, entry: Loading),
      rsvp.get(
        "/api/alternatives/" <> id,
        rsvp.expect_json(shown_decoder(), ApiReturnedEntry),
      ),
    )
  }
}

// --- update -----------------------------------------------------------------

pub type Msg {
  ApiReturnedList(Result(Listing, rsvp.Error(String)))
  ApiReturnedEntry(Result(Shown, rsvp.Error(String)))
  /// A tag chip was pressed: filter by it, or clear it if it was on.
  UserClickedTag(String)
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

pub fn view(model: Model, id: Option(String)) -> Element(Msg) {
  case id {
    None -> list_view(model)
    Some(_) -> entry_view(model)
  }
}

fn list_view(model: Model) -> Element(Msg) {
  stack.of(html.main, [class("alternatives"), stack.relaxed()], [
    kit.page_head(
      "Find",
      "Open alternatives",
      "Government software that failed, who sold it when a source names them, and open-source projects that could replace it. From We Could've Built That; data CC BY 4.0.",
      [],
    ),
    case model.list {
      NotAsked | Loading -> loading()
      Failed(why) -> problem(why)
      Loaded(listing) ->
        case listing.entries {
          [] ->
            kit.panel("No entries yet.", [
              html.p([], [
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

fn entry_view(model: Model) -> Element(Msg) {
  let title = case model.entry {
    Loaded(shown) -> shown.entry.title
    _ -> "Loading…"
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
    kit.page_head("Find", title, "", trail),
    case model.entry {
      NotAsked | Loading -> loading()
      Failed(why) -> problem(why)
      Loaded(_) -> element.none()
    },
  ])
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
