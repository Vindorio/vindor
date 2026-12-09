//// atproto.com-style code blocks: a bordered panel with an optional
//// filename eyebrow, line numbers, highlighted lines and a copy pill that
//// appears on hover or focus. `tabs` stacks several snippets behind a tab
//// strip. Gleam source is syntax-highlighted (`ui_system/code_block/highlight`);
//// other languages render plain.
////
//// ```gleam
//// code_block.new("import gleam/io\n\npub fn main() {\n  io.println(\"hi\")\n}")
//// |> code_block.language("gleam")
//// |> code_block.filename("src/app.gleam")
//// |> code_block.line_numbers(True)
//// |> code_block.highlight([4])
//// |> code_block.view([])
//// ```
////
//// The copy pill is a `<lustre-ui-copy-button>` custom element: call
//// `copy_button.register()` (or `ui_system.register_all()`) once. The tab
//// strip is plain radio buttons (arrow keys move between tabs) and needs no
//// JavaScript.

import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/code_block/highlight.{type Token}
import ui_system/copy_button

/// A snippet and how to show it. Build one with `new` and the functions
/// below, then render it with `view`.
pub opaque type Code {
  Code(
    source: String,
    language: String,
    filename: Option(String),
    line_numbers: Bool,
    highlight: List(Int),
    copy: Bool,
  )
}

/// A plain snippet: no language, no line numbers, with a copy pill. One
/// trailing newline is dropped.
pub fn new(source: String) -> Code {
  let source = case string.ends_with(source, "\n") {
    True -> string.drop_end(source, 1)
    False -> source
  }
  Code(
    source:,
    language: "",
    filename: None,
    line_numbers: False,
    highlight: [],
    copy: True,
  )
}

/// The snippet's language. `"gleam"` is syntax-highlighted; anything else is
/// shown plain with a `language-<name>` class for other highlighters.
pub fn language(code: Code, name: String) -> Code {
  Code(..code, language: string.lowercase(name))
}

/// A filename shown as an eyebrow above the code.
pub fn filename(code: Code, name: String) -> Code {
  Code(..code, filename: Some(name))
}

/// Number the lines (the numbers are not copied or read out).
pub fn line_numbers(code: Code, show: Bool) -> Code {
  Code(..code, line_numbers: show)
}

/// Mark lines, counting from 1: a tinted fill with a 2px rule on the left.
pub fn highlight(code: Code, lines: List(Int)) -> Code {
  Code(..code, highlight: lines)
}

/// Show the copy pill (default `True`).
pub fn copyable(code: Code, show: Bool) -> Code {
  Code(..code, copy: show)
}

/// Runs when the block's copy pill copies its snippet (the pill's event
/// bubbles). The same as `copy_button.on_copy`.
pub fn on_copy(handler: fn(String) -> msg) -> Attribute(msg) {
  copy_button.on_copy(handler)
}

/// The source text as given to `new`.
pub fn source(code: Code) -> String {
  code.source
}

/// Render one snippet as a code block.
pub fn view(code: Code, attributes: List(Attribute(msg))) -> Element(msg) {
  html.div([class("ui-code-block"), ..attributes], panel_contents(code))
}

/// Several snippets behind a tab strip, the first one showing. `name` must
/// be unique on the page: it groups the tab radios. Up to 8 tabs.
pub fn tabs(
  attributes: List(Attribute(msg)),
  name name: String,
  label label: String,
  tabs tabs: List(#(String, Code)),
) -> Element(msg) {
  html.div([class("ui-code-block ui-code-tabs"), ..attributes], [
    html.div(
      [
        class("ui-code-tabbar"),
        attribute.role("radiogroup"),
        attribute.aria_label(label),
      ],
      list.index_map(tabs, fn(tab, index) {
        html.label([class("ui-code-tab")], [
          html.input([
            class("ui-code-tab-input"),
            attribute.type_("radio"),
            attribute.name(name),
            attribute.value(int.to_string(index)),
            attribute.default_checked(index == 0),
          ]),
          html.text(tab.0),
        ])
      }),
    ),
    ..list.map(tabs, fn(tab) {
      html.div([class("ui-code-panel")], panel_contents(tab.1))
    })
  ])
}

fn panel_contents(code: Code) -> List(Element(msg)) {
  let tokens = case code.language {
    "gleam" -> highlight.gleam(code.source)
    _ -> highlight.plain(code.source)
  }
  let lines = highlight.lines(tokens)
  [
    case code.filename {
      Some(name) ->
        html.div([class("ui-code-head")], [
          html.span([class("ui-code-filename")], [html.text(name)]),
        ])
      None -> element.none()
    },
    html.div([class("ui-code-body")], [
      html.pre(
        [
          class(case code.line_numbers {
            True -> "ui-code-pre ui-code-numbered"
            False -> "ui-code-pre"
          }),
          attribute.tabindex(0),
        ],
        [
          html.code(
            [
              class(case code.language {
                "" -> "ui-code"
                language -> "ui-code language-" <> language
              }),
            ],
            list.index_map(lines, fn(line, index) {
              view_line(line, index + 1, code)
            }),
          ),
        ],
      ),
      case code.copy {
        True ->
          copy_button.copy_button([class("ui-code-copy")], text: code.source)
        False -> element.none()
      },
    ]),
  ]
}

fn view_line(tokens: List(Token), number: Int, code: Code) -> Element(msg) {
  html.span(
    [
      class(case list.contains(code.highlight, number) {
        True -> "ui-code-line ui-code-line-hl"
        False -> "ui-code-line"
      }),
    ],
    [
      case code.line_numbers {
        True ->
          html.span([class("ui-code-ln"), attribute("aria-hidden", "true")], [
            html.text(int.to_string(number)),
          ])
        False -> element.none()
      },
      html.span([class("ui-code-text")], list.map(tokens, view_token)),
    ],
  )
}

fn view_token(token: Token) -> Element(msg) {
  case highlight.class_name(token.kind) {
    "" -> html.text(token.text)
    name -> html.span([class(name)], [html.text(token.text)])
  }
}
