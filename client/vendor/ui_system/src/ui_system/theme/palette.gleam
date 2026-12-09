//// Raw colour scales. Each scale has the same 15 steps, light to dark, in the
//// Bluesky ALF layout: 0, 25, 50, 100 … 900, 950, 975, 1000.
////
//// Dark and dim themes are not separate palettes: they are these scales
//// *reversed* (step N takes the value of step 1000 - N). Step 500 maps to
//// itself, so every role's solid colour is the same in every theme.

import gleam/list

/// One colour scale: `#(step, hex)` pairs in step order.
pub type Scale =
  List(#(Int, String))

/// The steps every scale defines, light to dark.
pub const steps = [
  0, 25, 50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 950, 975, 1000,
]

/// The six colour roles. `Base` is the slate-blue grey ramp; `Accent` is the
/// magenta reserved for "the decision" (selected, winning, confident).
pub type Role {
  Base
  Primary
  Accent
  Success
  Warning
  Danger
}

pub const roles = [Base, Primary, Accent, Success, Warning, Danger]

pub fn role_name(role: Role) -> String {
  case role {
    Base -> "base"
    Primary -> "primary"
    Accent -> "accent"
    Success -> "success"
    Warning -> "warning"
    Danger -> "danger"
  }
}

pub fn role_from_name(name: String) -> Result(Role, Nil) {
  list.find(roles, fn(role) { role_name(role) == name })
}

/// lustre_ui's name for a role: `Accent` is its `secondary` scale.
pub fn lustre_name(role: Role) -> String {
  case role {
    Accent -> "secondary"
    _ -> role_name(role)
  }
}

/// The six scales of one palette.
pub type Palette {
  Palette(
    base: Scale,
    primary: Scale,
    accent: Scale,
    success: Scale,
    warning: Scale,
    danger: Scale,
  )
}

pub fn scale(palette: Palette, role: Role) -> Scale {
  case role {
    Base -> palette.base
    Primary -> palette.primary
    Accent -> palette.accent
    Success -> palette.success
    Warning -> palette.warning
    Danger -> palette.danger
  }
}

/// Replace one role's scale.
pub fn with_scale(palette: Palette, role: Role, scale: Scale) -> Palette {
  case role {
    Base -> Palette(..palette, base: scale)
    Primary -> Palette(..palette, primary: scale)
    Accent -> Palette(..palette, accent: scale)
    Success -> Palette(..palette, success: scale)
    Warning -> Palette(..palette, warning: scale)
    Danger -> Palette(..palette, danger: scale)
  }
}

/// Look up one step. Every scale in this module defines every step; a missing
/// step falls back to magenta so it is impossible to miss on screen.
pub fn get(scale: Scale, step: Int) -> String {
  case list.key_find(scale, step) {
    Ok(hex) -> hex
    Error(Nil) -> "#ff00ff"
  }
}

/// Mirror a scale: step N gets the colour of step 1000 - N.
pub fn reverse(scale: Scale) -> Scale {
  list.map(steps, fn(step) { #(step, get(scale, 1000 - step)) })
}

pub fn reverse_palette(palette: Palette) -> Palette {
  Palette(
    base: reverse(palette.base),
    primary: reverse(palette.primary),
    accent: reverse(palette.accent),
    success: reverse(palette.success),
    warning: reverse(palette.warning),
    danger: reverse(palette.danger),
  )
}

// ROLE SPECS ------------------------------------------------------------------

/// What a role's aliases point at. Steps refer to the role's own scale, so
/// they flip with the theme; `on_solid` is a fixed colour because the solid
/// step (500) is the same in every theme.
pub type RoleSpec {
  RoleSpec(
    solid: Int,
    on_solid: OnSolid,
    soft: Int,
    soft_hover: Int,
    soft_ink: Int,
    ink: Int,
    border: Int,
    /// What hover and press mix the solid colour with: `#000` darkens it
    /// (light text on solid), `#fff` lightens it (dark text on solid), so the
    /// text gets more contrast on hover, never less.
    hover_toward: String,
  )
}

pub type OnSolid {
  /// A fixed colour, the same in every theme.
  Fixed(String)
  /// A step of the base scale, so it flips with the theme.
  BaseStep(Int)
}

pub fn role_spec(role: Role) -> RoleSpec {
  case role {
    Base -> RoleSpec(900, BaseStep(0), 50, 100, 800, 800, 300, "#000")
    Primary -> RoleSpec(500, Fixed("#ffffff"), 50, 100, 700, 600, 500, "#000")
    Accent -> RoleSpec(500, Fixed("#26091d"), 50, 100, 800, 700, 500, "#fff")
    Success -> RoleSpec(500, Fixed("#01190d"), 50, 100, 800, 700, 500, "#fff")
    Warning -> RoleSpec(500, Fixed("#241b00"), 50, 100, 800, 800, 500, "#fff")
    Danger -> RoleSpec(500, Fixed("#ffffff"), 50, 100, 700, 600, 500, "#000")
  }
}

/// Where lustre_ui's colour-scale slots sit on one of our scales, as
/// `#(slot, step)` with slots in CSS spelling (`bg-subtle`). `solid-text` is
/// not a step: it is the role's on-solid colour.
pub fn slot_steps(role: Role) -> List(#(String, Int)) {
  let spec = role_spec(role)
  let #(text, text_subtle) = case role {
    Base -> #(975, 600)
    _ -> #(900, spec.ink)
  }
  [
    #("bg", 0),
    #("bg-subtle", 25),
    #("tint", 100),
    #("tint-subtle", 50),
    #("tint-strong", 200),
    #("accent", 300),
    #("accent-subtle", 200),
    #("accent-strong", 400),
    #("solid", spec.solid),
    #("solid-subtle", neighbour(spec.solid, -1)),
    #("solid-strong", neighbour(spec.solid, 1)),
    #("text", text),
    #("text-subtle", text_subtle),
  ]
}

/// The step `by` places away from `step` in `steps`, clamped at the ends.
fn neighbour(step: Int, by: Int) -> Int {
  let indexed = list.index_map(steps, fn(s, i) { #(s, i) })
  let index = case list.key_find(indexed, step) {
    Ok(i) -> i + by
    Error(Nil) -> 0
  }
  let last = list.length(steps) - 1
  let index = case index < 0, index > last {
    True, _ -> 0
    _, True -> last
    _, _ -> index
  }
  case list.drop(steps, index) {
    [s, ..] -> s
    [] -> step
  }
}

fn make(values: List(String)) -> Scale {
  list.zip(steps, values)
}

// SCALES ----------------------------------------------------------------------

/// Slate-blue tinted greys (Bluesky `contrast`).
pub fn base() -> Scale {
  make([
    "#ffffff", "#f9fafb", "#eff2f6", "#dce2ea", "#c0cad8", "#a5b2c5", "#8798b0",
    "#667b99", "#526580", "#405168", "#313f54", "#232e3e", "#19222e", "#111822",
    "#000000",
  ])
}

/// A lower-contrast grey ramp. Reversed, it gives the dim theme: page
/// `#151d28` instead of black.
pub fn base_subdued() -> Scale {
  make([
    "#ffffff", "#f7f9fb", "#eef1f5", "#dde3eb", "#c3cdda", "#a8b6c8", "#8d9eb5",
    "#7488a2", "#5f738d", "#4c5f78", "#3a4b62", "#2b3a4f", "#212e3f", "#1c2736",
    "#151d28",
  ])
}

/// Bluesky blue.
pub fn primary() -> Scale {
  make([
    "#ffffff", "#f5f9ff", "#e5f0ff", "#cce1ff", "#a8ccff", "#75afff", "#4291ff",
    "#006aff", "#0059d6", "#0048ad", "#00398a", "#002861", "#001e47", "#001533",
    "#000a1a",
  ])
}

/// TypeSafe magenta: the decision accent.
pub fn accent() -> Scale {
  make([
    "#ffffff", "#fef5fb", "#fde8f6", "#fad0ec", "#f5acdd", "#ef86cd", "#ea6ac3",
    "#e551ba", "#c93a9e", "#a12c7e", "#7a215f", "#561743", "#3d102f", "#26091d",
    "#12040e",
  ])
}

/// Bluesky positive green.
pub fn success() -> Scale {
  make([
    "#ffffff", "#ecfef5", "#d3fde8", "#a3facf", "#6af6b0", "#2cf28f", "#0dd370",
    "#09b35e", "#04904a", "#036d38", "#04522b", "#033f21", "#022c17", "#01190d",
    "#000d07",
  ])
}

/// Built around Bluesky's warning yellow `#ffc404`.
pub fn warning() -> Scale {
  make([
    "#ffffff", "#fffcf0", "#fff7d6", "#ffeead", "#ffe380", "#ffd84d", "#ffcd24",
    "#ffc404", "#d9a400", "#a87f00", "#7a5c00", "#574200", "#3d2e00", "#241b00",
    "#120d00",
  ])
}

/// Bluesky negative red; step 500 nudged from `#e91646` to `#e5143f` so
/// white text on it reaches 4.5:1.
pub fn danger() -> Scale {
  make([
    "#ffffff", "#fff5f7", "#fee7ec", "#fdd3dd", "#fbbbca", "#f891a9", "#f65a7f",
    "#e5143f", "#ca123d", "#a71134", "#7f0b26", "#5f071c", "#430513", "#29030c",
    "#140106",
  ])
}

pub fn default() -> Palette {
  Palette(
    base: base(),
    primary: primary(),
    accent: accent(),
    success: success(),
    warning: warning(),
    danger: danger(),
  )
}
