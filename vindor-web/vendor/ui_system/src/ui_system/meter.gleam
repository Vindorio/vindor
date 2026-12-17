//// TypeSafe's segmented meter: a bar split into tick cells that fill in
//// whole cells, with the value right-aligned in mono and an optional label
//// chip on the left. `smooth()` turns it into a plain continuous bar.
////
//// ```gleam
//// meter.labelled([meter.segments(10), meter.accent()],
////   label: "Confidence",
////   value: 0.72,
////   max: 1.0,
//// )
//// ```
////
//// The element is a `role="meter"` with `aria-valuenow/min/max` and a
//// percentage `aria-valuetext`. Give an unlabelled meter an `aria-label`.

import gleam/float
import gleam/int
import gleam/list
import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/internal/data_format

/// A meter from 0 to `max` with no label chip.
pub fn meter(
  attributes: List(Attribute(msg)),
  value value: Float,
  max max: Float,
) -> Element(msg) {
  view(attributes, element.none(), [], value, max)
}

/// A meter with a label chip on the left. The label is also the meter's
/// accessible name.
pub fn labelled(
  attributes: List(Attribute(msg)),
  label label: String,
  value value: Float,
  max max: Float,
) -> Element(msg) {
  view(
    attributes,
    html.span([class("ui-meter-label"), attribute("aria-hidden", "true")], [
      html.text(label),
    ]),
    [attribute.aria_label(label)],
    value,
    max,
  )
}

fn view(
  attributes: List(Attribute(msg)),
  label: Element(msg),
  label_attributes: List(Attribute(msg)),
  value: Float,
  max: Float,
) -> Element(msg) {
  let fraction = data_format.ratio(value, max) |> data_format.unit
  let text = data_format.percent(fraction)
  html.div(
    [
      class("ui-meter"),
      attribute.role("meter"),
      attribute(
        "aria-valuenow",
        data_format.number(float.clamp(value, 0.0, float.max(max, 0.0))),
      ),
      attribute("aria-valuemin", "0"),
      attribute("aria-valuemax", data_format.number(max)),
      attribute("aria-valuetext", text),
      attribute.style("--ui-meter-value", data_format.number(fraction)),
      ..list.append(label_attributes, attributes)
    ],
    [
      label,
      html.span([class("ui-meter-track"), attribute("aria-hidden", "true")], [
        html.span([class("ui-meter-fill")], []),
      ]),
      html.span([class("ui-meter-value"), attribute("aria-hidden", "true")], [
        html.text(text),
      ]),
    ],
  )
}

// OPTIONS ---------------------------------------------------------------------

/// How many cells the bar has (default 20). Values fill whole cells,
/// rounded to the nearest.
pub fn segments(count: Int) -> Attribute(msg) {
  attribute.style("--ui-meter-segments", int.to_string(int.max(count, 1)))
}

/// A continuous bar with rounded ends instead of cells: a progress bar look.
pub fn smooth() -> Attribute(msg) {
  class("ui-meter-smooth")
}

// COLOURS ---------------------------------------------------------------------

/// Fill in the role's solid colour instead of ink.
pub fn solid() -> Attribute(msg) {
  class("ui-meter-solid")
}

/// Fill in the magenta accent: use it when the meter is the decision
/// (a confidence, a winning score).
pub fn accent() -> Attribute(msg) {
  class("ui-meter-accent")
}
