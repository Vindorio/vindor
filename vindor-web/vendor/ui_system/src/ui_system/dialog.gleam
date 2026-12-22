//// A modal dialog: a native `<dialog>` inside a small `lustre-ui-dialog` custom
//// element that calls `showModal()` and `close()` when its `open` attribute
//// changes. The browser supplies the modality: the top layer, inert page,
//// focus moving in, Tab staying inside, and focus going back to the opener on
//// close. Bluesky's web dialog look: a 600px card placed 10vh from the top,
//// or a bottom sheet on narrow screens.
////
//// ```gleam
//// // once, at startup
//// let assert Ok(_) = dialog.register()
////
//// dialog.dialog([dialog.open(model.editing), dialog.on_close(UserClosedEditor)], [
////   dialog.header([], [
////     dialog.title([], [html.text("Edit profile")]),
////     dialog.close_button([]),
////   ]),
////   dialog.body([], [profile_form(model)]),
////   dialog.footer([], [
////     button.button([event.on_click(UserSavedProfile)], [html.text("Save")]),
////   ]),
//// ])
//// ```
////
//// **Controlled:** with `open`, the dialog never closes itself. Escape, a
//// backdrop click and `close_button` all send `on_close`, and the dialog
//// closes when your model sets `open(False)`. **Uncontrolled:** with
//// `default_open` instead, it closes itself and still sends `on_close`.
////
//// The dialog is labelled by its `title` and described by its
//// `description` automatically. Any `<button data-ui-dialog-close>` inside
//// works as a close button.
////
//// Why a custom element around a light-DOM `<dialog>`, rather than a shadow
//// one: the title, description and your content stay in the same tree as the
//// `<dialog>`, so `aria-labelledby` works and your own CSS reaches them.

import gleam/bool
import gleam/dynamic/decode
import gleam/json
import lustre
import lustre/attribute.{type Attribute, attribute, class}
import lustre/component
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/svg
import lustre/event
import ui_system/button
import ui_system/internal/motion_dom
import ui_system/role

/// The custom element's tag name: `"lustre-ui-dialog"`.
pub const name = "lustre-ui-dialog"

/// The old name of `name`.
@deprecated("Use `name`")
pub const tag = name

/// Define `<lustre-ui-dialog>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(component(), name)
  }
}

// ELEMENTS --------------------------------------------------------------------

/// The dialog. `attributes` go on the `<lustre-ui-dialog>` host (put `open`,
/// `on_close` and classes here); `children` go inside the `<dialog>`.
pub fn dialog(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element.element(name, [class("ui-dialog-host"), ..attributes], [
    html.dialog([class("ui-dialog")], children),
  ])
}

/// A row for the title and the close button.
pub fn header(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-dialog-header"), ..attributes], children)
}

/// The dialog's name, an `<h2>`. The dialog is labelled by it.
pub fn title(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.h2([class("ui-dialog-title"), ..attributes], children)
}

/// A sentence under the title. The dialog is described by it.
pub fn description(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.p([class("ui-dialog-description"), ..attributes], children)
}

/// The main content.
pub fn body(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-dialog-body"), ..attributes], children)
}

/// A row of actions, aligned to the end.
pub fn footer(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-dialog-footer"), ..attributes], children)
}

/// A round × button labelled "Close" that dismisses the dialog.
pub fn close_button(attributes: List(Attribute(msg))) -> Element(msg) {
  button.button(
    [
      class("ui-dialog-close"),
      attribute.type_("button"),
      button.ghost(),
      button.icon(),
      button.small(),
      role.base(),
      attribute.aria_label("Close"),
      closes(),
      ..attributes
    ],
    [
      svg.svg(
        [
          attribute("viewBox", "0 0 24 24"),
          attribute("fill", "none"),
          attribute("aria-hidden", "true"),
        ],
        [
          svg.path([
            attribute("d", "M6 6l12 12M18 6L6 18"),
            attribute("stroke", "currentColor"),
            attribute("stroke-width", "2"),
            attribute("stroke-linecap", "round"),
          ]),
        ],
      ),
    ],
  )
}

/// Make any button inside the dialog dismiss it, like `close_button`.
pub fn closes() -> Attribute(msg) {
  attribute("data-ui-dialog-close", "button")
}

// ATTRIBUTES ------------------------------------------------------------------

/// Controlled open state.
pub fn open(is_open: Bool) -> Attribute(msg) {
  attribute("open", bool_text(is_open))
}

/// Uncontrolled: open at first, then close on Escape, backdrop or close
/// button by itself.
pub fn default_open(is_open: Bool) -> Attribute(msg) {
  attribute("default-open", bool_text(is_open))
}

/// Sent when the user asks to close the dialog: Escape, a backdrop click or a
/// close button.
pub fn on_close(msg: msg) -> Attribute(msg) {
  on_dismiss(fn(_) { msg })
}

/// Like `on_close`, with the reason: `"escape"`, `"backdrop"`, `"button"` or
/// `"close"` (closed by a `<form method="dialog">`). A
/// `data-ui-dialog-close` attribute's value is used as the reason, so
/// `prompt.cancel` reports `"cancel"`.
pub fn on_dismiss(handler: fn(String) -> msg) -> Attribute(msg) {
  event.on("dismiss", {
    // Only this dialog's own event, not one bubbling up from a dialog nested
    // inside it.
    use phase <- decode.field("eventPhase", decode.int)
    use reason <- decode.subfield(["detail", "reason"], decode.string)
    case phase {
      2 -> decode.success(handler(reason))
      _ -> decode.failure(handler(reason), "own dismiss event")
    }
  })
}

fn bool_text(value: Bool) -> String {
  case value {
    True -> "true"
    False -> "false"
  }
}

// COMPONENT -------------------------------------------------------------------

@internal
pub type Model {
  Model(open: Bool, controlled: Bool)
}

@internal
pub type Msg {
  OpenChanged(Bool)
  DefaultOpenChanged(Bool)
  Connected
  Dismissed(reason: String)
}

@internal
pub fn component() -> lustre.App(Nil, Model, Msg) {
  lustre.component(init, update, view, [
    component.on_attribute_change("open", fn(text) {
      Ok(OpenChanged(text != "false"))
    }),
    component.on_attribute_change("default-open", fn(text) {
      Ok(DefaultOpenChanged(text != "false"))
    }),
    component.on_connect(Connected),
  ])
}

@internal
pub fn init(_: Nil) -> #(Model, Effect(Msg)) {
  #(Model(open: False, controlled: False), effect.none())
}

@internal
pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    OpenChanged(open) -> {
      let model = Model(open:, controlled: True)
      #(model, sync(open))
    }
    DefaultOpenChanged(open) -> {
      use <- bool.guard(model.controlled, #(model, effect.none()))
      #(Model(..model, open:), sync(open))
    }
    Connected -> #(model, sync(model.open))
    Dismissed(reason) -> {
      let notify =
        event.emit("dismiss", json.object([#("reason", json.string(reason))]))
      case model.controlled {
        True -> #(model, notify)
        False -> #(
          Model(..model, open: False),
          effect.batch([notify, sync(False)]),
        )
      }
    }
  }
}

fn sync(open: Bool) -> Effect(Msg) {
  use dispatch, root <- effect.after_paint
  use reason <- motion_dom.sync_dialog(root, open)
  dispatch(Dismissed(reason))
}

@internal
pub fn view(_model: Model) -> Element(Msg) {
  component.default_slot([], [])
}
