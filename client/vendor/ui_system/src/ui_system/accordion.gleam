//// Accordion: a stack of headers that each show and hide a panel
//// (WAI-ARIA accordion pattern). It is a custom element, `<lustre-ui-accordion>`:
//// call `register()` once in the browser before use.
////
//// ```gleam
//// accordion.accordion([accordion.on_change(UserOpened)], [
////   accordion.item(value: "shipping", label: "Shipping", content: [
////     html.p([], [html.text("Ships in two days.")]),
////   ]),
////   accordion.item(value: "returns", label: "Returns", content: returns()),
//// ])
//// ```
////
//// Headers are `<button>`s inside `<h3>`s with `aria-expanded` and
//// `aria-controls`; panels are `role="region"`. Enter and Space toggle,
//// ArrowUp / ArrowDown move between headers (wrapping), Home / End jump to
//// the first / last. Each item's content is rendered in your light DOM and
//// slotted into its panel, so it keeps your styles and event handlers.
////
//// Modes: `at_most_one()` (default), `exactly_one()`, `multi()`. Controlled:
//// pass `value(model.open)` and update it from `on_change`.
////
//// Styling parts: `item`, `trigger`, `chevron`, `panel`, `content`. The
//// lustre_ui CSS-variable setters (`padding`, `border`, `text`, ...) set
//// `--padding-x`, `--padding-y`, `--border`, `--border-focus`,
//// `--border-width` and `--text` on the element.

import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import lustre
import lustre/attribute.{type Attribute, attribute, class}
import lustre/component
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import ui_system/internal/disclosure_attr
import ui_system/internal/disclosure_dom
import ui_system/internal/disclosure_icon
import ui_system/internal/disclosure_keys

/// The custom element's tag name: `"lustre-ui-accordion"`.
pub const name = "lustre-ui-accordion"

/// The old name of `name`.
@deprecated("Use `name`")
pub const tag = name

/// Define `<lustre-ui-accordion>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(app(), name)
  }
}

// CONSTRUCTORS ----------------------------------------------------------------

/// One header and its panel.
pub opaque type Item(msg) {
  Item(value: String, label: String, content: List(Element(msg)))
}

/// An item. `value` identifies it in `value`, `default_value` and
/// `on_change`, so keep it unique within the accordion.
pub fn item(
  value value: String,
  label label: String,
  content content: List(Element(msg)),
) -> Item(msg) {
  Item(value:, label:, content:)
}

/// A `<lustre-ui-accordion>` holding the given items.
pub fn accordion(
  attributes: List(Attribute(msg)),
  items: List(Item(msg)),
) -> Element(msg) {
  element.element(
    name,
    [attribute("items", encode_items(items)), ..attributes],
    list.map(items, fn(item) {
      html.div([component.slot(slot_name(item.value))], item.content)
    }),
  )
}

fn encode_items(items: List(Item(msg))) -> String {
  json.array(items, fn(item) {
    json.object([
      #("value", json.string(item.value)),
      #("label", json.string(item.label)),
    ])
  })
  |> json.to_string
}

fn slot_name(value: String) -> String {
  "panel-" <> value
}

// ATTRIBUTES ------------------------------------------------------------------

/// At most one panel open: opening one closes the others, and the open one
/// can be closed. The default.
pub fn at_most_one() -> Attribute(msg) {
  attribute("mode", "at-most-one")
}

/// Exactly one panel open: the open header cannot be closed (it is marked
/// `aria-disabled`), and the first item opens if nothing else is.
pub fn exactly_one() -> Attribute(msg) {
  attribute("mode", "exactly-one")
}

/// Any number of panels open at once.
pub fn multi() -> Attribute(msg) {
  attribute("mode", "multi")
}

/// Control which items are open from your model. Pair it with `on_change`.
pub fn value(open: List(String)) -> Attribute(msg) {
  attribute("value", disclosure_attr.encode_list(open))
}

/// The items open at first when uncontrolled.
pub fn default_value(open: List(String)) -> Attribute(msg) {
  attribute("default-value", disclosure_attr.encode_list(open))
}

/// The heading level wrapping each header button: 3 (`<h3>`) by default.
/// Pick the level that fits the page outline.
pub fn heading_level(level: Int) -> Attribute(msg) {
  attribute("level", int.to_string(int.clamp(level, 1, 6)))
}

/// Fires with the open items' values when the user opens or closes one.
pub fn on_change(handler: fn(List(String)) -> msg) -> Attribute(msg) {
  event.on(
    "change",
    disclosure_dom.own_detail(decode.list(decode.string)) |> decode.map(handler),
  )
}

// CSS VARIABLES ---------------------------------------------------------------

/// Set both `--padding-x` and `--padding-y`: the space around each header's
/// label and inside each panel.
pub fn padding(x x: String, y y: String) -> Attribute(msg) {
  attribute.styles([#("--padding-x", x), #("--padding-y", y)])
}

/// Set `--padding-x`, the space at the start and end of headers and panels.
/// Default `var(--ui-space-lg)`.
pub fn padding_x(value: String) -> Attribute(msg) {
  attribute.style("--padding-x", value)
}

/// Set `--padding-y`, the space above and below each header's label and
/// below each panel. Default `var(--ui-space-md)`.
pub fn padding_y(value: String) -> Attribute(msg) {
  attribute.style("--padding-y", value)
}

/// Set `--border`, the colour of the rules between items. Default
/// `var(--ui-border)`.
pub fn border(value: String) -> Attribute(msg) {
  attribute.style("--border", value)
}

/// Set `--border-focus`, the colour of a focused header's ring. Default
/// `var(--ui-focus)`.
pub fn border_focus(value: String) -> Attribute(msg) {
  attribute.style("--border-focus", value)
}

/// Set `--border-width`, the thickness of the rules between items. Default
/// `1px`.
pub fn border_width(value: String) -> Attribute(msg) {
  attribute.style("--border-width", value)
}

/// Set `--text`, the colour of the header labels. Default `var(--ui-ink)`.
pub fn text(value: String) -> Attribute(msg) {
  attribute.style("--text", value)
}

// COMPONENT -------------------------------------------------------------------

@internal
pub type Mode {
  AtMostOne
  ExactlyOne
  Multi
}

@internal
pub type Info {
  Info(value: String, label: String)
}

@internal
pub type Model {
  Model(
    items: List(Info),
    mode: Mode,
    open: List(String),
    controlled: Bool,
    level: Int,
  )
}

@internal
pub type Msg {
  ParentSetItems(List(Info))
  ParentSetMode(Mode)
  /// `Some` controls the open items; `None` (attribute removed) hands them
  /// back to the element.
  ParentSetValue(Option(List(String)))
  ParentSetDefault(List(String))
  ParentSetLevel(Int)
  UserToggled(String)
  UserNavigated(from: Int, move: disclosure_keys.Move)
}

@internal
pub fn app() -> lustre.App(Nil, Model, Msg) {
  lustre.component(init, update, view, [
    component.on_attribute_change("items", fn(value) {
      json.parse(value, decode.list(info_decoder()))
      |> result.replace_error(Nil)
      |> result.map(ParentSetItems)
    }),
    component.on_attribute_change("mode", fn(value) {
      Ok(
        ParentSetMode(case value {
          "exactly-one" -> ExactlyOne
          "multi" -> Multi
          _ -> AtMostOne
        }),
      )
    }),
    component.on_attribute_change("value", fn(value) {
      Ok(ParentSetValue(option.from_result(disclosure_attr.decode_list(value))))
    }),
    // A removed `default-value` arrives as "" and is ignored.
    component.on_attribute_change("default-value", fn(value) {
      disclosure_attr.decode_list(value) |> result.map(ParentSetDefault)
    }),
    component.on_attribute_change("level", fn(value) {
      int.parse(value) |> result.map(ParentSetLevel)
    }),
  ])
}

fn info_decoder() -> decode.Decoder(Info) {
  use value <- decode.field("value", decode.string)
  use label <- decode.field("label", decode.string)
  decode.success(Info(value:, label:))
}

@internal
pub fn init(_: Nil) -> #(Model, Effect(Msg)) {
  #(
    Model(items: [], mode: AtMostOne, open: [], controlled: False, level: 3),
    effect.none(),
  )
}

@internal
pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ParentSetItems(items) -> #(
      ensure_one(Model(..model, items:)),
      effect.none(),
    )
    ParentSetMode(mode) -> #(ensure_one(Model(..model, mode:)), effect.none())
    ParentSetValue(Some(open)) -> #(
      Model(..model, open:, controlled: True),
      effect.none(),
    )
    ParentSetValue(None) -> #(
      ensure_one(Model(..model, controlled: False)),
      effect.none(),
    )
    ParentSetDefault(_) if model.controlled -> #(model, effect.none())
    ParentSetDefault(open) -> #(
      ensure_one(Model(..model, open:)),
      effect.none(),
    )
    ParentSetLevel(level) -> #(Model(..model, level:), effect.none())

    UserToggled(value) -> {
      let next = toggle(model.mode, model.open, value)
      case next == model.open, model.controlled {
        True, _ -> #(model, effect.none())
        False, True -> #(model, emit(next))
        False, False -> #(Model(..model, open: next), emit(next))
      }
    }

    UserNavigated(from:, move:) -> {
      let index =
        disclosure_keys.step(from, list.length(model.items), move, True)
      #(model, disclosure_dom.focus("#" <> header_id(index)))
    }
  }
}

fn emit(open: List(String)) -> Effect(Msg) {
  event.emit("change", json.array(open, json.string))
}

/// The open items after the user toggles `value`.
@internal
pub fn toggle(mode: Mode, open: List(String), value: String) -> List(String) {
  let is_open = list.contains(open, value)
  case mode, is_open {
    Multi, _ -> disclosure_attr.toggle_in(open, value)
    AtMostOne, True -> []
    AtMostOne, False -> [value]
    ExactlyOne, True -> open
    ExactlyOne, False -> [value]
  }
}

/// In exactly-one mode an uncontrolled accordion opens its first item when
/// none of its items is open.
fn ensure_one(model: Model) -> Model {
  let any_open =
    list.any(model.items, fn(info) { list.contains(model.open, info.value) })
  case model.mode, model.controlled, any_open, model.items {
    ExactlyOne, False, False, [first, ..] -> Model(..model, open: [first.value])
    _, _, _, _ -> model
  }
}

fn header_id(index: Int) -> String {
  "header-" <> int.to_string(index)
}

fn panel_id(index: Int) -> String {
  "panel-" <> int.to_string(index)
}

@internal
pub fn view(model: Model) -> Element(Msg) {
  html.div(
    [class("ui-accordion-root")],
    list.index_map(model.items, fn(info, index) {
      view_item(model, info, index)
    }),
  )
}

fn view_item(model: Model, info: Info, index: Int) -> Element(Msg) {
  let is_open = list.contains(model.open, info.value)
  let state = case is_open {
    True -> "open"
    False -> "closed"
  }
  let locked = is_open && model.mode == ExactlyOne
  let heading = fn(attributes, children) {
    element.element("h" <> int.to_string(model.level), attributes, children)
  }

  html.div(
    [
      class("ui-accordion-item"),
      component.part("item"),
      attribute.data("state", state),
    ],
    [
      heading([class("ui-accordion-heading")], [
        html.button(
          [
            class("ui-accordion-trigger"),
            component.part("trigger"),
            attribute.type_("button"),
            attribute.id(header_id(index)),
            attribute.aria_expanded(is_open),
            attribute.aria_controls(panel_id(index)),
            case locked {
              True -> attribute.aria_disabled(True)
              False -> attribute.none()
            },
            event.on_click(UserToggled(info.value)),
            disclosure_keys.on_navigate(disclosure_keys.Vertical, fn(move) {
              UserNavigated(from: index, move:)
            }),
          ],
          [
            html.span([class("ui-accordion-label")], [html.text(info.label)]),
            disclosure_icon.chevron([
              class("ui-accordion-chevron"),
              component.part("chevron"),
            ]),
          ],
        ),
      ]),
      html.div(
        [
          class("ui-accordion-panel"),
          component.part("panel"),
          attribute.id(panel_id(index)),
          attribute.role("region"),
          attribute.aria_labelledby(header_id(index)),
          attribute.data("state", state),
        ],
        [
          html.div([class("ui-accordion-clip")], [
            html.div(
              [class("ui-accordion-content"), component.part("content")],
              [
                component.named_slot(slot_name(info.value), [], []),
              ],
            ),
          ]),
        ],
      ),
    ],
  )
}
