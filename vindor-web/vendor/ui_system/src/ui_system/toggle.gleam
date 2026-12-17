//// Toggle: a button that stays pressed (WAI-ARIA button pattern with
//// `aria-pressed`), and a group of them where one is pressed at a time.
////
//// Three ways to use it:
////
//// - `toggle(pressed, attributes, children)`: a plain `<button>`; you own
////   the state.
//// - `view(attributes, children)`: lustre_ui's `<lustre-ui-toggle>` custom
////   element, controlled with `pressed` or uncontrolled with
////   `default_pressed`, reporting presses through `on_press`.
//// - `group(attributes, items)`: lustre_ui's toggle group, one item pressed
////   at a time (`selected`, `on_selected_change`). It renders a
////   `ui_system/toggle_group` element.
////
//// ```gleam
//// toggle.toggle(model.bold, [event.on_click(UserToggledBold)], [
////   html.text("Bold"),
//// ])
////
//// toggle.view([toggle.pressed(model.bold), toggle.on_press(UserSetBold)], [
////   html.text("Bold"),
//// ])
////
//// toggle.group([toggle.selected(model.align), toggle.on_selected_change(UserAligned)], [
////   toggle.item("left", [], [html.text("Left")]),
////   toggle.item("right", [], [html.text("Right")]),
//// ])
//// ```
////
//// It looks like a ghost button at rest; pressed, it takes the accent's soft
//// fill and ink, since a pressed toggle is "the decision". Keep the label
//// the same in both states: `aria-pressed` already says which one it is.
////
//// Variants: ghost (default), `soft`, `outline`. Sizes: `small`, `medium`
//// (default), `large`, plus `icon` for a square icon-only toggle. Call
//// `register()` once in the browser before using `view` or `group`.

import gleam/dynamic/decode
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
import ui_system/internal/toggle_dom
import ui_system/toggle_group

/// A `<button type="button" aria-pressed>`. The first argument is whether
/// it is pressed: `toggle(model.bold, attributes, children)`.
pub fn toggle(
  pressed pressed: Bool,
  attributes attributes: List(Attribute(msg)),
  children children: List(Element(msg)),
) -> Element(msg) {
  html.button(
    [
      class("ui-toggle"),
      attribute.type_("button"),
      attribute.aria_pressed(case pressed {
        True -> "true"
        False -> "false"
      }),
      ..attributes
    ],
    children,
  )
}

// VARIANTS --------------------------------------------------------------------

// CUSTOM ELEMENT --------------------------------------------------------------

/// The custom element's tag name: `"lustre-ui-toggle"`.
pub const name = "lustre-ui-toggle"

/// Define `<lustre-ui-toggle>` and the toggle group element. Safe to call
/// more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  use _ <- result.try(toggle_group.register())
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(app(), name)
  }
}

/// A `<lustre-ui-toggle>`: the element itself is the button
/// (`role="button"`, `aria-pressed`, one tab stop). Controlled with
/// `pressed`, or uncontrolled with `default_pressed`. It is
/// form-associated: when pressed it submits its `value` ("on" by default).
pub fn view(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element.element(name, [class("ui-toggle"), ..attributes], children)
}

/// Control whether a `view` toggle is pressed (the `pressed` property).
/// Pair it with `on_press`.
pub fn pressed(value: Bool) -> Attribute(msg) {
  attribute.property("pressed", json.bool(value))
}

/// Whether an uncontrolled `view` toggle starts pressed.
pub fn default_pressed(value: Bool) -> Attribute(msg) {
  case value {
    True -> attribute("pressed", "")
    False -> attribute.none()
  }
}

/// The value a pressed `view` toggle submits with its form.
pub fn value(value: String) -> Attribute(msg) {
  attribute("value", value)
}

/// Fires with the state the user asked for when they press a `view` toggle
/// (the `toggle:press` event).
pub fn on_press(handler: fn(Bool) -> msg) -> Attribute(msg) {
  event.on(press_event, {
    use pressed <- decode.field("detail", decode.bool)
    decode.success(handler(pressed))
  })
}

const press_event = "toggle:press"

// GROUP -----------------------------------------------------------------------

/// One toggle in a `group`.
pub opaque type Item(msg) {
  Item(
    value: String,
    attributes: List(Attribute(msg)),
    children: List(Element(msg)),
  )
}

/// A toggle for `group`. `value` identifies it in `selected` and
/// `on_selected_change`; its children are the label (any content). The
/// attributes go on the element wrapping the children.
pub fn item(
  value: String,
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Item(msg) {
  Item(value:, attributes:, children:)
}

/// A row of toggles where at most one is pressed: lustre_ui's toggle group,
/// drawn by `ui_system/toggle_group`. Items with an empty or repeated value
/// are skipped. Add `toggle_group` attributes (`label`, `small`,
/// `vertical`, ...) as you like.
pub fn group(
  attributes: List(Attribute(msg)),
  children: List(Item(msg)),
) -> Element(msg) {
  let items =
    list.fold(children, [], fn(acc, item: Item(msg)) {
      case
        item.value == ""
        || list.any(acc, fn(seen: Item(msg)) { seen.value == item.value })
      {
        True -> acc
        False -> [item, ..acc]
      }
    })
    |> list.reverse
  toggle_group.with_content(
    attributes,
    list.map(items, fn(item) {
      #(
        toggle_group.item(value: item.value, label: ""),
        item.attributes,
        item.children,
      )
    }),
  )
}

/// Control which toggle in a `group` is pressed, if any. Pair it with
/// `on_selected_change`.
pub fn selected(value: Option(String)) -> Attribute(msg) {
  toggle_group.value(option_list(value))
}

/// The toggle in an uncontrolled `group` pressed at first, if any.
pub fn default_selected(value: Option(String)) -> Attribute(msg) {
  toggle_group.default_value(option_list(value))
}

fn option_list(value: Option(String)) -> List(String) {
  case value {
    Some(value) -> [value]
    None -> []
  }
}

/// Whether the arrow keys wrap around a `group`. On by default.
pub fn loop(value: Bool) -> Attribute(msg) {
  toggle_group.loop(value)
}

/// Fires with the pressed toggle of a `group` (`None` when the user
/// releases it) when the user presses one.
pub fn on_selected_change(
  handler: fn(Option(String)) -> msg,
) -> Attribute(msg) {
  toggle_group.on_change(fn(pressed) {
    case pressed {
      [first, ..] -> handler(Some(first))
      [] -> handler(None)
    }
  })
}

// VARIANTS --------------------------------------------------------------------

/// A grey fill at rest, for toggles that need to read as buttons.
pub fn soft() -> Attribute(msg) {
  class("ui-toggle-soft")
}

/// A 1px border at rest.
pub fn outline() -> Attribute(msg) {
  class("ui-toggle-outline")
}

// SIZES -----------------------------------------------------------------------

pub fn small() -> Attribute(msg) {
  class("ui-toggle-small")
}

pub fn medium() -> Attribute(msg) {
  class("ui-toggle-medium")
}

pub fn large() -> Attribute(msg) {
  class("ui-toggle-large")
}

/// A square toggle sized for one icon. Give it an `aria-label`.
pub fn icon() -> Attribute(msg) {
  class("ui-toggle-icon")
}

// STATES ----------------------------------------------------------------------

/// Disable the toggle (either kind).
pub fn disabled(is_disabled: Bool) -> Attribute(msg) {
  case is_disabled {
    True -> attribute("disabled", "")
    False -> attribute.none()
  }
}

// COMPONENT -------------------------------------------------------------------

@internal
pub type Model {
  Model(pressed: Bool, controlled: Bool, disabled: Bool, value: String)
}

@internal
pub type Msg {
  /// The `pressed` attribute changed: read whether the host has it.
  ParentChangedDefault
  ParentSetDefault(Bool)
  /// The `pressed` property: controls the state.
  ParentSetPressed(Bool)
  ParentSetValue(String)
  FormSetDisabled(Bool)
  UserPressed
}

@internal
pub fn app() -> lustre.App(Nil, Model, Msg) {
  lustre.component(init, update, render, [
    component.on_attribute_change("pressed", fn(_) { Ok(ParentChangedDefault) }),
    component.on_property_change(
      "pressed",
      decode.bool |> decode.map(ParentSetPressed),
    ),
    component.on_attribute_change("value", fn(value) {
      Ok(
        ParentSetValue(case value {
          "" -> "on"
          _ -> value
        }),
      )
    }),
    component.form_associated(),
    component.on_form_disabled(FormSetDisabled),
  ])
}

@internal
pub fn init(_: Nil) -> #(Model, Effect(Msg)) {
  let model =
    Model(pressed: False, controlled: False, disabled: False, value: "on")
  #(model, effect.batch([toggle_dom.listen(UserPressed), sync(model)]))
}

@internal
pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ParentChangedDefault -> #(
      model,
      toggle_dom.read_attribute("pressed", ParentSetDefault),
    )
    ParentSetDefault(_) if model.controlled -> #(model, effect.none())
    ParentSetDefault(pressed) -> set(Model(..model, pressed:))
    ParentSetPressed(pressed) -> set(Model(..model, pressed:, controlled: True))
    ParentSetValue(value) -> set(Model(..model, value:))
    FormSetDisabled(disabled) -> set(Model(..model, disabled:))
    UserPressed if model.disabled -> #(model, effect.none())
    UserPressed -> {
      let next = !model.pressed
      let emit = event.emit(press_event, json.bool(next))
      case model.controlled {
        True -> #(model, emit)
        False -> {
          let #(model, effects) = set(Model(..model, pressed: next))
          #(model, effect.batch([effects, emit]))
        }
      }
    }
  }
}

fn set(model: Model) -> #(Model, Effect(Msg)) {
  #(model, sync(model))
}

fn sync(model: Model) -> Effect(Msg) {
  effect.batch([
    toggle_dom.sync(model.pressed, model.disabled),
    case model.pressed {
      True -> component.set_form_value(model.value)
      False -> component.clear_form_value()
    },
  ])
}

@internal
pub fn render(_model: Model) -> Element(Msg) {
  component.default_slot([], [])
}
