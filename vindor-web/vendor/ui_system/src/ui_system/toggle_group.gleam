//// Toggle group: a segmented row of toggle buttons where one (`single()`,
//// the default) or several (`multiple()`) can be pressed. It is a custom
//// element, `<lustre-ui-toggle-group>`: call `register()` once in the browser
//// before use.
////
//// ```gleam
//// toggle_group.toggle_group(
////   [toggle_group.label("Text alignment"), toggle_group.on_change(UserAligned)],
////   [
////     toggle_group.item(value: "left", label: "Left"),
////     toggle_group.item(value: "center", label: "Center"),
////     toggle_group.item(value: "right", label: "Right"),
////   ],
//// )
//// ```
////
//// **Semantics.** Items are toggle buttons with `aria-pressed` inside
//// `role="group"`, in both modes, with the APG toolbar's keyboard model: the
//// group is one tab stop (roving tabindex), arrow keys move focus (Left /
//// Right, or Up / Down when `vertical()`; wrapping unless `loop(False)`),
//// Home / End jump to the ends, and Enter or Space presses. We chose
//// `aria-pressed` over a radio group for `single()` because radio
//// semantics would make the arrow keys change the selection and would rule
//// out pressing the selected item again to clear it. Use `required()` to
//// keep one item pressed at all times.
////
//// Controlled: pass `value(model.pressed)` and update it from `on_change`.
////
//// Styling parts: `group`, `item`.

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
import ui_system/internal/disclosure_keys

/// The custom element's tag name: `"lustre-ui-toggle-group"`.
pub const name = "lustre-ui-toggle-group"

/// The old name of `name`.
@deprecated("Use `name`")
pub const tag = name

/// Define `<lustre-ui-toggle-group>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(app(), name)
  }
}

// CONSTRUCTORS ----------------------------------------------------------------

/// One toggle in the group.
pub opaque type Item {
  Item(value: String, label: String)
}

/// A toggle. `value` identifies it in `value`, `default_value` and
/// `on_change`, so keep it unique within the group.
pub fn item(value value: String, label label: String) -> Item {
  Item(value:, label:)
}

/// A `<lustre-ui-toggle-group>` holding the given toggles.
pub fn toggle_group(
  attributes: List(Attribute(msg)),
  items: List(Item),
) -> Element(msg) {
  element.element(
    name,
    [attribute("items", encode_items(items)), ..attributes],
    [],
  )
}

/// A group whose labels are elements rendered in your light DOM and slotted
/// into the toggles (each item's label text is the fallback). Behind
/// `toggle.group`.
@internal
pub fn with_content(
  attributes: List(Attribute(msg)),
  items: List(#(Item, List(Attribute(msg)), List(Element(msg)))),
) -> Element(msg) {
  element.element(
    name,
    [
      attribute("items", encode_items(list.map(items, fn(item) { item.0 }))),
      ..attributes
    ],
    list.map(items, fn(item) {
      html.span(
        [component.slot(label_slot({ item.0 }.value)), ..item.1],
        item.2,
      )
    }),
  )
}

fn label_slot(value: String) -> String {
  "item-" <> value
}

fn encode_items(items: List(Item)) -> String {
  json.array(items, fn(item) {
    json.object([
      #("value", json.string(item.value)),
      #("label", json.string(item.label)),
    ])
  })
  |> json.to_string
}

// ATTRIBUTES ------------------------------------------------------------------

/// At most one toggle pressed: pressing one releases the others. The
/// default.
pub fn single() -> Attribute(msg) {
  attribute("type", "single")
}

/// Any number of toggles pressed.
pub fn multiple() -> Attribute(msg) {
  attribute("type", "multiple")
}

/// Never let the last pressed toggle be released, so one is always pressed
/// (a segmented control). Pair it with a `value` or `default_value`.
pub fn required() -> Attribute(msg) {
  attribute("required", "true")
}

/// Toggles in a row, moved through with ArrowLeft / ArrowRight. The
/// default.
pub fn horizontal() -> Attribute(msg) {
  attribute("orientation", "horizontal")
}

/// Toggles in a column, moved through with ArrowUp / ArrowDown.
pub fn vertical() -> Attribute(msg) {
  attribute("orientation", "vertical")
}

/// Whether the arrow keys wrap from the last toggle to the first and back.
/// On by default.
pub fn loop(wraps: Bool) -> Attribute(msg) {
  attribute("loop", disclosure_attr.encode_bool(wraps))
}

/// The group's accessible name (`aria-label`).
pub fn label(text: String) -> Attribute(msg) {
  attribute("label", text)
}

/// Shorter toggles.
pub fn small() -> Attribute(msg) {
  class("ui-toggle-group-small")
}

/// Stretch the toggles to share the full width.
pub fn full_width() -> Attribute(msg) {
  class("ui-toggle-group-full")
}

/// Control the pressed toggles from your model. Pair it with `on_change`.
pub fn value(pressed: List(String)) -> Attribute(msg) {
  attribute("value", disclosure_attr.encode_list(pressed))
}

/// The toggles pressed at first when uncontrolled.
pub fn default_value(pressed: List(String)) -> Attribute(msg) {
  attribute("default-value", disclosure_attr.encode_list(pressed))
}

/// Fires with the pressed toggles' values when the user presses or releases
/// one. In `single()` mode the list has at most one value.
pub fn on_change(handler: fn(List(String)) -> msg) -> Attribute(msg) {
  event.on(
    "change",
    disclosure_dom.own_detail(decode.list(decode.string)) |> decode.map(handler),
  )
}

// COMPONENT -------------------------------------------------------------------

@internal
pub type Info {
  Info(value: String, label: String)
}

@internal
pub type Model {
  Model(
    items: List(Info),
    multiple: Bool,
    required: Bool,
    vertical: Bool,
    loop: Bool,
    label: String,
    value: List(String),
    controlled: Bool,
    /// The toggle that last had focus: it keeps the tab stop.
    focused: Option(Int),
  )
}

@internal
pub type Msg {
  ParentSetItems(List(Info))
  ParentSetMultiple(Bool)
  ParentSetRequired(Bool)
  ParentSetVertical(Bool)
  ParentSetLoop(Bool)
  ParentSetLabel(String)
  /// `Some` controls the pressed toggles; `None` (attribute removed) hands
  /// them back to the element.
  ParentSetValue(Option(List(String)))
  ParentSetDefault(List(String))
  UserToggled(String)
  UserFocused(Int)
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
    component.on_attribute_change("type", fn(value) {
      Ok(ParentSetMultiple(value == "multiple"))
    }),
    component.on_attribute_change("required", fn(value) {
      // A removed attribute arrives as "", so only "true" counts.
      Ok(ParentSetRequired(value == "true"))
    }),
    component.on_attribute_change("orientation", fn(value) {
      Ok(ParentSetVertical(value == "vertical"))
    }),
    component.on_attribute_change("loop", fn(value) {
      Ok(ParentSetLoop(value != "false"))
    }),
    component.on_attribute_change("label", fn(value) {
      Ok(ParentSetLabel(value))
    }),
    component.on_attribute_change("value", fn(value) {
      Ok(ParentSetValue(option.from_result(disclosure_attr.decode_list(value))))
    }),
    // A removed `default-value` arrives as "" and is ignored.
    component.on_attribute_change("default-value", fn(value) {
      disclosure_attr.decode_list(value) |> result.map(ParentSetDefault)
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
    Model(
      items: [],
      multiple: False,
      required: False,
      vertical: False,
      loop: True,
      label: "",
      value: [],
      controlled: False,
      focused: None,
    ),
    effect.none(),
  )
}

@internal
pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ParentSetItems(items) -> #(Model(..model, items:), effect.none())
    ParentSetMultiple(multiple) -> #(Model(..model, multiple:), effect.none())
    ParentSetRequired(required) -> #(Model(..model, required:), effect.none())
    ParentSetVertical(vertical) -> #(Model(..model, vertical:), effect.none())
    ParentSetLoop(loop) -> #(Model(..model, loop:), effect.none())
    ParentSetLabel(label) -> #(Model(..model, label:), effect.none())
    ParentSetValue(Some(value)) -> #(
      Model(..model, value:, controlled: True),
      effect.none(),
    )
    ParentSetValue(None) -> #(Model(..model, controlled: False), effect.none())
    ParentSetDefault(_) if model.controlled -> #(model, effect.none())
    ParentSetDefault(value) -> #(Model(..model, value:), effect.none())

    UserFocused(index) -> #(Model(..model, focused: Some(index)), effect.none())

    UserToggled(item) -> {
      let next = toggle(model, item)
      let emit = event.emit("change", json.array(next, json.string))
      case next == model.value, model.controlled {
        True, _ -> #(model, effect.none())
        False, True -> #(model, emit)
        False, False -> #(Model(..model, value: next), emit)
      }
    }

    UserNavigated(from:, move:) -> {
      let index =
        disclosure_keys.step(from, list.length(model.items), move, model.loop)
      #(
        Model(..model, focused: Some(index)),
        disclosure_dom.focus("#" <> item_id(index)),
      )
    }
  }
}

/// The pressed toggles after the user presses `item`.
@internal
pub fn toggle(model: Model, item: String) -> List(String) {
  let is_pressed = list.contains(model.value, item)
  case model.multiple, is_pressed, model.required {
    True, True, True ->
      case list.filter(model.value, fn(v) { v != item }) {
        [] -> model.value
        rest -> rest
      }
    True, _, _ -> disclosure_attr.toggle_in(model.value, item)
    False, True, True -> model.value
    False, True, False -> []
    False, False, _ -> [item]
  }
}

/// The index of the one toggle in the tab order: the last one focused, or
/// else the first pressed one, or else the first.
@internal
pub fn tab_stop(model: Model) -> Int {
  let count = list.length(model.items)
  case model.focused {
    Some(index) if index < count -> index
    _ ->
      model.items
      |> list.index_map(fn(info, index) { #(info, index) })
      |> list.find(fn(pair) { list.contains(model.value, { pair.0 }.value) })
      |> result.map(fn(pair) { pair.1 })
      |> result.unwrap(0)
  }
}

fn item_id(index: Int) -> String {
  "item-" <> int.to_string(index)
}

@internal
pub fn view(model: Model) -> Element(Msg) {
  let stop = tab_stop(model)
  let keys = case model.vertical {
    True -> disclosure_keys.Vertical
    False -> disclosure_keys.Horizontal
  }
  html.div(
    [
      class("ui-toggle-group-root"),
      component.part("group"),
      attribute.role("group"),
      attribute.data("orientation", case model.vertical {
        True -> "vertical"
        False -> "horizontal"
      }),
      case model.label {
        "" -> attribute.none()
        label -> attribute.aria_label(label)
      },
    ],
    list.index_map(model.items, fn(info, index) {
      let pressed = list.contains(model.value, info.value)
      html.button(
        [
          class("ui-toggle-group-item"),
          component.part("item"),
          attribute.type_("button"),
          attribute.id(item_id(index)),
          attribute.aria_pressed(case pressed {
            True -> "true"
            False -> "false"
          }),
          attribute.tabindex(case index == stop {
            True -> 0
            False -> -1
          }),
          event.on_click(UserToggled(info.value)),
          event.on_focus(UserFocused(index)),
          disclosure_keys.on_navigate(keys, fn(move) {
            UserNavigated(from: index, move:)
          }),
        ],
        [
          component.named_slot(label_slot(info.value), [], [
            html.text(info.label),
          ]),
        ],
      )
    }),
  )
}
