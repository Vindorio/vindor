//// A group: controls joined into one piece, such as a row of buttons or an
//// input with a button on the end. Neighbours share a border and only the
//// outer corners stay rounded. It has `role="group"`; give it an
//// `aria-label` saying what the controls are for.
////
//// ```gleam
//// group.group([attribute.aria_label("Text alignment")], [
////   button.button([button.outline()], [html.text("Left")]),
////   button.button([button.outline()], [html.text("Centre")]),
////   button.button([button.outline()], [html.text("Right")]),
//// ])
//// ```
////
//// Horizontal by default; `vertical` stacks the controls, all the same
//// width.

import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A `<div role="group">` that joins its children.
pub fn group(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-group"), attribute.role("group"), ..attributes], children)
}

/// Any element as a group, with `role="group"`.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-group"), attribute.role("group"), ..attributes], children)
}

/// Lay the controls out in a row. This is the default.
pub fn horizontal() -> Attribute(msg) {
  class("ui-group-horizontal")
}

/// Stack the controls in a column, all as wide as the widest.
pub fn vertical() -> Attribute(msg) {
  class("ui-group-vertical")
}
