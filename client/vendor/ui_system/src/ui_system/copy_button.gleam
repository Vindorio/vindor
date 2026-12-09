//// A small "Copy" pill that writes its `text` to the clipboard and shows
//// "Copied" for a moment. It is a custom element (`<lustre-ui-copy-button>`)
//// because it owns that bit of state; `ui_system/code_block` uses it for its
//// copy pill. Call `register()` (or `ui_system.register_all()`) once.
////
//// ```gleam
//// copy_button.copy_button([copy_button.on_copy(UserCopiedSnippet)],
////   text: "gleam add ui_system",
//// )
//// ```
////
//// The pill is a `<button>` in the shadow root, exposed as
//// `::part(button)`; a polite status region announces "Copied".

import gleam/dynamic/decode
import gleam/json
import lustre
import lustre/attribute.{type Attribute, attribute, class}
import lustre/component
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import ui_system/internal/data_clipboard

/// The custom element's tag name: `"lustre-ui-copy-button"`.
pub const name = "lustre-ui-copy-button"

/// The old name of `name`.
@deprecated("Use `name`")
pub const tag = name

/// How long "Copied" stays up, in milliseconds.
pub const copied_for = 1500

/// Register `<lustre-ui-copy-button>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(app(), name)
  }
}

/// A copy pill for `text`.
pub fn copy_button(
  attributes: List(Attribute(msg)),
  text text: String,
) -> Element(msg) {
  element.element(name, [attribute("text", text), ..attributes], [])
}

/// Runs after the text has been handed to the clipboard. The event's
/// `detail` is the copied text.
pub fn on_copy(handler: fn(String) -> msg) -> Attribute(msg) {
  event.on("copied", {
    use text <- decode.field("detail", decode.string)
    decode.success(handler(text))
  })
}

// COMPONENT -------------------------------------------------------------------

pub type Model {
  Model(text: String, copied: Bool, generation: Int)
}

pub type Msg {
  ParentSetText(String)
  UserClicked
  TimerFired(generation: Int)
}

/// The component itself, for `lustre/dev/simulate` tests.
pub fn app() -> lustre.App(Nil, Model, Msg) {
  lustre.component(init, update, view, [
    component.on_attribute_change("text", fn(text) { Ok(ParentSetText(text)) }),
    component.on_property_change("text", {
      decode.string |> decode.map(ParentSetText)
    }),
  ])
}

fn init(_: Nil) -> #(Model, Effect(Msg)) {
  #(Model(text: "", copied: False, generation: 0), effect.none())
}

pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ParentSetText(text) -> #(Model(..model, text:), effect.none())
    UserClicked -> {
      let generation = model.generation + 1
      #(
        Model(..model, copied: True, generation:),
        effect.batch([
          effect.from(fn(_) { data_clipboard.write_text(model.text) }),
          effect.from(fn(dispatch) {
            data_clipboard.set_timeout(copied_for, fn() {
              dispatch(TimerFired(generation))
            })
          }),
          event.emit("copied", json.string(model.text)),
        ]),
      )
    }
    // A later click restarts the timer, so only its own timer resets it.
    TimerFired(generation) if generation == model.generation -> #(
      Model(..model, copied: False),
      effect.none(),
    )
    TimerFired(_) -> #(model, effect.none())
  }
}

fn view(model: Model) -> Element(Msg) {
  element.fragment([
    html.button(
      [
        class("ui-copy-button"),
        component.part("button"),
        attribute.type_("button"),
        attribute("data-copied", case model.copied {
          True -> "true"
          False -> "false"
        }),
        event.on_click(UserClicked),
      ],
      [
        html.text(case model.copied {
          True -> "Copied"
          False -> "Copy"
        }),
      ],
    ),
    html.span([class("ui-visually-hidden"), attribute.role("status")], [
      html.text(case model.copied {
        True -> "Copied to clipboard"
        False -> ""
      }),
    ]),
  ])
}
