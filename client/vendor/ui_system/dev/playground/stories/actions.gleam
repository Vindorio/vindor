import gleam/int
import gleam/list
import gleam/string
import lustre/attribute.{class}
import lustre/element
import lustre/element/html
import lustre/event
import playground/story.{type Story, type Values, Story}
import ui_system/button
import ui_system/role

pub fn stories() -> List(Story) {
  [button_story(), button_matrix()]
}

pub const roles = ["primary", "base", "accent", "success", "warning", "danger"]

pub fn role_attr(name: String) -> attribute.Attribute(msg) {
  case name {
    "base" -> role.base()
    "accent" -> role.accent()
    "success" -> role.success()
    "warning" -> role.warning()
    "danger" -> role.danger()
    _ -> attribute.none()
  }
}

/// `role.x()` for code snippets; nothing for the default role.
pub fn role_code(name: String) -> List(String) {
  case name {
    "primary" | "" -> []
    other -> ["role." <> other <> "()"]
  }
}

fn variant(name: String) {
  case name {
    "soft" -> button.soft()
    "outline" -> button.outline()
    "ghost" -> button.ghost()
    _ -> attribute.none()
  }
}

fn size(name: String) {
  case name {
    "tiny" -> button.tiny()
    "small" -> button.small()
    "large" -> button.large()
    _ -> attribute.none()
  }
}

fn shape(name: String) {
  case name {
    "round" -> button.round()
    "square" -> button.square()
    _ -> attribute.none()
  }
}

fn button_story() -> Story {
  Story(
    id: "button",
    title: "Button",
    group: story.Actions,
    summary: "Colour × variant × size × shape, defined as data rather than per-colour CSS. Hover and press darken the role's solid colour. Focus shows the shared 2px ring. lustre_ui's CSS-variable setters (background, border, radius, …) override one button.",
    origin: "lustre_ui + Bluesky",
    controls: [
      story.text("label", "Label", "Follow"),
      story.select("role", "Role", roles),
      story.select("variant", "Variant", ["solid", "soft", "outline", "ghost"]),
      story.select_default(
        "size",
        "Size",
        ["tiny", "small", "medium", "large"],
        "medium",
      ),
      story.select("shape", "Shape", ["pill", "round", "square"]),
      story.select("extra", "Extra", ["none", "count", "shortcut"]),
      story.range("count", "Count", 0, 150, 3),
      story.text("background", "background(…)", ""),
      story.check("disabled", "Disabled", False),
      story.check("loading", "Loading", False),
    ],
    render: fn(values) {
      html.div([class("pg-row")], [
        button.button(
          attrs(values, [event.on_click(story.Log("clicked"))]),
          contents(values),
        ),
      ])
    },
    code: code,
  )
}

fn attrs(values: Values, extra) {
  [
    role_attr(story.get(values, "role")),
    variant(story.get(values, "variant")),
    size(story.get(values, "size")),
    shape(story.get(values, "shape")),
    button.disabled(story.is(values, "disabled")),
    button.loading(story.is(values, "loading")),
    case story.get(values, "background") {
      "" -> attribute.none()
      value -> button.background(value)
    },
    ..extra
  ]
}

fn contents(values: Values) {
  [
    html.text(story.get(values, "label")),
    case story.get(values, "extra") {
      "count" -> button.count_badge([], story.int(values, "count"))
      "shortcut" -> button.shortcut_badge([], ["⌘", "K"])
      _ -> element.none()
    },
  ]
}

fn code(values: Values) -> String {
  let items =
    list.flatten([
      story.call("button", story.get(values, "variant"), "solid"),
      story.call("button", story.get(values, "size"), "medium"),
      story.call("button", story.get(values, "shape"), "pill"),
      role_code(story.get(values, "role")),
      story.when(story.is(values, "disabled"), "button.disabled(True)"),
      story.when(story.is(values, "loading"), "button.loading(True)"),
      case story.get(values, "background") {
        "" -> []
        value -> ["button.background(" <> story.quote(value) <> ")"]
      },
      ["event.on_click(UserClickedFollow)"],
    ])
  let children = [
    "html.text(" <> story.quote(story.get(values, "label")) <> ")",
    ..case story.get(values, "extra") {
      "count" -> [
        "button.count_badge([], "
        <> int.to_string(story.int(values, "count"))
        <> ")",
      ]
      "shortcut" -> ["button.shortcut_badge([], [\"⌘\", \"K\"])"]
      _ -> []
    }
  ]
  "button.button("
  <> story.attrs(items)
  <> ", [\n  "
  <> string.join(children, ",\n  ")
  <> ",\n])"
}

fn button_matrix() -> Story {
  Story(
    id: "button-matrix",
    title: "Button matrix",
    group: story.Actions,
    summary: "Every role in every variant, to check them side by side in each theme.",
    origin: "Bluesky",
    controls: [
      story.select_default(
        "size",
        "Size",
        ["tiny", "small", "medium", "large"],
        "small",
      ),
    ],
    render: fn(values) {
      html.div([class("pg-matrix")], {
        use v <- list.map(["solid", "soft", "outline", "ghost"])
        html.div([class("pg-row")], [
          html.code([class("pg-matrix-label")], [html.text(v)]),
          ..list.map(roles, fn(r) {
            button.button(
              [role_attr(r), variant(v), size(story.get(values, "size"))],
              [html.text(r)],
            )
          })
        ])
      })
    },
    code: fn(_) {
      "html.div([role.danger()], [\n  button.button([button.soft()], [html.text(\"Remove\")]),\n])"
    },
  )
}
