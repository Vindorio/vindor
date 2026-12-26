//// The pop-up that helps someone write what their business does. The text
//// stays on top, three tabs sit under it (its words, a map of the closest
//// notices, companies on public record), and a bar along the bottom says how
//// well the words match, a moment after each pause in typing.
////
//// The text itself belongs to the profile form: this module is handed it,
//// and reports each change with `UserTyped`.

import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import lustre/attribute.{attribute, class}
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/keyed
import lustre/element/svg
import lustre/event
import remote.{type Remote, Failed, Loaded, Loading, NotAsked, describe}
import rsvp
import ui_system/button
import ui_system/dialog
import ui_system/meter
import ui_system/role
import ui_system/tabs
import ui_system/textarea
import vindor_core/api/look.{
  type Companies, type Company, type Look, type Node, Look,
}
import vindor_core/describe
import vindor_core/finder/text

/// A full description, always in sight. Made up, and says so.
pub const example = "We build and maintain web apps and data pipelines in Python and AWS for county health offices. 3 people. No federal work yet."

/// How long a pause in typing is, in milliseconds.
const pause = 400

pub type Model {
  Model(
    open: Bool,
    tab: String,
    /// Counts edits. An answer to an older one is dropped.
    edit: Int,
    /// The last answer, kept on screen while the next is on its way.
    look: Look,
    waiting: Bool,
    failed: Bool,
    /// The notice picked on the map.
    picked: Option(String),
    companies: Remote(Companies),
    /// The text those companies were found for.
    companies_for: String,
  )
}

pub type Msg {
  UserOpened
  UserClosed
  /// The page's own model holds the text, so the page handles this one first.
  UserTyped(String)
  UserPaused(Int)
  UserPickedTab(String)
  UserPickedNotice(String)
  ApiLooked(Int, Result(Look, rsvp.Error(String)))
  ApiFoundCompanies(String, Result(Companies, rsvp.Error(String)))
}

pub fn init() -> Model {
  Model(
    open: False,
    tab: "words",
    edit: 0,
    look: Look(score: 0.0, words: [], nodes: []),
    waiting: False,
    failed: False,
    picked: None,
    companies: NotAsked,
    companies_for: "",
  )
}

/// `text` and `naics` are what the form holds now.
pub fn update(
  model: Model,
  msg: Msg,
  text: String,
  naics: List(String),
) -> #(Model, Effect(Msg)) {
  case msg {
    UserOpened -> {
      let model = Model(..model, open: True, edit: model.edit + 1)
      let #(model, asked) = ask(model, text, naics)
      #(model, effect.batch([make_room_for_the_keyboard(), asked]))
    }
    UserClosed -> #(Model(..model, open: False), effect.none())
    UserTyped(_) -> {
      let edit = model.edit + 1
      #(Model(..model, edit:, waiting: True), after_a_pause(edit))
    }
    UserPaused(edit) if edit == model.edit -> ask(model, text, naics)
    UserPaused(_) -> #(model, effect.none())
    UserPickedTab(tab) -> find_companies(Model(..model, tab:), text, naics)
    UserPickedNotice(id) -> #(Model(..model, picked: Some(id)), effect.none())
    ApiLooked(edit, _) if edit != model.edit -> #(model, effect.none())
    ApiLooked(_, Ok(look)) -> #(
      Model(..model, look:, waiting: False, failed: False),
      effect.none(),
    )
    ApiLooked(_, Error(_)) -> #(
      Model(..model, waiting: False, failed: True),
      effect.none(),
    )
    ApiFoundCompanies(for, _) if for != model.companies_for -> #(
      model,
      effect.none(),
    )
    ApiFoundCompanies(_, Ok(found)) -> #(
      Model(..model, companies: Loaded(found)),
      effect.none(),
    )
    ApiFoundCompanies(_, Error(e)) -> #(
      // Forgotten, so opening the tab again tries again.
      Model(..model, companies: Failed(describe(e)), companies_for: ""),
      effect.none(),
    )
  }
}

fn ask(
  model: Model,
  text: String,
  naics: List(String),
) -> #(Model, Effect(Msg)) {
  case string.trim(text) {
    "" -> #(
      Model(..model, look: init().look, waiting: False, failed: False),
      effect.none(),
    )
    _ -> {
      let edit = model.edit
      let asked =
        rsvp.post(
          "/api/look",
          look.ask_body(text, naics),
          rsvp.expect_json(look.look_decoder(), ApiLooked(edit, _)),
        )
      let #(model, found) =
        find_companies(Model(..model, waiting: True), text, naics)
      #(model, effect.batch([asked, found]))
    }
  }
}

/// Only while their tab is showing, and once per text.
fn find_companies(
  model: Model,
  text: String,
  naics: List(String),
) -> #(Model, Effect(Msg)) {
  let wanted =
    model.tab == "companies"
    && string.trim(text) != ""
    && text != model.companies_for
  case wanted {
    False -> #(model, effect.none())
    True -> #(
      Model(..model, companies: Loading, companies_for: text),
      rsvp.post(
        "/api/look/companies",
        look.ask_body(text, naics),
        rsvp.expect_json(look.companies_decoder(), ApiFoundCompanies(text, _)),
      ),
    )
  }
}

fn after_a_pause(edit: Int) -> Effect(Msg) {
  use dispatch <- effect.from
  after(pause, fn() { dispatch(UserPaused(edit)) })
}

fn make_room_for_the_keyboard() -> Effect(msg) {
  use _dispatch <- effect.from
  keyboard_shrinks_page()
}

@external(javascript, "./client_ffi.mjs", "after")
fn after(ms: Int, callback: fn() -> Nil) -> Nil

@external(javascript, "./client_ffi.mjs", "keyboard_shrinks_page")
fn keyboard_shrinks_page() -> Nil

// --- view ---------------------------------------------------------------------

/// The button in the form that opens the pop-up.
pub fn opener() -> Element(Msg) {
  button.button(
    [
      button.outline(),
      button.small(),
      class("describe-open"),
      attribute.type_("button"),
      event.on_click(UserOpened),
    ],
    [html.text("Write it with live feedback")],
  )
}

pub fn view(model: Model, text: String) -> Element(Msg) {
  dialog.dialog(
    [class("describe"), dialog.open(model.open), dialog.on_close(UserClosed)],
    [
      dialog.header([], [
        dialog.title([], [html.text("What does your business do?")]),
        dialog.close_button([]),
      ]),
      html.div([class("describe-top")], [
        textarea.textarea(
          [
            attribute.id("describe-text"),
            attribute.aria_label("What your business does"),
            textarea.rows(3),
            event.on_input(UserTyped),
          ],
          text,
        ),
      ]),
      dialog.body([class("describe-body")], [
        tabs.tabs(
          [
            tabs.label("Help with your description"),
            tabs.full_width(),
            tabs.value(model.tab),
            tabs.on_change(UserPickedTab),
          ],
          [
            tabs.tab(
              value: "words",
              label: "Words",
              content: words_tab(model.look, text),
            ),
            tabs.tab(value: "map", label: "Your map", content: map_tab(model)),
            tabs.tab(
              value: "companies",
              label: "Companies",
              content: companies_tab(model.companies, text),
            ),
          ],
        ),
      ]),
      bar(model, text),
    ],
  )
}

// --- the bar ------------------------------------------------------------------

/// What the bar says about a score.
pub fn verdict(text: String, look: Look) -> #(String, String) {
  let found = list.count(look.words, fn(w) { w.found > 0 })
  let clear = list.length(look.words) >= 3
  let count = case found {
    1 -> "1 word matches your closest notices."
    n -> int.to_string(n) <> " words match your closest notices."
  }
  case describe.level(text, look.score) {
    describe.Empty -> #("Start typing", "The bar fills as your words match.")
    // Clear words, wrong day: don't tell a cleaner their trade is vague.
    describe.Vague if clear -> #(
      "Few matches",
      "Clear words, but few open notices use them. Try plainer ones.",
    )
    describe.Vague -> #("Too vague", "What kind of work? Done for whom?")
    describe.Closer -> #("Getting there", count <> " Name one more thing.")
    describe.Specific -> #("Specific", count)
  }
}

fn bar(model: Model, text: String) -> Element(Msg) {
  let #(title, detail) = verdict(text, model.look)
  let colour = case describe.level(text, model.look.score) {
    describe.Empty -> role.base()
    describe.Vague ->
      case title {
        "Few matches" -> role.warning()
        _ -> role.danger()
      }
    describe.Closer -> role.warning()
    describe.Specific -> role.success()
  }
  html.div([class("describe-bar")], [
    html.div([class("describe-bar-words"), attribute.role("status")], [
      html.strong([], [html.text(title)]),
      html.span([], [
        html.text(case model.failed, model.waiting {
          True, False -> "Couldn't check just now. Keep typing to try again."
          _, _ -> detail
        }),
      ]),
    ]),
    meter.meter(
      [
        meter.smooth(),
        meter.solid(),
        colour,
        attribute.aria_label("How well your words match"),
        attribute.classes([#("describe-waiting", model.waiting)]),
      ],
      value: model.look.score,
      max: 1.0,
    ),
    button.button([attribute.type_("button"), event.on_click(UserClosed)], [
      html.text("Done"),
    ]),
  ])
}

// --- the words tab ------------------------------------------------------------

fn words_tab(look: Look, text: String) -> Element(Msg) {
  let #(found, not_found) = list.partition(look.words, fn(w) { w.found > 0 })
  html.div([class("describe-tab")], [
    case look.words {
      [] ->
        case string.trim(text) {
          "" -> element.none()
          _ ->
            html.p([class("describe-none")], [
              html.text(
                "None of these words name a kind of work yet. Every business "
                <> "could say them.",
              ),
            ])
        }
      _ ->
        html.div([class("describe-words")], [
          word_list("In your closest notices", "describe-hit", found),
          word_list("Not in them", "describe-miss", not_found),
          case not_found {
            [] -> element.none()
            _ ->
              html.p([class("muted small")], [
                html.text(
                  "Keep a word that isn't in them if it's true and specific. "
                  <> "Swap it if a plainer one says the same.",
                ),
              ])
          },
        ])
    },
    html.p([class("describe-heading")], [html.text("Say three things")]),
    html.ol([class("describe-steps")], [
      html.li([], [html.text("What you do, and to what")]),
      html.li([], [html.text("The tools or specialties you use")]),
      html.li([], [html.text("Who you do it for, and how many you are")]),
    ]),
    html.p([class("describe-example")], [
      html.strong([], [html.text("Example: ")]),
      html.text(example),
    ]),
    html.details([class("help-note")], [
      html.summary([], [html.text("What the bar measures")]),
      html.div([class("help-note-body")], [
        html.p([], [
          html.text(
            "Whether the words you typed are in the "
            <> int.to_string(12)
            <> " notices closest to them. Rare words count for more. "
            <> "\"Passionate\" and \"solutions\" count for nothing.",
          ),
        ]),
        html.p([], [
          html.text(
            "It says how clear your description is, not whether you'd win. "
            <> "Your team size and past work don't move it, but Jev reads "
            <> "them to judge whether you could do the job alone.",
          ),
        ]),
        html.p([], [
          html.text(
            "Vindor's server checks your text as you type and doesn't keep "
            <> "it. Jev isn't asked until you save.",
          ),
        ]),
      ]),
    ]),
  ])
}

fn word_list(
  title: String,
  look: String,
  words: List(look.Word),
) -> Element(Msg) {
  case words {
    [] -> element.none()
    _ ->
      html.div([class("describe-word-row")], [
        html.p([class("describe-heading")], [html.text(title)]),
        html.ul(
          [class("describe-chips")],
          list.map(words, fn(w) {
            html.li([class(look)], [
              html.text(w.text),
              case w.found {
                0 -> element.none()
                n -> html.span([], [html.text(" in " <> int.to_string(n))])
              },
            ])
          }),
        ),
      ])
  }
}

// --- the map tab --------------------------------------------------------------

/// Where a notice sits on the map: `number` is its place in the matches, 1
/// for the closest.
pub type Placed {
  Placed(node: Node, number: Int, x: Float, y: Float)
}

const middle_x = 180.0

const middle_y = 165.0

/// Closer to the middle is a better match. Going round, notices for similar
/// work sit side by side.
pub fn place(nodes: List(Node)) -> List(Placed) {
  let numbered = list.index_map(nodes, fn(n, i) { #(n, i + 1) })
  let best = list.fold(nodes, -1.0, fn(m, n) { float.max(m, n.similarity) })
  let worst = list.fold(nodes, 1.0, fn(m, n) { float.min(m, n.similarity) })
  let step = 2.0 *. pi /. int.to_float(int.max(list.length(nodes), 1))
  round_the_middle(numbered)
  |> list.index_map(fn(pair, i) {
    let #(node, number) = pair
    let far = case best -. worst >. 0.0001 {
      True -> { best -. node.similarity } /. { best -. worst }
      False -> 0.5
    }
    let radius = 88.0 +. 56.0 *. far
    let angle = step *. int.to_float(i) -. pi /. 2.0
    Placed(
      node:,
      number:,
      x: middle_x +. radius *. cos(angle),
      y: middle_y +. radius *. sin(angle),
    )
  })
}

const pi = 3.141592653589793

@external(javascript, "./client_ffi.mjs", "cos")
fn cos(angle: Float) -> Float

@external(javascript, "./client_ffi.mjs", "sin")
fn sin(angle: Float) -> Float

/// An order round the middle that keeps notices for similar work side by
/// side: start from the matches' own order and swap any two while that brings
/// joined notices closer together.
fn round_the_middle(nodes: List(#(Node, Int))) -> List(#(Node, Int)) {
  let links =
    list.flat_map(nodes, fn(pair) {
      let #(node, _) = pair
      list.map(node.alike, fn(id) { #(node.id, id) })
    })
  let order = untangle(list.map(nodes, fn(pair) { { pair.0 }.id }), links, 12)
  list.filter_map(order, fn(id) {
    list.find(nodes, fn(pair) { { pair.0 }.id == id })
  })
}

fn untangle(
  order: List(String),
  links: List(#(String, String)),
  passes: Int,
) -> List(String) {
  let start = stretch(order, links)
  let #(best, after) =
    list.combination_pairs(order)
    |> list.fold(#(order, start), fn(kept, pair) {
      let swapped =
        list.map(kept.0, fn(id) {
          case id {
            _ if id == pair.0 -> pair.1
            _ if id == pair.1 -> pair.0
            _ -> id
          }
        })
      let length = stretch(swapped, links)
      case length < kept.1 {
        True -> #(swapped, length)
        False -> kept
      }
    })
  case after < start && passes > 0 {
    True -> untangle(best, links, passes - 1)
    False -> best
  }
}

/// How far apart joined notices sit, counted in places round the circle.
fn stretch(order: List(String), links: List(#(String, String))) -> Int {
  let places = list.index_map(order, fn(id, i) { #(id, i) }) |> dict.from_list
  let size = list.length(order)
  list.fold(links, 0, fn(sum, link) {
    case dict.get(places, link.0), dict.get(places, link.1) {
      Ok(a), Ok(b) -> {
        let apart = int.absolute_value(a - b)
        sum + int.min(apart, size - apart)
      }
      _, _ -> sum
    }
  })
}

fn map_tab(model: Model) -> Element(Msg) {
  case model.look.nodes {
    [] ->
      html.div([class("describe-tab")], [
        html.p([class("muted")], [
          html.text(
            "Type what you do, and your closest notices appear around you.",
          ),
        ]),
      ])
    nodes -> {
      let placed = place(nodes)
      let picked =
        option.to_result(model.picked, Nil)
        |> result.try(fn(id) { list.find(placed, fn(p) { p.node.id == id }) })
        |> result.lazy_or(fn() { list.find(placed, fn(p) { p.number == 1 }) })
      html.div([class("describe-tab")], [
        // Above the drawing: below it, a phone would hide what a tap did.
        case picked {
          Ok(p) -> notice(p)
          Error(Nil) -> element.none()
        },
        drawing(placed, picked),
        html.p([class("muted small")], [
          html.text(
            "Closer to you means a better match, roughly. Lines join notices "
            <> "for similar work. Tap one to read about it.",
          ),
        ]),
      ])
    }
  }
}

fn drawing(placed: List(Placed), picked: Result(Placed, Nil)) -> Element(Msg) {
  let is_picked = fn(p: Placed) { picked == Ok(p) }
  let lines =
    list.flat_map(placed, fn(from) {
      list.filter_map(from.node.alike, fn(id) {
        use to <- result.map(list.find(placed, fn(p) { p.node.id == id }))
        let bright = is_picked(from) || is_picked(to)
        #(
          "line-" <> from.node.id <> "-" <> id,
          line(from.x, from.y, to.x, to.y, case bright {
            True -> "describe-line describe-line-picked"
            False -> "describe-line"
          }),
        )
      })
    })
  let you = [
    #(
      "you",
      svg.g([class("describe-you")], [
        svg.circle([
          attribute("cx", number(middle_x)),
          attribute("cy", number(middle_y)),
          attribute("r", "26"),
        ]),
        svg.text(
          [
            attribute("x", number(middle_x)),
            attribute("y", number(middle_y +. 5.0)),
          ],
          "You",
        ),
      ]),
    ),
  ]
  let dots =
    list.sort(placed, fn(a, b) { int.compare(a.number, b.number) })
    |> list.map(fn(p) { #(p.node.id, dot(p, is_picked(p))) })
  keyed.namespaced(
    "http://www.w3.org/2000/svg",
    "svg",
    [
      class("describe-map"),
      attribute("viewBox", "0 0 360 330"),
      attribute.role("group"),
      attribute.aria_label("You and your closest notices"),
    ],
    list.flatten([lines, you, dots]),
  )
}

fn line(
  x1: Float,
  y1: Float,
  x2: Float,
  y2: Float,
  look: String,
) -> Element(Msg) {
  svg.line([
    class(look),
    attribute("x1", number(x1)),
    attribute("y1", number(y1)),
    attribute("x2", number(x2)),
    attribute("y2", number(y2)),
  ])
}

/// A notice. The unseen circle makes it as big as a thumb.
fn dot(p: Placed, picked: Bool) -> Element(Msg) {
  svg.g(
    [
      attribute.classes([
        #("describe-dot", True),
        #("describe-dot-picked", picked),
      ]),
      attribute.style(
        "transform",
        "translate(" <> number(p.x) <> "px, " <> number(p.y) <> "px)",
      ),
      attribute.role("button"),
      attribute("tabindex", "0"),
      attribute("aria-pressed", case picked {
        True -> "true"
        False -> "false"
      }),
      attribute.aria_label(int.to_string(p.number) <> ". " <> p.node.title),
      event.on_click(UserPickedNotice(p.node.id)),
      event.on_focus(UserPickedNotice(p.node.id)),
    ],
    [
      svg.circle([class("describe-touch"), attribute("r", "22")]),
      svg.circle([class("describe-face"), attribute("r", "15")]),
      svg.text([attribute("y", "5")], int.to_string(p.number)),
    ],
  )
}

/// Two decimals, so a moving dot isn't redrawn for nothing.
fn number(x: Float) -> String {
  float.to_precision(x, 2) |> float.to_string
}

fn notice(p: Placed) -> Element(Msg) {
  html.div([class("describe-notice")], [
    html.p([class("describe-heading describe-title")], [
      html.text(int.to_string(p.number) <> ". " <> p.node.title),
    ]),
    html.p([class("small")], [
      html.text(case p.node.words {
        [] -> "None of your words are in it, so it may be a weak match."
        words -> "Your words in it: " <> string.join(words, ", ") <> "."
      }),
    ]),
    html.a(
      [
        attribute.href("/notices/" <> p.node.id),
        attribute.target("_blank"),
        attribute.rel("noopener"),
      ],
      [html.text("Read the notice from " <> text.agency(p.node.agency))],
    ),
  ])
}

// --- the companies tab --------------------------------------------------------

fn companies_tab(companies: Remote(Companies), text: String) -> Element(Msg) {
  html.div([class("describe-tab")], case string.trim(text), companies {
    "", _ -> [
      html.p([class("muted")], [
        html.text("Type what you do to see who else does it."),
      ]),
    ]
    _, NotAsked | _, Loading -> [
      html.p([class("muted")], [html.text("Looking through public records…")]),
    ]
    _, Failed(why) -> [
      html.p([class("muted")], [
        html.text("Couldn't look companies up: " <> why),
      ]),
    ]
    _, Loaded(look.Companies(loaded: False, ..)) -> [
      html.p([class("describe-none")], [
        html.text(
          "TODO: this copy of Vindor doesn't have the contract records yet. "
          <> "Real companies will show here once it does.",
        ),
      ]),
    ]
    _, Loaded(look.Companies(primes: [], winners: [], ..)) -> [
      html.p([class("muted")], [
        html.text(
          "No company on record for this yet. Try naming the work itself.",
        ),
      ]),
    ]
    _, Loaded(found) -> [
      html.p([class("muted small")], [
        html.text(
          "From public federal award records. We haven't contacted these "
          <> "companies, and being here doesn't mean they're looking for a "
          <> "partner.",
        ),
      ]),
      company_list("They hire others for work like this", found.primes),
      company_list("They win work like this", found.winners),
    ]
  })
}

fn company_list(title: String, companies: List(Company)) -> Element(Msg) {
  case companies {
    [] -> element.none()
    _ ->
      html.div([], [
        html.p([class("describe-heading")], [html.text(title)]),
        html.ul(
          [class("describe-companies")],
          list.map(companies, fn(c) {
            html.li([], [
              html.a(
                [
                  attribute.href("/company/" <> c.uei),
                  attribute.target("_blank"),
                  attribute.rel("noopener"),
                ],
                [html.text(c.name)],
              ),
              html.span([class("muted small")], [
                html.text(string.join(c.reasons, " · ")),
              ]),
            ])
          }),
        ),
      ])
  }
}
