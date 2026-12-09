import gleam/float
import gleam/int
import gleam/json
import gleam/list
import gleam/string
import lustre/element
import ui_system/colour
import ui_system/role
import ui_system/theme
import ui_system/theme/contrast
import ui_system/theme/palette

pub fn reverse_is_an_involution_test() {
  let scale = palette.primary()
  assert palette.reverse(palette.reverse(scale)) == scale
}

pub fn reverse_keeps_step_500_test() {
  use scale <- list.each([
    palette.base(),
    palette.primary(),
    palette.accent(),
    palette.success(),
    palette.warning(),
    palette.danger(),
  ])
  assert palette.get(palette.reverse(scale), 500) == palette.get(scale, 500)
}

pub fn every_scale_defines_every_step_test() {
  let painted = theme.palette_for(theme.default(), theme.Light)
  use role <- list.each(palette.roles)
  let scale = palette.scale(painted, role)
  assert list.map(scale, fn(pair) { pair.0 }) == palette.steps
  use #(_, hex) <- list.each(scale)
  assert contrast.parse(hex) != Error(Nil)
}

pub fn dim_page_is_slate_test() {
  let dim = theme.palette_for(theme.default(), theme.Dim)
  assert palette.get(dim.base, 0) == "#151d28"
}

pub fn contrast_maths_test() {
  let assert Ok(black) = contrast.parse("#000000")
  let assert Ok(white) = contrast.parse("#ffffff")
  assert float.loosely_equals(contrast.ratio(black, white), 21.0, 0.01)
  assert contrast.hex_mix("#ffffff", "#000000", 50) == "#808080"
}

/// Every pair of text colour on background the components use must reach
/// WCAG AA (4.5:1) in every theme. Failures are listed together.
pub fn text_contrast_meets_aa_test() {
  let t = theme.default()
  let failures =
    list.flat_map(theme.modes, fn(mode) {
      let painted = theme.palette_for(t, mode)
      let base = fn(step) { palette.get(painted.base, step) }
      let role_pairs =
        list.flat_map(palette.roles, fn(role) {
          let name = palette.role_name(role)
          let spec = theme.role_spec(role)
          let step = fn(n) { theme.step_hex(t, mode, role, n) }
          let on = theme.on_solid_hex(t, mode, role)
          [
            #(name <> " on-solid/solid", on, theme.solid_hex(t, mode, role)),
            #(
              name <> " on-solid/hover",
              on,
              theme.solid_hover_hex(t, mode, role),
            ),
            #(name <> " soft-ink/soft", step(spec.soft_ink), step(spec.soft)),
            #(
              name <> " soft-ink/soft-hover",
              step(spec.soft_ink),
              step(spec.soft_hover),
            ),
            #(name <> " ink/page", step(spec.ink), base(0)),
            #(name <> " ink/surface-2", step(spec.ink), base(25)),
          ]
        })
      let text_pairs = [
        #("ink/page", base(975), base(0)),
        #("ink-2/page", base(800), base(0)),
        #("muted/page", base(600), base(0)),
        #("muted/surface-2", base(600), base(25)),
        #("muted/surface-3", base(600), base(50)),
      ]
      list.append(role_pairs, text_pairs)
      |> list.filter_map(fn(pair) {
        let #(label, fg, bg) = pair
        let ratio = contrast.hex_ratio(fg, bg)
        case ratio <. 4.5 {
          True ->
            Ok(
              theme.mode_name(mode)
              <> " "
              <> label
              <> " "
              <> fg
              <> " on "
              <> bg
              <> " = "
              <> float.to_string(float.to_precision(ratio, 2)),
            )
          False -> Error(Nil)
        }
      })
    })
  assert failures == []
}

/// The focus ring must be visible (3:1) against the page in every theme.
pub fn focus_ring_is_visible_test() {
  let t = theme.default()
  use mode <- list.each(theme.modes)
  let painted = theme.palette_for(t, mode)
  let ratio =
    contrast.hex_ratio(
      palette.get(painted.primary, 500),
      palette.get(painted.base, 0),
    )
  assert ratio >=. 3.0
}

pub fn css_has_every_mode_test() {
  let css = theme.to_css(theme.default())
  assert string.contains(css, "[data-ui-theme=\"dim\"]")
  assert string.contains(css, "[data-ui-theme=\"dark\"]")
  assert string.contains(css, "--ui-primary-500: #006aff")
  assert string.contains(css, "[data-ui-radius=\"square\"]")
  assert int.to_string(list.length(palette.steps)) == "15"
}

// LUSTRE_UI API ---------------------------------------------------------------

pub fn css_aliases_lustre_ui_variables_test() {
  let css = theme.to_css(theme.default())
  assert string.contains(
    css,
    "--lustre-ui-primary-solid: var(--ui-primary-500)",
  )
  assert string.contains(
    css,
    "--lustre-ui-secondary-solid: var(--ui-accent-500)",
  )
  assert string.contains(css, "--lustre-ui-solid: var(--lustre-ui-base-solid)")
  assert string.contains(css, "--lustre-ui-radius-md: var(--ui-radius-md)")
  assert string.contains(css, "--lustre-ui-spacing-xl-2: var(--ui-space-2xl)")
  assert string.contains(css, "--lustre-ui-radius-md: 0px")
  assert string.contains(css, ".ui-role-accent, [data-scale=\"secondary\"] {")
  assert theme.primary.solid == "var(--lustre-ui-primary-solid)"
  assert theme.radius.md == "var(--lustre-ui-radius-md)"
}

pub fn default_dark_follows_system_and_class_test() {
  let css = theme.to_css(theme.default())
  assert string.contains(css, "[data-ui-theme=\"dark\"], .dark {")
  assert string.contains(css, "@media (prefers-color-scheme: dark)")
}

pub fn new_has_no_automatic_dark_test() {
  let css = theme.to_css(theme.new("", theme.Global))
  assert !string.contains(css, "prefers-color-scheme")
  assert !string.contains(css, ".dark")
  assert string.contains(css, "--lustre-ui-id: default")
}

pub fn scoped_theme_test() {
  let css =
    theme.new("app", theme.DataAttribute("app", "main"))
    |> theme.with_dark_palette(
      theme.Class("night"),
      colour.default_dark_palette(),
    )
    |> theme.to_css
  let root = "[data-app=\"main\"]"
  let inside = ":is(" <> root <> ", " <> root <> " *)"
  assert string.contains(
    css,
    root <> ", " <> inside <> "[data-ui-theme=\"light\"] {",
  )
  assert string.contains(
    css,
    inside <> "[data-ui-theme=\"dark\"], " <> inside <> ".night {",
  )
  assert string.contains(css, root <> ":not([data-ui-theme]) {")
  assert string.contains(css, inside <> ".ui-role-danger")
  assert !string.contains(css, ":root")
}

pub fn with_scale_restyles_the_role_test() {
  let t = theme.default() |> theme.with_primary_scale(colour.amber())
  let amber = colour.to_hex(colour.amber().solid)
  assert theme.solid_hex(t, theme.Light, palette.Primary) == amber
  // Amber takes dark text, so hover lightens instead of darkening.
  assert theme.on_solid_hex(t, theme.Light, palette.Primary) == "#4f3422"
  let css = theme.to_css(t)
  assert string.contains(css, "--ui-primary-500: " <> amber)
  assert string.contains(css, "--ui-role-on-solid: #4f3422")
  assert string.contains(css, "var(--ui-primary-500) 88%, #fff)")
}

pub fn secondary_is_the_accent_role_test() {
  let t = theme.default() |> theme.with_secondary_scale(colour.plum())
  assert theme.solid_hex(t, theme.Light, palette.Accent)
    == colour.to_hex(colour.plum().solid)
  assert theme.use_secondary() == role.accent()
  assert role.secondary() == role.accent()
}

pub fn base_scale_also_sets_dim_test() {
  let t = theme.default() |> theme.with_base_scale(colour.sand())
  let dim = theme.palette_for(t, theme.Dim)
  assert palette.get(dim.base, 1000) == colour.to_hex(colour.sand().bg)
}

pub fn dark_scale_needs_a_dark_mode_test() {
  let plain = theme.new("x", theme.Global)
  assert theme.with_dark_primary_scale(plain, colour.iris_dark()) == plain
  let t = theme.default() |> theme.with_dark_primary_scale(colour.iris_dark())
  assert theme.solid_hex(t, theme.Dark, palette.Primary)
    == colour.to_hex(colour.iris_dark().solid)
  // The other dark scales are still the light ones reversed.
  assert theme.step_hex(t, theme.Dark, palette.Danger, 0)
    == palette.get(palette.danger(), 1000)
}

pub fn size_scales_test() {
  let s = theme.perfect_fifth(1.0)
  assert s.md == 1.0
  assert s.lg == 1.5
  assert s.xl == 2.25
  assert float.loosely_equals(s.sm, 1.0 /. 1.5, 0.0001)
  let css =
    theme.default()
    |> theme.with_space(theme.golden_ratio(1.0))
    |> theme.with_radius(s)
    |> theme.to_css
  assert string.contains(css, "--ui-space-md: 1.0rem")
  assert string.contains(css, "--ui-space-lg: 1.618rem")
  assert string.contains(css, "--ui-space-2xs: 2px")
  assert string.contains(css, "--ui-radius-xl: 2.25rem")
}

pub fn fonts_test() {
  let css =
    theme.default()
    |> theme.with_heading_font("Georgia, serif")
    |> theme.with_code_font("monospace")
    |> theme.to_css
  assert string.contains(css, "--ui-font-heading: Georgia, serif")
  assert string.contains(css, "--ui-font-mono: monospace")
  assert string.contains(css, ":where(h1, h2, h3, h4, h5, h6) {")
}

pub fn to_style_test() {
  let html = element.to_string(theme.to_style(theme: theme.default()))
  assert string.starts_with(
    html,
    "<style data-lustre-ui-theme=\"lustre-ui-default\">",
  )
}

pub fn json_round_trip_test() {
  let t =
    theme.new("custom", theme.Class("app"))
    |> theme.with_primary_scale(colour.amber())
    |> theme.with_space(theme.perfect_fourth(0.75))
    |> theme.with_dark_palette(theme.Global, colour.default_dark_palette())
  let assert Ok(decoded) =
    json.parse(json.to_string(theme.encode(t)), theme.json_decoder())
  assert decoded == t
  assert theme.to_css(decoded) == theme.to_css(t)
}
