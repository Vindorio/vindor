//// Badges: small status labels and counts. A badge is the role's solid
//// colour by default; pick a variant and shape here and a colour with a
//// role (`ui_system/role`) on the badge or any ancestor.
////
//// ```gleam
//// badge.badge([badge.soft(), role.success()], [html.text("Published")])
//// badge.count([role.danger()], 128)
//// badge.badge([badge.outline()], [
////   badge.indicator([badge.live()]),
////   html.text("Live"),
//// ])
//// ```
////
//// Variants: `solid` (default), `soft`, `outline`.
//// Shapes: `pill` (default), `round`, `square`.
////
//// The API matches lustre_ui's `lustre/ui/badge`: the colour modifiers
//// (`primary`, `secondary`, `success`, `warning`, `danger`, which set the
//// role) and the CSS variable setters (`background`, `border`, `padding`,
//// `radius`, `text`, …).

import gleam/int
import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/role

/// A `<span>` badge. (lustre_ui renders a `<small>`; use
/// `badge.of(html.small, …)` if your CSS depends on it.)
pub fn badge(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  of(html.span, attributes, children)
}

/// Any element styled as a badge, e.g. `badge.of(html.a, …)` for a badge
/// that links somewhere. Badges that are links or buttons darken on hover.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-badge"), ..attributes], children)
}

/// A count badge, capped at "99+". Counts below zero show as 0.
pub fn count(attributes: List(Attribute(msg)), n: Int) -> Element(msg) {
  badge([class("ui-badge-count"), ..attributes], [
    html.text(count_label(n, 99)),
  ])
}

/// The text of a count badge: the number, or `max` followed by "+" once it
/// is passed. `count_label(150, 99) == "99+"`.
pub fn count_label(n: Int, max: Int) -> String {
  case n > max {
    True -> int.to_string(max) <> "+"
    False -> int.to_string(int.max(n, 0))
  }
}

/// A small dot in the role's colour, inside a badge or on its own. Hidden
/// from screen readers: say what it means in text next to it.
pub fn indicator(attributes: List(Attribute(msg))) -> Element(msg) {
  html.span(
    [class("ui-badge-indicator"), attribute.aria_hidden(True), ..attributes],
    [],
  )
}

/// Pulse the indicator, for something happening now ("Live"). The pulse
/// stops when the user prefers reduced motion.
pub fn live() -> Attribute(msg) {
  class("ui-badge-indicator-live")
}

// VARIANTS --------------------------------------------------------------------

pub fn solid() -> Attribute(msg) {
  class("ui-badge-solid")
}

/// A tinted background with the role's ink.
pub fn soft() -> Attribute(msg) {
  class("ui-badge-soft")
}

/// A 1px border in the role's colour and no fill.
pub fn outline() -> Attribute(msg) {
  class("ui-badge-outline")
}

// SHAPES ----------------------------------------------------------------------

pub fn pill() -> Attribute(msg) {
  class("ui-badge-pill")
}

/// Rounded corners from the radius scale.
pub fn round() -> Attribute(msg) {
  class("ui-badge-round")
}

pub fn square() -> Attribute(msg) {
  class("ui-badge-square")
}

// COLOURS ---------------------------------------------------------------------
// lustre_ui's colour modifiers. Each sets the role (`ui_system/role`), so
// `badge.danger()` is the same as `role.danger()`.

/// The primary (Bluesky blue) role.
pub fn primary() -> Attribute(msg) {
  role.primary()
}

/// lustre_ui's secondary palette: the magenta accent role.
pub fn secondary() -> Attribute(msg) {
  role.accent()
}

/// The warning role.
pub fn warning() -> Attribute(msg) {
  role.warning()
}

/// The danger role.
pub fn danger() -> Attribute(msg) {
  role.danger()
}

/// The success role.
pub fn success() -> Attribute(msg) {
  role.success()
}

// CSS VARIABLES ---------------------------------------------------------------
// lustre_ui's setters. Each sets a CSS variable on the badge that wins over
// the variant, shape and role; any CSS value works.

/// The fill (`--background`).
pub fn background(value: String) -> Attribute(msg) {
  attribute.style("--background", value)
}

/// The fill on hover, for badges that are links or buttons
/// (`--background-hover`).
pub fn background_hover(value: String) -> Attribute(msg) {
  attribute.style("--background-hover", value)
}

/// The border colour (`--border`).
pub fn border(value: String) -> Attribute(msg) {
  attribute.style("--border", value)
}

/// The border colour on hover (`--border-hover`).
pub fn border_hover(value: String) -> Attribute(msg) {
  attribute.style("--border-hover", value)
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

/// The text colour (`--text`).
pub fn text(value: String) -> Attribute(msg) {
  attribute.style("--text", value)
}
