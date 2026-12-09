//// Collapse: a trigger that shows and hides a panel, with the panel's
//// height animated (WAI-ARIA disclosure pattern). It is a custom element,
//// `<lustre-ui-collapse>`: call `register()` once in the browser before use.
////
//// ```gleam
//// collapse.collapse(
////   [collapse.expanded(model.open), collapse.on_change(UserToggledDetails)],
////   trigger: html.text("Show details"),
////   content: html.p([], [html.text("Only shown when expanded.")]),
//// )
//// ```
////
//// The trigger is a real `<button>` inside the element that wraps what you
//// pass as `trigger`, so Enter and Space toggle it and it carries
//// `aria-expanded` and `aria-controls`. Put text or an icon in it, not
//// another button.
////
//// Controlled (lustre_ui's way): pass `expanded(model.open)` and update
//// `model.open` from `on_change`; the element then never changes on its own.
//// Uncontrolled: leave `expanded` out (optionally `default_expanded`).
//// Besides `change` (detail `{expanded}`) it fires `expand` and `collapse`.
////
//// Styling parts: `trigger`, `chevron`, `panel`, `content`. The duration
//// is the `--duration` variable, `--ui-dur-overlay` by default (shortened by
//// reduced motion).

import gleam/dynamic/decode
import gleam/int
import gleam/json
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

/// The custom element's tag name: `"lustre-ui-collapse"`.
pub const name = "lustre-ui-collapse"

/// The old name of `name`.
@deprecated("Use `name`")
pub const tag = name

/// Define `<lustre-ui-collapse>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(app(), name)
  }
}

// CONSTRUCTORS ----------------------------------------------------------------

/// A `<lustre-ui-collapse>`: `trigger` goes inside its toggle button and
/// `content` makes up the panel.
pub fn collapse(
  attributes: List(Attribute(msg)),
  trigger trigger: Element(msg),
  content content: Element(msg),
) -> Element(msg) {
  element.element(name, attributes, [
    html.span([component.slot("trigger")], [trigger]),
    content,
  ])
}

// ATTRIBUTES ------------------------------------------------------------------

/// Control the state from your model (the `aria-expanded` attribute). Pair
/// it with `on_change`.
pub fn expanded(is_expanded: Bool) -> Attribute(msg) {
  attribute("aria-expanded", disclosure_attr.encode_bool(is_expanded))
}

/// The starting state when uncontrolled. Collapsed if not given.
pub fn default_expanded(is_expanded: Bool) -> Attribute(msg) {
  attribute("default-expanded", disclosure_attr.encode_bool(is_expanded))
}

/// How long the height animation takes, in milliseconds. Sets the
/// `--duration` variable.
pub fn duration(ms: Int) -> Attribute(msg) {
  attribute.style("--duration", int.to_string(ms) <> "ms")
}

/// Hide the chevron after the trigger's content.
pub fn no_chevron() -> Attribute(msg) {
  class("ui-collapse-no-chevron")
}

/// Fires with the new state when the user toggles the trigger. The event's
/// detail is `{ expanded: Bool }`.
pub fn on_change(handler: fn(Bool) -> msg) -> Attribute(msg) {
  event.on(
    "change",
    disclosure_dom.own_detail(decode.at(["expanded"], decode.bool))
      |> decode.map(handler),
  )
}

/// Fires when the user asks to expand the panel.
pub fn on_expand(handler: msg) -> Attribute(msg) {
  event.on("expand", disclosure_dom.own_detail(decode.success(handler)))
}

/// Fires when the user asks to collapse the panel.
pub fn on_collapse(handler: msg) -> Attribute(msg) {
  event.on("collapse", disclosure_dom.own_detail(decode.success(handler)))
}

// COMPONENT -------------------------------------------------------------------

@internal
pub type Model {
  Model(expanded: Bool, controlled: Bool)
}

@internal
pub type Msg {
  /// `aria-expanded` attribute: `Some` controls the state, `None` (removed)
  /// hands it back to the element.
  ParentSetExpanded(Option(Bool))
  ParentSetDefault(Bool)
  UserToggled
}

@internal
pub fn app() -> lustre.App(Nil, Model, Msg) {
  lustre.component(init, update, view, [
    component.on_attribute_change("aria-expanded", fn(value) {
      Ok(
        ParentSetExpanded(
          option.from_result(disclosure_attr.decode_bool(value)),
        ),
      )
    }),
    // A removed `default-expanded` arrives as "" and is ignored.
    component.on_attribute_change("default-expanded", fn(value) {
      disclosure_attr.decode_bool(value) |> result.map(ParentSetDefault)
    }),
  ])
}

@internal
pub fn init(_: Nil) -> #(Model, Effect(Msg)) {
  #(Model(expanded: False, controlled: False), effect.none())
}

@internal
pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ParentSetExpanded(Some(expanded)) -> #(
      Model(expanded:, controlled: True),
      effect.none(),
    )
    ParentSetExpanded(None) -> #(
      Model(..model, controlled: False),
      effect.none(),
    )
    ParentSetDefault(_) if model.controlled -> #(model, effect.none())
    ParentSetDefault(expanded) -> #(Model(..model, expanded:), effect.none())
    UserToggled -> {
      let next = !model.expanded
      let emit = emit(next)
      case model.controlled {
        True -> #(model, emit)
        False -> #(Model(..model, expanded: next), emit)
      }
    }
  }
}

fn emit(expanded: Bool) -> Effect(Msg) {
  effect.batch([
    event.emit("change", json.object([#("expanded", json.bool(expanded))])),
    case expanded {
      True -> event.emit("expand", json.null())
      False -> event.emit("collapse", json.null())
    },
  ])
}

@internal
pub fn view(model: Model) -> Element(Msg) {
  let state = case model.expanded {
    True -> "open"
    False -> "closed"
  }
  html.div([class("ui-collapse-root")], [
    html.button(
      [
        class("ui-collapse-trigger"),
        component.part("trigger"),
        attribute.type_("button"),
        attribute.id("trigger"),
        attribute.aria_expanded(model.expanded),
        attribute.aria_controls("panel"),
        event.on_click(UserToggled),
      ],
      [
        component.named_slot("trigger", [], []),
        disclosure_icon.chevron([
          class("ui-collapse-chevron"),
          component.part("chevron"),
        ]),
      ],
    ),
    html.div(
      [
        class("ui-collapse-panel"),
        component.part("panel"),
        attribute.id("panel"),
        attribute.data("state", state),
      ],
      [
        html.div([class("ui-collapse-clip")], [
          html.div([class("ui-collapse-content"), component.part("content")], [
            component.default_slot([], []),
          ]),
        ]),
      ],
    ),
  ])
}
