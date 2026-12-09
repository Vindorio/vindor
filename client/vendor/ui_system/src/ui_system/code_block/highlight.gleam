//// A small, dependency-free Gleam syntax highlighter for
//// `ui_system/code_block`. It splits source into tokens (keywords, strings,
//// comments, numbers, types and constructors, function calls, attributes)
//// and never fails: anything it doesn't recognise is plain text.
////
//// ```gleam
//// highlight.gleam("let x = 1")
//// // [Token(Keyword, "let"), Token(Plain, " x = "), Token(Number, "1")]
//// ```

import gleam/list
import gleam/string

pub type Kind {
  Plain
  Keyword
  Str
  Comment
  Number
  /// Types and constructors: anything starting with a capital letter.
  Type
  /// A name directly followed by `(`.
  Function
  /// `@external`, `@deprecated`, …
  Annotation
}

pub type Token {
  Token(kind: Kind, text: String)
}

/// The CSS class for a token kind, or `""` for plain text.
pub fn class_name(kind: Kind) -> String {
  case kind {
    Plain -> ""
    Keyword -> "ui-code-kw"
    Str -> "ui-code-str"
    Comment -> "ui-code-com"
    Number -> "ui-code-num"
    Type -> "ui-code-type"
    Function -> "ui-code-fn"
    Annotation -> "ui-code-attr"
  }
}

const keywords = [
  "as", "assert", "case", "const", "echo", "fn", "if", "import", "let", "opaque",
  "panic", "pub", "todo", "type", "use",
]

/// Tokenise Gleam source. Concatenating the tokens' text gives back the
/// source exactly.
pub fn gleam(source: String) -> List(Token) {
  scan(string.to_graphemes(source), [])
}

/// Source that isn't highlighted: one plain token.
pub fn plain(source: String) -> List(Token) {
  [Token(Plain, source)]
}

fn scan(chars: List(String), acc: List(Token)) -> List(Token) {
  case chars {
    [] -> list.reverse(acc)
    ["/", "/", ..rest] -> {
      let #(body, rest) = split_while(rest, fn(c) { !is_newline(c) })
      scan(rest, push(acc, Comment, "//" <> body))
    }
    ["\"", ..rest] -> {
      let #(body, rest) = take_string(rest, "")
      scan(rest, push(acc, Str, "\"" <> body))
    }
    ["@", ..rest] -> {
      let #(name, rest) = split_while(rest, is_ident)
      case name {
        "" -> scan(rest, push(acc, Plain, "@"))
        _ -> scan(rest, push(acc, Annotation, "@" <> name))
      }
    }
    [c, ..rest] ->
      case is_digit(c), is_lower(c), is_upper(c) {
        True, _, _ -> {
          let #(body, rest) = take_number(rest, c)
          scan(rest, push(acc, Number, body))
        }
        _, True, _ -> {
          let #(name, rest) = split_while(rest, is_ident)
          let name = c <> name
          let kind = case list.contains(keywords, name), rest {
            True, _ -> Keyword
            False, ["(", ..] -> Function
            False, _ -> Plain
          }
          scan(rest, push(acc, kind, name))
        }
        _, _, True -> {
          let #(name, rest) = split_while(rest, is_ident)
          scan(rest, push(acc, Type, c <> name))
        }
        _, _, _ -> scan(rest, push(acc, Plain, c))
      }
  }
}

/// Add a token, merging runs of plain text.
fn push(acc: List(Token), kind: Kind, text: String) -> List(Token) {
  case kind, acc {
    Plain, [Token(Plain, previous), ..rest] -> [
      Token(Plain, previous <> text),
      ..rest
    ]
    _, _ -> [Token(kind, text), ..acc]
  }
}

fn split_while(
  chars: List(String),
  keep: fn(String) -> Bool,
) -> #(String, List(String)) {
  do_split_while(chars, keep, "")
}

fn do_split_while(
  chars: List(String),
  keep: fn(String) -> Bool,
  acc: String,
) -> #(String, List(String)) {
  case chars {
    [c, ..rest] ->
      case keep(c) {
        True -> do_split_while(rest, keep, acc <> c)
        False -> #(acc, chars)
      }
    [] -> #(acc, [])
  }
}

/// The rest of a string literal, up to and including the closing quote.
fn take_string(chars: List(String), acc: String) -> #(String, List(String)) {
  case chars {
    [] -> #(acc, [])
    ["\\", escaped, ..rest] -> take_string(rest, acc <> "\\" <> escaped)
    ["\"", ..rest] -> #(acc <> "\"", rest)
    [c, ..rest] -> take_string(rest, acc <> c)
  }
}

/// Digits, underscores, base prefixes and exponents; a `.` only when a digit
/// follows, so `pair.0` and `1..` stay plain around the number.
fn take_number(chars: List(String), acc: String) -> #(String, List(String)) {
  case chars {
    [".", d, ..rest] ->
      case is_digit(d) {
        True -> take_number(rest, acc <> "." <> d)
        False -> #(acc, chars)
      }
    [c, ..rest] ->
      case is_ident(c) {
        True -> take_number(rest, acc <> c)
        False -> #(acc, chars)
      }
    [] -> #(acc, [])
  }
}

fn is_newline(c: String) -> Bool {
  c == "\n" || c == "\r\n" || c == "\r"
}

fn is_digit(c: String) -> Bool {
  string.length(c) == 1 && string.contains("0123456789", c)
}

fn is_lower(c: String) -> Bool {
  string.length(c) == 1 && string.contains("abcdefghijklmnopqrstuvwxyz_", c)
}

fn is_upper(c: String) -> Bool {
  string.length(c) == 1 && string.contains("ABCDEFGHIJKLMNOPQRSTUVWXYZ", c)
}

fn is_ident(c: String) -> Bool {
  is_lower(c) || is_upper(c) || is_digit(c)
}

// LINES -----------------------------------------------------------------------

/// Split tokens into lines, cutting tokens that span a line break (block
/// strings, for example). Line breaks themselves are dropped.
pub fn lines(tokens: List(Token)) -> List(List(Token)) {
  let #(current, done) =
    list.fold(tokens, #([], []), fn(state, token) {
      let pieces =
        token.text
        |> string.replace("\r\n", "\n")
        |> string.split("\n")
      add_pieces(state, token.kind, pieces)
    })
  list.reverse([list.reverse(current), ..done])
}

fn add_pieces(
  state: #(List(Token), List(List(Token))),
  kind: Kind,
  pieces: List(String),
) -> #(List(Token), List(List(Token))) {
  let #(current, done) = state
  case pieces {
    [] -> state
    [piece] -> #(add(current, kind, piece), done)
    [piece, ..rest] -> {
      let line = list.reverse(add(current, kind, piece))
      add_pieces(#([], [line, ..done]), kind, rest)
    }
  }
}

fn add(line: List(Token), kind: Kind, text: String) -> List(Token) {
  case text {
    "" -> line
    _ -> [Token(kind, text), ..line]
  }
}
