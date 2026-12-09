import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import lustre/attribute.{attribute, class, style}
import lustre/element
import lustre/element/html
import lustre/element/keyed
import lustre/element/svg
import lustre/event
import playground/stories/actions
import playground/story.{type Story, type Values, Story}
import ui_system/button
import ui_system/dialog
import ui_system/prompt
import ui_system/reveal
import ui_system/spinner
import ui_system/ticker
import ui_system/toast.{Toast}
import ui_system/tween.{type Function}

pub fn stories() -> List(Story) {
  [
    tween_story(),
    ticker_story(),
    reveal_story(),
    spinner_story(),
    progress_story(),
    toast_story(),
    dialog_story(),
    prompt_story(),
  ]
}

// EASING CONTROLS -------------------------------------------------------------

const families = [
  "linear", "sine", "quadratic", "cubic", "quartic", "quintic", "exponential",
  "circular", "elastic", "back", "bounce",
]

fn easing_controls(family: String, kind: String) {
  [
    story.select_default("family", "Easing", families, family),
    story.select_default("kind", "Ease", ["in", "out", "in-out"], kind),
  ]
}

fn easing(values: Values) -> Function {
  case story.get(values, "family") {
    "linear" -> Ok(tween.Linear)
    family -> tween.from_string(family <> "-" <> story.get(values, "kind"))
  }
  |> result.unwrap(tween.Cubic(tween.Out))
}

/// `tween.Cubic(tween.Out)` for code snippets.
fn easing_code(function: Function) -> String {
  case function {
    tween.Linear -> "tween.Linear"
    _ -> {
      let name = tween.to_string(function)
      let #(family, kind) = case string.split_once(name, "-") {
        Ok(pair) -> pair
        Error(_) -> #(name, "")
      }
      let kind = case kind {
        "in" -> "In"
        "out" -> "Out"
        _ -> "InOut"
      }
      "tween." <> string.capitalise(family) <> "(tween." <> kind <> ")"
    }
  }
}

// TWEEN -----------------------------------------------------------------------

fn tween_story() -> Story {
  Story(
    id: "tween",
    title: "Tween",
    group: story.Motion,
    summary: "Penner's easing curves as pure Gleam, with lustre_ui's API: tween(at, from, to, using) eases between two numbers as progress goes 0–1. The dot rides the curve (time across, value up) and the ball below moves with the same easing, through tween.to_css, which samples the curve into a CSS linear() function so even bounce and elastic work as transition timing.",
    origin: "lustre_ui",
    controls: list.append(easing_controls("cubic", "out"), [
      story.range("duration", "Duration (ms)", 300, 4000, 1600),
    ]),
    render: fn(values) {
      let function = easing(values)
      let duration = int.to_string(story.int(values, "duration")) <> "ms"
      let timing = tween.to_css(function)
      html.div(
        [
          style("display", "grid"),
          style("gap", "var(--ui-space-lg)"),
          style("width", "280px"),
          style("--_duration", duration),
          style("--_timing", timing),
        ],
        [
          html.style([], tween_keyframes),
          html.div(
            [
              style("position", "relative"),
              style("aspect-ratio", "1"),
              style("border", "1px solid var(--ui-border)"),
              style("border-radius", "var(--ui-radius-md)"),
              style("background", "var(--ui-surface)"),
            ],
            [
              plot(function),
              // x runs linearly with time, y follows the easing.
              html.div(
                [
                  style("position", "absolute"),
                  style("inset", "0"),
                  style(
                    "animation",
                    "pg-tween-x var(--_duration) linear infinite",
                  ),
                ],
                [
                  html.div(
                    [
                      style("position", "absolute"),
                      style("left", "10%"),
                      style("width", "12px"),
                      style("height", "12px"),
                      style("margin", "-6px 0 0 -6px"),
                      style("border-radius", "50%"),
                      style("background", "var(--ui-accent)"),
                      style(
                        "animation",
                        "pg-tween-y var(--_duration) var(--_timing) infinite",
                      ),
                    ],
                    [],
                  ),
                ],
              ),
            ],
          ),
          html.div(
            [
              style("position", "relative"),
              style("height", "20px"),
              style("border-radius", "var(--ui-radius-full)"),
              style("background", "var(--ui-surface-3)"),
            ],
            [
              html.div(
                [
                  style("position", "absolute"),
                  style("top", "2px"),
                  style("width", "16px"),
                  style("height", "16px"),
                  style("border-radius", "50%"),
                  style("background", "var(--ui-role-solid)"),
                  style(
                    "animation",
                    "pg-tween-track var(--_duration) var(--_timing) infinite",
                  ),
                ],
                [],
              ),
            ],
          ),
          html.code(
            [style("font-size", "var(--ui-text-xs)"), class("ui-muted")],
            [html.text(tween.to_string(function))],
          ),
        ],
      )
    },
    code: fn(values) {
      let f = easing_code(easing(values))
      "let value = tween.tween(t, 0.0, 1.0, "
      <> f
      <> ")\n\n// as a CSS transition\nattribute.style(\"transition-timing-function\", tween.to_css("
      <> f
      <> "))"
    },
  )
}

const tween_keyframes =
  "
@keyframes pg-tween-x { from { transform: translateX(0); } to { transform: translateX(80%); } }
@keyframes pg-tween-y { from { top: 75%; } to { top: 25%; } }
@keyframes pg-tween-track { from { left: 2px; } to { left: calc(100% - 18px); } }
"

/// The curve in a 200 × 200 box: t across 20–180, value 0 at y 150 and 1 at
/// y 50, leaving room for Back and Elastic to overshoot.
fn plot(function: Function) -> element.Element(msg) {
  let points =
    int.range(from: 0, to: 121, with: [], run: fn(acc, i) {
      let t = int.to_float(i) /. 120.0
      let x = 20.0 +. t *. 160.0
      let y = 150.0 -. tween.ease(function, t) *. 100.0
      [float_text(x) <> "," <> float_text(y), ..acc]
    })
    |> list.reverse
  svg.svg(
    [
      attribute("viewBox", "0 0 200 200"),
      style("position", "absolute"),
      style("inset", "0"),
      style("width", "100%"),
      style("height", "100%"),
      attribute("aria-hidden", "true"),
    ],
    [
      guide(150.0),
      guide(50.0),
      svg.polyline([
        attribute("points", string.join(points, " ")),
        attribute("fill", "none"),
        attribute("stroke", "var(--ui-ink)"),
        attribute("stroke-width", "2"),
        attribute("stroke-linejoin", "round"),
        attribute("stroke-linecap", "round"),
      ]),
    ],
  )
}

fn guide(y: Float) -> element.Element(msg) {
  svg.line([
    attribute("x1", "20"),
    attribute("x2", "180"),
    attribute("y1", float_text(y)),
    attribute("y2", float_text(y)),
    attribute("stroke", "var(--ui-border-strong)"),
    attribute("stroke-dasharray", "3 4"),
  ])
}

fn float_text(value: Float) -> String {
  float.to_string(float.to_precision(value, 2))
}

// TICKER ----------------------------------------------------------------------

fn ticker_story() -> Story {
  Story(
    id: "ticker",
    title: "Ticker",
    group: story.Motion,
    summary: "A number that counts from its old value to its new one with an easing, one step per animation frame, in tabular figures so the width holds still. Drag the value or use the buttons. Reduced motion jumps straight there; screen readers only hear the final number.",
    origin: "lustre_ui",
    controls: [
      story.range("value", "Value", 0, 10_000, 1234),
      story.range("duration", "Duration (ms)", 0, 3000, 800),
      ..easing_controls("cubic", "out")
    ],
    render: fn(values) {
      let value = story.int(values, "value")
      let set = fn(n) {
        story.Set("value", int.to_string(int.clamp(n, 0, 10_000)))
      }
      html.div(
        [
          style("display", "grid"),
          style("justify-items", "center"),
          style("gap", "var(--ui-space-lg)"),
        ],
        [
          html.div(
            [
              style("font-size", "var(--ui-text-5xl)"),
              style("font-weight", "var(--ui-weight-semibold)"),
              style("line-height", "1"),
            ],
            [
              ticker.ticker([
                ticker.value(value),
                ticker.duration(story.int(values, "duration")),
                ticker.easing_function(easing(values)),
              ]),
            ],
          ),
          html.div([class("pg-row")], [
            nudge("−100", set(value - 100)),
            nudge("+1", set(value + 1)),
            nudge("+100", set(value + 100)),
            nudge("+5000", set(value + 5000)),
          ]),
        ],
      )
    },
    code: fn(values) {
      "ticker.ticker([\n  ticker.value("
      <> int.to_string(story.int(values, "value"))
      <> "),\n  ticker.duration("
      <> int.to_string(story.int(values, "duration"))
      <> "),\n  ticker.easing_function("
      <> easing_code(easing(values))
      <> "),\n])"
    },
  )
}

fn nudge(label: String, event: story.Event) -> element.Element(story.Event) {
  button.button(
    [
      button.soft(),
      button.small(),
      actions.role_attr("base"),
      event.on_click(event),
    ],
    [html.text(label)],
  )
}

// REVEAL ----------------------------------------------------------------------

fn reveal_story() -> Story {
  Story(
    id: "reveal",
    title: "Reveal",
    group: story.Motion,
    summary: "Text that fades and rises into place piece by piece when it scrolls into view (IntersectionObserver). Each piece starts `stagger` ms after the last. Without once() it hides when it leaves the viewport and plays again on return. Reduced motion shows the text at once.",
    origin: "lustre_ui",
    controls: [
      story.text("text", "Text", "Skeets are just posts with a funny name"),
      story.select("by", "Split by", ["word", "character"]),
      story.range("duration", "Duration (ms)", 100, 2000, 500),
      story.range("stagger", "Stagger (ms)", 0, 300, 60),
      story.check("once", "Once", False),
      ..easing_controls("cubic", "out")
    ],
    render: fn(values) {
      let replay = story.int(values, "replay")
      let by = case story.get(values, "by") {
        "character" -> reveal.by_character()
        _ -> reveal.by_word()
      }
      html.div(
        [
          style("display", "grid"),
          style("justify-items", "center"),
          style("gap", "var(--ui-space-xl)"),
          style("max-width", "520px"),
          style("text-align", "center"),
        ],
        [
          // A new key makes a fresh element, which plays from the start.
          keyed.div(
            [
              style("font-size", "var(--ui-text-4xl)"),
              style("font-weight", "var(--ui-weight-semibold)"),
              style("line-height", "var(--ui-leading-tight)"),
            ],
            [
              #(
                int.to_string(replay),
                reveal.reveal([
                  reveal.value(story.get(values, "text")),
                  by,
                  reveal.duration(story.int(values, "duration")),
                  reveal.stagger(story.int(values, "stagger")),
                  reveal.easing_function(easing(values)),
                  case story.is(values, "once") {
                    True -> reveal.once()
                    False -> attribute.none()
                  },
                ]),
              ),
            ],
          ),
          button.button(
            [
              button.soft(),
              button.small(),
              actions.role_attr("base"),
              event.on_click(story.Set("replay", int.to_string(replay + 1))),
            ],
            [html.text("Replay")],
          ),
        ],
      )
    },
    code: fn(values) {
      let items =
        list.flatten([
          ["reveal.value(" <> story.quote(story.get(values, "text")) <> ")"],
          story.when(
            story.get(values, "by") == "character",
            "reveal.by_character()",
          ),
          [
            "reveal.duration("
            <> int.to_string(story.int(values, "duration"))
            <> ")",
          ],
          [
            "reveal.stagger("
            <> int.to_string(story.int(values, "stagger"))
            <> ")",
          ],
          ["reveal.easing_function(" <> easing_code(easing(values)) <> ")"],
          story.when(story.is(values, "once"), "reveal.once()"),
        ])
      "reveal.reveal([\n  " <> string.join(items, ",\n  ") <> ",\n])"
    },
  )
}

// SPINNER ---------------------------------------------------------------------

fn spinner_story() -> Story {
  Story(
    id: "spinner",
    title: "Spinner",
    group: story.Feedback,
    summary: "Bluesky's loader: an open ring that turns once every 500ms, linear. It takes the role's solid colour (or the text colour with inherit()) and is a role=\"status\" that reads \"Loading\" unless labelled. Under reduced motion it keeps turning, slowly.",
    origin: "Bluesky",
    controls: [
      story.select_default(
        "size",
        "Size",
        ["tiny", "small", "medium", "large", "xlarge"],
        "medium",
      ),
      story.select("role", "Role", actions.roles),
      story.check("inherit", "Inherit colour", False),
      story.text("label", "Label", "Loading"),
    ],
    render: fn(values) {
      html.div([class("pg-row"), style("gap", "var(--ui-space-md)")], [
        spinner.spinner(spinner_attrs(values)),
        html.span([class("ui-muted")], [html.text(story.get(values, "label"))]),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          story.call("spinner", story.get(values, "size"), "medium"),
          actions.role_code(story.get(values, "role")),
          story.when(story.is(values, "inherit"), "spinner.inherit()"),
          case story.get(values, "label") {
            "Loading" | "" -> []
            label -> ["spinner.label(" <> story.quote(label) <> ")"]
          },
        ])
      "spinner.spinner(" <> story.attrs(items) <> ")"
    },
  )
}

fn spinner_attrs(values: Values) {
  [
    case story.get(values, "size") {
      "tiny" -> spinner.tiny()
      "small" -> spinner.small()
      "large" -> spinner.large()
      "xlarge" -> spinner.xlarge()
      _ -> attribute.none()
    },
    actions.role_attr(story.get(values, "role")),
    case story.is(values, "inherit") {
      True -> spinner.inherit()
      False -> attribute.none()
    },
    case story.get(values, "label") {
      "Loading" | "" -> attribute.none()
      label -> spinner.label(label)
    },
  ]
}

// PROGRESS --------------------------------------------------------------------

fn progress_story() -> Story {
  Story(
    id: "progress",
    title: "Progress bar",
    group: story.Feedback,
    summary: "A thin role=\"progressbar\" track in the role's tint with a solid fill that eases to its value. Indeterminate sweeps a shimmer across instead (a static tint under reduced motion). Give it an aria-label.",
    origin: "Bluesky + TypeSafe",
    controls: [
      story.range("value", "Value (%)", 0, 100, 40),
      story.check("indeterminate", "Indeterminate", False),
      story.select_default(
        "thickness",
        "Thickness",
        ["thin", "default", "thick"],
        "default",
      ),
      story.select("role", "Role", actions.roles),
    ],
    render: fn(values) {
      let attrs = [
        attribute.aria_label("Uploading"),
        case story.get(values, "thickness") {
          "thin" -> spinner.thin()
          "thick" -> spinner.thick()
          _ -> attribute.none()
        },
        actions.role_attr(story.get(values, "role")),
      ]
      html.div([style("width", "min(360px, 100%)")], [
        case story.is(values, "indeterminate") {
          True -> spinner.indeterminate(attrs)
          False ->
            spinner.progress(
              attrs,
              int.to_float(story.int(values, "value")) /. 100.0,
            )
        },
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          ["attribute.aria_label(\"Uploading\")"],
          case story.get(values, "thickness") {
            "default" -> []
            other -> ["spinner." <> other <> "()"]
          },
          actions.role_code(story.get(values, "role")),
        ])
      case story.is(values, "indeterminate") {
        True -> "spinner.indeterminate(" <> story.attrs(items) <> ")"
        False ->
          "spinner.progress("
          <> story.attrs(items)
          <> ", "
          <> float.to_string(int.to_float(story.int(values, "value")) /. 100.0)
          <> ")"
      }
    },
  )
}

// TOAST -----------------------------------------------------------------------

const variants = ["default", "success", "warning", "danger"]

fn toast_story() -> Story {
  Story(
    id: "toast",
    title: "Toast",
    group: story.Feedback,
    summary: "Bluesky's toasts: a lustre-ui-toaster region fixed to the bottom-left corner (role=\"status\", polite), newest at the bottom. Each closes after its duration and waits while hovered or focused. Apps push them with the toast.push effect; this preview feeds them through the toasts property instead, since stories can't run effects.",
    origin: "Bluesky",
    controls: [
      story.text("title", "Title", "Post saved"),
      story.text("description", "Description", ""),
      story.range("duration", "Duration (ms)", 0, 10_000, 3000),
    ],
    render: fn(values) {
      // "toast" holds "<count>:<variant>" for the last button pressed.
      let #(count, last) = case
        string.split_once(story.get(values, "toast"), ":")
      {
        Ok(#(n, variant)) -> #(int.parse(n) |> result.unwrap(0), variant)
        Error(_) -> #(0, "")
      }
      let shown = case count {
        0 -> []
        _ -> [
          Toast(
            id: "story-" <> int.to_string(count),
            title: story.get(values, "title"),
            description: story.get(values, "description"),
            variant: variant(last),
            duration: story.int(values, "duration"),
          ),
        ]
      }
      html.div([class("pg-row")], [
        toast.toaster([toast.toasts(shown)]),
        ..list.map(variants, fn(name) {
          button.button(
            [
              button.soft(),
              actions.role_attr(case name {
                "default" -> "base"
                other -> other
              }),
              event.on_click(story.Set(
                "toast",
                int.to_string(count + 1) <> ":" <> name,
              )),
            ],
            [html.text(string.capitalise(name))],
          )
        })
      ])
    },
    code: fn(values) {
      let fields =
        list.flatten([
          case story.get(values, "description") {
            "" -> []
            d -> ["description: " <> story.quote(d)]
          },
          ["variant: toast.Success"],
          case story.int(values, "duration") {
            3000 -> []
            ms -> ["duration: " <> int.to_string(ms)]
          },
        ])
      "// once, in your view\ntoast.toaster([])\n\n// from update\ntoast.push(Toast(\n  ..toast.new("
      <> story.quote(story.get(values, "title"))
      <> "),\n  "
      <> string.join(fields, ",\n  ")
      <> ",\n))"
    },
  )
}

fn variant(name: String) -> toast.Variant {
  case name {
    "success" -> toast.Success
    "warning" -> toast.Warning
    "danger" -> toast.Danger
    _ -> toast.Default
  }
}

// DIALOG ----------------------------------------------------------------------

fn dialog_story() -> Story {
  Story(
    id: "dialog",
    title: "Dialog",
    group: story.Overlays,
    summary: "A native modal <dialog> driven by an open attribute: top layer, inert page, focus moved in and returned to the button that opened it. Escape, a backdrop click and the close buttons send on_close; it closes when open goes false (watch the Open control). 600px card 10vh from the top; a bottom sheet under 640px.",
    origin: "Bluesky",
    controls: [
      story.check("open", "Open", False),
      story.text("title", "Title", "Edit moderation list"),
      story.text(
        "description",
        "Description",
        "Lists you make are public. Anyone can see who is on them.",
      ),
      story.check("close_button", "Close button", True),
      story.check("footer", "Footer", True),
    ],
    render: fn(values) {
      let close = story.Set("open", "false")
      html.div([], [
        button.button([event.on_click(story.Set("open", "true"))], [
          html.text("Open dialog"),
        ]),
        dialog.dialog(
          [dialog.open(story.is(values, "open")), dialog.on_close(close)],
          [
            dialog.header([], [
              dialog.title([], [html.text(story.get(values, "title"))]),
              case story.is(values, "close_button") {
                True -> dialog.close_button([])
                False -> element.none()
              },
            ]),
            case story.get(values, "description") {
              "" -> element.none()
              text -> dialog.description([], [html.text(text)])
            },
            dialog.body([], [
              html.p([style("margin", "0")], [
                html.text(
                  "Press Tab: focus stays inside. Press Escape or click outside to ask to close.",
                ),
              ]),
            ]),
            case story.is(values, "footer") {
              True ->
                dialog.footer([], [
                  button.button(
                    [button.soft(), actions.role_attr("base"), dialog.closes()],
                    [html.text("Cancel")],
                  ),
                  button.button([event.on_click(close)], [html.text("Save")]),
                ])
              False -> element.none()
            },
          ],
        ),
      ])
    },
    code: fn(values) {
      let title = story.quote(story.get(values, "title"))
      let description = case story.get(values, "description") {
        "" -> ""
        d ->
          "  dialog.description([], [html.text(" <> story.quote(d) <> ")]),\n"
      }
      let close = case story.is(values, "close_button") {
        True -> "\n    dialog.close_button([]),\n  "
        False -> ""
      }
      let footer = case story.is(values, "footer") {
        True ->
          "  dialog.footer([], [\n    button.button([button.soft(), role.base(), dialog.closes()], [html.text(\"Cancel\")]),\n    button.button([event.on_click(UserSavedList)], [html.text(\"Save\")]),\n  ]),\n"
        False -> ""
      }
      "dialog.dialog([dialog.open(model.editing), dialog.on_close(UserClosedDialog)], [\n  dialog.header([], [dialog.title([], [html.text("
      <> title
      <> ")]),"
      <> close
      <> "]),\n"
      <> description
      <> "  dialog.body([], [...]),\n"
      <> footer
      <> "])"
    },
  )
}

// PROMPT ----------------------------------------------------------------------

fn prompt_story() -> Story {
  Story(
    id: "prompt",
    title: "Prompt",
    group: story.Overlays,
    summary: "Bluesky's confirm dialog, built on dialog: a narrow 320px card with a 36px radius, a 24px title, and full-width buttons with the decision on top and cancel below. Cancel dismisses by itself; confirm does what its on_click says.",
    origin: "Bluesky",
    controls: [
      story.check("open", "Open", False),
      story.text("title", "Title", "Delete this post?"),
      story.text(
        "description",
        "Description",
        "If you remove this post, you won't be able to recover it.",
      ),
      story.text("confirm", "Confirm label", "Delete"),
      story.check("danger", "Destructive", True),
    ],
    render: fn(values) {
      let danger = story.is(values, "danger")
      html.div([], [
        button.button(
          [
            button.outline(),
            case danger {
              True -> actions.role_attr("danger")
              False -> attribute.none()
            },
            event.on_click(story.Set("open", "true")),
          ],
          [html.text(story.get(values, "confirm") <> "…")],
        ),
        prompt.prompt(
          [
            dialog.open(story.is(values, "open")),
            dialog.on_close(story.Set("open", "false")),
          ],
          [
            prompt.title([], [html.text(story.get(values, "title"))]),
            prompt.description([], [html.text(story.get(values, "description"))]),
            prompt.actions([], [
              prompt.confirm(
                [
                  case danger {
                    True -> prompt.danger()
                    False -> attribute.none()
                  },
                  event.on_click(story.Set("open", "false")),
                ],
                [html.text(story.get(values, "confirm"))],
              ),
              prompt.cancel([], [html.text("Cancel")]),
            ]),
          ],
        ),
      ])
    },
    code: fn(values) {
      let confirm_attrs = case story.is(values, "danger") {
        True -> "[prompt.danger(), event.on_click(UserConfirmed)]"
        False -> "[event.on_click(UserConfirmed)]"
      }
      "prompt.prompt([dialog.open(model.confirming), dialog.on_close(UserCancelled)], [\n  prompt.title([], [html.text("
      <> story.quote(story.get(values, "title"))
      <> ")]),\n  prompt.description([], [html.text("
      <> story.quote(story.get(values, "description"))
      <> ")]),\n  prompt.actions([], [\n    prompt.confirm("
      <> confirm_attrs
      <> ", [html.text("
      <> story.quote(story.get(values, "confirm"))
      <> ")]),\n    prompt.cancel([], [html.text(\"Cancel\")]),\n  ]),\n])"
    },
  )
}
