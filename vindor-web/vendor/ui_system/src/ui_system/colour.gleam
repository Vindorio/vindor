//// Colours and colour scales in lustre_ui's shape, so code written against
//// `lustre/ui/colour` works unchanged.
////
//// A `ColourScale` has lustre_ui's 14 named slots (`bg`, `tint`, `solid`,
//// `text` …). ui_system's own scales have 15 numbered steps instead (see
//// `ui_system/theme/palette`); `to_scale` and `from_scale` convert between
//// the two, and the theme builders (`theme.with_primary_scale` …) use them, so
//// a Radix scale from this module restyles every component.
////
//// ```gleam
//// import ui_system/colour
//// import ui_system/theme
////
//// theme.default()
//// |> theme.with_primary_scale(colour.iris())
//// |> theme.to_style
//// ```
////
//// The named scales (`gray` … `orange` and their `*_dark` partners) are the
//// [Radix Colors](https://www.radix-ui.com/colors) palette (MIT, © WorkOS).
//// `default_light_palette` and `default_dark_palette` are ui_system's own
//// Bluesky palette, not Radix.

import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/result
import gleam/string
import gleam_community/colour as community
import gleam_community/colour/accessibility
import ui_system/theme/contrast
import ui_system/theme/palette.{
  type Palette, type Role, type Scale, Accent, Base, BaseStep, Danger, Fixed,
  Primary, Success, Warning,
}

// TYPES -----------------------------------------------------------------------

/// A colour, from the `gleam_community_colour` package.
pub type Colour =
  community.Colour

/// One colour scale for each of the six roles. `secondary` is ui_system's
/// accent role: the magenta reserved for the decision.
pub type ColourPalette {
  ColourPalette(
    base: ColourScale,
    primary: ColourScale,
    secondary: ColourScale,
    success: ColourScale,
    warning: ColourScale,
    danger: ColourScale,
  )
}

/// A colour scale with lustre_ui's named slots, lightest to darkest in light
/// mode: two backgrounds, three tints (element fills), three accents
/// (borders), the solid colour with its lighter and darker variants and the
/// text that sits on it, then two text colours.
pub type ColourScale {
  ColourScale(
    bg: Colour,
    bg_subtle: Colour,
    //
    tint: Colour,
    tint_subtle: Colour,
    tint_strong: Colour,
    //
    accent: Colour,
    accent_subtle: Colour,
    accent_strong: Colour,
    //
    solid: Colour,
    solid_subtle: Colour,
    solid_strong: Colour,
    solid_text: Colour,
    //
    text: Colour,
    text_subtle: Colour,
  )
}

// CONSTRUCTORS ----------------------------------------------------------------

/// A colour from red, green and blue channels, each clamped to 0–255.
pub fn rgb(r: Int, g: Int, b: Int) -> Colour {
  community.from_rgb255(channel(r), channel(g), channel(b))
  |> result.unwrap(community.black)
}

/// A colour from 0–255 channels and an alpha between 0.0 and 1.0, all
/// clamped.
pub fn rgba(r: Int, g: Int, b: Int, a: Float) -> Colour {
  let unit = fn(c) { int.to_float(channel(c)) /. 255.0 }
  community.from_rgba(unit(r), unit(g), unit(b), float.clamp(a, 0.0, 1.0))
  |> result.unwrap(community.black)
}

/// A colour from hue, saturation and lightness. Saturation and lightness run
/// from 0.0 to 1.0 (clamped). Hue is a fraction of a turn from 0.0 to 1.0, as
/// lustre_ui takes it; a hue above 1.0 is read as degrees and wrapped at 360.
pub fn hsl(h: Float, s: Float, l: Float) -> Colour {
  let h = case h >. 1.0 {
    True -> result.unwrap(float.modulo(h, 360.0), 0.0) /. 360.0
    False -> float.max(h, 0.0)
  }
  community.from_hsl(h, float.clamp(s, 0.0, 1.0), float.clamp(l, 0.0, 1.0))
  |> result.unwrap(community.black)
}

fn channel(value: Int) -> Int {
  int.clamp(value, 0, 255)
}

// QUERIES ---------------------------------------------------------------------

/// WCAG relative luminance, 0.0 (black) to 1.0 (white).
pub fn luminance(colour: Colour) -> Float {
  accessibility.luminance(colour)
}

/// WCAG contrast ratio between two colours, 1.0 to 21.0.
pub fn contrast_ratio(a: Colour, b: Colour) -> Float {
  accessibility.contrast_ratio(a, b)
}

/// The option with the most contrast against `base`. With no options, picks
/// between white and black.
pub fn maximum_contrast(base: Colour, options: List(Colour)) -> Colour {
  let options = case options {
    [] -> [community.white, community.black]
    _ -> options
  }
  accessibility.maximum_contrast(base, options)
  |> result.unwrap(community.black)
}

// PALETTES --------------------------------------------------------------------

/// ui_system's light palette (Bluesky blue, TypeSafe magenta as `secondary`)
/// as lustre_ui colour scales. `theme.default()` already uses it.
pub fn default_light_palette() -> ColourPalette {
  from_palette(palette.default())
}

/// ui_system's dark palette: the light scales reversed, as lustre_ui colour
/// scales.
pub fn default_dark_palette() -> ColourPalette {
  from_palette(palette.reverse_palette(palette.default()))
}

/// Convert one of ui_system's palettes to lustre_ui colour scales.
pub fn from_palette(colours: Palette) -> ColourPalette {
  let convert = fn(role) {
    let on_solid = case palette.role_spec(role).on_solid {
      Fixed(hex) -> hex
      BaseStep(step) -> palette.get(colours.base, step)
    }
    from_scale(palette.scale(colours, role), role, on_solid)
  }
  ColourPalette(
    base: convert(Base),
    primary: convert(Primary),
    secondary: convert(Accent),
    success: convert(Success),
    warning: convert(Warning),
    danger: convert(Danger),
  )
}

/// Convert a lustre_ui palette to ui_system's: each scale through `to_scale`,
/// `secondary` becoming the accent role.
pub fn to_palette(colours: ColourPalette) -> Palette {
  palette.Palette(
    base: to_scale(colours.base),
    primary: to_scale(colours.primary),
    accent: to_scale(colours.secondary),
    success: to_scale(colours.success),
    warning: to_scale(colours.warning),
    danger: to_scale(colours.danger),
  )
}

/// The scale of a role in a palette.
pub fn scale_for(colours: ColourPalette, role: Role) -> ColourScale {
  case role {
    Base -> colours.base
    Primary -> colours.primary
    Accent -> colours.secondary
    Success -> colours.success
    Warning -> colours.warning
    Danger -> colours.danger
  }
}

// CONVERSIONS -----------------------------------------------------------------

/// Spread a lustre_ui scale over ui_system's 15 steps. Steps 600 and up are
/// text colours (`text_subtle` at 600, `text` at 900, blends between them),
/// and the last steps run on towards black (or white, for a dark scale).
/// `solid_text` has no step: the theme keeps it as the role's on-solid
/// colour.
pub fn to_scale(scale: ColourScale) -> Scale {
  let hex = to_hex
  let #(text_subtle, text) = #(hex(scale.text_subtle), hex(scale.text))
  let beyond = case luminance(scale.bg) >. 0.5 {
    True -> "#000000"
    False -> "#ffffff"
  }
  list.zip(palette.steps, [
    hex(scale.bg),
    hex(scale.bg_subtle),
    hex(scale.tint_subtle),
    hex(scale.tint),
    hex(scale.accent_subtle),
    hex(scale.accent),
    hex(scale.accent_strong),
    hex(scale.solid),
    text_subtle,
    contrast.hex_mix(text_subtle, text, 65),
    contrast.hex_mix(text_subtle, text, 35),
    text,
    contrast.hex_mix(text, beyond, 65),
    contrast.hex_mix(text, beyond, 40),
    beyond,
  ])
}

/// Read a lustre_ui scale off one of ui_system's scales, using the role's
/// step for each slot (see `palette.slot_steps`). `on_solid` is a `#rrggbb`
/// colour for `solid_text`.
pub fn from_scale(scale: Scale, role: Role, on_solid: String) -> ColourScale {
  let slots = palette.slot_steps(role)
  let at = fn(slot) {
    list.key_find(slots, slot)
    |> result.map(palette.get(scale, _))
    |> result.unwrap("#ff00ff")
    |> from_hex
  }
  ColourScale(
    bg: at("bg"),
    bg_subtle: at("bg-subtle"),
    tint: at("tint"),
    tint_subtle: at("tint-subtle"),
    tint_strong: at("tint-strong"),
    accent: at("accent"),
    accent_subtle: at("accent-subtle"),
    accent_strong: at("accent-strong"),
    solid: at("solid"),
    solid_subtle: at("solid-subtle"),
    solid_strong: at("solid-strong"),
    solid_text: from_hex(on_solid),
    text: at("text"),
    text_subtle: at("text-subtle"),
  )
}

/// A colour as `#rrggbb`, ignoring alpha.
pub fn to_hex(colour: Colour) -> String {
  let #(r, g, b, _) = community.to_rgba(colour)
  let byte = fn(c) { float.round(c *. 255.0) }
  contrast.to_hex(contrast.Rgb(byte(r), byte(g), byte(b)))
}

/// A colour from `#rrggbb` (the `#` is optional); black if it doesn't parse.
pub fn from_hex(hex: String) -> Colour {
  case contrast.parse(hex) {
    Ok(c) -> rgb(c.r, c.g, c.b)
    Error(Nil) -> community.black
  }
}

// JSON ------------------------------------------------------------------------

/// Encode a scale as an object with one field per slot.
pub fn encode(scale: ColourScale) -> Json {
  json.object(
    list.map(slots(scale), fn(slot) { #(slot.0, community.encode(slot.1)) }),
  )
}

/// Encode a palette as an object with one scale per role.
pub fn encode_palette(colours: ColourPalette) -> Json {
  json.object([
    #("base", encode(colours.base)),
    #("primary", encode(colours.primary)),
    #("secondary", encode(colours.secondary)),
    #("success", encode(colours.success)),
    #("warning", encode(colours.warning)),
    #("danger", encode(colours.danger)),
  ])
}

/// Decode a scale written by `encode`.
pub fn decoder(json: Dynamic) -> Result(ColourScale, List(decode.DecodeError)) {
  decode.run(json, scale_json_decoder())
}

/// Decode a palette written by `encode_palette`.
pub fn palette_decoder(
  json: Dynamic,
) -> Result(ColourPalette, List(decode.DecodeError)) {
  decode.run(json, palette_json_decoder())
}

/// `decoder` as a `Decoder`, for `json.parse` and other decoders.
pub fn scale_json_decoder() -> decode.Decoder(ColourScale) {
  let c = community.decoder()
  use bg <- decode.field("bg", c)
  use bg_subtle <- decode.field("bg_subtle", c)
  use tint <- decode.field("tint", c)
  use tint_subtle <- decode.field("tint_subtle", c)
  use tint_strong <- decode.field("tint_strong", c)
  use accent <- decode.field("accent", c)
  use accent_subtle <- decode.field("accent_subtle", c)
  use accent_strong <- decode.field("accent_strong", c)
  use solid <- decode.field("solid", c)
  use solid_subtle <- decode.field("solid_subtle", c)
  use solid_strong <- decode.field("solid_strong", c)
  use solid_text <- decode.field("solid_text", c)
  use text <- decode.field("text", c)
  use text_subtle <- decode.field("text_subtle", c)
  decode.success(ColourScale(
    bg:,
    bg_subtle:,
    tint:,
    tint_subtle:,
    tint_strong:,
    accent:,
    accent_subtle:,
    accent_strong:,
    solid:,
    solid_subtle:,
    solid_strong:,
    solid_text:,
    text:,
    text_subtle:,
  ))
}

/// `palette_decoder` as a `Decoder`.
pub fn palette_json_decoder() -> decode.Decoder(ColourPalette) {
  let s = scale_json_decoder()
  use base <- decode.field("base", s)
  use primary <- decode.field("primary", s)
  use secondary <- decode.field("secondary", s)
  use success <- decode.field("success", s)
  use warning <- decode.field("warning", s)
  use danger <- decode.field("danger", s)
  decode.success(ColourPalette(
    base:,
    primary:,
    secondary:,
    success:,
    warning:,
    danger:,
  ))
}

fn slots(scale: ColourScale) -> List(#(String, Colour)) {
  [
    #("bg", scale.bg),
    #("bg_subtle", scale.bg_subtle),
    #("tint", scale.tint),
    #("tint_subtle", scale.tint_subtle),
    #("tint_strong", scale.tint_strong),
    #("accent", scale.accent),
    #("accent_subtle", scale.accent_subtle),
    #("accent_strong", scale.accent_strong),
    #("solid", scale.solid),
    #("solid_subtle", scale.solid_subtle),
    #("solid_strong", scale.solid_strong),
    #("solid_text", scale.solid_text),
    #("text", scale.text),
    #("text_subtle", scale.text_subtle),
  ]
}

// RADIX COLORS ----------------------------------------------------------------

/// Build a scale from 14 space-separated hex colours: Radix steps 1 to 12,
/// then the lighter solid and the text on solid.
fn radix(hexes: String) -> ColourScale {
  case list.map(string.split(hexes, " "), from_hex) {
    [
      bg,
      bg_subtle,
      tint_subtle,
      tint,
      tint_strong,
      accent_subtle,
      accent,
      accent_strong,
      solid,
      solid_strong,
      text_subtle,
      text,
      solid_subtle,
      solid_text,
    ] ->
      ColourScale(
        bg:,
        bg_subtle:,
        tint:,
        tint_subtle:,
        tint_strong:,
        accent:,
        accent_subtle:,
        accent_strong:,
        solid:,
        solid_subtle:,
        solid_strong:,
        solid_text:,
        text:,
        text_subtle:,
      )
    _ -> radix(string.repeat("ff00ff ", 13) <> "ffffff")
  }
}

/// Radix Colors `gray`, light mode.
pub fn gray() -> ColourScale {
  radix(
    "fcfcfc f9f9f9 f0f0f0 e8e8e8 e0e0e0 d9d9d9 cecece bbbbbb 8d8d8d 838383 646464 202020 979797 ffffff",
  )
}

/// Radix Colors `mauve`, light mode.
pub fn mauve() -> ColourScale {
  radix(
    "fdfcfd faf9fb f2eff3 eae7ec e3dfe6 dbd8e0 d0cdd7 bcbac7 8e8c99 84828e 65636d 211f26 9896a3 ffffff",
  )
}

/// Radix Colors `slate`, light mode.
pub fn slate() -> ColourScale {
  radix(
    "fcfcfd f9f9fb f0f0f3 e8e8ec e0e1e6 d9d9e0 cdced6 b9bbc6 8b8d98 80838d 60646c 1c2024 9698a2 ffffff",
  )
}

/// Radix Colors `sage`, light mode.
pub fn sage() -> ColourScale {
  radix(
    "fbfdfc f7f9f8 eef1f0 e6e9e8 dfe2e0 d7dad9 cbcfcd b8bcba 868e8b 7c8481 5f6563 1a211e 909794 ffffff",
  )
}

/// Radix Colors `olive`, light mode.
pub fn olive() -> ColourScale {
  radix(
    "fcfdfc f8faf8 eff1ef e7e9e7 dfe2df d7dad7 cccfcc b9bcb8 898e87 7f847d 60655f 1d211c 939791 ffffff",
  )
}

/// Radix Colors `sand`, light mode.
pub fn sand() -> ColourScale {
  radix(
    "fdfdfc f9f9f8 f1f0ef e9e8e6 e2e1de dad9d6 cfceca bcbbb5 8d8d86 82827c 63635e 21201c 979790 ffffff",
  )
}

/// Radix Colors `tomato`, light mode.
pub fn tomato() -> ColourScale {
  radix(
    "fffcfc fff8f7 feebe7 ffdcd3 ffcdc2 fdbdaf f5a898 ec8e7b e54d2e dd4425 d13415 5c271f ec5637 ffffff",
  )
}

/// Radix Colors `red`, light mode.
pub fn red() -> ColourScale {
  radix(
    "fffcfc fff7f7 feebec ffdbdc ffcdce fdbdbe f4a9aa eb8e90 e5484d dc3e42 ce2c31 641723 ec5358 ffffff",
  )
}

/// Radix Colors `ruby`, light mode.
pub fn ruby() -> ColourScale {
  radix(
    "fffcfd fff7f8 feeaed ffdce1 ffced6 f8bfc8 efacb8 e592a3 e54666 dc3b5d ca244d 64172b ec5271 ffffff",
  )
}

/// Radix Colors `crimson`, light mode.
pub fn crimson() -> ColourScale {
  radix(
    "fffcfd fef7f9 ffe9f0 fedce7 facedd f3bed1 eaacc3 e093b2 e93d82 df3478 cb1d63 621639 f1478b ffffff",
  )
}

/// Radix Colors `pink`, light mode.
pub fn pink() -> ColourScale {
  radix(
    "fffcfe fef7fb fee9f5 fbdcef f6cee7 efbfdd e7acd0 dd93c2 d6409f cf3897 c2298a 651249 dc48a6 ffffff",
  )
}

/// Radix Colors `plum`, light mode.
pub fn plum() -> ColourScale {
  radix(
    "fefcff fdf7fd fbebfb f7def8 f2d1f3 e9c2ec deade3 cf91d8 ab4aba a144af 953ea3 53195d b155bf ffffff",
  )
}

/// Radix Colors `purple`, light mode.
pub fn purple() -> ColourScale {
  radix(
    "fefcfe fbf7fe f7edfe f2e2fc ead5f9 e0c4f4 d1afec be93e4 8e4ec6 8347b9 8145b5 402060 9856d1 ffffff",
  )
}

/// Radix Colors `violet`, light mode.
pub fn violet() -> ColourScale {
  radix(
    "fdfcfe faf8ff f4f0fe ebe4ff e1d9ff d4cafe c2b5f5 aa99ec 6e56cf 654dc4 6550b9 2f265f 7860d8 ffffff",
  )
}

/// Radix Colors `iris`, light mode.
pub fn iris() -> ColourScale {
  radix(
    "fdfdff f8f8ff f0f1fe e6e7ff dadcff cbcdff b8baf8 9b9ef0 5b5bd6 5151cd 5753c6 272962 6565de ffffff",
  )
}

/// Radix Colors `indigo`, light mode.
pub fn indigo() -> ColourScale {
  radix(
    "fdfdfe f7f9ff edf2fe e1e9ff d2deff c1d0ff abbdf9 8da4ef 3e63dd 3358d4 3a5bc7 1f2d5c 496ee5 ffffff",
  )
}

/// Radix Colors `blue`, light mode.
pub fn blue() -> ColourScale {
  radix(
    "fbfdff f4faff e6f4fe d5efff c2e5ff acd8fc 8ec8f6 5eb1ef 0090ff 0588f0 0d74ce 113264 0594104 ffffff",
  )
}

/// Radix Colors `cyan`, light mode.
pub fn cyan() -> ColourScale {
  radix(
    "fafdfe f2fafb def7f9 caf1f6 b5e9f0 9ddde7 7dcedc 3db9cf 00a2c7 0797b9 107d98 0d3c48 f7acd5 ffffff",
  )
}

/// Radix Colors `teal`, light mode.
pub fn teal() -> ColourScale {
  radix(
    "fafefd f3fbf9 e0f8f3 ccf3ea b8eae0 a1ded2 83cdc1 53b9ab 12a594 0d9b8a 008573 0d3d38 17ae9c ffffff",
  )
}

/// Radix Colors `jade`, light mode.
pub fn jade() -> ColourScale {
  radix(
    "fbfefd f4fbf7 e6f7ed d6f1e3 c3e9d7 acdec8 8bceb6 56ba9f 29a383 26997b 208368 1d3b31 2cac8b ffffff",
  )
}

/// Radix Colors `green`, light mode.
pub fn green() -> ColourScale {
  radix(
    "fbfefc f4fbf6 e6f6eb d6f1df c4e8d1 adddc0 8eceaa 5bb98b 30a46c 2b9a66 218358 193b2d 35ad73 ffffff",
  )
}

/// Radix Colors `grass`, light mode.
pub fn grass() -> ColourScale {
  radix(
    "fbfefb f5fbf5 e9f6e9 daf1db c9e8ca b2ddb5 94ce9a 65ba74 46a758 3e9b4f 2a7e3b 203c25 4fb161 ffffff",
  )
}

/// Radix Colors `brown`, light mode.
pub fn brown() -> ColourScale {
  radix(
    "fefdfc fcf9f6 f6eee7 f0e4d9 ebdaca e4cdb7 dcbc9f cea37e ad7f58 a07553 815e46 3e332e b58861 ffffff",
  )
}

/// Radix Colors `bronze`, light mode.
pub fn bronze() -> ColourScale {
  radix(
    "fdfcfc fdf7f5 f6edea efe4df e7d9d3 dfcdc5 d3bcb3 c2a499 a18072 957468 7d5e54 43302b ac8a7c ffffff",
  )
}

/// Radix Colors `gold`, light mode.
pub fn gold() -> ColourScale {
  radix(
    "fdfdfc faf9f2 f2f0e7 eae6db e1dccf d8d0bf cbc0aa b9a88d 978365 8c7a5e 71624b 3b352b 9f8b6e ffffff",
  )
}

/// Radix Colors `sky`, light mode.
pub fn sky() -> ColourScale {
  radix(
    "f9feff f1fafd e1f6fd d1f0fa bee7f5 a9daed 8dcae3 60b3d7 7ce2fe 74daf8 00749e 1d3e56 85e7102 1d3e56",
  )
}

/// Radix Colors `mint`, light mode.
pub fn mint() -> ColourScale {
  radix(
    "f9fefd f2fbf9 ddf9f2 c8f4e9 b3ecde 9ce0d0 7ecfbd 4cbba5 86ead4 7de0cb 027864 16433c 90f2dc 16433c",
  )
}

/// Radix Colors `lime`, light mode.
pub fn lime() -> ColourScale {
  radix(
    "fcfdfa f8faf3 eef6d6 e2f0bd d3e7a6 c2da91 abc978 8db654 bdee63 b0e64c 5c7c2f 37401c c9f47b 37401c",
  )
}

/// Radix Colors `yellow`, light mode.
pub fn yellow() -> ColourScale {
  radix(
    "fdfdf9 fefce9 fffab8 fff394 ffe770 f3d768 e4c767 d5ae39 ffe629 ffdc00 9e6c00 473b1f ffea52 473b1f",
  )
}

/// Radix Colors `amber`, light mode.
pub fn amber() -> ColourScale {
  radix(
    "fefdfb fefbe9 fff7c2 ffee9c fbe577 f3d673 e9c162 e2a336 ffc53d ffba18 ab6400 4f3422 ffd061 4f3422",
  )
}

/// Radix Colors `orange`, light mode.
pub fn orange() -> ColourScale {
  radix(
    "fefcfb fff7ed ffefd6 ffdfb5 ffd19a ffc182 f5ae73 ec9455 f76b15 ef5f00 cc4e00 582d1d f07e38 ffffff",
  )
}

/// Radix Colors `gray`, dark mode.
pub fn gray_dark() -> ColourScale {
  radix(
    "191919 111111 222222 2a2a2a 313131 3a3a3a 484848 606060 6e6e6e 7b7b7b b4b4b4 eeeeee 616161 ffffff",
  )
}

/// Radix Colors `mauve`, dark mode.
pub fn mauve_dark() -> ColourScale {
  radix(
    "1a191b 121113 232225 2b292d 323035 3c393f 49474e 625f69 6f6d78 7c7a85 b5b2bc eeeef0 62606a ffffff",
  )
}

/// Radix Colors `slate`, dark mode.
pub fn slate_dark() -> ColourScale {
  radix(
    "18191b 111113 212225 272a2d 2e3135 363a3f 43484e 5a6169 696e77 777b84 b0b4ba edeef0 5b6069 ffffff",
  )
}

/// Radix Colors `sage`, dark mode.
pub fn sage_dark() -> ColourScale {
  radix(
    "171918 101211 202221 272a29 2e3130 373b39 444947 5b625f 63706b 717d79 adb5b2 eceeed 55625d ffffff",
  )
}

/// Radix Colors `olive`, dark mode.
pub fn olive_dark() -> ColourScale {
  radix(
    "181917 111210 212220 282a27 2f312e 383a36 454843 5c625b 687066 767d74 afb5ad eceeec 5a6258 ffffff",
  )
}

/// Radix Colors `sand`, dark mode.
pub fn sand_dark() -> ColourScale {
  radix(
    "191918 111110 222221 2a2a28 31312e 3b3a37 494844 62605b 6f6d66 7c7b74 b5b3ad eeeeec 615f58 ffffff",
  )
}

/// Radix Colors `tomato`, dark mode.
pub fn tomato_dark() -> ColourScale {
  radix(
    "1f1513 181111 391714 4e1511 5e1c16 6e2920 853a2d ac4d39 e54d2e ec6142 ff977d fbd3cb d73f20 ffffff",
  )
}

/// Radix Colors `red`, dark mode.
pub fn red_dark() -> ColourScale {
  radix(
    "201314 191111 3b1219 500f1c 611623 72232d 8c333a b54548 e5484d ec5d5e ff9592 ffd1d9 dc3439 ffffff",
  )
}

/// Radix Colors `ruby`, dark mode.
pub fn ruby_dark() -> ColourScale {
  radix(
    "1e1517 191113 3a141e 4e1325 5e1a2e 6f2539 883447 b3445a e54666 ec5a72 ff949d fed2e1 dc3355 ffffff",
  )
}

/// Radix Colors `crimson`, dark mode.
pub fn crimson_dark() -> ColourScale {
  radix(
    "201318 191114 381525 4d122f 5c1839 6d2545 873356 b0436e e93d82 ee518a ff92ad fdd3e8 e32974 ffffff",
  )
}

/// Radix Colors `pink`, dark mode.
pub fn pink_dark() -> ColourScale {
  radix(
    "21121d 191117 37172f 4b143d 591c47 692955 833869 a84885 d6409f de51a8 ff8dcc fdd1ea cb3193 ffffff",
  )
}

/// Radix Colors `plum`, dark mode.
pub fn plum_dark() -> ColourScale {
  radix(
    "201320 181118 351a35 451d47 512454 5e3061 734079 92549c ab4aba b658c4 e796f3 f4d4f4 9a44a7 ffffff",
  )
}

/// Radix Colors `purple`, dark mode.
pub fn purple_dark() -> ColourScale {
  radix(
    "1e1523 18111b 301c3b 3d224e 48295c 54346b 664282 8457aa 8e4ec6 9a5cd0 d19dff ecd9fa 8142b9 ffffff",
  )
}

/// Radix Colors `violet`, dark mode.
pub fn violet_dark() -> ColourScale {
  radix(
    "1b1525 14121f 291f43 33255b 3c2e69 473876 56468b 6958ad 6e56cf 7d66d9 baa7ff e2ddfe 5f47c3 ffffff",
  )
}

/// Radix Colors `iris`, dark mode.
pub fn iris_dark() -> ColourScale {
  radix(
    "171625 13131e 202248 262a65 303374 3d3e82 4a4a95 5958b1 5b5bd6 6e6ade b1a9ff e0dffe 4c4ccd ffffff",
  )
}

/// Radix Colors `indigo`, dark mode.
pub fn indigo_dark() -> ColourScale {
  radix(
    "141726 11131f 182449 1d2e62 253974 304384 3a4f97 435db1 3e63dd 5472e4 9eb1ff d6e1ff 2951d4 ffffff",
  )
}

/// Radix Colors `blue`, dark mode.
pub fn blue_dark() -> ColourScale {
  radix(
    "111927 0d1520 0d2847 003362 004074 104d87 205d9e 2870bd 0090ff 3b9eff 70b8ff c2e6ff 006ec3 ffffff",
  )
}

/// Radix Colors `cyan`, dark mode.
pub fn cyan_dark() -> ColourScale {
  radix(
    "101b20 0b161a 082c36 003848 004558 045468 12677e 11809c 00a2c7 23afd0 4ccce6 b6ecf7 e88cb1 ffffff",
  )
}

/// Radix Colors `teal`, dark mode.
pub fn teal_dark() -> ColourScale {
  radix(
    "111c1b 0d1514 0d2d2a 023b37 084843 145750 1c6961 207e73 12a594 0eb39e 0bd8b6 adf0dd 159788 ffffff",
  )
}

/// Radix Colors `jade`, dark mode.
pub fn jade_dark() -> ColourScale {
  radix(
    "121c18 0d1512 0f2e22 0b3b2c 114837 1b5745 246854 2a7e68 29a383 27b08b 1fd8a4 adf0d4 2a967a ffffff",
  )
}

/// Radix Colors `green`, dark mode.
pub fn green_dark() -> ColourScale {
  radix(
    "121b17 0e1512 132d21 113b29 174933 20573e 28684a 2f7c57 30a46c 33b074 3dd68c b1f1cb 2c9864 ffffff",
  )
}

/// Radix Colors `grass`, dark mode.
pub fn grass_dark() -> ColourScale {
  radix(
    "141a15 0e1511 1b2a1e 1d3a24 25482d 2d5736 366740 3e7949 46a758 53b365 71d083 c2f0c2 3c974d ffffff",
  )
}

/// Radix Colors `brown`, dark mode.
pub fn brown_dark() -> ColourScale {
  radix(
    "1c1816 12110f 28211d 322922 3e3128 4d3c2f 614a39 7c5f46 ad7f58 b88c67 dbb594 f2e1ca 9b724f ffffff",
  )
}

/// Radix Colors `bronze`, dark mode.
pub fn bronze_dark() -> ColourScale {
  radix(
    "1c1917 141110 262220 302a27 3b3330 493e3a 5a4c47 6f5f58 a18072 ae8c7e d4b3a5 ede0d9 927467 ffffff",
  )
}

/// Radix Colors `gold`, dark mode.
pub fn gold_dark() -> ColourScale {
  radix(
    "1b1a17 121211 24231f 2d2b26 38352e 444039 544f46 696256 978365 a39073 cbb99f e8e2d9 86755b ffffff",
  )
}

/// Radix Colors `sky`, dark mode.
pub fn sky_dark() -> ColourScale {
  radix(
    "111a27 0d141f 112840 113555 154467 1b537b 1f6692 197cae 7ce2fe a8eeff 75c7f0 c2f3ff 50d7fc 111a27",
  )
}

/// Radix Colors `mint`, dark mode.
pub fn mint_dark() -> ColourScale {
  radix(
    "0f1b1b 0e1515 092c2b 003a38 004744 105650 1e685f 277f70 86ead4 a8f5e5 58d5ba c4f5e1 68dac1 0f1b1b",
  )
}

/// Radix Colors `lime`, dark mode.
pub fn lime_dark() -> ColourScale {
  radix(
    "151a10 11130c 1f2917 29371d 334423 3d522a 496231 577538 bdee63 d4ff70 bde56c e3f7ba abd75b 151a10",
  )
}

/// Radix Colors `yellow`, dark mode.
pub fn yellow_dark() -> ColourScale {
  radix(
    "1b180f 14120b 2d2305 362b00 433500 524202 665417 836a21 ffe629 ffff57 f5e147 f6eeb4 fadc00 1b180f",
  )
}

/// Radix Colors `amber`, dark mode.
pub fn amber_dark() -> ColourScale {
  radix(
    "1d180f 16120c 302008 3f2700 4d3000 5c3d05 714f19 8f6424 ffc53d ffd60a ffca16 ffe7b3 ffd46f 1d180f",
  )
}

/// Radix Colors `orange`, dark mode.
pub fn orange_dark() -> ColourScale {
  radix(
    "1e160f 17120e 331e0b 462100 562800 66350c 7e451d a35829 f76b15 ff801f ffa057 ffe0c2 e96310 ffffff",
  )
}
