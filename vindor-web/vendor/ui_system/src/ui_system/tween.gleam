//// Easing functions: Robert Penner's curves, with lustre_ui's `tween` API.
//// Pure maths, no DOM: `tween(at, from, to, using)` eases between two numbers
//// as progress `at` goes from 0.0 to 1.0, and `ease(function, t)` gives the
//// bare eased progress. `Back` and `Elastic` overshoot past the ends.
////
//// ```gleam
//// tween.tween(0.5, 0.0, 1.0, tween.Cubic(tween.Out))
//// // -> 0.875
////
//// // The same curve as a CSS timing function:
//// attribute.style("transition-timing-function", tween.to_css(tween.Cubic(tween.Out)))
//// ```
////
//// `ui_system/ticker` and `ui_system/reveal` take a `Function` for their
//// easing.

import gleam/float
import gleam/int
import gleam/list
import gleam/string

// TYPES -----------------------------------------------------------------------

/// Which end of the curve eases: the start (`In`), the end (`Out`) or both.
pub type Kind {
  In
  Out
  InOut
}

/// An easing curve.
pub type Function {
  Linear
  Sine(Kind)
  Quadratic(Kind)
  Cubic(Kind)
  Quartic(Kind)
  Quintic(Kind)
  Exponential(Kind)
  Circular(Kind)
  Elastic(Kind)
  Back(Kind)
  Bounce(Kind)
}

/// Every function, `Linear` first, then each family as in, out, in-out.
pub fn all() -> List(Function) {
  let families = [
    Sine, Quadratic, Cubic, Quartic, Quintic, Exponential, Circular, Elastic,
    Back, Bounce,
  ]
  [
    Linear,
    ..list.flat_map(families, fn(family) {
      [family(In), family(Out), family(InOut)]
    })
  ]
}

// EASING ----------------------------------------------------------------------

const pi = 3.141592653589793

/// Ease `at` between `from` (at `0.0`) and `to` (at `1.0`) along the curve
/// `using`. `at` is clamped to 0.0–1.0; `Back` and `Elastic` still overshoot
/// past `from` and `to` on the way.
///
/// ```gleam
/// tween.tween(0.5, 0.0, 100.0, tween.Cubic(tween.Out))
/// // -> 87.5
/// ```
pub fn tween(at: Float, from: Float, to: Float, using: Function) -> Float {
  from +. { to -. from } *. ease(using, at)
}

/// The eased progress for `t` (clamped to 0.0–1.0): `ease(f, 0.0)` is `0.0`
/// and `ease(f, 1.0)` is `1.0` for every function.
pub fn ease(function: Function, t: Float) -> Float {
  let t = float.clamp(t, 0.0, 1.0)
  case function {
    Linear -> t
    Sine(kind) -> ease_sine(kind, t)
    Quadratic(kind) -> ease_power(kind, 2.0, t)
    Cubic(kind) -> ease_power(kind, 3.0, t)
    Quartic(kind) -> ease_power(kind, 4.0, t)
    Quintic(kind) -> ease_power(kind, 5.0, t)
    Exponential(kind) -> ease_exponential(kind, t)
    Circular(kind) -> ease_circular(kind, t)
    Elastic(kind) -> ease_elastic(kind, t)
    Back(kind) -> ease_back(kind, t)
    Bounce(kind) -> ease_bounce(kind, t)
  }
}

/// Linear tweening: `tween(at, from, to, Linear)`.
pub fn linear(at: Float, from: Float, to: Float) -> Float {
  tween(at, from, to, Linear)
}

/// Sine tweening: `tween(at, from, to, Sine(kind))`.
pub fn sine(at: Float, from: Float, to: Float, kind: Kind) -> Float {
  tween(at, from, to, Sine(kind))
}

/// Quadratic tweening: `tween(at, from, to, Quadratic(kind))`.
pub fn quadratic(at: Float, from: Float, to: Float, kind: Kind) -> Float {
  tween(at, from, to, Quadratic(kind))
}

/// Cubic tweening: `tween(at, from, to, Cubic(kind))`.
pub fn cubic(at: Float, from: Float, to: Float, kind: Kind) -> Float {
  tween(at, from, to, Cubic(kind))
}

/// Quartic tweening: `tween(at, from, to, Quartic(kind))`.
pub fn quartic(at: Float, from: Float, to: Float, kind: Kind) -> Float {
  tween(at, from, to, Quartic(kind))
}

/// Quintic tweening: `tween(at, from, to, Quintic(kind))`.
pub fn quintic(at: Float, from: Float, to: Float, kind: Kind) -> Float {
  tween(at, from, to, Quintic(kind))
}

/// Exponential tweening: `tween(at, from, to, Exponential(kind))`.
pub fn exponential(at: Float, from: Float, to: Float, kind: Kind) -> Float {
  tween(at, from, to, Exponential(kind))
}

/// Circular tweening: `tween(at, from, to, Circular(kind))`.
pub fn circular(at: Float, from: Float, to: Float, kind: Kind) -> Float {
  tween(at, from, to, Circular(kind))
}

/// Elastic tweening (overshoots): `tween(at, from, to, Elastic(kind))`.
pub fn elastic(at: Float, from: Float, to: Float, kind: Kind) -> Float {
  tween(at, from, to, Elastic(kind))
}

/// Back tweening (overshoots): `tween(at, from, to, Back(kind))`.
pub fn back(at: Float, from: Float, to: Float, kind: Kind) -> Float {
  tween(at, from, to, Back(kind))
}

/// Bounce tweening: `tween(at, from, to, Bounce(kind))`.
pub fn bounce(at: Float, from: Float, to: Float, kind: Kind) -> Float {
  tween(at, from, to, Bounce(kind))
}

fn ease_sine(kind: Kind, t: Float) -> Float {
  case kind {
    In -> 1.0 -. cos(t *. pi /. 2.0)
    Out -> sin(t *. pi /. 2.0)
    InOut -> { 1.0 -. cos(pi *. t) } /. 2.0
  }
}

fn ease_power(kind: Kind, n: Float, t: Float) -> Float {
  case kind {
    In -> pow(t, n)
    Out -> 1.0 -. pow(1.0 -. t, n)
    InOut ->
      case t <. 0.5 {
        True -> pow(2.0, n -. 1.0) *. pow(t, n)
        False -> 1.0 -. pow(2.0 -. 2.0 *. t, n) /. 2.0
      }
  }
}

fn ease_exponential(kind: Kind, t: Float) -> Float {
  case t {
    0.0 -> 0.0
    1.0 -> 1.0
    _ ->
      case kind {
        In -> pow(2.0, 10.0 *. t -. 10.0)
        Out -> 1.0 -. pow(2.0, -10.0 *. t)
        InOut ->
          case t <. 0.5 {
            True -> pow(2.0, 20.0 *. t -. 10.0) /. 2.0
            False -> { 2.0 -. pow(2.0, -20.0 *. t +. 10.0) } /. 2.0
          }
      }
  }
}

fn ease_circular(kind: Kind, t: Float) -> Float {
  case kind {
    In -> 1.0 -. sqrt(1.0 -. t *. t)
    Out -> sqrt(1.0 -. { t -. 1.0 } *. { t -. 1.0 })
    InOut ->
      case t <. 0.5 {
        True -> { 1.0 -. sqrt(1.0 -. 4.0 *. t *. t) } /. 2.0
        False -> {
          let u = 2.0 -. 2.0 *. t
          { sqrt(1.0 -. u *. u) +. 1.0 } /. 2.0
        }
      }
  }
}

fn ease_elastic(kind: Kind, t: Float) -> Float {
  let c4 = 2.0 *. pi /. 3.0
  let c5 = 2.0 *. pi /. 4.5
  case t {
    0.0 -> 0.0
    1.0 -> 1.0
    _ ->
      case kind {
        In ->
          0.0
          -. pow(2.0, 10.0 *. t -. 10.0)
          *. sin({ 10.0 *. t -. 10.75 } *. c4)
        Out -> pow(2.0, -10.0 *. t) *. sin({ 10.0 *. t -. 0.75 } *. c4) +. 1.0
        InOut ->
          case t <. 0.5 {
            True ->
              0.0
              -. pow(2.0, 20.0 *. t -. 10.0)
              *. sin({ 20.0 *. t -. 11.125 } *. c5)
              /. 2.0
            False ->
              pow(2.0, -20.0 *. t +. 10.0)
              *. sin({ 20.0 *. t -. 11.125 } *. c5)
              /. 2.0
              +. 1.0
          }
      }
  }
}

fn ease_back(kind: Kind, t: Float) -> Float {
  let c1 = 1.70158
  let c2 = c1 *. 1.525
  let c3 = c1 +. 1.0
  case kind {
    In -> c3 *. t *. t *. t -. c1 *. t *. t
    Out -> {
      let u = t -. 1.0
      1.0 +. c3 *. u *. u *. u +. c1 *. u *. u
    }
    InOut ->
      case t <. 0.5 {
        True -> {
          let u = 2.0 *. t
          u *. u *. { { c2 +. 1.0 } *. u -. c2 } /. 2.0
        }
        False -> {
          let u = 2.0 *. t -. 2.0
          { u *. u *. { { c2 +. 1.0 } *. u +. c2 } +. 2.0 } /. 2.0
        }
      }
  }
}

fn ease_bounce(kind: Kind, t: Float) -> Float {
  case kind {
    Out -> bounce_out(t)
    In -> 1.0 -. bounce_out(1.0 -. t)
    InOut ->
      case t <. 0.5 {
        True -> { 1.0 -. bounce_out(1.0 -. 2.0 *. t) } /. 2.0
        False -> { 1.0 +. bounce_out(2.0 *. t -. 1.0) } /. 2.0
      }
  }
}

fn bounce_out(t: Float) -> Float {
  let n1 = 7.5625
  let d1 = 2.75
  case t {
    _ if t <. 1.0 /. d1 -> n1 *. t *. t
    _ if t <. 2.0 /. d1 -> {
      let u = t -. 1.5 /. d1
      n1 *. u *. u +. 0.75
    }
    _ if t <. 2.5 /. d1 -> {
      let u = t -. 2.25 /. d1
      n1 *. u *. u +. 0.9375
    }
    _ -> {
      let u = t -. 2.625 /. d1
      n1 *. u *. u +. 0.984375
    }
  }
}

// CSS -------------------------------------------------------------------------

/// The curve as a CSS `<easing-function>`: `linear` for `Linear`, otherwise a
/// `linear(…)` function sampled at 48 points, which follows even the bounce
/// and elastic curves that `cubic-bezier` can't draw.
pub fn to_css(function: Function) -> String {
  case function {
    Linear -> "linear"
    _ -> {
      let samples = 48
      let points =
        int.range(from: 0, to: samples + 1, with: [], run: fn(acc, i) {
          let t = int.to_float(i) /. int.to_float(samples)
          [number(ease(function, t)), ..acc]
        })
        |> list.reverse
      "linear(" <> string.join(points, ", ") <> ")"
    }
  }
}

fn number(value: Float) -> String {
  let rounded = int.to_float(float.round(value *. 10_000.0)) /. 10_000.0
  case rounded == int.to_float(float.round(rounded)) {
    True -> int.to_string(float.round(rounded))
    False -> float.to_string(rounded)
  }
}

// NAMES -----------------------------------------------------------------------

/// A kebab-case name: `"linear"`, `"cubic-out"`, `"elastic-in-out"`.
pub fn to_string(function: Function) -> String {
  case function {
    Linear -> "linear"
    Sine(kind) -> "sine-" <> kind_name(kind)
    Quadratic(kind) -> "quadratic-" <> kind_name(kind)
    Cubic(kind) -> "cubic-" <> kind_name(kind)
    Quartic(kind) -> "quartic-" <> kind_name(kind)
    Quintic(kind) -> "quintic-" <> kind_name(kind)
    Exponential(kind) -> "exponential-" <> kind_name(kind)
    Circular(kind) -> "circular-" <> kind_name(kind)
    Elastic(kind) -> "elastic-" <> kind_name(kind)
    Back(kind) -> "back-" <> kind_name(kind)
    Bounce(kind) -> "bounce-" <> kind_name(kind)
  }
}

fn kind_name(kind: Kind) -> String {
  case kind {
    In -> "in"
    Out -> "out"
    InOut -> "in-out"
  }
}

/// Parse a name made by `to_string`.
pub fn from_string(name: String) -> Result(Function, Nil) {
  list.find(all(), fn(function) { to_string(function) == name })
}

// MATHS -----------------------------------------------------------------------

@external(erlang, "math", "sin")
@external(javascript, "./tween.ffi.mjs", "sin")
fn sin(x: Float) -> Float

@external(erlang, "math", "cos")
@external(javascript, "./tween.ffi.mjs", "cos")
fn cos(x: Float) -> Float

@external(erlang, "math", "pow")
@external(javascript, "./tween.ffi.mjs", "pow")
fn pow(base: Float, exponent: Float) -> Float

fn sqrt(x: Float) -> Float {
  float.square_root(float.max(x, 0.0)) |> unwrap
}

fn unwrap(result: Result(Float, Nil)) -> Float {
  case result {
    Ok(value) -> value
    Error(Nil) -> 0.0
  }
}
