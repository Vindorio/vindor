//// The supply chain page: who subcontracts to whom, from the subaward
//// reports prime contractors file, and which names belong to one company.
////
//// Two records are the same company only when they share a UEI. Names that
//// merely look alike are listed for a person to check, never joined.

import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/order
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/stats/federal.{type Recipient, type Report, Report}
import vindor/stats/names.{parent_of}
import vindor/stats/store.{Finding}
import vindor/stats/txdot.{thousands}
import vindor_core/stats/catalog
import vindor_core/stats/doc.{
  type Document, Basis, Column, Columns, Count, Definition, Document, Dollars,
  Excluded, Link, Links, Match, MatchRecord, Share, Table, Tile, Words,
}
import vindor_core/stats/math

/// The source name the findings of this pull are filed under.
pub const findings_source = "usaspending-subawards"

const slug = "supply-chain"

const title = "Supply chain"

const question = "Who subcontracts to whom, and which names are the same company?"

const how_to_load = "Run `make stats-data` in the project folder. The subaward reports take about a minute the first time."

/// How many links the chart and the table show.
const chart_links = 12

const table_links = 15

/// How many families the table lists.
const families_shown = 30

// --- names ----------------------------------------------------------------------

/// Words that say what kind of company it is, not which company.
const company_words = [
  "INC", "INCORPORATED", "LLC", "LLP", "LP", "LTD", "LIMITED", "CO", "COMPANY",
  "CORP", "CORPORATION", "THE",
]

const letters_and_digits = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"

/// A name with spelling noise removed, for finding look-alikes:
/// "Conway Construction Co." and "CONWAY CONSTRUCTION COMPANY" both give
/// "CONWAY CONSTRUCTION".
pub fn normalise(name: String) -> String {
  string.uppercase(name)
  |> string.replace("&", " AND ")
  |> string.replace(".", "")
  |> string.replace("'", "")
  |> string.to_graphemes
  |> list.map(fn(g) {
    case string.contains(letters_and_digits, g) {
      True -> g
      False -> " "
    }
  })
  |> string.concat
  |> string.split(" ")
  |> list.filter(fn(word) { word != "" && !list.contains(company_words, word) })
  |> string.join(" ")
}

/// Every spelling filed under each UEI, with how many reports use it, most
/// used first; equal counts in alphabetical order.
pub fn spellings(reports: List(Report)) -> Dict(String, List(#(String, Int))) {
  list.flat_map(reports, fn(r) {
    [#(r.prime_uei, r.prime_name), #(r.sub_uei, r.sub_name)]
  })
  |> list.filter(fn(pair) { pair.0 != "" })
  |> list.group(fn(pair) { pair.0 })
  |> dict.map_values(fn(_, pairs) {
    list.group(pairs, fn(pair) { pair.1 })
    |> dict.to_list
    |> list.map(fn(entry) { #(entry.0, list.length(entry.1)) })
    |> list.sort(fn(a, b) {
      int.compare(b.1, a.1) |> order.break_tie(string.compare(a.0, b.0))
    })
  })
}

/// The name shown for a UEI: its most used spelling.
fn shown(names: Dict(String, List(#(String, Int))), uei: String) -> String {
  case dict.get(names, uei) {
    Ok([#(name, _), ..]) -> name
    _ -> uei
  }
}

/// Normalised names filed under more than one UEI, with those UEIs.
pub fn lookalikes(
  names: Dict(String, List(#(String, Int))),
) -> List(#(String, List(String))) {
  dict.to_list(names)
  |> list.flat_map(fn(entry) {
    list.map(entry.1, fn(spelling) { #(normalise(spelling.0), entry.0) })
  })
  |> list.filter(fn(pair) { pair.0 != "" })
  |> list.group(fn(pair) { pair.0 })
  |> dict.to_list
  |> list.filter_map(fn(group) {
    let ueis =
      list.map(group.1, fn(pair) { pair.1 })
      |> list.unique
      |> list.sort(string.compare)
    case ueis {
      [_, _, ..] -> Ok(#(group.0, ueis))
      _ -> Error(Nil)
    }
  })
  |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
}

// --- one company, several identifiers --------------------------------------------

/// The id of a group of matching names: its UEIs, sorted, joined with "-".
pub fn match_id(ueis: List(String)) -> String {
  string.join(list.sort(ueis, string.compare), "-")
}

/// How many reports name a UEI, as prime contractor or subcontractor.
fn report_counts(reports: List(Report)) -> Dict(String, Int) {
  list.flat_map(reports, fn(r) { [r.prime_uei, r.sub_uei] })
  |> list.filter(fn(uei) { uei != "" })
  |> list.group(fn(uei) { uei })
  |> dict.map_values(fn(_, found) { list.length(found) })
}

/// The reports with each group of UEIs a person called one company filed
/// under one of them: the UEI most reports use, the first in alphabetical
/// order when they tie. Nothing else joins two UEIs.
pub fn merged(reports: List(Report), same: List(List(String))) -> List(Report) {
  let counts = report_counts(reports)
  let used = fn(uei) { dict.get(counts, uei) |> result.unwrap(0) }
  let stands_for =
    list.flat_map(united(same), fn(group) {
      let ordered =
        list.sort(group, fn(a, b) {
          int.compare(used(b), used(a)) |> order.break_tie(string.compare(a, b))
        })
      case ordered {
        [kept, ..rest] -> list.map(rest, fn(uei) { #(uei, kept) })
        [] -> []
      }
    })
    |> dict.from_list
  let filed = fn(uei) { dict.get(stands_for, uei) |> result.unwrap(uei) }
  list.map(reports, fn(r) {
    Report(..r, prime_uei: filed(r.prime_uei), sub_uei: filed(r.sub_uei))
  })
}

/// Groups that share a UEI become one group, so that "A is B" and "B is C"
/// file all three together.
fn united(groups: List(List(String))) -> List(List(String)) {
  list.fold(groups, [], fn(done: List(List(String)), group) {
    let #(touching, apart) =
      list.partition(done, fn(other) {
        list.any(other, fn(uei) { list.contains(group, uei) })
      })
    [list.unique(list.flatten([group, ..touching])), ..apart]
  })
}

fn street(r: Recipient) -> String {
  case normalise(r.address) {
    // No street on record is not a street two records share.
    "" -> ""
    address ->
      [address, normalise(r.city), r.state, string.slice(r.zip, 0, 5)]
      |> string.join(" ")
  }
}

/// What the records of a group share, in sentences. `found` holds the
/// records USAspending has; `wanted` is how many UEIs the group has.
pub fn shared(found: List(Recipient), wanted: Int) -> List(String) {
  let missing = wanted - list.length(found)
  let all_equal = fn(values: List(String)) {
    case list.unique(values) {
      [only] -> string.trim(only) != ""
      _ -> False
    }
  }
  let parents = list.map(found, parent_of)
  let parent_line = case found {
    [_, _, ..] ->
      case all_equal(parents), list.contains(parents, "") {
        True, _ -> {
          let name =
            list.find_map(found, fn(r) {
              case r.parent_name, r.level {
                "", "P" -> Ok(r.name)
                "", _ -> Error(Nil)
                name, _ -> Ok(name)
              }
            })
            |> result.unwrap("")
          [
            "The same parent company on record: "
            <> name
            <> " ("
            <> { list.first(parents) |> result.unwrap("") }
            <> ").",
          ]
        }
        False, True -> ["At least one has no parent company on record."]
        False, False ->
          case list.all(found, fn(r) { parent_of(r) == r.uei }) {
            True -> [
              "Each is recorded as its own parent company; none points to another.",
            ]
            False -> ["Different parent companies on record."]
          }
      }
    _ -> []
  }
  let place_line = case found {
    [_, _, ..] ->
      case
        all_equal(list.map(found, street)),
        all_equal(list.map(found, fn(r) { r.city <> ", " <> r.state }))
      {
        True, _ -> ["The same street address on record."]
        False, True -> [
          "The same city on record, at different street addresses.",
        ]
        False, False -> ["Different cities on record."]
      }
    _ -> []
  }
  let missing_line = case missing {
    0 -> []
    1 -> ["USAspending has no profile for one of these identifiers."]
    n -> [
      "USAspending has no profile for "
      <> int.to_string(n)
      <> " of these identifiers.",
    ]
  }
  list.flatten([parent_line, place_line, missing_line])
}

/// Every group of matching names with what is on record for each UEI and
/// what a person, or a model, has said about the group.
pub fn matches(
  reports: List(Report),
  recipients: List(Recipient),
  verdicts: List(store.Verdict),
  readings: List(#(String, Float, String)),
) -> List(doc.Match) {
  let spelled = spellings(reports)
  let counts = report_counts(reports)
  list.map(lookalikes(spelled), fn(group) {
    let #(name, ueis) = group
    let id = match_id(ueis)
    let on_record =
      list.filter_map(ueis, fn(uei) {
        list.find(recipients, fn(r) { r.uei == uei })
      })
    let verdict = list.find(verdicts, fn(v) { v.id == id })
    Match(
      id:,
      name:,
      records: list.map(ueis, fn(uei) {
        let record = list.find(recipients, fn(r) { r.uei == uei })
        MatchRecord(
          uei:,
          spellings: dict.get(spelled, uei)
            |> result.unwrap([])
            |> list.map(fn(s) { s.0 }),
          reports: dict.get(counts, uei) |> result.unwrap(0),
          registered: record
            |> result.map(fn(r) { r.name })
            |> result.unwrap(""),
          parent: case record {
            Ok(r) ->
              case r.parent_uei, r.level {
                "", "P" -> "It is recorded as a parent company itself"
                "", _ -> "None on record"
                parent, _ if parent == r.uei -> "Recorded as its own parent"
                parent, _ -> r.parent_name <> " (" <> parent <> ")"
              }
            Error(Nil) -> ""
          },
          address: case record {
            Ok(r) ->
              [r.address, r.city, string.trim(r.state <> " " <> r.zip)]
              |> list.filter(fn(part) { part != "" })
              |> string.join(", ")
            Error(Nil) -> ""
          },
          url: case record {
            Ok(r) if r.recipient_id != "" ->
              "https://www.usaspending.gov/recipient/"
              <> r.recipient_id
              <> "/latest"
            _ -> ""
          },
        )
      }),
      shared: shared(on_record, list.length(ueis)),
      verdict: verdict |> result.map(fn(v) { v.answer }) |> result.unwrap(""),
      decided_at: verdict |> result.map(fn(v) { v.at }) |> result.unwrap(""),
      suggestion: names.suggestion(
        on_record,
        list.length(ueis),
        list.find(readings, fn(s) { s.0 == id })
          |> result.map(fn(s) { #(s.1, s.2) }),
      ),
    )
  })
}

/// Companies in the reports that share a parent on record:
/// #(parent UEI, parent name, the UEIs here), largest family first.
pub fn families(
  reports: List(Report),
  recipients: List(Recipient),
) -> List(#(String, String, List(String))) {
  let here = report_counts(reports)
  list.filter(recipients, fn(r) { dict.has_key(here, r.uei) })
  |> list.filter(fn(r) { parent_of(r) != "" })
  |> list.group(parent_of)
  |> dict.to_list
  |> list.filter_map(fn(family) {
    let #(parent, members) = family
    case members {
      [_, _, ..] -> {
        let name =
          list.find_map(members, fn(r) {
            case r.uei == parent, r.parent_name {
              True, _ -> Ok(r.name)
              False, "" -> Error(Nil)
              False, name -> Ok(name)
            }
          })
          |> result.unwrap(parent)
        Ok(#(
          parent,
          name,
          list.map(members, fn(r) { r.uei }) |> list.sort(string.compare),
        ))
      }
      _ -> Error(Nil)
    }
  })
  |> list.sort(fn(a, b) {
    int.compare(list.length(b.2), list.length(a.2))
    |> order.break_tie(string.compare(a.1, b.1))
  })
}

// --- subawards ------------------------------------------------------------------

/// One subaward: every report of one subaward number to one subcontractor
/// under one prime award.
pub type Subaward {
  Subaward(
    prime_award: String,
    prime_uei: String,
    sub_id: String,
    sub_uei: String,
    /// The earliest date on its reports.
    first_date: String,
    reports: Int,
    /// The amount, when every report states the same one.
    amount: Result(Float, Nil),
    /// The lowest and the highest amount on its reports.
    lowest: Float,
    highest: Float,
  )
}

pub fn subawards(reports: List(Report)) -> List(Subaward) {
  list.group(reports, fn(r) { #(r.prime_award, r.sub_id, r.sub_uei) })
  |> dict.to_list
  |> list.filter_map(fn(group) {
    let #(#(prime_award, sub_id, sub_uei), filed) = group
    use first <- result.try(list.first(filed))
    let first_date =
      list.fold(filed, first.sub_date, fn(earliest, r) {
        case string.compare(r.sub_date, earliest) {
          order.Lt -> r.sub_date
          _ -> earliest
        }
      })
    Ok(Subaward(
      prime_award:,
      prime_uei: first.prime_uei,
      sub_id:,
      sub_uei:,
      first_date:,
      reports: list.length(filed),
      amount: case list.all(filed, fn(r) { r.amount == first.amount }) {
        True -> Ok(first.amount)
        False -> Error(Nil)
      },
      lowest: list.fold(filed, first.amount, fn(low, r) {
        float.min(low, r.amount)
      }),
      highest: list.fold(filed, first.amount, fn(high, r) {
        float.max(high, r.amount)
      }),
    ))
  })
  |> list.sort(fn(a, b) {
    string.compare(a.prime_award, b.prime_award)
    |> order.break_tie(string.compare(a.sub_id, b.sub_id))
    |> order.break_tie(string.compare(a.sub_uei, b.sub_uei))
  })
}

/// One prime contractor paying one subcontractor.
pub type Pair {
  Pair(
    prime_uei: String,
    sub_uei: String,
    subawards: Int,
    /// The sum over the subawards whose reports agree on an amount.
    dollars: Float,
    /// Subawards left out of `dollars`.
    unsettled: Int,
  )
}

/// Every prime and subcontractor pair, largest dollars first.
pub fn pairs(all: List(Subaward)) -> List(Pair) {
  list.group(all, fn(s) { #(s.prime_uei, s.sub_uei) })
  |> dict.to_list
  |> list.map(fn(group) {
    let #(#(prime_uei, sub_uei), members) = group
    let settled = list.filter_map(members, fn(s) { s.amount })
    Pair(
      prime_uei:,
      sub_uei:,
      subawards: list.length(members),
      dollars: math.sum(settled),
      unsettled: list.length(members) - list.length(settled),
    )
  })
  |> list.sort(fn(a, b) {
    float.compare(b.dollars, a.dollars)
    |> order.break_tie(string.compare(a.prime_uei, b.prime_uei))
    |> order.break_tie(string.compare(a.sub_uei, b.sub_uei))
  })
}

/// The federal fiscal year a day falls in: October starts the next one.
pub fn fiscal_year(day: String) -> Result(Int, Nil) {
  use year <- result.try(int.parse(string.slice(day, 0, 4)))
  use month <- result.try(int.parse(string.slice(day, 5, 2)))
  case month >= 10 {
    True -> Ok(year + 1)
    False -> Ok(year)
  }
}

// --- the pull -------------------------------------------------------------------

pub type Pulled {
  Pulled(reports: Int, subawards: Int, findings: Int)
}

/// Fetch what USAspending has on record for every company in the reports:
/// its registered name, parent and address. Returns how many it has.
pub fn pull_evidence(
  conn: Connection,
  say: fn(String) -> Nil,
) -> Result(Int, String) {
  let ueis =
    federal.reports(conn)
    |> list.flat_map(fn(r) { [r.prime_uei, r.sub_uei] })
    |> list.unique
    |> list.sort(string.compare)
  federal.pull_recipients(conn, ueis, say)
}

/// File the groups of matching names, so an answer can be checked against
/// them and counted.
pub fn file_matches(conn: Connection, reports: List(Report)) -> Nil {
  lookalikes(spellings(reports))
  |> list.map(fn(group) { #(match_id(group.1), group.0) })
  |> store.replace_matches(conn, _)
}

/// Fetch the subaward reports and file what needs a person.
pub fn pull(conn: Connection) -> Result(Pulled, String) {
  use count <- result.try(federal.pull_subawards(conn))
  let reports = federal.reports(conn)
  let found = findings(reports)
  store.replace_findings(conn, findings_source, found)
  file_matches(conn, reports)
  Ok(Pulled(
    reports: count,
    subawards: list.length(subawards(reports)),
    findings: list.length(found),
  ))
}

pub fn findings(reports: List(Report)) -> List(store.Finding) {
  let unsettled =
    list.count(subawards(reports), fn(s) { s.amount == Error(Nil) })
  let alike = list.length(lookalikes(spellings(reports)))
  let no_uei =
    list.count(reports, fn(r) { r.prime_uei == "" || r.sub_uei == "" })
  [
    #(
      "sub-amounts-differ",
      unsettled,
      "Subawards whose reports state different amounts",
      "The reports do not say which amount stands, so these subawards are counted but left out of every dollar figure.",
    ),
    #(
      "sub-names-alike",
      alike,
      "Names that match under different identifiers",
      "The names are equal once punctuation and words like INC and LLC are removed, but the UEIs differ. They may be one company or two. Each card carries a suggestion and the reasons for it, from a rule or, where the rules are silent, one narrow question asked of a model; the suggestion is a guess and changes no number. The page shows what is on record for each, and joins them only when you say they are the same.",
    ),
    #(
      "sub-no-uei",
      no_uei,
      "Subaward reports without an identifier",
      "The prime contractor or the subcontractor has no UEI, so the report cannot be tied to a company.",
    ),
  ]
  |> list.filter(fn(f) { f.1 > 0 })
  |> list.map(fn(f) {
    Finding(
      id: f.0,
      problem: slug,
      title: f.2,
      reason: f.3,
      source: findings_source,
      count: f.1,
    )
  })
}

// --- the page -------------------------------------------------------------------

fn definitions() -> List(doc.Definition) {
  [
    Definition(
      term: "Reports read",
      formula: "Every subcontract report the API lists for prime contracts of type A, B, C or D with NAICS 237310 and a subaward date from 2020-10-01 to 2025-09-30.",
      columns: ["award_type_codes", "naics_codes", "time_period", "subawards"],
      note: "One industry and five fiscal years. Prime contractors file these reports themselves; a subcontract nobody reported is not here.",
    ),
    Definition(
      term: "Subaward",
      formula: "All reports with the same prime award, subaward number and subcontractor UEI are one subaward.",
      columns: [
        "prime_award_generated_internal_id", "Sub-Award ID", "Sub-Recipient UEI",
      ],
      note: "The same subaward is often reported more than once, so reports are never added up.",
    ),
    Definition(
      term: "Amount of a subaward",
      formula: "The amount on its reports, when every report states the same one.",
      columns: ["Sub-Award Amount"],
      note: "When its reports disagree, the subaward is counted but left out of every dollar figure, and listed for review.",
    ),
    Definition(
      term: "Company",
      formula: "One UEI is one company. The name shown is the spelling most reports use.",
      columns: ["Prime Award Recipient UEI", "Sub-Recipient UEI"],
      note: "UEIs you have called the same company are counted as one, under the UEI most reports use. Nothing else joins two UEIs.",
    ),
    Definition(
      term: "On record",
      formula: "The registered name, parent company and address in the company's recipient profile on USAspending, found by its UEI.",
      columns: ["name", "parent_uei", "parent_name", "location"],
      note: "A company recorded as a parent itself counts as its own parent. Two companies are in one family when they point to the same parent.",
    ),
    Definition(
      term: "Link",
      formula: "One prime contractor and one subcontractor with at least one subaward between them. Its dollars are the sum of its subawards' amounts.",
      columns: [],
      note: "",
    ),
    Definition(
      term: "Names that match",
      formula: "Upper case; & becomes AND; full stops and apostrophes removed; other punctuation becomes a space; the words INC, INCORPORATED, LLC, LLP, LP, LTD, LIMITED, CO, COMPANY, CORP, CORPORATION and THE dropped. Two UEIs match when any of their spellings come out equal.",
      columns: ["Prime Recipient Name", "Sub-Awardee Name"],
      note: "A match is a question for you, not a finding: one company can hold several UEIs, and two companies can share a name. Your answer is kept on this computer and can be undone.",
    ),
  ]
}

/// "$37,843,620": dollars to the dollar.
fn whole_dollars(x: Float) -> String {
  "$" <> thousands(float.round(x))
}

fn plural(n: Int, one: String, many: String) -> String {
  thousands(n)
  <> " "
  <> case n {
    1 -> one
    _ -> many
  }
}

/// How many distinct partners each company on one side has.
fn partners(
  links: List(Pair),
  side: fn(Pair) -> String,
) -> List(#(String, Int)) {
  list.group(links, side)
  |> dict.to_list
  |> list.map(fn(entry) { #(entry.0, list.length(entry.1)) })
}

/// Counts of companies by how many partners they have, in labelled bins.
/// Each bin is #(label, lowest, highest).
fn partner_bins(
  counts: List(#(String, Int)),
  bins: List(#(String, Int, Int)),
) -> List(#(String, Float)) {
  list.map(bins, fn(bin) {
    #(
      bin.0,
      int.to_float(list.count(counts, fn(c) { c.1 >= bin.1 && c.1 <= bin.2 })),
    )
  })
}

const no_limit = 1_000_000_000

pub fn page(conn: Connection) -> Document {
  case federal.reports(conn) {
    [] ->
      txdot.without_data(
        slug,
        title,
        question,
        doc.NoData(how: how_to_load),
        definitions(),
      )
    reports ->
      build_with(
        reports,
        federal.subawards_fetched_at(conn),
        federal.recipients(conn),
        store.verdicts(conn),
        store.readings(conn),
      )
  }
}

/// The page with nothing on record and no answers given.
pub fn build(reports: List(Report), fetched_at: String) -> Document {
  build_with(reports, fetched_at, [], [], [])
}

pub fn build_with(
  filed: List(Report),
  fetched_at: String,
  recipients: List(Recipient),
  verdicts: List(store.Verdict),
  readings: List(#(String, Float, String)),
) -> Document {
  // The groups a person may answer come from the reports as filed. The
  // numbers come from the reports with the groups called "same" joined.
  let cards = matches(filed, recipients, verdicts, readings)
  let joined = list.filter(cards, fn(m) { m.verdict == "same" })
  let reports =
    merged(
      filed,
      list.map(joined, fn(m) { list.map(m.records, fn(r) { r.uei }) }),
    )
  let filed_names = spellings(filed)
  let kin = families(filed, recipients)
  let profiled =
    list.count(recipients, fn(r) { dict.has_key(filed_names, r.uei) })
  let names = spellings(reports)
  let all = subawards(reports)
  let links = pairs(all)
  let settled = list.filter_map(all, fn(s) { s.amount })
  let unsettled = list.length(all) - list.length(settled)
  let repeats = list.length(reports) - list.length(all)
  let primes = partners(links, fn(p) { p.prime_uei })
  let subs = partners(links, fn(p) { p.sub_uei })
  let prime_awards =
    list.map(all, fn(s) { s.prime_award }) |> list.unique |> list.length
  let both = list.count(subs, fn(s) { list.any(primes, fn(p) { p.0 == s.0 }) })
  let several = list.count(subs, fn(s) { s.1 >= 2 })
  let open = list.filter(all, fn(s) { s.amount == Error(Nil) })
  let open_low = math.sum(list.map(open, fn(s) { s.lowest }))
  let open_high = math.sum(list.map(open, fn(s) { s.highest }))
  let respelled =
    dict.to_list(names)
    |> list.filter(fn(entry) { list.length(entry.1) > 1 })
    |> list.sort(fn(a, b) {
      string.compare(shown(names, a.0), shown(names, b.0))
    })

  let by_year =
    list.filter_map(all, fn(s) { fiscal_year(s.first_date) })
    |> list.group(fn(year) { year })
    |> dict.to_list
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
    |> list.map(fn(entry) {
      #("FY" <> int.to_string(entry.0), int.to_float(list.length(entry.1)))
    })
  let amount_edges = [0.0, 50_000.0, 100_000.0, 250_000.0, 1.0e6, 5.0e6]
  let amount_labels = [
    "Under $50K", "$50K–$100K", "$100K–$250K", "$250K–$1M", "$1M–$5M",
    "$5M and over",
  ]

  let link_detail = fn(p: Pair) {
    plural(p.subawards, "subaward", "subawards")
    <> case p.unsettled {
      0 -> ""
      n -> ", " <> thousands(n) <> " left out of the dollars"
    }
  }

  Document(
    slug:,
    title:,
    question:,
    state: doc.Live,
    basis: Some(
      Basis(
        source: federal.source_id,
        rows: thousands(list.length(reports))
          <> " reports of "
          <> thousands(list.length(all))
          <> " subawards: "
          <> federal.sub_cohort,
        fetched_at:,
        source_modified: "",
        excluded: [
          Excluded(
            count: repeats,
            why: "reports that repeat a subaward already counted",
          ),
          Excluded(
            count: unsettled,
            why: case unsettled {
              1 -> "subaward whose reports"
              _ -> "subawards whose reports"
            }
              <> " state different amounts: counted, but left out of the dollars",
          ),
        ],
      ),
    ),
    tiles: [
      Tile(
        label: "Subawards",
        value: Count(list.length(all)),
        sub: "from "
          <> thousands(list.length(reports))
          <> " reports, under "
          <> plural(prime_awards, "prime award", "prime awards"),
      ),
      Tile(
        label: "Subcontracted",
        value: Dollars(math.sum(settled)),
        sub: "over the "
          <> thousands(list.length(settled))
          <> " subawards whose reports agree on the amount"
          <> case open {
          [] -> ""
          _ ->
            ". The "
            <> thousands(unsettled)
            <> " that disagree would add between "
            <> whole_dollars(open_low)
            <> " and "
            <> whole_dollars(open_high)
        },
      ),
      Tile(
        label: "Prime contractors",
        value: Count(list.length(primes)),
        sub: "companies that reported a subcontract, counted by UEI",
      ),
      Tile(
        label: "Subcontractors",
        value: Count(list.length(subs)),
        sub: "counted by UEI; "
          <> thousands(both)
          <> case both {
          1 -> " is"
          _ -> " are"
        }
          <> " also a prime contractor here"
          <> case joined {
          [] -> ""
          _ ->
            "; "
            <> plural(list.length(joined), "group", "groups")
            <> " of UEIs joined by you"
        },
      ),
      Tile(
        label: "Work for several primes",
        value: case subs {
          [] -> Words("—")
          _ -> Share(int.to_float(several) /. int.to_float(list.length(subs)))
        },
        sub: thousands(several)
          <> " of "
          <> thousands(list.length(subs))
          <> " subcontractors have two or more prime contractors",
      ),
    ],
    figures: [
      Links(
        title: "The "
          <> int.to_string(int.min(chart_links, list.length(links)))
          <> " largest links, by dollars subcontracted",
        from_label: "Prime contractor",
        to_label: "Subcontractor",
        unit: doc.DollarAmounts,
        rows: list.take(links, chart_links)
          |> list.map(fn(p) {
            Link(
              from: shown(names, p.prime_uei),
              to: shown(names, p.sub_uei),
              value: p.dollars,
              detail: link_detail(p),
            )
          }),
        note: "Each band is as thick as the dollars it carries. A company's bar adds only the links shown here.",
      ),
      Columns(
        title: "Subcontractors per prime contractor",
        x_label: "Subcontractors",
        y_label: "Prime contractors",
        unit: doc.Counts,
        bars: partner_bins(primes, [
          #("1", 1, 1),
          #("2–4", 2, 4),
          #("5–9", 5, 9),
          #("10–19", 10, 19),
          #("20+", 20, no_limit),
        ]),
        expected: [],
        expected_label: "",
        note: "",
      ),
      Columns(
        title: "Prime contractors per subcontractor",
        x_label: "Prime contractors",
        y_label: "Subcontractors",
        unit: doc.Counts,
        bars: partner_bins(subs, [
          #("1", 1, 1),
          #("2", 2, 2),
          #("3", 3, 3),
          #("4", 4, 4),
          #("5+", 5, no_limit),
        ]),
        expected: [],
        expected_label: "",
        note: "",
      ),
      Columns(
        title: "Size of a subaward",
        x_label: "Amount",
        y_label: "Subawards",
        unit: doc.Counts,
        bars: list.zip(
          amount_labels,
          math.histogram(settled, amount_edges) |> list.map(int.to_float),
        ),
        expected: [],
        expected_label: "",
        note: "",
      ),
      Columns(
        title: "Subawards by fiscal year",
        x_label: "Fiscal year of the first report",
        y_label: "Subawards",
        unit: doc.Counts,
        bars: by_year,
        expected: [],
        expected_label: "",
        note: "",
      ),
    ],
    tables: [
      Table(
        title: "The largest links",
        columns: [
          Column("Prime contractor", False),
          Column("Subcontractor", False),
          Column("Subawards", True),
          Column("Amount", True),
        ],
        rows: list.take(links, table_links)
          |> list.map(fn(p) {
            [
              doc.cell(Words(shown(names, p.prime_uei))),
              doc.cell(Words(shown(names, p.sub_uei))),
              doc.cell(Count(p.subawards)),
              doc.cell(Dollars(p.dollars)),
            ]
          }),
        note: "The amount adds the link's subawards whose reports agree.",
      ),
      Table(
        title: "One identifier, several spellings",
        columns: [
          Column("UEI", False),
          Column("Spellings on the reports", False),
          Column("Reports", True),
        ],
        rows: list.map(respelled, fn(entry) {
          [
            doc.cell(Words(entry.0)),
            doc.cell(
              Words(string.join(list.map(entry.1, fn(s) { s.0 }), " · ")),
            ),
            doc.cell(Count(list.fold(entry.1, 0, fn(n, s) { n + s.1 }))),
          ]
        }),
        note: "These are joined: the UEI is the same, so the spellings are one company.",
      ),
      ..list.flatten([
        case joined {
          [] -> []
          _ -> [
            Table(
              title: "Joined by you",
              columns: [
                Column("Name", False),
                Column("UEIs counted as one company", False),
                Column("Joined on", False),
              ],
              rows: list.map(joined, fn(m) {
                [
                  doc.cell(Words(m.name)),
                  doc.cell(Words(
                    list.map(m.records, fn(r) { r.uei }) |> string.join(" · "),
                  )),
                  doc.cell(Words(string.slice(m.decided_at, 0, 10))),
                ]
              }),
              note: "Every number on this page counts each of these groups as one company. Undo an answer under \"Names that match\" to count them apart again.",
            ),
          ]
        },
        case kin {
          [] -> []
          _ -> [
            Table(
              title: "Companies that share a parent on record",
              columns: [
                Column("Parent company on record", False),
                Column("Companies in these reports", False),
                Column("Companies", True),
              ],
              rows: list.take(kin, families_shown)
                |> list.map(fn(family) {
                  [
                    doc.cell(Words(family.1)),
                    doc.cell(Words(
                      list.map(family.2, fn(uei) { shown(filed_names, uei) })
                      |> list.unique
                      |> string.join(" · "),
                    )),
                    doc.cell(Count(list.length(family.2))),
                  ]
                }),
              note: "USAspending has a profile for "
                <> thousands(profiled)
                <> " of the "
                <> thousands(dict.size(filed_names))
                <> " companies in these reports; the others have none there. "
                <> plural(list.length(kin), "family", "families")
                <> " of two or more companies here point to one parent in their USAspending profiles"
                <> case list.length(kin) > families_shown {
                True ->
                  "; the "
                  <> int.to_string(families_shown)
                  <> " largest are shown"
                False -> ""
              }
                <> ". The source states this, so it is a fact about the record. The companies are still counted apart: a parent and its subsidiary are two companies.",
            ),
          ]
        },
      ])
    ],
    matches: cards,
    readings: [],
    definitions: definitions(),
    references: [],
    sources: catalog.for_problem(slug),
    deferred: txdot.deferrals(slug),
  )
}
