//// Steppers: where something is in a fixed sequence of stages. An ordered
//// list of steps, each a dot and a label, joined by a line. Done steps show a
//// check, the current step has `aria-current="step"` and takes the role's
//// colour, and skipped steps are struck through with a dashed line into them.
////
//// ```gleam
//// stepper.stepper([attribute.aria_label("Pursuit stage")], [
////   stepper.Step("Tracking", stepper.Done),
////   stepper.Step("Pursuing", stepper.Done),
////   stepper.Step("Bid ready", stepper.Current),
////   stepper.Step("Submitted", stepper.Upcoming),
////   stepper.Step("Won", stepper.Upcoming),
//// ])
////
//// // A lost pursuit: the current step turns red.
//// stepper.stepper([role.danger(), stepper.compact()], [
////   stepper.Step("Tracking", stepper.Done),
////   stepper.Step("Pursuing", stepper.Done),
////   stepper.Step("Bid ready", stepper.Skipped),
////   stepper.Step("Lost", stepper.Current),
//// ])
//// ```
////
//// A role (`ui_system/role`) only colours the current step and the line into
//// it; done steps stay neutral. The stepper runs across its container and
//// stacks vertically when the container is narrower than about 520px.

import gleam/list
import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/icon

pub type State {
  Done
  Current
  Upcoming
  Skipped
}

pub type Step {
  Step(label: String, state: State)
}

/// An `<ol>` of steps inside a `<div>` that sizes it. The attributes go on
/// the `<ol>`: put an `aria_label` there, such as "Pursuit stage".
pub fn stepper(
  attributes: List(Attribute(msg)),
  steps: List(Step),
) -> Element(msg) {
  html.div([class("ui-stepper")], [
    html.ol(
      [class("ui-stepper-list"), ..attributes],
      list.map(steps, step_view),
    ),
  ])
}

fn step_view(step: Step) -> Element(msg) {
  let name = state_name(step.state)
  let step_class = class("ui-stepper-step ui-stepper-" <> name)
  html.li(
    case step.state {
      Current -> [step_class, attribute.aria_current("step")]
      _ -> [step_class]
    },
    [
      html.span([class("ui-stepper-dot"), attribute.aria_hidden(True)], [
        case step.state {
          Done -> icon.check([])
          _ -> element.none()
        },
      ]),
      html.span([class("ui-stepper-label")], [
        html.text(step.label),
        case step.state {
          Done | Skipped ->
            html.span([class("ui-visually-hidden")], [
              html.text(" (" <> name <> ")"),
            ])
          Current | Upcoming -> element.none()
        },
      ]),
    ],
  )
}

/// Smaller dots and labels, for a stepper inside a table row or a card.
pub fn compact() -> Attribute(msg) {
  class("ui-stepper-compact")
}

// HELPERS ---------------------------------------------------------------------

/// The state as a lowercase word: "done", "current", "upcoming", "skipped".
pub fn state_name(state: State) -> String {
  case state {
    Done -> "done"
    Current -> "current"
    Upcoming -> "upcoming"
    Skipped -> "skipped"
  }
}

/// Steps for a plain run of stages: those before index `current` are done,
/// the one at `current` is current and the rest are upcoming. An index past
/// the end marks every step done.
///
/// ```gleam
/// stepper.progress(["Tracking", "Pursuing", "Bid ready"], current: 1)
/// // [Step("Tracking", Done), Step("Pursuing", Current), Step("Bid ready", Upcoming)]
/// ```
pub fn progress(labels: List(String), current current: Int) -> List(Step) {
  use label, index <- list.index_map(labels)
  Step(label:, state: case index {
    _ if index < current -> Done
    _ if index == current -> Current
    _ -> Upcoming
  })
}
