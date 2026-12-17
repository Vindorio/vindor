//// Checkboxes: a native `<input type="checkbox">` drawn in Bluesky's style.
//// It stays a real checkbox, so it submits with forms, toggles with Space
//// and is announced by screen readers. Checked uses the role's solid colour
//// (`ui_system/role`).
////
//// ```gleam
//// checkbox.with_label(
////   [attribute.checked(model.agreed), event.on_check(UserToggledTerms)],
////   [html.text("I agree to the terms")],
//// )
//// ```
////
//// Sizes: `small` (18px), `medium` (default, 22px), `large` (24px).
////
//// The API matches lustre_ui's `lustre/ui/checkbox`, including its CSS
//// variable setters (`background`, `border`, `size`, `check_color`, …).

import gleam/json
import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A bare checkbox. Give it a label: `with_label`, a `<label for>`, or an
/// `aria-label`.
pub fn checkbox(attributes: List(Attribute(msg))) -> Element(msg) {
  html.input([class("ui-checkbox"), attribute.type_("checkbox"), ..attributes])
}

/// A checkbox and its label text, wrapped in a `<label>` so clicking the text
/// toggles the box. `attributes` go on the checkbox.
pub fn with_label(
  attributes: List(Attribute(msg)),
  label: List(Element(msg)),
) -> Element(msg) {
  html.label([class("ui-checkbox-label")], [
    checkbox(attributes),
    html.span([class("ui-checkbox-text")], label),
  ])
}

// STATES ----------------------------------------------------------------------

/// The "some but not all" state, shown as a dash. It is a DOM property (there
/// is no HTML attribute for it), so it is not in server-rendered HTML; screen
/// readers announce it as "mixed". Clicking an indeterminate checkbox clears
/// it, so set it again from your model on every render.
pub fn indeterminate(is_indeterminate: Bool) -> Attribute(msg) {
  attribute.property("indeterminate", json.bool(is_indeterminate))
}

/// Mark the box as needing attention (`aria-invalid`): a danger border.
pub fn invalid(is_invalid: Bool) -> Attribute(msg) {
  case is_invalid {
    True -> attribute("aria-invalid", "true")
    False -> attribute.none()
  }
}

// SIZES -----------------------------------------------------------------------

pub fn small() -> Attribute(msg) {
  class("ui-checkbox-small")
}

pub fn medium() -> Attribute(msg) {
  class("ui-checkbox-medium")
}

pub fn large() -> Attribute(msg) {
  class("ui-checkbox-large")
}

// CSS VARIABLES ---------------------------------------------------------------
// lustre_ui's setters. Each sets a CSS variable on the checkbox; any CSS
// value works. The checked fill stays the role's colour: pick it with a role.

/// The unchecked fill (`--background`).
pub fn background(value: String) -> Attribute(msg) {
  attribute.style("--background", value)
}

/// The unchecked fill on hover (`--background-hover`).
pub fn background_hover(value: String) -> Attribute(msg) {
  attribute.style("--background-hover", value)
}

/// The unchecked border colour (`--border`).
pub fn border(value: String) -> Attribute(msg) {
  attribute.style("--border", value)
}

/// The unchecked border colour on hover (`--border-hover`).
pub fn border_hover(value: String) -> Attribute(msg) {
  attribute.style("--border-hover", value)
}

/// The border width (`--border-width`, 1px).
pub fn border_width(value: String) -> Attribute(msg) {
  attribute.style("--border-width", value)
}

/// The width and height of the box (`--size`).
pub fn size(value: String) -> Attribute(msg) {
  attribute.style("--size", value)
}

/// The space between the box's edge and the tick (`--padding`).
pub fn padding(value: String) -> Attribute(msg) {
  attribute.style("--padding", value)
}

/// The colour of the tick and the dash (`--check-color`).
pub fn check_color(value: String) -> Attribute(msg) {
  attribute.style("--check-color", value)
}
