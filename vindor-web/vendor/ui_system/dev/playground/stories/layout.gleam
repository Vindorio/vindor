import gleam/int
import gleam/list
import gleam/string
import lustre/attribute.{type Attribute, class, style, styles}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import playground/stories/actions
import playground/story.{type Story, type Values, Story}
import ui_system/button
import ui_system/card
import ui_system/divider
import ui_system/layout/aside
import ui_system/layout/box
import ui_system/layout/centre
import ui_system/layout/cluster
import ui_system/layout/group
import ui_system/layout/sequence
import ui_system/layout/stack
import ui_system/prose

pub fn stories() -> List(Story) {
  [
    stack_story(),
    cluster_story(),
    sequence_story(),
    aside_story(),
    centre_story(),
    box_story(),
    group_story(),
    divider_story(),
    prose_story(),
    card_story(),
  ]
}

// DEMO PIECES -----------------------------------------------------------------

/// A small outlined block standing in for real content.
fn block(label: String) -> Element(a) {
  block_with(label, [])
}

fn block_with(label: String, extra: List(#(String, String))) -> Element(a) {
  html.div(
    [
      styles([
        #("padding", "8px 12px"),
        #(
          "border",
          "1px solid color-mix(in srgb, var(--ui-role-border) 45%, transparent)",
        ),
        #("border-radius", "var(--ui-radius-xs)"),
        #("background", "var(--ui-role-tint)"),
        #("color", "var(--ui-role-ink)"),
        #("font-family", "var(--ui-font-mono)"),
        #("font-size", "var(--ui-text-sm)"),
        #("line-height", "1.3"),
        ..extra
      ]),
    ],
    [html.text(label)],
  )
}

/// A dashed outline marking a layout's container, `width` pixels wide (or
/// the full preview when 0).
fn frame(width: Int, children: List(Element(a))) -> Element(a) {
  html.div(
    [
      styles([
        #("width", case width {
          0 -> "100%"
          _ -> int.to_string(width) <> "px"
        }),
        #("max-width", "100%"),
        #("padding", "8px"),
        #("border", "1px dashed var(--ui-border-strong)"),
        #("border-radius", "var(--ui-radius-sm)"),
      ]),
    ],
    children,
  )
}

fn preview(children: List(Element(a))) -> Element(a) {
  html.div([style("width", "100%")], children)
}

const labels = [
  "One", "Two is wider", "Three", "Four, wider still", "Five", "Six", "Seven",
  "Eight", "Nine", "Ten",
]

fn blocks(count: Int) -> List(Element(a)) {
  list.take(labels, count) |> list.map(block)
}

/// Blocks of uneven height, so cross-axis alignment shows.
fn uneven_blocks(count: Int) -> List(Element(a)) {
  list.take(labels, count)
  |> list.index_map(fn(label, i) {
    case i % 3 {
      1 -> block_with(label, [#("padding-block", "20px")])
      2 -> block_with(label, [#("padding-block", "12px")])
      _ -> block(label)
    }
  })
}

fn placeholders(count: Int) -> String {
  int.range(from: count, to: 0, with: [], run: fn(acc, i) {
    ["  item_" <> int.to_string(i) <> ",", ..acc]
  })
  |> string.join("\n")
}

fn call_code(function: String, items: List(String), count: Int) -> String {
  function
  <> "("
  <> story.attrs(items)
  <> ", [\n"
  <> placeholders(count)
  <> "\n])"
}

// GAPS (shared by the layout primitives) ---------------------------------------

const gaps = ["packed", "tight", "default", "relaxed", "loose", "custom"]

fn gap_controls() {
  [
    story.select_default("gap", "Gap", gaps, "default"),
    story.text("space", "Custom gap", "2.5rem"),
  ]
}

type Gaps(a) {
  Gaps(
    packed: fn() -> Attribute(a),
    tight: fn() -> Attribute(a),
    relaxed: fn() -> Attribute(a),
    loose: fn() -> Attribute(a),
    space: fn(String) -> Attribute(a),
  )
}

fn gap_attr(values: Values, gaps: Gaps(a)) -> Attribute(a) {
  case story.get(values, "gap") {
    "packed" -> gaps.packed()
    "tight" -> gaps.tight()
    "relaxed" -> gaps.relaxed()
    "loose" -> gaps.loose()
    "custom" -> gaps.space(story.get(values, "space"))
    _ -> attribute.none()
  }
}

fn gap_code(module: String, values: Values) -> List(String) {
  case story.get(values, "gap") {
    "custom" -> [
      module <> ".space(" <> story.quote(story.get(values, "space")) <> ")",
    ]
    other -> story.call(module, other, "default")
  }
}

fn width_control(default: Int) {
  story.range("width", "Container width (px)", 160, 900, default)
}

fn text_code(module: String, function: String, value: String) -> List(String) {
  case string.trim(value) {
    "" -> []
    v -> [module <> "." <> function <> "(" <> story.quote(v) <> ")"]
  }
}

fn text_attr(value: String, make: fn(String) -> Attribute(a)) -> Attribute(a) {
  case string.trim(value) {
    "" -> attribute.none()
    v -> make(v)
  }
}

// STACK -----------------------------------------------------------------------

fn stack_story() -> Story {
  Story(
    id: "stack",
    title: "Stack",
    group: story.Layout,
    summary: "A column with an even gap between children. Children fill the width unless you pick an alignment. Gaps map to the space tokens; `space` takes any CSS length.",
    origin: "lustre_ui (Every Layout)",
    controls: list.append(gap_controls(), [
      story.select("align", "Align", ["stretch", "start", "centre", "end"]),
      story.range("items", "Items", 2, 6, 3),
    ]),
    render: fn(values) {
      preview([
        frame(420, [
          stack.stack(
            [
              gap_attr(
                values,
                Gaps(
                  stack.packed,
                  stack.tight,
                  stack.relaxed,
                  stack.loose,
                  stack.space,
                ),
              ),
              case story.get(values, "align") {
                "start" -> stack.align_start()
                "centre" -> stack.align_centre()
                "end" -> stack.align_end()
                _ -> attribute.none()
              },
            ],
            blocks(story.int(values, "items")),
          ),
        ]),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          gap_code("stack", values),
          align_code("stack", story.get(values, "align"), "stretch"),
        ])
      call_code("stack.stack", items, story.int(values, "items"))
    },
  )
}

fn align_code(module: String, value: String, default: String) -> List(String) {
  case value == default {
    True -> []
    False ->
      case value {
        "stretch" -> [module <> ".stretch()"]
        other -> [module <> ".align_" <> other <> "()"]
      }
  }
}

// CLUSTER ---------------------------------------------------------------------

fn cluster_story() -> Story {
  Story(
    id: "cluster",
    title: "Cluster",
    group: story.Layout,
    summary: "A row that wraps onto new lines when it runs out of room: tags, toolbars, button rows. Narrow the container to see it wrap; the blocks have uneven heights so the cross-axis alignment shows.",
    origin: "lustre_ui (Every Layout)",
    controls: [
      story.select("justify", "Justify", ["from_start", "from_end"]),
      story.select("align", "Align", ["centre", "start", "end", "stretch"]),
      ..list.append(gap_controls(), [
        width_control(420),
        story.range("items", "Items", 2, 10, 7),
      ])
    ],
    render: fn(values) {
      preview([
        frame(story.int(values, "width"), [
          cluster.cluster(
            [
              case story.get(values, "justify") {
                "from_end" -> cluster.from_end()
                _ -> attribute.none()
              },
              case story.get(values, "align") {
                "start" -> cluster.align_start()
                "end" -> cluster.align_end()
                "stretch" -> cluster.stretch()
                _ -> attribute.none()
              },
              gap_attr(
                values,
                Gaps(
                  cluster.packed,
                  cluster.tight,
                  cluster.relaxed,
                  cluster.loose,
                  cluster.space,
                ),
              ),
            ],
            uneven_blocks(story.int(values, "items")),
          ),
        ]),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          story.call("cluster", story.get(values, "justify"), "from_start"),
          align_code("cluster", story.get(values, "align"), "centre"),
          gap_code("cluster", values),
        ])
      call_code("cluster.cluster", items, story.int(values, "items"))
    },
  )
}

// SEQUENCE --------------------------------------------------------------------

fn sequence_story() -> Story {
  Story(
    id: "sequence",
    title: "Sequence",
    group: story.Layout,
    summary: "Children share one row while the sequence is wider than its breakpoint, and stack one per line once it is narrower. It responds to its own width, not the viewport. `split(n)` (lustre_ui's, n ≥ 3) stacks them whenever there are n or more.",
    origin: "lustre_ui (Every Layout Switcher)",
    controls: [
      story.text("breakpoint", "Breakpoint", "30rem"),
      story.select("split", "Split at", ["off", "3", "4", "5"]),
      ..list.append(gap_controls(), [
        width_control(640),
        story.range("items", "Items", 2, 6, 3),
      ])
    ],
    render: fn(values) {
      preview([
        frame(story.int(values, "width"), [
          sequence.sequence(
            [
              breakpoint_attr(story.get(values, "breakpoint")),
              split_attr(story.get(values, "split")),
              gap_attr(
                values,
                Gaps(
                  sequence.packed,
                  sequence.tight,
                  sequence.relaxed,
                  sequence.loose,
                  sequence.space,
                ),
              ),
            ],
            blocks(story.int(values, "items")),
          ),
        ]),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          case string.trim(story.get(values, "breakpoint")) {
            "" | "30rem" -> []
            v -> ["sequence.breakpoint(" <> story.quote(v) <> ")"]
          },
          case int.parse(story.get(values, "split")) {
            Ok(n) -> ["sequence.split(" <> int.to_string(n) <> ")"]
            Error(_) -> []
          },
          gap_code("sequence", values),
        ])
      call_code("sequence.sequence", items, story.int(values, "items"))
    },
  )
}

fn breakpoint_attr(value: String) -> Attribute(a) {
  case string.trim(value) {
    "" | "30rem" -> attribute.none()
    v -> sequence.breakpoint(v)
  }
}

fn split_attr(value: String) -> Attribute(a) {
  case int.parse(value) {
    Ok(n) -> sequence.split(n)
    Error(_) -> attribute.none()
  }
}

// ASIDE -----------------------------------------------------------------------

fn aside_story() -> Story {
  Story(
    id: "aside",
    title: "Aside",
    group: story.Layout,
    summary: "A sidebar beside the main content. The sidebar keeps its width; the content takes the rest until it would be narrower than its minimum, then the two wrap onto separate lines. Narrow the container to see it.",
    origin: "lustre_ui (Every Layout Sidebar)",
    controls: [
      story.select("order", "Order", ["content_last", "content_first"]),
      story.text("side_width", "Side width (blank = content)", "10rem"),
      story.range("min_width", "Content min width (%)", 10, 90, 50),
      story.select("align", "Align", ["stretch", "start", "centre", "end"]),
      ..list.append(gap_controls(), [width_control(640)])
    ],
    render: fn(values) {
      preview([
        frame(story.int(values, "width"), [
          aside.aside(
            [
              case story.get(values, "order") {
                "content_first" -> aside.content_first()
                _ -> attribute.none()
              },
              text_attr(story.get(values, "side_width"), aside.side_width),
              case story.int(values, "min_width") {
                50 -> attribute.none()
                percent -> aside.min_width(percent)
              },
              case story.get(values, "align") {
                "start" -> aside.align_start()
                "centre" -> aside.align_centre()
                "end" -> aside.align_end()
                _ -> attribute.none()
              },
              gap_attr(
                values,
                Gaps(
                  aside.packed,
                  aside.tight,
                  aside.relaxed,
                  aside.loose,
                  aside.space,
                ),
              ),
            ],
            block("Sidebar"),
            block_with("Main content", [#("min-height", "120px")]),
          ),
        ]),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          story.call("aside", story.get(values, "order"), "content_last"),
          text_code("aside", "side_width", story.get(values, "side_width")),
          case story.int(values, "min_width") {
            50 -> []
            percent -> ["aside.min_width(" <> int.to_string(percent) <> ")"]
          },
          align_code("aside", story.get(values, "align"), "stretch"),
          gap_code("aside", values),
        ])
      "aside.aside(\n  " <> story.attrs(items) <> ",\n  sidebar,\n  content,\n)"
    },
  )
}

// CENTRE ----------------------------------------------------------------------

fn centre_story() -> Story {
  Story(
    id: "centre",
    title: "Centre",
    group: story.Layout,
    summary: "lustre_ui's centre: one child, centred on both axes. max_width caps the child for page columns and narrow forms; gutters keep it off the edges; inline makes the centre itself inline-flex. The centre is outlined here.",
    origin: "lustre_ui",
    controls: [
      story.text("max_width", "Child max width (blank = none)", "24rem"),
      story.text("gutters", "Gutters", "1rem"),
      story.range("height", "Height (px)", 0, 320, 160),
      story.check("inline", "Inline", False),
    ],
    render: fn(values) {
      preview([
        frame(0, [
          centre.centre(
            [
              text_attr(story.get(values, "max_width"), centre.max_width),
              text_attr(story.get(values, "gutters"), centre.gutters),
              case story.is(values, "inline") {
                True -> centre.inline()
                False -> attribute.none()
              },
              style("outline", "1px dashed var(--ui-role-border)"),
              case story.int(values, "height") {
                0 -> attribute.none()
                h -> style("min-height", int.to_string(h) <> "px")
              },
            ],
            html.div([style("display", "grid"), style("gap", "8px")], blocks(3)),
          ),
        ]),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          story.when(story.is(values, "inline"), "centre.inline()"),
          text_code("centre", "max_width", story.get(values, "max_width")),
          text_code("centre", "gutters", story.get(values, "gutters")),
        ])
      "centre.centre(" <> story.attrs(items) <> ", login_form)"
    },
  )
}

// BOX -------------------------------------------------------------------------

fn box_story() -> Story {
  Story(
    id: "box",
    title: "Box",
    group: story.Layout,
    summary: "Even padding on every side, and optionally a 1px border. The padding is shaded here so its size shows.",
    origin: "lustre_ui (Every Layout)",
    controls: [
      story.select_default("padding", "Padding", gaps, "default"),
      story.text("space", "Custom padding", "2.5rem"),
      story.check("bordered", "Bordered", True),
    ],
    render: fn(values) {
      preview([
        box.box(
          [
            case story.get(values, "padding") {
              "packed" -> box.packed()
              "tight" -> box.tight()
              "relaxed" -> box.relaxed()
              "loose" -> box.loose()
              "custom" -> box.space(story.get(values, "space"))
              _ -> attribute.none()
            },
            case story.is(values, "bordered") {
              True -> box.bordered()
              False -> attribute.none()
            },
            style("background", "var(--ui-surface-3)"),
          ],
          [block("Content")],
        ),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          case story.get(values, "padding") {
            "custom" -> [
              "box.space(" <> story.quote(story.get(values, "space")) <> ")",
            ]
            other -> story.call("box", other, "default")
          },
          story.when(story.is(values, "bordered"), "box.bordered()"),
        ])
      "box.box(" <> story.attrs(items) <> ", [content])"
    },
  )
}

// GROUP -----------------------------------------------------------------------

const group_labels = ["Left", "Centre", "Right", "Justify", "None"]

fn group_story() -> Story {
  Story(
    id: "group",
    title: "Group",
    group: story.Layout,
    summary: "Controls joined into one piece: neighbours share a border and only the outer corners stay rounded. Hovered and focused controls are raised so their whole border shows. It is a `role=\"group\"`; label it.",
    origin: "lustre_ui",
    controls: [
      story.select("orientation", "Orientation", ["horizontal", "vertical"]),
      story.select("variant", "Button variant", [
        "outline", "solid", "soft", "ghost",
      ]),
      story.select("shape", "Button shape", ["pill", "round", "square"]),
      story.select("role", "Role", actions.roles),
      story.range("items", "Buttons", 2, 5, 3),
    ],
    render: fn(values) {
      let button_attrs = [
        case story.get(values, "variant") {
          "solid" -> attribute.none()
          "soft" -> button.soft()
          "ghost" -> button.ghost()
          _ -> button.outline()
        },
        case story.get(values, "shape") {
          "round" -> button.round()
          "square" -> button.square()
          _ -> attribute.none()
        },
      ]
      html.div([class("pg-row")], [
        group.group(
          [
            attribute.aria_label("Text alignment"),
            actions.role_attr(story.get(values, "role")),
            case story.get(values, "orientation") {
              "vertical" -> group.vertical()
              _ -> attribute.none()
            },
          ],
          list.take(group_labels, story.int(values, "items"))
            |> list.map(fn(label) {
              button.button(
                [event.on_click(story.Log(label <> " clicked")), ..button_attrs],
                [html.text(label)],
              )
            }),
        ),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          ["attribute.aria_label(\"Text alignment\")"],
          story.call("group", story.get(values, "orientation"), "horizontal"),
          actions.role_code(story.get(values, "role")),
        ])
      let button_items =
        list.flatten([
          story.call("button", story.get(values, "variant"), "solid"),
          story.call("button", story.get(values, "shape"), "pill"),
        ])
      let buttons =
        list.take(group_labels, story.int(values, "items"))
        |> list.map(fn(label) {
          "  button.button("
          <> story.attrs(button_items)
          <> ", [html.text("
          <> story.quote(label)
          <> ")]),"
        })
        |> string.join("\n")
      "group.group(" <> story.attrs(items) <> ", [\n" <> buttons <> "\n])"
    },
  )
}

// DIVIDER ---------------------------------------------------------------------

fn divider_story() -> Story {
  Story(
    id: "divider",
    title: "Divider",
    group: story.Layout,
    summary: "A 1px rule: an `<hr>` with no children, or a label centred between two rules in the eyebrow style. Vertical dividers separate items in a row.",
    origin: "lustre_ui + TypeSafe",
    controls: [
      story.text("label", "Label (blank = plain rule)", "or"),
      story.select("orientation", "Orientation", ["horizontal", "vertical"]),
      story.check("strong", "Strong", False),
      story.check("dashed", "Dashed", False),
    ],
    render: fn(values) {
      let label = string.trim(story.get(values, "label"))
      let vertical = story.get(values, "orientation") == "vertical"
      let the_divider =
        divider.divider(
          [
            case vertical {
              True -> divider.vertical()
              False -> attribute.none()
            },
            case story.is(values, "strong") {
              True -> divider.strong()
              False -> attribute.none()
            },
            case story.is(values, "dashed") {
              True -> divider.dashed()
              False -> attribute.none()
            },
          ],
          case label {
            "" -> []
            _ -> [html.text(label)]
          },
        )
      preview([
        case vertical {
          True ->
            frame(0, [
              html.div(
                [
                  styles([
                    #("display", "flex"),
                    #("align-items", "center"),
                    #("justify-content", "center"),
                    #("gap", "var(--ui-space-lg)"),
                    #("min-height", "96px"),
                  ]),
                ],
                [block("Sign in"), the_divider, block("Create account")],
              ),
            ])
          False ->
            frame(420, [
              stack.stack([], [
                block("Continue with Bluesky"),
                the_divider,
                block("Sign in with email"),
              ]),
            ])
        },
      ])
    },
    code: fn(values) {
      let label = string.trim(story.get(values, "label"))
      let items =
        list.flatten([
          story.call("divider", story.get(values, "orientation"), "horizontal"),
          story.when(story.is(values, "strong"), "divider.strong()"),
          story.when(story.is(values, "dashed"), "divider.dashed()"),
        ])
      let children = case label {
        "" -> "[]"
        _ -> "[html.text(" <> story.quote(label) <> ")]"
      }
      "divider.divider(" <> story.attrs(items) <> ", " <> children <> ")"
    },
  )
}

// PROSE -----------------------------------------------------------------------

fn prose_story() -> Story {
  Story(
    id: "prose",
    title: "Prose",
    group: story.DataDisplay,
    summary: "Styles for long-form HTML: headings, links (underlined on hover), lists, quotes with a left rule, inline code pills, code blocks, rules and tables with tabular numbers. Zero specificity, so components inside keep their own look.",
    origin: "lustre_ui + TypeSafe",
    controls: [
      story.select_default(
        "width",
        "Width",
        ["narrow", "default", "wide", "full"],
        "default",
      ),
    ],
    render: fn(values) {
      preview([
        prose.prose(
          [
            case story.get(values, "width") {
              "narrow" -> prose.narrow()
              "wide" -> prose.wide()
              "full" -> prose.full()
              _ -> attribute.none()
            },
          ],
          sample_article(),
        ),
      ])
    },
    code: fn(values) {
      let items = story.call("prose", story.get(values, "width"), "default")
      "prose.prose("
      <> story.attrs(items)
      <> ", [\n  html.h2([], [html.text(\"Layout primitives\")]),\n  html.p([], [html.text(\"…\")]),\n])"
    },
  )
}

fn sample_article() -> List(Element(story.Event)) {
  let t = html.text
  [
    html.h2([], [t("Layout primitives")]),
    html.p([], [
      t("Seven small elements cover most page layouts. Each one does a "),
      html.strong([], [t("single job")]),
      t(" and responds to its own width, not the viewport. Read "),
      html.a(
        [
          attribute.href("#prose"),
          event.prevent_default(event.on_click(story.Log("link clicked"))),
        ],
        [t("Every Layout")],
      ),
      t(" for the ideas behind them."),
    ]),
    html.h3([], [t("Getting started")]),
    html.ol([], [
      html.li([], [
        t("Add the package with "),
        html.code([], [t("gleam add ui_system")]),
        t("."),
      ]),
      html.li([], [
        t("Link "),
        html.code([], [t("ui_system.css")]),
        t(" from your page."),
      ]),
      html.li([], [
        t("Press "),
        html.kbd([], [t("⌘")]),
        t(" "),
        html.kbd([], [t("K")]),
        t(" to search the docs."),
      ]),
    ]),
    html.blockquote([], [
      html.p([], [
        t(
          "Borders instead of shadows, and one accent colour kept for the decision.",
        ),
      ]),
    ]),
    html.pre([], [
      html.code([], [
        t(
          "stack.stack([stack.tight()], [\n  html.h2([], [html.text(\"Settings\")]),\n  form,\n])",
        ),
      ]),
    ]),
    html.ul([], [
      html.li([], [t("Stack, cluster and sequence for flow")]),
      html.li([], [t("Aside and centre for page structure")]),
      html.li([], [t("Box and group for padding and joined controls")]),
    ]),
    html.hr([]),
    html.table([], [
      html.thead([], [
        html.tr([], [
          html.th([], [t("Element")]),
          html.th([], [t("Modifiers")]),
          html.th([], [t("Lines of CSS")]),
        ]),
      ]),
      html.tbody([], [
        table_row("stack", "6", "14"),
        table_row("cluster", "9", "21"),
        table_row("sequence", "6", "34"),
      ]),
    ]),
  ]
}

fn table_row(name: String, modifiers: String, lines: String) -> Element(a) {
  html.tr([], [
    html.td([], [html.code([], [html.text(name)])]),
    html.td([], [html.text(modifiers)]),
    html.td([], [html.text(lines)]),
  ])
}

// CARD ------------------------------------------------------------------------

fn card_story() -> Story {
  Story(
    id: "card",
    title: "Card",
    group: story.DataDisplay,
    summary: "A bordered surface for one thing. Soft is a surface-2 wash; raised adds a small shadow for floating use; interactive makes the whole card the title link's target (TypeSafe's tile): hover turns the border the role's colour and the arrow nudges right in the accent.",
    origin: "lustre_ui + TypeSafe",
    controls: [
      story.select("variant", "Variant", [
        "default", "soft", "raised", "interactive",
      ]),
      story.select("shape", "Shape", ["round", "square"]),
      story.select("role", "Role", actions.roles),
      story.text("eyebrow", "Eyebrow", "Guide"),
      story.text("title", "Title", "Layout primitives"),
      story.text(
        "body",
        "Body",
        "Stacks, clusters, sidebars and switchers that respond to their own width.",
      ),
      story.check("link", "Title is a link", True),
      story.check("footer", "Footer", False),
    ],
    render: fn(values) {
      let eyebrow = string.trim(story.get(values, "eyebrow"))
      let title = story.get(values, "title")
      html.div([style("width", "min(360px, 100%)")], [
        card.card(
          [
            case story.get(values, "variant") {
              "soft" -> card.soft()
              "raised" -> card.raised()
              "interactive" -> card.interactive()
              _ -> attribute.none()
            },
            case story.get(values, "shape") {
              "square" -> card.square()
              _ -> attribute.none()
            },
            actions.role_attr(story.get(values, "role")),
          ],
          [
            card.header([], [
              case eyebrow {
                "" -> element.none()
                _ -> card.eyebrow([], [html.text(eyebrow)])
              },
              case story.is(values, "link") {
                True ->
                  card.title_link(
                    [
                      attribute.href("#card"),
                      event.prevent_default(
                        event.on_click(story.Log("card opened")),
                      ),
                    ],
                    [html.text(title)],
                  )
                False -> card.title([], [html.text(title)])
              },
            ]),
            card.content([], [html.text(story.get(values, "body"))]),
            case story.is(values, "footer") {
              True ->
                card.footer([], [
                  button.button(
                    [button.small(), event.on_click(story.Log("read clicked"))],
                    [html.text("Read")],
                  ),
                  button.button(
                    [
                      button.small(),
                      button.ghost(),
                      event.on_click(story.Log("save clicked")),
                    ],
                    [html.text("Save")],
                  ),
                ])
              False -> element.none()
            },
          ],
        ),
      ])
    },
    code: card_code,
  )
}

fn card_code(values: Values) -> String {
  let eyebrow = string.trim(story.get(values, "eyebrow"))
  let title = story.quote(story.get(values, "title"))
  let items =
    list.flatten([
      story.call("card", story.get(values, "variant"), "default"),
      story.call("card", story.get(values, "shape"), "round"),
      actions.role_code(story.get(values, "role")),
    ])
  let header =
    list.flatten([
      case eyebrow {
        "" -> []
        _ -> [
          "    card.eyebrow([], [html.text(" <> story.quote(eyebrow) <> ")]),",
        ]
      },
      case story.is(values, "link") {
        True -> [
          "    card.title_link([attribute.href(\"/guides/layout\")], [html.text("
          <> title
          <> ")]),",
        ]
        False -> ["    card.title([], [html.text(" <> title <> ")]),"]
      },
    ])
  let parts =
    list.flatten([
      ["  card.header([], [\n" <> string.join(header, "\n") <> "\n  ]),"],
      [
        "  card.content([], [html.text("
        <> story.quote(story.get(values, "body"))
        <> ")]),",
      ],
      story.when(
        story.is(values, "footer"),
        "  card.footer([], [\n    button.button([button.small()], [html.text(\"Read\")]),\n    button.button([button.small(), button.ghost()], [html.text(\"Save\")]),\n  ]),",
      ),
    ])
  "card.card("
  <> story.attrs(items)
  <> ", [\n"
  <> string.join(parts, "\n")
  <> "\n])"
}
