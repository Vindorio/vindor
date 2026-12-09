import birdie
import gleam/option.{None, Some}
import lustre/dev/query
import lustre/dev/simulate
import lustre/element
import lustre/element/html
import ui_system/internal/disclosure_sim.{key, last_was_handled}
import ui_system/role
import ui_system/tabs.{
  Info, ParentSetDefault, ParentSetLabel, ParentSetManual, ParentSetTabs,
  ParentSetValue, ParentSetVertical,
}

fn tab(index: String) {
  query.element(matching: query.id("tab-" <> index))
}

fn start() {
  simulate.start(tabs.app(), Nil)
  |> simulate.message(
    ParentSetTabs([
      Info(value: "following", label: "Following", unread: False),
      Info(value: "discover", label: "Discover", unread: True),
      Info(value: "likes", label: "Likes", unread: False),
    ]),
  )
}

fn selected(sim) -> String {
  tabs.active(simulate.model(sim))
}

pub fn tabs_constructor_test() {
  tabs.tabs(
    [tabs.label("Feeds"), tabs.default_value("discover"), role.accent()],
    [
      tabs.tab(
        value: "following",
        label: "Following",
        content: html.p([], [html.text("People you follow.")]),
      ),
      tabs.tab(
        value: "discover",
        label: "Discover",
        content: html.p([], [html.text("Popular now.")]),
      )
        |> tabs.unread(True),
    ],
  )
  |> element.to_string
  |> birdie.snap(title: "tabs constructor")
}

pub fn tabs_variants_constructor_test() {
  tabs.tabs([tabs.pills(), tabs.vertical(), tabs.manual(), tabs.full_width()], [
    tabs.tab(value: "a", label: "A", content: html.text("a")),
  ])
  |> element.to_string
  |> birdie.snap(title: "tabs variants constructor")
}

pub fn tabs_shadow_view_test() {
  start()
  |> simulate.message(ParentSetLabel("Feeds"))
  |> simulate.view
  |> element.to_readable_string
  |> birdie.snap(title: "tabs shadow view")
}

pub fn tabs_first_tab_by_default_test() {
  let sim = start()
  assert selected(sim) == "following"
  assert query.has(
    in: simulate.view(sim),
    matching: query.and(query.id("tab-0"), query.aria("selected", "true")),
  )
  assert query.has(
    in: simulate.view(sim),
    matching: query.and(query.id("tab-0"), query.attribute("tabindex", "0")),
  )
  assert query.has(
    in: simulate.view(sim),
    matching: query.and(query.id("tab-1"), query.attribute("tabindex", "-1")),
  )
  // An unknown default falls back to the first tab too.
  assert selected(simulate.message(sim, ParentSetDefault("nope")))
    == "following"
}

pub fn tabs_click_test() {
  let sim = start() |> simulate.click(on: tab("2"))
  assert selected(sim) == "likes"
  assert query.has(
    in: simulate.view(sim),
    matching: query.and(query.id("panel-0"), query.attribute("hidden", "")),
  )
  assert !query.has(
    in: simulate.view(sim),
    matching: query.and(query.id("panel-2"), query.attribute("hidden", "")),
  )
}

pub fn tabs_automatic_activation_test() {
  let sim = start() |> key(on: tab("0"), key: "ArrowRight")
  assert selected(sim) == "discover"
  let sim = key(sim, on: tab("1"), key: "End")
  assert selected(sim) == "likes"
  // Wraps around.
  let sim = key(sim, on: tab("2"), key: "ArrowRight")
  assert selected(sim) == "following"
  let sim = key(sim, on: tab("0"), key: "ArrowLeft")
  assert selected(sim) == "likes"
  let sim = key(sim, on: tab("2"), key: "Home")
  assert selected(sim) == "following"
  // Up/Down belong to vertical tabs.
  let sim = key(sim, on: tab("0"), key: "ArrowDown")
  assert !last_was_handled(sim)
}

pub fn tabs_vertical_keys_test() {
  let sim =
    start()
    |> simulate.message(ParentSetVertical(True))
    |> key(on: tab("0"), key: "ArrowDown")
  assert selected(sim) == "discover"
  assert query.has(
    in: simulate.view(sim),
    matching: query.aria("orientation", "vertical"),
  )
  let sim = key(sim, on: tab("1"), key: "ArrowRight")
  assert !last_was_handled(sim)
}

pub fn tabs_manual_activation_test() {
  let sim =
    start()
    |> simulate.message(ParentSetManual(True))
    |> key(on: tab("0"), key: "ArrowRight")
  // Focus moved (an effect), the selection did not.
  assert last_was_handled(sim)
  assert selected(sim) == "following"
  // Enter/Space click the focused tab.
  let sim = simulate.click(sim, on: tab("1"))
  assert selected(sim) == "discover"
}

pub fn tabs_controlled_test() {
  let sim =
    start()
    |> simulate.message(ParentSetValue(Some("discover")))
    |> simulate.click(on: tab("2"))
    |> key(on: tab("1"), key: "ArrowRight")
  assert selected(sim) == "discover"
  let sim = simulate.message(sim, ParentSetDefault("likes"))
  assert selected(sim) == "discover"
  let sim = simulate.message(sim, ParentSetValue(Some("likes")))
  assert selected(sim) == "likes"
  let sim =
    sim
    |> simulate.message(ParentSetValue(None))
    |> simulate.click(on: tab("0"))
  assert selected(sim) == "following"
}

pub fn tabs_view_constructor_test() {
  // lustre_ui's API: rich triggers, panels matched by name, duplicates and
  // orphans dropped, list and content attributes on the element.
  tabs.view(
    attributes: [tabs.default_value("b")],
    list: tabs.list([tabs.vertical(), tabs.loop(False)], [
      tabs.trigger(name: "a", attributes: [], children: [
        html.strong([], [html.text("A")]),
      ]),
      tabs.indicator([], []),
      tabs.trigger(name: "b", attributes: [], children: [html.text("B")]),
      tabs.trigger(name: "b", attributes: [], children: [html.text("dup")]),
      tabs.trigger(name: "", attributes: [], children: [html.text("empty")]),
    ]),
    content: tabs.content([tabs.automatic_activation(False)], [
      tabs.panel(name: "a", attributes: [], children: [html.text("Panel A")]),
      tabs.panel(name: "b", attributes: [], children: [html.text("Panel B")]),
      tabs.panel(name: "c", attributes: [], children: [html.text("orphan")]),
    ]),
  )
  |> element.to_string
  |> birdie.snap(title: "tabs view constructor")
}

pub fn tabs_loop_false_stops_at_ends_test() {
  // With looping (the default) ArrowLeft on the first tab wraps to the last.
  assert selected(key(start(), on: tab("0"), key: "ArrowLeft")) == "likes"
  let sim =
    start()
    |> simulate.message(tabs.ParentSetLoop(False))
    |> key(on: tab("0"), key: "ArrowLeft")
  assert selected(sim) == "following"
}
