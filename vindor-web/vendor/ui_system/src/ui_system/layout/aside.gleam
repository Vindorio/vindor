//// An aside: a sidebar next to the main content. The sidebar keeps its own
//// width and the content takes the rest; when the content would get
//// narrower than its minimum width, the two wrap onto separate lines.
//// Every Layout's Sidebar, by way of lustre_ui. No media queries: it
//// responds to its own width.
////
//// ```gleam
//// aside.aside(
////   [aside.side_width("14rem"), aside.min_width(60)],
////   html.nav([], links),
////   html.main([], content),
//// )
//// ```
////
//// The sidebar comes first (on the left in left-to-right text) by default;
//// `content_first` swaps them visually without changing the reading order.
//// Children stretch to the same height unless you pick an alignment. Gaps
//// work like `stack`'s.

import gleam/int
import lustre/attribute.{type Attribute, class, style}
import lustre/element.{type Element}
import lustre/element/html

/// A `<div>` holding a sidebar and the main content, in that DOM order.
pub fn aside(
  attributes: List(Attribute(msg)),
  side: Element(msg),
  main: Element(msg),
) -> Element(msg) {
  html.div([class("ui-aside"), ..attributes], [side, main])
}

/// Any element as an aside layout.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  side: Element(msg),
  main: Element(msg),
) -> Element(msg) {
  element([class("ui-aside"), ..attributes], [side, main])
}

// ORDER -----------------------------------------------------------------------

/// Show the main content before the sidebar (on the left in left-to-right
/// text, and on top once wrapped).
pub fn content_first() -> Attribute(msg) {
  class("ui-aside-content-first")
}

/// Show the sidebar before the main content. This is the default.
pub fn content_last() -> Attribute(msg) {
  class("ui-aside-content-last")
}

// SIZES -----------------------------------------------------------------------

/// The narrowest the main content may get, as a percentage of the aside's
/// width, before the two wrap onto separate lines. lustre_ui's API: clamped
/// to 10–90; the default is 50.
pub fn min_width(percent: Int) -> Attribute(msg) {
  style("--min", int.to_string(int.clamp(percent, 10, 90)) <> "%")
}

/// `min_width` as any CSS length, such as `"20rem"`.
pub fn min_content_width(width: String) -> Attribute(msg) {
  style("--min", width)
}

/// The sidebar's width (any CSS length). By default it is as wide as its
/// content.
pub fn side_width(width: String) -> Attribute(msg) {
  style("--_side", width)
}

// ALIGNMENT -------------------------------------------------------------------

/// Line the sidebar and content up along their top edges.
pub fn align_start() -> Attribute(msg) {
  class("ui-aside-align-start")
}

/// Centre the sidebar and content vertically.
pub fn align_centre() -> Attribute(msg) {
  class("ui-aside-align-centre")
}

/// Line the sidebar and content up along their bottom edges.
pub fn align_end() -> Attribute(msg) {
  class("ui-aside-align-end")
}

/// Make the sidebar and content the same height. This is the default.
pub fn stretch() -> Attribute(msg) {
  class("ui-aside-stretch")
}

// GAPS ------------------------------------------------------------------------

/// No gap at all, as in lustre_ui.
pub fn packed() -> Attribute(msg) {
  class("ui-aside-packed")
}

/// `--ui-space-sm` (8px). The default is `--ui-space-lg` (16px).
pub fn tight() -> Attribute(msg) {
  class("ui-aside-tight")
}

/// `--ui-space-2xl` (24px).
pub fn relaxed() -> Attribute(msg) {
  class("ui-aside-relaxed")
}

/// `--ui-space-4xl` (32px).
pub fn loose() -> Attribute(msg) {
  class("ui-aside-loose")
}

/// Any CSS length for the gap.
pub fn space(gap: String) -> Attribute(msg) {
  style("--gap", gap)
}
