import birdie
import gleam/option.{None, Some}
import lustre/dev/query
import lustre/dev/simulate
import lustre/element
import lustre/element/html
import ui_system/accordion.{
  AtMostOne, ExactlyOne, Info, Multi, ParentSetDefault, ParentSetItems,
  ParentSetLevel, ParentSetMode, ParentSetValue,
}
import ui_system/internal/disclosure_sim.{key, last_was_handled}

fn header(index: String) {
  query.element(matching: query.id("header-" <> index))
}

fn items() {
  ParentSetItems([
    Info(value: "a", label: "Alpha"),
    Info(value: "b", label: "Beta"),
    Info(value: "c", label: "Gamma"),
  ])
}

fn start() {
  simulate.start(accordion.app(), Nil)
  |> simulate.message(items())
}

pub fn accordion_constructor_test() {
  accordion.accordion(
    [
      accordion.multi(),
      accordion.default_value(["b"]),
      accordion.heading_level(2),
    ],
    [
      accordion.item(value: "a", label: "Shipping", content: [
        html.p([], [html.text("Two days.")]),
      ]),
      accordion.item(value: "b", label: "Returns", content: [
        html.p([], [html.text("Thirty days.")]),
      ]),
    ],
  )
  |> element.to_string
  |> birdie.snap(title: "accordion constructor")
}

pub fn accordion_shadow_view_test() {
  start()
  |> simulate.message(ParentSetDefault(["b"]))
  |> simulate.view
  |> element.to_readable_string
  |> birdie.snap(title: "accordion shadow view b open")
}

pub fn accordion_toggle_logic_test() {
  assert accordion.toggle(AtMostOne, [], "a") == ["a"]
  assert accordion.toggle(AtMostOne, ["a"], "b") == ["b"]
  assert accordion.toggle(AtMostOne, ["a"], "a") == []
  assert accordion.toggle(ExactlyOne, ["a"], "a") == ["a"]
  assert accordion.toggle(ExactlyOne, ["a"], "b") == ["b"]
  assert accordion.toggle(Multi, ["a"], "b") == ["a", "b"]
  assert accordion.toggle(Multi, ["a", "b"], "a") == ["b"]
}

pub fn accordion_click_at_most_one_test() {
  let sim = start() |> simulate.click(on: header("0"))
  assert simulate.model(sim).open == ["a"]
  assert query.has(
    in: simulate.view(sim),
    matching: query.and(query.id("header-0"), query.aria("expanded", "true")),
  )
  let sim = simulate.click(sim, on: header("1"))
  assert simulate.model(sim).open == ["b"]
  let sim = simulate.click(sim, on: header("1"))
  assert simulate.model(sim).open == []
}

pub fn accordion_multi_test() {
  let sim =
    start()
    |> simulate.message(ParentSetMode(Multi))
    |> simulate.click(on: header("0"))
    |> simulate.click(on: header("2"))
  assert simulate.model(sim).open == ["a", "c"]
}

pub fn accordion_exactly_one_test() {
  // Nothing open: the first item opens on its own.
  let sim = start() |> simulate.message(ParentSetMode(ExactlyOne))
  assert simulate.model(sim).open == ["a"]
  // The open header is locked.
  assert query.has(
    in: simulate.view(sim),
    matching: query.and(query.id("header-0"), query.aria("disabled", "true")),
  )
  let sim = simulate.click(sim, on: header("0"))
  assert simulate.model(sim).open == ["a"]
  let sim = simulate.click(sim, on: header("1"))
  assert simulate.model(sim).open == ["b"]
}

pub fn accordion_controlled_test() {
  let sim =
    start()
    |> simulate.message(ParentSetValue(Some(["a"])))
    |> simulate.click(on: header("1"))
  assert simulate.model(sim).open == ["a"]
  let sim = simulate.message(sim, ParentSetDefault(["c"]))
  assert simulate.model(sim).open == ["a"]
  let sim = simulate.message(sim, ParentSetValue(Some(["b", "c"])))
  assert simulate.model(sim).open == ["b", "c"]
  let sim =
    sim
    |> simulate.message(ParentSetValue(None))
    |> simulate.click(on: header("0"))
  assert simulate.model(sim).open == ["a"]
}

pub fn accordion_keyboard_test() {
  // Arrow keys, Home and End are handled (they move focus, an effect the
  // simulation does not run, so the open items stay as they were).
  let sim = start()
  let moved = key(sim, on: header("0"), key: "ArrowDown")
  assert last_was_handled(moved)
  assert simulate.model(moved).open == []
  assert last_was_handled(key(sim, on: header("2"), key: "ArrowUp"))
  assert last_was_handled(key(sim, on: header("1"), key: "Home"))
  assert last_was_handled(key(sim, on: header("1"), key: "End"))
  // Other keys pass through to the browser (Enter/Space click the button).
  assert !last_was_handled(key(sim, on: header("0"), key: "ArrowRight"))
  assert !last_was_handled(key(sim, on: header("0"), key: "a"))
}

pub fn accordion_heading_level_test() {
  let sim = start() |> simulate.message(ParentSetLevel(2))
  assert query.has(
    in: simulate.view(sim),
    matching: query.and(query.tag("h2"), query.class("ui-accordion-heading")),
  )
}

pub fn accordion_css_variables_test() {
  accordion.accordion(
    [
      accordion.padding(x: "1rem", y: "4px"),
      accordion.border("red"),
      accordion.border_focus("blue"),
      accordion.border_width("2px"),
      accordion.text("green"),
    ],
    [accordion.item(value: "a", label: "A", content: [html.text("a")])],
  )
  |> element.to_string
  |> birdie.snap(title: "accordion css variables")
}
