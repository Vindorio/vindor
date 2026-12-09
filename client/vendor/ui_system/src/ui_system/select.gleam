//// A native `<select>` with the text input's look (`ui_system/input`) and a
//// chevron. The browser's own option list opens, so it works with the
//// keyboard, on touch screens and with screen readers.
////
//// ```gleam
//// select.select(
////   [attribute.id("country"), event.on_change(UserPickedCountry)],
////   [
////     select.placeholder("Pick a country"),
////     select.option("nz", "New Zealand", selected: model.country == "nz"),
////     select.option("ca", "Canada", selected: model.country == "ca"),
////   ],
//// )
//// ```
////
//// `attributes` go on the `<select>`, which sits in a wrapper that draws the
//// chevron. Sizes and the invalid state are the input's: `select.small()`,
//// `select.large()`, `select.invalid(True)`.

import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/input

/// A `<select>` holding `options` (`option`, `placeholder`, `html.optgroup`).
pub fn select(
  attributes: List(Attribute(msg)),
  options: List(Element(msg)),
) -> Element(msg) {
  html.span([class("ui-select-wrapper")], [
    html.select([class("ui-select"), ..attributes], options),
  ])
}

/// One `<option>`.
pub fn option(
  value: String,
  label: String,
  selected selected: Bool,
) -> Element(msg) {
  html.option([attribute.value(value), attribute.selected(selected)], label)
}

/// A first, disabled option with an empty value that prompts for a choice.
/// It shows until something is picked; combine it with
/// `attribute.required(True)` to make picking one necessary.
pub fn placeholder(label: String) -> Element(msg) {
  html.option(
    [
      class("ui-select-placeholder"),
      attribute.value(""),
      attribute.disabled(True),
      attribute.selected(True),
    ],
    label,
  )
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
