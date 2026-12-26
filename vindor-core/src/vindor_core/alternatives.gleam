//// Search phrases from a system's product name, for finding the awards whose
//// own description names that system. The name with its parenthesised parts
//// removed, plus each parenthesised part on its own, each as an FTS5 phrase.

import gleam/list
import gleam/string

/// `Automated Fluid Minerals Support System 2 (AFMSS 2)` gives
/// `"Automated Fluid Minerals Support System 2"` and `"AFMSS 2"`. A phrase that
/// is one token under four characters ("IT") is dropped, as is an empty one.
/// Each phrase is double-quoted with inner quotes doubled, FTS5's phrase syntax.
pub fn system_phrases(product: String) -> List(String) {
  let #(outside, inside) = split_parentheses(product)
  [string.join(outside, " "), ..inside]
  |> list.map(squeeze)
  |> list.filter(worth_searching)
  |> list.unique
  |> list.map(fn(phrase) {
    "\"" <> string.replace(phrase, "\"", "\"\"") <> "\""
  })
}

/// The text outside parentheses, in pieces, and the text of each pair.
fn split_parentheses(product: String) -> #(List(String), List(String)) {
  case string.split(product, "(") {
    [] -> #([], [])
    [first, ..rest] -> {
      let #(outside, inside) =
        list.fold(rest, #([first], []), fn(acc, chunk) {
          let #(outside, inside) = acc
          case string.split_once(chunk, ")") {
            Ok(#(part, after)) -> #([after, ..outside], [part, ..inside])
            Error(Nil) -> #([chunk, ..outside], inside)
          }
        })
      #(list.reverse(outside), list.reverse(inside))
    }
  }
}

fn squeeze(text: String) -> String {
  text
  |> string.split(" ")
  |> list.filter(fn(word) { word != "" })
  |> string.join(" ")
}

fn worth_searching(phrase: String) -> Bool {
  case phrase, string.contains(phrase, " ") {
    "", _ -> False
    _, True -> True
    one_word, False -> string.length(one_word) >= 4
  }
}
