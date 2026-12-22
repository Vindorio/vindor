//// Text inputs, in Bluesky's TextField look: a filled field with a hidden
//// border that shows on hover and turns the focus colour (with a blue tint)
//// on focus. Pass the usual `attribute.type_`, `attribute.value` and
//// `event.on_input` attributes; it is a native `<input>`, so forms, autofill
//// and screen readers work as usual.
////
//// ```gleam
//// input.input([
////   attribute.type_("email"),
////   attribute.placeholder("you@example.com"),
////   attribute.value(model.email),
////   event.on_input(UserTypedEmail),
////   input.invalid(model.email_error != None),
//// ])
//// ```
////
//// For icons, prefixes ("https://") or a button inside the field, wrap the
//// input in a `container` with `leading` and `trailing` slots. Put size
//// classes on the container then:
////
//// ```gleam
//// input.container([input.large()], [
////   input.leading([], [search_icon]),
////   input.input([attribute.type_("search"), attribute.aria_label("Search")]),
////   input.trailing([], [button.button([button.ghost(), button.small()], [..])]),
//// ])
//// ```
////
//// As in lustre_ui, an icon can also go straight in the container, before
//// or after the input: `input.container([], [icon.magnifying_glass([]),
//// input.input([..])])`.
////
//// Sizes: `small`, `medium` (default), `large`.

import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// An `<input>`: a text input unless you pass another `attribute.type_`
/// (it sets no type itself, so yours is the only one).
pub fn input(attributes: List(Attribute(msg))) -> Element(msg) {
  html.input([class("ui-input"), ..attributes])
}

/// A field-shaped box holding an input plus `leading` and `trailing`
/// adornments. The box takes the input's look: it tints on focus and shows
/// the invalid state of the input inside it.
pub fn container(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-input-container"), ..attributes], children)
}

/// Content before the input inside a `container`: an icon, or a prefix such
/// as "https://". An icon takes the focus colour while the field has focus.
pub fn leading(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.span([class("ui-input-leading"), ..attributes], children)
}

/// Content after the input inside a `container`: a suffix, an icon or a
/// small button (clear, show password, submit).
pub fn trailing(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.span([class("ui-input-trailing"), ..attributes], children)
}

// SIZES -----------------------------------------------------------------------

/// A compact field (28px), for toolbars and dense tables.
pub fn small() -> Attribute(msg) {
  class("ui-input-small")
}

pub fn medium() -> Attribute(msg) {
  class("ui-input-medium")
}

/// A roomy field (44px), Bluesky's default size on touch screens.
pub fn large() -> Attribute(msg) {
  class("ui-input-large")
}

// STATES ----------------------------------------------------------------------

/// Mark the value as wrong: sets `aria-invalid` and the danger look. Pair it
/// with an error message (see `ui_system/field`).
pub fn invalid(is_invalid: Bool) -> Attribute(msg) {
  case is_invalid {
    True -> attribute("aria-invalid", "true")
    False -> attribute.none()
  }
}
