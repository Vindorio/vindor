//// Answer probabilities as a compact horizontal list: one row per option
//// with its label, a thin bar and the percentage. The most likely option is
//// the magenta accent. `noul` shows a yes / no / unknown answer as one
//// three-part stacked bar with a legend.
////
//// ```gleam
//// probability.probability([], [
////   #("Billing", 0.61),
////   #("Bug report", 0.27),
////   #("Feature request", 0.12),
//// ])
////
//// probability.noul([], yes: 0.62, no: 0.3, unknown: 0.08)
//// ```
////
//// Scores are normalised, like `ui_system/confidence`.

import gleam/list
import gleam/string
import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/confidence
import ui_system/internal/data_format

/// One row per option, in the order given.
pub fn probability(
  attributes: List(Attribute(msg)),
  options: List(#(String, Float)),
) -> Element(msg) {
  let options = confidence.normalise(options)
  let best = confidence.winner(options)
  html.ul(
    [class("ui-probability"), ..attributes],
    list.index_map(options, fn(option, index) { row(option, best == Ok(index)) }),
  )
}

fn row(option: #(String, Float), is_winner: Bool) -> Element(msg) {
  let #(label, score) = option
  html.li(
    [
      class("ui-probability-row" <> winner_class(is_winner)),
      attribute.style("--_p", data_format.number(score)),
    ],
    [
      html.span([class("ui-probability-label")], [
        html.text(label),
        most_likely(is_winner),
      ]),
      html.span(
        [class("ui-probability-track"), attribute("aria-hidden", "true")],
        [html.span([class("ui-probability-fill")], [])],
      ),
      html.span([class("ui-probability-pct")], [
        html.text(data_format.percent(score)),
      ]),
    ],
  )
}

fn winner_class(is_winner: Bool) -> String {
  case is_winner {
    True -> " ui-probability-winner"
    False -> ""
  }
}

fn most_likely(is_winner: Bool) -> Element(msg) {
  case is_winner {
    True ->
      html.span([class("ui-visually-hidden")], [html.text(", most likely")])
    False -> element.none()
  }
}

/// A yes / no / unknown answer: a stacked bar split three ways, with a
/// legend underneath. The largest part is the accent.
pub fn noul(
  attributes: List(Attribute(msg)),
  yes yes: Float,
  no no: Float,
  unknown unknown: Float,
) -> Element(msg) {
  let parts =
    confidence.normalise([#("Yes", yes), #("No", no), #("Unknown", unknown)])
  let best = confidence.winner(parts)
  let indexed = list.index_map(parts, fn(part, index) { #(index, part) })
  html.div([class("ui-noul"), ..attributes], [
    html.div(
      [class("ui-noul-bar"), attribute("aria-hidden", "true")],
      list.map(indexed, fn(entry) {
        let #(index, #(label, score)) = entry
        html.span(
          [
            class(
              "ui-noul-part ui-noul-"
              <> string.lowercase(label)
              <> winner_class(best == Ok(index)),
            ),
            attribute.style("--_p", data_format.number(score)),
          ],
          [],
        )
      }),
    ),
    html.ul(
      [class("ui-noul-legend")],
      list.map(indexed, fn(entry) {
        let #(index, #(label, score)) = entry
        html.li(
          [
            class(
              "ui-noul-key ui-noul-"
              <> string.lowercase(label)
              <> winner_class(best == Ok(index)),
            ),
          ],
          [
            html.span([class("ui-noul-swatch")], []),
            html.span([class("ui-noul-name")], [html.text(label)]),
            html.span([class("ui-noul-pct")], [
              html.text(data_format.percent(score)),
            ]),
            most_likely(best == Ok(index)),
          ],
        )
      }),
    ),
  ])
}
