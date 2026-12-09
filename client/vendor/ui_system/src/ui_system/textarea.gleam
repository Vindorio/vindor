//// Multi-line text, with the same look as `ui_system/input`. A native
//// `<textarea>`.
////
//// ```gleam
//// textarea.textarea(
////   [
////     textarea.auto_grow(),
////     textarea.min_rows(2),
////     attribute.placeholder("What's up?"),
////     event.on_input(UserTypedPost),
////   ],
////   model.post,
//// )
//// ```
////
//// Sizes and the invalid state come from `ui_system/input`: pass
//// `input.small()`, `input.large()` or `input.invalid(True)`; `textarea.small`
//// and friends are the same functions under this module's name.

import gleam/int
import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/input

/// A `<textarea>` holding `value`. To leave the value to the browser
/// (uncontrolled), pass `""` and `attribute.default_value(..)`.
pub fn textarea(
  attributes: List(Attribute(msg)),
  value: String,
) -> Element(msg) {
  html.textarea([class("ui-textarea"), ..attributes], value)
}

/// How many lines tall the box is.
pub fn rows(count: Int) -> Attribute(msg) {
  attribute.rows(count)
}

/// Grow with the text instead of scrolling (CSS `field-sizing: content`),
/// between `min_rows` (default 3) and `max_rows` (default 12) lines. Browsers
/// without `field-sizing` keep the `rows` height and let people drag the
/// corner to resize.
pub fn auto_grow() -> Attribute(msg) {
  class("ui-textarea-auto")
}

/// The fewest lines an `auto_grow` textarea shows.
pub fn min_rows(count: Int) -> Attribute(msg) {
  attribute.style("--ui-textarea-min-rows", int.to_string(count))
}

/// The most lines an `auto_grow` textarea grows to before it scrolls.
pub fn max_rows(count: Int) -> Attribute(msg) {
  attribute.style("--ui-textarea-max-rows", int.to_string(count))
}

// SIZES AND STATES (shared with input) ----------------------------------------

pub fn small() -> Attribute(msg) {
  input.small()
}

pub fn medium() -> Attribute(msg) {
  input.medium()
}

pub fn large() -> Attribute(msg) {
  input.large()
}

/// Sets `aria-invalid` and the danger look.
pub fn invalid(is_invalid: Bool) -> Attribute(msg) {
  input.invalid(is_invalid)
}
