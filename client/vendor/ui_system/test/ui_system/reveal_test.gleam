import birdie
import lustre/dev/simulate
import lustre/element
import ui_system/reveal
import ui_system/tween

pub fn reveal_markup_test() {
  reveal.reveal([
    reveal.value("Hello there"),
    reveal.by_character(),
    reveal.duration(400),
    reveal.stagger(20),
    reveal.easing_function(tween.Back(tween.Out)),
    reveal.once(),
  ])
  |> element.to_string
  |> birdie.snap(title: "reveal markup")
}

pub fn words_view_test() {
  simulate.start(reveal.component(), Nil)
  |> simulate.message(reveal.TextChanged("What's  up, Bluesky?"))
  |> simulate.message(reveal.EasingChanged(tween.Linear))
  |> simulate.message(reveal.VisibilityChanged(True))
  |> simulate.view
  |> element.to_string
  |> birdie.snap(title: "reveal words visible")
}

pub fn characters_view_test() {
  simulate.start(reveal.component(), Nil)
  |> simulate.message(reveal.TextChanged("Hi you"))
  |> simulate.message(reveal.SplitChanged(reveal.Characters))
  |> simulate.message(reveal.EasingChanged(tween.Linear))
  |> simulate.view
  |> element.to_string
  |> birdie.snap(title: "reveal characters hidden")
}

pub fn replays_unless_once_test() {
  let sim =
    simulate.start(reveal.component(), Nil)
    |> simulate.message(reveal.VisibilityChanged(True))
    |> simulate.message(reveal.VisibilityChanged(False))
  let assert False = simulate.model(sim).visible

  let sim =
    simulate.start(reveal.component(), Nil)
    |> simulate.message(reveal.OnceChanged(True))
    |> simulate.message(reveal.VisibilityChanged(False))
  let assert False = simulate.model(sim).visible
  let sim =
    sim
    |> simulate.message(reveal.VisibilityChanged(True))
    |> simulate.message(reveal.VisibilityChanged(False))
  let assert True = simulate.model(sim).visible
}
