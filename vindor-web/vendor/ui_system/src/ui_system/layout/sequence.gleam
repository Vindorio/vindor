//// A sequence: children side by side in one row while there is room, and
//// one above the other when the sequence is narrower than its breakpoint.
//// Every Layout's Switcher, by way of lustre_ui. It needs no media query:
//// it responds to its own width, so it works inside sidebars and cards too.
////
//// ```gleam
//// sequence.sequence([sequence.breakpoint("40rem"), sequence.split(4)], [
////   plan_card("Free"),
////   plan_card("Pro"),
////   plan_card("Team"),
//// ])
//// ```
////
//// The default breakpoint is `30rem`. Every child gets an equal share of
//// the row. Gaps work like `stack`'s.

import gleam/int
import lustre/attribute.{type Attribute, class, style}
import lustre/element.{type Element}
import lustre/element/html

/// A `<div>` that lays its children out as a sequence.
pub fn sequence(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-sequence"), ..attributes], children)
}

/// Any element as a sequence.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-sequence"), ..attributes], children)
}

/// The width (any CSS length) below which the children stack vertically.
pub fn breakpoint(width: String) -> Attribute(msg) {
  style("--break", width)
}

/// Stack the children vertically, whatever the width, once there are `n`
/// or more of them, as in lustre_ui: `split(4)` allows at most three in a
/// row. Values below 3 are ignored (the sequence would always stack), and
/// the stylesheet covers values up to 12.
pub fn split(n: Int) -> Attribute(msg) {
  case n < 3 {
    True -> attribute.none()
    False -> attribute.attribute("data-split-at", int.to_string(n))
  }
}

// GAPS ------------------------------------------------------------------------

/// No gap at all, as in lustre_ui.
pub fn packed() -> Attribute(msg) {
  class("ui-sequence-packed")
}

/// `--ui-space-sm` (8px). The default is `--ui-space-lg` (16px).
pub fn tight() -> Attribute(msg) {
  class("ui-sequence-tight")
}

/// `--ui-space-2xl` (24px).
pub fn relaxed() -> Attribute(msg) {
  class("ui-sequence-relaxed")
}

/// `--ui-space-4xl` (32px).
pub fn loose() -> Attribute(msg) {
  class("ui-sequence-loose")
}

/// Any CSS length for the gap.
pub fn space(gap: String) -> Attribute(msg) {
  style("--gap", gap)
}
