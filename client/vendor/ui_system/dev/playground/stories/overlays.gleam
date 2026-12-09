//// Stories for the floating widgets: popover, tooltip, menu (Overlays) and
//// combobox (Forms).

import gleam/int
import gleam/list
import gleam/string
import lustre/attribute.{attribute, class, style}
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/svg
import lustre/event
import playground/story.{type Story, type Values, Story}
import ui_system/button
import ui_system/combobox
import ui_system/menu
import ui_system/placement
import ui_system/popover
import ui_system/tooltip

pub fn stories() -> List(Story) {
  [popover_story(), tooltip_story(), menu_story(), combobox_story()]
}

// SHARED ----------------------------------------------------------------------

const placements = [
  "bottom", "bottom-start", "bottom-end", "top", "top-start", "top-end", "right",
  "right-start", "right-end", "left", "left-start", "left-end",
]

/// A roomy, centred stage so overlays have space on every side.
fn stage(children: List(Element(story.Event))) -> Element(story.Event) {
  html.div(
    [
      style("display", "grid"),
      style("place-items", "center"),
      style("min-height", "320px"),
      style("width", "100%"),
      style("padding", "var(--ui-space-5xl) var(--ui-space-lg)"),
    ],
    children,
  )
}

fn bool_text(value: Bool) -> String {
  case value {
    True -> "true"
    False -> "false"
  }
}

fn placement_code(name: String) -> String {
  "placement."
  <> placement.constructor_name(placement.parse(name, placement.Bottom))
}

fn chunk(lines: List(String)) -> String {
  string.join(lines, "\n")
}

// POPOVER ---------------------------------------------------------------------

fn popover_story() -> Story {
  Story(
    id: "popover",
    title: "Popover",
    group: story.Overlays,
    summary: "A floating panel opened by a trigger. It sits in the top layer (native Popover API), flips to the other side when there is no room and shifts to stay on screen. An outside click or Escape closes it; Escape also returns focus to the trigger.",
    origin: "lustre_ui + Bluesky",
    controls: [
      #(story.Select("placement", "Placement", placements), "bottom"),
      story.range("gap", "Gap", 0, 24, 8),
      story.check("controlled", "Controlled", True),
      story.check("open", "Open", False),
      story.check("equal_width", "Equal width", False),
      story.text("label", "Trigger", "Filters"),
    ],
    render: fn(values) {
      let controlled = story.is(values, "controlled")
      stage([
        popover.popover(
          [
            popover.placement(placement.parse(
              story.get(values, "placement"),
              placement.Bottom,
            )),
            popover.gap(int.to_string(story.int(values, "gap")) <> "px"),
            case controlled {
              True -> popover.open(story.is(values, "open"))
              False -> attribute.none()
            },
            case story.is(values, "equal_width") {
              True -> popover.equal_width()
              False -> attribute.none()
            },
            popover.on_change(fn(open) {
              case controlled {
                True -> story.Set("open", bool_text(open))
                False -> story.Log("change → " <> bool_text(open))
              }
            }),
            popover.on_open(story.Log("open")),
            popover.on_close(story.Log("close")),
          ],
          trigger: button.button([button.outline()], [
            html.text(story.get(values, "label")),
          ]),
          content: html.div(
            [
              style("display", "grid"),
              style("gap", "var(--ui-space-sm)"),
              style("width", "240px"),
            ],
            [
              html.strong([], [html.text("Show replies")]),
              html.span([class("ui-muted")], [
                html.text(
                  "Only replies from people you follow appear in your feed.",
                ),
              ]),
              html.div([class("pg-row")], [
                button.button(
                  [
                    button.small(),
                    event.on_click(story.Log("clicked Apply")),
                  ],
                  [html.text("Apply")],
                ),
                button.button(
                  [
                    button.small(),
                    button.ghost(),
                    event.on_click(story.Log("clicked Reset")),
                  ],
                  [html.text("Reset")],
                ),
              ]),
            ],
          ),
        ),
      ])
    },
    code: popover_code,
  )
}

fn popover_code(values: Values) -> String {
  let controlled = story.is(values, "controlled")
  let items =
    list.flatten([
      story.when(
        story.get(values, "placement") != "bottom",
        "popover.placement("
          <> placement_code(story.get(values, "placement"))
          <> ")",
      ),
      story.when(
        story.int(values, "gap") != 8,
        "popover.gap(\"" <> int.to_string(story.int(values, "gap")) <> "px\")",
      ),
      story.when(story.is(values, "equal_width"), "popover.equal_width()"),
      story.when(controlled, "popover.open(model.filters_open)"),
      ["popover.on_change(UserToggledFilters)"],
    ])
  chunk([
    "popover.popover(",
    "  " <> story.attrs(items) <> ",",
    "  trigger: button.button([button.outline()], [html.text("
      <> story.quote(story.get(values, "label"))
      <> ")]),",
    "  content: html.p([], [html.text(\"Show replies\")]),",
    ")",
  ])
}

// TOOLTIP ---------------------------------------------------------------------

fn tooltip_story() -> Story {
  Story(
    id: "tooltip",
    title: "Tooltip",
    group: story.Overlays,
    summary: "A short description on hover (after a delay) or keyboard focus (at once): an inverted ink chip with an arrow, linked by aria-describedby. Escape or pressing the trigger hides it until the pointer leaves.",
    origin: "lustre_ui + TypeSafe",
    controls: [
      story.text("text", "Text", "Repost to your followers"),
      story.select("side", "Side", ["top", "right", "bottom", "left"]),
      story.select_default(
        "align",
        "Align",
        ["start", "center", "end"],
        "center",
      ),
      story.range("delay", "Delay (ms)", 0, 1500, tooltip.default_delay),
      story.check("controlled", "Controlled", False),
      story.check("open", "Open", False),
    ],
    render: fn(values) {
      let controlled = story.is(values, "controlled")
      stage([
        tooltip.view(
          [
            tooltip.side(side(story.get(values, "side"))),
            tooltip.align(align(story.get(values, "align"))),
            tooltip.delay(story.int(values, "delay")),
            case controlled {
              True -> tooltip.open(story.is(values, "open"))
              False -> attribute.none()
            },
            tooltip.on_open_change(fn(open) {
              case controlled {
                True -> story.Set("open", bool_text(open))
                False -> story.Log("tooltip:change → " <> bool_text(open))
              }
            }),
          ],
          popover: tooltip.popover([], [html.text(story.get(values, "text"))]),
          trigger: tooltip.trigger([], [
            button.button(
              [
                button.outline(),
                button.icon(),
                attribute.aria_label("Repost"),
                event.on_click(story.Log("clicked Repost")),
              ],
              [repost_icon()],
            ),
          ]),
        ),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          story.when(
            story.get(values, "side") != "top",
            "tooltip.side(tooltip." <> capital(story.get(values, "side")) <> ")",
          ),
          story.when(
            story.get(values, "align") != "center",
            "tooltip.align(tooltip."
              <> capital(story.get(values, "align"))
              <> ")",
          ),
          story.when(
            story.int(values, "delay") != tooltip.default_delay,
            "tooltip.delay(" <> int.to_string(story.int(values, "delay")) <> ")",
          ),
          story.when(
            story.is(values, "controlled"),
            "tooltip.open(model.tip_open)",
          ),
          story.when(
            story.is(values, "controlled"),
            "tooltip.on_open_change(TipToggled)",
          ),
        ])
      chunk([
        "tooltip.view(",
        "  " <> story.attrs(items) <> ",",
        "  popover: tooltip.popover([], [html.text("
          <> story.quote(story.get(values, "text"))
          <> ")]),",
        "  trigger: tooltip.trigger([], [",
        "    button.button([button.outline(), button.icon(), attribute.aria_label(\"Repost\")], [repost_icon]),",
        "  ]),",
        ")",
      ])
    },
  )
}

fn side(name: String) -> tooltip.Side {
  case name {
    "right" -> tooltip.Right
    "bottom" -> tooltip.Bottom
    "left" -> tooltip.Left
    _ -> tooltip.Top
  }
}

fn align(name: String) -> tooltip.Alignment {
  case name {
    "start" -> tooltip.Start
    "end" -> tooltip.End
    _ -> tooltip.Centre
  }
}

fn capital(name: String) -> String {
  string.capitalise(name)
}

// MENU ------------------------------------------------------------------------

fn menu_story() -> Story {
  Story(
    id: "menu",
    title: "Menu",
    group: story.Overlays,
    summary: "A menu button: arrow keys move, Home/End jump, typing jumps to a label, Enter or Space picks, Escape closes and refocuses the trigger. Bluesky's compact panel with semibold ink labels and destructive actions in danger ink.",
    origin: "Bluesky",
    controls: [
      #(story.Select("placement", "Placement", placements), "bottom-start"),
      story.range("gap", "Gap", 0, 24, menu.default_gap),
      story.check("controlled", "Controlled", False),
      story.check("open", "Open", False),
      story.check("icons", "Icons", True),
      story.check("shortcuts", "Shortcuts", False),
      story.check("groups", "Group label", False),
      story.check("destructive", "Destructive item", True),
    ],
    render: fn(values) {
      let controlled = story.is(values, "controlled")
      stage([
        menu.menu(
          [
            menu.placement(placement.parse(
              story.get(values, "placement"),
              placement.BottomStart,
            )),
            menu.gap(story.int(values, "gap")),
            case controlled {
              True -> menu.open(story.is(values, "open"))
              False -> attribute.none()
            },
            menu.on_select(fn(value) { story.Log("select → " <> value) }),
            menu.on_open_change(fn(open) {
              case controlled {
                True -> story.Set("open", bool_text(open))
                False -> story.Log("open-change → " <> bool_text(open))
              }
            }),
          ],
          trigger: button.button([button.outline()], [
            html.text("Post options"),
            chevron_icon(),
          ]),
          items: menu_items(values),
        ),
      ])
    },
    code: menu_code,
  )
}

fn menu_items(values: Values) -> List(Element(story.Event)) {
  let icons = story.is(values, "icons")
  let shortcuts = story.is(values, "shortcuts")
  let entry = fn(value, label, icon, key) {
    menu.item_of([], value:, children: [
      html.span([style("flex", "1")], [html.text(label)]),
      case shortcuts {
        True -> menu.shortcut(key)
        False -> element.none()
      },
      case icons {
        True -> menu.icon(icon)
        False -> element.none()
      },
    ])
  }
  list.flatten([
    case story.is(values, "groups") {
      True -> [menu.group_label("Post")]
      False -> []
    },
    [
      entry("translate", "Translate", globe_icon(), "T"),
      entry("copy", "Copy post text", copy_icon(), "⌘C"),
      entry("share", "Share", share_icon(), "S"),
      menu.separator(),
      entry("mute", "Mute thread", mute_icon(), "M"),
      menu.item_of([menu.disabled(True)], value: "pin", children: [
        html.span([style("flex", "1")], [html.text("Pin to profile")]),
      ]),
    ],
    case story.is(values, "destructive") {
      True -> [
        menu.separator(),
        menu.item_of([menu.destructive()], value: "delete", children: [
          html.span([style("flex", "1")], [html.text("Delete post")]),
          case icons {
            True -> menu.icon(trash_icon())
            False -> element.none()
          },
        ]),
      ]
      False -> []
    },
  ])
}

fn menu_code(values: Values) -> String {
  let items =
    list.flatten([
      story.when(
        story.get(values, "placement") != "bottom-start",
        "menu.placement("
          <> placement_code(story.get(values, "placement"))
          <> ")",
      ),
      story.when(
        story.int(values, "gap") != menu.default_gap,
        "menu.gap(" <> int.to_string(story.int(values, "gap")) <> ")",
      ),
      story.when(story.is(values, "controlled"), "menu.open(model.menu_open)"),
      story.when(
        story.is(values, "controlled"),
        "menu.on_open_change(MenuToggled)",
      ),
      ["menu.on_select(UserPickedPostAction)"],
    ])
  chunk(
    list.flatten([
      [
        "menu.menu(",
        "  " <> story.attrs(items) <> ",",
        "  trigger: button.button([button.outline()], [html.text(\"Post options\")]),",
        "  items: [",
      ],
      story.when(story.is(values, "groups"), "    menu.group_label(\"Post\"),"),
      case story.is(values, "icons") || story.is(values, "shortcuts") {
        True -> [
          "    menu.item_of([], value: \"translate\", children: [",
          "      html.text(\"Translate\"),",
          ..list.flatten([
            story.when(
              story.is(values, "shortcuts"),
              "      menu.shortcut(\"T\"),",
            ),
            story.when(
              story.is(values, "icons"),
              "      menu.icon(globe_icon),",
            ),
            ["    ]),"],
          ])
        ]
        False -> ["    menu.item(value: \"translate\", label: \"Translate\"),"]
      },
      [
        "    menu.item(value: \"copy\", label: \"Copy post text\"),",
        "    menu.separator(),",
        "    menu.item(value: \"mute\", label: \"Mute thread\"),",
      ],
      story.when(
        story.is(values, "destructive"),
        "    menu.destructive_item(value: \"delete\", label: \"Delete post\"),",
      ),
      ["  ],", ")"],
    ]),
  )
}

// COMBOBOX --------------------------------------------------------------------

const languages = [
  #("gleam", "Gleam"),
  #("elixir", "Elixir"),
  #("erlang", "Erlang"),
  #("lfe", "Lisp Flavoured Erlang"),
  #("rust", "Rust"),
  #("go", "Go"),
  #("ocaml", "OCaml"),
  #("haskell", "Haskell"),
  #("typescript", "TypeScript"),
  #("javascript", "JavaScript"),
  #("python", "Python"),
  #("roc", "Roc"),
]

fn combobox_story() -> Story {
  Story(
    id: "combobox",
    title: "Combobox",
    group: story.Forms,
    summary: "Type to filter, arrows to move, Enter to pick, Escape to close or clear. The matched text is highlighted and the chosen option carries the accent check. The input has Bluesky's surface-3 fill and primary tint on focus.",
    origin: "lustre_ui + Bluesky",
    controls: [
      story.text("label", "Label", "Language"),
      story.text("placeholder", "Placeholder", "Pick a language"),
      story.text("empty", "Empty message", "No matching language"),
      story.check("controlled", "Controlled", True),
      #(
        story.Select("value", "Value", [
          "none",
          ..list.map(languages, fn(pair) { pair.0 })
        ]),
        "gleam",
      ),
    ],
    render: fn(values) {
      let controlled = story.is(values, "controlled")
      let value = case story.get(values, "value") {
        "none" -> ""
        other -> other
      }
      html.div(
        [
          style("display", "grid"),
          style("gap", "var(--ui-space-xs)"),
          style("align-content", "start"),
          style("min-height", "360px"),
          style("padding", "var(--ui-space-lg)"),
        ],
        [
          html.span([class("pg-eyebrow")], [
            html.text(story.get(values, "label")),
          ]),
          combobox.combobox(
            [
              case controlled {
                True -> combobox.value(value)
                False -> combobox.default_value(value)
              },
              combobox.label(story.get(values, "label")),
              combobox.placeholder(story.get(values, "placeholder")),
              combobox.empty_message(story.get(values, "empty")),
              combobox.on_change(fn(picked) {
                case controlled {
                  True ->
                    story.Set("value", case picked {
                      "" -> "none"
                      other -> other
                    })
                  False -> story.Log("change → " <> story.quote(picked))
                }
              }),
            ],
            list.map(languages, fn(pair) {
              combobox.option(value: pair.0, label: pair.1)
            }),
          ),
        ],
      )
    },
    code: fn(values) {
      let items =
        list.flatten([
          case story.is(values, "controlled") {
            True -> ["combobox.value(model.language)"]
            False -> [
              "combobox.default_value("
              <> story.quote(case story.get(values, "value") {
                "none" -> ""
                other -> other
              })
              <> ")",
            ]
          },
          ["combobox.label(" <> story.quote(story.get(values, "label")) <> ")"],
          [
            "combobox.placeholder("
            <> story.quote(story.get(values, "placeholder"))
            <> ")",
          ],
          story.when(
            story.get(values, "empty") != combobox.default_empty_message,
            "combobox.empty_message("
              <> story.quote(story.get(values, "empty"))
              <> ")",
          ),
          ["combobox.on_change(UserPickedLanguage)"],
        ])
      chunk([
        "combobox.combobox(",
        "  " <> story.attrs(items) <> ",",
        "  [",
        "    combobox.option(value: \"gleam\", label: \"Gleam\"),",
        "    combobox.option(value: \"elixir\", label: \"Elixir\"),",
        "    combobox.option(value: \"erlang\", label: \"Erlang\"),",
        "  ],",
        ")",
      ])
    },
  )
}

// ICONS (story-only, 16px strokes) --------------------------------------------

fn icon(paths: List(String)) -> Element(msg) {
  svg.svg(
    [
      attribute("viewBox", "0 0 24 24"),
      attribute("width", "16"),
      attribute("height", "16"),
      attribute("fill", "none"),
      attribute("stroke", "currentColor"),
      attribute("stroke-width", "2"),
      attribute("stroke-linecap", "round"),
      attribute("stroke-linejoin", "round"),
      attribute.aria_hidden(True),
    ],
    list.map(paths, fn(d) { svg.path([attribute("d", d)]) }),
  )
}

fn repost_icon() -> Element(msg) {
  icon([
    "M17 2l4 4-4 4", "M3 11v-1a4 4 0 0 1 4-4h14", "M7 22l-4-4 4-4",
    "M21 13v1a4 4 0 0 1-4 4H3",
  ])
}

fn chevron_icon() -> Element(msg) {
  icon(["M6 9l6 6 6-6"])
}

fn globe_icon() -> Element(msg) {
  icon([
    "M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z", "M2 12h20",
    "M12 2a15 15 0 0 1 0 20 15 15 0 0 1 0-20z",
  ])
}

fn copy_icon() -> Element(msg) {
  icon([
    "M9 9h11v11H9z", "M5 15H4a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h10a1 1 0 0 1 1 1v1",
  ])
}

fn share_icon() -> Element(msg) {
  icon(["M4 12v8h16v-8", "M16 6l-4-4-4 4", "M12 2v13"])
}

fn mute_icon() -> Element(msg) {
  icon(["M11 5L6 9H2v6h4l5 4V5z", "M23 9l-6 6", "M17 9l6 6"])
}

fn trash_icon() -> Element(msg) {
  icon(["M3 6h18", "M19 6l-1 14H6L5 6", "M10 11v6", "M14 11v6", "M9 6V3h6v3"])
}
