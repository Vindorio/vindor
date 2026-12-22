//// The pages built on the federal award cohort: obligation growth and
//// contract risk.
////
//// Both describe one cohort and say so. "Growth" is growth in obligations
//// after the base award; it is never called cost overrun.

import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/stats/federal.{type History}
import vindor/stats/txdot.{thousands}
import vindor_core/stats/catalog
import vindor_core/stats/doc.{
  type Document, Bars, Basis, Cell, Column, Columns, Count, Definition, Document,
  Dollars, Excluded, Range, Ranges, Series, Share, Steps, Table, Tile, Words,
}
import vindor_core/stats/math

const how_to_load = "Run `make stats-data` in the project folder. Reading the federal awards takes about four minutes the first time; the answers are kept, so later runs ask for nothing."

const cohort_short = "definitive contracts, NAICS 237310, signed in fiscal year 2021"

const band_definition = Definition(
  term: "Band and dot",
  formula: "The band runs from the 25th to the 75th percentile of the group; the dot is the median.",
  columns: [],
  note: "",
)

const cohort_definition = Definition(
  term: "Cohort",
  formula: "Every award the API returns for award type D (definitive contract), NAICS 237310 and a signing date from 2020-10-01 to 2021-09-30.",
  columns: ["award_type_codes", "naics_codes", "time_period"],
  note: "One industry and one year. The numbers describe this cohort and no other.",
)

// --- shared ---------------------------------------------------------------------

/// "FULL AND OPEN COMPETITION" -> "Full and open competition".
fn sentence(text: String) -> String {
  case string.trim(text) {
    "" -> "Not stated"
    stated ->
      string.capitalise(string.lowercase(stated))
      |> string.split(" ")
      |> list.map(fn(word) {
        case word {
          "sap" -> "SAP"
          "far" -> "FAR"
          _ -> word
        }
      })
      |> string.join(" ")
  }
}

fn band(label: String, values: List(Float)) -> Result(doc.Range, Nil) {
  case
    math.quantile(values, 0.25),
    math.median(values),
    math.quantile(values, 0.75)
  {
    Ok(low), Ok(mid), Ok(high) ->
      Ok(Range(label:, low:, mid:, high:, n: list.length(values)))
    _, _, _ -> Error(Nil)
  }
}

fn median_or(values: List(Float), make: fn(Float) -> doc.Value) -> doc.Value {
  case math.median(values) {
    Ok(x) -> make(x)
    Error(Nil) -> Words("—")
  }
}

/// A median count: "3", or "3.5" between two.
fn median_count(values: List(Int)) -> doc.Value {
  case math.median(list.map(values, int.to_float)) {
    Ok(x) ->
      Words(case x == int.to_float(float.round(x)) {
        True -> int.to_string(float.round(x))
        False -> float.to_string(x)
      })
    Error(Nil) -> Words("—")
  }
}

fn share_of(part: Int, whole: Int) -> doc.Value {
  case whole {
    0 -> Words("—")
    _ -> Share(int.to_float(part) /. int.to_float(whole))
  }
}

fn awards_word(n: Int) -> String {
  case n {
    1 -> "award"
    _ -> "awards"
  }
}

fn modifications(history: History) -> Int {
  list.count(history.actions, fn(a) { a.modification != "0" })
}

fn grew(history: History) -> Bool {
  case federal.growth(history) {
    Ok(x) -> x >. 0.0
    Error(Nil) -> False
  }
}

fn basis(conn: Connection, all: List(History), excluded: List(doc.Excluded)) {
  let actions = list.fold(all, 0, fn(n, h) { n + list.length(h.actions) })
  Basis(
    source: federal.source_id,
    rows: thousands(list.length(all))
      <> " awards and "
      <> thousands(actions)
      <> " actions: "
      <> federal.cohort,
    fetched_at: federal.fetched_at(conn),
    source_modified: "",
    excluded:,
  )
}

/// Groups, largest first; equal sizes in name order.
fn grouped(
  all: List(History),
  key: fn(History) -> String,
) -> List(#(String, List(History))) {
  list.group(all, key)
  |> dict.to_list
  |> list.sort(fn(a, b) {
    int.compare(list.length(b.1), list.length(a.1))
    |> order.break_tie(string.compare(a.0, b.0))
  })
}

// --- page 3: cost overrun -------------------------------------------------------

const overrun_slug = "cost-overrun"

const overrun_title = "Cost overrun"

const overrun_question = "How far do obligations grow past the base award?"

fn overrun_definitions() -> List(doc.Definition) {
  [
    cohort_definition,
    Definition(
      term: "Base award",
      formula: "The action numbered modification 0, and what it obligated.",
      columns: ["modification_number", "federal_action_obligation"],
      note: "",
    ),
    Definition(
      term: "Obligated to date",
      formula: "The sum of federal_action_obligation over every action on the award.",
      columns: ["federal_action_obligation"],
      note: "",
    ),
    Definition(
      term: "Obligation growth",
      formula: "(obligated to date − base) ÷ base.",
      columns: [],
      note: "This is growth in obligations, not cost overrun: an option exercised as planned counts the same as an overrun.",
    ),
    Definition(
      term: "Ceiling",
      formula: "Base and all options: what the award comes to if every option is exercised. At award, it is the value the base action set; now, it is the value on the award's record.",
      columns: ["base_and_all_options_value", "base_and_all_options"],
      note: "The ceiling at award comes from USAspending's transaction file, the only place it is published.",
    ),
    Definition(
      term: "Ceiling growth",
      formula: "(ceiling now − ceiling at award) ÷ ceiling at award. For the cohort: the same on the sums.",
      columns: [],
      note: "The closest measure to cost overrun this data holds. It still counts work added by a modification the same as a higher price for the same work.",
    ),
    Definition(
      term: "Type of modification",
      formula: "The reason for modification recorded on each action after the base award: an option exercised, work added, a change order, funding only, a close-out, and so on. Growth it adds = the net obligation of a type's actions ÷ the obligations at award.",
      columns: ["action_type", "action_type_description"],
      note: "USAspending's action_type is the contract record's Reason for Modification. It names the kind of change, not whether it was planned or fairly priced.",
    ),
    band_definition,
  ]
}

fn size_group(base: Float) -> Int {
  case base {
    b if b <. 100_000.0 -> 0
    b if b <. 1_000_000.0 -> 1
    b if b <. 10_000_000.0 -> 2
    _ -> 3
  }
}

fn size_label(group: Int) -> String {
  case group {
    0 -> "Under $100K"
    1 -> "$100K–$1M"
    2 -> "$1M–$10M"
    _ -> "$10M and over"
  }
}

fn award_url(id: String) -> String {
  "https://www.usaspending.gov/award/" <> id
}

/// The running total of an award's obligations, one point per day it changed.
fn running_total(history: History) -> List(#(String, Float)) {
  list.sort(history.actions, fn(a, b) {
    string.compare(a.action_date, b.action_date)
  })
  |> list.fold(#([], 0.0), fn(acc, action) {
    let total = acc.1 +. action.obligation
    case acc.0 {
      [#(day, _), ..earlier] if day == action.action_date -> #(
        [#(day, total), ..earlier],
        total,
      )
      points -> #([#(action.action_date, total), ..points], total)
    }
  })
  |> fn(acc) { list.reverse(acc.0) }
}

/// "1.3%": a part of a whole, to one decimal.
fn percent_of(part: Int, whole: Int) -> String {
  case whole {
    0 -> "—"
    _ -> {
      let tenths =
        float.round(int.to_float(part) /. int.to_float(whole) *. 1000.0)
      int.to_string(tenths / 10) <> "." <> int.to_string(tenths % 10) <> "%"
    }
  }
}

fn percent(x: Float) -> String {
  let tenths = float.round(float.absolute_value(x) *. 1000.0)
  case x <. 0.0 {
    True -> "−"
    False -> "+"
  }
  <> thousands(tenths / 10)
  <> "."
  <> int.to_string(tenths % 10)
  <> "%"
}

pub fn cost_overrun(conn: Connection) -> Document {
  case federal.records(conn) {
    [] ->
      txdot.without_data(
        overrun_slug,
        overrun_title,
        overrun_question,
        doc.NoData(how: how_to_load),
        overrun_definitions(),
      )
    all -> {
      let no_base = list.count(all, fn(h) { federal.base(h) == Error(Nil) })
      // An award with its base, total and growth, when growth is defined.
      let measured =
        list.filter_map(all, fn(h) {
          use start <- result.try(federal.base(h))
          use growth <- result.try(federal.growth(h))
          Ok(#(h, start, federal.obligated(h), growth))
        })
      let zero_base = list.length(all) - no_base - list.length(measured)
      let growths = list.map(measured, fn(m) { m.3 })
      let at_award = math.sum(list.map(measured, fn(m) { m.1 }))
      let to_date = math.sum(list.map(measured, fn(m) { m.2 }))
      let rose = list.count(growths, fn(g) { g >. 0.0 })
      let fell = list.count(growths, fn(g) { g <. 0.0 })
      let flat = list.length(growths) - rose - fell

      let edges = [0.0, 0.05, 0.1, 0.25, 0.5, 1.0]
      let labels = ["0–5%", "5–10%", "10–25%", "25–50%", "50–100%", "100%+"]
      let bins = fn(of: List(Float)) {
        let down = list.count(of, fn(g) { g <. 0.0 })
        let up = list.filter(of, fn(g) { g >. 0.0 })
        list.flatten([
          [
            #("Fell", int.to_float(down)),
            #(
              "No change",
              int.to_float(list.length(of) - down - list.length(up)),
            ),
          ],
          list.zip(labels, math.histogram(up, edges) |> list.map(int.to_float)),
        ])
      }
      let growth_bins = bins(growths)

      // The ceiling: what the award may come to, at award and now. An award
      // with its two ceilings and the growth between them.
      let ceilings =
        list.filter_map(all, fn(h) {
          use start <- result.try(h.ceiling_at_award)
          use growth <- result.try(federal.ceiling_growth(h))
          Ok(#(h, start, h.award.ceiling, growth))
        })
      let ceiling_growths = list.map(ceilings, fn(c) { c.3 })
      let ceiling_at_award = math.sum(list.map(ceilings, fn(c) { c.1 }))
      let ceiling_now = math.sum(list.map(ceilings, fn(c) { c.2 }))
      let ceiling_rose = list.count(ceiling_growths, fn(g) { g >. 0.0 })
      let ceiling_fell = list.count(ceiling_growths, fn(g) { g <. 0.0 })
      // Obligations rose and the ceiling did not: money added under a
      // price that was already agreed.
      let funded_only =
        list.count(ceilings, fn(c) {
          case federal.growth(c.0) {
            Ok(g) -> g >. 0.0 && c.3 <=. 0.0
            Error(Nil) -> False
          }
        })
      let ceiling_tiles = case ceilings {
        [] -> []
        _ -> [
          Tile(
            label: "Ceiling growth",
            value: case ceiling_at_award >. 0.0 {
              True ->
                Share({ ceiling_now -. ceiling_at_award } /. ceiling_at_award)
              False -> Words("—")
            },
            sub: "the ceilings of "
              <> thousands(list.length(ceilings))
              <> " awards, now against at award: what the contracts may come to",
          ),
          Tile(
            label: "Ceilings that rose",
            value: share_of(ceiling_rose, list.length(ceilings)),
            sub: thousands(ceiling_rose)
              <> " rose, "
              <> thousands(list.length(ceilings) - ceiling_rose - ceiling_fell)
              <> " did not change, "
              <> thousands(ceiling_fell)
              <> " fell",
          ),
        ]
      }
      let ceiling_figures = case ceilings {
        [] -> []
        _ -> [
          Columns(
            title: "Ceiling growth per award",
            x_label: "Ceiling now against the ceiling at award",
            y_label: "Awards",
            unit: doc.Counts,
            bars: bins(ceiling_growths),
            expected: [],
            expected_label: "",
            note: "In "
              <> thousands(funded_only)
              <> " "
              <> awards_word(funded_only)
              <> " obligations rose and the ceiling did not: money was added under a price already agreed. A ceiling can also rise because work was added, so this is growth in price, not proof of overrun.",
          ),
        ]
      }
      let by_ceiling =
        list.sort(ceilings, fn(a, b) { float.compare(b.2 -. b.1, a.2 -. a.1) })
        |> list.take(15)
        |> list.map(fn(c) {
          let #(h, start, now, growth) = c
          [
            Cell(value: Words(h.award.piid), href: award_url(h.award.id)),
            doc.cell(Words(h.award.sub_agency)),
            doc.cell(Words(h.award.date_signed)),
            doc.cell(Dollars(start)),
            doc.cell(Dollars(now)),
            doc.cell(Share(growth)),
            doc.cell(Count(modifications(h))),
          ]
        })
      let ceiling_tables = case by_ceiling {
        [] -> []
        _ -> [
          Table(
            title: "Awards whose ceiling rose most in dollars",
            columns: [
              Column("Award", False),
              Column("Agency", False),
              Column("Signed", False),
              Column("Ceiling at award", True),
              Column("Ceiling now", True),
              Column("Growth", True),
              Column("Modifications", True),
            ],
            rows: by_ceiling,
            note: "Each award links to its page on USAspending.gov.",
          ),
        ]
      }
      let by_size =
        list.group(measured, fn(m) { size_group(m.1) })
        |> dict.to_list
        |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
        |> list.filter_map(fn(g) {
          band(size_label(g.0), list.map(g.1, fn(m) { m.3 }))
        })

      // Every action after the base award, by type.
      let changes =
        list.flat_map(all, fn(h) {
          list.filter(h.actions, fn(a) { a.modification != "0" })
          |> list.map(fn(a) { #(h.award.id, a) })
        })
      let by_type =
        list.group(changes, fn(c) { sentence({ c.1 }.action_type_description) })
        |> dict.to_list
        |> list.sort(fn(a, b) {
          int.compare(list.length(b.1), list.length(a.1))
        })
      // The same actions on the awards whose growth is defined. A type's net
      // obligation over the obligations at award is the growth it adds, so
      // the types add up to the cohort's growth.
      let growth_changes =
        list.flat_map(measured, fn(m) {
          let #(h, _, _, _) = m
          list.filter(h.actions, fn(a) { a.modification != "0" })
          |> list.map(fn(a) { #(h.award.id, a) })
        })
      let growth_row = fn(name: String, rows: List(#(String, federal.Action))) {
        let net = math.sum(list.map(rows, fn(c) { { c.1 }.obligation }))
        [
          doc.cell(Words(name)),
          doc.cell(Count(list.length(rows))),
          doc.cell(Count(
            list.map(rows, fn(c) { c.0 }) |> list.unique |> list.length,
          )),
          doc.cell(Dollars(net)),
          doc.cell(case at_award >. 0.0 {
            True -> Share(net /. at_award)
            False -> Words("—")
          }),
        ]
      }
      let growth_by_type =
        list.group(growth_changes, fn(c) {
          sentence({ c.1 }.action_type_description)
        })
        |> dict.to_list
        |> list.map(fn(g) {
          #(g, math.sum(list.map(g.1, fn(c) { { c.1 }.obligation })))
        })
        |> list.sort(fn(a, b) {
          float.compare(b.1, a.1)
          |> order.break_tie(string.compare(a.0.0, b.0.0))
        })
        |> list.map(fn(g) { growth_row(g.0.0, g.0.1) })
      let type_rows = case growth_changes {
        [] -> []
        _ ->
          list.append(growth_by_type, [
            growth_row("All modifications", growth_changes),
          ])
      }
      let type_note =
        "Over the "
        <> thousands(list.length(measured))
        <> " awards whose growth is defined. Growth it adds: the type's net obligation ÷ the obligations at award, so the types add up to the growth of all of them, "
        <> case at_award >. 0.0 {
          True -> percent({ to_date -. at_award } /. at_award)
          False -> "—"
        }
        <> ". The type is the reason for modification the contracting officer recorded. It says what kind of change it was, not whether it was planned or whether the same work came to cost more."

      let by_dollars =
        list.sort(measured, fn(a, b) { float.compare(b.2 -. b.1, a.2 -. a.1) })
      let largest =
        list.take(by_dollars, 15)
        |> list.map(fn(m) {
          let #(h, start, total, growth) = m
          [
            Cell(value: Words(h.award.piid), href: award_url(h.award.id)),
            doc.cell(Words(h.award.sub_agency)),
            doc.cell(Words(h.award.date_signed)),
            doc.cell(Dollars(start)),
            doc.cell(Dollars(total)),
            doc.cell(Share(growth)),
            doc.cell(Count(modifications(h))),
          ]
        })
      let lines =
        list.take(by_dollars, 6)
        |> list.map(fn(m) {
          let #(h, _, _, growth) = m
          Series(
            label: h.award.piid,
            href: award_url(h.award.id),
            detail: h.award.sub_agency <> " · " <> percent(growth),
            points: running_total(h),
          )
        })

      Document(
        slug: overrun_slug,
        title: overrun_title,
        question: overrun_question,
        state: doc.Live,
        basis: Some(
          basis(conn, all, [
            Excluded(
              count: no_base,
              why: awards_word(no_base) <> " without one base action: no growth",
            ),
            Excluded(
              count: zero_base,
              why: awards_word(zero_base)
                <> " whose base action obligated nothing: growth undefined",
            ),
          ]),
        ),
        tiles: [
          Tile(
            label: "Awards",
            value: Count(list.length(all)),
            sub: cohort_short,
          ),
          Tile(
            label: "Obligated at award",
            value: Dollars(at_award),
            sub: "sum of the base actions, over "
              <> thousands(list.length(measured))
              <> " awards",
          ),
          Tile(
            label: "Obligated to date",
            value: Dollars(to_date),
            sub: case at_award >. 0.0 {
              True ->
                percent({ to_date -. at_award } /. at_award)
                <> " against the amount at award"
              False -> ""
            },
          ),
          Tile(
            label: "Obligation growth",
            value: median_or(growths, Share),
            sub: "median award; growth after the base award, not cost overrun",
          ),
          Tile(
            label: "Awards that grew",
            value: share_of(rose, list.length(growths)),
            sub: thousands(rose)
              <> " grew, "
              <> thousands(flat)
              <> " did not change, "
              <> thousands(fell)
              <> " fell",
          ),
          ..ceiling_tiles
        ],
        figures: list.flatten([
          [
            Columns(
              title: "Obligation growth per award",
              x_label: "Growth after the base award",
              y_label: "Awards",
              unit: doc.Counts,
              bars: growth_bins,
              expected: [],
              expected_label: "",
              note: "",
            ),
          ],
          ceiling_figures,
          [
            Ranges(
              title: "Obligation growth, by size of the base award",
              x_label: "Obligated at award",
              y_label: "Growth after the base award",
              unit: doc.Shares,
              rows: by_size,
              reference: None,
              note: "",
            ),
            Steps(
              title: "Obligations over time: the six awards that grew most in dollars",
              unit: doc.DollarAmounts,
              series: lines,
              note: "Each chart has its own scales. The line steps on the day an action changed the total.",
            ),
            Bars(
              title: "Actions after the base award, by type",
              unit: doc.Counts,
              rows: list.map(by_type, fn(g) {
                #(g.0, int.to_float(list.length(g.1)))
              }),
              note: "",
            ),
          ],
        ]),
        tables: list.flatten([
          ceiling_tables,
          [
            Table(
              title: "Obligation growth, by type of modification",
              columns: [
                Column("Type of modification", False),
                Column("Actions", True),
                Column("Awards", True),
                Column("Net obligation", True),
                Column("Growth it adds", True),
              ],
              rows: type_rows,
              note: type_note,
            ),
            Table(
              title: "Awards with the largest growth in dollars",
              columns: [
                Column("Award", False),
                Column("Agency", False),
                Column("Signed", False),
                Column("At award", True),
                Column("To date", True),
                Column("Growth", True),
                Column("Modifications", True),
              ],
              rows: largest,
              note: "Each award links to its page on USAspending.gov.",
            ),
          ],
        ]),
        definitions: overrun_definitions(),
        references: [],
        matches: [],
        readings: [],
        sources: catalog.for_problem(overrun_slug),
        deferred: txdot.deferrals(overrun_slug),
      )
    }
  }
}

// --- page 4: contract risk ------------------------------------------------------

const risk_slug = "contract-risk"

const risk_title = "Contract risk"

const risk_question = "How do pricing type and competition relate to growth and terminations?"

fn risk_definitions() -> List(doc.Definition) {
  [
    cohort_definition,
    Definition(
      term: "Pricing type, extent competed, procedure, offers",
      formula: "Read from the award's latest transaction.",
      columns: [
        "type_of_contract_pricing", "extent_competed", "solicitation_procedures",
        "number_of_offers_received",
      ],
      note: "",
    ),
    Definition(
      term: "Grew",
      formula: "The share of a group's awards whose obligations to date are above the base award.",
      columns: ["federal_action_obligation"],
      note: "Awards with no base, or a base of zero, count as not grown.",
    ),
    Definition(
      term: "Terminated",
      formula: "The award has an action of type E (default), F (convenience) or X (cause). Its kind is the type of that action; the date is the action date of the first one.",
      columns: ["action_type", "action_date"],
      note: "The types are the contract record's Reason for Modification, as USAspending publishes it.",
    ),
    band_definition,
  ]
}

fn offers_group(offers: Int) -> Int {
  case offers {
    1 -> 1
    2 -> 2
    n if n <= 4 -> 3
    _ -> 5
  }
}

fn offers_label(group: Int) -> String {
  case group {
    1 -> "1"
    2 -> "2"
    3 -> "3–4"
    _ -> "5+"
  }
}

/// One table row describing a group of awards.
fn summary(name: String, group: List(History)) -> List(doc.Cell) {
  let offers =
    list.filter_map(group, fn(h) { option.to_result(h.award.offers, Nil) })
  [
    doc.cell(Words(name)),
    doc.cell(Count(list.length(group))),
    doc.cell(median_count(offers)),
    doc.cell(share_of(list.count(group, grew), list.length(group))),
    doc.cell(median_or(list.filter_map(group, federal.growth), Share)),
    doc.cell(median_count(list.map(group, modifications))),
    doc.cell(Count(list.count(group, federal.terminated))),
  ]
}

const summary_columns = [
  Column("Awards", True),
  Column("Median offers", True),
  Column("Grew", True),
  Column("Median growth", True),
  Column("Median modifications", True),
  Column("Terminated", True),
]

pub fn contract_risk(conn: Connection) -> Document {
  case federal.records(conn) {
    [] ->
      txdot.without_data(
        risk_slug,
        risk_title,
        risk_question,
        doc.NoData(how: how_to_load),
        risk_definitions(),
      )
    all -> {
      let count = list.length(all)
      let with_offers =
        list.filter_map(all, fn(h) {
          use offers <- result.try(option.to_result(h.award.offers, Nil))
          Ok(#(h, offers))
        })
      let no_offers = count - list.length(with_offers)
      let one_offer = list.count(with_offers, fn(p) { p.1 == 1 })
      let terminated = list.count(all, federal.terminated)
      // Each kind of termination: the awards that have it and its actions.
      let kinds =
        list.map(federal.termination_kinds, fn(kind) {
          let #(code, name) = kind
          let pairs =
            list.flat_map(all, fn(h) {
              federal.termination_actions(h)
              |> list.filter(fn(a) { a.action_type == code })
              |> list.map(fn(a) { #(h.award.id, a) })
            })
          #(code, name, pairs)
        })
      let kind_awards = fn(pairs: List(#(String, federal.Action))) {
        list.map(pairs, fn(p) { p.0 }) |> list.unique |> list.length
      }
      let kind_words =
        list.map(kinds, fn(k) {
          thousands(kind_awards(k.2)) <> " " <> string.lowercase(k.1)
        })
        |> string.join(", ")
      let kind_rows =
        list.map(kinds, fn(k) {
          let #(code, name, pairs) = k
          [
            doc.cell(Words(name)),
            doc.cell(Words(code)),
            doc.cell(Count(kind_awards(pairs))),
            doc.cell(Count(list.length(pairs))),
            doc.cell(
              Dollars(math.sum(list.map(pairs, fn(p) { { p.1 }.obligation }))),
            ),
          ]
        })
      let kind_name = fn(code: String) {
        list.key_find(federal.termination_kinds, code) |> result.unwrap(code)
      }
      let ended =
        list.filter_map(all, fn(h) {
          case federal.termination_actions(h) {
            [] -> Error(Nil)
            [first, ..] as actions -> Ok(#(h, first, actions))
          }
        })
        |> list.sort(fn(a, b) {
          string.compare({ a.1 }.action_date, { b.1 }.action_date)
          |> order.break_tie(string.compare(
            { a.0 }.award.piid,
            { b.0 }.award.piid,
          ))
        })
      let ended_rows =
        list.take(ended, 25)
        |> list.map(fn(e) {
          let #(h, first, actions) = e
          [
            Cell(value: Words(h.award.piid), href: award_url(h.award.id)),
            doc.cell(Words(h.award.sub_agency)),
            doc.cell(Words(h.award.date_signed)),
            doc.cell(Words(
              list.map(actions, fn(a) { kind_name(a.action_type) })
              |> list.unique
              |> string.join(", "),
            )),
            doc.cell(Words(first.action_date)),
            doc.cell(case federal.base(h) {
              Ok(start) -> Dollars(start)
              Error(Nil) -> Words("—")
            }),
            doc.cell(Dollars(federal.obligated(h))),
          ]
        })
      let termination_tables = case ended {
        [] -> []
        _ -> [
          Table(
            title: "Terminations, by kind",
            columns: [
              Column("Kind", False),
              Column("Action type", False),
              Column("Awards", True),
              Column("Actions", True),
              Column("Net obligation of the actions", True),
            ],
            rows: kind_rows,
            note: "A termination may be complete or partial, and the record does not say which. An award ended in part and then again counts under each kind it has. Default and cause end a contract because the contractor did not perform (cause is the form used for commercial products and services); convenience ends it because the government chose to, and is no finding against the contractor.",
          ),
          Table(
            title: "Terminated awards",
            columns: [
              Column("Award", False),
              Column("Agency", False),
              Column("Signed", False),
              Column("Kind", False),
              Column("Terminated", False),
              Column("At award", True),
              Column("Obligated to date", True),
            ],
            rows: ended_rows,
            note: case list.length(ended) > 25 {
              True ->
                "The first 25 of "
                <> thousands(list.length(ended))
                <> ", by the date of the first termination. "
              False -> ""
            }
              <> "Terminated is the date of the first termination action. Each award links to its page on USAspending.gov.",
          ),
        ]
      }
      let by_pricing = grouped(all, fn(h) { sentence(h.award.pricing) })
      let by_competed = grouped(all, fn(h) { sentence(h.award.competed) })
      let by_procedure = grouped(all, fn(h) { sentence(h.award.procedures) })
      let by_offers =
        list.group(with_offers, fn(p) { offers_group(p.1) })
        |> dict.to_list
        |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
        |> list.map(fn(g) { #(offers_label(g.0), list.map(g.1, fn(p) { p.0 })) })
      let top_pricing = case by_pricing {
        [#(name, group), ..] -> #(name, list.length(group))
        [] -> #("", 0)
      }

      let offer_columns =
        math.upto(1, 10)
        |> list.map(fn(n) {
          case n {
            10 -> #(
              "10+",
              int.to_float(list.count(with_offers, fn(p) { p.1 >= 10 })),
            )
            _ -> #(
              int.to_string(n),
              int.to_float(list.count(with_offers, fn(p) { p.1 == n })),
            )
          }
        })
      let counts = fn(groups: List(#(String, List(History)))) {
        list.map(groups, fn(g) { #(g.0, int.to_float(list.length(g.1))) })
      }
      let table = fn(title: String, first: String, groups, note: String) {
        Table(
          title:,
          columns: [Column(first, False), ..summary_columns],
          rows: list.map(groups, fn(g: #(String, List(History))) {
            summary(g.0, g.1)
          }),
          note:,
        )
      }

      Document(
        slug: risk_slug,
        title: risk_title,
        question: risk_question,
        state: doc.Live,
        basis: Some(
          basis(conn, all, [
            Excluded(
              count: no_offers,
              why: awards_word(no_offers)
                <> " that do not state the offers received: left out of the offers figures",
            ),
          ]),
        ),
        tiles: [
          Tile(label: "Awards", value: Count(count), sub: cohort_short),
          Tile(
            label: "One offer",
            value: share_of(one_offer, list.length(with_offers)),
            sub: thousands(one_offer)
              <> " of "
              <> thousands(list.length(with_offers))
              <> " awards that state the offers received",
          ),
          Tile(
            label: "Offers received",
            value: median_count(list.map(with_offers, fn(p) { p.1 })),
            sub: "median per award",
          ),
          Tile(
            label: "Terminated",
            value: Count(terminated),
            sub: "awards with a termination: "
              <> kind_words
              <> "; "
              <> percent_of(terminated, count)
              <> " of this cohort, not a rate for all federal contracts",
          ),
          Tile(
            label: top_pricing.0,
            value: share_of(top_pricing.1, count),
            sub: "the most common type of contract pricing",
          ),
        ],
        figures: [
          Bars(
            title: "Awards by extent competed",
            unit: doc.Counts,
            rows: counts(by_competed),
            note: "",
          ),
          Bars(
            title: "Awards by solicitation procedure",
            unit: doc.Counts,
            rows: counts(by_procedure),
            note: "",
          ),
          Columns(
            title: "Offers received",
            x_label: "Offers received",
            y_label: "Awards",
            unit: doc.Counts,
            bars: offer_columns,
            expected: [],
            expected_label: "",
            note: "",
          ),
          Ranges(
            title: "Obligation growth, by offers received",
            x_label: "Offers received",
            y_label: "Growth after the base award",
            unit: doc.Shares,
            rows: list.filter_map(by_offers, fn(g) {
              band(g.0, list.filter_map(g.1, federal.growth))
            }),
            reference: None,
            note: "",
          ),
        ],
        tables: list.append(termination_tables, [
          table(
            "By offers received",
            "Offers",
            by_offers,
            "These tables describe one cohort. They cannot separate moral hazard from adverse selection; that question is in the review queue.",
          ),
          table("By extent competed", "Extent competed", by_competed, ""),
          table(
            "By type of contract pricing",
            "Pricing",
            by_pricing,
            case top_pricing.1 * 20 >= count * 19 {
              True ->
                "Nearly every award in this cohort has the same pricing type, so pricing types cannot be compared here."
              False -> ""
            },
          ),
        ]),
        definitions: risk_definitions(),
        references: [],
        matches: [],
        readings: [],
        sources: catalog.for_problem(risk_slug),
        deferred: txdot.deferrals(risk_slug),
      )
    }
  }
}
