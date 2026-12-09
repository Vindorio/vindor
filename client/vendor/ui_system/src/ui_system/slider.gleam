//// A slider: a native `<input type="range">` with an 8px track, a 20px round
//// thumb and the part left of the thumb filled with the role's colour
//// (`ui_system/role`). Arrow keys, Page Up/Down, Home and End work as usual.
////
//// The filled part is drawn from the `--fill` custom property, which `fill`
//// sets from the value, so it is pure CSS. Keep the slider controlled
//// (update the value on `event.on_input`) for the fill to follow the thumb;
//// Firefox fills it natively either way.
////
//// ```gleam
//// slider.slider([
////   slider.min(0),
////   slider.max(100),
////   slider.step(5),
////   slider.value(model.volume),
////   slider.fill(model.volume, min: 0, max: 100),
////   attribute.aria_label("Volume"),
////   event.on_input(UserMovedVolume),
//// ])
//// ```
////
//// `with_ticks` adds a row of labels under the track.

import gleam/float
import gleam/int
import gleam/list
import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A bare range input.
pub fn slider(attributes: List(Attribute(msg))) -> Element(msg) {
  html.input([class("ui-slider"), attribute.type_("range"), ..attributes])
}

/// A slider with evenly spaced labels under the track: the first under the
/// minimum, the last under the maximum. The labels are decoration
/// (`aria-hidden`); use `attribute.aria_valuetext` if the numbers need words.
pub fn with_ticks(
  attributes: List(Attribute(msg)),
  ticks: List(String),
) -> Element(msg) {
  html.div([class("ui-slider-field")], [
    slider(attributes),
    html.div(
      [class("ui-slider-ticks"), attribute.aria_hidden(True)],
      list.map(ticks, fn(tick) {
        html.span([class("ui-slider-tick")], [html.text(tick)])
      }),
    ),
  ])
}

// VALUES ----------------------------------------------------------------------

pub fn value(value: Int) -> Attribute(msg) {
  attribute.value(int.to_string(value))
}

pub fn min(value: Int) -> Attribute(msg) {
  attribute.min(int.to_string(value))
}

pub fn max(value: Int) -> Attribute(msg) {
  attribute.max(int.to_string(value))
}

pub fn step(value: Int) -> Attribute(msg) {
  attribute.step(int.to_string(value))
}

/// Set `--fill` to how far `value` sits between `min` and `max`, as a
/// percentage: the filled part of the track.
pub fn fill(value: Int, min min: Int, max max: Int) -> Attribute(msg) {
  attribute.style(
    "--fill",
    float.to_string(fill_percent(value, min, max)) <> "%",
  )
}

/// How far `value` sits between `min` and `max`, from 0.0 to 100.0, rounded
/// to two decimals.
pub fn fill_percent(value: Int, min: Int, max: Int) -> Float {
  case max - min {
    0 -> 0.0
    span ->
      int.to_float({ value - min } * 100) /. int.to_float(span)
      |> float.clamp(min: 0.0, max: 100.0)
      |> float.to_precision(2)
  }
}
