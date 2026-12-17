//// A `<fieldset>` with an eyebrow `<legend>`: groups related fields, and
//// screen readers read the legend before each field inside.
////
//// ```gleam
//// fieldset.fieldset([], [html.text("Notifications")], [
////   switch.with_label([..], [html.text("Likes")]),
////   switch.with_label([..], [html.text("Replies")]),
//// ])
//// ```
////
//// Pass `attribute.disabled(True)` to disable every control inside at once.

import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A fieldset titled by `legend`, stacking `children` with even gaps.
pub fn fieldset(
  attributes: List(Attribute(msg)),
  legend: List(Element(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.fieldset([class("ui-fieldset"), ..attributes], [
    html.legend([class("ui-fieldset-legend")], legend),
    ..children
  ])
}

/// Draw a 1px border and padding around the group.
pub fn bordered() -> Attribute(msg) {
  class("ui-fieldset-bordered")
}

/// Lay the children out in a row that wraps, for short controls such as
/// checkboxes.
pub fn horizontal() -> Attribute(msg) {
  class("ui-fieldset-horizontal")
}
