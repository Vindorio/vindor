import gleam/float
import gleam/int
import gleam/list
import gleam/result
import lustre/attribute.{type Attribute, class, style}
import lustre/element
import lustre/element/html
import playground/story.{type Story, type Values, Story}
import ui_system/colour.{type ColourScale}
import ui_system/theme
import ui_system/theme/contrast
import ui_system/theme/palette

pub fn stories() -> List(Story) {
  [
    colours(),
    roles(),
    lustre_theme(),
    typography(),
    space_and_radius(),
    motion(),
  ]
}

fn mode(values: Values) -> theme.Mode {
  story.get(values, "$mode")
  |> theme.mode_from_name
  |> result.unwrap(theme.Light)
}

fn ratio_text(ratio: Float) -> String {
  float.to_string(float.to_precision(ratio, 2)) <> ":1"
}

fn grade(ratio: Float) -> String {
  case ratio >=. 7.0, ratio >=. 4.5, ratio >=. 3.0 {
    True, _, _ -> "AAA"
    _, True, _ -> "AA"
    _, _, True -> "AA large"
    _, _, _ -> "fail"
  }
}

// COLOURS ---------------------------------------------------------------------

fn colours() -> Story {
  Story(
    id: "colours",
    title: "Colour scales",
    group: story.Foundations,
    summary: "Six roles × 15 steps. Dark and dim are the same scales reversed: step N takes step 1000 − N, so step 500 (the solid colour) is identical in every theme. Switch the theme in the header and watch the scales flip.",
    origin: "Bluesky ALF + TypeSafe accent",
    controls: [story.check("hex", "Show hex values", True)],
    render: fn(values) {
      let painted = theme.palette_for(theme.default(), mode(values))
      html.div([class("fd-scales")], {
        use role <- list.map(palette.roles)
        let name = palette.role_name(role)
        html.div([class("fd-scale")], [
          html.span([class("fd-scale-name")], [html.text(name)]),
          html.div([class("fd-swatches")], {
            use #(step, hex) <- list.map(palette.scale(painted, role))
            html.div(
              [
                class("fd-swatch"),
                style(
                  "background",
                  "var(--ui-" <> name <> "-" <> int.to_string(step) <> ")",
                ),
                style("color", case contrast.hex_ratio(hex, "#ffffff") >. 3.0 {
                  True -> "#fff"
                  False -> "#000"
                }),
                attribute.title(
                  name <> "-" <> int.to_string(step) <> " " <> hex,
                ),
              ],
              [
                html.span([], [html.text(int.to_string(step))]),
                case story.is(values, "hex") {
                  True -> html.span([class("fd-hex")], [html.text(hex)])
                  False -> element.none()
                },
              ],
            )
          }),
        ])
      })
    },
    code: fn(_) {
      "import ui_system/theme/palette

// Raw steps are CSS variables: var(--ui-primary-500)
palette.get(palette.primary(), 500)
// -> \"#006aff\"

// Dark mode is the same scale reversed
palette.reverse(palette.primary())"
    },
  )
}

// ROLES AND SEMANTIC TOKENS ---------------------------------------------------

fn roles() -> Story {
  Story(
    id: "roles",
    title: "Roles & semantic tokens",
    group: story.Foundations,
    summary: "Components never use raw steps. They use semantic tokens (page, ink, border…) and role aliases (solid, soft, ink…) set by a role class. Ratios are live WCAG contrast for the current theme.",
    origin: "ui_system",
    controls: [],
    render: fn(values) {
      let t = theme.default()
      let m = mode(values)
      let painted = theme.palette_for(t, m)
      let page = palette.get(painted.base, 0)
      html.div([class("fd-roles")], [
        html.div([class("fd-role-grid")], {
          use role <- list.map(palette.roles)
          let name = palette.role_name(role)
          let solid = theme.solid_hex(t, m, role)
          let on = theme.on_solid_hex(t, m, role)
          let spec = theme.role_spec(role)
          let ink = palette.get(palette.scale(painted, role), spec.ink)
          let r = contrast.hex_ratio(solid, on)
          let ri = contrast.hex_ratio(ink, page)
          html.div([class("fd-role ui-role-" <> name)], [
            html.div([class("fd-role-solid")], [
              html.strong([], [html.text(name)]),
              html.span([], [html.text(ratio_text(r) <> " " <> grade(r))]),
            ]),
            html.div([class("fd-role-soft")], [html.text("soft")]),
            html.div([class("fd-role-ink")], [
              html.text("ink " <> ratio_text(ri) <> " " <> grade(ri)),
            ]),
          ])
        }),
        html.table([class("fd-tokens")], [
          html.thead([], [
            html.tr([], [
              html.th([], [html.text("token")]),
              html.th([], [html.text("step")]),
              html.th([], [html.text("on page")]),
            ]),
          ]),
          html.tbody([], {
            use #(name, step) <- list.map(theme.surface_steps)
            let hex = palette.get(painted.base, step)
            let r = contrast.hex_ratio(hex, page)
            html.tr([], [
              html.td([], [
                html.span(
                  [
                    class("fd-dot"),
                    style("background", "var(--ui-" <> name <> ")"),
                  ],
                  [],
                ),
                html.code([], [html.text("--ui-" <> name)]),
              ]),
              html.td([], [html.text("base-" <> int.to_string(step))]),
              html.td([class("ui-tabular")], [
                html.text(ratio_text(r) <> " " <> grade(r)),
              ]),
            ])
          }),
        ]),
      ])
    },
    code: fn(_) {
      "import ui_system/role
import ui_system/button

// A role class re-points --ui-role-* for everything inside
html.div([role.danger()], [
  button.button([button.solid()], [html.text(\"Delete\")]),
])"
    },
  )
}

// THEMES (LUSTRE_UI API) ------------------------------------------------------

const primary_scales = [
  "default", "blue", "iris", "violet", "crimson", "jade", "teal", "orange",
  "amber",
]

const secondary_scales = ["default", "plum", "pink", "purple", "cyan", "lime"]

const base_scales = ["default", "slate", "gray", "mauve", "sage", "sand"]

const radius_scales = ["default", "perfect_fifth(0.75)", "perfect_fourth(0.5)"]

fn radix(name: String) -> Result(ColourScale, Nil) {
  case name {
    "blue" -> Ok(colour.blue())
    "iris" -> Ok(colour.iris())
    "violet" -> Ok(colour.violet())
    "crimson" -> Ok(colour.crimson())
    "jade" -> Ok(colour.jade())
    "teal" -> Ok(colour.teal())
    "orange" -> Ok(colour.orange())
    "amber" -> Ok(colour.amber())
    "plum" -> Ok(colour.plum())
    "pink" -> Ok(colour.pink())
    "purple" -> Ok(colour.purple())
    "cyan" -> Ok(colour.cyan())
    "lime" -> Ok(colour.lime())
    "slate" -> Ok(colour.slate())
    "gray" -> Ok(colour.gray())
    "mauve" -> Ok(colour.mauve())
    "sage" -> Ok(colour.sage())
    "sand" -> Ok(colour.sand())
    _ -> Error(Nil)
  }
}

fn with_scale(
  t: theme.Theme,
  name: String,
  set: fn(theme.Theme, ColourScale) -> theme.Theme,
) -> theme.Theme {
  case radix(name) {
    Ok(scale) -> set(t, scale)
    Error(Nil) -> t
  }
}

fn lustre_theme() -> Story {
  Story(
    id: "lustre-theme",
    title: "Themes",
    group: story.Foundations,
    summary: "lustre_ui's theme API on top of ui_system's tokens: swap in any Radix scale and every component follows, because each one is spread over our 15 steps. theme.primary.solid and friends read the --lustre-ui-* aliases. This preview is a scoped theme; the swatches are the primary scale's 14 lustre_ui slots.",
    origin: "lustre_ui + ui_system",
    controls: [
      story.select("primary", "Primary scale", primary_scales),
      story.select("secondary", "Secondary scale", secondary_scales),
      story.select("base", "Base scale", base_scales),
      story.select("radius", "Radius scale", radius_scales),
    ],
    render: fn(values) {
      let t =
        theme.new("story", theme.Class("fd-theme-demo"))
        |> with_scale(story.get(values, "primary"), theme.with_primary_scale)
        |> with_scale(
          story.get(values, "secondary"),
          theme.with_secondary_scale,
        )
        |> with_scale(story.get(values, "base"), theme.with_base_scale)
      let t = case story.get(values, "radius") {
        "perfect_fifth(0.75)" -> theme.with_radius(t, theme.perfect_fifth(0.75))
        "perfect_fourth(0.5)" -> theme.with_radius(t, theme.perfect_fourth(0.5))
        _ -> t
      }
      use <- theme.inject(t)
      let slot = fn(name, value) {
        html.div(
          [
            class("fd-swatch"),
            style("background", value),
            attribute.title(name),
          ],
          [],
        )
      }
      let p = theme.primary
      let role_card = fn(name: String, use_role: Attribute(_)) {
        html.div(
          [
            class("fd-role"),
            use_role,
            style("border-radius", theme.radius.md),
          ],
          [
            html.div([class("fd-role-solid")], [
              html.strong([], [html.text(name)]),
            ]),
            html.div([class("fd-role-soft")], [html.text("soft")]),
            html.div([class("fd-role-ink")], [html.text("ink")]),
          ],
        )
      }
      html.div([class("fd-theme-demo fd-roles"), theme.mode(mode(values))], [
        html.div(
          [
            class("fd-swatches"),
            style("grid-template-columns", "repeat(14, minmax(0, 1fr))"),
          ],
          [
            slot("bg", p.bg),
            slot("bg_subtle", p.bg_subtle),
            slot("tint_subtle", p.tint_subtle),
            slot("tint", p.tint),
            slot("tint_strong", p.tint_strong),
            slot("accent_subtle", p.accent_subtle),
            slot("accent", p.accent),
            slot("accent_strong", p.accent_strong),
            slot("solid_subtle", p.solid_subtle),
            slot("solid", p.solid),
            slot("solid_strong", p.solid_strong),
            slot("solid_text", p.solid_text),
            slot("text_subtle", p.text_subtle),
            slot("text", p.text),
          ],
        ),
        html.div([class("fd-role-grid")], [
          role_card("primary", theme.use_primary()),
          role_card("secondary", theme.use_secondary()),
          role_card("base", theme.use_base()),
        ]),
      ])
    },
    code: fn(values) {
      let scale = fn(key, builder) {
        case radix(story.get(values, key)) {
          Ok(_) ->
            "\n|> theme."
            <> builder
            <> "(colour."
            <> story.get(values, key)
            <> "())"
          Error(Nil) -> ""
        }
      }
      let radius = case story.get(values, "radius") {
        "default" -> ""
        size -> "\n|> theme.with_radius(theme." <> size <> ")"
      }
      "import ui_system/colour
import ui_system/theme

// The preview is scoped: theme.new(\"story\", theme.Class(\"fd-theme-demo\"))
theme.default()" <> scale("base", "with_base_scale") <> scale(
        "primary",
        "with_primary_scale",
      ) <> scale("secondary", "with_secondary_scale") <> radius <> "\n|> theme.inject(fn() { view(model) })"
    },
  )
}

// TYPOGRAPHY ------------------------------------------------------------------

fn typography() -> Story {
  Story(
    id: "typography",
    title: "Typography",
    group: story.Foundations,
    summary: "Inter for the interface and JetBrains Mono for code. Sizes step by about ×1.25 around a 15px body; three line heights. Eyebrows are TypeSafe's uppercase 11px labels.",
    origin: "Bluesky + TypeSafe",
    controls: [
      story.text("sample", "Sample text", "Typed answers you can trust"),
    ],
    render: fn(values) {
      let sample = story.get(values, "sample")
      html.div([class("fd-type")], [
        html.p([class("ui-eyebrow")], [
          html.text("Eyebrow · 11px / 700 / 0.08em"),
        ]),
        ..list.append(
          list.reverse(theme.font_sizes)
            |> list.map(fn(pair) {
              html.div([class("fd-type-row")], [
                html.code([class("fd-type-name")], [html.text(pair.0)]),
                html.span(
                  [style("font-size", "var(--ui-text-" <> pair.0 <> ")")],
                  [
                    html.text(sample),
                  ],
                ),
              ])
            }),
          [
            html.div([class("fd-type-row")], [
              html.code([class("fd-type-name")], [html.text("mono")]),
              html.code([style("font-size", "var(--ui-text-sm)")], [
                html.text("fn answer(q: Question) -> Probability"),
              ]),
            ]),
          ],
        )
      ])
    },
    code: fn(_) {
      "import ui_system/theme/token

html.span([attribute.style(\"font-size\", token.text_lg)], [...])"
    },
  )
}

// SPACE AND RADIUS ------------------------------------------------------------

fn space_and_radius() -> Story {
  Story(
    id: "space-radius",
    title: "Space & radius",
    group: story.Foundations,
    summary: "Ten spacing steps from 2px to 40px and eight radii. In square mode (header switch) every radius is zero: the TypeSafe look.",
    origin: "Bluesky ALF",
    controls: [],
    render: fn(_) {
      html.div([class("fd-space")], [
        html.div([], {
          use #(name, px) <- list.map(theme.space)
          html.div([class("fd-space-row")], [
            html.code([class("fd-type-name")], [html.text(name)]),
            html.span(
              [
                class("fd-space-bar"),
                style("width", "var(--ui-space-" <> name <> ")"),
              ],
              [],
            ),
            html.span([class("ui-muted")], [
              html.text(int.to_string(px) <> "px"),
            ]),
          ])
        }),
        html.div([class("fd-radii")], {
          use #(name, _) <- list.map(list.append(theme.radii, [#("full", 999)]))
          html.div(
            [
              class("fd-radius"),
              style("border-radius", "var(--ui-radius-" <> name <> ")"),
            ],
            [html.code([], [html.text(name)])],
          )
        }),
      ])
    },
    code: fn(_) {
      "import ui_system/theme

// Square corners everywhere below this element
html.div([theme.corners(theme.Square)], [...])"
    },
  )
}

// MOTION ----------------------------------------------------------------------

fn motion() -> Story {
  Story(
    id: "motion-tokens",
    title: "Motion & elevation",
    group: story.Foundations,
    summary: "State changes take 100ms on a sharp ease-out; overlays take 300ms. Reduced-motion users get 1ms. Elevation is for overlays only: everything else uses 1px borders.",
    origin: "Bluesky ALF + TypeSafe",
    controls: [
      story.select("duration", "Duration", ["fast", "fade", "overlay", "slow"]),
    ],
    render: fn(values) {
      let duration = story.get(values, "duration")
      html.div([class("fd-motion")], [
        html.div(
          [
            class("fd-motion-track"),
            style("--d", "var(--ui-dur-" <> duration <> ")"),
          ],
          [html.span([class("fd-motion-dot")], [])],
        ),
        html.p([class("ui-muted")], [html.text("Hover the track to play.")]),
        html.div([class("fd-shadows")], {
          use name <- list.map(["xs", "sm", "md", "lg", "hard"])
          html.div(
            [
              class("fd-shadow"),
              style("box-shadow", "var(--ui-shadow-" <> name <> ")"),
            ],
            [html.code([], [html.text(name)])],
          )
        }),
      ])
    },
    code: fn(values) {
      "transition: transform var(--ui-dur-"
      <> story.get(values, "duration")
      <> ") var(--ui-ease);"
    },
  )
}
