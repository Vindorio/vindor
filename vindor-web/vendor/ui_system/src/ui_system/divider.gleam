//// Dividers. With no children a divider is an `<hr>`; with children it is
//// a labelled divider, its text centred between two rules in the uppercase
//// eyebrow style.
////
//// ```gleam
//// divider.divider([], [])
//// divider.divider([divider.dashed()], [html.text("or")])
//// ```
////
//// Modifiers: `vertical` (for rows and toolbars), `strong` (a darker
//// line) and `dashed`. The API matches lustre_ui's `lustre/ui/divider`,
//// including `of` and its CSS variable setters (`colour`, `gap`, `margin`,
//// `size_x`, `size_y`).

import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// An `<hr>` when `children` is empty, otherwise a labelled divider: a
/// `<div>` with the children in a `<span>` between two decorative rules.
pub fn divider(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  case children {
    [] -> html.hr([class("ui-divider"), ..attributes])
    _ -> of(html.div, attributes, children)
  }
}

/// Any element as a divider, such as `divider.of(html.li, [], [])` in a
/// list. With children it is a labelled divider. Give a non-`<hr>` element
/// with no children `attribute.role("separator")` if it divides content.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  case children {
    [] -> element([class("ui-divider"), ..attributes], [])
    _ ->
      element([class("ui-divider ui-divider-labelled"), ..attributes], [
        html.span([class("ui-divider-label")], children),
      ])
  }
}

/// Run the divider up and down, to separate items in a row. On a plain
/// divider this sets `aria-orientation="vertical"`, which the styles key on.
pub fn vertical() -> Attribute(msg) {
  attribute("aria-orientation", "vertical")
}

/// Use the stronger border colour, `--ui-border-strong`.
pub fn strong() -> Attribute(msg) {
  class("ui-divider-strong")
}

/// A dashed line.
pub fn dashed() -> Attribute(msg) {
  class("ui-divider-dashed")
}

// CSS VARIABLES ---------------------------------------------------------------
// lustre_ui's setters. Each sets a CSS variable on the divider; any CSS value
// works.

/// The line colour (`--colour`).
pub fn colour(value: String) -> Attribute(msg) {
  attribute.style("--colour", value)
}

/// The space between a label and the lines either side (`--gap`).
pub fn gap(value: String) -> Attribute(msg) {
  attribute.style("--gap", value)
}

/// The space before and after the divider (`--margin`, 0).
pub fn margin(value: String) -> Attribute(msg) {
  attribute.style("--margin", value)
}

/// The thickness of a horizontal divider (`--size-x`, 1px).
pub fn size_x(value: String) -> Attribute(msg) {
  attribute.style("--size-x", value)
}

/// The thickness of a vertical divider (`--size-y`, 1px).
pub fn size_y(value: String) -> Attribute(msg) {
  attribute.style("--size-y", value)
}
