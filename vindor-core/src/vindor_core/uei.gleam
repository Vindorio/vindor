//// The UEI: the Unique Entity ID SAM.gov gives a business. Checked here so
//// the server and the page say the same thing about a mistyped one. It is
//// not the member's account ID (their DID); the two are never mixed up.
////
//// A UEI is 12 letters and numbers. It never uses the letters I or O, and
//// it never starts with 0.

import gleam/int
import gleam/list
import gleam/string

/// A UEI that passed `check`: trimmed and in capitals.
pub opaque type Uei {
  Uei(String)
}

/// What is wrong with a UEI someone typed.
pub type UeiProblem {
  /// Not 12 characters long: how many it has.
  WrongLength(Int)
  /// Something other than A to Z and 0 to 9 in it.
  NotLettersAndNumbers
  /// The letter I or O, which a UEI never uses.
  UsesIOrO
  /// A 0 at the start, which a UEI never has.
  StartsWithZero
}

/// Trim spaces, make it capitals, and check it.
pub fn check(text: String) -> Result(Uei, UeiProblem) {
  let text = string.uppercase(string.trim(text))
  let chars = string.to_graphemes(text)
  let length = list.length(chars)
  case list.all(chars, letter_or_number), length {
    False, _ -> Error(NotLettersAndNumbers)
    True, 12 ->
      case list.any(chars, fn(c) { c == "I" || c == "O" }), chars {
        True, _ -> Error(UsesIOrO)
        False, ["0", ..] -> Error(StartsWithZero)
        False, _ -> Ok(Uei(text))
      }
    True, _ -> Error(WrongLength(length))
  }
}

pub fn to_string(uei: Uei) -> String {
  let Uei(text) = uei
  text
}

/// The problem in plain words, for the person who typed it.
pub fn problem_message(problem: UeiProblem) -> String {
  case problem {
    WrongLength(n) ->
      "A UEI is 12 letters and numbers; this one has "
      <> int.to_string(n)
      <> "."
    NotLettersAndNumbers ->
      "A UEI has only letters and numbers, no spaces or dashes."
    UsesIOrO -> "A UEI never uses the letters I or O."
    StartsWithZero -> "A UEI never starts with 0."
  }
}

fn letter_or_number(c: String) -> Bool {
  string.contains("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789", c)
}
