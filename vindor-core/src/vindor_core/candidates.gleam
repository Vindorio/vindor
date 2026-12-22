//// Open candidates: whether one federal award is software work, and which of
//// the signals it shows that the public could build it in the open (custom
//// work, one way in, long hold, rebid soon, shared need, cited record), with
//// the words the page shows for each. The rules are the ones measured in
//// docs/prd/open-candidates.md; the server's SQL mirrors them.

import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import gleam/order
import gleam/string
import vindor_core/clock

/// The version of these rules, so a stored result can say which rules made it.
pub const rules_version = "2026-12-22"

/// The NAICS codes that count as software work:
/// 541511 custom programming, 541512 systems design, 541519 other computer
/// services, 513210 software publishers, 518210 computing infrastructure and
/// data processing. Any NAICS starting 5415 also counts.
/// Manual: https://www.census.gov/naics/
pub const software_naics = ["541511", "541512", "541519", "513210", "518210"]

/// The PSC prefixes that count as software work: `D` (IT and telecom
/// services) and `7` (IT equipment and software).
/// Manual: https://www.acquisition.gov/psc-manual
pub const software_psc_prefixes = ["D", "7"]

/// The extent-competed codes that mean the award was not competed:
/// C (not competed), B (not available for competition), G (not competed
/// under simplified acquisition).
pub const not_competed_codes = ["C", "B", "G"]

/// The cosine at or above which two award texts count as similar work, and
/// the floor of the pairs kept in the graph's `text_neighbours` table:
/// measured on 300 candidates, at 0.75 pairs only share a category
/// ("software maintenance"), at 0.80 to 0.85 they are the same product or
/// service.
pub const shared_need_cosine = 0.8

/// How many of a text's closest neighbours the table keeps: caps it at about
/// 2M rows. The office count is then "at least n", which keeps the words
/// true.
pub const shared_need_kept = 50

/// How many other offices must buy similar work for the shared-need signal:
/// three fires on about 5 to 6% of candidates at 0.80.
pub const shared_need_offices = 3

/// One award, as much of it as the rules read. No amounts: Vindor has no
/// prices.
pub type Award {
  Award(
    naics: String,
    psc: String,
    extent_competed: String,
    offers: Option(Int),
    current_end: String,
    potential_end: String,
  )
}

/// A signal an award shows, with what the page needs to say it.
pub type Signal {
  /// Custom software work, by NAICS 541511 or a software-development PSC.
  CustomWork(naics: String, psc: String)
  /// Not competed, one offer, or both.
  OneWayIn(not_competed: Bool, one_offer: Bool)
  /// The same company has held work at this office since `since` (a date).
  LongHold(since: String)
  /// The award ends on `ends` (a date), 6 to 18 months from today.
  RebidSoon(ends: String)
  /// `offices` other offices hold a live software award whose text is close
  /// to this one's (cosine at least `shared_need_cosine`).
  SharedNeed(offices: Int)
  /// The incumbent's UEI is in the alternatives feed, on an entry where the
  /// vendor is named: `entry_id` and `entry_title` are that entry's.
  CitedRecord(entry_id: String, entry_title: String)
}

/// Which signal, without its details: what a filter asks for.
pub type Kind {
  Custom
  OneWay
  Hold
  Rebid
  Shared
  Cited
}

/// Whether the work is software, by NAICS (SQL: `naics like '5415%' or naics
/// in ('518210','513210')`) or by PSC (SQL: `psc like 'D%' or psc like '7%'`).
pub fn is_software(naics: String, psc: String) -> Bool {
  let naics = string.trim(naics)
  let psc = string.uppercase(string.trim(psc))
  list.contains(software_naics, naics)
  || string.starts_with(naics, "5415")
  || list.any(software_psc_prefixes, string.starts_with(psc, _))
}

/// Custom work: NAICS 541511, or a PSC starting `DA` or `D3`
/// (SQL: `naics = '541511' or psc like 'DA%' or psc like 'D3%'`).
pub fn is_custom(naics: String, psc: String) -> Bool {
  let psc = string.uppercase(string.trim(psc))
  string.trim(naics) == "541511"
  || string.starts_with(psc, "DA")
  || string.starts_with(psc, "D3")
}

/// Not competed: extent competed is C, B or G
/// (SQL: `extent_competed in ('C','B','G')`).
pub fn is_not_competed(extent_competed: String) -> Bool {
  list.contains(not_competed_codes, string.trim(extent_competed))
}

/// One offer (SQL: `offers = 1`).
pub fn is_one_offer(offers: Option(Int)) -> Bool {
  offers == Some(1)
}

/// The latest first-start date that still counts as a long hold: the same
/// month and day eight years before `today`. Error when `today` is not a date.
pub fn long_hold_cutoff(today: String) -> Result(String, Nil) {
  case clock.midnight(today), int.parse(string.slice(today, 0, 4)) {
    Ok(_), Ok(year) ->
      Ok(
        string.pad_start(int.to_string(year - 8), 4, "0")
        <> string.slice(today, 4, 6),
      )
    _, _ -> Error(Nil)
  }
}

/// Long hold: the company's first award start at this office is on or before
/// the cutoff, eight years before today
/// (SQL: `first_start <= date(:today, '-8 years')`). A bad date is no hold.
pub fn is_long_hold(first_start: String, today: String) -> Bool {
  case clock.midnight(first_start), long_hold_cutoff(today) {
    Ok(_), Ok(cutoff) ->
      string.compare(string.slice(first_start, 0, 10), cutoff) != order.Gt
    _, _ -> False
  }
}

/// The end date the rebid rule reads: the current end, or the potential end
/// when the current one is empty
/// (SQL: `coalesce(nullif(current_end_date, ''), potential_end_date)`).
pub fn end_date(current_end: String, potential_end: String) -> String {
  case string.trim(current_end) {
    "" -> string.trim(potential_end)
    current -> current
  }
}

/// Rebid soon: the end date is 180 to 540 days after today, both inclusive
/// (SQL: `julianday(end) - julianday(:today) between 180 and 540`).
pub fn is_rebid_soon(ends: String, today: String) -> Bool {
  case clock.days_until(today, ends) {
    Ok(days) -> days >= 180 && days <= 540
    Error(_) -> False
  }
}

/// The signals one award shows, in order: custom work, one way in, long
/// hold, rebid soon. `first_start` is the same company's first award start at
/// this office; `today` is YYYY-MM-DD.
pub fn signals(
  award: Award,
  first_start: String,
  today: String,
) -> List(Signal) {
  let not_competed = is_not_competed(award.extent_competed)
  let one_offer = is_one_offer(award.offers)
  let ends = end_date(award.current_end, award.potential_end)
  [
    case is_custom(award.naics, award.psc) {
      True -> [CustomWork(naics: award.naics, psc: award.psc)]
      False -> []
    },
    case not_competed || one_offer {
      True -> [OneWayIn(not_competed:, one_offer:)]
      False -> []
    },
    case is_long_hold(first_start, today) {
      True -> [LongHold(since: string.slice(first_start, 0, 10))]
      False -> []
    },
    case is_rebid_soon(ends, today) {
      True -> [RebidSoon(ends: string.slice(ends, 0, 10))]
      False -> []
    },
  ]
  |> list.flatten
}

/// Which kind of signal this is.
pub fn kind(signal: Signal) -> Kind {
  case signal {
    CustomWork(..) -> Custom
    OneWayIn(..) -> OneWay
    LongHold(..) -> Hold
    RebidSoon(..) -> Rebid
    SharedNeed(..) -> Shared
    CitedRecord(..) -> Cited
  }
}

/// The code a signal goes by on the wire and in `?signal=`.
pub fn code(signal: Signal) -> String {
  kind_code(kind(signal))
}

/// The code for a kind of signal.
pub fn kind_code(kind: Kind) -> String {
  case kind {
    Custom -> "custom"
    OneWay -> "one_way_in"
    Hold -> "long_hold"
    Rebid -> "rebid_soon"
    Shared -> "shared_need"
    Cited -> "cited"
  }
}

/// The kind of signal a code names, as `?signal=custom` gives it.
pub fn from_code(code: String) -> Result(Kind, Nil) {
  case code {
    "custom" -> Ok(Custom)
    "one_way_in" -> Ok(OneWay)
    "long_hold" -> Ok(Hold)
    "rebid_soon" -> Ok(Rebid)
    "shared_need" -> Ok(Shared)
    "cited" -> Ok(Cited)
    _ -> Error(Nil)
  }
}

/// The words the page shows for a signal.
pub fn words(signal: Signal) -> String {
  case signal {
    CustomWork(naics:, psc:) ->
      case string.trim(naics) == "541511" {
        True -> "Custom software work (NAICS 541511)"
        False -> "Custom software work (PSC " <> string.trim(psc) <> ")"
      }
    OneWayIn(not_competed: True, one_offer: True) -> "Not competed, one offer"
    OneWayIn(not_competed: True, one_offer: False) -> "Not competed"
    OneWayIn(not_competed: False, one_offer: _) -> "One offer"
    LongHold(since:) ->
      "Same company at this office since " <> string.slice(since, 0, 4)
    RebidSoon(ends:) ->
      "Ends "
      <> string.slice(ends, 0, 7)
      <> ": rebid likely in "
      <> string.slice(ends, 0, 4)
    SharedNeed(offices:) ->
      int.to_string(offices) <> " other offices buy similar work"
    // The PRD's "No blame" sentence, word for word: the record is about the
    // company, never this contract.
    CitedRecord(..) ->
      "This company has a cited record on We Could've Built That. That record does not name this contract."
  }
}

/// The shared-need signal when `offices` other offices buy similar work:
/// none below `shared_need_offices`.
pub fn shared_signal(offices: Int) -> List(Signal) {
  case offices >= shared_need_offices {
    True -> [SharedNeed(offices:)]
    False -> []
  }
}

/// An alternatives-feed entry where the vendor is named, as the cited-record
/// signal needs it: its id, title and the company's UEIs.
pub type CitedEntry {
  CitedEntry(entry_id: String, entry_title: String, ueis: List(String))
}

/// The cited-record signal for this UEI, when it matches one of `entries`
/// exactly: no signal when `uei` is empty or matches none.
pub fn cited_signal(uei: String, entries: List(CitedEntry)) -> List(Signal) {
  case uei {
    "" -> []
    _ ->
      case list.find(entries, fn(entry) { list.contains(entry.ueis, uei) }) {
        Ok(entry) -> [
          CitedRecord(entry_id: entry.entry_id, entry_title: entry.entry_title),
        ]
        Error(Nil) -> []
      }
  }
}
