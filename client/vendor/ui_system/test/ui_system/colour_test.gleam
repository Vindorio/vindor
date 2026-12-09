import gleam/float
import gleam/json
import gleam/list
import gleam_community/colour as community
import ui_system/colour
import ui_system/theme/palette

fn radix_scales() {
  [
    colour.gray(),
    colour.mauve(),
    colour.slate(),
    colour.sage(),
    colour.olive(),
    colour.sand(),
    colour.tomato(),
    colour.red(),
    colour.ruby(),
    colour.crimson(),
    colour.pink(),
    colour.plum(),
    colour.purple(),
    colour.violet(),
    colour.iris(),
    colour.indigo(),
    colour.blue(),
    colour.cyan(),
    colour.teal(),
    colour.jade(),
    colour.green(),
    colour.grass(),
    colour.brown(),
    colour.bronze(),
    colour.gold(),
    colour.sky(),
    colour.mint(),
    colour.lime(),
    colour.yellow(),
    colour.amber(),
    colour.orange(),
    colour.gray_dark(),
    colour.mauve_dark(),
    colour.slate_dark(),
    colour.sage_dark(),
    colour.olive_dark(),
    colour.sand_dark(),
    colour.tomato_dark(),
    colour.red_dark(),
    colour.ruby_dark(),
    colour.crimson_dark(),
    colour.pink_dark(),
    colour.plum_dark(),
    colour.purple_dark(),
    colour.violet_dark(),
    colour.iris_dark(),
    colour.indigo_dark(),
    colour.blue_dark(),
    colour.cyan_dark(),
    colour.teal_dark(),
    colour.jade_dark(),
    colour.green_dark(),
    colour.grass_dark(),
    colour.brown_dark(),
    colour.bronze_dark(),
    colour.gold_dark(),
    colour.sky_dark(),
    colour.mint_dark(),
    colour.lime_dark(),
    colour.yellow_dark(),
    colour.amber_dark(),
    colour.orange_dark(),
  ]
}

pub fn radix_scales_parse_test() {
  let scales = radix_scales()
  assert list.length(scales) == 62
  use scale <- list.each(scales)
  // A scale that failed to parse is all magenta.
  assert colour.to_hex(scale.bg) != "#ff00ff"
  assert colour.to_hex(scale.text) != "#ff00ff"
}

pub fn radix_slots_are_in_order_test() {
  let slate = colour.slate()
  assert colour.to_hex(slate.bg) == "#fcfcfd"
  assert colour.to_hex(slate.tint_subtle) == "#f0f0f3"
  assert colour.to_hex(slate.tint) == "#e8e8ec"
  assert colour.to_hex(slate.solid) == "#8b8d98"
  assert colour.to_hex(slate.solid_subtle) == "#9698a2"
  assert colour.to_hex(slate.text_subtle) == "#60646c"
  assert colour.to_hex(slate.text) == "#1c2024"
  assert colour.to_hex(colour.amber().solid_text) == "#4f3422"
}

pub fn light_scales_get_lighter_towards_bg_test() {
  use scale <- list.each([colour.blue(), colour.slate(), colour.amber()])
  assert colour.luminance(scale.bg) >. colour.luminance(scale.tint)
  assert colour.luminance(scale.tint) >. colour.luminance(scale.solid)
  assert colour.luminance(scale.solid) >. colour.luminance(scale.text)
}

pub fn rgb_clamps_test() {
  assert colour.to_hex(colour.rgb(300, -5, 128)) == "#ff0080"
}

pub fn rgba_keeps_alpha_test() {
  let #(_, _, _, a) = community.to_rgba(colour.rgba(0, 0, 0, 2.0))
  assert a == 1.0
}

pub fn hsl_takes_turns_and_degrees_test() {
  // lustre_ui's hue is a fraction of a turn …
  assert colour.to_hex(colour.hsl(0.5, 1.0, 0.5)) == "#00ffff"
  // … and above 1.0 we read degrees instead of crashing.
  assert colour.to_hex(colour.hsl(180.0, 1.0, 0.5)) == "#00ffff"
  assert colour.to_hex(colour.hsl(480.0, 1.0, 0.5)) == "#00ff00"
}

pub fn contrast_test() {
  let white = colour.rgb(255, 255, 255)
  let black = colour.rgb(0, 0, 0)
  assert float.loosely_equals(colour.contrast_ratio(white, black), 21.0, 0.01)
  assert colour.maximum_contrast(colour.rgb(250, 250, 250), []) == black
  assert colour.maximum_contrast(colour.rgb(10, 10, 10), [black, white])
    == white
}

pub fn to_scale_spreads_slots_over_steps_test() {
  let blue = colour.blue()
  let scale = colour.to_scale(blue)
  assert list.map(scale, fn(pair) { pair.0 }) == palette.steps
  assert palette.get(scale, 0) == colour.to_hex(blue.bg)
  assert palette.get(scale, 500) == colour.to_hex(blue.solid)
  assert palette.get(scale, 600) == colour.to_hex(blue.text_subtle)
  assert palette.get(scale, 900) == colour.to_hex(blue.text)
  assert palette.get(scale, 1000) == "#000000"
  // A dark scale runs on towards white instead.
  assert palette.get(colour.to_scale(colour.blue_dark()), 1000) == "#ffffff"
}

pub fn default_palette_is_ours_test() {
  let light = colour.default_light_palette()
  assert colour.to_hex(light.primary.solid) == "#006aff"
  assert colour.to_hex(light.primary.solid_text) == "#ffffff"
  assert colour.to_hex(light.secondary.solid) == "#e551ba"
  assert colour.to_hex(light.base.bg) == "#ffffff"
  assert colour.to_hex(light.base.solid_text) == "#ffffff"
  let dark = colour.default_dark_palette()
  assert colour.to_hex(dark.base.bg) == "#000000"
  assert colour.to_hex(dark.primary.solid) == "#006aff"
}

pub fn scale_json_round_trip_test() {
  let scale = colour.iris()
  let assert Ok(decoded) =
    json.parse(
      json.to_string(colour.encode(scale)),
      colour.scale_json_decoder(),
    )
  assert colour.to_hex(decoded.solid) == colour.to_hex(scale.solid)
  assert colour.to_hex(decoded.text_subtle) == colour.to_hex(scale.text_subtle)
}

pub fn palette_json_round_trip_test() {
  let colours = colour.default_light_palette()
  let assert Ok(decoded) =
    json.parse(
      json.to_string(colour.encode_palette(colours)),
      colour.palette_json_decoder(),
    )
  assert colour.to_hex(decoded.secondary.solid) == "#e551ba"
}
