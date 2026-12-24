//// What the Stats API sends, as the page reads it: plain types with a
//// decoder for each. `vindor_core/stats/doc` and `vindor_core/stats/catalog`
//// write these shapes; the round trip is tested in `stats_api_test`.

import gleam/dynamic/decode.{type Decoder}
import gleam/float
import gleam/option.{type Option}
import vindor_core/api/wire.{number}

pub type Value {
  Count(Int)
  /// A fraction shown as a percentage.
  Share(Float)
  Ratio(Float)
  Dollars(Float)
  Words(String)
  /// Not stated, and why.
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
  Bars(title: String, unit: Unit, rows: List(#(String, Float)), note: String)
  /// One running total per series, each drawn as its own small chart.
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
  Ranges(
    title: String,
    x_label: String,
    y_label: String,
    unit: Unit,
    rows: List(Range),
    reference: Option(#(Float, String)),
    note: String,
  )
}

pub type Series {
  Series(
    label: String,
    href: String,
    detail: String,
    /// #(YYYY-MM-DD, the running total from that day on)
    points: List(#(String, Float)),
  )
}

pub type Link {
  Link(from: String, to: String, value: Float, detail: String)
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

pub type Definition {
  Definition(term: String, formula: String, columns: List(String), note: String)
}

/// A paper or page a method rests on, and what was read of it.
pub type Reference {
  Reference(used_for: String, citation: String, url: String, read: String)
}

pub type Excluded {
  Excluded(count: Int, why: String)
}

pub type Basis {
  Basis(
    source: String,
    rows: String,
    fetched_at: String,
    source_modified: String,
    excluded: List(Excluded),
  )
}

pub type Fact {
  /// Read at the source.
  Checked(label: String, value: String, source_url: String)
  /// The source gives no figure: what it says, and what the data pulls saw.
  Seen(label: String, value: String, source_url: String, observed: String)
  /// Left out, with the reason.
  Unchecked(label: String, reason: String)
}

pub type Source {
  Source(
    id: String,
    name: String,
    publisher: String,
    url: String,
    format: String,
    /// "open", "key", "paid" or "restricted".
    access: String,
    access_note: String,
    /// "confirmed", "corrected", "partly" or "unverified".
    verdict: String,
    verdict_note: String,
    live: Bool,
    problems: List(String),
    summary: String,
    facts: List(Fact),
    checked_on: String,
  )
}

pub type Document {
  Document(
    slug: String,
    title: String,
    question: String,
    /// "live", "no-data" or "planned".
    state: String,
    how: String,
    basis: Option(Basis),
    tiles: List(Tile),
    figures: List(Figure),
    tables: List(Table),
    definitions: List(Definition),
    references: List(Reference),
    sources: List(Source),
    /// What the page leaves out, handles by a rule or leaves to a person.
    deferred: List(Review),
    /// Groups of names that may be one company, each for a person to answer.
    matches: List(Match),
    /// Figures that rest on a model's labels, with the question it was asked.
    readings: List(Reading),
  )
}

/// A model reading: figures built on a model's labels, the question and
/// options as asked, and sentences on how far the labels can be trusted.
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
/// they share, and what a person has said.
pub type Match {
  Match(
    id: String,
    name: String,
    records: List(MatchRecord),
    shared: List(String),
    /// "same", "different", or "" while nobody has answered.
    verdict: String,
    decided_at: String,
    /// What the records, and a model's reading of the name, suggest.
    suggestion: Option(Suggestion),
  )
}

/// A guess about a group of matching names: which way it leans, what it
/// rests on, and the model whose reading is among the reasons ("" if none).
pub type Suggestion {
  Suggestion(reading: String, reasons: List(String), model: String)
}

pub type MatchRecord {
  MatchRecord(
    uei: String,
    spellings: List(String),
    reports: Int,
    /// The name, parent and address on record; "" where there is none.
    registered: String,
    parent: String,
    address: String,
    url: String,
  )
}

/// One problem on the overview.
pub type Card {
  Card(
    slug: String,
    title: String,
    question: String,
    state: String,
    headline: Option(Tile),
    deferred: Int,
  )
}

pub type Index {
  Index(
    problems: List(Card),
    sources: Int,
    live_sources: Int,
    review: Settled,
    checked_on: String,
    /// Each data pull and when it last ran: #(label, ISO time or "").
    fetched: List(#(String, String)),
  )
}

/// How many review items ended each way.
pub type Settled {
  Settled(in_app: Int, handled: Int, left_out: Int, yours: Int)
}

pub type Review {
  Review(
    id: String,
    problem: String,
    /// "method", "source" or "data".
    kind: String,
    title: String,
    reason: String,
    count: Int,
    /// "in-app", "handled", "left-out" or "yours".
    outcome: String,
    /// Where it lives in the app: #(label, path).
    links: List(#(String, String)),
    /// Why it is left out.
    reasons: List(String),
    /// What would change the outcome.
    needs: String,
    /// Whether /stats/review/<id> has a page of its own.
    detail: Bool,
  )
}

// --- decoders ---------------------------------------------------------------

fn whole() -> Decoder(Int) {
  decode.one_of(decode.int, [decode.float |> decode.map(float.round)])
}

fn value_decoder() -> Decoder(Value) {
  use kind <- decode.field("kind", decode.string)
  case kind {
    "count" -> {
      use n <- decode.field("number", whole())
      decode.success(Count(n))
    }
    "share" -> {
      use x <- decode.field("number", number())
      decode.success(Share(x))
    }
    "ratio" -> {
      use x <- decode.field("number", number())
      decode.success(Ratio(x))
    }
    "dollars" -> {
      use x <- decode.field("number", number())
      decode.success(Dollars(x))
    }
    "words" -> {
      use text <- decode.field("text", decode.string)
      decode.success(Words(text))
    }
    "deferred" -> {
      use reason <- decode.field("reason", decode.string)
      decode.success(Deferred(reason))
    }
    _ -> decode.failure(Words(""), "a value kind")
  }
}

fn tile_decoder() -> Decoder(Tile) {
  use label <- decode.field("label", decode.string)
  use value <- decode.field("value", value_decoder())
  use sub <- decode.field("sub", decode.string)
  decode.success(Tile(label:, value:, sub:))
}

fn unit_decoder() -> Decoder(Unit) {
  use text <- decode.then(decode.string)
  case text {
    "count" -> decode.success(Counts)
    "share" -> decode.success(Shares)
    "ratio" -> decode.success(Ratios)
    "dollars" -> decode.success(DollarAmounts)
    _ -> decode.failure(Counts, "a unit")
  }
}

fn pair_decoder() -> Decoder(#(String, Float)) {
  use label <- decode.field("label", decode.string)
  use value <- decode.field("value", number())
  decode.success(#(label, value))
}

fn figure_decoder() -> Decoder(Figure) {
  use kind <- decode.field("kind", decode.string)
  use title <- decode.field("title", decode.string)
  use unit <- decode.field("unit", unit_decoder())
  use note <- decode.field("note", decode.string)
  case kind {
    "columns" -> {
      use x_label <- decode.field("x_label", decode.string)
      use y_label <- decode.field("y_label", decode.string)
      use bars <- decode.field("bars", decode.list(pair_decoder()))
      use expected <- decode.field("expected", decode.list(number()))
      use expected_label <- decode.field("expected_label", decode.string)
      decode.success(Columns(
        title:,
        x_label:,
        y_label:,
        unit:,
        bars:,
        expected:,
        expected_label:,
        note:,
      ))
    }
    "bars" -> {
      use rows <- decode.field("rows", decode.list(pair_decoder()))
      decode.success(Bars(title:, unit:, rows:, note:))
    }
    "steps" -> {
      use series <- decode.field(
        "series",
        decode.list({
          use label <- decode.field("label", decode.string)
          use href <- decode.field("href", decode.string)
          use detail <- decode.field("detail", decode.string)
          use points <- decode.field(
            "points",
            decode.list({
              use at <- decode.field("at", decode.string)
              use value <- decode.field("value", number())
              decode.success(#(at, value))
            }),
          )
          decode.success(Series(label:, href:, detail:, points:))
        }),
      )
      decode.success(Steps(title:, unit:, series:, note:))
    }
    "links" -> {
      use from_label <- decode.field("from_label", decode.string)
      use to_label <- decode.field("to_label", decode.string)
      use rows <- decode.field(
        "rows",
        decode.list({
          use from <- decode.field("from", decode.string)
          use to <- decode.field("to", decode.string)
          use value <- decode.field("value", number())
          use detail <- decode.field("detail", decode.string)
          decode.success(Link(from:, to:, value:, detail:))
        }),
      )
      decode.success(Links(title:, from_label:, to_label:, unit:, rows:, note:))
    }
    "ranges" -> {
      use x_label <- decode.field("x_label", decode.string)
      use y_label <- decode.field("y_label", decode.string)
      use rows <- decode.field("rows", decode.list(range_decoder()))
      use reference <- decode.field(
        "reference",
        decode.optional({
          use at <- decode.field("at", number())
          use label <- decode.field("label", decode.string)
          decode.success(#(at, label))
        }),
      )
      decode.success(Ranges(
        title:,
        x_label:,
        y_label:,
        unit:,
        rows:,
        reference:,
        note:,
      ))
    }
    _ -> decode.failure(Bars(title:, unit:, rows: [], note:), "a figure kind")
  }
}

fn range_decoder() -> Decoder(Range) {
  use label <- decode.field("label", decode.string)
  use low <- decode.field("low", number())
  use mid <- decode.field("mid", number())
  use high <- decode.field("high", number())
  use n <- decode.field("n", whole())
  decode.success(Range(label:, low:, mid:, high:, n:))
}

fn table_decoder() -> Decoder(Table) {
  use title <- decode.field("title", decode.string)
  use columns <- decode.field(
    "columns",
    decode.list({
      use label <- decode.field("label", decode.string)
      use numeric <- decode.field("numeric", decode.bool)
      decode.success(Column(label:, numeric:))
    }),
  )
  use rows <- decode.field(
    "rows",
    decode.list(
      decode.list({
        use value <- decode.field("value", value_decoder())
        use href <- decode.field("href", decode.string)
        decode.success(Cell(value:, href:))
      }),
    ),
  )
  use note <- decode.field("note", decode.string)
  decode.success(Table(title:, columns:, rows:, note:))
}

fn definition_decoder() -> Decoder(Definition) {
  use term <- decode.field("term", decode.string)
  use formula <- decode.field("formula", decode.string)
  use columns <- decode.field("columns", decode.list(decode.string))
  use note <- decode.field("note", decode.string)
  decode.success(Definition(term:, formula:, columns:, note:))
}

fn basis_decoder() -> Decoder(Basis) {
  use source <- decode.field("source", decode.string)
  use rows <- decode.field("rows", decode.string)
  use fetched_at <- decode.field("fetched_at", decode.string)
  use source_modified <- decode.field("source_modified", decode.string)
  use excluded <- decode.field(
    "excluded",
    decode.list({
      use count <- decode.field("count", whole())
      use why <- decode.field("why", decode.string)
      decode.success(Excluded(count:, why:))
    }),
  )
  decode.success(Basis(source:, rows:, fetched_at:, source_modified:, excluded:))
}

fn fact_decoder() -> Decoder(Fact) {
  use label <- decode.field("label", decode.string)
  use status <- decode.field("status", decode.string)
  case status {
    "verified" -> {
      use value <- decode.field("value", decode.string)
      use source_url <- decode.field("source_url", decode.string)
      decode.success(Checked(label:, value:, source_url:))
    }
    "observed" -> {
      use value <- decode.field("value", decode.string)
      use source_url <- decode.field("source_url", decode.string)
      use observed <- decode.field("observed", decode.string)
      decode.success(Seen(label:, value:, source_url:, observed:))
    }
    _ -> {
      use reason <- decode.field("reason", decode.string)
      decode.success(Unchecked(label:, reason:))
    }
  }
}

pub fn source_decoder() -> Decoder(Source) {
  use id <- decode.field("id", decode.string)
  use name <- decode.field("name", decode.string)
  use publisher <- decode.field("publisher", decode.string)
  use url <- decode.field("url", decode.string)
  use format <- decode.field("format", decode.string)
  use access <- decode.field("access", decode.string)
  use access_note <- decode.field("access_note", decode.string)
  use verdict <- decode.field("verdict", decode.string)
  use verdict_note <- decode.field("verdict_note", decode.string)
  use live <- decode.field("live", decode.bool)
  use problems <- decode.field("problems", decode.list(decode.string))
  use summary <- decode.field("summary", decode.string)
  use facts <- decode.field("facts", decode.list(fact_decoder()))
  use checked_on <- decode.field("checked_on", decode.string)
  decode.success(Source(
    id:,
    name:,
    publisher:,
    url:,
    format:,
    access:,
    access_note:,
    verdict:,
    verdict_note:,
    live:,
    problems:,
    summary:,
    facts:,
    checked_on:,
  ))
}

pub fn document_decoder() -> Decoder(Document) {
  use slug <- decode.field("slug", decode.string)
  use title <- decode.field("title", decode.string)
  use question <- decode.field("question", decode.string)
  use state <- decode.field("state", decode.string)
  use how <- decode.field("how", decode.string)
  use basis <- decode.field("basis", decode.optional(basis_decoder()))
  use tiles <- decode.field("tiles", decode.list(tile_decoder()))
  use figures <- decode.field("figures", decode.list(figure_decoder()))
  use tables <- decode.field("tables", decode.list(table_decoder()))
  use definitions <- decode.field(
    "definitions",
    decode.list(definition_decoder()),
  )
  use references <- decode.field(
    "references",
    decode.list({
      use used_for <- decode.field("used_for", decode.string)
      use citation <- decode.field("citation", decode.string)
      use url <- decode.field("url", decode.string)
      use read <- decode.field("read", decode.string)
      decode.success(Reference(used_for:, citation:, url:, read:))
    }),
  )
  use sources <- decode.field("sources", decode.list(source_decoder()))
  use deferred <- decode.field("deferred", decode.list(review_item_decoder()))
  use matches <- decode.field(
    "matches",
    decode.list({
      use id <- decode.field("id", decode.string)
      use name <- decode.field("name", decode.string)
      use records <- decode.field(
        "records",
        decode.list({
          use uei <- decode.field("uei", decode.string)
          use spellings <- decode.field("spellings", decode.list(decode.string))
          use reports <- decode.field("reports", whole())
          use registered <- decode.field("registered", decode.string)
          use parent <- decode.field("parent", decode.string)
          use address <- decode.field("address", decode.string)
          use url <- decode.field("url", decode.string)
          decode.success(MatchRecord(
            uei:,
            spellings:,
            reports:,
            registered:,
            parent:,
            address:,
            url:,
          ))
        }),
      )
      use shared <- decode.field("shared", decode.list(decode.string))
      use verdict <- decode.field("verdict", decode.string)
      use decided_at <- decode.field("decided_at", decode.string)
      use suggestion <- decode.field(
        "suggestion",
        decode.optional({
          use reading <- decode.field("reading", decode.string)
          use reasons <- decode.field("reasons", decode.list(decode.string))
          use model <- decode.field("model", decode.string)
          decode.success(Suggestion(reading:, reasons:, model:))
        }),
      )
      decode.success(Match(
        id:,
        name:,
        records:,
        shared:,
        verdict:,
        decided_at:,
        suggestion:,
      ))
    }),
  )
  use readings <- decode.field(
    "readings",
    decode.list({
      use title <- decode.field("title", decode.string)
      use model <- decode.field("model", decode.string)
      use question <- decode.field("question", decode.string)
      use options <- decode.field(
        "options",
        decode.list({
          use name <- decode.field("name", decode.string)
          use meaning <- decode.field("meaning", decode.string)
          decode.success(#(name, meaning))
        }),
      )
      use checks <- decode.field("checks", decode.list(decode.string))
      use figures <- decode.field("figures", decode.list(figure_decoder()))
      decode.success(Reading(
        title:,
        model:,
        question:,
        options:,
        checks:,
        figures:,
      ))
    }),
  )
  decode.success(Document(
    matches:,
    readings:,
    references:,
    slug:,
    title:,
    question:,
    state:,
    how:,
    basis:,
    tiles:,
    figures:,
    tables:,
    definitions:,
    sources:,
    deferred:,
  ))
}

pub fn index_decoder() -> Decoder(Index) {
  use problems <- decode.field(
    "problems",
    decode.list({
      use slug <- decode.field("slug", decode.string)
      use title <- decode.field("title", decode.string)
      use question <- decode.field("question", decode.string)
      use state <- decode.field("state", decode.string)
      use headline <- decode.field("headline", decode.optional(tile_decoder()))
      use deferred <- decode.field("deferred", whole())
      decode.success(Card(
        slug:,
        title:,
        question:,
        state:,
        headline:,
        deferred:,
      ))
    }),
  )
  use sources <- decode.field("sources", whole())
  use live_sources <- decode.field("live_sources", whole())
  use review <- decode.field("review", {
    use in_app <- decode.field("in_app", whole())
    use handled <- decode.field("handled", whole())
    use left_out <- decode.field("left_out", whole())
    use yours <- decode.field("yours", whole())
    decode.success(Settled(in_app:, handled:, left_out:, yours:))
  })
  use checked_on <- decode.field("checked_on", decode.string)
  use fetched <- decode.field(
    "fetched",
    decode.list({
      use label <- decode.field("label", decode.string)
      use at <- decode.field("at", decode.string)
      decode.success(#(label, at))
    }),
  )
  decode.success(Index(
    problems:,
    sources:,
    live_sources:,
    review:,
    checked_on:,
    fetched:,
  ))
}

pub fn sources_decoder() -> Decoder(List(Source)) {
  decode.at(["sources"], decode.list(source_decoder()))
}

pub fn review_decoder() -> Decoder(List(Review)) {
  decode.at(["items"], decode.list(review_item_decoder()))
}

fn review_item_decoder() -> Decoder(Review) {
  use id <- decode.field("id", decode.string)
  use problem <- decode.field("problem", decode.string)
  use kind <- decode.field("kind", decode.string)
  use title <- decode.field("title", decode.string)
  use reason <- decode.field("reason", decode.string)
  use count <- decode.field("count", whole())
  use outcome <- decode.field("outcome", decode.string)
  use links <- decode.field(
    "links",
    decode.list({
      use label <- decode.field("label", decode.string)
      use href <- decode.field("href", decode.string)
      decode.success(#(label, href))
    }),
  )
  use reasons <- decode.field("reasons", decode.list(decode.string))
  use needs <- decode.field("needs", decode.string)
  use detail <- decode.field("detail", decode.bool)
  decode.success(Review(
    id:,
    problem:,
    kind:,
    title:,
    reason:,
    count:,
    outcome:,
    links:,
    reasons:,
    needs:,
    detail:,
  ))
}
