//// The ui_system playground: every element on its own page with live
//// controls, the Gleam code for the current settings, and theme switches.
////
////   make dev    (or: gleam run -m lustre/dev start playground)

import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import lustre
import lustre/attribute.{attribute as attr, class}
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import playground/dom
import playground/stories
import playground/story.{type Story, type Values}
import ui_system
import ui_system/checkbox
import ui_system/code_block
import ui_system/input
import ui_system/select
import ui_system/slider
import ui_system/theme.{type Mode, type Radius}

pub fn main() -> Nil {
  let _ = ui_system.register_all()
  let app = lustre.application(init, update, view)
  let assert Ok(_) = lustre.start(app, "#app", Nil)
  Nil
}

// MODEL -----------------------------------------------------------------------

pub type Model {
  Model(
    route: Route,
    values: Dict(String, Values),
    mode: Mode,
    radius: Radius,
    backdrop: String,
    log: List(String),
    filter: String,
    copied: Bool,
  )
}

pub type Route {
  Home
  KitchenSink
  StoryPage(String)
}

fn parse_route(hash: String) -> Route {
  case string.replace(hash, "#", "") {
    "/kitchen-sink" -> KitchenSink
    "/" <> id if id != "" -> StoryPage(id)
    _ -> Home
  }
}

fn init(_) -> #(Model, Effect(Msg)) {
  let mode =
    dom.load("mode", "light")
    |> theme.mode_from_name
    |> result.unwrap(theme.Light)
  let radius = case dom.load("radius", "rounded") {
    "square" -> theme.Square
    _ -> theme.Rounded
  }
  let model =
    Model(
      route: parse_route(dom.get_hash()),
      values: dict.new(),
      mode:,
      radius:,
      backdrop: dom.load("backdrop", "plain"),
      log: [],
      filter: "",
      copied: False,
    )
  #(
    model,
    effect.batch([
      apply_theme(mode, radius),
      effect.from(fn(dispatch) {
        dom.on_hash_change(fn(hash) { dispatch(HashChanged(hash)) })
      }),
    ]),
  )
}

fn apply_theme(mode: Mode, radius: Radius) -> Effect(msg) {
  use _ <- effect.from
  dom.set_root_attribute("data-ui-theme", theme.mode_name(mode))
  dom.set_root_attribute("data-ui-radius", radius_name(radius))
}

fn radius_name(radius: Radius) -> String {
  case radius {
    theme.Rounded -> "rounded"
    theme.Square -> "square"
  }
}

// UPDATE ----------------------------------------------------------------------

pub type Msg {
  HashChanged(String)
  SetMode(Mode)
  SetRadius(Radius)
  SetBackdrop(String)
  SetValue(story: String, key: String, value: String)
  ResetStory(String)
  FromPreview(story: String, event: story.Event)
  Filter(String)
  CopyCode(String)
  ClearLog
}

fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    HashChanged(hash) -> #(
      Model(..model, route: parse_route(hash), log: [], copied: False),
      effect.from(fn(_) { dom.scroll_top() }),
    )
    SetMode(mode) -> {
      dom.save("mode", theme.mode_name(mode))
      #(Model(..model, mode:), apply_theme(mode, model.radius))
    }
    SetRadius(radius) -> {
      dom.save("radius", radius_name(radius))
      #(Model(..model, radius:), apply_theme(model.mode, radius))
    }
    SetBackdrop(backdrop) -> {
      dom.save("backdrop", backdrop)
      #(Model(..model, backdrop:), effect.none())
    }
    SetValue(id, key, value) -> #(
      set_value(model, id, key, value),
      effect.none(),
    )
    ResetStory(id) -> #(
      Model(..model, values: dict.delete(model.values, id), log: []),
      effect.none(),
    )
    FromPreview(id, story.Set(key, value)) -> #(
      set_value(model, id, key, value),
      effect.none(),
    )
    FromPreview(_, story.Log(line)) -> #(add_log(model, line), effect.none())
    Filter(filter) -> #(Model(..model, filter:), effect.none())
    CopyCode(_) -> #(add_log(model, "copied the code"), effect.none())
    ClearLog -> #(Model(..model, log: []), effect.none())
  }
}

fn set_value(model: Model, id: String, key: String, value: String) -> Model {
  let current = dict.get(model.values, id) |> result.unwrap(dict.new())
  Model(
    ..model,
    values: dict.insert(model.values, id, dict.insert(current, key, value)),
    copied: False,
  )
}

fn add_log(model: Model, line: String) -> Model {
  Model(..model, log: list.take([line, ..model.log], 30))
}

fn values_for(model: Model, story: Story) -> Values {
  let set = dict.get(model.values, story.id) |> result.unwrap(dict.new())
  story.defaults(story)
  |> dict.merge(set)
  |> dict.insert("$mode", theme.mode_name(model.mode))
  |> dict.insert("$radius", radius_name(model.radius))
}

// VIEW ------------------------------------------------------------------------

fn view(model: Model) -> Element(Msg) {
  html.div([class("pg-shell")], [
    view_header(model),
    view_sidebar(model),
    html.main([class("pg-main")], [
      case model.route {
        Home -> view_home()
        KitchenSink -> view_kitchen_sink(model)
        StoryPage(id) ->
          case list.find(stories.all(), fn(s) { s.id == id }) {
            Ok(story) -> view_story(model, story)
            Error(Nil) -> view_missing(id)
          }
      },
    ]),
  ])
}

fn view_header(model: Model) -> Element(Msg) {
  html.header([class("pg-header")], [
    html.a([class("pg-brand"), attribute.href("#/")], [
      html.span([class("pg-brand-mark")], []),
      html.text("ui_system"),
      html.span([class("pg-brand-tag")], [html.text("playground")]),
    ]),
    html.div([class("pg-header-tools")], [
      segmented(
        "Theme",
        list.map(theme.modes, fn(mode) {
          #(theme.mode_name(mode), mode == model.mode, SetMode(mode))
        }),
      ),
      segmented("Corners", [
        #("rounded", model.radius == theme.Rounded, SetRadius(theme.Rounded)),
        #("square", model.radius == theme.Square, SetRadius(theme.Square)),
      ]),
      segmented(
        "Backdrop",
        list.map(["plain", "surface", "grid"], fn(name) {
          #(name, name == model.backdrop, SetBackdrop(name))
        }),
      ),
    ]),
  ])
}

fn segmented(
  label: String,
  options: List(#(String, Bool, Msg)),
) -> Element(Msg) {
  html.div(
    [class("pg-seg"), attribute.role("group"), attribute.aria_label(label)],
    [
      html.span([class("pg-seg-label")], [html.text(label)]),
      ..list.map(options, fn(option) {
        let #(name, active, msg) = option
        html.button(
          [
            class("pg-seg-item"),
            attribute.aria_pressed(bool_string(active)),
            event.on_click(msg),
          ],
          [html.text(name)],
        )
      })
    ],
  )
}

fn bool_string(value: Bool) -> String {
  case value {
    True -> "true"
    False -> "false"
  }
}

fn view_sidebar(model: Model) -> Element(Msg) {
  let all = stories.all()
  let filter = string.lowercase(model.filter)
  let matches = fn(s: Story) {
    filter == "" || string.contains(string.lowercase(s.title), filter)
  }
  let current = case model.route {
    StoryPage(id) -> id
    KitchenSink -> "kitchen-sink"
    Home -> ""
  }
  html.nav([class("pg-sidebar"), attribute.aria_label("Elements")], [
    html.input([
      class("pg-filter"),
      attribute.type_("search"),
      attribute.placeholder("Filter elements"),
      attribute.value(model.filter),
      event.on_input(Filter),
    ]),
    nav_link("kitchen-sink", "Kitchen sink", current),
    ..list.filter_map(story.groups, fn(group) {
      case list.filter(all, fn(s) { s.group == group && matches(s) }) {
        [] -> Error(Nil)
        items ->
          Ok(
            html.section([class("pg-nav-group")], [
              html.h2([class("pg-eyebrow")], [
                html.text(story.group_name(group)),
              ]),
              html.ul(
                [],
                list.map(items, fn(s) {
                  html.li([], [nav_link(s.id, s.title, current)])
                }),
              ),
            ]),
          )
      }
    })
  ])
}

fn nav_link(id: String, title: String, current: String) -> Element(Msg) {
  html.a(
    [
      class("pg-nav-link"),
      attribute.href("#/" <> id),
      case id == current {
        True -> attribute.aria_current("page")
        False -> attribute.none()
      },
    ],
    [html.text(title)],
  )
}

fn view_home() -> Element(Msg) {
  let all = stories.all()
  html.div([class("pg-page")], [
    html.p([class("pg-eyebrow")], [html.text("Gleam · Lustre · design system")]),
    html.h1([class("pg-title")], [html.text("ui_system")]),
    html.p([class("pg-lede")], [
      html.text(
        "Every lustre_ui element, restyled with Bluesky's palette and ergonomics and TypeSafe's precision: borders over shadows, one accent for the decision, and visible focus everywhere. Pick an element on the left, change its controls, and copy the Gleam code.",
      ),
    ]),
    html.div(
      [class("pg-group-grid")],
      list.filter_map(story.groups, fn(group) {
        case list.filter(all, fn(s) { s.group == group }) {
          [] -> Error(Nil)
          [first, ..] as items ->
            Ok(
              html.a(
                [class("pg-group-card"), attribute.href("#/" <> first.id)],
                [
                  html.span([class("pg-eyebrow")], [
                    html.text(story.group_name(group)),
                  ]),
                  html.span([class("pg-group-count")], [
                    html.text(int.to_string(list.length(items))),
                  ]),
                  html.span([class("pg-group-list")], [
                    html.text(
                      items |> list.map(fn(s) { s.title }) |> string.join(", "),
                    ),
                  ]),
                ],
              ),
            )
        }
      }),
    ),
  ])
}

fn view_kitchen_sink(model: Model) -> Element(Msg) {
  html.div([class("pg-page")], [
    html.p([class("pg-eyebrow")], [html.text("Everything at once")]),
    html.h1([class("pg-title")], [html.text("Kitchen sink")]),
    html.div(
      [class("pg-sink")],
      stories.all()
        |> list.filter(fn(s) { s.group != story.Foundations })
        |> list.map(fn(s) {
          html.section([class("pg-sink-item")], [
            html.a([class("pg-sink-title"), attribute.href("#/" <> s.id)], [
              html.text(s.title),
            ]),
            html.div(
              [class("pg-sink-preview"), attr("data-backdrop", model.backdrop)],
              [
                s.render(values_for(model, s))
                |> element.map(FromPreview(s.id, _)),
              ],
            ),
          ])
        }),
    ),
  ])
}

fn view_missing(id: String) -> Element(Msg) {
  html.div([class("pg-page")], [
    html.h1([class("pg-title")], [html.text("No element called " <> id)]),
    html.p([], [
      html.a([attribute.href("#/")], [html.text("Back to the start")]),
    ]),
  ])
}

fn view_story(model: Model, s: Story) -> Element(Msg) {
  let values = values_for(model, s)
  let code = s.code(values)
  html.article([class("pg-page")], [
    html.p([class("pg-eyebrow")], [
      html.text(story.group_name(s.group) <> " · from " <> s.origin),
    ]),
    html.h1([class("pg-title")], [html.text(s.title)]),
    html.p([class("pg-lede")], [html.text(s.summary)]),
    html.div([class("pg-workbench")], [
      html.section(
        [
          class("pg-preview"),
          attr("data-backdrop", model.backdrop),
          attribute.aria_label("Preview"),
        ],
        [s.render(values) |> element.map(FromPreview(s.id, _))],
      ),
      view_controls(s, values),
    ]),
    code_block.new(code)
      |> code_block.language("gleam")
      |> code_block.filename("Gleam")
      |> code_block.view([
        class("pg-code-block"),
        code_block.on_copy(fn(_) { CopyCode(code) }),
      ]),
    html.section([class("pg-log")], [
      html.div([class("pg-code-bar")], [
        html.span([class("pg-eyebrow")], [html.text("Events")]),
        html.button([class("pg-copy"), event.on_click(ClearLog)], [
          html.text("Clear"),
        ]),
      ]),
      case model.log {
        [] ->
          html.p([class("pg-log-empty")], [
            html.text("Interact with the preview; its events show up here."),
          ])
        lines ->
          html.ol(
            [],
            list.map(lines, fn(line) { html.li([], [html.text(line)]) }),
          )
      },
    ]),
  ])
}

fn view_controls(s: Story, values: Values) -> Element(Msg) {
  html.aside([class("pg-controls"), attribute.aria_label("Controls")], [
    html.div([class("pg-controls-head")], [
      html.span([class("pg-eyebrow")], [html.text("Controls")]),
      html.button([class("pg-copy"), event.on_click(ResetStory(s.id))], [
        html.text("Reset"),
      ]),
    ]),
    case s.controls {
      [] -> html.p([class("pg-log-empty")], [html.text("Nothing to change.")])
      controls ->
        html.div(
          [class("pg-control-list")],
          list.map(controls, fn(pair) { view_control(s.id, pair.0, values) }),
        )
    },
  ])
}

fn view_control(
  id: String,
  control: story.Control,
  values: Values,
) -> Element(Msg) {
  let value = story.get(values, control.key)
  let set = fn(v) { SetValue(id, control.key, v) }
  let input_id = "ctl-" <> id <> "-" <> control.key
  case control {
    story.Select(label:, options:, ..) if options != [] ->
      html.div([class("pg-control")], [
        html.span([class("pg-control-label")], [html.text(label)]),
        case list.length(options) > 6 {
          True ->
            select.select(
              [
                select.small(),
                attribute.aria_label(label),
                event.on_change(set),
              ],
              list.map(options, fn(option) {
                select.option(option, option, selected: option == value)
              }),
            )
          False ->
            html.div(
              [
                class("pg-chips"),
                attribute.role("group"),
                attribute.aria_label(label),
              ],
              list.map(options, fn(option) {
                html.button(
                  [
                    class("pg-chip"),
                    attribute.aria_pressed(bool_string(option == value)),
                    event.on_click(set(option)),
                  ],
                  [html.text(option)],
                )
              }),
            )
        },
      ])
    story.Select(label:, ..) -> html.text(label)
    story.Check(label:, ..) ->
      html.div([class("pg-control")], [
        checkbox.with_label(
          [
            checkbox.small(),
            attribute.checked(value == "true"),
            event.on_check(fn(checked) { set(bool_string(checked)) }),
          ],
          [html.text(label)],
        ),
      ])
    story.Text(label:, ..) ->
      html.div([class("pg-control")], [
        html.label([class("pg-control-label"), attribute.for(input_id)], [
          html.text(label),
        ]),
        input.input([
          input.small(),
          attribute.id(input_id),
          attribute.value(value),
          event.on_input(set),
        ]),
      ])
    story.Range(label:, min:, max:, step:, ..) ->
      html.div([class("pg-control")], [
        html.label([class("pg-control-label"), attribute.for(input_id)], [
          html.text(label),
          html.span([class("pg-range-value")], [html.text(value)]),
        ]),
        slider.slider([
          attribute.id(input_id),
          slider.min(min),
          slider.max(max),
          slider.step(step),
          attribute.value(value),
          slider.fill(story.int(values, control.key), min:, max:),
          event.on_input(set),
        ]),
      ])
  }
}
