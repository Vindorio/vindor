import birdie
import lustre/dev/simulate
import lustre/element
import lustre/element/html
import lustre/event
import ui_system/button
import ui_system/dialog
import ui_system/prompt

pub fn dialog_markup_test() {
  dialog.dialog([dialog.open(True), dialog.on_close("closed")], [
    dialog.header([], [
      dialog.title([], [html.text("Edit profile")]),
      dialog.close_button([]),
    ]),
    dialog.description([], [html.text("Changes show on your profile.")]),
    dialog.body([], [html.text("…")]),
    dialog.footer([], [
      button.button([dialog.closes(), button.soft()], [html.text("Cancel")]),
      button.button([event.on_click("saved")], [html.text("Save")]),
    ]),
  ])
  |> element.to_string
  |> birdie.snap(title: "dialog markup")
}

pub fn prompt_markup_test() {
  prompt.prompt([dialog.open(False)], [
    prompt.title([], [html.text("Delete post?")]),
    prompt.description([], [html.text("This can't be undone.")]),
    prompt.actions([], [
      prompt.confirm([prompt.danger()], [html.text("Delete")]),
      prompt.cancel([], [html.text("Cancel")]),
    ]),
  ])
  |> element.to_string
  |> birdie.snap(title: "prompt markup")
}

pub fn controlled_stays_open_on_dismiss_test() {
  let sim =
    simulate.start(dialog.component(), Nil)
    |> simulate.message(dialog.OpenChanged(True))
    |> simulate.message(dialog.Dismissed("escape"))
  let assert dialog.Model(open: True, controlled: True) = simulate.model(sim)

  let sim = simulate.message(sim, dialog.OpenChanged(False))
  let assert dialog.Model(open: False, controlled: True) = simulate.model(sim)
}

pub fn uncontrolled_closes_itself_test() {
  let sim =
    simulate.start(dialog.component(), Nil)
    |> simulate.message(dialog.DefaultOpenChanged(True))
  let assert dialog.Model(open: True, controlled: False) = simulate.model(sim)

  let sim = simulate.message(sim, dialog.Dismissed("backdrop"))
  let assert dialog.Model(open: False, controlled: False) = simulate.model(sim)
}

pub fn default_open_ignored_when_controlled_test() {
  let sim =
    simulate.start(dialog.component(), Nil)
    |> simulate.message(dialog.OpenChanged(False))
    |> simulate.message(dialog.DefaultOpenChanged(True))
  let assert dialog.Model(open: False, controlled: True) = simulate.model(sim)
}
