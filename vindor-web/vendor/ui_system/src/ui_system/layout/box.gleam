//// A box: padding on every side, and optionally a border. Every Layout's
//// Box, by way of lustre_ui.
////
//// ```gleam
//// box.box([box.relaxed(), box.bordered()], [html.text("Hello")])
//// ```
////
//// Padding: `packed`, `tight`, the default (`--ui-space-lg`), `relaxed`,
//// `loose`, or any CSS length with `space`.

import lustre/attribute.{type Attribute, class, style}
import lustre/element.{type Element}
import lustre/element/html

/// A padded `<div>`.
pub fn box(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-box"), ..attributes], children)
}

/// Any element as a box, such as `box.of(html.section, [], content)`.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-box"), ..attributes], children)
}

/// A 1px border in `--ui-border` with the theme's medium radius.
pub fn bordered() -> Attribute(msg) {
  class("ui-box-bordered")
}

// PADDING ---------------------------------------------------------------------

/// No gap at all, as in lustre_ui.
pub fn packed() -> Attribute(msg) {
  class("ui-box-packed")
}

/// `--ui-space-sm` (8px). The default is `--ui-space-lg` (16px).
pub fn tight() -> Attribute(msg) {
  class("ui-box-tight")
}

/// `--ui-space-2xl` (24px).
pub fn relaxed() -> Attribute(msg) {
  class("ui-box-relaxed")
}

/// `--ui-space-4xl` (32px).
pub fn loose() -> Attribute(msg) {
  class("ui-box-loose")
}

/// Any CSS length for the padding.
pub fn space(padding: String) -> Attribute(msg) {
  style("--gap", padding)
}
