//// Eyebrows: TypeSafe's small uppercase labels (11px, bold, 0.08em
//// tracking, muted) that sit above a heading or name a group.
////
//// ```gleam
//// html.header([], [
////   eyebrow.eyebrow([], [html.text("Decision model")]),
////   html.h2([], [html.text("Classifier")]),
//// ])
//// ```
////
//// The `ui-eyebrow` class works on its own too, for markup you don't build
//// with this module.

import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A `<p>` eyebrow.
pub fn eyebrow(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  of(html.p, attributes, children)
}

/// Any element as an eyebrow: `eyebrow.of(html.h3, [], [...])` when the
/// label is also a heading.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-eyebrow"), ..attributes], children)
}

/// Magenta, for the group that holds the decision: the selected or winning
/// option.
pub fn accent() -> Attribute(msg) {
  class("ui-eyebrow-accent")
}

/// Take the ink colour of the nearest role (`ui_system/role`) instead of
/// muted grey.
pub fn role_colour() -> Attribute(msg) {
  class("ui-eyebrow-role")
}
