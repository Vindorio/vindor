//// A centre: one child, centred inside it on both axes, as in lustre_ui.
//// Give the child a maximum width with `max_width` for a readable page
//// column or a narrow form.
////
//// ```gleam
//// centre.centre(
////   [centre.max_width("40rem"), centre.gutters("1rem")],
////   html.form([], [..]),
//// )
//// ```
////
//// The child keeps its own width, up to `max_width` (the centre's width by
//// default). `inline` makes the centre itself inline, sized to its child.

import lustre/attribute.{type Attribute, class, style}
import lustre/element.{type Element}
import lustre/element/html

/// A `<div>` that centres its one child.
pub fn centre(
  attributes: List(Attribute(msg)),
  children: Element(msg),
) -> Element(msg) {
  of(html.div, attributes, children)
}

/// Any element as a centre, such as `centre.of(html.main, [], page)`.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: Element(msg),
) -> Element(msg) {
  element([class("ui-centre"), ..attributes], [children])
}

/// An inline centre (`inline-flex`) that sits in a line of text or a row,
/// sized to its child.
pub fn inline() -> Attribute(msg) {
  class("ui-centre-inline")
}

/// The widest the child may get (any CSS length), such as `"60ch"`.
pub fn max_width(width: String) -> Attribute(msg) {
  style("--_max", width)
}

/// Space kept on either side of the child (any CSS length), so its content
/// never touches the edges of a narrow screen.
pub fn gutters(width: String) -> Attribute(msg) {
  style("--_gutters", width)
}
