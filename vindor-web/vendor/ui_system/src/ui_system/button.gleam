//// Buttons. A button is the role's solid colour by default; pick a variant,
//// size and shape with the attribute functions here, and a colour with a
//// role (`ui_system/role`) on the button or any ancestor.
////
//// ```gleam
//// button.button([button.outline(), button.small(), role.danger()], [
////   html.text("Delete"),
//// ])
//// ```
////
//// Variants: `solid` (default), `soft`, `outline`, `ghost` (lustre_ui's
//// `clear`). Sizes: `tiny`, `small`, `medium` (default), `large`, plus `icon`
//// for a square icon-only button. Shapes: `pill` (default), `round`,
//// `square`.
////
//// The API matches lustre_ui's `lustre/ui/button`, including its CSS
//// variable setters (`background`, `border`, `height`, `padding_x`,
//// `radius`, `text`, …), which override the look for one button:
////
//// ```gleam
//// button.button([button.background("var(--ui-accent)")], [html.text("Go")])
//// ```

import gleam/int
import gleam/list
import gleam/string
import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A `<button>`. Like a plain HTML button (and lustre_ui's) it has no `type`,
/// so inside a `<form>` it submits the form; give it
/// `attribute.type_("button")` when it does something else.
pub fn button(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.button([class("ui-button"), ..attributes], children)
}

/// A `<button type="submit">` for forms, so the intent is clear in the code.
pub fn submit(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.button(
    [class("ui-button"), attribute.type_("submit"), ..attributes],
    children,
  )
}

/// An `<a>` that looks like a button.
pub fn link(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.a([class("ui-button"), ..attributes], children)
}

/// Any element styled as a button, with `role="button"` and a tab stop.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element(
    [
      class("ui-button"),
      attribute.role("button"),
      attribute.tabindex(0),
      ..attributes
    ],
    children,
  )
}

// VARIANTS --------------------------------------------------------------------

pub fn solid() -> Attribute(msg) {
  class("ui-button-solid")
}

/// A tinted background with the role's ink: quieter than solid.
pub fn soft() -> Attribute(msg) {
  class("ui-button-soft")
}

pub fn outline() -> Attribute(msg) {
  class("ui-button-outline")
}

/// No background until hovered.
pub fn ghost() -> Attribute(msg) {
  class("ui-button-ghost")
}

/// lustre_ui's name for `ghost`.
pub fn clear() -> Attribute(msg) {
  ghost()
}

// SIZES -----------------------------------------------------------------------

pub fn tiny() -> Attribute(msg) {
  class("ui-button-tiny")
}

pub fn small() -> Attribute(msg) {
  class("ui-button-small")
}

pub fn medium() -> Attribute(msg) {
  class("ui-button-medium")
}

pub fn large() -> Attribute(msg) {
  class("ui-button-large")
}

/// A square button sized for one icon. Give it an `aria-label`.
pub fn icon() -> Attribute(msg) {
  class("ui-button-icon")
}

/// Stretch to the width of the container.
pub fn full_width() -> Attribute(msg) {
  class("ui-button-full")
}

// SHAPES ----------------------------------------------------------------------

pub fn pill() -> Attribute(msg) {
  class("ui-button-pill")
}

/// Rounded corners from the radius scale.
pub fn round() -> Attribute(msg) {
  class("ui-button-round")
}

pub fn square() -> Attribute(msg) {
  class("ui-button-square")
}

// STATES ----------------------------------------------------------------------

/// Disable the button. Works on `<a>` and `of` buttons too, through
/// `aria-disabled`.
pub fn disabled(is_disabled: Bool) -> Attribute(msg) {
  case is_disabled {
    True -> attribute("aria-disabled", "true")
    False -> attribute.none()
  }
}

/// Show a spinner and block clicks while something is in flight.
pub fn loading(is_loading: Bool) -> Attribute(msg) {
  case is_loading {
    True -> attribute("aria-busy", "true")
    False -> attribute.none()
  }
}

// CONTENTS --------------------------------------------------------------------

/// A small count inside a button: "Inbox 3". Counts over 99 show as "99+".
pub fn count_badge(
  attributes: List(Attribute(msg)),
  count: Int,
) -> Element(msg) {
  html.span([class("ui-button-count"), ..attributes], [
    html.text(case count > 99 {
      True -> "99+"
      False -> int.to_string(count)
    }),
  ])
}

/// A keyboard shortcut inside a button, one `<kbd>` per key. The whole chord
/// is the badge's `title` ("⌘+K"). Set the CSS variable `--separator` (e.g.
/// `"'+'"`) to draw a character between the keys.
pub fn shortcut_badge(
  attributes: List(Attribute(msg)),
  chord: List(String),
) -> Element(msg) {
  html.span(
    [
      class("ui-button-shortcut"),
      attribute.title(string.join(chord, "+")),
      ..attributes
    ],
    list.map(chord, fn(key) { html.kbd([], [html.text(key)]) }),
  )
}

/// A generic badge inside a button, styled to sit on its colour.
pub fn badge(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.span([class("ui-button-badge"), ..attributes], children)
}

// CSS VARIABLES ---------------------------------------------------------------
// lustre_ui's setters. Each sets a CSS variable on the button that wins over
// the variant, size and shape; any CSS value works, e.g.
// `button.background("var(--ui-surface-3)")`.

/// The fill (`--background`).
pub fn background(value: String) -> Attribute(msg) {
  attribute.style("--background", value)
}

/// The fill on hover (`--background-hover`).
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

/// The height, and the width of an `icon` button (`--height`).
pub fn height(value: String) -> Attribute(msg) {
  attribute.style("--height", value)
}

/// The minimum height (`--min-height`, the height by default).
pub fn min_height(value: String) -> Attribute(msg) {
  attribute.style("--min-height", value)
}

/// The space either side of the label (`--padding-x`).
pub fn padding_x(value: String) -> Attribute(msg) {
  attribute.style("--padding-x", value)
}

/// The corner radius (`--radius`).
pub fn radius(value: String) -> Attribute(msg) {
  attribute.style("--radius", value)
}

/// The text and icon colour (`--text`).
pub fn text(value: String) -> Attribute(msg) {
  attribute.style("--text", value)
}
