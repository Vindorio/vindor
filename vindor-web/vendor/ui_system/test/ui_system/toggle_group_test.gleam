import birdie
import gleam/option.{None, Some}
import lustre/dev/query
import lustre/dev/simulate.{type Simulation}
import lustre/element
import ui_system/internal/disclosure_sim.{key, last_was_handled}
import ui_system/toggle_group.{
  Info, ParentSetDefault, ParentSetItems, ParentSetLoop, ParentSetMultiple,
  ParentSetRequired, ParentSetValue, ParentSetVertical,
}

fn item(index: String) {
  query.element(matching: query.id("item-" <> index))
}

fn start() {
  simulate.start(toggle_group.app(), Nil)
  |> simulate.message(
    ParentSetItems([
      Info(value: "left", label: "Left"),
      Info(value: "center", label: "Center"),
      Info(value: "right", label: "Right"),
    ]),
  )
}

fn pressed(
  sim: Simulation(toggle_group.Model, toggle_group.Msg),
) -> List(String) {
  simulate.model(sim).value
}

fn tab_stop(sim) -> Int {
  toggle_group.tab_stop(simulate.model(sim))
}

pub fn toggle_group_constructor_test() {
  toggle_group.toggle_group(
    [
      toggle_group.label("Alignment"),
      toggle_group.multiple(),
      toggle_group.default_value(["left", "right"]),
      toggle_group.vertical(),
      toggle_group.loop(False),
      toggle_group.small(),
    ],
    [
      toggle_group.item(value: "left", label: "Left"),
      toggle_group.item(value: "right", label: "Right"),
    ],
  )
  |> element.to_string
  |> birdie.snap(title: "toggle group constructor")
}

pub fn toggle_group_shadow_view_test() {
  start()
  |> simulate.message(ParentSetDefault(["center"]))
  |> simulate.view
  |> element.to_readable_string
  |> birdie.snap(title: "toggle group shadow view center pressed")
}

pub fn toggle_group_single_test() {
  let sim = start() |> simulate.click(on: item("0"))
  assert pressed(sim) == ["left"]
  let sim = simulate.click(sim, on: item("2"))
  assert pressed(sim) == ["right"]
  assert query.has(
    in: simulate.view(sim),
    matching: query.and(query.id("item-2"), query.aria("pressed", "true")),
  )
  // Pressing the pressed one clears it...
  let sim = simulate.click(sim, on: item("2"))
  assert pressed(sim) == []
  // ...unless required.
  let sim =
    sim
    |> simulate.message(ParentSetRequired(True))
    |> simulate.click(on: item("1"))
    |> simulate.click(on: item("1"))
  assert pressed(sim) == ["center"]
}

pub fn toggle_group_multiple_test() {
  let sim =
    start()
    |> simulate.message(ParentSetMultiple(True))
    |> simulate.click(on: item("2"))
    |> simulate.click(on: item("0"))
  assert pressed(sim) == ["right", "left"]
  let sim = simulate.click(sim, on: item("2"))
  assert pressed(sim) == ["left"]
  // Required keeps the last one.
  let sim =
    sim
    |> simulate.message(ParentSetRequired(True))
    |> simulate.click(on: item("0"))
  assert pressed(sim) == ["left"]
}

pub fn toggle_group_roving_tab_stop_test() {
  // No focus yet: the first pressed item, or else the first item.
  let sim = start()
  assert tab_stop(sim) == 0
  let sim = simulate.message(sim, ParentSetDefault(["right"]))
  assert tab_stop(sim) == 2
  assert query.has(
    in: simulate.view(sim),
    matching: query.and(query.id("item-2"), query.attribute("tabindex", "0")),
  )
  // Arrow keys move the tab stop (and focus) without pressing anything.
  let sim = key(sim, on: item("2"), key: "ArrowLeft")
  assert tab_stop(sim) == 1
  assert pressed(sim) == ["right"]
  let sim = key(sim, on: item("1"), key: "Home")
  assert tab_stop(sim) == 0
  let sim = key(sim, on: item("0"), key: "ArrowLeft")
  assert tab_stop(sim) == 2
  let sim = key(sim, on: item("2"), key: "End")
  assert tab_stop(sim) == 2
}

pub fn toggle_group_no_loop_test() {
  let sim =
    start()
    |> simulate.message(ParentSetLoop(False))
    |> key(on: item("2"), key: "ArrowRight")
  assert tab_stop(sim) == 2
  let sim = key(sim, on: item("0"), key: "ArrowLeft")
  assert tab_stop(sim) == 0
}

pub fn toggle_group_vertical_test() {
  let sim =
    start()
    |> simulate.message(ParentSetVertical(True))
    |> key(on: item("0"), key: "ArrowDown")
  assert tab_stop(sim) == 1
  let sim = key(sim, on: item("1"), key: "ArrowRight")
  assert !last_was_handled(sim)
}

pub fn toggle_group_controlled_test() {
  let sim =
    start()
    |> simulate.message(ParentSetValue(Some(["left"])))
    |> simulate.click(on: item("1"))
  assert pressed(sim) == ["left"]
  let sim = simulate.message(sim, ParentSetDefault(["right"]))
  assert pressed(sim) == ["left"]
  let sim = simulate.message(sim, ParentSetValue(Some(["center"])))
  assert pressed(sim) == ["center"]
  let sim =
    sim
    |> simulate.message(ParentSetValue(None))
    |> simulate.click(on: item("2"))
  assert pressed(sim) == ["right"]
}
