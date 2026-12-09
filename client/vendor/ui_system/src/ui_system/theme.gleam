//// Themes: the raw colour scales for light, dim and dark, the semantic tokens
//// built on them, and the stylesheet that defines them all as CSS custom
//// properties.
////
//// There are three layers of tokens, and components only use the last two:
////
//// 1. Raw scales: `--ui-primary-500`, `--ui-base-50` … These are the only
////    values that change between light, dim and dark.
//// 2. Semantic tokens: `--ui-page`, `--ui-ink`, `--ui-border`, `--ui-focus` …
//// 3. Role aliases: `--ui-role-solid`, `--ui-role-soft`, `--ui-role-ink` …
////    set by a `ui-role-*` class (see `ui_system/role`) and inherited, so one
////    class on a card turns every button inside it red.
////
//// The module also has lustre_ui's theme API (`new`, `default`, the `with_*`
//// builders, `to_style`, `inject`, `use_primary` … and the `primary.solid`
//// style records), so `lustre/ui/theme` code works unchanged:
////
//// ```gleam
//// import ui_system/colour
//// import ui_system/theme
////
//// pub fn view(model) {
////   theme.default()
////   |> theme.with_primary_scale(colour.iris())
////   |> theme.inject(fn() { page(model) })
//// }
//// ```
////
//// The stylesheet also defines lustre_ui's `--lustre-ui-*` variables as
//// aliases of ours. They hold colours, not lustre_ui's `r g b` triples: write
//// `var(--lustre-ui-primary-solid)`, or use `theme.primary.solid`.

import gleam/dict.{type Dict}
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import lustre/attribute.{type Attribute}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/colour.{type ColourPalette, type ColourScale} as ui_colour
import ui_system/role
import ui_system/theme/contrast
import ui_system/theme/palette.{
  type Palette, type Role, type Scale, Accent, Base, BaseStep, Danger, Fixed,
  Primary, Success, Warning,
}

// TYPES -----------------------------------------------------------------------

pub type Mode {
  Light
  Dim
  Dark
}

pub const modes = [Light, Dim, Dark]

pub fn mode_name(mode: Mode) -> String {
  case mode {
    Light -> "light"
    Dim -> "dim"
    Dark -> "dark"
  }
}

pub fn mode_from_name(name: String) -> Result(Mode, Nil) {
  list.find(modes, fn(mode) { mode_name(mode) == name })
}

/// Corner style. `Rounded` is the Bluesky look; `Square` sets every radius
/// token to zero for the TypeSafe look. Circles (`--ui-radius-round`) stay
/// round.
pub type Radius {
  Rounded
  Square
}

/// The theme's font stacks, each written as a CSS `font-family` value.
/// `body` is `--ui-font-sans`, `code` is `--ui-font-mono`, and headings use
/// `heading`. Load any web fonts yourself.
pub type Fonts {
  Fonts(heading: String, body: String, code: String)
}

/// A size scale for `with_space` and `with_radius`, in rem: `12.0` is
/// `12rem`, so it follows the user's text size.
pub type SizeScale {
  SizeScale(
    xs: Float,
    sm: Float,
    md: Float,
    lg: Float,
    xl: Float,
    xl_2: Float,
    xl_3: Float,
  )
}

/// Where a theme, or its dark palette, applies. `Global` is the whole page;
/// `Class("x")` is elements with class `x` and everything inside them;
/// `DataAttribute("x", "y")` is `[data-x="y"]` (any value when `y` is `""`).
pub type Selector {
  Global
  Class(String)
  DataAttribute(String, String)
}

/// A theme: palette, fonts and sizes, and where it applies. Build one with
/// `default` or `new` and the `with_*` functions, then render it with
/// `to_style` (or `inject`). The bundled `ui_system.css` already contains
/// `default()`.
pub opaque type Theme {
  Theme(
    id: String,
    selector: Selector,
    font: Fonts,
    /// `None` keeps ui_system's own radius tokens.
    radius: Option(SizeScale),
    /// `None` keeps ui_system's own space tokens.
    space: Option(SizeScale),
    light: Palette,
    /// The selector that switches to dark (besides `data-ui-theme="dark"`)
    /// and, if set, an explicit dark palette. Without one, dark is the light
    /// palette reversed. `None` means no automatic dark mode at all.
    dark: Option(#(Selector, Option(Palette))),
    /// The base scale reversed for the dim mode.
    dim_base: Scale,
    /// Text-on-solid colours that replace a role's default, from a scale's
    /// `solid_text`.
    on_solid: List(#(Role, String)),
  )
}

// CONSTRUCTORS ----------------------------------------------------------------

const sans =
  "\"Inter\", \"InterVariable\", system-ui, -apple-system, \"Segoe UI\", Roboto, sans-serif"

const mono =
  "\"JetBrains Mono\", ui-monospace, \"SFMono-Regular\", Menlo, Consolas, monospace"

/// The ui_system theme: the Bluesky palette with the magenta accent as
/// lustre_ui's `secondary`, Inter and JetBrains Mono, applied to the whole
/// page. It follows `prefers-color-scheme`, and an element with class `dark`
/// (or `theme.mode(theme.Dark)`) turns dark with everything inside it.
pub fn default() -> Theme {
  Theme(..new("lustre-ui-default", Global), dark: Some(#(Class("dark"), None)))
}

/// A theme with the given id and selector and ui_system's default palette,
/// fonts and sizes, but no automatic dark mode: add one with
/// `with_dark_palette`. An empty id becomes `"default"`.
pub fn new(id: String, selector: Selector) -> Theme {
  Theme(
    id: case id {
      "" -> "default"
      id -> id
    },
    selector:,
    font: Fonts(heading: sans, body: sans, code: mono),
    radius: None,
    space: None,
    light: palette.default(),
    dark: None,
    dim_base: palette.base_subdued(),
    on_solid: [],
  )
}

/// A size scale stepping by ×1.333 either side of `base`.
pub fn perfect_fourth(base: Float) -> SizeScale {
  ratio_scale(base, 1.333)
}

/// A size scale stepping by ×1.414 either side of `base`.
pub fn augmented_forth(base: Float) -> SizeScale {
  ratio_scale(base, 1.414)
}

/// A size scale stepping by ×1.5 either side of `base`.
pub fn perfect_fifth(base: Float) -> SizeScale {
  ratio_scale(base, 1.5)
}

/// A size scale stepping by ×1.618 either side of `base`.
pub fn golden_ratio(base: Float) -> SizeScale {
  ratio_scale(base, 1.618)
}

fn ratio_scale(md: Float, ratio: Float) -> SizeScale {
  let sm = md /. ratio
  let lg = md *. ratio
  let xl = lg *. ratio
  let xl_2 = xl *. ratio
  SizeScale(xs: sm /. ratio, sm:, md:, lg:, xl:, xl_2:, xl_3: xl_2 *. ratio)
}

// BUILDERS --------------------------------------------------------------------

/// Replace all three font stacks.
pub fn with_fonts(theme: Theme, fonts: Fonts) -> Theme {
  Theme(..theme, font: fonts)
}

/// The font stack for `h1` to `h6`.
pub fn with_heading_font(theme: Theme, font: String) -> Theme {
  Theme(..theme, font: Fonts(..theme.font, heading: font))
}

/// The font stack for body text (`--ui-font-sans`).
pub fn with_body_font(theme: Theme, font: String) -> Theme {
  Theme(..theme, font: Fonts(..theme.font, body: font))
}

/// The font stack for code (`--ui-font-mono`).
pub fn with_code_font(theme: Theme, font: String) -> Theme {
  Theme(..theme, font: Fonts(..theme.font, code: font))
}

/// Replace the radius tokens `xs` to `xl`, `2xl` and `3xl` with a size
/// scale (`xl_2` and `xl_3` are `2xl` and `3xl`). `2xs` keeps its value.
pub fn with_radius(theme: Theme, scale: SizeScale) -> Theme {
  Theme(..theme, radius: Some(scale))
}

/// Replace the space tokens `xs` to `xl`, `2xl` and `3xl` with a size scale.
/// `2xs`, `4xl` and `5xl` keep their values.
pub fn with_space(theme: Theme, scale: SizeScale) -> Theme {
  Theme(..theme, space: Some(scale))
}

/// Replace the light palette. Each lustre_ui scale is spread over ui_system's
/// steps (see `colour.to_scale`); `secondary` becomes the accent role. The
/// dim and derived dark modes follow, since they reverse the light palette.
pub fn with_light_palette(theme: Theme, colours: ColourPalette) -> Theme {
  list.fold(palette.roles, theme, fn(theme, role) {
    set_scale(theme, role, ui_colour.scale_for(colours, role))
  })
}

/// Replace the base (grey) scale.
pub fn with_base_scale(theme: Theme, scale: ColourScale) -> Theme {
  set_scale(theme, Base, scale)
}

/// Replace the primary scale.
pub fn with_primary_scale(theme: Theme, scale: ColourScale) -> Theme {
  set_scale(theme, Primary, scale)
}

/// Replace the secondary scale: ui_system's accent role, the colour of the
/// decision.
pub fn with_secondary_scale(theme: Theme, scale: ColourScale) -> Theme {
  set_scale(theme, Accent, scale)
}

/// Replace the success scale.
pub fn with_success_scale(theme: Theme, scale: ColourScale) -> Theme {
  set_scale(theme, Success, scale)
}

/// Replace the warning scale.
pub fn with_warning_scale(theme: Theme, scale: ColourScale) -> Theme {
  set_scale(theme, Warning, scale)
}

/// Replace the danger scale.
pub fn with_danger_scale(theme: Theme, scale: ColourScale) -> Theme {
  set_scale(theme, Danger, scale)
}

fn set_scale(theme: Theme, role: Role, scale: ColourScale) -> Theme {
  let ours = ui_colour.to_scale(scale)
  let theme = Theme(..theme, light: palette.with_scale(theme.light, role, ours))
  case role {
    // The base role's on-solid is its own step 0, so its text keeps
    // following the theme.
    Base -> Theme(..theme, dim_base: ours)
    _ ->
      Theme(
        ..theme,
        on_solid: list.key_set(
          theme.on_solid,
          role,
          ui_colour.to_hex(scale.solid_text),
        ),
      )
  }
}

/// Add a dark palette, or replace it, and the selector that switches to it.
/// Dark also applies when the user's system prefers a dark colour scheme,
/// and under `theme.mode(theme.Dark)`. With `Global` it only follows the
/// system. The palette's scales should be dark ones, like
/// `colour.slate_dark()`.
pub fn with_dark_palette(
  theme: Theme,
  selector: Selector,
  colours: ColourPalette,
) -> Theme {
  Theme(..theme, dark: Some(#(selector, Some(ui_colour.to_palette(colours)))))
}

/// Replace the dark base scale. Does nothing without a dark mode.
pub fn with_dark_base_scale(theme: Theme, scale: ColourScale) -> Theme {
  set_dark_scale(theme, Base, scale)
}

/// Replace the dark primary scale. Does nothing without a dark mode.
pub fn with_dark_primary_scale(theme: Theme, scale: ColourScale) -> Theme {
  set_dark_scale(theme, Primary, scale)
}

/// Replace the dark secondary (accent) scale. Does nothing without a dark
/// mode.
pub fn with_dark_secondary_scale(theme: Theme, scale: ColourScale) -> Theme {
  set_dark_scale(theme, Accent, scale)
}

/// Replace the dark success scale. Does nothing without a dark mode.
pub fn with_dark_success_scale(theme: Theme, scale: ColourScale) -> Theme {
  set_dark_scale(theme, Success, scale)
}

/// Replace the dark warning scale. Does nothing without a dark mode.
pub fn with_dark_warning_scale(theme: Theme, scale: ColourScale) -> Theme {
  set_dark_scale(theme, Warning, scale)
}

/// Replace the dark danger scale. Does nothing without a dark mode.
pub fn with_dark_danger_scale(theme: Theme, scale: ColourScale) -> Theme {
  set_dark_scale(theme, Danger, scale)
}

fn set_dark_scale(theme: Theme, role: Role, scale: ColourScale) -> Theme {
  case theme.dark {
    None -> theme
    Some(#(selector, dark)) -> {
      let dark =
        option.lazy_unwrap(dark, fn() { palette.reverse_palette(theme.light) })
        |> palette.with_scale(role, ui_colour.to_scale(scale))
      Theme(..theme, dark: Some(#(selector, Some(dark))))
    }
  }
}

/// Replace the light palette with one of ui_system's own (see
/// `ui_system/theme/palette`).
pub fn with_palette(theme: Theme, colours: Palette) -> Theme {
  Theme(..theme, light: colours, on_solid: [])
}

/// Replace the base scale the dim mode reverses.
pub fn with_dim_base(theme: Theme, scale: Scale) -> Theme {
  Theme(..theme, dim_base: scale)
}

/// The palette actually painted in a mode.
pub fn palette_for(theme: Theme, mode: Mode) -> Palette {
  case mode, theme.dark {
    Light, _ -> theme.light
    _, Some(#(_, Some(dark))) -> dark
    Dark, _ -> palette.reverse_palette(theme.light)
    Dim, _ ->
      palette.Palette(
        ..palette.reverse_palette(theme.light),
        base: palette.reverse(theme.dim_base),
      )
  }
}

// ATTRIBUTES ------------------------------------------------------------------

/// Put an element (usually `<html>`) and everything inside it in a mode.
/// Without one, the page follows `prefers-color-scheme`.
pub fn mode(mode: Mode) -> Attribute(msg) {
  attribute.data("ui-theme", mode_name(mode))
}

/// Set the corner style of an element and everything inside it. (lustre_ui's
/// `theme.radius` is the record of radius tokens below.)
pub fn corners(radius: Radius) -> Attribute(msg) {
  attribute.data("ui-radius", case radius {
    Rounded -> "rounded"
    Square -> "square"
  })
}

/// Colour an element and everything inside it with the base scale. Same as
/// `role.base()`.
pub fn use_base() -> Attribute(msg) {
  role.base()
}

/// Colour an element and everything inside it with the primary scale. Same
/// as `role.primary()`.
pub fn use_primary() -> Attribute(msg) {
  role.primary()
}

/// Colour an element and everything inside it with the secondary scale:
/// ui_system's accent. Same as `role.secondary()`.
pub fn use_secondary() -> Attribute(msg) {
  role.secondary()
}

/// Colour an element and everything inside it with the success scale.
pub fn use_success() -> Attribute(msg) {
  role.success()
}

/// Colour an element and everything inside it with the warning scale.
pub fn use_warning() -> Attribute(msg) {
  role.warning()
}

/// Colour an element and everything inside it with the danger scale.
pub fn use_danger() -> Attribute(msg) {
  role.danger()
}

// CONVERSIONS -----------------------------------------------------------------

/// Render the theme's `<style>` element, then the view.
pub fn inject(theme: Theme, view: fn() -> Element(msg)) -> Element(msg) {
  element.fragment([to_style(theme:), view()])
}

/// The theme as a `<style>` element, marked `data-lustre-ui-theme="<id>"`.
pub fn to_style(theme theme: Theme) -> Element(msg) {
  html.style(
    [attribute.attribute("data-lustre-ui-theme", theme.id)],
    to_css(theme),
  )
}

/// A `<style>` element with this theme's tokens, for apps that customise the
/// palette at runtime. Like `to_style`, but marked `data-ui-theme-style`.
pub fn style(theme: Theme) -> Element(msg) {
  html.style([attribute.data("ui-theme-style", "")], to_css(theme))
}

// ROLE TOKENS -----------------------------------------------------------------

/// What a role's aliases point at; see `palette.RoleSpec`.
pub type RoleSpec =
  palette.RoleSpec

pub fn role_spec(role: Role) -> RoleSpec {
  palette.role_spec(role)
}

/// How much of the solid colour is kept when darkening it for hover and press.
pub const hover_mix = 88

pub const active_mix = 78

/// The text-on-solid colour for a role, as CSS: a theme override, the role's
/// fixed colour, or a base step.
fn on_solid_css(theme: Theme, role: Role) -> String {
  case list.key_find(theme.on_solid, role), role_spec(role).on_solid {
    Ok(hex), _ -> hex
    _, Fixed(hex) -> hex
    _, BaseStep(n) -> "var(--ui-base-" <> int.to_string(n) <> ")"
  }
}

/// What hover mixes a role's solid colour with: towards black under light
/// text, towards white under dark text.
fn hover_toward(theme: Theme, role: Role) -> String {
  case list.key_find(theme.on_solid, role) {
    Ok(hex) ->
      case contrast.parse(hex) {
        Ok(rgb) ->
          case contrast.luminance(rgb) >. 0.4 {
            True -> "#000"
            False -> "#fff"
          }
        Error(Nil) -> role_spec(role).hover_toward
      }
    Error(Nil) -> role_spec(role).hover_toward
  }
}

/// The colour `--ui-role-on-solid` resolves to for a role in a mode.
pub fn on_solid_hex(theme: Theme, mode: Mode, role: Role) -> String {
  case list.key_find(theme.on_solid, role), role_spec(role).on_solid {
    Ok(hex), _ -> hex
    _, Fixed(hex) -> hex
    _, BaseStep(step) -> palette.get(palette_for(theme, mode).base, step)
  }
}

pub fn solid_hex(theme: Theme, mode: Mode, role: Role) -> String {
  let scale = palette.scale(palette_for(theme, mode), role)
  palette.get(scale, role_spec(role).solid)
}

pub fn solid_hover_hex(theme: Theme, mode: Mode, role: Role) -> String {
  let toward = case hover_toward(theme, role) {
    "#fff" -> "#ffffff"
    _ -> "#000000"
  }
  contrast.hex_mix(solid_hex(theme, mode, role), toward, hover_mix)
}

pub fn step_hex(theme: Theme, mode: Mode, role: Role, step: Int) -> String {
  palette.get(palette.scale(palette_for(theme, mode), role), step)
}

/// The semantic surface and text tokens, as steps of the base scale.
pub const surface_steps = [
  #("page", 0),
  #("surface", 0),
  #("surface-2", 25),
  #("surface-3", 50),
  #("ink", 975),
  #("ink-2", 800),
  #("muted", 600),
  #("faint", 400),
  #("border", 100),
  #("border-strong", 200),
  #("control", 300),
]

// CSS -------------------------------------------------------------------------

/// The whole token stylesheet.
pub fn to_css(theme: Theme) -> String {
  let root = root_selector(theme.selector)
  let at = within(theme.selector, _)
  let #(dark_selectors, follow_system) = case theme.dark {
    None -> #([], False)
    Some(#(Global, _)) -> #([], True)
    Some(#(selector, _)) -> #([at(compound_selector(selector))], True)
  }
  let mode_vars = fn(mode, scheme, shadow) {
    [
      "color-scheme: " <> scheme,
      "--lustre-ui-color-scheme: " <> scheme,
      "--ui-shadow-color: " <> shadow,
      ..raw_vars(palette_for(theme, mode))
    ]
  }
  let dark_vars = mode_vars(Dark, "dark", "rgb(0 0 0 / 45%)")
  [
    [
      "/* ui_system tokens: generated by theme.to_css, do not edit */",
      block([root, at("[data-ui-theme=\"light\"]")], {
        mode_vars(Light, "light", "rgb(0 0 0 / 10%)")
      }),
      block([at("[data-ui-theme=\"dim\"]")], {
        mode_vars(Dim, "dark", "rgb(0 0 0 / 35%)")
      }),
      block([at("[data-ui-theme=\"dark\"]"), ..dark_selectors], dark_vars),
    ],
    case follow_system {
      True -> [
        "@media (prefers-color-scheme: dark) {\n"
        <> block([root <> ":not([data-ui-theme])"], dark_vars)
        <> "}",
      ]
      False -> []
    },
    [
      block(
        [root, at("[data-ui-theme]"), ..dark_selectors],
        list.flatten([
          semantic_vars(),
          role_vars(theme, Primary),
          lustre_scale_vars(theme),
          lustre_context_vars(Base),
        ]),
      ),
      block([root], scale_vars(theme)),
      block(
        [
          case theme.selector {
            Global -> ":where(h1, h2, h3, h4, h5, h6)"
            _ -> ":where(" <> root <> ") :where(h1, h2, h3, h4, h5, h6)"
          },
        ],
        ["font-family: var(--ui-font-heading)"],
      ),
      block([at("[data-ui-radius=\"square\"]")], square_vars()),
      "@media (prefers-reduced-motion: reduce) {\n"
        <> block([root], [
        "--ui-dur-fast: 1ms", "--ui-dur-fade: 1ms", "--ui-dur-overlay: 1ms",
        "--ui-dur-slow: 1ms",
      ])
        <> "}",
    ],
    list.map(palette.roles, fn(role) {
      block(
        [
          at(".ui-role-" <> palette.role_name(role)),
          at("[data-scale=\"" <> palette.lustre_name(role) <> "\"]"),
        ],
        list.append(role_vars(theme, role), lustre_context_vars(role)),
      )
    }),
  ]
  |> list.flatten
  |> string.join("\n")
}

/// The selector for the theme's root element.
fn root_selector(selector: Selector) -> String {
  case selector {
    Global -> ":root"
    _ -> compound_selector(selector)
  }
}

fn compound_selector(selector: Selector) -> String {
  case selector {
    Global -> ":root"
    Class(class) -> "." <> class
    DataAttribute(name, "") -> "[data-" <> name <> "]"
    DataAttribute(name, value) ->
      "[data-" <> name <> "=\"" <> escape_quotes(value) <> "\"]"
  }
}

fn escape_quotes(value: String) -> String {
  string.replace(value, "\"", "\\\"")
}

/// A compound selector (`.x`, `[data-x]`) limited to the theme's scope: the
/// scope element itself or anything inside it.
fn within(scope: Selector, compound: String) -> String {
  case scope {
    Global -> compound
    _ -> {
      let root = compound_selector(scope)
      ":is(" <> root <> ", " <> root <> " *)" <> compound
    }
  }
}

fn block(selectors: List(String), declarations: List(String)) -> String {
  string.join(selectors, ", ")
  <> " {\n"
  <> string.join(list.map(declarations, fn(d) { "  " <> d <> ";\n" }), "")
  <> "}\n"
}

fn raw_vars(palette: Palette) -> List(String) {
  use role <- list.flat_map(palette.roles)
  let name = palette.role_name(role)
  use #(step, hex) <- list.map(palette.scale(palette, role))
  "--ui-" <> name <> "-" <> int.to_string(step) <> ": " <> hex
}

fn semantic_vars() -> List(String) {
  let surfaces =
    list.map(surface_steps, fn(pair) {
      "--ui-" <> pair.0 <> ": var(--ui-base-" <> int.to_string(pair.1) <> ")"
    })
  list.append(surfaces, [
    "--ui-focus: var(--ui-primary-500)",
    "--ui-accent: var(--ui-accent-500)",
    "--ui-accent-ink: var(--ui-accent-700)",
    "--ui-link: var(--ui-primary-600)",
    "--ui-backdrop: rgb(0 0 0 / 55%)",
    "color: var(--ui-ink)",
  ])
}

fn role_vars(theme: Theme, role: Role) -> List(String) {
  let name = palette.role_name(role)
  let spec = role_spec(role)
  let step = fn(n) { "var(--ui-" <> name <> "-" <> int.to_string(n) <> ")" }
  let solid = step(spec.solid)
  let toward = hover_toward(theme, role)
  [
    "--ui-role-solid: " <> solid,
    "--ui-role-solid-hover: color-mix(in srgb, "
      <> solid
      <> " "
      <> int.to_string(hover_mix)
      <> "%, "
      <> toward
      <> ")",
    "--ui-role-solid-active: color-mix(in srgb, "
      <> solid
      <> " "
      <> int.to_string(active_mix)
      <> "%, "
      <> toward
      <> ")",
    "--ui-role-on-solid: " <> on_solid_css(theme, role),
    "--ui-role-soft: " <> step(spec.soft),
    "--ui-role-soft-hover: " <> step(spec.soft_hover),
    "--ui-role-soft-ink: " <> step(spec.soft_ink),
    "--ui-role-ink: " <> step(spec.ink),
    "--ui-role-border: " <> step(spec.border),
    "--ui-role-tint: color-mix(in srgb, " <> solid <> " 12%, transparent)",
    "--ui-role-tint-strong: color-mix(in srgb, "
      <> solid
      <> " 22%, transparent)",
  ]
}

/// lustre_ui's per-scale variables (`--lustre-ui-primary-solid` …) as
/// aliases of our steps.
fn lustre_scale_vars(theme: Theme) -> List(String) {
  use role <- list.flat_map(palette.roles)
  let name = palette.role_name(role)
  let prefix = "--lustre-ui-" <> palette.lustre_name(role) <> "-"
  let steps =
    list.map(palette.slot_steps(role), fn(slot) {
      prefix
      <> slot.0
      <> ": var(--ui-"
      <> name
      <> "-"
      <> int.to_string(slot.1)
      <> ")"
    })
  list.append(steps, [prefix <> "solid-text: " <> on_solid_css(theme, role)])
}

const lustre_slots = [
  "bg", "bg-subtle", "tint", "tint-subtle", "tint-strong", "accent",
  "accent-subtle", "accent-strong", "solid", "solid-subtle", "solid-strong",
  "solid-text", "text", "text-subtle",
]

/// lustre_ui's context variables (`--lustre-ui-solid` …) pointing at one
/// role's scale.
fn lustre_context_vars(role: Role) -> List(String) {
  let name = palette.lustre_name(role)
  use slot <- list.map(lustre_slots)
  "--lustre-ui-" <> slot <> ": var(--lustre-ui-" <> name <> "-" <> slot <> ")"
}

pub const space = [
  #("2xs", 2),
  #("xs", 4),
  #("sm", 8),
  #("md", 12),
  #("lg", 16),
  #("xl", 20),
  #("2xl", 24),
  #("3xl", 28),
  #("4xl", 32),
  #("5xl", 40),
]

pub const radii = [
  #("2xs", 2),
  #("xs", 4),
  #("sm", 8),
  #("md", 12),
  #("lg", 16),
  #("xl", 20),
  #("2xl", 24),
  #("3xl", 32),
]

/// A ×1.25-ish scale around 15px, rounded to whole pixels, in rem.
pub const font_sizes = [
  #("2xs", "0.625rem"),
  #("xs", "0.6875rem"),
  #("sm", "0.8125rem"),
  #("md", "0.9375rem"),
  #("lg", "1.0625rem"),
  #("xl", "1.1875rem"),
  #("2xl", "1.3125rem"),
  #("3xl", "1.5rem"),
  #("4xl", "1.875rem"),
  #("5xl", "2.375rem"),
]

/// lustre_ui's size names and the tokens they alias.
const lustre_sizes = [
  #("xs", "xs"),
  #("sm", "sm"),
  #("md", "md"),
  #("lg", "lg"),
  #("xl", "xl"),
  #("xl-2", "2xl"),
  #("xl-3", "3xl"),
]

/// Our token values, with a theme's size scale replacing the ones lustre_ui
/// names.
fn sizes(defaults: List(#(String, Int)), scale: Option(SizeScale)) {
  let px = fn(n) { int.to_string(n) <> "px" }
  let overrides = case scale {
    None -> []
    Some(s) -> {
      let rem = fn(x) { float.to_string(float.to_precision(x, 4)) <> "rem" }
      [
        #("xs", rem(s.xs)),
        #("sm", rem(s.sm)),
        #("md", rem(s.md)),
        #("lg", rem(s.lg)),
        #("xl", rem(s.xl)),
        #("2xl", rem(s.xl_2)),
        #("3xl", rem(s.xl_3)),
      ]
    }
  }
  use #(name, value) <- list.map(defaults)
  #(name, result.unwrap(list.key_find(overrides, name), px(value)))
}

fn scale_vars(theme: Theme) -> List(String) {
  let alias = fn(lustre, ours) {
    use #(lustre_name, name) <- list.map(lustre_sizes)
    "--lustre-ui-"
    <> lustre
    <> "-"
    <> lustre_name
    <> ": var(--ui-"
    <> ours
    <> "-"
    <> name
    <> ")"
  }
  list.flatten([
    [
      "--ui-font-heading: " <> theme.font.heading,
      "--ui-font-sans: " <> theme.font.body,
      "--ui-font-mono: " <> theme.font.code,
    ],
    list.map(sizes(space, theme.space), fn(p) {
      "--ui-space-" <> p.0 <> ": " <> p.1
    }),
    list.map(sizes(radii, theme.radius), fn(p) {
      "--ui-radius-" <> p.0 <> ": " <> p.1
    }),
    ["--ui-radius-full: 999px", "--ui-radius-round: 50%"],
    list.map(font_sizes, fn(p) { "--ui-text-" <> p.0 <> ": " <> p.1 }),
    [
      "--ui-leading-tight: 1.15",
      "--ui-leading-snug: 1.3",
      "--ui-leading-relaxed: 1.5",
      "--ui-weight-regular: 400",
      "--ui-weight-medium: 500",
      "--ui-weight-semibold: 600",
      "--ui-weight-bold: 700",
      "--ui-ease: cubic-bezier(0.17, 0.73, 0.14, 1)",
      "--ui-ease-overlay: cubic-bezier(0.16, 1, 0.3, 1)",
      "--ui-dur-fast: 100ms",
      "--ui-dur-fade: 150ms",
      "--ui-dur-overlay: 300ms",
      "--ui-dur-slow: 500ms",
      "--ui-shadow-xs: 0 2px 8px var(--ui-shadow-color)",
      "--ui-shadow-sm: 0 4px 6px -1px var(--ui-shadow-color), 0 2px 4px -2px var(--ui-shadow-color)",
      "--ui-shadow-md: 0 10px 15px -3px var(--ui-shadow-color), 0 4px 6px -4px var(--ui-shadow-color)",
      "--ui-shadow-lg: 0 20px 25px -5px var(--ui-shadow-color), 0 8px 10px -6px var(--ui-shadow-color)",
      "--ui-shadow-hard: 2px 2px 0 var(--ui-ink)",
      "--ui-focus-width: 2px",
      "--ui-focus-offset: 2px",
      "--ui-control-sm: 28px",
      "--ui-control-md: 36px",
      "--ui-control-lg: 44px",
    ],
    [
      "--lustre-ui-id: " <> theme.id,
      "--lustre-ui-font-heading: var(--ui-font-heading)",
      "--lustre-ui-font-body: var(--ui-font-sans)",
      "--lustre-ui-font-code: var(--ui-font-mono)",
    ],
    alias("radius", "radius"),
    alias("spacing", "space"),
  ])
}

fn square_vars() -> List(String) {
  list.flatten([
    list.map(radii, fn(p) { "--ui-radius-" <> p.0 <> ": 0px" }),
    ["--ui-radius-full: 0px"],
    // lustre_ui's aliases were resolved on an ancestor: zero them here too.
    list.map(lustre_sizes, fn(p) { "--lustre-ui-radius-" <> p.0 <> ": 0px" }),
  ])
}

// JSON ------------------------------------------------------------------------

/// Encode a theme as JSON, for `decoder` to read back.
pub fn encode(theme: Theme) -> Json {
  json.object([
    #("id", json.string(theme.id)),
    #("selector", encode_selector(theme.selector)),
    #(
      "font",
      json.object([
        #("heading", json.string(theme.font.heading)),
        #("body", json.string(theme.font.body)),
        #("code", json.string(theme.font.code)),
      ]),
    ),
    #("radius", json.nullable(theme.radius, encode_sizes)),
    #("space", json.nullable(theme.space, encode_sizes)),
    #("light", encode_palette(theme.light)),
    #(
      "dark",
      json.nullable(theme.dark, fn(dark) {
        json.preprocessed_array([
          encode_selector(dark.0),
          json.nullable(dark.1, encode_palette),
        ])
      }),
    ),
    #("dim_base", encode_scale(theme.dim_base)),
    #(
      "on_solid",
      json.object(
        list.map(theme.on_solid, fn(pair) {
          #(palette.role_name(pair.0), json.string(pair.1))
        }),
      ),
    ),
  ])
}

fn encode_selector(selector: Selector) -> Json {
  case selector {
    Global -> json.object([#("kind", json.string("Global"))])
    Class(class) ->
      json.object([
        #("kind", json.string("Class")),
        #("class", json.string(class)),
      ])
    DataAttribute(name, value) ->
      json.object([
        #("kind", json.string("DataAttribute")),
        #("name", json.string(name)),
        #("value", json.string(value)),
      ])
  }
}

fn encode_sizes(sizes: SizeScale) -> Json {
  json.object([
    #("xs", json.float(sizes.xs)),
    #("sm", json.float(sizes.sm)),
    #("md", json.float(sizes.md)),
    #("lg", json.float(sizes.lg)),
    #("xl", json.float(sizes.xl)),
    #("xl-2", json.float(sizes.xl_2)),
    #("xl-3", json.float(sizes.xl_3)),
  ])
}

fn encode_palette(colours: Palette) -> Json {
  json.object(
    list.map(palette.roles, fn(role) {
      #(palette.role_name(role), encode_scale(palette.scale(colours, role)))
    }),
  )
}

fn encode_scale(scale: Scale) -> Json {
  json.array(scale, fn(pair) { json.string(pair.1) })
}

/// Decode a theme written by `encode`.
pub fn decoder(json: Dynamic) -> Result(Theme, List(decode.DecodeError)) {
  decode.run(json, json_decoder())
}

/// `decoder` as a `Decoder`, for `json.parse` and other decoders.
pub fn json_decoder() -> decode.Decoder(Theme) {
  use id <- decode.field("id", decode.string)
  use selector <- decode.field("selector", selector_decoder())
  use font <- decode.field("font", fonts_decoder())
  use radius <- decode.field("radius", decode.optional(sizes_decoder()))
  use space <- decode.field("space", decode.optional(sizes_decoder()))
  use light <- decode.field("light", palette_decoder())
  use dark <- decode.field("dark", decode.optional(dark_decoder()))
  use dim_base <- decode.field("dim_base", scale_decoder())
  use on_solid <- decode.field(
    "on_solid",
    decode.dict(decode.string, decode.string),
  )
  let on_solid =
    list.filter_map(palette.roles, fn(role) { on_solid_entry(on_solid, role) })
  decode.success(Theme(
    id:,
    selector:,
    font:,
    radius:,
    space:,
    light:,
    dark:,
    dim_base:,
    on_solid:,
  ))
}

fn on_solid_entry(
  entries: Dict(String, String),
  role: Role,
) -> Result(#(Role, String), Nil) {
  use hex <- result.map(dict.get(entries, palette.role_name(role)))
  #(role, hex)
}

fn selector_decoder() -> decode.Decoder(Selector) {
  use kind <- decode.field("kind", decode.string)
  case kind {
    "Global" -> decode.success(Global)
    "Class" -> {
      use class <- decode.field("class", decode.string)
      decode.success(Class(class))
    }
    "DataAttribute" -> {
      use name <- decode.field("name", decode.string)
      use value <- decode.field("value", decode.string)
      decode.success(DataAttribute(name, value))
    }
    _ -> decode.failure(Global, "Selector")
  }
}

fn fonts_decoder() -> decode.Decoder(Fonts) {
  use heading <- decode.field("heading", decode.string)
  use body <- decode.field("body", decode.string)
  use code <- decode.field("code", decode.string)
  decode.success(Fonts(heading:, body:, code:))
}

fn sizes_decoder() -> decode.Decoder(SizeScale) {
  use xs <- decode.field("xs", decode.float)
  use sm <- decode.field("sm", decode.float)
  use md <- decode.field("md", decode.float)
  use lg <- decode.field("lg", decode.float)
  use xl <- decode.field("xl", decode.float)
  use xl_2 <- decode.field("xl-2", decode.float)
  use xl_3 <- decode.field("xl-3", decode.float)
  decode.success(SizeScale(xs:, sm:, md:, lg:, xl:, xl_2:, xl_3:))
}

fn dark_decoder() -> decode.Decoder(#(Selector, Option(Palette))) {
  use selector <- decode.field(0, selector_decoder())
  use colours <- decode.field(1, decode.optional(palette_decoder()))
  decode.success(#(selector, colours))
}

fn palette_decoder() -> decode.Decoder(Palette) {
  use base <- decode.field("base", scale_decoder())
  use primary <- decode.field("primary", scale_decoder())
  use accent <- decode.field("accent", scale_decoder())
  use success <- decode.field("success", scale_decoder())
  use warning <- decode.field("warning", scale_decoder())
  use danger <- decode.field("danger", scale_decoder())
  decode.success(palette.Palette(
    base:,
    primary:,
    accent:,
    success:,
    warning:,
    danger:,
  ))
}

fn scale_decoder() -> decode.Decoder(Scale) {
  use hexes <- decode.then(decode.list(decode.string))
  case list.length(hexes) == list.length(palette.steps) {
    True -> decode.success(list.zip(palette.steps, hexes))
    False -> decode.failure([], "Scale of 15 colours")
  }
}

// STYLE RECORDS ---------------------------------------------------------------

/// `var(…)` references to the theme's fonts, for inline styles.
pub type FontVariables {
  FontVariables(heading: String, body: String, code: String)
}

/// `var(…)` references to a size scale (`spacing` or `radius`).
pub type SizeVariables {
  SizeVariables(
    xs: String,
    sm: String,
    md: String,
    lg: String,
    xl: String,
    xl_2: String,
    xl_3: String,
  )
}

/// `var(…)` references to one colour scale's slots.
pub type ColourScaleVariables {
  ColourScaleVariables(
    bg: String,
    bg_subtle: String,
    //
    tint: String,
    tint_subtle: String,
    tint_strong: String,
    //
    accent: String,
    accent_subtle: String,
    accent_strong: String,
    //
    solid: String,
    solid_subtle: String,
    solid_strong: String,
    solid_text: String,
    //
    text: String,
    text_subtle: String,
  )
}

/// The theme's fonts: `attribute.style("font-family", theme.font.code)`.
pub const font =
  FontVariables(
    heading: "var(--lustre-ui-font-heading)",
    body: "var(--lustre-ui-font-body)",
    code: "var(--lustre-ui-font-code)",
  )

/// The space scale, for margins, gaps and padding:
/// `attribute.style("gap", theme.spacing.md)`. `xl_2` and `xl_3` are the
/// `2xl` and `3xl` tokens.
pub const spacing =
  SizeVariables(
    xs: "var(--lustre-ui-spacing-xs)",
    sm: "var(--lustre-ui-spacing-sm)",
    md: "var(--lustre-ui-spacing-md)",
    lg: "var(--lustre-ui-spacing-lg)",
    xl: "var(--lustre-ui-spacing-xl)",
    xl_2: "var(--lustre-ui-spacing-xl-2)",
    xl_3: "var(--lustre-ui-spacing-xl-3)",
  )

/// The radius scale: `card.radius(theme.radius.md)`. Square corners
/// (`theme.corners(theme.Square)`) zero them all.
pub const radius =
  SizeVariables(
    xs: "var(--lustre-ui-radius-xs)",
    sm: "var(--lustre-ui-radius-sm)",
    md: "var(--lustre-ui-radius-md)",
    lg: "var(--lustre-ui-radius-lg)",
    xl: "var(--lustre-ui-radius-xl)",
    xl_2: "var(--lustre-ui-radius-xl-2)",
    xl_3: "var(--lustre-ui-radius-xl-3)",
  )

/// The current scale: base by default, or the one a `use_*` (or role) class
/// on an ancestor picked.
pub const colour =
  ColourScaleVariables(
    bg: "var(--lustre-ui-bg)",
    bg_subtle: "var(--lustre-ui-bg-subtle)",
    tint: "var(--lustre-ui-tint)",
    tint_subtle: "var(--lustre-ui-tint-subtle)",
    tint_strong: "var(--lustre-ui-tint-strong)",
    accent: "var(--lustre-ui-accent)",
    accent_subtle: "var(--lustre-ui-accent-subtle)",
    accent_strong: "var(--lustre-ui-accent-strong)",
    solid: "var(--lustre-ui-solid)",
    solid_subtle: "var(--lustre-ui-solid-subtle)",
    solid_strong: "var(--lustre-ui-solid-strong)",
    solid_text: "var(--lustre-ui-solid-text)",
    text: "var(--lustre-ui-text)",
    text_subtle: "var(--lustre-ui-text-subtle)",
  )

/// The base (grey) scale.
pub const base =
  ColourScaleVariables(
    bg: "var(--lustre-ui-base-bg)",
    bg_subtle: "var(--lustre-ui-base-bg-subtle)",
    tint: "var(--lustre-ui-base-tint)",
    tint_subtle: "var(--lustre-ui-base-tint-subtle)",
    tint_strong: "var(--lustre-ui-base-tint-strong)",
    accent: "var(--lustre-ui-base-accent)",
    accent_subtle: "var(--lustre-ui-base-accent-subtle)",
    accent_strong: "var(--lustre-ui-base-accent-strong)",
    solid: "var(--lustre-ui-base-solid)",
    solid_subtle: "var(--lustre-ui-base-solid-subtle)",
    solid_strong: "var(--lustre-ui-base-solid-strong)",
    solid_text: "var(--lustre-ui-base-solid-text)",
    text: "var(--lustre-ui-base-text)",
    text_subtle: "var(--lustre-ui-base-text-subtle)",
  )

/// The primary scale: Bluesky blue.
pub const primary =
  ColourScaleVariables(
    bg: "var(--lustre-ui-primary-bg)",
    bg_subtle: "var(--lustre-ui-primary-bg-subtle)",
    tint: "var(--lustre-ui-primary-tint)",
    tint_subtle: "var(--lustre-ui-primary-tint-subtle)",
    tint_strong: "var(--lustre-ui-primary-tint-strong)",
    accent: "var(--lustre-ui-primary-accent)",
    accent_subtle: "var(--lustre-ui-primary-accent-subtle)",
    accent_strong: "var(--lustre-ui-primary-accent-strong)",
    solid: "var(--lustre-ui-primary-solid)",
    solid_subtle: "var(--lustre-ui-primary-solid-subtle)",
    solid_strong: "var(--lustre-ui-primary-solid-strong)",
    solid_text: "var(--lustre-ui-primary-solid-text)",
    text: "var(--lustre-ui-primary-text)",
    text_subtle: "var(--lustre-ui-primary-text-subtle)",
  )

/// The secondary scale: ui_system's magenta accent, for the decision.
pub const secondary =
  ColourScaleVariables(
    bg: "var(--lustre-ui-secondary-bg)",
    bg_subtle: "var(--lustre-ui-secondary-bg-subtle)",
    tint: "var(--lustre-ui-secondary-tint)",
    tint_subtle: "var(--lustre-ui-secondary-tint-subtle)",
    tint_strong: "var(--lustre-ui-secondary-tint-strong)",
    accent: "var(--lustre-ui-secondary-accent)",
    accent_subtle: "var(--lustre-ui-secondary-accent-subtle)",
    accent_strong: "var(--lustre-ui-secondary-accent-strong)",
    solid: "var(--lustre-ui-secondary-solid)",
    solid_subtle: "var(--lustre-ui-secondary-solid-subtle)",
    solid_strong: "var(--lustre-ui-secondary-solid-strong)",
    solid_text: "var(--lustre-ui-secondary-solid-text)",
    text: "var(--lustre-ui-secondary-text)",
    text_subtle: "var(--lustre-ui-secondary-text-subtle)",
  )

/// The success scale.
pub const success =
  ColourScaleVariables(
    bg: "var(--lustre-ui-success-bg)",
    bg_subtle: "var(--lustre-ui-success-bg-subtle)",
    tint: "var(--lustre-ui-success-tint)",
    tint_subtle: "var(--lustre-ui-success-tint-subtle)",
    tint_strong: "var(--lustre-ui-success-tint-strong)",
    accent: "var(--lustre-ui-success-accent)",
    accent_subtle: "var(--lustre-ui-success-accent-subtle)",
    accent_strong: "var(--lustre-ui-success-accent-strong)",
    solid: "var(--lustre-ui-success-solid)",
    solid_subtle: "var(--lustre-ui-success-solid-subtle)",
    solid_strong: "var(--lustre-ui-success-solid-strong)",
    solid_text: "var(--lustre-ui-success-solid-text)",
    text: "var(--lustre-ui-success-text)",
    text_subtle: "var(--lustre-ui-success-text-subtle)",
  )

/// The warning scale.
pub const warning =
  ColourScaleVariables(
    bg: "var(--lustre-ui-warning-bg)",
    bg_subtle: "var(--lustre-ui-warning-bg-subtle)",
    tint: "var(--lustre-ui-warning-tint)",
    tint_subtle: "var(--lustre-ui-warning-tint-subtle)",
    tint_strong: "var(--lustre-ui-warning-tint-strong)",
    accent: "var(--lustre-ui-warning-accent)",
    accent_subtle: "var(--lustre-ui-warning-accent-subtle)",
    accent_strong: "var(--lustre-ui-warning-accent-strong)",
    solid: "var(--lustre-ui-warning-solid)",
    solid_subtle: "var(--lustre-ui-warning-solid-subtle)",
    solid_strong: "var(--lustre-ui-warning-solid-strong)",
    solid_text: "var(--lustre-ui-warning-solid-text)",
    text: "var(--lustre-ui-warning-text)",
    text_subtle: "var(--lustre-ui-warning-text-subtle)",
  )

/// The danger scale.
pub const danger =
  ColourScaleVariables(
    bg: "var(--lustre-ui-danger-bg)",
    bg_subtle: "var(--lustre-ui-danger-bg-subtle)",
    tint: "var(--lustre-ui-danger-tint)",
    tint_subtle: "var(--lustre-ui-danger-tint-subtle)",
    tint_strong: "var(--lustre-ui-danger-tint-strong)",
    accent: "var(--lustre-ui-danger-accent)",
    accent_subtle: "var(--lustre-ui-danger-accent-subtle)",
    accent_strong: "var(--lustre-ui-danger-accent-strong)",
    solid: "var(--lustre-ui-danger-solid)",
    solid_subtle: "var(--lustre-ui-danger-solid-subtle)",
    solid_strong: "var(--lustre-ui-danger-solid-strong)",
    solid_text: "var(--lustre-ui-danger-solid-text)",
    text: "var(--lustre-ui-danger-text)",
    text_subtle: "var(--lustre-ui-danger-text-subtle)",
  )
