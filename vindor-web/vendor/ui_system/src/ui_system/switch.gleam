//// An on/off switch in Bluesky's style: a 48×28 pill with a 22px knob. It is
//// an `<input type="checkbox" role="switch">`, so it submits with forms,
//// toggles with Space and screen readers announce it as "on"/"off". On uses
//// the role's solid colour (`ui_system/role`).
////
//// ```gleam
//// switch.with_label(
////   [attribute.checked(model.dark_mode), event.on_check(UserToggledDarkMode)],
////   [html.text("Dark mode")],
//// )
//// ```
////
//// Sizes: `small` (36×22), `medium` (default).

import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A bare switch. Give it a label: `with_label`, a `<label for>`, or an
/// `aria-label`.
pub fn switch(attributes: List(Attribute(msg))) -> Element(msg) {
  html.input([
    class("ui-switch"),
    attribute.type_("checkbox"),
    attribute.role("switch"),
    ..attributes
  ])
}

/// A label with the switch after its text, spread across the full width, as
/// in a settings list. `attributes` go on the switch.
pub fn with_label(
  attributes: List(Attribute(msg)),
  label: List(Element(msg)),
) -> Element(msg) {
  html.label([class("ui-switch-label")], [
    html.span([class("ui-switch-text")], label),
    switch(attributes),
  ])
}

// SIZES -----------------------------------------------------------------------

/// A 36×22 switch with a 16px knob.
pub fn small() -> Attribute(msg) {
  class("ui-switch-small")
}

pub fn medium() -> Attribute(msg) {
  class("ui-switch-medium")
}
