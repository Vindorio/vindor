//// WCAG 2 contrast maths for `#rrggbb` colours, plus the same sRGB mixing the
//// stylesheet does with `color-mix(in srgb, …)`, so tests can check the
//// colours the browser will actually paint.

import gleam/float
import gleam/int
import gleam/result
import gleam/string

pub type Rgb {
  Rgb(r: Int, g: Int, b: Int)
}

pub fn parse(hex: String) -> Result(Rgb, Nil) {
  let hex = case hex {
    "#" <> rest -> rest
    rest -> rest
  }
  case string.length(hex) {
    6 -> {
      use r <- result.try(int.base_parse(string.slice(hex, 0, 2), 16))
      use g <- result.try(int.base_parse(string.slice(hex, 2, 2), 16))
      use b <- result.try(int.base_parse(string.slice(hex, 4, 2), 16))
      Ok(Rgb(r, g, b))
    }
    _ -> Error(Nil)
  }
}

pub fn to_hex(rgb: Rgb) -> String {
  "#" <> channel(rgb.r) <> channel(rgb.g) <> channel(rgb.b)
}

fn channel(value: Int) -> String {
  value
  |> int.clamp(0, 255)
  |> int.to_base16
  |> string.lowercase
  |> string.pad_start(2, "0")
}

fn linear(channel: Int) -> Float {
  let c = int.to_float(channel) /. 255.0
  case c <=. 0.04045 {
    True -> c /. 12.92
    False -> {
      let assert Ok(v) = float.power({ c +. 0.055 } /. 1.055, 2.4)
      v
    }
  }
}

/// Relative luminance, 0.0 (black) to 1.0 (white).
pub fn luminance(rgb: Rgb) -> Float {
  0.2126 *. linear(rgb.r) +. 0.7152 *. linear(rgb.g) +. 0.0722 *. linear(rgb.b)
}

/// Contrast ratio between two colours, 1.0 to 21.0.
pub fn ratio(a: Rgb, b: Rgb) -> Float {
  let la = luminance(a)
  let lb = luminance(b)
  let #(hi, lo) = case la >. lb {
    True -> #(la, lb)
    False -> #(lb, la)
  }
  { hi +. 0.05 } /. { lo +. 0.05 }
}

/// Contrast ratio of two hex strings; 1.0 if either fails to parse.
pub fn hex_ratio(a: String, b: String) -> Float {
  case parse(a), parse(b) {
    Ok(a), Ok(b) -> ratio(a, b)
    _, _ -> 1.0
  }
}

/// `color-mix(in srgb, a <percent>%, b)`.
pub fn mix(a: Rgb, b: Rgb, percent: Int) -> Rgb {
  let p = int.to_float(percent) /. 100.0
  let m = fn(x: Int, y: Int) {
    float.round(int.to_float(x) *. p +. int.to_float(y) *. { 1.0 -. p })
  }
  Rgb(m(a.r, b.r), m(a.g, b.g), m(a.b, b.b))
}

pub fn hex_mix(a: String, b: String, percent: Int) -> String {
  case parse(a), parse(b) {
    Ok(a), Ok(b) -> to_hex(mix(a, b, percent))
    _, _ -> a
  }
}
