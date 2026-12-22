import gleam/int
import gleam/list
import gleam/string
import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/svg
import lustre/event
import playground/stories/actions.{role_attr, role_code, roles}
import playground/story.{type Story, type Values, Story}
import ui_system/button
import ui_system/checkbox
import ui_system/field
import ui_system/fieldset
import ui_system/input
import ui_system/radio
import ui_system/select
import ui_system/slider
import ui_system/switch
import ui_system/textarea

pub fn stories() -> List(Story) {
  [
    input_story(),
    textarea_story(),
    field_story(),
    checkbox_story(),
    radio_story(),
    switch_story(),
    slider_story(),
    select_story(),
    fieldset_story(),
    sign_up_story(),
  ]
}

// SHARED ----------------------------------------------------------------------

/// A column the width of a typical form, so full-width fields look right.
fn column(children: List(Element(msg))) -> Element(msg) {
  html.div(
    [
      attribute.styles([
        #("display", "grid"),
        #("gap", "var(--ui-space-lg)"),
        #("width", "100%"),
        #("max-width", "380px"),
      ]),
    ],
    children,
  )
}

fn input_size(name: String) -> Attribute(msg) {
  case name {
    "small" -> input.small()
    "large" -> input.large()
    _ -> attribute.none()
  }
}

fn size_code(module: String, name: String) -> List(String) {
  story.call(module, name, "medium")
}

fn search_icon() -> Element(msg) {
  svg.svg(
    [
      attribute("viewBox", "0 0 24 24"),
      attribute("fill", "none"),
      attribute("stroke", "currentColor"),
      attribute("stroke-width", "2"),
      attribute("stroke-linecap", "round"),
      attribute.aria_hidden(True),
    ],
    [
      svg.circle([
        attribute("cx", "11"),
        attribute("cy", "11"),
        attribute("r", "7"),
      ]),
      svg.path([attribute("d", "m20 20-3.5-3.5")]),
    ],
  )
}

fn set_bool(key: String) -> fn(Bool) -> story.Event {
  fn(checked) {
    story.Set(key, case checked {
      True -> "true"
      False -> "false"
    })
  }
}

// INPUT -----------------------------------------------------------------------

fn input_story() -> Story {
  Story(
    id: "input",
    title: "Input",
    group: story.Forms,
    summary: "A native text input in Bluesky's TextField look: filled, borderless until hovered, tinted blue on focus with the shared ring. Wrap it in a container for icons, prefixes and buttons; the leading icon follows the focus colour.",
    origin: "lustre_ui + Bluesky",
    controls: [
      story.text("value", "Value", ""),
      story.text("placeholder", "Placeholder", "Search posts"),
      story.select("type", "Type", [
        "text",
        "email",
        "password",
        "url",
        "search",
      ]),
      story.select_default(
        "size",
        "Size",
        ["small", "medium", "large"],
        "medium",
      ),
      story.select("adornment", "Adornment", [
        "none",
        "icon",
        "prefix",
        "button",
      ]),
      story.check("invalid", "Invalid", False),
      story.check("disabled", "Disabled", False),
    ],
    render: fn(values) {
      let adornment = story.get(values, "adornment")
      let field_attrs = [
        attribute.type_(story.get(values, "type")),
        attribute.placeholder(story.get(values, "placeholder")),
        attribute.value(story.get(values, "value")),
        attribute.aria_label("Example input"),
        attribute.disabled(story.is(values, "disabled")),
        input.invalid(story.is(values, "invalid")),
        event.on_input(story.Set("value", _)),
        event.on_change(fn(value) { story.Log("change: " <> value) }),
      ]
      let size = input_size(story.get(values, "size"))
      column([
        case adornment {
          "none" -> input.input([size, ..field_attrs])
          _ ->
            input.container([size], [
              case adornment {
                "icon" -> input.leading([], [search_icon()])
                "prefix" -> input.leading([], [html.text("https://")])
                _ -> element.none()
              },
              input.input(field_attrs),
              case adornment {
                "button" ->
                  input.trailing([], [
                    button.button(
                      [
                        button.ghost(),
                        button.small(),
                        event.on_click(story.Set("value", "")),
                      ],
                      [html.text("Clear")],
                    ),
                  ])
                _ -> element.none()
              },
            ])
        },
      ])
    },
    code: input_code,
  )
}

fn input_code(values: Values) -> String {
  let adornment = story.get(values, "adornment")
  let size = size_code("input", story.get(values, "size"))
  let field_attrs =
    list.flatten([
      case story.get(values, "type") {
        "text" -> []
        other -> ["attribute.type_(" <> story.quote(other) <> ")"]
      },
      [
        "attribute.placeholder("
        <> story.quote(story.get(values, "placeholder"))
        <> ")",
      ],
      ["attribute.value(model.query)"],
      story.when(story.is(values, "invalid"), "input.invalid(True)"),
      story.when(story.is(values, "disabled"), "attribute.disabled(True)"),
      ["event.on_input(UserTyped)"],
    ])
  case adornment {
    "none" ->
      "input.input(" <> story.attrs(list.append(size, field_attrs)) <> ")"
    _ -> {
      let lines =
        list.flatten([
          case adornment {
            "icon" -> ["  input.leading([], [search_icon]),"]
            "prefix" -> ["  input.leading([], [html.text(\"https://\")]),"]
            _ -> []
          },
          [
            "  input.input("
            <> string.replace(story.attrs(field_attrs), "\n", "\n  ")
            <> "),",
          ],
          case adornment {
            "button" -> [
              "  input.trailing([], [",
              "    button.button([button.ghost(), button.small(), event.on_click(UserClearedQuery)], [",
              "      html.text(\"Clear\"),",
              "    ]),",
              "  ]),",
            ]
            _ -> []
          },
        ])
      "input.container("
      <> story.attrs(size)
      <> ", [\n"
      <> string.join(lines, "\n")
      <> "\n])"
    }
  }
}

// TEXTAREA --------------------------------------------------------------------

fn textarea_story() -> Story {
  Story(
    id: "textarea",
    title: "Textarea",
    group: story.Forms,
    summary: "Multi-line text with the input's look. Auto-grow uses CSS field-sizing: content between a minimum and maximum number of lines; browsers without it keep the rows height and a resize handle.",
    origin: "lustre_ui + Bluesky",
    controls: [
      story.text("value", "Value", ""),
      story.text("placeholder", "Placeholder", "What's up?"),
      #(story.Range("rows", "Rows", 1, 10, 1), "3"),
      story.check("auto", "Auto-grow", True),
      story.select_default(
        "size",
        "Size",
        ["small", "medium", "large"],
        "medium",
      ),
      story.check("invalid", "Invalid", False),
      story.check("disabled", "Disabled", False),
    ],
    render: fn(values) {
      let grows = story.is(values, "auto")
      let rows = story.int(values, "rows")
      column([
        textarea.textarea(
          [
            input_size(story.get(values, "size")),
            case grows {
              True -> textarea.auto_grow()
              False -> attribute.none()
            },
            case grows {
              True -> textarea.min_rows(rows)
              False -> attribute.none()
            },
            textarea.rows(rows),
            attribute.placeholder(story.get(values, "placeholder")),
            attribute.aria_label("Post text"),
            attribute.disabled(story.is(values, "disabled")),
            textarea.invalid(story.is(values, "invalid")),
            event.on_input(story.Set("value", _)),
          ],
          story.get(values, "value"),
        ),
      ])
    },
    code: fn(values) {
      let rows = int.to_string(story.int(values, "rows"))
      let items =
        list.flatten([
          size_code("textarea", story.get(values, "size")),
          case story.is(values, "auto") {
            True -> [
              "textarea.auto_grow()",
              "textarea.min_rows(" <> rows <> ")",
            ]
            False -> []
          },
          ["textarea.rows(" <> rows <> ")"],
          [
            "attribute.placeholder("
            <> story.quote(story.get(values, "placeholder"))
            <> ")",
          ],
          story.when(story.is(values, "invalid"), "textarea.invalid(True)"),
          story.when(story.is(values, "disabled"), "attribute.disabled(True)"),
          ["event.on_input(UserTypedPost)"],
        ])
      "textarea.textarea(" <> story.attrs(items) <> ", model.post)"
    },
  )
}

// FIELD -----------------------------------------------------------------------

fn field_story() -> Story {
  Story(
    id: "field",
    title: "Field",
    group: story.Forms,
    summary: "wired: label, control, help text and error message, tied together with ids (the label's for, aria-describedby for help and error, aria-invalid and aria-errormessage while there is an error); stacked or horizontal, the label can be an eyebrow. lustre_ui: field(label, input, message), a <label> around the input with one message, aligned and coloured by the role.",
    origin: "lustre_ui + Bluesky + TypeSafe",
    controls: [
      story.select("api", "API", ["wired", "lustre_ui"]),
      story.text("label", "Label", "Handle"),
      story.text("help", "Help", "Your handle is your address on the network."),
      story.text("error", "Error", ""),
      story.text("value", "Value", "alice.example.social"),
      story.select("control", "Control", ["input", "textarea", "select"]),
      story.select("layout", "Layout", ["vertical", "horizontal"]),
      story.select("label_style", "Label style", ["normal", "eyebrow"]),
      story.check("required", "Required", True),
      story.select("tone", "Colour (lustre_ui)", tones),
      story.select("message_align", "Message (lustre_ui)", [
        "start",
        "centre",
        "end",
      ]),
    ],
    render: fn(values) {
      let required = story.is(values, "required")
      let value = story.get(values, "value")
      let error = story.get(values, "error")
      html.div(
        [
          attribute.style("width", "100%"),
          attribute.style("max-width", "520px"),
        ],
        [
          case story.get(values, "api") {
            "lustre_ui" -> lustre_ui_field(values)
            _ -> wired_field(values, required, value, error)
          },
        ],
      )
    },
    code: field_code,
  )
}

const tones = [
  "none",
  "error",
  "warning",
  "success",
  "info",
  "primary",
  "greyscale",
]

fn tone(name: String) -> attribute.Attribute(msg) {
  case name {
    "error" -> field.error()
    "warning" -> field.warning()
    "success" -> field.success()
    "info" -> field.info()
    "primary" -> field.primary()
    "greyscale" -> field.greyscale()
    _ -> attribute.none()
  }
}

fn message_align(name: String) -> attribute.Attribute(msg) {
  case name {
    "centre" -> field.message_centre()
    "end" -> field.message_end()
    _ -> attribute.none()
  }
}

/// The help text, or the error when there is one.
fn lustre_ui_message(values: Values) -> String {
  case string.trim(story.get(values, "error")) {
    "" -> story.get(values, "help")
    _ -> story.get(values, "error")
  }
}

fn lustre_ui_field(values: Values) -> Element(story.Event) {
  field.field(
    [
      tone(story.get(values, "tone")),
      message_align(story.get(values, "message_align")),
    ],
    [html.text(story.get(values, "label"))],
    input.input([
      attribute.value(story.get(values, "value")),
      attribute.required(story.is(values, "required")),
      input.invalid(story.get(values, "tone") == "error"),
      event.on_input(story.Set("value", _)),
    ]),
    text_or_nothing(lustre_ui_message(values)),
  )
}

fn wired_field(
  values: Values,
  required: Bool,
  value: String,
  error: String,
) -> Element(story.Event) {
  field.wired(
    [
      case required {
        True -> field.required()
        False -> attribute.none()
      },
      case story.get(values, "layout") {
        "horizontal" -> field.horizontal()
        _ -> attribute.none()
      },
      case story.get(values, "label_style") {
        "eyebrow" -> field.eyebrow()
        _ -> attribute.none()
      },
    ],
    id: "story-field",
    label: [html.text(story.get(values, "label"))],
    help: text_or_nothing(story.get(values, "help")),
    error: text_or_nothing(error),
    control: fn(wiring) {
      let common = [attribute.required(required), ..wiring]
      let on_input = event.on_input(story.Set("value", _))
      case story.get(values, "control") {
        "textarea" ->
          textarea.textarea(
            [textarea.auto_grow(), textarea.min_rows(2), on_input, ..common],
            value,
          )
        "select" ->
          select.select([event.on_change(story.Set("value", _)), ..common], [
            select.placeholder("Pick a server"),
            select.option(
              "example.social",
              "example.social",
              selected: value == "example.social",
            ),
            select.option(
              "eurosky.social",
              "eurosky.social",
              selected: value == "eurosky.social",
            ),
            select.option(
              "self-hosted",
              "Self-hosted",
              selected: value == "self-hosted",
            ),
          ])
        _ -> input.input([attribute.value(value), on_input, ..common])
      }
    },
  )
}

fn text_or_nothing(text: String) -> List(Element(msg)) {
  case string.trim(text) {
    "" -> []
    _ -> [html.text(text)]
  }
}

fn field_code(values: Values) -> String {
  case story.get(values, "api") {
    "lustre_ui" -> lustre_ui_field_code(values)
    _ -> wired_field_code(values)
  }
}

fn lustre_ui_field_code(values: Values) -> String {
  let attrs =
    list.flatten([
      story.call("field", story.get(values, "tone"), "none"),
      story.call(
        "field",
        "message_" <> story.get(values, "message_align"),
        "message_start",
      ),
    ])
  let message = case string.trim(lustre_ui_message(values)) {
    "" -> "[]"
    text -> "[html.text(" <> story.quote(text) <> ")]"
  }
  string.join(
    [
      "field.field(",
      "  " <> story.attrs(attrs) <> ",",
      "  [html.text(" <> story.quote(story.get(values, "label")) <> ")],",
      "  input.input([attribute.value(model.value), event.on_input(UserTyped)]),",
      "  " <> message <> ",",
      ")",
    ],
    "\n",
  )
}

fn wired_field_code(values: Values) -> String {
  let text_list = fn(text) {
    case string.trim(text) {
      "" -> "[]"
      _ -> "[html.text(" <> story.quote(text) <> ")]"
    }
  }
  let attrs =
    list.flatten([
      story.when(story.is(values, "required"), "field.required()"),
      story.when(
        story.get(values, "layout") == "horizontal",
        "field.horizontal()",
      ),
      story.when(
        story.get(values, "label_style") == "eyebrow",
        "field.eyebrow()",
      ),
    ])
  let control = case story.get(values, "control") {
    "textarea" ->
      "textarea.textarea([textarea.auto_grow(), event.on_input(UserTyped), ..wiring], model.value)"
    "select" ->
      "select.select([event.on_change(UserPicked), ..wiring], options)"
    _ ->
      "input.input([attribute.value(model.value), event.on_input(UserTyped), ..wiring])"
  }
  string.join(
    [
      "field.wired(",
      "  " <> story.attrs(attrs) <> ",",
      "  id: \"handle\",",
      "  label: " <> text_list(story.get(values, "label")) <> ",",
      "  help: " <> text_list(story.get(values, "help")) <> ",",
      "  error: " <> text_list(story.get(values, "error")) <> ",",
      "  control: fn(wiring) {",
      "    " <> control,
      "  },",
      ")",
    ],
    "\n",
  )
}

// CHECKBOX --------------------------------------------------------------------

fn checkbox_story() -> Story {
  Story(
    id: "checkbox",
    title: "Checkbox",
    group: story.Forms,
    summary: "A native checkbox drawn in Bluesky's style: 6px corners (0 in square mode), the role's solid colour when checked, a dash when indeterminate. It stays a real input, so Space toggles it and forms submit it.",
    origin: "lustre_ui + Bluesky",
    controls: [
      story.text("label", "Label", "Show replies from people I follow"),
      story.select("state", "State", ["unchecked", "checked", "indeterminate"]),
      story.select("role", "Role", roles),
      story.select_default(
        "size",
        "Size",
        ["small", "medium", "large"],
        "medium",
      ),
      story.check("invalid", "Invalid", False),
      story.check("disabled", "Disabled", False),
    ],
    render: fn(values) {
      let state = story.get(values, "state")
      html.div([class("pg-row"), role_attr(story.get(values, "role"))], [
        checkbox.with_label(
          [
            attribute.checked(state == "checked"),
            checkbox.indeterminate(state == "indeterminate"),
            case story.get(values, "size") {
              "small" -> checkbox.small()
              "large" -> checkbox.large()
              _ -> attribute.none()
            },
            checkbox.invalid(story.is(values, "invalid")),
            attribute.disabled(story.is(values, "disabled")),
            event.on_check(fn(checked) {
              story.Set("state", case checked {
                True -> "checked"
                False -> "unchecked"
              })
            }),
          ],
          [html.text(story.get(values, "label"))],
        ),
      ])
    },
    code: fn(values) {
      let state = story.get(values, "state")
      let items =
        list.flatten([
          ["attribute.checked(model.show_replies)"],
          story.when(state == "indeterminate", "checkbox.indeterminate(True)"),
          size_code("checkbox", story.get(values, "size")),
          role_code(story.get(values, "role")),
          story.when(story.is(values, "invalid"), "checkbox.invalid(True)"),
          story.when(story.is(values, "disabled"), "attribute.disabled(True)"),
          ["event.on_check(UserToggledReplies)"],
        ])
      "checkbox.with_label("
      <> story.attrs(items)
      <> ", [\n  html.text("
      <> story.quote(story.get(values, "label"))
      <> "),\n])"
    },
  )
}

// RADIO -----------------------------------------------------------------------

const reply_options = [
  #("everyone", "Everyone", "Anyone on the network can reply."),
  #("following", "People you follow", "Only accounts you follow can reply."),
  #("nobody", "Nobody", "Replies are turned off for this post."),
]

fn radio_story() -> Story {
  Story(
    id: "radio",
    title: "Radio",
    group: story.Forms,
    summary: "Native radios in a role=radiogroup; arrow keys move between them. Plain labels, Bluesky's clickable pill rows (fill on hover, role soft when selected) or bordered cards with a description.",
    origin: "lustre_ui + Bluesky",
    controls: [
      story.select("variant", "Variant", ["plain", "row", "card"]),
      story.select("value", "Selected", ["everyone", "following", "nobody"]),
      story.select("role", "Role", roles),
      story.check("horizontal", "Horizontal", False),
      story.check("invalid", "Invalid", False),
      story.check("disabled", "Disabled", False),
    ],
    render: fn(values) {
      let selected = story.get(values, "value")
      let variant = story.get(values, "variant")
      column([
        radio.group(
          "Who can reply",
          [
            role_attr(story.get(values, "role")),
            case story.is(values, "horizontal") {
              True -> radio.horizontal()
              False -> attribute.none()
            },
          ],
          list.map(reply_options, fn(option) {
            let #(value, label, description) = option
            let attrs = [
              attribute.name("story-reply"),
              attribute.value(value),
              attribute.checked(value == selected),
              radio.invalid(story.is(values, "invalid")),
              attribute.disabled(story.is(values, "disabled")),
              event.on_change(story.Set("value", _)),
            ]
            case variant {
              "row" -> radio.row(attrs, [html.text(label)])
              "card" ->
                radio.card(attrs, [html.text(label)], [html.text(description)])
              _ -> radio.with_label(attrs, [html.text(label)])
            }
          }),
        ),
      ])
    },
    code: fn(values) {
      let group_attrs =
        list.flatten([
          role_code(story.get(values, "role")),
          story.when(story.is(values, "horizontal"), "radio.horizontal()"),
        ])
      let item = case story.get(values, "variant") {
        "row" -> "radio.row(attrs, [html.text(label)])"
        "card" ->
          "radio.card(attrs, [html.text(label)], [html.text(description)])"
        _ -> "radio.with_label(attrs, [html.text(label)])"
      }
      let attrs =
        list.flatten([
          [
            "attribute.name(\"reply\")",
            "attribute.value(value)",
            "attribute.checked(value == model.reply)",
          ],
          story.when(story.is(values, "invalid"), "radio.invalid(True)"),
          story.when(story.is(values, "disabled"), "attribute.disabled(True)"),
          ["event.on_change(UserPickedReply)"],
        ])
      string.join(
        [
          "radio.group(\"Who can reply\", " <> story.attrs(group_attrs) <> ", {",
          "  use #(value, label, description) <- list.map(reply_options)",
          "  let attrs = [",
          "    " <> string.join(attrs, ",\n    ") <> ",",
          "  ]",
          "  " <> item,
          "})",
        ],
        "\n",
      )
    },
  )
}

// SWITCH ----------------------------------------------------------------------

fn switch_story() -> Story {
  Story(
    id: "switch",
    title: "Switch",
    group: story.Forms,
    summary: "Bluesky's 48×28 switch: a checkbox with role=switch, so screen readers say on and off. The knob slides in the fast state duration; on is the role's solid colour. The preview is controlled: toggling it updates the Checked control.",
    origin: "Bluesky",
    controls: [
      story.text("label", "Label", "Autoplay videos and GIFs"),
      story.check("checked", "Checked", True),
      story.select("role", "Role", roles),
      story.select_default("size", "Size", ["small", "medium"], "medium"),
      story.check("disabled", "Disabled", False),
    ],
    render: fn(values) {
      column([
        html.div([role_attr(story.get(values, "role"))], [
          switch.with_label(
            [
              attribute.checked(story.is(values, "checked")),
              case story.get(values, "size") {
                "small" -> switch.small()
                _ -> attribute.none()
              },
              attribute.disabled(story.is(values, "disabled")),
              event.on_check(set_bool("checked")),
            ],
            [html.text(story.get(values, "label"))],
          ),
        ]),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          ["attribute.checked(model.autoplay)"],
          size_code("switch", story.get(values, "size")),
          role_code(story.get(values, "role")),
          story.when(story.is(values, "disabled"), "attribute.disabled(True)"),
          ["event.on_check(UserToggledAutoplay)"],
        ])
      "switch.with_label("
      <> story.attrs(items)
      <> ", [\n  html.text("
      <> story.quote(story.get(values, "label"))
      <> "),\n])"
    },
  )
}

// SLIDER ----------------------------------------------------------------------

fn slider_story() -> Story {
  Story(
    id: "slider",
    title: "Slider",
    group: story.Forms,
    summary: "A native range input, TypeSafe style: 8px track, 20px round thumb, the part before the thumb filled in the role's colour from a --fill custom property set from the value. Optional tick labels line up with the thumb's positions.",
    origin: "lustre_ui + TypeSafe",
    controls: [
      #(story.Range("value", "Value", 0, 100, 1), "40"),
      story.select("step", "Step", ["1", "5", "10", "25"]),
      story.check("ticks", "Tick labels", True),
      story.select("role", "Role", roles),
      story.check("disabled", "Disabled", False),
    ],
    render: fn(values) {
      let value = story.int(values, "value")
      let step = story.int(values, "step")
      let attrs = [
        slider.min(0),
        slider.max(100),
        slider.step(step),
        slider.value(value),
        slider.fill(value, min: 0, max: 100),
        attribute.aria_label("Confidence threshold"),
        attribute.disabled(story.is(values, "disabled")),
        event.on_input(story.Set("value", _)),
      ]
      column([
        html.div([role_attr(story.get(values, "role"))], [
          case story.is(values, "ticks") {
            True -> slider.with_ticks(attrs, ["0", "25", "50", "75", "100"])
            False -> slider.slider(attrs)
          },
        ]),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          [
            "slider.min(0)",
            "slider.max(100)",
          ],
          story.when(
            story.get(values, "step") != "1",
            "slider.step(" <> story.get(values, "step") <> ")",
          ),
          [
            "slider.value(model.threshold)",
            "slider.fill(model.threshold, min: 0, max: 100)",
            "attribute.aria_label(\"Confidence threshold\")",
          ],
          role_code(story.get(values, "role")),
          story.when(story.is(values, "disabled"), "attribute.disabled(True)"),
          ["event.on_input(UserMovedThreshold)"],
        ])
      case story.is(values, "ticks") {
        True ->
          "slider.with_ticks("
          <> story.attrs(items)
          <> ", [\"0\", \"25\", \"50\", \"75\", \"100\"])"
        False -> "slider.slider(" <> story.attrs(items) <> ")"
      }
    },
  )
}

// SELECT ----------------------------------------------------------------------

const languages = [
  #("en", "English"),
  #("ja", "日本語"),
  #("pt", "Português"),
  #("de", "Deutsch"),
]

fn select_story() -> Story {
  Story(
    id: "select",
    title: "Select",
    group: story.Forms,
    summary: "A native select with the input's look and a chevron that follows the focus colour. The browser's own list opens, so it works everywhere; a disabled placeholder option prompts for a choice.",
    origin: "lustre_ui + Bluesky",
    controls: [
      story.select("value", "Selected", ["none", "en", "ja", "pt", "de"]),
      story.check("placeholder", "Placeholder", True),
      story.select_default(
        "size",
        "Size",
        ["small", "medium", "large"],
        "medium",
      ),
      story.check("invalid", "Invalid", False),
      story.check("disabled", "Disabled", False),
    ],
    render: fn(values) {
      let selected = story.get(values, "value")
      column([
        select.select(
          [
            input_size(story.get(values, "size")),
            attribute.aria_label("Primary language"),
            select.invalid(story.is(values, "invalid")),
            attribute.disabled(story.is(values, "disabled")),
            event.on_change(story.Set("value", _)),
          ],
          [
            case story.is(values, "placeholder") {
              True -> select.placeholder("Primary language")
              False -> element.none()
            },
            ..list.map(languages, fn(language) {
              select.option(
                language.0,
                language.1,
                selected: language.0 == selected,
              )
            })
          ],
        ),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          size_code("select", story.get(values, "size")),
          story.when(story.is(values, "invalid"), "select.invalid(True)"),
          story.when(story.is(values, "disabled"), "attribute.disabled(True)"),
          ["event.on_change(UserPickedLanguage)"],
        ])
      let options =
        list.flatten([
          story.when(
            story.is(values, "placeholder"),
            "select.placeholder(\"Primary language\")",
          ),
          list.map(languages, fn(language) {
            "select.option("
            <> story.quote(language.0)
            <> ", "
            <> story.quote(language.1)
            <> ", selected: model.language == "
            <> story.quote(language.0)
            <> ")"
          }),
        ])
      "select.select("
      <> story.attrs(items)
      <> ", [\n  "
      <> string.join(options, ",\n  ")
      <> ",\n])"
    },
  )
}

// FIELDSET --------------------------------------------------------------------

const notification_kinds = ["Likes", "Reposts", "Replies", "Mentions", "Follows"]

fn fieldset_story() -> Story {
  Story(
    id: "fieldset",
    title: "Fieldset",
    group: story.Forms,
    summary: "Groups related controls under an eyebrow legend that screen readers read with each control. Disabling the fieldset disables everything inside.",
    origin: "lustre_ui + TypeSafe",
    controls: [
      story.text("legend", "Legend", "Notify me about"),
      story.check("bordered", "Bordered", True),
      story.check("horizontal", "Horizontal", False),
      story.check("disabled", "Disabled", False),
    ],
    render: fn(values) {
      html.div(
        [
          attribute.style("width", "100%"),
          attribute.style("max-width", "520px"),
        ],
        [
          fieldset.fieldset(
            [
              case story.is(values, "bordered") {
                True -> fieldset.bordered()
                False -> attribute.none()
              },
              case story.is(values, "horizontal") {
                True -> fieldset.horizontal()
                False -> attribute.none()
              },
              attribute.disabled(story.is(values, "disabled")),
            ],
            [html.text(story.get(values, "legend"))],
            list.map(notification_kinds, fn(kind) {
              let key = "n-" <> string.lowercase(kind)
              checkbox.with_label(
                [
                  attribute.checked(story.get(values, key) != "false"),
                  event.on_check(set_bool(key)),
                ],
                [html.text(kind)],
              )
            }),
          ),
        ],
      )
    },
    code: fn(values) {
      let items =
        list.flatten([
          story.when(story.is(values, "bordered"), "fieldset.bordered()"),
          story.when(story.is(values, "horizontal"), "fieldset.horizontal()"),
          story.when(story.is(values, "disabled"), "attribute.disabled(True)"),
        ])
      "fieldset.fieldset("
      <> story.attrs(items)
      <> ", [html.text("
      <> story.quote(story.get(values, "legend"))
      <> ")], [\n  checkbox.with_label([..], [html.text(\"Likes\")]),\n  checkbox.with_label([..], [html.text(\"Reposts\")]),\n  // …\n])"
    },
  )
}

// SIGN-UP FORM ----------------------------------------------------------------

fn sign_up_story() -> Story {
  Story(
    id: "sign-up-form",
    title: "Sign-up form",
    group: story.Forms,
    summary: "Field, input, select, checkbox, switch and button together in a real <form>. Errors appear as you type (an email without @, a password under 8 characters); submitting logs the form data.",
    origin: "Bluesky + TypeSafe",
    controls: [
      story.select("role", "Role", roles),
      story.select_default(
        "size",
        "Size",
        ["small", "medium", "large"],
        "large",
      ),
      story.check("eyebrow", "Eyebrow labels", False),
    ],
    render: sign_up_render,
    code: sign_up_code,
  )
}

fn sign_up_code(values: Values) -> String {
  let size = size_code("input", story.get(values, "size"))
  let form_attrs =
    list.append(role_code(story.get(values, "role")), [
      "event.on_submit(UserSubmittedSignUp)",
    ])
  let field_attrs = [
    "field.required()",
    ..story.when(story.is(values, "eyebrow"), "field.eyebrow()")
  ]
  let input_lines =
    list.flatten([
      size,
      ["attribute.type_(\"email\")", "attribute.name(\"email\")"],
    ])
    |> list.map(fn(line) { "        " <> line <> ",\n" })
    |> string.concat
  let button_attrs =
    list.flatten([
      story.call("button", story.get(values, "size"), "medium"),
      ["button.full_width()"],
    ])
  [
    "html.form(" <> story.attrs(form_attrs) <> ", [",
    "  field.wired(" <> story.attrs(field_attrs) <> ",",
    "    id: \"email\",",
    "    label: [html.text(\"Email\")],",
    "    help: [],",
    "    error: email_error(model.email),",
    "    control: fn(wiring) {",
    "      input.input([\n" <> input_lines <> "        ..wiring\n      ])",
    "    },",
    "  ),",
    "  // hosting provider, password and handle fields alike",
    "  checkbox.with_label(",
    "    [attribute.name(\"terms\"), attribute.required(True)],",
    "    [html.text(\"I accept the terms of service\")],",
    "  ),",
    "  switch.with_label([attribute.name(\"news\")], [",
    "    html.text(\"Product news by email\"),",
    "  ]),",
    "  button.submit(" <> story.attrs(button_attrs) <> ", [",
    "    html.text(\"Create account\"),",
    "  ]),",
    "])",
  ]
  |> string.join("\n")
}

fn sign_up_render(values: Values) -> Element(story.Event) {
  let size = input_size(story.get(values, "size"))
  let eyebrow = case story.is(values, "eyebrow") {
    True -> field.eyebrow()
    False -> attribute.none()
  }
  let email = story.get(values, "email")
  let password = story.get(values, "password")
  let handle = story.get(values, "handle")
  let provider = story.get(values, "provider")
  let email_error = case email != "" && !string.contains(email, "@") {
    True -> [html.text("That doesn't look like an email address.")]
    False -> []
  }
  let password_error = case password != "" && string.length(password) < 8 {
    True -> [html.text("Use at least 8 characters.")]
    False -> []
  }
  let text_field = fn(id, label, kind, value, help, error, autocomplete) {
    field.wired(
      [field.required(), eyebrow],
      id: "signup-" <> id,
      label: [html.text(label)],
      help:,
      error:,
      control: fn(wiring) {
        input.input([
          size,
          attribute.type_(kind),
          attribute.name(id),
          attribute.value(value),
          attribute.required(True),
          attribute.autocomplete(autocomplete),
          event.on_input(story.Set(id, _)),
          ..wiring
        ])
      },
    )
  }
  html.form(
    [
      role_attr(story.get(values, "role")),
      attribute.styles([
        #("display", "grid"),
        #("gap", "var(--ui-space-lg)"),
        #("width", "100%"),
        #("max-width", "400px"),
      ]),
      event.on_submit(fn(fields) {
        story.Log(
          "submit: "
          <> fields
          |> list.map(fn(pair) {
            case pair.0 {
              "password" -> pair.0 <> "=•••"
              _ -> pair.0 <> "=" <> pair.1
            }
          })
          |> string.join(", "),
        )
      }),
    ],
    [
      field.wired(
        [eyebrow],
        id: "signup-provider",
        label: [html.text("Hosting provider")],
        help: [
          html.text("Where your account and data live. You can move later."),
        ],
        error: [],
        control: fn(wiring) {
          select.select(
            [
              size,
              attribute.name("provider"),
              event.on_change(story.Set("provider", _)),
              ..wiring
            ],
            [
              select.option(
                "example.social",
                "Bluesky Social",
                selected: provider == "example.social" || provider == "",
              ),
              select.option(
                "eurosky.social",
                "Eurosky",
                selected: provider == "eurosky.social",
              ),
              select.option("custom", "Custom", selected: provider == "custom"),
            ],
          )
        },
      ),
      text_field("email", "Email", "email", email, [], email_error, "email"),
      text_field(
        "password",
        "Password",
        "password",
        password,
        case password_error {
          [] -> [html.text("At least 8 characters.")]
          _ -> []
        },
        password_error,
        "new-password",
      ),
      field.wired(
        [field.required(), eyebrow],
        id: "signup-handle",
        label: [html.text("Handle")],
        help: [
          html.text(
            "Your full handle will be @"
            <> case handle {
              "" -> "you"
              _ -> handle
            }
            <> ".example.social",
          ),
        ],
        error: [],
        control: fn(wiring) {
          input.container([size], [
            input.leading([], [html.text("@")]),
            input.input([
              attribute.name("handle"),
              attribute.value(handle),
              attribute.required(True),
              attribute.autocomplete("username"),
              event.on_input(story.Set("handle", _)),
              ..wiring
            ]),
            input.trailing([], [html.text(".example.social")]),
          ])
        },
      ),
      html.div(
        [
          attribute.styles([
            #("display", "grid"),
            #("gap", "var(--ui-space-md)"),
          ]),
        ],
        [
          checkbox.with_label(
            [
              attribute.name("terms"),
              attribute.required(True),
              attribute.checked(story.is(values, "terms")),
              event.on_check(set_bool("terms")),
            ],
            [html.text("I accept the terms of service")],
          ),
          switch.with_label(
            [
              attribute.name("news"),
              attribute.checked(story.is(values, "news")),
              event.on_check(set_bool("news")),
            ],
            [html.text("Product news by email")],
          ),
        ],
      ),
      button.submit(
        [
          case story.get(values, "size") {
            "large" -> button.large()
            "small" -> button.small()
            _ -> attribute.none()
          },
          button.full_width(),
        ],
        [html.text("Create account")],
      ),
    ],
  )
}
