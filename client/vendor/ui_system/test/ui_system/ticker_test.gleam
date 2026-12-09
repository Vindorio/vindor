import birdie
import lustre/dev/simulate
import lustre/element
import ui_system/ticker
import ui_system/tween

pub fn ticker_markup_test() {
  ticker.ticker([
    ticker.value(42),
    ticker.duration(600),
    ticker.easing(tween.Quartic(tween.Out)),
  ])
  |> element.to_string
  |> birdie.snap(title: "ticker markup")
}

pub fn first_value_shows_at_once_test() {
  let sim =
    simulate.start(ticker.component(), Nil)
    |> simulate.message(ticker.ValueChanged(120))
  let model = simulate.model(sim)
  let assert 120.0 = model.shown
  let assert 0 = model.animation
  simulate.view(sim)
  |> element.to_string
  |> birdie.snap(title: "ticker view")
}

pub fn counts_between_values_test() {
  let sim =
    simulate.start(ticker.component(), Nil)
    |> simulate.message(ticker.EasingChanged(tween.Linear))
    |> simulate.message(ticker.ValueChanged(100))
    |> simulate.message(ticker.ValueChanged(200))
    |> simulate.message(ticker.Frame(animation: 1, progress: 0.25))
  let assert 125.0 = simulate.model(sim).shown
  let assert 200 = simulate.model(sim).target

  // A new value mid-way starts from the number on screen, and frames from
  // the old animation are ignored.
  let sim =
    sim
    |> simulate.message(ticker.ValueChanged(25))
    |> simulate.message(ticker.Frame(animation: 1, progress: 1.0))
  let assert 125.0 = simulate.model(sim).shown
  let sim = simulate.message(sim, ticker.Frame(animation: 2, progress: 0.5))
  let assert 75.0 = simulate.model(sim).shown
  let sim = simulate.message(sim, ticker.Frame(animation: 2, progress: 1.0))
  let assert 25.0 = simulate.model(sim).shown
}

pub fn same_value_does_not_animate_test() {
  let sim =
    simulate.start(ticker.component(), Nil)
    |> simulate.message(ticker.ValueChanged(5))
    |> simulate.message(ticker.ValueChanged(5))
  let assert 0 = simulate.model(sim).animation
}
