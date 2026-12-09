import birdie
import gleam/list
import gleam/set
import lustre/dev/simulate
import lustre/element
import ui_system/toast.{Toast}

fn start() {
  simulate.start(toast.component(), Nil)
}

fn ids(sim: simulate.Simulation(toast.Model, toast.Msg)) -> List(String) {
  list.map(simulate.model(sim).items, fn(item: toast.Item) { item.id })
}

pub fn toaster_markup_test() {
  toast.toaster([toast.label("Alerts")])
  |> element.to_string
  |> birdie.snap(title: "toaster markup")
}

pub fn toaster_view_test() {
  start()
  |> simulate.message(toast.Pushed(toast.new("Post saved"), 0.0))
  |> simulate.message(toast.Pushed(
    Toast(
      ..toast.new("Couldn't send"),
      description: "Check your connection.",
      variant: toast.Danger,
    ),
    10.0,
  ))
  |> simulate.message(toast.Pushed(
    Toast(..toast.new("Copied"), id: "copy", variant: toast.Success),
    20.0,
  ))
  |> simulate.view
  |> element.to_string
  |> birdie.snap(title: "toaster with three toasts")
}

pub fn newest_at_the_bottom_test() {
  let sim =
    start()
    |> simulate.message(toast.Pushed(toast.new("One"), 0.0))
    |> simulate.message(toast.Pushed(toast.new("Two"), 1.0))
  let assert ["toast-1", "toast-2"] = ids(sim)
}

pub fn expires_then_removed_test() {
  let sim =
    start()
    |> simulate.message(toast.Pushed(toast.new("One"), 0.0))
    |> simulate.message(toast.Expired("toast-1", 0))
  let assert [toast.Item(leaving: True, ..)] = simulate.model(sim).items
  let sim = simulate.message(sim, toast.Removed("toast-1"))
  let assert [] = ids(sim)
}

pub fn hover_pauses_the_timer_test() {
  let sim =
    start()
    |> simulate.message(toast.Pushed(toast.new("One"), 0.0))
    |> simulate.message(toast.HoverChanged(True, 1000.0))
    // The timeout started before the pause is stale now.
    |> simulate.message(toast.Expired("toast-1", 0))
  let assert [toast.Item(leaving: False, remaining: 2000.0, generation: 1, ..)] =
    simulate.model(sim).items

  // Leaving restarts it with what was left.
  let sim = simulate.message(sim, toast.HoverChanged(False, 5000.0))
  let assert [
    toast.Item(remaining: 2000.0, started_at: 5000.0, generation: 2, ..),
  ] = simulate.model(sim).items
  let sim = simulate.message(sim, toast.Expired("toast-1", 2))
  let assert [toast.Item(leaving: True, ..)] = simulate.model(sim).items
}

pub fn focus_and_hover_both_pause_test() {
  let sim =
    start()
    |> simulate.message(toast.Pushed(toast.new("One"), 0.0))
    |> simulate.message(toast.HoverChanged(True, 100.0))
    |> simulate.message(toast.FocusChanged(True, 200.0))
    |> simulate.message(toast.HoverChanged(False, 300.0))
  // Still focused, so still paused: nothing restarted.
  let assert [toast.Item(generation: 1, remaining: 2900.0, ..)] =
    simulate.model(sim).items
}

pub fn same_id_replaces_test() {
  let sim =
    start()
    |> simulate.message(toast.Pushed(Toast(..toast.new("Saving"), id: "s"), 0.0))
    |> simulate.message(toast.Pushed(Toast(..toast.new("Saved"), id: "s"), 5.0))
  let assert [
    toast.Item(id: "s", generation: 1, toast: Toast(title: "Saved", ..), ..),
  ] = simulate.model(sim).items
}

pub fn property_shows_each_id_once_test() {
  let sim =
    start()
    |> simulate.message(toast.ToastsSet([Toast(..toast.new("A"), id: "a")]))
    |> simulate.message(
      toast.ToastsSet([
        Toast(..toast.new("A"), id: "a"),
        Toast(..toast.new("B"), id: "b"),
      ]),
    )
  // Simulated apps don't run effects, so only the bookkeeping is visible.
  let assert [] = ids(sim)
  let assert 2 = set.size(simulate.model(sim).seen)
}
