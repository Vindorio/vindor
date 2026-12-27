//// How specific a business's description of its work is, judged by its own
//// words: does each one turn up in the notices the search found closest, and
//// is it a word that sets notices apart?
////
//// Similarity alone cannot say this. "A passionate leader in innovative
//// solutions" sits close to nearly every notice, so it would score higher
//// than "commercial roof repair", which sits close to a few.

import gleam/float
import gleam/int
import gleam/list
import gleam/set.{type Set}
import gleam/string

/// One word the business typed. `found` is how many of the closest notices
/// use it; `weight` is how much it sets notices apart (`weight`).
pub type Word {
  Word(text: String, found: Int, weight: Float)
}

pub type Level {
  /// Nothing typed yet.
  Empty
  Vague
  Closer
  Specific
}

/// Words that say nothing about what kind of work it is: grammar, words
/// every government notice uses, and words every brochure uses.
const says_nothing = "a an and the of to in for on with at by from or as is are was were be been it its this that these those we our us you your i my they their he she who whom which what where when how all any each every some no not yet do does did done can could will would may must have has had if but so than then there here also into out over under up down about more most very just only own same other such per via etc
small business company firm contractor contract government federal service provide provided providing offer offering work working job people person staff team employee year experience experienced experts customer client solution support need new based including include everything anything
passionate innovative innovation leader leading quality excellence focused driven trusted best class world dedicated commitment committed integrity mission unique cutting edge proven value valued reliable professional professionals synergy strategic premier superior"

/// The most one word can count, so a single rare word cannot fill the bar
/// and the bar means the same with 100 notices or 6,000.
const most_weight = 4.0

/// A description's words that name something, once each, as typed and as
/// compared (lower case, a plain plural made singular).
pub fn words(text: String) -> List(#(String, String)) {
  let skip = skipped()
  tokens(text)
  |> list.map(fn(word) { #(word, singular(word)) })
  |> list.filter(fn(pair) {
    string.length(pair.0) > 1
    && !set.contains(skip, pair.0)
    && !set.contains(skip, pair.1)
    && int.parse(pair.0) == Error(Nil)
  })
  |> distinct([], [])
}

fn skipped() -> Set(String) {
  tokens(says_nothing) |> set.from_list
}

fn distinct(
  pairs: List(#(String, String)),
  seen: List(String),
  kept: List(#(String, String)),
) -> List(#(String, String)) {
  case pairs {
    [] -> list.reverse(kept)
    [pair, ..rest] ->
      case list.contains(seen, pair.1) {
        True -> distinct(rest, seen, kept)
        False -> distinct(rest, [pair.1, ..seen], [pair, ..kept])
      }
  }
}

/// Every word of a text as compared, for looking words up in it.
pub fn vocabulary(text: String) -> Set(String) {
  tokens(text) |> list.map(singular) |> set.from_list
}

/// Runs of letters and digits, lower case.
fn tokens(text: String) -> List(String) {
  let #(word, all) =
    string.lowercase(text)
    |> string.to_utf_codepoints
    |> list.fold(#([], []), fn(state, point) {
      let #(word, all) = state
      case string.utf_codepoint_to_int(point) {
        n if n >= 48 && n <= 57 || n >= 97 && n <= 122 || n >= 192 -> #(
          [point, ..word],
          all,
        )
        _ -> #([], finish(word, all))
      }
    })
  finish(word, all) |> list.reverse
}

fn finish(word: List(UtfCodepoint), all: List(String)) -> List(String) {
  case word {
    [] -> all
    _ -> [string.from_utf_codepoints(list.reverse(word)), ..all]
  }
}

fn singular(word: String) -> String {
  case string.length(word) > 3 && string.ends_with(word, "s") {
    True ->
      case string.ends_with(word, "ss") {
        True -> word
        False -> string.drop_end(word, 1)
      }
    False -> word
  }
}

/// How much a word sets notices apart, from how many of a sample of notices
/// use it: 0 when they all do, at most `most_weight`.
pub fn weight(used_by used_by: Int, sample sample: Int) -> Float {
  let share = int.to_float(sample + 1) /. int.to_float(used_by + 1)
  case float.logarithm(share) {
    Ok(w) -> float.clamp(w, 0.0, most_weight)
    Error(Nil) -> 0.0
  }
}

/// 0 to 1. A word counts once a closest notice uses it, in full from two.
/// Each further word adds less, so padding soon stops helping. With fewer than
/// three that match, only part counts: one word, however rare, is a topic and
/// not a description.
pub fn score(words: List(Word)) -> Float {
  let total =
    list.fold(words, 0.0, fn(sum, w) {
      sum +. w.weight *. float.min(1.0, int.to_float(w.found) /. 2.0)
    })
  let matched = list.count(words, fn(w) { w.found > 0 })
  let share = float.min(1.0, int.to_float(matched) /. 3.0)
  1.0 -. float.exponential(0.0 -. total *. share /. 6.0)
}

pub fn level(text: String, score: Float) -> Level {
  case string.trim(text), score {
    "", _ -> Empty
    _, s if s <. 0.35 -> Vague
    _, s if s <. 0.6 -> Closer
    _, _ -> Specific
  }
}
