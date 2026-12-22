//// What one Stats page is made of, and how it is sent to the browser. The
//// server builds a `Document`; the client has one renderer for all of them.
////
//// Numbers travel as numbers with a unit, and the client formats them. A
//// value that could not be stated is `Deferred`, with the reason.

import gleam/json.{type Json}
import gleam/option.{type Option, None, Some}
import vindor_core/stats/catalog.{type Source}

pub type Value {
  Count(Int)
  /// A fraction shown as a percentage: 0.0751 is 7.5%.
  Share(Float)
  /// A plain ratio or index, shown with two decimals.
  Ratio(Float)
  Dollars(Float)
  Words(String)
  Deferred(reason: String)
}

pub type Unit {
  Counts
  Shares
  Ratios
  DollarAmounts
}

pub type Tile {
  Tile(label: String, value: Value, sub: String)
}

pub type Figure {
  /// Vertical columns over ordered labels: a count per bin. `expected`, when
  /// not empty, is one reference value per column, drawn as a tick.
  Columns(
    title: String,
    x_label: String,
    y_label: String,
    unit: Unit,
    bars: List(#(String, Float)),
    expected: List(Float),
    expected_label: String,
    note: String,
  )
  /// Horizontal bars over named rows, largest first.
  Bars(title: String, unit: Unit, rows: List(#(String, Float)), note: String)
  /// A middle value and a low to high band per label: a median with the
  /// middle half of the values around it.
  Ranges(
    title: String,
    x_label: String,
    y_label: String,
    unit: Unit,
    rows: List(Range),
    /// A horizontal reference line and what it means.
    reference: Option(#(Float, String)),
    note: String,
  )
  /// A running total per series, each drawn as its own small chart.
  Steps(title: String, unit: Unit, series: List(Series), note: String)
  /// Flows between two columns of names, each as wide as its value.
  Links(
    title: String,
    from_label: String,
    to_label: String,
    unit: Unit,
    rows: List(Link),
    note: String,
  )
}

pub type Link {
  Link(from: String, to: String, value: Float, detail: String)
}

/// One running total, drawn as its own small chart.
pub type Series {
  Series(
    label: String,
    href: String,
    detail: String,
    /// #(YYYY-MM-DD, the running total from that day on)
    points: List(#(String, Float)),
  )
}

pub type Range {
  Range(label: String, low: Float, mid: Float, high: Float, n: Int)
}

pub type Table {
  Table(
    title: String,
    columns: List(Column),
    rows: List(List(Cell)),
    note: String,
  )
}

pub type Column {
  Column(label: String, numeric: Bool)
}

pub type Cell {
  Cell(value: Value, href: String)
}

/// A cell with no link.
pub fn cell(value: Value) -> Cell {
  Cell(value:, href: "")
}

pub type Definition {
  Definition(term: String, formula: String, columns: List(String), note: String)
}

/// A paper or page a method on the page rests on, and what was read of it.
pub type Reference {
  Reference(
    /// What on the page it is behind: "Relative distance".
    used_for: String,
    citation: String,
    /// The page that was read.
    url: String,
    /// What was read there, and what was not.
    read: String,
  )
}

pub type Excluded {
  Excluded(count: Int, why: String)
}

/// What the numbers on a page stand on.
pub type Basis {
  Basis(
    source: String,
    /// "18,888 bids in 4,139 lettings".
    rows: String,
    /// When this app fetched it.
    fetched_at: String,
    /// When the source says it last changed.
    source_modified: String,
    excluded: List(Excluded),
  )
}

pub type State {
  /// Numbers on the page come from fetched data.
  Live
  /// The data has not been fetched yet; `how` says what to run.
  NoData(how: String)
  /// This page's numbers are not built yet.
  Planned
}

pub type Document {
  Document(
    slug: String,
    title: String,
    question: String,
    state: State,
    basis: Option(Basis),
    tiles: List(Tile),
    figures: List(Figure),
    tables: List(Table),
    definitions: List(Definition),
    references: List(Reference),
    sources: List(Source),
    /// What the page leaves out, handles by a rule, or leaves to a person.
    deferred: List(catalog.Review),
    /// Groups of names that may be one company, each for a person to answer.
    matches: List(Match),
    /// Figures that rest on a model's labels, each shown with the question
    /// the model was asked and how far its answers can be trusted.
    readings: List(Reading),
  )
}

/// A model reading: figures built on labels a model gave, never a number
/// the model gave. `question` and `options` are printed as asked; `checks`
/// says, in sentences, the confidence cutoff, what share of the dollars the
/// labels cover, what was dropped, and how often a person agreed.
pub type Reading {
  Reading(
    title: String,
    model: String,
    question: String,
    options: List(#(String, String)),
    checks: List(String),
    figures: List(Figure),
  )
}

/// Names filed under several identifiers: what is on record for each, what
/// they share, and what a person has said about them.
pub type Match {
  Match(
    id: String,
    name: String,
    records: List(MatchRecord),
    /// What the records share, in sentences.
    shared: List(String),
    /// "same", "different", or "" while nobody has answered.
    verdict: String,
    decided_at: String,
    /// What the records, and a model's reading of the name, suggest.
    suggestion: Result(Suggestion, Nil),
  )
}

/// A guess about a group of matching names. `reading` says which way it
/// leans, `reasons` what it rests on, and `model` names the model whose
/// reading of the name is among the reasons ("" when none is).
pub type Suggestion {
  Suggestion(reading: String, reasons: List(String), model: String)
}

pub type MatchRecord {
  MatchRecord(
    uei: String,
    /// How the reports spell it.
    spellings: List(String),
    reports: Int,
    /// The name, parent and address on record, or "" where there is none.
    registered: String,
    parent: String,
    address: String,
    /// Its profile on USAspending.gov, or "".
    url: String,
  )
}

// --- JSON ----------------------------------------------------------------------

pub fn to_json(doc: Document) -> Json {
  let #(state, how) = case doc.state {
    Live -> #("live", "")
    NoData(how:) -> #("no-data", how)
    Planned -> #("planned", "")
  }
  json.object([
    #("slug", json.string(doc.slug)),
    #("title", json.string(doc.title)),
    #("question", json.string(doc.question)),
    #("state", json.string(state)),
    #("how", json.string(how)),
    #("basis", case doc.basis {
      Some(basis) -> basis_to_json(basis)
      None -> json.null()
    }),
    #("tiles", json.array(doc.tiles, tile_to_json)),
    #("figures", json.array(doc.figures, figure_to_json)),
    #("tables", json.array(doc.tables, table_to_json)),
    #("definitions", json.array(doc.definitions, definition_to_json)),
    #(
      "references",
      json.array(doc.references, fn(r) {
        json.object([
          #("used_for", json.string(r.used_for)),
          #("citation", json.string(r.citation)),
          #("url", json.string(r.url)),
          #("read", json.string(r.read)),
        ])
      }),
    ),
    #("sources", json.array(doc.sources, catalog.source_to_json)),
    #("deferred", json.array(doc.deferred, catalog.review_to_json)),
    #(
      "matches",
      json.array(doc.matches, fn(m) {
        json.object([
          #("id", json.string(m.id)),
          #("name", json.string(m.name)),
          #(
            "records",
            json.array(m.records, fn(r) {
              json.object([
                #("uei", json.string(r.uei)),
                #("spellings", json.array(r.spellings, json.string)),
                #("reports", json.int(r.reports)),
                #("registered", json.string(r.registered)),
                #("parent", json.string(r.parent)),
                #("address", json.string(r.address)),
                #("url", json.string(r.url)),
              ])
            }),
          ),
          #("shared", json.array(m.shared, json.string)),
          #("verdict", json.string(m.verdict)),
          #("decided_at", json.string(m.decided_at)),
          #("suggestion", case m.suggestion {
            Ok(Suggestion(reading:, reasons:, model:)) ->
              json.object([
                #("reading", json.string(reading)),
                #("reasons", json.array(reasons, json.string)),
                #("model", json.string(model)),
              ])
            Error(Nil) -> json.null()
          }),
        ])
      }),
    ),
    #(
      "readings",
      json.array(doc.readings, fn(r) {
        json.object([
          #("title", json.string(r.title)),
          #("model", json.string(r.model)),
          #("question", json.string(r.question)),
          #(
            "options",
            json.array(r.options, fn(o) {
              json.object([
                #("name", json.string(o.0)),
                #("meaning", json.string(o.1)),
              ])
            }),
          ),
          #("checks", json.array(r.checks, json.string)),
          #("figures", json.array(r.figures, figure_to_json)),
        ])
      }),
    ),
  ])
}

pub fn value_to_json(value: Value) -> Json {
  let number = fn(kind: String, n: Float) {
    json.object([#("kind", json.string(kind)), #("number", json.float(n))])
  }
  case value {
    Count(n) ->
      json.object([#("kind", json.string("count")), #("number", json.int(n))])
    Share(x) -> number("share", x)
    Ratio(x) -> number("ratio", x)
    Dollars(x) -> number("dollars", x)
    Words(text) ->
      json.object([
        #("kind", json.string("words")),
        #("text", json.string(text)),
      ])
    Deferred(reason:) ->
      json.object([
        #("kind", json.string("deferred")),
        #("reason", json.string(reason)),
      ])
  }
}

pub fn tile_to_json(tile: Tile) -> Json {
  json.object([
    #("label", json.string(tile.label)),
    #("value", value_to_json(tile.value)),
    #("sub", json.string(tile.sub)),
  ])
}

fn unit_to_json(unit: Unit) -> Json {
  json.string(case unit {
    Counts -> "count"
    Shares -> "share"
    Ratios -> "ratio"
    DollarAmounts -> "dollars"
  })
}

fn pair_to_json(pair: #(String, Float)) -> Json {
  json.object([#("label", json.string(pair.0)), #("value", json.float(pair.1))])
}

fn figure_to_json(figure: Figure) -> Json {
  case figure {
    Columns(
      title:,
      x_label:,
      y_label:,
      unit:,
      bars:,
      expected:,
      expected_label:,
      note:,
    ) ->
      json.object([
        #("kind", json.string("columns")),
        #("title", json.string(title)),
        #("x_label", json.string(x_label)),
        #("y_label", json.string(y_label)),
        #("unit", unit_to_json(unit)),
        #("bars", json.array(bars, pair_to_json)),
        #("expected", json.array(expected, json.float)),
        #("expected_label", json.string(expected_label)),
        #("note", json.string(note)),
      ])
    Bars(title:, unit:, rows:, note:) ->
      json.object([
        #("kind", json.string("bars")),
        #("title", json.string(title)),
        #("unit", unit_to_json(unit)),
        #("rows", json.array(rows, pair_to_json)),
        #("note", json.string(note)),
      ])
    Ranges(title:, x_label:, y_label:, unit:, rows:, reference:, note:) ->
      json.object([
        #("kind", json.string("ranges")),
        #("title", json.string(title)),
        #("x_label", json.string(x_label)),
        #("y_label", json.string(y_label)),
        #("unit", unit_to_json(unit)),
        #(
          "rows",
          json.array(rows, fn(r) {
            json.object([
              #("label", json.string(r.label)),
              #("low", json.float(r.low)),
              #("mid", json.float(r.mid)),
              #("high", json.float(r.high)),
              #("n", json.int(r.n)),
            ])
          }),
        ),
        #("reference", case reference {
          Some(#(at, label)) ->
            json.object([
              #("at", json.float(at)),
              #("label", json.string(label)),
            ])
          None -> json.null()
        }),
        #("note", json.string(note)),
      ])
    Steps(title:, unit:, series:, note:) ->
      json.object([
        #("kind", json.string("steps")),
        #("title", json.string(title)),
        #("unit", unit_to_json(unit)),
        #(
          "series",
          json.array(series, fn(s) {
            json.object([
              #("label", json.string(s.label)),
              #("href", json.string(s.href)),
              #("detail", json.string(s.detail)),
              #(
                "points",
                json.array(s.points, fn(p) {
                  json.object([
                    #("at", json.string(p.0)),
                    #("value", json.float(p.1)),
                  ])
                }),
              ),
            ])
          }),
        ),
        #("note", json.string(note)),
      ])
    Links(title:, from_label:, to_label:, unit:, rows:, note:) ->
      json.object([
        #("kind", json.string("links")),
        #("title", json.string(title)),
        #("from_label", json.string(from_label)),
        #("to_label", json.string(to_label)),
        #("unit", unit_to_json(unit)),
        #(
          "rows",
          json.array(rows, fn(l) {
            json.object([
              #("from", json.string(l.from)),
              #("to", json.string(l.to)),
              #("value", json.float(l.value)),
              #("detail", json.string(l.detail)),
            ])
          }),
        ),
        #("note", json.string(note)),
      ])
  }
}

fn table_to_json(table: Table) -> Json {
  json.object([
    #("title", json.string(table.title)),
    #(
      "columns",
      json.array(table.columns, fn(c) {
        json.object([
          #("label", json.string(c.label)),
          #("numeric", json.bool(c.numeric)),
        ])
      }),
    ),
    #(
      "rows",
      json.array(table.rows, fn(row) {
        json.array(row, fn(c) {
          json.object([
            #("value", value_to_json(c.value)),
            #("href", json.string(c.href)),
          ])
        })
      }),
    ),
    #("note", json.string(table.note)),
  ])
}

fn definition_to_json(d: Definition) -> Json {
  json.object([
    #("term", json.string(d.term)),
    #("formula", json.string(d.formula)),
    #("columns", json.array(d.columns, json.string)),
    #("note", json.string(d.note)),
  ])
}

fn basis_to_json(basis: Basis) -> Json {
  json.object([
    #("source", json.string(basis.source)),
    #("rows", json.string(basis.rows)),
    #("fetched_at", json.string(basis.fetched_at)),
    #("source_modified", json.string(basis.source_modified)),
    #(
      "excluded",
      json.array(basis.excluded, fn(e) {
        json.object([
          #("count", json.int(e.count)),
          #("why", json.string(e.why)),
        ])
      }),
    ),
  ])
}
