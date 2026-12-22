//// Radio buttons: native `<input type="radio">` drawn as a 22px circle with
//// a 10px dot. Radios with the same `attribute.name` form one choice, and the
//// browser handles arrow keys between them. The selected colour is the role's
//// solid colour (`ui_system/role`).
////
//// ```gleam
//// radio.group("Who can reply", [], [
////   radio.with_label(
////     [
////       attribute.name("reply"),
////       attribute.value("everyone"),
////       attribute.checked(model.reply == "everyone"),
////       event.on_change(UserPickedReply),
////     ],
////     [html.text("Everyone")],
////   ),
////   radio.with_label([attribute.name("reply"), ..], [html.text("Nobody")]),
//// ])
//// ```
////
//// For Bluesky's settings lists use `row` (a full-width pill that fills on
//// hover and takes the role's soft colour when selected) or `card` (a
//// bordered box with a title and description) instead of `with_label`.

import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A bare radio button. Give it a `name`, a `value` and a label.
pub fn radio(attributes: List(Attribute(msg))) -> Element(msg) {
  html.input([class("ui-radio"), attribute.type_("radio"), ..attributes])
}

/// A radio and its label text, wrapped in a `<label>`. `attributes` go on
/// the radio.
pub fn with_label(
  attributes: List(Attribute(msg)),
  label: List(Element(msg)),
) -> Element(msg) {
  html.label([class("ui-radio-label")], [
    radio(attributes),
    html.span([class("ui-radio-text")], label),
  ])
}

/// A `role="radiogroup"` around a set of radios, named `label` for screen
/// readers (pass `""` and an `aria-labelledby` attribute to name it from a
/// visible heading instead). Stacks its items; see `horizontal`.
pub fn group(
  label: String,
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div(
    [
      class("ui-radio-group"),
      attribute.role("radiogroup"),
      case label {
        "" -> attribute.none()
        _ -> attribute.aria_label(label)
      },
      ..attributes
    ],
    children,
  )
}

/// Lay a group's items out in a row.
pub fn horizontal() -> Attribute(msg) {
  class("ui-radio-group-horizontal")
}

// CLICKABLE ITEMS -------------------------------------------------------------

/// A full-width pill row: label on the left, radio on the right. Fills with
/// the second surface on hover and the role's soft colour when selected.
/// `attributes` go on the radio.
pub fn row(
  attributes: List(Attribute(msg)),
  label: List(Element(msg)),
) -> Element(msg) {
  html.label([class("ui-radio-row")], [
    html.span([class("ui-radio-text")], label),
    radio(attributes),
  ])
}

/// A bordered box with a title and a line of description, the radio at the
/// start. Selected, it takes the role's soft colour and border. `attributes`
/// go on the radio.
pub fn card(
  attributes: List(Attribute(msg)),
  title: List(Element(msg)),
  description: List(Element(msg)),
) -> Element(msg) {
  html.label([class("ui-radio-card")], [
    radio(attributes),
    html.span([class("ui-radio-card-body")], [
      html.span([class("ui-radio-card-title")], title),
      case description {
        [] -> element.none()
        _ -> html.span([class("ui-radio-card-description")], description)
      },
    ]),
  ])
}

// STATES AND SIZES ------------------------------------------------------------

/// Mark the radio as needing attention (`aria-invalid`): a danger border.
pub fn invalid(is_invalid: Bool) -> Attribute(msg) {
  case is_invalid {
    True -> attribute("aria-invalid", "true")
    False -> attribute.none()
  }
}

/// An 18px radio with an 8px dot.
pub fn small() -> Attribute(msg) {
  class("ui-radio-small")
}

pub fn medium() -> Attribute(msg) {
  class("ui-radio-medium")
}
