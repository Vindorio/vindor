//// Prose: styles for long-form text written as plain HTML: headings,
//// paragraphs, links, lists, quotes, code, rules and tables. Wrap rendered
//// Markdown or an article body in it.
////
//// ```gleam
//// prose.prose([prose.narrow()], [
////   html.h2([], [html.text("Getting started")]),
////   html.p([], [html.text("Install the package with "), html.code([], [html.text("gleam add")]), html.text(".")]),
//// ])
//// ```
////
//// Widths: `narrow` (45ch), the default (65ch), `wide` (80ch) and `full`.
//// Prose styles have zero specificity, so a component inside prose (a
//// button link, say) keeps its own look.

import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A `<div>` of long-form text.
pub fn prose(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-prose"), ..attributes], children)
}

/// Any element as prose, such as `prose.of(html.article, [], body)`.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-prose"), ..attributes], children)
}

// WIDTHS ----------------------------------------------------------------------

/// At most 45 characters wide: asides, captions, narrow columns.
pub fn narrow() -> Attribute(msg) {
  class("ui-prose-narrow")
}

/// At most 80 characters wide. The default is 65.
pub fn wide() -> Attribute(msg) {
  class("ui-prose-wide")
}

/// As wide as the container.
pub fn full() -> Attribute(msg) {
  class("ui-prose-full")
}
