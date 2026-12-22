import birdie
import lustre/element
import ui_system/confidence

pub fn confidence_normalise_test() {
  assert confidence.normalise([#("a", 3.0), #("b", 1.0)])
    == [#("a", 0.75), #("b", 0.25)]
  assert confidence.normalise([#("a", 0.0), #("b", 0.0)])
    == [#("a", 0.5), #("b", 0.5)]
  assert confidence.normalise([#("a", -1.0), #("b", 2.0)])
    == [#("a", 0.0), #("b", 1.0)]
}

pub fn confidence_winner_test() {
  assert confidence.winner([#("a", 0.2), #("b", 0.5), #("c", 0.3)]) == Ok(1)
  assert confidence.winner([#("a", 0.5), #("b", 0.5)]) == Ok(0)
  assert confidence.winner([]) == Error(Nil)
}

pub fn confidence_eyebrow_test() {
  assert confidence.eyebrow(3) == "Choice question with three options"
  assert confidence.eyebrow(1) == "Choice question with one option"
  assert confidence.eyebrow(12) == "Choice question with 12 options"
}

pub fn confidence_widget_test() {
  confidence.confidence(
    [],
    question: "What is the tone of this review?",
    options: [#("Positive", 72.0), #("Neutral", 20.0), #("Negative", 8.0)],
  )
  |> element.to_string
  |> birdie.snap(title: "confidence widget")
}

pub fn confidence_empty_test() {
  confidence.confidence([], question: "", options: [])
  |> element.to_string
  |> birdie.snap(title: "confidence empty")
}
