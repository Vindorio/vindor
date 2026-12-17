//// Cards: a bordered surface holding one thing, such as a post, a plan or
//// a link to another page. A card is a `<div>`; build it from a `header`
//// (with an `eyebrow` and a `title`), `content` and a `footer`.
////
//// ```gleam
//// card.card([card.interactive()], [
////   card.header([], [
////     card.eyebrow([], [html.text("Guide")]),
////     card.title_link([attribute.href("/docs/layout")], [html.text("Layout")]),
////   ]),
////   card.content([], [html.text("Stacks, clusters and sidebars.")]),
//// ])
//// ```
////
//// Variants: the default (1px border on the surface), `soft` (a surface-2
//// wash, no border), `raised` (a small shadow, for cards that float over
//// other content) and `interactive` (the whole card is the `title_link`'s
//// click target; hovering turns the border the role's colour and nudges the
//// link's arrow). Shapes: `round` (default) and `square`.
////
//// The API matches lustre_ui's `lustre/ui/card`, including its CSS variable
//// setters (`background`, `border`, `border_width`, `padding`, `radius`).

import gleam/list
import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A card `<div>`.
pub fn card(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-card"), ..attributes], children)
}

/// Any element as a card, such as `card.of(html.article, [], post)`.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-card"), ..attributes], children)
}

// PARTS -----------------------------------------------------------------------

/// The top of the card: eyebrow, title and anything else that introduces
/// it, in a tight column.
pub fn header(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-card-header"), ..attributes], children)
}

/// The body of the card.
pub fn content(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-card-content"), ..attributes], children)
}

/// The bottom of the card, usually actions: a wrapping row pushed to the
/// bottom when cards in a row are stretched to the same height.
pub fn footer(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-card-footer"), ..attributes], children)
}

/// A small uppercase label above the title: a category, a date, a step.
pub fn eyebrow(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.p([class("ui-card-eyebrow"), ..attributes], children)
}

/// The card's title, an `<h3>`. Use `title_of(html.h2, …)` for another
/// heading level.
pub fn title(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  title_of(html.h3, attributes, children)
}

/// The card's title as any element.
pub fn title_of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-card-title"), ..attributes], children)
}

/// A title that is a link, with a trailing arrow. The attributes go on the
/// `<a>`, so pass `attribute.href` here. In an `interactive` card the link
/// covers the whole card; other links and buttons in the card stay
/// clickable above it.
pub fn title_link(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.h3([class("ui-card-title")], [
    html.a(
      [class("ui-card-title-link"), ..attributes],
      list.append(children, [
        html.span([class("ui-card-arrow"), attribute("aria-hidden", "true")], [
          html.text("→"),
        ]),
      ]),
    ),
  ])
}

// VARIANTS --------------------------------------------------------------------

/// A surface-2 wash with no border: quieter than the default.
pub fn soft() -> Attribute(msg) {
  class("ui-card-soft")
}

/// A small shadow, for cards floating over other content. Keep flat cards
/// for content in the page.
pub fn raised() -> Attribute(msg) {
  class("ui-card-raised")
}

/// A card that is one big link (TypeSafe's tile): put a `title_link` in it.
/// Hover or focus turns the border the role's colour and the arrow nudges
/// right in the accent colour.
pub fn interactive() -> Attribute(msg) {
  class("ui-card-interactive")
}

// SHAPES ----------------------------------------------------------------------

/// Rounded corners from the radius scale. This is the default.
pub fn round() -> Attribute(msg) {
  class("ui-card-round")
}

/// Square corners.
pub fn square() -> Attribute(msg) {
  class("ui-card-square")
}

// CSS VARIABLES ---------------------------------------------------------------
// lustre_ui's setters. Each sets a CSS variable on the card that wins over
// the variant and shape; any CSS value works.

/// The fill (`--background`).
pub fn background(value: String) -> Attribute(msg) {
  attribute.style("--background", value)
}

/// The border colour (`--border`).
pub fn border(value: String) -> Attribute(msg) {
  attribute.style("--border", value)
}

/// The border width (`--border-width`, 1px).
pub fn border_width(value: String) -> Attribute(msg) {
  attribute.style("--border-width", value)
}

/// The horizontal and vertical padding (`--padding-x`, `--padding-y`).
pub fn padding(x: String, y: String) -> Attribute(msg) {
  attribute.styles([#("--padding-x", x), #("--padding-y", y)])
}

/// The padding left and right (`--padding-x`).
pub fn padding_x(value: String) -> Attribute(msg) {
  attribute.style("--padding-x", value)
}

/// The padding top and bottom (`--padding-y`).
pub fn padding_y(value: String) -> Attribute(msg) {
  attribute.style("--padding-y", value)
}

/// The corner radius (`--radius`).
pub fn radius(value: String) -> Attribute(msg) {
  attribute.style("--radius", value)
}
