//// Stories for the feedback batch: alert, breadcrumb, badge, tag, avatar,
//// eyebrow, chip, kbd and the icon gallery.

import gleam/int
import gleam/list
import gleam/string
import lustre/attribute.{class}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import playground/stories/actions.{role_attr, role_code, roles}
import playground/story.{type Story, type Values, Story}
import ui_system/alert
import ui_system/avatar
import ui_system/badge
import ui_system/breadcrumb
import ui_system/chip
import ui_system/eyebrow
import ui_system/icon
import ui_system/kbd
import ui_system/role
import ui_system/tag

pub fn stories() -> List(Story) {
  [
    alert_story(),
    breadcrumb_story(),
    badge_story(),
    tag_story(),
    avatar_story(),
    eyebrow_story(),
    chip_story(),
    kbd_story(),
    icons_story(),
  ]
}

// ALERT -----------------------------------------------------------------------

fn alert_story() -> Story {
  Story(
    id: "alert",
    title: "Alert",
    group: story.Feedback,
    summary: "lustre_ui's alert (indicator, title, content) in Bluesky's admonition style: only the 1px border and the icon take the role's colour; the text stays ink. soft and solid fill it. role=\"alert\" interrupts the screen reader; polite uses role=\"status\". lustre_ui's alert.primary()…danger() set the role too.",
    origin: "lustre_ui + Bluesky",
    controls: [
      story.select_default("role", "Role", roles, "primary"),
      story.select("variant", "Variant", ["outline", "soft", "solid"]),
      story.select("shape", "Shape", ["round", "square", "pill"]),
      story.select("announce", "Announce", ["alert", "polite"]),
      story.check("indicator", "Icon", True),
      story.text("title", "Title", "Your session ends in 5 minutes"),
      story.text(
        "content",
        "Content",
        "Save your draft to keep it. Unsaved changes are lost when you sign out.",
      ),
    ],
    render: fn(values) {
      let constructor = case story.get(values, "announce") {
        "polite" -> alert.polite
        _ -> alert.alert
      }
      html.div(
        [attribute.styles([#("width", "100%"), #("max-width", "520px")])],
        [
          constructor(
            [
              role_attr(story.get(values, "role")),
              alert_variant(story.get(values, "variant")),
              alert_shape(story.get(values, "shape")),
            ],
            alert_children(values),
          ),
        ],
      )
    },
    code: alert_code,
  )
}

fn alert_variant(name: String) {
  case name {
    "soft" -> alert.soft()
    "solid" -> alert.solid()
    _ -> attribute.none()
  }
}

fn alert_shape(name: String) {
  case name {
    "square" -> alert.square()
    "pill" -> alert.pill()
    _ -> attribute.none()
  }
}

fn role_icon(
  role: String,
) -> #(String, fn(List(attribute.Attribute(a))) -> Element(a)) {
  case role {
    "success" -> #("check_circled", icon.check_circled)
    "warning" -> #("exclamation_triangle", icon.exclamation_triangle)
    "danger" -> #("cross_circled", icon.cross_circled)
    "accent" -> #("star_filled", icon.star_filled)
    _ -> #("info_circled", icon.info_circled)
  }
}

fn alert_children(values: Values) -> List(Element(a)) {
  let title = story.get(values, "title")
  let content = story.get(values, "content")
  let #(_, glyph) = role_icon(story.get(values, "role"))
  list.flatten([
    when(story.is(values, "indicator"), alert.indicator(glyph([]))),
    when(title != "", alert.title([], [html.text(title)])),
    when(content != "", alert.content([], [html.text(content)])),
  ])
}

fn when(condition: Bool, element: Element(a)) -> List(Element(a)) {
  case condition {
    True -> [element]
    False -> []
  }
}

fn alert_code(values: Values) -> String {
  let title = story.get(values, "title")
  let content = story.get(values, "content")
  let #(icon_name, _) = role_icon(story.get(values, "role"))
  let items =
    list.flatten([
      story.call("alert", story.get(values, "variant"), "outline"),
      story.call("alert", story.get(values, "shape"), "round"),
      role_code(story.get(values, "role")),
    ])
  let children =
    list.flatten([
      story.when(
        story.is(values, "indicator"),
        "alert.indicator(icon." <> icon_name <> "([]))",
      ),
      story.when(
        title != "",
        "alert.title([], [html.text(" <> story.quote(title) <> ")])",
      ),
      story.when(
        content != "",
        "alert.content([], [html.text(" <> story.quote(content) <> ")])",
      ),
    ])
  let constructor = case story.get(values, "announce") {
    "polite" -> "alert.polite"
    _ -> "alert.alert"
  }
  constructor <> "(" <> story.attrs(items) <> ", " <> children_code(children)
}

/// `[\n  a,\n  b,\n])` for a call's last argument.
fn children_code(children: List(String)) -> String {
  case children {
    [] -> "[])"
    _ -> "[\n  " <> string.join(children, ",\n  ") <> ",\n])"
  }
}

// BREADCRUMB ------------------------------------------------------------------

fn breadcrumb_story() -> Story {
  Story(
    id: "breadcrumb",
    title: "Breadcrumb",
    group: story.Actions,
    summary: "A labelled <nav> with an ordered list of items. The current page has aria-current=\"page\"; separators are hidden from screen readers. Place them yourself, lustre_ui style (chevron, slash, dot), or let the breadcrumb draw one between neighbouring items. The ellipsis is a button that reveals the hidden steps.",
    origin: "lustre_ui",
    controls: [
      story.select("separator", "Separator", ["chevron", "slash", "dot"]),
      story.select("placement", "Separators", ["automatic", "explicit"]),
      story.check("collapsed", "Collapsed", True),
      story.text("current", "Current page", "Breadcrumb"),
    ],
    render: fn(values) {
      let collapsed = story.is(values, "collapsed")
      let kind = story.get(values, "separator")
      let explicit = story.get(values, "placement") == "explicit"
      let items =
        list.flatten([
          [breadcrumb.link([attribute.href("#")], [html.text("Home")])],
          case collapsed {
            True -> [
              breadcrumb.ellipsis(
                [event.on_click(story.Set("collapsed", "false"))],
                "Show 2 more",
              ),
            ]
            False -> [
              breadcrumb.link([attribute.href("#")], [html.text("Library")]),
              breadcrumb.link([attribute.href("#")], [html.text("Components")]),
            ]
          },
          [
            breadcrumb.link([attribute.href("#")], [html.text("Actions")]),
            breadcrumb.current([], [html.text(story.get(values, "current"))]),
          ],
        ])
      html.div([class("pg-row")], [
        case explicit {
          True ->
            breadcrumb.breadcrumb(
              [],
              list.intersperse(items, explicit_separator(kind)),
            )
          False -> breadcrumb.breadcrumb([separators(kind)], items)
        },
      ])
    },
    code: fn(values) {
      let kind = story.get(values, "separator")
      let explicit = story.get(values, "placement") == "explicit"
      let items =
        list.flatten([
          ["breadcrumb.link([attribute.href(\"/\")], [html.text(\"Home\")])"],
          case story.is(values, "collapsed") {
            True -> [
              "breadcrumb.ellipsis([event.on_click(UserExpandedCrumbs)], \"Show 2 more\")",
            ]
            False -> [
              "breadcrumb.link([attribute.href(\"/library\")], [html.text(\"Library\")])",
              "breadcrumb.link([attribute.href(\"/components\")], [html.text(\"Components\")])",
            ]
          },
          [
            "breadcrumb.link([attribute.href(\"/actions\")], [html.text(\"Actions\")])",
            "breadcrumb.current([], [html.text("
              <> story.quote(story.get(values, "current"))
              <> ")])",
          ],
        ])
      case explicit {
        True ->
          "breadcrumb.breadcrumb([], "
          <> children_code(list.intersperse(
            items,
            "breadcrumb." <> kind <> "([])",
          ))
        False ->
          "breadcrumb.breadcrumb("
          <> story.attrs(case kind {
            "chevron" -> []
            _ -> [
              "breadcrumb.separators(breadcrumb." <> capitalise(kind) <> ")",
            ]
          })
          <> ", "
          <> children_code(items)
      }
    },
  )
}

fn separators(name: String) {
  case name {
    "slash" -> breadcrumb.separators(breadcrumb.Slash)
    "dot" -> breadcrumb.separators(breadcrumb.Dot)
    _ -> attribute.none()
  }
}

fn explicit_separator(name: String) {
  case name {
    "slash" -> breadcrumb.slash([])
    "dot" -> breadcrumb.dot([])
    _ -> breadcrumb.chevron([])
  }
}

fn capitalise(name: String) -> String {
  string.capitalise(name)
}

// BADGE -----------------------------------------------------------------------

fn badge_story() -> Story {
  Story(
    id: "badge",
    title: "Badge",
    group: story.DataDisplay,
    summary: "Small status labels and counts: the role's colour × solid, soft or outline × pill, round or square. Counts cap at 99+. The indicator dot can pulse for something live; it is hidden from screen readers, so the text says what it means.",
    origin: "lustre_ui + Bluesky",
    controls: [
      story.select("kind", "Kind", ["label", "count"]),
      story.text("label", "Label", "Live"),
      story.range("count", "Count", 0, 150, 7),
      story.select("role", "Role", roles),
      story.select("variant", "Variant", ["solid", "soft", "outline"]),
      story.select("shape", "Shape", ["pill", "round", "square"]),
      story.select_default(
        "indicator",
        "Indicator",
        ["none", "dot", "live"],
        "live",
      ),
    ],
    render: fn(values) {
      let attrs = [
        role_attr(story.get(values, "role")),
        badge_variant(story.get(values, "variant")),
        badge_shape(story.get(values, "shape")),
      ]
      html.div([class("pg-row")], [
        case story.get(values, "kind") {
          "count" -> badge.count(attrs, story.int(values, "count"))
          _ ->
            badge.badge(attrs, [
              case story.get(values, "indicator") {
                "dot" -> badge.indicator([])
                "live" -> badge.indicator([badge.live()])
                _ -> element.none()
              },
              html.text(story.get(values, "label")),
            ])
        },
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          story.call("badge", story.get(values, "variant"), "solid"),
          story.call("badge", story.get(values, "shape"), "pill"),
          role_code(story.get(values, "role")),
        ])
      case story.get(values, "kind") {
        "count" ->
          "badge.count("
          <> story.attrs(items)
          <> ", "
          <> story.get(values, "count")
          <> ")"
        _ ->
          "badge.badge("
          <> story.attrs(items)
          <> ", "
          <> children_code(
            list.flatten([
              case story.get(values, "indicator") {
                "dot" -> ["badge.indicator([])"]
                "live" -> ["badge.indicator([badge.live()])"]
                _ -> []
              },
              ["html.text(" <> story.quote(story.get(values, "label")) <> ")"],
            ]),
          )
      }
    },
  )
}

fn badge_variant(name: String) {
  case name {
    "soft" -> badge.soft()
    "outline" -> badge.outline()
    _ -> attribute.none()
  }
}

fn badge_shape(name: String) {
  case name {
    "round" -> badge.round()
    "square" -> badge.square()
    _ -> attribute.none()
  }
}

// TAG -------------------------------------------------------------------------

fn tag_story() -> Story {
  Story(
    id: "tag",
    title: "Tag",
    group: story.DataDisplay,
    summary: "TypeSafe's mono labels: 11px mono on the role's tint with a 1px inset ring (lustre_ui's soft, solid and outline variants too). A remove button is labelled \"Remove …\" for screen readers. A selected tag takes the magenta accent, the colour kept for the decision.",
    origin: "TypeSafe",
    controls: [
      story.text("label", "Label", "Probability"),
      story.select_default("role", "Role", roles, "base"),
      story.select("variant", "Variant", ["ring", "soft", "solid", "outline"]),
      story.select("element", "Element", ["span", "button"]),
      story.check("selected", "Selected", False),
      story.check("removable", "Removable", False),
      story.check("large", "Large", False),
    ],
    render: fn(values) {
      let label = story.get(values, "label")
      let selected = story.is(values, "selected")
      let attrs = [
        role_attr(story.get(values, "role")),
        tag_variant(story.get(values, "variant")),
        tag.selected(selected),
        case story.is(values, "large") {
          True -> tag.large()
          False -> attribute.none()
        },
      ]
      let element = case story.is(values, "removable") {
        True ->
          tag.removable(
            attrs,
            [html.text(label)],
            on_remove: story.Log("removed " <> label),
            label: label,
          )
        False ->
          case story.get(values, "element") {
            "button" ->
              tag.of(
                html.button,
                [
                  attribute.type_("button"),
                  attribute.aria_pressed(bool_string(selected)),
                  event.on_click(story.Set("selected", bool_string(!selected))),
                  ..attrs
                ],
                [html.text(label)],
              )
            _ -> tag.tag(attrs, [html.text(label)])
          }
      }
      html.div([class("pg-row")], [element])
    },
    code: fn(values) {
      let label = story.quote(story.get(values, "label"))
      let selected = story.is(values, "selected")
      let items =
        list.flatten([
          story.call("tag", story.get(values, "variant"), "ring"),
          role_code(story.get(values, "role")),
          story.when(selected, "tag.selected(True)"),
          story.when(story.is(values, "large"), "tag.large()"),
        ])
      case story.is(values, "removable"), story.get(values, "element") {
        True, _ ->
          "tag.removable("
          <> story.attrs(items)
          <> ", [html.text("
          <> label
          <> ")],\n  on_remove: UserRemovedTag("
          <> label
          <> "),\n  label: "
          <> label
          <> ",\n)"
        False, "button" ->
          "tag.of(html.button, "
          <> story.attrs([
            "attribute.aria_pressed("
              <> story.quote(bool_string(selected))
              <> ")",
            "event.on_click(UserToggledTag)",
            ..items
          ])
          <> ", [html.text("
          <> label
          <> ")])"
        False, _ ->
          "tag.tag(" <> story.attrs(items) <> ", [html.text(" <> label <> ")])"
      }
    },
  )
}

fn tag_variant(name: String) {
  case name {
    "soft" -> tag.soft()
    "solid" -> tag.solid()
    "outline" -> tag.outline()
    _ -> attribute.none()
  }
}

fn bool_string(value: Bool) -> String {
  case value {
    True -> "true"
    False -> "false"
  }
}

// AVATAR ----------------------------------------------------------------------

/// A made-up picture, so the story works offline.
const picture =
  "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 80 80'%3E%3Cdefs%3E%3ClinearGradient id='g' x1='0' y1='0' x2='1' y2='1'%3E%3Cstop offset='0' stop-color='%23006AFF'/%3E%3Cstop offset='1' stop-color='%23E551BA'/%3E%3C/linearGradient%3E%3C/defs%3E%3Crect width='80' height='80' fill='url(%23g)'/%3E%3Ccircle cx='40' cy='32' r='14' fill='%23fff' fill-opacity='.85'/%3E%3Cpath d='M14 80c2-16 13-24 26-24s24 8 26 24z' fill='%23fff' fill-opacity='.85'/%3E%3C/svg%3E"

fn avatar_story() -> Story {
  Story(
    id: "avatar",
    title: "Avatar",
    group: story.DataDisplay,
    summary: "Bluesky's avatars: circles for people, rounded squares for feeds and bots (8px corners, 3px at 32px and under). Initials on the role's tint show under the picture while it loads or if it fails. A stack overlaps avatars with a ring in the page colour.",
    origin: "Bluesky",
    controls: [
      story.text("name", "Name", "Alice Liddell"),
      story.select("picture", "Picture", ["image", "initials", "broken"]),
      story.select("shape", "Shape", ["person", "feed", "bot"]),
      story.select_default(
        "size",
        "Size",
        ["tiny", "small", "medium", "large", "huge"],
        "medium",
      ),
      story.select("role", "Role", roles),
      story.check("online", "Online dot", False),
      story.check("stack", "Show a stack", False),
    ],
    render: fn(values) {
      let attrs = avatar_attrs(values)
      let name = story.get(values, "name")
      let main = case story.get(values, "picture") {
        "initials" -> avatar.initials(attrs, name: name)
        "broken" -> avatar.avatar(attrs, src: "/missing.png", name: name)
        _ -> avatar.avatar(attrs, src: picture, name: name)
      }
      html.div([class("pg-row")], [
        main,
        case story.is(values, "stack") {
          False -> element.none()
          True ->
            avatar.stack([attribute.aria_label("Followed by 4 people")], [
              avatar.avatar(attrs, src: picture, name: "Ada Lovelace"),
              avatar.initials([role.success(), ..attrs], name: "Grace Hopper"),
              avatar.initials([role.accent(), ..attrs], name: "Barbara Liskov"),
              avatar.initials(
                [role.warning(), ..attrs],
                name: "@hedy.example.com",
              ),
            ])
        },
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          story.call("avatar", story.get(values, "shape"), "person"),
          story.call("avatar", story.get(values, "size"), "medium"),
          role_code(story.get(values, "role")),
          story.when(story.is(values, "online"), "avatar.online(True)"),
        ])
      let name = story.quote(story.get(values, "name"))
      case story.get(values, "picture") {
        "initials" ->
          "avatar.initials(" <> story.attrs(items) <> ", name: " <> name <> ")"
        _ ->
          "avatar.avatar("
          <> story.attrs(items)
          <> ",\n  src: \"/avatars/alice.jpg\",\n  name: "
          <> name
          <> ",\n)"
      }
    },
  )
}

fn avatar_attrs(values: Values) {
  [
    role_attr(story.get(values, "role")),
    case story.get(values, "shape") {
      "feed" -> avatar.feed()
      "bot" -> avatar.bot()
      _ -> attribute.none()
    },
    case story.get(values, "size") {
      "tiny" -> avatar.tiny()
      "small" -> avatar.small()
      "large" -> avatar.large()
      "huge" -> avatar.huge()
      _ -> attribute.none()
    },
    avatar.online(story.is(values, "online")),
  ]
}

// EYEBROW ---------------------------------------------------------------------

fn eyebrow_story() -> Story {
  Story(
    id: "eyebrow",
    title: "Eyebrow",
    group: story.DataDisplay,
    summary: "TypeSafe's uppercase label: 11px, bold, 0.08em tracking, muted. It names a group or sits above a heading. The accent version marks the group that holds the decision.",
    origin: "TypeSafe",
    controls: [
      story.text("text", "Text", "Decision model"),
      story.select("colour", "Colour", ["muted", "accent", "role"]),
      story.select("role", "Role", roles),
    ],
    render: fn(values) {
      html.div(
        [attribute.style("display", "grid"), attribute.style("gap", "4px")],
        [
          eyebrow.eyebrow(
            [
              role_attr(story.get(values, "role")),
              case story.get(values, "colour") {
                "accent" -> eyebrow.accent()
                "role" -> eyebrow.role_colour()
                _ -> attribute.none()
              },
            ],
            [html.text(story.get(values, "text"))],
          ),
          html.h3([attribute.style("margin", "0")], [
            html.text("The classifier answers typed questions"),
          ]),
        ],
      )
    },
    code: fn(values) {
      let items =
        list.flatten([
          case story.get(values, "colour") {
            "accent" -> ["eyebrow.accent()"]
            "role" -> ["eyebrow.role_colour()"]
            _ -> []
          },
          case story.get(values, "colour") {
            "role" -> role_code(story.get(values, "role"))
            _ -> []
          },
        ])
      "eyebrow.eyebrow("
      <> story.attrs(items)
      <> ", [html.text("
      <> story.quote(story.get(values, "text"))
      <> ")])"
    },
  )
}

// CHIP ------------------------------------------------------------------------

fn chip_story() -> Story {
  Story(
    id: "chip",
    title: "Chip",
    group: story.DataDisplay,
    summary: "TypeSafe's inverted ink chip: ink background, page-coloured text, 11px bold uppercase, nearly square. mono keeps the case for type and model names; accent is for the decision.",
    origin: "TypeSafe",
    controls: [
      story.text("text", "Text", "Required"),
      story.select("variant", "Variant", ["ink", "mono", "accent"]),
    ],
    render: fn(values) {
      html.div([class("pg-row")], [
        chip.chip([chip_variant(story.get(values, "variant"))], [
          html.text(story.get(values, "text")),
        ]),
        chip.chip([chip.mono()], [html.text("Classifier.Confidence")]),
        chip.chip([chip.accent()], [html.text("Winner")]),
      ])
    },
    code: fn(values) {
      "chip.chip("
      <> story.attrs(story.call("chip", story.get(values, "variant"), "ink"))
      <> ", [html.text("
      <> story.quote(story.get(values, "text"))
      <> ")])"
    },
  )
}

fn chip_variant(name: String) {
  case name {
    "mono" -> chip.mono()
    "accent" -> chip.accent()
    _ -> attribute.none()
  }
}

// KBD -------------------------------------------------------------------------

fn kbd_story() -> Story {
  Story(
    id: "kbd",
    title: "Kbd",
    group: story.DataDisplay,
    summary: "Keyboard keys in mono with a 1px border and a 1px line beneath. A shortcut nests one <kbd> per key inside an outer <kbd>, as the HTML spec suggests.",
    origin: "Bluesky + TypeSafe",
    controls: [
      story.text("keys", "Keys (space-separated)", "⌘ K"),
      story.select("style", "Style", ["shortcut", "plus", "single"]),
      story.select_default(
        "size",
        "Size",
        ["small", "medium", "large"],
        "medium",
      ),
    ],
    render: fn(values) {
      let keys = split_keys(story.get(values, "keys"))
      let size = case story.get(values, "size") {
        "small" -> kbd.small()
        "large" -> kbd.large()
        _ -> attribute.none()
      }
      html.p([attribute.style("margin", "0")], [
        html.text("Press "),
        case story.get(values, "style") {
          "plus" -> kbd.shortcut_with_plus([size], keys)
          "single" -> kbd.kbd([size], [html.text(string.join(keys, " "))])
          _ -> kbd.shortcut([size], keys)
        },
        html.text(" to search"),
      ])
    },
    code: fn(values) {
      let keys = split_keys(story.get(values, "keys"))
      let items = story.call("kbd", story.get(values, "size"), "medium")
      let key_list =
        "[" <> string.join(list.map(keys, story.quote), ", ") <> "]"
      case story.get(values, "style") {
        "plus" ->
          "kbd.shortcut_with_plus("
          <> story.attrs(items)
          <> ", "
          <> key_list
          <> ")"
        "single" ->
          "kbd.kbd("
          <> story.attrs(items)
          <> ", [html.text("
          <> story.quote(string.join(keys, " "))
          <> ")])"
        _ -> "kbd.shortcut(" <> story.attrs(items) <> ", " <> key_list <> ")"
      }
    },
  )
}

fn split_keys(text: String) -> List(String) {
  text |> string.split(" ") |> list.filter(fn(key) { key != "" })
}

// ICONS -----------------------------------------------------------------------

fn icons_story() -> Story {
  Story(
    id: "icons",
    title: "Icons",
    group: story.DataDisplay,
    summary: "The full Radix Icons set (MIT): 15×15 glyphs in currentColor, 1em square, hidden from screen readers unless wrapped with icon.labelled. Click an icon to log its function name.",
    origin: "Radix Icons",
    controls: [
      story.text("filter", "Filter", ""),
      story.range("size", "Size (px)", 12, 48, 20),
      story.select("role", "Role", ["ink", ..roles]),
    ],
    render: fn(values) {
      let query = string.lowercase(string.trim(story.get(values, "filter")))
      let size = int.to_string(story.int(values, "size")) <> "px"
      let matches = matching_icons(query)
      let colour = case story.get(values, "role") {
        "ink" -> attribute.none()
        _ -> attribute.style("color", "var(--ui-role-ink)")
      }
      html.div([attribute.style("width", "100%")], [
        html.p([class("ui-eyebrow"), attribute.style("margin-bottom", "8px")], [
          html.text(int.to_string(list.length(matches)) <> " icons"),
        ]),
        html.div(
          [
            role_attr(story.get(values, "role")),
            attribute.styles([
              #("display", "grid"),
              #(
                "grid-template-columns",
                "repeat(auto-fill, minmax(104px, 1fr))",
              ),
              #("gap", "4px"),
              #("max-height", "520px"),
              #("overflow-y", "auto"),
            ]),
          ],
          list.map(matches, fn(pair) {
            let #(name, glyph) = pair
            html.button(
              [
                attribute.type_("button"),
                attribute.title("icon." <> name),
                event.on_click(story.Log("icon." <> name)),
                attribute.styles([
                  #("display", "grid"),
                  #("justify-items", "center"),
                  #("gap", "6px"),
                  #("padding", "10px 4px"),
                  #("border", "1px solid var(--ui-border)"),
                  #("border-radius", "var(--ui-radius-sm)"),
                  #("background", "var(--ui-surface)"),
                  #("color", "var(--ui-ink)"),
                  #("cursor", "pointer"),
                ]),
              ],
              [
                html.span([colour], [glyph([icon.sized(size)])]),
                html.span(
                  [
                    attribute.styles([
                      #("font-family", "var(--ui-font-mono)"),
                      #("font-size", "var(--ui-text-2xs)"),
                      #("color", "var(--ui-muted)"),
                      #("max-width", "100%"),
                      #("overflow", "hidden"),
                      #("text-overflow", "ellipsis"),
                      #("white-space", "nowrap"),
                    ]),
                  ],
                  [html.text(name)],
                ),
              ],
            )
          }),
        ),
      ])
    },
    code: fn(values) {
      let query = string.lowercase(string.trim(story.get(values, "filter")))
      let size = int.to_string(story.int(values, "size")) <> "px"
      let name = case matching_icons(query) {
        [#(name, _), ..] -> name
        [] -> "magnifying_glass"
      }
      "icon." <> name <> "([icon.sized(" <> story.quote(size) <> ")])"
    },
  )
}

fn matching_icons(
  query: String,
) -> List(#(String, fn(List(attribute.Attribute(a))) -> Element(a))) {
  let query = string.replace(query, "-", "_") |> string.replace(" ", "_")
  icon.all()
  |> list.filter(fn(pair) { query == "" || string.contains(pair.0, query) })
}
