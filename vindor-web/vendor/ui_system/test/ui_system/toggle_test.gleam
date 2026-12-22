import birdie
import gleam/json
import gleam/option.{None, Some}
import lustre
import lustre/dev/query
import lustre/dev/simulate
import lustre/element
import lustre/element/html
import ui_system/toggle
import ui_system/toggle_group

pub fn toggle_default_test() {
  toggle.toggle(False, [], [html.text("Bold")])
  |> element.to_string
  |> birdie.snap(title: "toggle default")
}

pub fn toggle_variants_test() {
  html.div([], [
    toggle.toggle(True, [toggle.soft(), toggle.small()], [html.text("Soft")]),
    toggle.toggle(False, [toggle.outline(), toggle.large()], [
      html.text("Outline"),
    ]),
    toggle.toggle(True, [toggle.icon(), toggle.disabled(True)], [
      html.text("B"),
    ]),
  ])
  |> element.to_string
  |> birdie.snap(title: "toggle variants")
}

fn host() {
  query.element(query.tag(toggle.name))
}

pub fn toggle_view_markup_test() {
  html.div([], [
    toggle.view(
      [
        toggle.default_pressed(True),
        toggle.value("bold"),
        toggle.outline(),
      ],
      [html.text("Bold")],
    ),
    toggle.view([toggle.disabled(True)], [html.text("Italic")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "toggle view markup")
}

pub fn toggle_uncontrolled_press_test() {
  let sim =
    simulate.start(toggle.app(), Nil)
    |> simulate.message(toggle.UserPressed)
  assert simulate.model(sim).pressed
  let sim = simulate.message(sim, toggle.UserPressed)
  assert !simulate.model(sim).pressed
}

pub fn toggle_controlled_waits_for_parent_test() {
  let sim =
    simulate.start(toggle.app(), Nil)
    |> simulate.message(toggle.ParentSetPressed(False))
    |> simulate.message(toggle.UserPressed)
  assert !simulate.model(sim).pressed
  // A default never overrides a controlled value.
  let sim = simulate.message(sim, toggle.ParentSetDefault(True))
  assert !simulate.model(sim).pressed
}

pub fn toggle_disabled_ignores_presses_test() {
  let sim =
    simulate.start(toggle.app(), Nil)
    |> simulate.message(toggle.FormSetDisabled(True))
    |> simulate.message(toggle.UserPressed)
  assert !simulate.model(sim).pressed
}

pub fn toggle_on_press_decoder_test() {
  let view = fn(_) { toggle.view([toggle.on_press(fn(on) { on })], []) }
  let sim =
    simulate.start(
      lustre.simple(fn(_) { False }, fn(_, msg) { msg }, view),
      Nil,
    )
    |> simulate.event(on: host(), name: "toggle:press", data: [
      #("detail", json.bool(True)),
    ])
  assert simulate.model(sim)
}

pub fn toggle_group_markup_test() {
  toggle.group([toggle.selected(Some("left")), toggle.loop(False)], [
    toggle.item("left", [], [html.strong([], [html.text("L")])]),
    toggle.item("right", [], [html.text("R")]),
    toggle.item("right", [], [html.text("dup")]),
    toggle.item("", [], [html.text("empty")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "toggle group markup")
}

pub fn toggle_group_selected_change_test() {
  let view = fn(_) {
    toggle.group([toggle.on_selected_change(fn(value) { value })], [])
  }
  let on = query.element(query.tag(toggle_group.name))
  let sim =
    simulate.start(lustre.simple(fn(_) { None }, fn(_, msg) { msg }, view), Nil)
    |> simulate.event(on:, name: "change", data: [
      #("detail", json.array(["left"], json.string)),
    ])
  assert simulate.model(sim) == Some("left")
  let sim =
    simulate.event(sim, on:, name: "change", data: [
      #("detail", json.array([], json.string)),
    ])
  assert simulate.model(sim) == None
}
