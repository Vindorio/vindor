//// Chips: TypeSafe's inverted ink labels: ink background, page-coloured
//// text, 11px bold uppercase with wide tracking, nearly square corners.
//// Use them for short fixed labels such as "Required" or a type name.
////
//// ```gleam
//// chip.chip([], [html.text("Required")])
//// chip.chip([chip.mono()], [html.text("Classifier.Confidence")])
//// chip.chip([chip.accent()], [html.text("Winner")])
//// ```

import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A `<span>` chip.
pub fn chip(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  of(html.span, attributes, children)
}

/// Any element styled as a chip.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-chip"), ..attributes], children)
}

/// The magenta accent instead of ink, for the decision: the winner, the
/// selected answer.
pub fn accent() -> Attribute(msg) {
  class("ui-chip-accent ui-role-accent")
}

/// Monospace and case kept, for type and model names like `Classifier.Confidence`.
pub fn mono() -> Attribute(msg) {
  class("ui-chip-mono")
}
