//// Alerts: a message that stands out from the page, in lustre_ui's shape:
//// an optional indicator icon, a title and content. The default look is
//// Bluesky's admonition: a 1px border and icon in the role's colour, with
//// the text left in ink. `soft` fills it with the role's tint; `solid`
//// fills it with the role's colour.
////
//// ```gleam
//// alert.alert([role.warning()], [
////   alert.indicator(icon.exclamation_triangle([])),
////   alert.title([], [html.text("Your session ends soon")]),
////   alert.content([], [html.text("Save your work to keep it.")]),
//// ])
//// ```
////
//// `alert` has `role="alert"`, so screen readers interrupt to read it when
//// it appears. Use `polite` (`role="status"`) for news that can wait until
//// the reader is idle, which is most of it.
////
//// The API matches lustre_ui's `lustre/ui/alert`: the colour modifiers
//// (`primary`, `secondary`, `success`, `warning`, `danger`, which set the
//// role), the shapes (`square`, `round`, `pill`) and the CSS variable
//// setters (`background`, `border`, `padding`, `radius`, `text`, …).

import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/role

/// A `<div role="alert">`: announced at once when it appears.
pub fn alert(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  of(html.div, attributes, children)
}

/// A `<div role="status">`: announced politely, once the screen reader is
/// idle. Same look as `alert`.
pub fn polite(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div(
    [class("ui-alert"), attribute.role("status"), ..attributes],
    children,
  )
}

/// Any element as an alert, with `role="alert"`. Pass `alert.polite` if you
/// want `role="status"` on a `<div>` instead.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-alert"), attribute.role("alert"), ..attributes], children)
}

/// The icon at the start of the alert, in the role's colour. Hidden from
/// screen readers: the title says what kind of alert it is.
pub fn indicator(icon: Element(msg)) -> Element(msg) {
  html.span([class("ui-alert-indicator"), attribute.aria_hidden(True)], [icon])
}

/// The alert's headline, in bold: a `<header>`, as in lustre_ui.
pub fn title(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.header([class("ui-alert-title"), ..attributes], children)
}

/// The body of the alert: text, links, buttons. A `<section>`, as in
/// lustre_ui.
pub fn content(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.section([class("ui-alert-content"), ..attributes], children)
}

// VARIANTS --------------------------------------------------------------------

/// Bluesky's admonition: border and icon in the role's colour. The default.
pub fn outline() -> Attribute(msg) {
  class("ui-alert-outline")
}

/// A tinted fill in the role's colour, no border.
pub fn soft() -> Attribute(msg) {
  class("ui-alert-soft")
}

/// The role's solid colour, for the one message nobody may miss.
pub fn solid() -> Attribute(msg) {
  class("ui-alert-solid")
}

// COLOURS ---------------------------------------------------------------------
// lustre_ui's colour modifiers. Each sets the role (`ui_system/role`), so
// `alert.danger()` is the same as `role.danger()`.

/// The primary (Bluesky blue) role: information and context.
pub fn primary() -> Attribute(msg) {
  role.primary()
}

/// lustre_ui's secondary palette: the magenta accent role.
pub fn secondary() -> Attribute(msg) {
  role.accent()
}

/// The warning role: read this before you go on.
pub fn warning() -> Attribute(msg) {
  role.warning()
}

/// The danger role: something failed or is about to be destroyed.
pub fn danger() -> Attribute(msg) {
  role.danger()
}

/// The success role: it worked.
pub fn success() -> Attribute(msg) {
  role.success()
}

// SHAPES ----------------------------------------------------------------------

/// Square corners.
pub fn square() -> Attribute(msg) {
  class("ui-alert-square")
}

/// Rounded corners from the radius scale. This is the default.
pub fn round() -> Attribute(msg) {
  class("ui-alert-round")
}

/// Fully rounded ends, for a one-line alert.
pub fn pill() -> Attribute(msg) {
  class("ui-alert-pill")
}

// CSS VARIABLES ---------------------------------------------------------------
// lustre_ui's setters. Each sets a CSS variable on the alert that wins over
// the variant and role; any CSS value works.

/// The fill (`--background`).
pub fn background(value: String) -> Attribute(msg) {
  attribute.style("--background", value)
}

/// The border colour (`--border`).
pub fn border(value: String) -> Attribute(msg) {
  attribute.style("--border", value)
}

/// The width and height of the `indicator` icon (`--indicator-size`, 16px).
pub fn indicator_size(value: String) -> Attribute(msg) {
  attribute.style("--indicator-size", value)
}

/// The horizontal and vertical padding (`--padding-x`, `--padding-y`).
pub fn padding(x x: String, y y: String) -> Attribute(msg) {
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

/// The space between the title and the content (`--title-margin`).
pub fn title_margin(value: String) -> Attribute(msg) {
  attribute.style("--title-margin", value)
}

/// The title's font weight (`--title-weight`).
pub fn title_weight(value: String) -> Attribute(msg) {
  attribute.style("--title-weight", value)
}
