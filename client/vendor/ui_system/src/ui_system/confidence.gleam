//// TypeSafe's confidence widget: a bordered panel with an eyebrow naming the
//// question type, the question, the winning option's confidence as a big
//// accent number, and a bar chart of every option. The winning bar is the
//// magenta accent; the others stay neutral.
////
//// ```gleam
//// confidence.confidence([],
////   question: "What is the tone of this review?",
////   options: [#("Positive", 0.72), #("Neutral", 0.2), #("Negative", 0.08)],
//// )
//// ```
////
//// Scores don't have to add up to 1: they are normalised, so raw counts or
//// logits-turned-weights work too.

import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/internal/data_format

/// Scale scores so they add up to 1. Negative scores count as 0; if every
/// score is 0 they share equally.
pub fn normalise(options: List(#(String, Float))) -> List(#(String, Float)) {
  let options = list.map(options, fn(o) { #(o.0, float.max(o.1, 0.0)) })
  let total = list.fold(options, 0.0, fn(sum, o) { sum +. o.1 })
  case total == 0.0 {
    True -> {
      let share = data_format.ratio(1.0, int.to_float(list.length(options)))
      list.map(options, fn(o) { #(o.0, share) })
    }
    False -> list.map(options, fn(o) { #(o.0, o.1 /. total) })
  }
}

/// The position of the highest score (the first one on a tie), or `Error`
/// for no options.
pub fn winner(options: List(#(String, Float))) -> Result(Int, Nil) {
  list.index_fold(options, Error(Nil), fn(best, option, index) {
    case best {
      Error(_) -> Ok(#(index, option.1))
      Ok(#(_, score)) if option.1 >. score -> Ok(#(index, option.1))
      Ok(_) -> best
    }
  })
  |> result.map(fn(pair) { pair.0 })
}

/// The eyebrow for a choice question: "Choice question with three options".
pub fn eyebrow(option_count: Int) -> String {
  "Choice question with "
  <> data_format.count_word(option_count)
  <> case option_count {
    1 -> " option"
    _ -> " options"
  }
}

/// The confidence panel. `options` are `#(label, score)` pairs in display
/// order.
pub fn confidence(
  attributes: List(Attribute(msg)),
  question question: String,
  options options: List(#(String, Float)),
) -> Element(msg) {
  let options = normalise(options)
  let best = winner(options)
  let top = case best {
    Ok(index) ->
      list.drop(options, index)
      |> list.first
      |> result.map(fn(o) { o.1 })
    Error(_) -> Error(Nil)
  }
  let score_text = case top {
    Ok(score) -> data_format.percent(score)
    Error(_) -> "–"
  }
  html.figure([class("ui-confidence"), ..attributes], [
    html.div([class("ui-confidence-head")], [
      html.figcaption([class("ui-confidence-caption")], [
        html.span([class("ui-confidence-eyebrow")], [
          html.text(eyebrow(list.length(options))),
        ]),
        case string.trim(question) {
          "" -> element.none()
          _ ->
            html.span([class("ui-confidence-question")], [html.text(question)])
        },
      ]),
      html.div([class("ui-confidence-score")], [
        html.output([class("ui-confidence-value")], [html.text(score_text)]),
        html.span([class("ui-confidence-score-label")], [
          html.text("confidence"),
        ]),
      ]),
    ]),
    html.div([class("ui-confidence-chart")], [
      html.div([class("ui-confidence-grid"), attribute("aria-hidden", "true")], [
        gridline("100%"),
        gridline("50%"),
        gridline("0%"),
      ]),
      html.ul(
        [class("ui-confidence-bars")],
        list.index_map(options, fn(option, index) {
          bar(option, best == Ok(index))
        }),
      ),
    ]),
  ])
}

fn gridline(at: String) -> Element(msg) {
  html.span([class("ui-confidence-gridline"), attribute.style("--_at", at)], [
    html.span([class("ui-confidence-tick")], [html.text(at)]),
  ])
}

fn bar(option: #(String, Float), is_winner: Bool) -> Element(msg) {
  let #(label, score) = option
  html.li(
    [
      class(case is_winner {
        True -> "ui-confidence-bar ui-confidence-winner"
        False -> "ui-confidence-bar"
      }),
      attribute.style("--_p", data_format.number(score)),
    ],
    [
      html.span([class("ui-confidence-label")], [
        html.text(label),
        case is_winner {
          True ->
            html.span([class("ui-visually-hidden")], [
              html.text(", most likely"),
            ])
          False -> element.none()
        },
      ]),
      html.span([class("ui-confidence-plot")], [
        html.span([class("ui-confidence-fill")], [
          html.span([class("ui-confidence-pct")], [
            html.text(data_format.percent(score)),
          ]),
        ]),
      ]),
    ],
  )
}
