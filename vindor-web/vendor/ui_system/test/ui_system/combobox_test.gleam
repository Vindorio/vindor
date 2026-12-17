import birdie
import gleam/json
import gleam/list
import lustre
import lustre/dev/query
import lustre/dev/simulate
import lustre/element
import lustre/element/html
import ui_system/combobox.{Item}

const options = [
  Item("gleam", "Gleam"),
  Item("elixir", "Elixir"),
  Item("erlang", "Erlang"),
  Item("lfe", "Lisp Flavoured Erlang"),
  Item("rust", "Rust"),
]

pub fn combobox_markup_test() {
  combobox.combobox(
    [
      combobox.value("gleam"),
      combobox.placeholder("Pick a language"),
      combobox.label("Language"),
      combobox.empty_message("Nothing"),
    ],
    [
      combobox.option(value: "gleam", label: "Gleam"),
      combobox.option(value: "elixir", label: "Elixir"),
    ],
  )
  |> element.to_string
  |> birdie.snap(title: "combobox markup")
}

fn start() {
  simulate.start(combobox.app(), Nil)
  |> simulate.message(combobox.OptionsChanged(options))
}

fn input() {
  query.element(query.class("ui-combobox-input"))
}

fn key(sim, name) {
  simulate.event(sim, on: input(), name: "keydown", data: [
    #("key", json.string(name)),
  ])
}

fn values(model) {
  combobox.filtered(model)
  |> list.map(fn(option: combobox.Item) { option.value })
}

pub fn typing_filters_and_opens_test() {
  let sim = start() |> simulate.input(on: input(), value: "ER")
  let model = simulate.model(sim)
  assert model.open
  assert values(model) == ["erlang", "lfe"]
  assert model.active == 0

  // The open list, with the match highlighted.
  query.find(
    in: simulate.view(sim),
    matching: query.element(query.class("ui-combobox-panel")),
  )
  |> fn(found) {
    let assert Ok(panel) = found
    panel
  }
  |> element.to_readable_string
  |> birdie.snap(title: "combobox filtered list")
}

pub fn arrows_and_enter_pick_test() {
  let sim =
    start()
    |> key("ArrowDown")
  let model = simulate.model(sim)
  assert model.open
  assert model.active == 0

  let sim = sim |> key("ArrowDown") |> key("ArrowDown")
  assert simulate.model(sim).active == 2

  // ArrowUp from the first option wraps to the last.
  let sim = sim |> key("Home") |> key("ArrowUp")
  assert simulate.model(sim).active == 4
  let sim = sim |> key("End")
  assert simulate.model(sim).active == 4

  let sim = sim |> key("ArrowUp") |> key("Enter")
  let model = simulate.model(sim)
  assert !model.open
  assert model.value == "lfe"
  assert combobox.input_text(model) == "Lisp Flavoured Erlang"
}

pub fn reopening_starts_on_the_selection_test() {
  let sim =
    start()
    |> simulate.message(combobox.ParentSetDefaultValue("erlang"))
    |> simulate.click(on: input())
  assert simulate.model(sim).active == 2
}

pub fn escape_closes_then_clears_test() {
  let sim =
    start()
    |> simulate.message(combobox.ParentSetDefaultValue("rust"))
    |> simulate.input(on: input(), value: "gl")
    |> key("Escape")
  let model = simulate.model(sim)
  assert !model.open
  assert model.value == "rust"

  let sim = key(sim, "Escape")
  let model = simulate.model(sim)
  assert model.value == ""
  assert combobox.input_text(model) == ""
}

pub fn click_option_test() {
  let sim =
    start()
    |> simulate.click(on: input())
    |> simulate.click(on: query.element(query.id("ui-combobox-option-1")))
  assert simulate.model(sim).value == "elixir"
}

pub fn no_matches_test() {
  let sim = start() |> simulate.input(on: input(), value: "zig")
  assert combobox.filtered(simulate.model(sim)) == []
  assert query.has(
    simulate.view(sim),
    query.and(query.class("ui-combobox-empty"), query.text("No matches")),
  )
}

pub fn blur_reverts_text_test() {
  let sim =
    start()
    |> simulate.message(combobox.ParentSetDefaultValue("gleam"))
    |> simulate.input(on: input(), value: "ru")
    |> simulate.event(on: input(), name: "blur", data: [])
  let model = simulate.model(sim)
  assert !model.open
  assert combobox.input_text(model) == "Gleam"
}

pub fn controlled_waits_for_parent_test() {
  let sim =
    start()
    |> simulate.message(combobox.ParentSetValue("gleam"))
    |> key("ArrowDown")
    |> key("ArrowDown")
    |> key("Enter")
  // The pick is reported, but the value only changes when the parent says.
  assert simulate.model(sim).value == "gleam"
  let sim = simulate.message(sim, combobox.ParentSetValue("elixir"))
  assert combobox.input_text(simulate.model(sim)) == "Elixir"
}

pub fn highlight_test() {
  combobox.highlight("Lisp Flavoured Erlang", "ERL")
  |> html.span([], _)
  |> element.to_string
  |> birdie.snap(title: "combobox highlight")
}

pub fn change_detail_test() {
  // lustre_ui's detail shape: `{ value }`.
  let view = fn(_) {
    combobox.combobox([combobox.on_change(fn(value) { value })], [])
  }
  let sim =
    simulate.start(lustre.simple(fn(_) { "" }, fn(_, msg) { msg }, view), Nil)
    |> simulate.event(
      on: query.element(query.tag(combobox.name)),
      name: "change",
      data: [#("detail", json.object([#("value", json.string("gleam"))]))],
    )
  assert simulate.model(sim) == "gleam"
}
