//// Number formatting shared by the data-display elements (char ring, meters,
//// confidence, stat). Deterministic, so snapshots are stable on every target.

import gleam/float
import gleam/int
import gleam/list
import gleam/string

/// `x` with exactly `decimals` digits after the point: `fixed(4.25, 1)` is
/// `"4.3"`, `fixed(-0.04, 1)` is `"0.0"`.
pub fn fixed(x: Float, decimals: Int) -> String {
  let factor = pow10(decimals)
  let scaled = float.round(float.absolute_value(x) *. int.to_float(factor))
  let sign = case x <. 0.0 && scaled > 0 {
    True -> "-"
    False -> ""
  }
  case decimals <= 0 {
    True -> sign <> int.to_string(scaled)
    False -> {
      let fraction =
        int.to_string(scaled % factor) |> string.pad_start(decimals, "0")
      sign <> int.to_string(scaled / factor) <> "." <> fraction
    }
  }
}

/// A compact number for SVG coordinates and CSS values: at most two decimals,
/// trailing zeros dropped (`50`, `93.33`, `0.5`).
pub fn number(x: Float) -> String {
  let text = fixed(x, 2)
  case string.contains(text, ".") {
    False -> text
    True ->
      case trim_zeros(text) {
        "-0" -> "0"
        trimmed -> trimmed
      }
  }
}

fn trim_zeros(text: String) -> String {
  case string.ends_with(text, "0") {
    True -> trim_zeros(string.drop_end(text, 1))
    False ->
      case string.ends_with(text, ".") {
        True -> string.drop_end(text, 1)
        False -> text
      }
  }
}

/// A fraction (0 to 1) as a whole percentage: `0.724` is `"72%"`.
pub fn percent(fraction: Float) -> String {
  int.to_string(float.round(fraction *. 100.0)) <> "%"
}

/// Divide, treating a zero divisor as zero.
pub fn ratio(value: Float, total: Float) -> Float {
  case total == 0.0 {
    True -> 0.0
    False -> value /. total
  }
}

/// Clamp a fraction to 0..1.
pub fn unit(x: Float) -> Float {
  float.clamp(x, 0.0, 1.0)
}

/// Spell out small counts for prose ("three options").
pub fn count_word(n: Int) -> String {
  case n {
    0 -> "no"
    1 -> "one"
    2 -> "two"
    3 -> "three"
    4 -> "four"
    5 -> "five"
    6 -> "six"
    7 -> "seven"
    8 -> "eight"
    9 -> "nine"
    10 -> "ten"
    _ -> int.to_string(n)
  }
}

fn pow10(n: Int) -> Int {
  list.repeat(10, n) |> list.fold(1, int.multiply)
}
