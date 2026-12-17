import birdie
import gleam/json
import gleam/option.{None, Some}
import lustre
import lustre/dev/query
import lustre/dev/simulate
import lustre/element
import lustre/element/html
import ui_system/collapse

fn trigger() {
  query.element(matching: query.id("trigger"))
}

pub fn collapse_constructor_test() {
  collapse.collapse(
    [
      collapse.default_expanded(True),
      collapse.duration(200),
      collapse.no_chevron(),
    ],
    trigger: html.text("Show details"),
    content: html.p([], [html.text("Hidden until expanded.")]),
  )
  |> element.to_string
  |> birdie.snap(title: "collapse constructor")
}

pub fn collapse_controlled_constructor_test() {
  collapse.collapse(
    [collapse.expanded(False)],
    trigger: html.text("More"),
    content: html.text("Less"),
  )
  |> element.to_string
  |> birdie.snap(title: "collapse controlled constructor")
}

pub fn collapse_shadow_view_test() {
  simulate.start(collapse.app(), Nil)
  |> simulate.view
  |> element.to_readable_string
  |> birdie.snap(title: "collapse shadow view closed")
}

pub fn collapse_uncontrolled_toggles_test() {
  let sim =
    simulate.start(collapse.app(), Nil)
    |> simulate.click(on: trigger())
  assert simulate.model(sim).expanded
  assert query.has(
    in: simulate.view(sim),
    matching: query.and(query.id("trigger"), query.aria("expanded", "true")),
  )
  assert query.has(
    in: simulate.view(sim),
    matching: query.and(query.id("panel"), query.data("state", "open")),
  )

  let sim = simulate.click(sim, on: trigger())
  assert !simulate.model(sim).expanded
}

pub fn collapse_default_expanded_test() {
  let sim =
    simulate.start(collapse.app(), Nil)
    |> simulate.message(collapse.ParentSetDefault(True))
  assert simulate.model(sim).expanded
}

pub fn collapse_controlled_waits_for_parent_test() {
  let sim =
    simulate.start(collapse.app(), Nil)
    |> simulate.message(collapse.ParentSetExpanded(Some(False)))
    |> simulate.click(on: trigger())
  // The element emits a change but does not open until the parent agrees.
  assert !simulate.model(sim).expanded
  // A default never overrides a controlled value.
  let sim = simulate.message(sim, collapse.ParentSetDefault(True))
  assert !simulate.model(sim).expanded

  let sim = simulate.message(sim, collapse.ParentSetExpanded(Some(True)))
  assert simulate.model(sim).expanded

  // Removing `expanded` hands the state back, keeping the current value.
  let sim =
    sim
    |> simulate.message(collapse.ParentSetExpanded(None))
    |> simulate.click(on: trigger())
  assert !simulate.model(sim).expanded
}

pub fn collapse_change_decoder_test() {
  // on_change reads `detail` from the widget's own event.
  let sim =
    simulate.start(
      lustre_app(fn() {
        collapse.collapse(
          [collapse.on_change(fn(open) { open })],
          trigger: element.none(),
          content: element.none(),
        )
      }),
      Nil,
    )
    |> simulate.event(
      on: query.element(matching: query.tag(collapse.name)),
      name: "change",
      data: [#("detail", json.object([#("expanded", json.bool(True))]))],
    )
  assert simulate.model(sim) == True
}

pub fn collapse_expand_collapse_events_test() {
  let view = fn() {
    collapse.collapse(
      [collapse.on_expand(True), collapse.on_collapse(False)],
      trigger: element.none(),
      content: element.none(),
    )
  }
  let on = query.element(matching: query.tag(collapse.name))
  let sim =
    simulate.start(lustre_app(view), Nil)
    |> simulate.event(on:, name: "expand", data: [#("detail", json.null())])
  assert simulate.model(sim) == True
  let sim =
    simulate.event(sim, on:, name: "collapse", data: [
      #("detail", json.null()),
    ])
  assert simulate.model(sim) == False
}

pub fn collapse_aria_expanded_controls_test() {
  // lustre_ui controls the state through `aria-expanded`.
  let model =
    simulate.start(collapse.app(), Nil)
    |> simulate.message(collapse.ParentSetExpanded(Some(True)))
    |> simulate.model
  assert model.expanded && model.controlled
  assert element.to_string(collapse.collapse(
      [collapse.expanded(True)],
      trigger: element.none(),
      content: element.none(),
    ))
    == "<lustre-ui-collapse aria-expanded=\"true\"><span slot=\"trigger\"></span></lustre-ui-collapse>"
}

fn lustre_app(view: fn() -> element.Element(Bool)) {
  lustre.simple(fn(_) { False }, fn(_, msg) { msg }, fn(_) { view() })
}
