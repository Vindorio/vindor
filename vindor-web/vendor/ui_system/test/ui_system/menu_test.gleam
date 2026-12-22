import birdie
import gleam/json
import lustre/dev/query
import lustre/dev/simulate
import lustre/element
import lustre/element/html
import ui_system/button
import ui_system/internal/overlay_dom
import ui_system/menu.{Item}

pub fn menu_markup_test() {
  menu.menu([], trigger: button.button([], [html.text("Options")]), items: [
    menu.group_label("Post"),
    menu.item(value: "copy", label: "Copy link"),
    menu.item_of([menu.disabled(True)], value: "pin", children: [
      menu.icon(html.text("📌")),
      html.text("Pin"),
      menu.shortcut("⌘P"),
    ]),
    menu.separator(),
    menu.destructive_item(value: "delete", label: "Delete"),
  ])
  |> element.to_string
  |> birdie.snap(title: "menu markup")
}

pub fn menu_group_markup_test() {
  menu.group(label: "Share", items: [menu.item(value: "copy", label: "Copy")])
  |> element.to_string
  |> birdie.snap(title: "menu group markup")
}

const items = [
  Item("translate", "Translate", False),
  Item("copy", "Copy post text", False),
  Item("pin", "Pin to profile", True),
  Item("mute", "Mute thread", False),
  Item("mute-words", "Mute words", False),
]

fn start() {
  simulate.start(menu.app(), Nil)
  |> simulate.message(menu.ItemsChanged(items))
}

fn trigger() {
  query.element(query.attribute("name", "trigger"))
}

fn list() {
  query.element(query.attribute("name", "menu"))
}

fn press(sim, on target, key key) {
  simulate.event(sim, on: target, name: "keydown", data: [
    #("key", json.string(key)),
  ])
}

pub fn trigger_keys_open_on_first_or_last_test() {
  let sim = start() |> press(on: trigger(), key: "ArrowDown")
  assert simulate.model(sim).open
  assert simulate.model(sim).active == 0

  let sim = start() |> press(on: trigger(), key: "ArrowUp")
  assert simulate.model(sim).active == 4

  let sim = start() |> simulate.click(on: trigger())
  assert simulate.model(sim).open
  assert simulate.model(sim).active == 0
}

pub fn arrows_skip_disabled_and_wrap_test() {
  let sim =
    start()
    |> press(on: trigger(), key: "Enter")
    |> press(on: list(), key: "ArrowDown")
    |> press(on: list(), key: "ArrowDown")
  // "Pin to profile" is disabled.
  assert simulate.model(sim).active == 3

  let sim =
    sim
    |> press(on: list(), key: "ArrowDown")
    |> press(on: list(), key: "ArrowDown")
  assert simulate.model(sim).active == 0

  let sim = press(sim, on: list(), key: "ArrowUp")
  assert simulate.model(sim).active == 4
  let sim = press(sim, on: list(), key: "Home")
  assert simulate.model(sim).active == 0
  let sim = press(sim, on: list(), key: "End")
  assert simulate.model(sim).active == 4
}

pub fn typeahead_test() {
  let sim =
    start()
    |> press(on: trigger(), key: "ArrowDown")
    |> press(on: list(), key: "m")
  assert simulate.model(sim).active == 3

  // Typing more of the label refines in place.
  let sim = sim |> press(on: list(), key: "u") |> press(on: list(), key: "t")
  assert simulate.model(sim).active == 3

  // After the pause, the same letter again cycles to the next match.
  let timer = simulate.model(sim).timer
  let sim =
    sim
    |> simulate.message(menu.TypeaheadExpired(timer))
    |> press(on: list(), key: "m")
  assert simulate.model(sim).active == 4

  // Disabled items are never matched.
  let sim =
    sim
    |> simulate.message(menu.TypeaheadExpired(simulate.model(sim).timer))
    |> press(on: list(), key: "p")
  assert simulate.model(sim).active == 4
}

pub fn enter_selects_and_closes_test() {
  let sim =
    start()
    |> press(on: trigger(), key: "ArrowDown")
    |> press(on: list(), key: "ArrowDown")
    |> press(on: list(), key: " ")
  assert !simulate.model(sim).open
  assert simulate.model(sim).active == -1
}

pub fn click_item_test() {
  let sim =
    start()
    |> simulate.click(on: trigger())
    |> simulate.event(on: list(), name: "click", data: [
      #(
        "target",
        json.object([
          #("dataset", json.object([#("value", json.string("pin"))])),
        ]),
      ),
    ])
  // Disabled: nothing happens.
  assert simulate.model(sim).open

  let sim =
    simulate.event(sim, on: list(), name: "click", data: [
      #(
        "target",
        json.object([
          #("dataset", json.object([#("value", json.string("copy"))])),
        ]),
      ),
    ])
  assert !simulate.model(sim).open
}

pub fn hover_moves_focus_test() {
  let sim =
    start()
    |> simulate.click(on: trigger())
    |> simulate.event(on: list(), name: "mouseover", data: [
      #(
        "target",
        json.object([
          #("dataset", json.object([#("value", json.string("mute"))])),
        ]),
      ),
    ])
  assert simulate.model(sim).active == 3
}

pub fn escape_tab_and_outside_close_test() {
  let open = start() |> simulate.click(on: trigger())
  assert !simulate.model(press(open, on: list(), key: "Escape")).open
  assert !simulate.model(press(open, on: list(), key: "Tab")).open
  assert !simulate.model(simulate.message(
    open,
    menu.UserDismissed(overlay_dom.Outside),
  )).open
}

pub fn controlled_lands_when_parent_opens_test() {
  let sim =
    start()
    |> simulate.message(menu.ParentSetOpen(False))
    |> press(on: trigger(), key: "ArrowUp")
  assert !simulate.model(sim).open

  let sim = simulate.message(sim, menu.ParentSetOpen(True))
  assert simulate.model(sim).open
  assert simulate.model(sim).active == 4
}
