//// A cluster: a horizontal group that wraps onto new lines when it runs out
//// of room. Use it for tags, toolbars and rows of buttons. Every Layout's
//// Cluster, by way of lustre_ui.
////
//// ```gleam
//// cluster.cluster([cluster.from_end()], [
////   button.button([button.ghost()], [html.text("Cancel")]),
////   button.button([], [html.text("Save")]),
//// ])
//// ```
////
//// Children pack from the start and are centred on the cross axis by
//// default. Gaps work like `stack`'s.

import lustre/attribute.{type Attribute, class, style}
import lustre/element.{type Element}
import lustre/element/html

/// A `<div>` that clusters its children.
pub fn cluster(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-cluster"), ..attributes], children)
}

/// Any element as a cluster, such as `cluster.of(html.ul, [], tags)`.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-cluster"), ..attributes], children)
}

// JUSTIFICATION ---------------------------------------------------------------

/// Pack children towards the start of each line. This is the default.
pub fn from_start() -> Attribute(msg) {
  class("ui-cluster-from-start")
}

/// Pack children towards the end of each line, as for dialog buttons.
pub fn from_end() -> Attribute(msg) {
  class("ui-cluster-from-end")
}

// ALIGNMENT -------------------------------------------------------------------

/// Line children up along their top edges.
pub fn align_start() -> Attribute(msg) {
  class("ui-cluster-align-start")
}

/// Centre children on the cross axis. This is the default.
pub fn align_centre() -> Attribute(msg) {
  class("ui-cluster-align-centre")
}

/// Line children up along their bottom edges.
pub fn align_end() -> Attribute(msg) {
  class("ui-cluster-align-end")
}

/// Make every child on a line as tall as the tallest one.
pub fn stretch() -> Attribute(msg) {
  class("ui-cluster-stretch")
}

// GAPS ------------------------------------------------------------------------

/// No gap at all, as in lustre_ui.
pub fn packed() -> Attribute(msg) {
  class("ui-cluster-packed")
}

/// `--ui-space-sm` (8px). The default is `--ui-space-lg` (16px).
pub fn tight() -> Attribute(msg) {
  class("ui-cluster-tight")
}

/// `--ui-space-2xl` (24px).
pub fn relaxed() -> Attribute(msg) {
  class("ui-cluster-relaxed")
}

/// `--ui-space-4xl` (32px).
pub fn loose() -> Attribute(msg) {
  class("ui-cluster-loose")
}

/// Any CSS length for the gap.
pub fn space(gap: String) -> Attribute(msg) {
  style("--gap", gap)
}
