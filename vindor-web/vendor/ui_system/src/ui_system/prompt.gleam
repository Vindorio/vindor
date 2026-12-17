//// A prompt: Bluesky's small confirm dialog. A narrow 320px card with a
//// large title, a short message and full-width buttons stacked with the
//// confirm action on top and cancel below. Built on `ui_system/dialog`, so
//// it opens, closes and reports dismissal the same way (register
//// `dialog.register()` once).
////
//// ```gleam
//// prompt.prompt([dialog.open(model.confirming), dialog.on_close(UserCancelled)], [
////   prompt.title([], [html.text("Delete post?")]),
////   prompt.description([], [html.text("This can't be undone.")]),
////   prompt.actions([], [
////     prompt.confirm([prompt.danger(), event.on_click(UserDeletedPost)], [
////       html.text("Delete"),
////     ]),
////     prompt.cancel([], [html.text("Cancel")]),
////   ]),
//// ])
//// ```
////
//// `cancel` dismisses the prompt by itself (sending `on_close`); `confirm`
//// does whatever its `on_click` says, so close the prompt from there.

import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/button
import ui_system/dialog
import ui_system/role

/// The prompt. `attributes` go on the `<lustre-ui-dialog>` host, like
/// `dialog.dialog`.
pub fn prompt(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  dialog.dialog([class("ui-prompt"), ..attributes], children)
}

/// The question, an `<h2>` in 24px semibold. The prompt is labelled by it.
pub fn title(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  dialog.title([class("ui-prompt-title"), ..attributes], children)
}

/// The explanation under the title. The prompt is described by it.
pub fn description(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  dialog.description([class("ui-prompt-description"), ..attributes], children)
}

/// Any other content between the message and the buttons.
pub fn body(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  dialog.body([class("ui-prompt-body"), ..attributes], children)
}

/// The button stack: `confirm` first, `cancel` last.
pub fn actions(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-prompt-actions"), ..attributes], children)
}

/// The main action: a large, full-width solid button in the role's colour.
/// Add `danger()` when it destroys something.
pub fn confirm(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  button.button(
    [
      attribute.type_("button"),
      class("ui-prompt-confirm"),
      button.large(),
      button.full_width(),
      ..attributes
    ],
    children,
  )
}

/// Back out: a large, full-width soft grey button that dismisses the prompt.
pub fn cancel(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  button.button(
    [
      class("ui-prompt-cancel"),
      attribute.type_("button"),
      button.soft(),
      button.large(),
      button.full_width(),
      role.base(),
      // Dismisses with reason "cancel".
      attribute.attribute("data-ui-dialog-close", "cancel"),
      ..attributes
    ],
    children,
  )
}

/// The destructive variant for `confirm`: Bluesky's red.
pub fn danger() -> Attribute(msg) {
  role.danger()
}
