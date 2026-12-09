//// Stories for the disclosure widgets: collapse, accordion, tabs, toggle and
//// toggle group. Each widget that owns state has a "State" control: when
//// controlled, the preview sends `story.Set` on change so the control
//// follows the widget, and changing the control drives the widget.

import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import lustre/attribute.{class, style}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import playground/stories/actions
import playground/story.{type Story, type Values, Story}
import ui_system/accordion
import ui_system/collapse
import ui_system/tabs
import ui_system/toggle
import ui_system/toggle_group

pub fn stories() -> List(Story) {
  [
    collapse_story(),
    accordion_story(),
    tabs_story(),
    toggle_story(),
    toggle_group_story(),
    toggle_group_lustre_story(),
  ]
}

const states = ["controlled", "uncontrolled"]

fn is_view_api(values: Values) -> Bool {
  string.contains(story.get(values, "api"), "lustre_ui")
}

fn is_controlled(values: Values) -> Bool {
  story.get(values, "state") == "controlled"
}

fn bool_string(value: Bool) -> String {
  bool.to_string(value) |> string.lowercase
}

/// "a, b" -> ["a", "b"]
fn split_list(text: String) -> List(String) {
  text
  |> string.split(",")
  |> list.map(string.trim)
  |> list.filter(fn(item) { item != "" })
}

fn list_code(values: List(String)) -> String {
  "[" <> string.join(list.map(values, story.quote), ", ") <> "]"
}

fn width(px: Int, children: List(Element(msg))) -> Element(msg) {
  html.div(
    [style("width", "min(100%, " <> int.to_string(px) <> "px)")],
    children,
  )
}

fn prose(text: String) -> Element(msg) {
  html.p([style("margin", "0")], [html.text(text)])
}

// COLLAPSE --------------------------------------------------------------------

fn collapse_story() -> Story {
  Story(
    id: "collapse",
    title: "Collapse",
    group: story.Disclosure,
    summary: "A trigger that shows and hides a panel, its height animated with the grid-rows 0fr → 1fr trick. The trigger is a real button inside the element (aria-expanded, aria-controls); your content arrives through slots. Fires change {expanded} plus expand / collapse, like lustre_ui.",
    origin: "lustre_ui + Bluesky",
    controls: [
      story.select("state", "State", states),
      story.check("expanded", "Expanded", False),
      story.text("trigger", "Trigger", "Show details"),
      story.range("duration", "Duration (ms)", 0, 1000, 300),
      story.check("chevron", "Chevron", True),
    ],
    render: fn(values) {
      let expanded = story.is(values, "expanded")
      width(480, [
        collapse.collapse(
          [
            case is_controlled(values) {
              True -> collapse.expanded(expanded)
              False -> collapse.default_expanded(expanded)
            },
            collapse.duration(story.int(values, "duration")),
            case story.is(values, "chevron") {
              True -> attribute.none()
              False -> collapse.no_chevron()
            },
            collapse.on_change(fn(open) {
              case is_controlled(values) {
                True -> story.Set("expanded", bool_string(open))
                False -> story.Log("change → " <> bool_string(open))
              }
            }),
            collapse.on_expand(story.Log("expand")),
            collapse.on_collapse(story.Log("collapse")),
          ],
          trigger: html.text(story.get(values, "trigger")),
          content: prose(
            "Posts you hide are only hidden for you. The author is not told, and you can bring a post back from Settings → Moderation at any time.",
          ),
        ),
      ])
    },
    code: fn(values) {
      let expanded = bool_string(story.is(values, "expanded"))
      let items =
        list.flatten([
          case is_controlled(values) {
            True -> ["collapse.expanded(model.details_open)"]
            False -> ["collapse.default_expanded(" <> capital(expanded) <> ")"]
          },
          story.when(
            story.int(values, "duration") != 300,
            "collapse.duration(" <> story.get(values, "duration") <> ")",
          ),
          story.when(!story.is(values, "chevron"), "collapse.no_chevron()"),
          case is_controlled(values) {
            True -> ["collapse.on_change(UserToggledDetails)"]
            False -> []
          },
        ])
      "collapse.collapse(\n  "
      <> story.attrs(items)
      <> ",\n  trigger: html.text("
      <> story.quote(story.get(values, "trigger"))
      <> "),\n  content: html.p([], [html.text(\"Posts you hide…\")]),\n)"
    },
  )
}

fn capital(text: String) -> String {
  string.capitalise(text)
}

// ACCORDION -------------------------------------------------------------------

const accordion_items = [
  #(
    "shipping",
    "How long does shipping take?",
    "Orders leave the warehouse within two working days. Tracking arrives by email as soon as the parcel is scanned.",
  ),
  #(
    "returns",
    "Can I return something?",
    "Yes: within 30 days, unused and in its box. Start a return from your order page and print the label.",
  ),
  #(
    "warranty",
    "What does the warranty cover?",
    "Two years against defects in materials and workmanship. Accidental damage and wear are not covered.",
  ),
]

fn accordion_story() -> Story {
  Story(
    id: "accordion",
    title: "Accordion",
    group: story.Disclosure,
    summary: "Headers that show and hide their panels. 1px rules between items, 15px semibold labels, surface-2 hover, a chevron that turns. ArrowUp/Down move between headers, Home/End jump, Enter/Space toggle. Type item values (comma-separated) into Open, or click a header and watch Open follow.",
    origin: "lustre_ui + TypeSafe",
    controls: [
      story.select("state", "State", states),
      story.select("mode", "Mode", ["at-most-one", "exactly-one", "multi"]),
      story.text("open", "Open", "shipping"),
      story.text("padding_x", "Padding x (CSS)", ""),
    ],
    render: fn(values) {
      let open = split_list(story.get(values, "open"))
      width(560, [
        accordion.accordion(
          [
            case story.get(values, "padding_x") {
              "" -> attribute.none()
              value -> accordion.padding_x(value)
            },
            case story.get(values, "mode") {
              "exactly-one" -> accordion.exactly_one()
              "multi" -> accordion.multi()
              _ -> attribute.none()
            },
            case is_controlled(values) {
              True -> accordion.value(open)
              False -> accordion.default_value(open)
            },
            accordion.on_change(fn(open) {
              case is_controlled(values) {
                True -> story.Set("open", string.join(open, ", "))
                False -> story.Log("change → " <> list_code(open))
              }
            }),
          ],
          list.map(accordion_items, fn(item) {
            accordion.item(value: item.0, label: item.1, content: [
              prose(item.2),
            ])
          }),
        ),
      ])
    },
    code: fn(values) {
      let open = list_code(split_list(story.get(values, "open")))
      let items =
        list.flatten([
          story.call("accordion", story.get(values, "mode"), "at-most-one"),
          case story.get(values, "padding_x") {
            "" -> []
            value -> ["accordion.padding_x(" <> story.quote(value) <> ")"]
          },
          case is_controlled(values) {
            True -> [
              "accordion.value(model.open)",
              "accordion.on_change(UserChangedOpen)",
            ]
            False -> ["accordion.default_value(" <> open <> ")"]
          },
        ])
      let children =
        list.map(accordion_items, fn(item) {
          "accordion.item(value: "
          <> story.quote(item.0)
          <> ", label: "
          <> story.quote(item.1)
          <> ", content: [answer()])"
        })
      "accordion.accordion("
      <> story.attrs(items)
      <> ", [\n  "
      <> string.join(children, ",\n  ")
      <> ",\n])"
    },
  )
}

// TABS ------------------------------------------------------------------------

const tab_items = [
  #("following", "Following", "Posts from people you follow, newest first."),
  #(
    "discover",
    "Discover",
    "Popular posts from across the network, picked for you.",
  ),
  #("likes", "Likes", "Everything you have liked, in the order you liked it."),
]

fn tabs_story() -> Story {
  Story(
    id: "tabs",
    title: "Tabs",
    group: story.Disclosure,
    summary: "Bluesky's tab bar: 15px semibold labels, surface-2 hover, and a 2px underline in the role's solid colour that slides to the selected tab. Roving tabindex; arrows move (and select, unless manual), Home/End jump. Pills swap the underline for a sliding thumb.",
    origin: "lustre_ui + Bluesky",
    controls: [
      story.select("api", "API", ["tabs.tabs", "tabs.view (lustre_ui)"]),
      story.select("state", "State", states),
      story.select("value", "Selected", ["following", "discover", "likes"]),
      story.select("variant", "Variant", ["underline", "pills"]),
      story.select("orientation", "Orientation", ["horizontal", "vertical"]),
      story.select("activation", "Activation", ["automatic", "manual"]),
      story.select("role", "Role", actions.roles),
      story.check("full", "Full width", False),
      story.check("unread", "Unread dot on Discover", True),
    ],
    render: fn(values) {
      let selected = story.get(values, "value")
      let attributes = [
        tabs.label("Feeds"),
        actions.role_attr(story.get(values, "role")),
        case is_controlled(values) {
          True -> tabs.value(selected)
          False -> tabs.default_value(selected)
        },
        case story.get(values, "variant") {
          "pills" -> tabs.pills()
          _ -> attribute.none()
        },
        case story.get(values, "orientation") {
          "vertical" -> tabs.vertical()
          _ -> attribute.none()
        },
        case story.get(values, "activation") {
          "manual" -> tabs.manual()
          _ -> attribute.none()
        },
        case story.is(values, "full") {
          True -> tabs.full_width()
          False -> attribute.none()
        },
        tabs.on_value_change(fn(value) {
          case is_controlled(values) {
            True -> story.Set("value", value)
            False -> story.Log("tabs:change → " <> value)
          }
        }),
        tabs.on_select(fn(value) { story.Log("tabs/list:select → " <> value) }),
      ]
      width(560, [
        case is_view_api(values) {
          True ->
            tabs.view(
              attributes:,
              list: tabs.list(
                [],
                list.map(tab_items, fn(item) {
                  tabs.trigger(name: item.0, attributes: [], children: [
                    html.text(item.1),
                  ])
                }),
              ),
              content: tabs.content(
                [],
                list.map(tab_items, fn(item) {
                  tabs.panel(
                    name: item.0,
                    attributes: [
                      tabs.on_open(fn(name) {
                        story.Log("tabs/panel:open → " <> name)
                      }),
                    ],
                    children: [prose(item.2)],
                  )
                }),
              ),
            )
          False ->
            tabs.tabs(
              attributes,
              list.map(tab_items, fn(item) {
                tabs.tab(value: item.0, label: item.1, content: prose(item.2))
                |> tabs.unread(
                  item.0 == "discover" && story.is(values, "unread"),
                )
              }),
            )
        },
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          ["tabs.label(\"Feeds\")"],
          case is_controlled(values) {
            True -> ["tabs.value(model.feed)"]
            False -> [
              "tabs.default_value("
              <> story.quote(story.get(values, "value"))
              <> ")",
            ]
          },
          story.call("tabs", story.get(values, "variant"), "underline"),
          story.call("tabs", story.get(values, "orientation"), "horizontal"),
          story.call("tabs", story.get(values, "activation"), "automatic"),
          story.when(story.is(values, "full"), "tabs.full_width()"),
          actions.role_code(story.get(values, "role")),
          story.when(
            is_controlled(values),
            "tabs.on_value_change(UserPickedFeed)",
          ),
        ])
      use <- bool.lazy_guard(is_view_api(values), fn() {
        let triggers =
          list.map(tab_items, fn(item) {
            "tabs.trigger(name: "
            <> story.quote(item.0)
            <> ", attributes: [], children: [html.text("
            <> story.quote(item.1)
            <> ")])"
          })
        let panels =
          list.map(tab_items, fn(item) {
            "tabs.panel(name: "
            <> story.quote(item.0)
            <> ", attributes: [], children: "
            <> item.0
            <> "())"
          })
        "tabs.view(\n  attributes: "
        <> story.attrs(items)
        <> ",\n  list: tabs.list([], [\n    "
        <> string.join(triggers, ",\n    ")
        <> ",\n  ]),\n  content: tabs.content([], [\n    "
        <> string.join(panels, ",\n    ")
        <> ",\n  ]),\n)"
      })
      let children =
        list.map(tab_items, fn(item) {
          let line =
            "tabs.tab(value: "
            <> story.quote(item.0)
            <> ", label: "
            <> story.quote(item.1)
            <> ", content: "
            <> item.0
            <> "())"
          case item.0 == "discover" && story.is(values, "unread") {
            True -> line <> "\n    |> tabs.unread(True)"
            False -> line
          }
        })
      "tabs.tabs("
      <> story.attrs(items)
      <> ", [\n  "
      <> string.join(children, ",\n  ")
      <> ",\n])"
    },
  )
}

// TOGGLE ----------------------------------------------------------------------

fn toggle_story() -> Story {
  Story(
    id: "toggle",
    title: "Toggle",
    group: story.Actions,
    summary: "A button that stays pressed (aria-pressed). Ghost at rest; pressed, it takes the accent's soft fill and ink, because a pressed toggle is the decision. toggle.toggle is a plain view function (the Pressed control is its state); toggle.view is lustre_ui's <lustre-ui-toggle> element, controlled with pressed or uncontrolled with default_pressed.",
    origin: "lustre_ui + TypeSafe",
    controls: [
      story.select("api", "API", ["toggle.toggle", "toggle.view (lustre_ui)"]),
      story.select("state", "State (view)", states),
      story.text("label", "Label", "Bold"),
      story.check("pressed", "Pressed", True),
      story.select("variant", "Variant", ["ghost", "soft", "outline"]),
      story.select_default(
        "size",
        "Size",
        ["small", "medium", "large"],
        "medium",
      ),
      story.check("disabled", "Disabled", False),
    ],
    render: fn(values) {
      let pressed = story.is(values, "pressed")
      let look = [
        case story.get(values, "variant") {
          "soft" -> toggle.soft()
          "outline" -> toggle.outline()
          _ -> attribute.none()
        },
        case story.get(values, "size") {
          "small" -> toggle.small()
          "large" -> toggle.large()
          _ -> attribute.none()
        },
        toggle.disabled(story.is(values, "disabled")),
      ]
      use <- bool.lazy_guard(is_view_api(values), fn() {
        html.div([class("pg-row")], [
          toggle.view(
            [
              case is_controlled(values) {
                True -> toggle.pressed(pressed)
                False -> toggle.default_pressed(pressed)
              },
              toggle.on_press(fn(on) {
                case is_controlled(values) {
                  True -> story.Set("pressed", bool_string(on))
                  False -> story.Log("toggle:press → " <> bool_string(on))
                }
              }),
              ..look
            ],
            [html.text(story.get(values, "label"))],
          ),
        ])
      })
      html.div([class("pg-row")], [
        toggle.toggle(
          pressed,
          [
            case story.get(values, "variant") {
              "soft" -> toggle.soft()
              "outline" -> toggle.outline()
              _ -> attribute.none()
            },
            case story.get(values, "size") {
              "small" -> toggle.small()
              "large" -> toggle.large()
              _ -> attribute.none()
            },
            toggle.disabled(story.is(values, "disabled")),
            event.on_click(story.Set("pressed", bool_string(!pressed))),
          ],
          [html.text(story.get(values, "label"))],
        ),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          story.call("toggle", story.get(values, "variant"), "ghost"),
          story.call("toggle", story.get(values, "size"), "medium"),
          story.when(story.is(values, "disabled"), "toggle.disabled(True)"),
        ])
      use <- bool.lazy_guard(is_view_api(values), fn() {
        let state = case is_controlled(values) {
          True -> ["toggle.pressed(model.bold)", "toggle.on_press(UserSetBold)"]
          False -> [
            "toggle.default_pressed("
            <> capital(bool_string(story.is(values, "pressed")))
            <> ")",
          ]
        }
        "toggle.view("
        <> story.attrs(list.append(state, items))
        <> ", [\n  html.text("
        <> story.quote(story.get(values, "label"))
        <> "),\n])"
      })
      let items = list.append(items, ["event.on_click(UserToggledBold)"])
      "toggle.toggle(model.bold, "
      <> story.attrs(items)
      <> ", [\n  html.text("
      <> story.quote(story.get(values, "label"))
      <> "),\n])"
    },
  )
}

// TOGGLE GROUP ----------------------------------------------------------------

const group_items = [
  #("left", "Left"),
  #("center", "Center"),
  #("right", "Right"),
  #("justify", "Justify"),
]

fn toggle_group_story() -> Story {
  Story(
    id: "toggle-group",
    title: "Toggle group",
    group: story.Actions,
    summary: "A segmented control: a 1px frame, 1px rules between items, and the pressed ones in the accent's soft fill. Toggle buttons with aria-pressed in a role=group; one tab stop, arrows move focus, Enter/Space press. Type values (comma-separated) into Pressed, or click and watch it follow.",
    origin: "lustre_ui + TypeSafe",
    controls: [
      story.select("state", "State", states),
      story.select("type", "Type", ["single", "multiple"]),
      story.text("value", "Pressed", "center"),
      story.select("orientation", "Orientation", ["horizontal", "vertical"]),
      story.check("required", "Required", False),
      story.check("loop", "Loop", True),
      story.check("small", "Small", False),
    ],
    render: fn(values) {
      let pressed = split_list(story.get(values, "value"))
      toggle_group.toggle_group(
        [
          toggle_group.label("Text alignment"),
          case story.get(values, "type") {
            "multiple" -> toggle_group.multiple()
            _ -> attribute.none()
          },
          case is_controlled(values) {
            True -> toggle_group.value(pressed)
            False -> toggle_group.default_value(pressed)
          },
          case story.get(values, "orientation") {
            "vertical" -> toggle_group.vertical()
            _ -> attribute.none()
          },
          case story.is(values, "required") {
            True -> toggle_group.required()
            False -> attribute.none()
          },
          case story.is(values, "loop") {
            True -> attribute.none()
            False -> toggle_group.loop(False)
          },
          case story.is(values, "small") {
            True -> toggle_group.small()
            False -> attribute.none()
          },
          toggle_group.on_change(fn(pressed) {
            case is_controlled(values) {
              True -> story.Set("value", string.join(pressed, ", "))
              False -> story.Log("change → " <> list_code(pressed))
            }
          }),
        ],
        list.map(group_items, fn(item) {
          toggle_group.item(value: item.0, label: item.1)
        }),
      )
    },
    code: fn(values) {
      let items =
        list.flatten([
          ["toggle_group.label(\"Text alignment\")"],
          story.call("toggle_group", story.get(values, "type"), "single"),
          case is_controlled(values) {
            True -> ["toggle_group.value(model.alignment)"]
            False -> [
              "toggle_group.default_value("
              <> list_code(split_list(story.get(values, "value")))
              <> ")",
            ]
          },
          story.call(
            "toggle_group",
            story.get(values, "orientation"),
            "horizontal",
          ),
          story.when(story.is(values, "required"), "toggle_group.required()"),
          story.when(!story.is(values, "loop"), "toggle_group.loop(False)"),
          story.when(story.is(values, "small"), "toggle_group.small()"),
          story.when(
            is_controlled(values),
            "toggle_group.on_change(UserAligned)",
          ),
        ])
      let children =
        list.map(group_items, fn(item) {
          "toggle_group.item(value: "
          <> story.quote(item.0)
          <> ", label: "
          <> story.quote(item.1)
          <> ")"
        })
      "toggle_group.toggle_group("
      <> story.attrs(items)
      <> ", [\n  "
      <> string.join(children, ",\n  ")
      <> ",\n])"
    },
  )
}

// TOGGLE GROUP (LUSTRE_UI) ----------------------------------------------------

fn toggle_group_lustre_story() -> Story {
  Story(
    id: "toggle-group-lustre",
    title: "Toggle group (toggle.group)",
    group: story.Actions,
    summary: "lustre_ui's toggle.group: at most one item pressed, its value an Option(String). Items take any content (here an icon and a label) and render through the same segmented toggle_group element.",
    origin: "lustre_ui + TypeSafe",
    controls: [
      story.select("state", "State", states),
      story.select("selected", "Selected", [
        "none", "left", "center", "right", "justify",
      ]),
      story.check("loop", "Loop", True),
    ],
    render: fn(values) {
      let selected = case story.get(values, "selected") {
        "none" -> None
        value -> Some(value)
      }
      toggle.group(
        [
          toggle_group.label("Text alignment"),
          case is_controlled(values) {
            True -> toggle.selected(selected)
            False -> toggle.default_selected(selected)
          },
          toggle.loop(story.is(values, "loop")),
          toggle.on_selected_change(fn(value) {
            let name = option.unwrap(value, "none")
            case is_controlled(values) {
              True -> story.Set("selected", name)
              False -> story.Log("change → " <> name)
            }
          }),
        ],
        list.map(group_items, fn(item) {
          toggle.item(item.0, [], [
            html.span([attribute.aria_hidden(True)], [html.text("¶ ")]),
            html.text(item.1),
          ])
        }),
      )
    },
    code: fn(values) {
      let selected = case story.get(values, "selected") {
        "none" -> "None"
        value -> "Some(" <> story.quote(value) <> ")"
      }
      let items =
        list.flatten([
          ["toggle_group.label(\"Text alignment\")"],
          case is_controlled(values) {
            True -> [
              "toggle.selected(model.alignment)",
              "toggle.on_selected_change(UserAligned)",
            ]
            False -> ["toggle.default_selected(" <> selected <> ")"]
          },
          story.when(!story.is(values, "loop"), "toggle.loop(False)"),
        ])
      let children =
        list.map(group_items, fn(item) {
          "toggle.item("
          <> story.quote(item.0)
          <> ", [], [html.text("
          <> story.quote(item.1)
          <> ")])"
        })
      "toggle.group("
      <> story.attrs(items)
      <> ", [\n  "
      <> string.join(children, ",\n  ")
      <> ",\n])"
    },
  )
}
