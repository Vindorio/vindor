import birdie
import gleam/json
import lustre
import lustre/dev/query
import lustre/dev/simulate
import lustre/element
import lustre/element/html
import ui_system/button
import ui_system/internal/overlay_dom
import ui_system/placement
import ui_system/popover

pub fn popover_markup_test() {
  popover.popover(
    [
      popover.placement(placement.RightStart),
      popover.gap("12px"),
      popover.equal_width(),
      popover.open(True),
    ],
    trigger: button.button([], [html.text("Filters")]),
    content: html.p([], [html.text("Only replies")]),
  )
  |> element.to_string
  |> birdie.snap(title: "popover markup")
}

pub fn popover_lustre_ui_markup_test() {
  popover.popover(
    [popover.anchor(popover.BottomLeft), popover.gap("0.5rem")],
    trigger: html.button([], [html.text("Open")]),
    content: html.text("Hi"),
  )
  |> element.to_string
  |> birdie.snap(title: "popover lustre_ui markup")
}

pub fn anchor_maps_to_placement_test() {
  assert popover.anchor_to_placement(popover.BottomLeft)
    == placement.BottomStart
  assert popover.anchor_to_placement(popover.TopMiddle) == placement.Top
  assert popover.anchor_to_placement(popover.LeftBottom) == placement.LeftEnd
}

pub fn change_events_test() {
  let on = query.element(query.tag(popover.name))
  let view = fn() {
    popover.popover(
      [
        popover.on_change(fn(open) { open }),
        popover.on_open(True),
        popover.on_close(False),
      ],
      trigger: element.none(),
      content: element.none(),
    )
  }
  let app = lustre.simple(fn(_) { False }, fn(_, msg) { msg }, fn(_) { view() })
  let sim =
    simulate.start(app, Nil)
    |> simulate.event(on:, name: "change", data: [
      #("detail", json.object([#("open", json.bool(True))])),
    ])
  assert simulate.model(sim)
  let sim =
    simulate.event(sim, on:, name: "close", data: [#("detail", json.null())])
  assert !simulate.model(sim)
  let sim =
    simulate.event(sim, on:, name: "open", data: [#("detail", json.null())])
  assert simulate.model(sim)
}

fn start() {
  simulate.start(popover.app(), Nil)
}

fn trigger() {
  query.element(query.attribute("name", "trigger"))
}

fn panel() {
  query.element(query.class("ui-popover-panel"))
}

pub fn click_toggles_uncontrolled_test() {
  let sim = start() |> simulate.click(on: trigger())
  assert simulate.model(sim).open
  assert query.has(
    simulate.view(sim),
    query.and(query.class("ui-popover-panel"), query.data("state", "open")),
  )

  let sim = simulate.click(sim, on: trigger())
  assert !simulate.model(sim).open
}

pub fn escape_closes_test() {
  let sim =
    start()
    |> simulate.message(popover.ParentSetDefaultOpen(True))
    |> simulate.event(on: panel(), name: "keydown", data: [
      #("key", json.string("Escape")),
    ])
  assert !simulate.model(sim).open
}

pub fn outside_press_closes_test() {
  let sim =
    start()
    |> simulate.click(on: trigger())
    |> simulate.message(popover.UserDismissed(overlay_dom.Outside))
  assert !simulate.model(sim).open
}

pub fn controlled_waits_for_parent_test() {
  let sim =
    start()
    |> simulate.message(popover.ParentSetOpen(False))
    |> simulate.click(on: trigger())
  // The click only asks; the parent decides.
  assert !simulate.model(sim).open

  let sim = simulate.message(sim, popover.ParentSetOpen(True))
  assert simulate.model(sim).open

  // default_open is ignored once controlled.
  let sim = simulate.message(sim, popover.ParentSetDefaultOpen(False))
  assert simulate.model(sim).open
}

pub fn options_test() {
  let sim =
    start()
    |> simulate.message(popover.ParentSetPlacement(placement.TopEnd))
  let model = simulate.model(sim)
  assert model.placement == placement.TopEnd
}
