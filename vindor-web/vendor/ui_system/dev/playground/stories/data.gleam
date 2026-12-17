import gleam/float
import gleam/int
import gleam/list
import gleam/string
import lustre/attribute.{class}
import lustre/element.{type Element}
import lustre/element/html
import playground/stories/actions
import playground/story.{type Story, type Values, Story}
import ui_system/char_ring
import ui_system/code_block
import ui_system/confidence
import ui_system/meter
import ui_system/probability
import ui_system/schema
import ui_system/stat
import ui_system/table

pub fn stories() -> List(Story) {
  [
    char_ring_story(),
    meter_story(),
    confidence_story(),
    probability_story(),
    schema_story(),
    code_block_story(),
    table_story(),
    stat_story(),
  ]
}

fn float_code(value: Int) -> String {
  // 72 -> "0.72", 5 -> "0.05", 100 -> "1.0"
  case value >= 100 {
    True -> "1.0"
    False -> "0." <> string.pad_start(int.to_string(value), 2, "0")
  }
}

// CHAR RING -------------------------------------------------------------------

fn char_ring_story() -> Story {
  Story(
    id: "char-ring",
    title: "Character ring",
    group: story.DataDisplay,
    summary: "Bluesky's composer counter. The ring fills clockwise in the role's solid colour, turns the warning colour in the last 10%, and past the limit becomes a danger pie with the overflow beside it. Type in the text control to drive it.",
    origin: "Bluesky",
    controls: [
      story.text(
        "text",
        "Post text",
        "Shipping a design system written in Gleam",
      ),
      story.range("limit", "Limit", 10, 300, 48),
      story.select_default("size", "Size", ["small", "medium"], "medium"),
      story.select("role", "Role", actions.roles),
    ],
    render: fn(values) {
      let count = string.length(story.get(values, "text"))
      html.div([class("pg-row")], [
        html.span([class("ui-tabular ui-muted")], [
          html.text(
            int.to_string(count)
            <> " / "
            <> int.to_string(story.int(values, "limit")),
          ),
        ]),
        char_ring.char_ring(
          [
            actions.role_attr(story.get(values, "role")),
            case story.get(values, "size") {
              "small" -> char_ring.small()
              _ -> attribute.none()
            },
          ],
          count:,
          limit: story.int(values, "limit"),
        ),
      ])
    },
    code: fn(values) {
      let items =
        list.flatten([
          story.call("char_ring", story.get(values, "size"), "medium"),
          actions.role_code(story.get(values, "role")),
        ])
      "char_ring.char_ring("
      <> story.attrs(items)
      <> ",\n  count: string.length(draft),\n  limit: "
      <> int.to_string(story.int(values, "limit"))
      <> ",\n)"
    },
  )
}

// METER -----------------------------------------------------------------------

fn meter_story() -> Story {
  Story(
    id: "meter",
    title: "Segmented meter",
    group: story.DataDisplay,
    summary: "A bar split into tick cells that fill in whole cells, with the value in mono on the right and an optional label chip. Ink by default; role solid or the accent when the meter is the decision. Smooth turns it into a plain progress bar.",
    origin: "TypeSafe",
    controls: [
      story.range("value", "Value (%)", 0, 100, 65),
      story.range("segments", "Segments", 4, 40, 20),
      story.text("label", "Label chip", "Recall"),
      story.select("colour", "Colour", ["ink", "solid", "accent"]),
      story.select("role", "Role", actions.roles),
      story.check("smooth", "Smooth", False),
    ],
    render: fn(values) {
      let attrs = [
        case story.int(values, "segments") {
          20 -> attribute.none()
          n -> meter.segments(n)
        },
        case story.get(values, "colour") {
          "solid" -> meter.solid()
          "accent" -> meter.accent()
          _ -> attribute.none()
        },
        case story.is(values, "smooth") {
          True -> meter.smooth()
          False -> attribute.none()
        },
        actions.role_attr(story.get(values, "role")),
        attribute.style("width", "min(100%, 26rem)"),
      ]
      let value = int.to_float(story.int(values, "value"))
      case story.get(values, "label") {
        "" ->
          meter.meter(
            [attribute.aria_label("Progress"), ..attrs],
            value:,
            max: 100.0,
          )
        label -> meter.labelled(attrs, label:, value:, max: 100.0)
      }
    },
    code: fn(values) {
      let items =
        list.flatten([
          case story.int(values, "segments") {
            20 -> []
            n -> ["meter.segments(" <> int.to_string(n) <> ")"]
          },
          story.call("meter", story.get(values, "colour"), "ink"),
          story.when(story.is(values, "smooth"), "meter.smooth()"),
          actions.role_code(story.get(values, "role")),
        ])
      let value = int.to_string(story.int(values, "value")) <> ".0"
      case story.get(values, "label") {
        "" ->
          "meter.meter("
          <> story.attrs(["attribute.aria_label(\"Progress\")", ..items])
          <> ", value: "
          <> value
          <> ", max: 100.0)"
        label ->
          "meter.labelled("
          <> story.attrs(items)
          <> ",\n  label: "
          <> story.quote(label)
          <> ",\n  value: "
          <> value
          <> ",\n  max: 100.0,\n)"
      }
    },
  )
}

// CONFIDENCE ------------------------------------------------------------------

const option_labels = ["Positive", "Neutral", "Negative"]

/// The three scores (0–100) the story shows: a preset's, or the sliders'.
fn scores(values: Values) -> List(Int) {
  case story.get(values, "preset") {
    "clear winner" -> [86, 9, 5]
    "spread out" -> [44, 35, 21]
    "even split" -> [34, 33, 33]
    _ -> [
      story.int(values, "a"),
      story.int(values, "b"),
      story.int(values, "c"),
    ]
  }
}

fn options(values: Values, labels: List(String)) -> List(#(String, Float)) {
  list.zip(labels, list.map(scores(values), fn(s) { int.to_float(s) /. 100.0 }))
}

fn options_code(values: Values, labels: List(String)) -> String {
  list.zip(labels, scores(values))
  |> list.map(fn(pair) {
    "    #(" <> story.quote(pair.0) <> ", " <> float_code(pair.1) <> "),\n"
  })
  |> string.concat
}

fn score_controls() {
  [
    story.select("preset", "Preset", [
      "custom", "clear winner", "spread out", "even split",
    ]),
    story.range("a", "Positive", 0, 100, 72),
    story.range("b", "Neutral", 0, 100, 20),
    story.range("c", "Negative", 0, 100, 8),
  ]
}

fn preset_note(values: Values) -> Element(story.Event) {
  case story.get(values, "preset") {
    "custom" | "" -> element.none()
    preset ->
      html.p([class("ui-muted"), attribute.style("font-size", "13px")], [
        html.text(
          "Showing the “"
          <> preset
          <> "” preset; pick “custom” to use the sliders.",
        ),
      ])
  }
}

fn confidence_story() -> Story {
  Story(
    id: "confidence",
    title: "Confidence",
    group: story.DataDisplay,
    summary: "TypeSafe's confidence widget. Scores are normalised; the winner's share is the big accent number and the only accent bar, the rest stay neutral. Presets are the TypeSafe docs' three shapes.",
    origin: "TypeSafe",
    controls: [
      story.text("question", "Question", "What is the tone of this review?"),
      ..score_controls()
    ],
    render: fn(values) {
      html.div([attribute.style("width", "min(100%, 30rem)")], [
        confidence.confidence(
          [],
          question: story.get(values, "question"),
          options: options(values, option_labels),
        ),
        preset_note(values),
      ])
    },
    code: fn(values) {
      "confidence.confidence([],\n  question: "
      <> story.quote(story.get(values, "question"))
      <> ",\n  options: [\n"
      <> options_code(values, option_labels)
      <> "  ],\n)"
    },
  )
}

// PROBABILITY -----------------------------------------------------------------

fn probability_story() -> Story {
  Story(
    id: "probability",
    title: "Probability",
    group: story.DataDisplay,
    summary: "Choice answers as a compact list of label, thin bar and percentage, the most likely option in the accent. NOUL shows a yes / no / unknown answer as one stacked bar with a legend.",
    origin: "TypeSafe",
    controls: [
      story.select("kind", "Kind", ["list", "noul"]),
      ..score_controls()
    ],
    render: fn(values) {
      html.div([attribute.style("width", "min(100%, 26rem)")], [
        case story.get(values, "kind"), scores(values) {
          "noul", [yes, no, unknown] ->
            probability.noul(
              [],
              yes: int.to_float(yes),
              no: int.to_float(no),
              unknown: int.to_float(unknown),
            )
          _, _ -> probability.probability([], options(values, option_labels))
        },
        preset_note(values),
      ])
    },
    code: fn(values) {
      case story.get(values, "kind"), scores(values) {
        "noul", [yes, no, unknown] ->
          "probability.noul([], yes: "
          <> float_code(yes)
          <> ", no: "
          <> float_code(no)
          <> ", unknown: "
          <> float_code(unknown)
          <> ")"
        _, _ ->
          "probability.probability([], [\n"
          <> string.replace(options_code(values, option_labels), "    #", "  #")
          <> "])"
      }
    },
  )
}

// SCHEMA ----------------------------------------------------------------------

fn schema_story() -> Story {
  Story(
    id: "schema",
    title: "Schema",
    group: story.DataDisplay,
    summary: "Type signatures, type first: a square mono pill, the name in mono semibold, an inverted Required chip and the description. Nested fields hang off a 1px left rule.",
    origin: "TypeSafe + atproto.com",
    controls: [
      story.check("required", "Mark required", True),
      story.check("descriptions", "Descriptions", True),
      story.check("nested", "Nested fields", True),
    ],
    render: fn(values) {
      let required = story.is(values, "required")
      let describe = fn(text) {
        case story.is(values, "descriptions") {
          True -> text
          False -> ""
        }
      }
      html.div([attribute.style("width", "min(100%, 34rem)")], [
        schema.schema([], [
          schema.field(
            name: "text",
            type_: "String",
            required:,
            description: describe(
              "The primary post content. At most 300 graphemes.",
            ),
            children: [],
          ),
          schema.field(
            name: "reply",
            type_: "Option(ReplyRef)",
            required: False,
            description: describe("Set when the post is a reply."),
            children: case story.is(values, "nested") {
              True -> [
                schema.field(
                  name: "root",
                  type_: "StrongRef",
                  required:,
                  description: describe("The post at the top of the thread."),
                  children: [],
                ),
                schema.field(
                  name: "parent",
                  type_: "StrongRef",
                  required:,
                  description: describe("The post being replied to."),
                  children: [],
                ),
              ]
              False -> []
            },
          ),
          schema.field(
            name: "langs",
            type_: "List(String)",
            required: False,
            description: describe("BCP-47 language tags, at most 3."),
            children: [],
          ),
        ]),
        html.p([attribute.style("margin-top", "20px")], [
          html.text("Inline: "),
          schema.signature("fn(Post) -> Result(Uri, Error)"),
        ]),
      ])
    },
    code: fn(values) {
      "schema.schema([], [\n  schema.field(\n    name: \"reply\",\n    type_: \"Option(ReplyRef)\",\n    required: False,\n    description: \"Set when the post is a reply.\",\n    children: [\n      schema.field(name: \"root\", type_: \"StrongRef\", required: "
      <> case story.is(values, "required") {
        True -> "True"
        False -> "False"
      }
      <> ",\n        description: \"\", children: []),\n    ],\n  ),\n])"
    },
  )
}

// CODE BLOCK ------------------------------------------------------------------

const gleam_snippet =
  "import gleam/io
import lustre/element/html

// Say hello to the world.
pub fn main() -> Nil {
  let greeting = \"Hello, \" <> name()
  io.println(greeting)
  html.text(greeting)
  |> render(3, True)
}"

const shell_snippet =
  "gleam add ui_system
gleam run -m build_css
gleam run -m lustre/dev start playground"

const js_snippet =
  "import { main } from \"./build/dev/javascript/app/app.mjs\";

main();"

fn parse_lines(text: String) -> List(Int) {
  text
  |> string.replace("-", ",")
  |> string.split(",")
  |> list.filter_map(fn(part) { int.parse(string.trim(part)) })
}

fn configure(
  code: code_block.Code,
  values: Values,
  language: String,
) -> code_block.Code {
  let code =
    code
    |> code_block.language(language)
    |> code_block.line_numbers(story.is(values, "numbers"))
    |> code_block.highlight(parse_lines(story.get(values, "highlight")))
    |> code_block.copyable(story.is(values, "copy"))
  case story.get(values, "filename") {
    "" -> code
    name -> code_block.filename(code, name)
  }
}

fn code_block_story() -> Story {
  Story(
    id: "code-block",
    title: "Code block",
    group: story.DataDisplay,
    summary: "atproto.com's code block: a tab strip, filename eyebrow, line numbers, highlighted lines and a copy pill that shows on hover or focus. Gleam is syntax-highlighted with role inks that flip with the theme.",
    origin: "atproto.com",
    controls: [
      story.select("language", "Language", ["gleam", "shell", "javascript"]),
      story.check("tabs", "Tabs", False),
      story.check("numbers", "Line numbers", True),
      story.text("highlight", "Highlight lines", "6, 7"),
      story.text("filename", "Filename", "src/app.gleam"),
      story.check("copy", "Copy pill", True),
      story.select("role", "Role", actions.roles),
    ],
    render: fn(values) {
      let attrs = [
        actions.role_attr(story.get(values, "role")),
        code_block.on_copy(fn(_) { story.Log("copied snippet") }),
        attribute.style("width", "min(100%, 36rem)"),
      ]
      case story.is(values, "tabs") {
        True ->
          code_block.tabs(attrs, name: "pg-code-tabs", label: "Language", tabs: [
            #(
              "Gleam",
              configure(code_block.new(gleam_snippet), values, "gleam"),
            ),
            #(
              "Shell",
              configure(code_block.new(shell_snippet), values, "shell"),
            ),
            #(
              "JavaScript",
              configure(code_block.new(js_snippet), values, "javascript"),
            ),
          ])
        False -> {
          let #(language, source) = case story.get(values, "language") {
            "shell" -> #("shell", shell_snippet)
            "javascript" -> #("javascript", js_snippet)
            _ -> #("gleam", gleam_snippet)
          }
          configure(code_block.new(source), values, language)
          |> code_block.view(attrs)
        }
      }
    },
    code: fn(values) {
      let pipeline =
        list.flatten([
          story.when(
            story.is(values, "numbers"),
            "code_block.line_numbers(True)",
          ),
          case parse_lines(story.get(values, "highlight")) {
            [] -> []
            lines -> [
              "code_block.highlight(["
              <> string.join(list.map(lines, int.to_string), ", ")
              <> "])",
            ]
          },
          case story.get(values, "filename") {
            "" -> []
            name -> ["code_block.filename(" <> story.quote(name) <> ")"]
          },
          story.when(!story.is(values, "copy"), "code_block.copyable(False)"),
        ])
      let configure = fn(source, language) {
        "code_block.new("
        <> source
        <> ")\n|> code_block.language(\""
        <> language
        <> "\")"
        <> string.concat(list.map(pipeline, fn(line) { "\n|> " <> line }))
      }
      let role = actions.role_code(story.get(values, "role"))
      case story.is(values, "tabs") {
        True ->
          "let gleam =\n  "
          <> string.replace(configure("gleam_source", "gleam"), "\n", "\n  ")
          <> "\n// …shell and javascript are built the same way\n\ncode_block.tabs("
          <> story.attrs(role)
          <> ", name: \"install\", label: \"Language\", tabs: [\n  #(\"Gleam\", gleam),\n  #(\"Shell\", shell),\n  #(\"JavaScript\", javascript),\n])"
        False ->
          configure("source", story.get(values, "language"))
          <> "\n|> code_block.view("
          <> story.attrs(role)
          <> ")"
      }
    },
  )
}

// TABLE -----------------------------------------------------------------------

const rows = [
  #("model-2", "Choice", 0.941, 182),
  #("model-1", "Choice", 0.902, 240),
  #("model-2-mini", "Bool", 0.887, 61),
  #("baseline-llm", "Choice", 0.812, 1430),
  #("keyword rules", "Bool", 0.644, 3),
]

fn table_story() -> Story {
  Story(
    id: "table",
    title: "Table",
    group: story.DataDisplay,
    summary: "Row rules only, uppercase eyebrow headers, tabular numbers in numeric columns. Compact or comfortable density, striping, a sticky header inside a scroll container, and an accent rule on the selected row.",
    origin: "TypeSafe",
    controls: [
      story.select_default(
        "density",
        "Density",
        ["compact", "default", "comfortable"],
        "default",
      ),
      story.check("striped", "Striped", False),
      story.check("sticky", "Sticky header (scrolls)", False),
      story.select_default(
        "selected",
        "Selected row",
        ["none", "1", "2", "3"],
        "1",
      ),
    ],
    render: fn(values) {
      let selected = int.parse(story.get(values, "selected"))
      let grid =
        table.table(
          [
            case story.get(values, "density") {
              "compact" -> table.compact()
              "comfortable" -> table.comfortable()
              _ -> attribute.none()
            },
            case story.is(values, "striped") {
              True -> table.striped()
              False -> attribute.none()
            },
            case story.is(values, "sticky") {
              True -> table.sticky_header()
              False -> attribute.none()
            },
          ],
          [
            table.head([], [
              table.row([], [
                table.header([], [html.text("Model")]),
                table.header([], [html.text("Question type")]),
                table.header([table.numeric()], [html.text("Accuracy")]),
                table.header([table.numeric()], [html.text("p50 ms")]),
              ]),
            ]),
            table.body(
              [],
              list.index_map(rows, fn(row, index) {
                let #(name, kind, accuracy, latency) = row
                table.row([table.selected(selected == Ok(index + 1))], [
                  table.row_header([], [html.text(name)]),
                  table.cell([], [html.text(kind)]),
                  table.cell([table.numeric()], [
                    html.text(
                      int.to_string(float.round(accuracy *. 1000.0) / 10)
                      <> "."
                      <> int.to_string(float.round(accuracy *. 1000.0) % 10)
                      <> "%",
                    ),
                  ]),
                  table.cell([table.numeric()], [
                    html.text(int.to_string(latency)),
                  ]),
                ])
              }),
            ),
          ],
        )
      table.scroll(
        [
          attribute.aria_label("Eval results"),
          attribute.style("width", "min(100%, 36rem)"),
          case story.is(values, "sticky") {
            True -> attribute.style("max-height", "150px")
            False -> attribute.none()
          },
        ],
        [grid],
      )
    },
    code: fn(values) {
      let items =
        list.flatten([
          case story.get(values, "density") {
            "compact" -> ["table.compact()"]
            "comfortable" -> ["table.comfortable()"]
            _ -> []
          },
          story.when(story.is(values, "striped"), "table.striped()"),
          story.when(story.is(values, "sticky"), "table.sticky_header()"),
        ])
      "table.scroll([attribute.aria_label(\"Eval results\")], [\n  table.table("
      <> story.attrs(items)
      <> ", [\n    table.head([], [table.row([], [\n      table.header([], [html.text(\"Model\")]),\n      table.header([table.numeric()], [html.text(\"Accuracy\")]),\n    ])]),\n    table.body([], [\n      table.row([table.selected(True)], [\n        table.row_header([], [html.text(\"model-2\")]),\n        table.cell([table.numeric()], [html.text(\"94.1%\")]),\n      ]),\n    ]),\n  ]),\n])"
    },
  )
}

// STAT ------------------------------------------------------------------------

fn stat_story() -> Story {
  Story(
    id: "stat",
    title: "Stat",
    group: story.DataDisplay,
    summary: "A KPI tile: eyebrow label, a big tabular number, a delta badge (green up, red down, or the reverse when lower is better) and an optional sparkline.",
    origin: "TypeSafe",
    controls: [
      story.text("label", "Label", "Questions answered"),
      story.text("value", "Value", "12,480"),
      story.range("change", "Change (tenths of %)", -200, 200, 42),
      story.check("inverted", "Lower is better", False),
      story.check("sparkline", "Sparkline", True),
      story.select("role", "Role", actions.roles),
    ],
    render: fn(values) {
      let change = int.to_float(story.int(values, "change")) /. 10.0
      stat.stat(
        [
          actions.role_attr(story.get(values, "role")),
          attribute.style("width", "min(100%, 18rem)"),
        ],
        label: story.get(values, "label"),
        value: story.get(values, "value"),
        footer: [
          stat.delta(
            [
              case story.is(values, "inverted") {
                True -> stat.inverted()
                False -> attribute.none()
              },
            ],
            change:,
          ),
          case story.is(values, "sparkline") {
            True ->
              stat.sparkline([], [
                3.0, 4.5, 4.0, 6.0, 5.2, 7.1, 6.4, 8.0, 7.6, 9.3,
              ])
            False -> element.none()
          },
        ],
      )
    },
    code: fn(values) {
      let change = story.int(values, "change")
      let change_code =
        case change < 0 {
          True -> "-"
          False -> ""
        }
        <> int.to_string(int.absolute_value(change) / 10)
        <> "."
        <> int.to_string(int.absolute_value(change) % 10)
      "stat.stat("
      <> story.attrs(actions.role_code(story.get(values, "role")))
      <> ",\n  label: "
      <> story.quote(story.get(values, "label"))
      <> ",\n  value: "
      <> story.quote(story.get(values, "value"))
      <> ",\n  footer: [\n    stat.delta("
      <> case story.is(values, "inverted") {
        True -> "[stat.inverted()]"
        False -> "[]"
      }
      <> ", change: "
      <> change_code
      <> "),\n"
      <> case story.is(values, "sparkline") {
        True -> "    stat.sparkline([], [3.0, 4.5, 4.0, 6.0, 5.2, 7.1]),\n"
        False -> ""
      }
      <> "  ],\n)"
    },
  )
}
