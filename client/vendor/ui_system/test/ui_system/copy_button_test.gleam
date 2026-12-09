import birdie
import lustre/dev/query
import lustre/dev/simulate
import lustre/element
import ui_system/copy_button

pub fn copy_button_element_test() {
  copy_button.copy_button([], text: "gleam add ui_system")
  |> element.to_string
  |> birdie.snap(title: "copy_button element")
}

pub fn copy_button_click_test() {
  let sim =
    simulate.start(copy_button.app(), Nil)
    |> simulate.message(copy_button.ParentSetText("hello"))
    |> simulate.click(on: query.element(query.class("ui-copy-button")))
  let model = simulate.model(sim)
  assert model.copied
  assert model.text == "hello"
  assert model.generation == 1
  sim
  |> simulate.view
  |> element.to_string
  |> birdie.snap(title: "copy_button copied")
}

pub fn copy_button_timer_test() {
  let sim =
    simulate.start(copy_button.app(), Nil)
    |> simulate.click(on: query.element(query.class("ui-copy-button")))
    |> simulate.click(on: query.element(query.class("ui-copy-button")))
    // The first click's timer must not reset the second click's "Copied".
    |> simulate.message(copy_button.TimerFired(1))
  assert simulate.model(sim).copied
  let sim = simulate.message(sim, copy_button.TimerFired(2))
  assert !simulate.model(sim).copied
}
