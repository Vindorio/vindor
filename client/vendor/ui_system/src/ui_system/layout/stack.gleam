//// A stack: children in a vertical column with an even gap between them.
//// Every Layout's Stack, by way of lustre_ui.
////
//// ```gleam
//// stack.stack([stack.tight()], [
////   html.h2([], [html.text("Settings")]),
////   html.p([], [html.text("Changes save as you go.")]),
//// ])
//// ```
////
//// Gaps: `packed`, `tight`, the default, `relaxed`, `loose`, or any CSS
//// length with `space`. Children stretch to the stack's width unless you
//// pick an alignment.

import lustre/attribute.{type Attribute, class, style}
import lustre/element.{type Element}
import lustre/element/html

/// A `<div>` that stacks its children.
pub fn stack(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-stack"), ..attributes], children)
}

/// Any element as a stack, such as `stack.of(html.ul, [], items)`.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-stack"), ..attributes], children)
}

// GAPS ------------------------------------------------------------------------

/// No gap at all, as in lustre_ui.
pub fn packed() -> Attribute(msg) {
  class("ui-stack-packed")
}

/// `--ui-space-sm` (8px).
pub fn tight() -> Attribute(msg) {
  class("ui-stack-tight")
}

/// `--ui-space-2xl` (24px). The default is `--ui-space-lg` (16px).
pub fn relaxed() -> Attribute(msg) {
  class("ui-stack-relaxed")
}

/// `--ui-space-4xl` (32px).
pub fn loose() -> Attribute(msg) {
  class("ui-stack-loose")
}

/// Any CSS length for the gap, such as `"2.5rem"` or `"var(--ui-space-md)"`.
pub fn space(gap: String) -> Attribute(msg) {
  style("--gap", gap)
}

// ALIGNMENT -------------------------------------------------------------------

/// Children keep their own width and sit at the start of the line.
pub fn align_start() -> Attribute(msg) {
  class("ui-stack-align-start")
}

/// Children keep their own width and sit in the middle.
pub fn align_centre() -> Attribute(msg) {
  class("ui-stack-align-centre")
}

/// Children keep their own width and sit at the end of the line.
pub fn align_end() -> Attribute(msg) {
  class("ui-stack-align-end")
}

/// Children fill the stack's width. This is the default.
pub fn stretch() -> Attribute(msg) {
  class("ui-stack-stretch")
}
