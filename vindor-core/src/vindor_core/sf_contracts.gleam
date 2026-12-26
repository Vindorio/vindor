//// San Francisco city contracts (DataSF "Supplier Contracts"): whether one
//// is software work, and the signals it shows (sole source, rebid soon,
//// several departments) with the words the page shows for each. No amount,
//// price, rate or value of any contract is read here.

import gleam/int
import gleam/list
import gleam/string
import vindor_core/candidates

/// The words that mark a title or scope as software work.
pub const software_words = ["software", "system", "saas", "license"]

/// Whether a contract is software work: its authority is Chapter 21.30
/// (sole source, under the SF Administrative Code), or its title or scope
/// mentions software, a system, SaaS, or a license.
pub fn is_software(authority: String, title: String, scope: String) -> Bool {
  string.starts_with(string.lowercase(string.trim(authority)), "chapter 21.30")
  || has_software_word(title)
  || has_software_word(scope)
}

fn has_software_word(text: String) -> Bool {
  let text = string.lowercase(text)
  list.any(software_words, string.contains(text, _))
}

/// A signal a contract shows, with what the page needs to say it.
pub type Signal {
  /// Awarded without a competed bid.
  SoleSource
  /// The term ends 6 to 18 months from today.
  RebidSoon(ends: String)
  /// The same supplier holds a contract at `count` departments.
  SeveralDepartments(count: Int)
}

/// The code a signal goes by on the wire.
pub fn code(signal: Signal) -> String {
  case signal {
    SoleSource -> "sole-source"
    RebidSoon(..) -> "rebid-soon"
    SeveralDepartments(..) -> "several-departments"
  }
}

/// The words the page shows for a signal. Always says "supplier", never
/// "product": the signal is about who holds the contract, not what it buys.
pub fn words(signal: Signal) -> String {
  case signal {
    SoleSource -> "Sole source"
    RebidSoon(..) -> "Ends in 6 to 18 months"
    SeveralDepartments(count:) ->
      "Same supplier at " <> int.to_string(count) <> " departments"
  }
}

/// The signals a contract shows, in order: sole source, rebid soon, several
/// departments. `sole_source_flag` is "X" when the contract was sole
/// sourced; `term_end` and `today` are YYYY-MM-DD; `departments` is how many
/// departments the same supplier holds a contract at.
pub fn signals(
  sole_source_flag: String,
  term_end: String,
  today: String,
  departments: Int,
) -> List(Signal) {
  [
    case string.trim(sole_source_flag) == "X" {
      True -> [SoleSource]
      False -> []
    },
    case candidates.is_rebid_soon(term_end, today) {
      True -> [RebidSoon(ends: term_end)]
      False -> []
    },
    case departments >= 2 {
      True -> [SeveralDepartments(count: departments)]
      False -> []
    },
  ]
  |> list.flatten
}
