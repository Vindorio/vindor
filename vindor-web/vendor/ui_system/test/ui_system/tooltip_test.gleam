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
import ui_system/tooltip

pub fn tooltip_markup_test() {
  tooltip.tooltip(
    [
      tooltip.side(tooltip.Bottom),
      tooltip.align(tooltip.Start),
      tooltip.delay(200),
    ],
    trigger: button.button([button.icon()], [html.text("↻")]),
    content: [html.text("Repost")],
  )
  |> element.to_string
  |> birdie.snap(title: "tooltip markup")
}

fn start() {
  simulate.start(tooltip.app(), Nil)
}

fn trigger() {
  query.element(query.attribute("name", "trigger"))
}

pub fn hover_waits_for_delay_test() {
  let sim = start() |> simulate.message(tooltip.PointerEntered)
  assert !simulate.model(sim).open

  // A stale timer (from an earlier hover) does nothing.
  let timer = simulate.model(sim).timer
  let sim = simulate.message(sim, tooltip.TimerFired(timer - 1))
  assert !simulate.model(sim).open

  let sim = simulate.message(sim, tooltip.TimerFired(timer))
  assert simulate.model(sim).open
  assert query.has(
    simulate.view(sim),
    query.and(query.class("ui-tooltip-panel"), query.data("state", "open")),
  )

  let sim = simulate.message(sim, tooltip.PointerLeft)
  assert !simulate.model(sim).open
}

pub fn leaving_before_delay_cancels_test() {
  let sim = start() |> simulate.message(tooltip.PointerEntered)
  let timer = simulate.model(sim).timer
  let sim =
    sim
    |> simulate.message(tooltip.PointerLeft)
    |> simulate.message(tooltip.TimerFired(timer))
  assert !simulate.model(sim).open
}

pub fn zero_delay_opens_at_once_test() {
  let sim =
    start()
    |> simulate.message(tooltip.ParentSetDelay(0))
    |> simulate.message(tooltip.PointerEntered)
  assert simulate.model(sim).open
}

pub fn focus_opens_and_escape_hides_test() {
  let sim = start() |> simulate.event(on: trigger(), name: "focusin", data: [])
  assert simulate.model(sim).open

  let sim =
    simulate.event(sim, on: trigger(), name: "keydown", data: [
      #("key", json.string("Escape")),
    ])
  assert !simulate.model(sim).open
  assert simulate.model(sim).suppressed

  // Hovering again while still focused does not bring it back...
  let sim = simulate.message(sim, tooltip.PointerEntered)
  assert !simulate.model(sim).open

  // ...until focus leaves and comes back.
  let sim =
    sim
    |> simulate.message(tooltip.PointerLeft)
    |> simulate.event(on: trigger(), name: "focusout", data: [])
    |> simulate.event(on: trigger(), name: "focusin", data: [])
  assert simulate.model(sim).open
}

pub fn press_hides_test() {
  let sim =
    start()
    |> simulate.event(on: trigger(), name: "focusin", data: [])
    |> simulate.event(on: trigger(), name: "pointerdown", data: [])
  assert !simulate.model(sim).open
}

pub fn layer_escape_hides_test() {
  let sim =
    start()
    |> simulate.event(on: trigger(), name: "focusin", data: [])
    |> simulate.message(tooltip.UserDismissed(overlay_dom.Escape))
  assert !simulate.model(sim).open
}

pub fn controlled_test() {
  let sim =
    start()
    |> simulate.message(tooltip.ParentSetOpen(True))
    |> simulate.event(on: trigger(), name: "pointerdown", data: [])
  assert simulate.model(sim).open
}

pub fn placement_test() {
  assert tooltip.to_placement(tooltip.Top, tooltip.Centre) == placement.Top
  assert tooltip.to_placement(tooltip.Left, tooltip.End) == placement.LeftEnd
}

pub fn tooltip_view_markup_test() {
  tooltip.view(
    [tooltip.side(tooltip.Right), tooltip.align(tooltip.End)],
    popover: tooltip.popover([tooltip.offset(10.0)], [html.text("Save")]),
    trigger: tooltip.trigger([tooltip.delay(100)], [
      html.button([], [html.text("S")]),
    ]),
  )
  |> element.to_string
  |> birdie.snap(title: "tooltip view markup")
}

pub fn tooltip_activate_dismiss_decoders_test() {
  let on = query.element(query.tag(tooltip.name))
  let view = fn(_) {
    tooltip.view(
      [tooltip.on_activate(True), tooltip.on_dismiss(False)],
      popover: tooltip.popover([], []),
      trigger: tooltip.trigger([], []),
    )
  }
  let sim =
    simulate.start(
      lustre.simple(fn(_) { False }, fn(_, msg) { msg }, view),
      Nil,
    )
    |> simulate.event(on:, name: "tooltip/trigger:activate", data: [
      #("detail", json.null()),
    ])
  assert simulate.model(sim)
  let sim =
    simulate.event(sim, on:, name: "tooltip/trigger:dismiss", data: [
      #("detail", json.null()),
    ])
  assert !simulate.model(sim)
}

pub fn tooltip_default_open_test() {
  let sim =
    simulate.start(tooltip.app(), Nil)
    |> simulate.message(tooltip.ParentSetDefaultOpen(True))
  assert simulate.model(sim).open
  let sim =
    simulate.start(tooltip.app(), Nil)
    |> simulate.message(tooltip.ParentSetOpen(False))
    |> simulate.message(tooltip.ParentSetDefaultOpen(True))
  assert !simulate.model(sim).open
}
