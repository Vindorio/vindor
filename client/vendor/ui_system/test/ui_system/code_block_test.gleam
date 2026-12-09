import birdie
import gleam/list
import gleam/string
import lustre/element
import ui_system/code_block
import ui_system/code_block/highlight.{
  Annotation, Comment, Function, Keyword, Number, Plain, Str, Token, Type,
}

const source =
  "import gleam/io

// Greet someone.
@external(javascript, \"./ffi.mjs\", \"now\")
pub fn main() -> Nil {
  let x = 1_000 + pair.0
  io.println(\"hi \\\"you\\\"\")
}
"

pub fn highlight_round_trip_test() {
  let tokens = highlight.gleam(source)
  assert string.concat(list.map(tokens, fn(t) { t.text })) == source
}

pub fn highlight_kinds_test() {
  assert highlight.gleam("let x = Ok(f(1.5))")
    == [
      Token(Keyword, "let"),
      Token(Plain, " x = "),
      Token(Type, "Ok"),
      Token(Plain, "("),
      Token(Function, "f"),
      Token(Plain, "("),
      Token(Number, "1.5"),
      Token(Plain, "))"),
    ]
  assert highlight.gleam("// hi\n\"a\\\"b\" @deprecated pair.0")
    == [
      Token(Comment, "// hi"),
      Token(Plain, "\n"),
      Token(Str, "\"a\\\"b\""),
      Token(Plain, " "),
      Token(Annotation, "@deprecated"),
      Token(Plain, " pair."),
      Token(Number, "0"),
    ]
}

pub fn highlight_lines_test() {
  assert highlight.lines([Token(Str, "\"a\nb\""), Token(Plain, "\n\nc")])
    == [
      [Token(Str, "\"a")],
      [Token(Str, "b\"")],
      [],
      [Token(Plain, "c")],
    ]
}

pub fn code_block_gleam_test() {
  code_block.new(source)
  |> code_block.language("gleam")
  |> code_block.filename("src/app.gleam")
  |> code_block.line_numbers(True)
  |> code_block.highlight([6, 7])
  |> code_block.view([])
  |> element.to_string
  |> birdie.snap(title: "code_block gleam")
}

pub fn code_block_plain_test() {
  code_block.new("gleam add ui_system")
  |> code_block.language("shell")
  |> code_block.copyable(False)
  |> code_block.view([])
  |> element.to_string
  |> birdie.snap(title: "code_block plain")
}

pub fn code_block_tabs_test() {
  code_block.tabs([], name: "install", label: "Language", tabs: [
    #(
      "Gleam",
      code_block.new("io.println(\"hi\")") |> code_block.language("gleam"),
    ),
    #("Shell", code_block.new("gleam run")),
  ])
  |> element.to_string
  |> birdie.snap(title: "code_block tabs")
}
