//// KPI tiles: an eyebrow label, a big tabular number, and a footer for a
//// delta badge and a sparkline.
////
//// ```gleam
//// stat.stat([], label: "Evals run", value: "12,480", footer: [
////   stat.delta([], change: 4.2),
////   stat.sparkline([], [3.0, 5.0, 4.0, 7.0, 6.0, 9.0]),
//// ])
//// ```
////
//// A delta is green going up and red going down; add `inverted()` when
//// lower is better (latency, error rate).

import gleam/float
import gleam/int
import gleam/list
import gleam/string
import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/svg
import ui_system/internal/data_format

/// A KPI tile. `footer` holds a delta and a sparkline, or anything else that
/// goes under the number.
pub fn stat(
  attributes: List(Attribute(msg)),
  label label: String,
  value value: String,
  footer footer: List(Element(msg)),
) -> Element(msg) {
  html.dl([class("ui-stat"), ..attributes], [
    html.dt([class("ui-stat-label")], [html.text(label)]),
    html.dd([class("ui-stat-value")], [html.text(value)]),
    case footer {
      [] -> element.none()
      _ -> html.dd([class("ui-stat-foot")], footer)
    },
  ])
}

// DELTA -----------------------------------------------------------------------

pub type Direction {
  Up
  Down
  Flat
}

/// Which way a change goes, at one decimal of precision.
pub fn direction(change: Float) -> Direction {
  case data_format.fixed(change, 1) {
    "0.0" -> Flat
    "-" <> _ -> Down
    _ -> Up
  }
}

/// A change in percent: `change: 4.2` reads "▲ +4.2%".
pub fn delta(
  attributes: List(Attribute(msg)),
  change change: Float,
) -> Element(msg) {
  let direction = direction(change)
  let #(modifier, arrow, sign, word) = case direction {
    Up -> #("ui-stat-up", "▲", "+", "up ")
    Down -> #("ui-stat-down", "▼", "−", "down ")
    Flat -> #("ui-stat-flat", "–", "", "unchanged ")
  }
  let amount = data_format.fixed(float.absolute_value(change), 1) <> "%"
  html.span([class("ui-stat-delta " <> modifier), ..attributes], [
    html.span([class("ui-stat-arrow"), attribute("aria-hidden", "true")], [
      html.text(arrow),
    ]),
    html.span([class("ui-visually-hidden")], [html.text(word)]),
    html.text(sign <> amount),
  ])
}

/// Swap the delta colours: green going down. For metrics where lower is
/// better.
pub fn inverted() -> Attribute(msg) {
  class("ui-stat-inverted")
}

// SPARKLINE -------------------------------------------------------------------

/// A small trend line from a series, scaled to fill its box. Decorative:
/// it is hidden from assistive tech, so say the trend in text if it matters.
pub fn sparkline(
  attributes: List(Attribute(msg)),
  points: List(Float),
) -> Element(msg) {
  svg.svg(
    [
      class("ui-stat-sparkline"),
      attribute("viewBox", "0 0 100 32"),
      attribute("preserveAspectRatio", "none"),
      attribute("aria-hidden", "true"),
      attribute("focusable", "false"),
      ..attributes
    ],
    case points {
      [] | [_] -> []
      _ -> [
        svg.polyline([
          class("ui-stat-sparkline-line"),
          attribute("points", sparkline_points(points)),
          attribute("vector-effect", "non-scaling-stroke"),
        ]),
      ]
    },
  )
}

/// The polyline `points` for a series in a 100×32 box with 2 units of
/// padding top and bottom.
pub fn sparkline_points(points: List(Float)) -> String {
  let low = extreme(points, float.min)
  let high = extreme(points, float.max)
  let range = high -. low
  let last = int.max(list.length(points) - 1, 1)
  points
  |> list.index_map(fn(y, index) {
    let x = int.to_float(index) *. 100.0 /. int.to_float(last)
    let y = case range == 0.0 {
      True -> 16.0
      False -> 30.0 -. { y -. low } /. range *. 28.0
    }
    data_format.number(x) <> "," <> data_format.number(y)
  })
  |> string.join(" ")
}

fn extreme(points: List(Float), pick: fn(Float, Float) -> Float) -> Float {
  case points {
    [first, ..rest] -> list.fold(rest, first, pick)
    [] -> 0.0
  }
}
