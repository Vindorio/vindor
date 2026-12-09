import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/role
import ui_system/stepper.{Current, Done, Skipped, Step, Upcoming}

pub fn stepper_default_test() {
  stepper.stepper([attribute.aria_label("Pursuit stage")], [
    Step("Tracking", Done),
    Step("Pursuing", Done),
    Step("Bid ready", Current),
    Step("Submitted", Upcoming),
    Step("Won", Upcoming),
  ])
  |> element.to_string
  |> birdie.snap(title: "stepper default")
}

pub fn stepper_lost_compact_test() {
  // A lost pursuit: two stages skipped, the current step tinted red.
  stepper.stepper([role.danger(), stepper.compact()], [
    Step("Tracking", Done),
    Step("Pursuing", Done),
    Step("Bid ready", Skipped),
    Step("Submitted", Skipped),
    Step("Lost", Current),
  ])
  |> element.to_string
  |> birdie.snap(title: "stepper lost compact")
}

pub fn stepper_empty_test() {
  html.div([], [stepper.stepper([], [])])
  |> element.to_string
  |> birdie.snap(title: "stepper empty")
}

pub fn stepper_progress_test() {
  let labels = ["Tracking", "Pursuing", "Bid ready"]
  assert stepper.progress(labels, current: 1)
    == [
      Step("Tracking", Done),
      Step("Pursuing", Current),
      Step("Bid ready", Upcoming),
    ]
  assert stepper.progress(labels, current: 0)
    == [
      Step("Tracking", Current),
      Step("Pursuing", Upcoming),
      Step("Bid ready", Upcoming),
    ]
  assert stepper.progress(labels, current: 3)
    == [
      Step("Tracking", Done),
      Step("Pursuing", Done),
      Step("Bid ready", Done),
    ]
  assert stepper.progress([], current: 0) == []
}

pub fn stepper_state_name_test() {
  assert stepper.state_name(Done) == "done"
  assert stepper.state_name(Current) == "current"
  assert stepper.state_name(Upcoming) == "upcoming"
  assert stepper.state_name(Skipped) == "skipped"
}
