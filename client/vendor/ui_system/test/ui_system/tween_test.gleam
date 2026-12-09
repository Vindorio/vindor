import gleam/float
import gleam/int
import gleam/list
import gleam/string
import ui_system/tween

fn close(a: Float, b: Float) -> Bool {
  float.loosely_equals(a, b, tolerating: 0.000001)
}

pub fn endpoints_test() {
  use function <- list.each(tween.all())
  let name = tween.to_string(function)
  let assert True = close(tween.ease(function, 0.0), 0.0) as name
  let assert True = close(tween.ease(function, 1.0), 1.0) as name
}

pub fn clamps_progress_test() {
  use function <- list.each(tween.all())
  let assert True = close(tween.ease(function, -1.0), 0.0)
  let assert True = close(tween.ease(function, 2.0), 1.0)
}

fn samples() -> List(Float) {
  int.range(from: 0, to: 101, with: [], run: fn(acc, i) {
    [int.to_float(i) /. 100.0, ..acc]
  })
  |> list.reverse
}

/// Every curve except the overshooting and bouncing ones only ever rises.
pub fn monotonic_test() {
  let rising =
    list.filter(tween.all(), fn(function) {
      case function {
        tween.Elastic(_) | tween.Back(_) | tween.Bounce(_) -> False
        _ -> True
      }
    })
  use function <- list.each(rising)
  let values = list.map(samples(), tween.ease(function, _))
  use #(a, b) <- list.each(list.window_by_2(values))
  let assert True = b >=. a -. 0.000001 as tween.to_string(function)
}

/// The bounded families stay within 0–1; Back and Elastic overshoot.
pub fn range_test() {
  let assert True =
    list.any(samples(), fn(t) { tween.ease(tween.Back(tween.Out), t) >. 1.0 })
  let assert True =
    list.any(samples(), fn(t) { tween.ease(tween.Back(tween.In), t) <. 0.0 })
  use function <- list.each([
    tween.Bounce(tween.In),
    tween.Bounce(tween.Out),
    tween.Bounce(tween.InOut),
    tween.Circular(tween.InOut),
  ])
  use t <- list.each(samples())
  let value = tween.ease(function, t)
  let assert True = value >=. -0.000001 && value <=. 1.000001
}

pub fn known_values_test() {
  let assert True = close(tween.ease(tween.Linear, 0.25), 0.25)
  let assert True = close(tween.ease(tween.Quadratic(tween.In), 0.5), 0.25)
  let assert True = close(tween.ease(tween.Cubic(tween.Out), 0.5), 0.875)
  let assert True = close(tween.ease(tween.Sine(tween.InOut), 0.5), 0.5)
  let assert True = close(tween.ease(tween.Quintic(tween.InOut), 0.5), 0.5)
  let assert True = close(tween.tween(0.5, 10.0, 20.0, tween.Linear), 15.0)
}

pub fn in_out_symmetry_test() {
  use family <- list.each([
    tween.Sine, tween.Quadratic, tween.Cubic, tween.Quartic, tween.Quintic,
    tween.Exponential, tween.Circular, tween.Back, tween.Bounce,
  ])
  use t <- list.each([0.1, 0.25, 0.4])
  let a = tween.ease(family(tween.InOut), t)
  let b = tween.ease(family(tween.InOut), 1.0 -. t)
  let assert True = close(a +. b, 1.0)
}

pub fn names_round_trip_test() {
  let assert 31 = list.length(tween.all())
  let assert "elastic-in-out" = tween.to_string(tween.Elastic(tween.InOut))
  let assert Error(Nil) = tween.from_string("wobbly")
  use function <- list.each(tween.all())
  let assert Ok(parsed) = tween.from_string(tween.to_string(function))
  let assert True = parsed == function
}

pub fn to_css_test() {
  let assert "linear" = tween.to_css(tween.Linear)
  let css = tween.to_css(tween.Bounce(tween.Out))
  let assert True = string.starts_with(css, "linear(0, ")
  let assert True = string.ends_with(css, ", 1)")
  let assert 49 =
    css |> string.drop_start(7) |> string.split(", ") |> list.length
}

pub fn lustre_ui_api_test() {
  let assert True =
    close(tween.tween(0.5, 0.0, 100.0, tween.Cubic(tween.Out)), 87.5)
  let assert True = close(tween.linear(0.25, 0.0, 4.0), 1.0)
  let assert True = close(tween.cubic(0.5, 10.0, 20.0, tween.Out), 18.75)
  let assert True = close(tween.bounce(1.0, 3.0, 7.0, tween.InOut), 7.0)
  let assert True = close(tween.quadratic(0.5, 0.0, 1.0, tween.In), 0.25)
  let assert Ok(tween.Exponential(tween.InOut)) =
    tween.from_string("exponential-in-out")
}
