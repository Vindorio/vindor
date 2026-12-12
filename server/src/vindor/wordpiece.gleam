//// BERT's uncased WordPiece tokenizer, as used by the Model2Vec models
//// (`BertNormalizer` with lowercase and accent stripping, `BertPreTokenizer`,
//// then `WordPiece` with the `##` prefix). It works on codepoints, like the
//// Rust `tokenizers` library, not on graphemes. The golden test checks it
//// against Python's `model2vec`.

import gleam/dict.{type Dict}
import gleam/list
import gleam/result
import gleam/string

pub type Vocab {
  Vocab(
    ids: Dict(String, Int),
    unk: Int,
    /// Longer words become `[UNK]`.
    max_chars: Int,
  )
}

/// Token ids for a text, without `[CLS]`/`[SEP]`, and with unknown tokens
/// dropped, as Model2Vec does before averaging.
pub fn tokenize(vocab: Vocab, text: String) -> List(Int) {
  text
  |> normalize
  |> pre_tokenize
  |> list.flat_map(word_pieces(vocab, _))
  |> list.filter(fn(id) { id != vocab.unk })
}

// --- normalizer -----------------------------------------------------------------

/// Clean, space out CJK ideographs, strip accents, lowercase.
pub fn normalize(text: String) -> String {
  text
  |> codepoints
  |> list.filter_map(fn(c) {
    case c == 0 || c == 0xFFFD || is_control(c) {
      True -> Error(Nil)
      False ->
        case is_whitespace(c) {
          True -> Ok([32])
          False ->
            case is_cjk(c) {
              True -> Ok([32, c, 32])
              False -> Ok([c])
            }
        }
    }
  })
  |> list.flatten
  |> from_codepoints
  |> nfd
  |> codepoints
  |> list.filter(fn(c) { !is_nonspacing_mark(c) })
  |> from_codepoints
  |> string.lowercase
}

/// The CJK Unicode blocks BERT splits into single characters.
fn is_cjk(c: Int) -> Bool {
  { c >= 0x4E00 && c <= 0x9FFF }
  || { c >= 0x3400 && c <= 0x4DBF }
  || { c >= 0x20000 && c <= 0x2A6DF }
  || { c >= 0x2A700 && c <= 0x2B73F }
  || { c >= 0x2B740 && c <= 0x2B81F }
  || { c >= 0x2B820 && c <= 0x2CEAF }
  || { c >= 0xF900 && c <= 0xFAFF }
  || { c >= 0x2F800 && c <= 0x2FA1F }
}

// --- pre-tokenizer --------------------------------------------------------------

/// Split on whitespace, and make each punctuation mark a word of its own.
pub fn pre_tokenize(text: String) -> List(String) {
  let #(words, current) =
    text
    |> codepoints
    |> list.fold(#([], []), fn(acc, c) {
      let #(words, current) = acc
      case is_whitespace(c), is_punctuation(c) {
        True, _ -> #(flush(words, current), [])
        _, True -> #([from_codepoints([c]), ..flush(words, current)], [])
        _, _ -> #(words, [c, ..current])
      }
    })
  flush(words, current) |> list.reverse
}

fn flush(words: List(String), current: List(Int)) -> List(String) {
  case current {
    [] -> words
    _ -> [from_codepoints(list.reverse(current)), ..words]
  }
}

// --- WordPiece ------------------------------------------------------------------

/// Greedy longest-match pieces of one word; `[UNK]` alone when any part of
/// it can't be matched, or the word is too long.
pub fn word_pieces(vocab: Vocab, word: String) -> List(Int) {
  let chars = codepoints(word)
  case list.length(chars) > vocab.max_chars {
    True -> [vocab.unk]
    False ->
      pieces(vocab, chars, True, [])
      |> result.unwrap([vocab.unk])
  }
}

fn pieces(
  vocab: Vocab,
  rest: List(Int),
  first: Bool,
  acc: List(Int),
) -> Result(List(Int), Nil) {
  case rest {
    [] -> Ok(list.reverse(acc))
    _ ->
      case longest(vocab, rest, list.length(rest), first) {
        Error(Nil) -> Error(Nil)
        Ok(#(id, used)) ->
          pieces(vocab, list.drop(rest, used), False, [id, ..acc])
      }
  }
}

/// The longest prefix of `rest`, `##`-marked unless it starts the word,
/// that is in the vocabulary: its id and how many characters it covers.
fn longest(
  vocab: Vocab,
  rest: List(Int),
  take: Int,
  first: Bool,
) -> Result(#(Int, Int), Nil) {
  case take {
    0 -> Error(Nil)
    _ -> {
      let piece = from_codepoints(list.take(rest, take))
      let piece = case first {
        True -> piece
        False -> "##" <> piece
      }
      case dict.get(vocab.ids, piece) {
        Ok(id) -> Ok(#(id, take))
        Error(Nil) -> longest(vocab, rest, take - 1, first)
      }
    }
  }
}

// --- codepoints -----------------------------------------------------------------

fn codepoints(text: String) -> List(Int) {
  text |> string.to_utf_codepoints |> list.map(string.utf_codepoint_to_int)
}

fn from_codepoints(cs: List(Int)) -> String {
  cs
  |> list.filter_map(string.utf_codepoint)
  |> string.from_utf_codepoints
}

@external(erlang, "vindor_embed_ffi", "is_control")
fn is_control(c: Int) -> Bool

@external(erlang, "vindor_embed_ffi", "is_whitespace")
fn is_whitespace(c: Int) -> Bool

@external(erlang, "vindor_embed_ffi", "is_punctuation")
fn is_punctuation(c: Int) -> Bool

@external(erlang, "vindor_embed_ffi", "is_nonspacing_mark")
fn is_nonspacing_mark(c: Int) -> Bool

@external(erlang, "vindor_embed_ffi", "nfd")
fn nfd(text: String) -> String
