//// The Stats wire format, end to end: what the server writes with
//// `vindor_core/stats/doc` and `catalog`, the page reads with
//// `vindor_core/api/stats`. A field renamed on one side fails here.

import gleam/json
import gleam/list
import gleam/option.{None, Some}
import vindor_core/api/stats as api
import vindor_core/stats/catalog
import vindor_core/stats/doc

fn every_value() -> List(doc.Value) {
  [
    doc.Count(7),
    doc.Share(0.0751),
    doc.Ratio(1.25),
    doc.Dollars(1500.5),
    doc.Words("about half"),
    doc.Deferred(reason: "not fetched yet"),
  ]
}

fn sample() -> doc.Document {
  doc.Document(
    slug: "sample",
    title: "A sample page",
    question: "Does every part survive the trip?",
    state: doc.NoData(how: "make stats-data"),
    basis: Some(
      doc.Basis(
        source: "USAspending",
        rows: "12 rows",
        fetched_at: "2026-12-16",
        source_modified: "2026-12-01",
        excluded: [doc.Excluded(count: 2, why: "no amount")],
      ),
    ),
    tiles: list.map(every_value(), fn(value) {
      doc.Tile(label: "tile", value:, sub: "sub")
    }),
    figures: [
      doc.Columns(
        title: "columns",
        x_label: "x",
        y_label: "y",
        unit: doc.Counts,
        bars: [#("1", 3.0)],
        expected: [2.5],
        expected_label: "Benford",
        note: "",
      ),
      doc.Bars(title: "bars", unit: doc.Shares, rows: [#("a", 0.5)], note: ""),
      doc.Ranges(
        title: "ranges",
        x_label: "x",
        y_label: "y",
        unit: doc.DollarAmounts,
        rows: [doc.Range(label: "r", low: 1.0, mid: 2.0, high: 3.0, n: 4)],
        reference: Some(#(2.0, "median")),
        note: "",
      ),
      doc.Steps(
        title: "steps",
        unit: doc.Ratios,
        series: [
          doc.Series(label: "s", href: "/s", detail: "", points: [
            #("2025", 1.0),
          ]),
        ],
        note: "",
      ),
      doc.Links(
        title: "links",
        from_label: "from",
        to_label: "to",
        unit: doc.Counts,
        rows: [doc.Link(from: "a", to: "b", value: 2.0, detail: "")],
        note: "",
      ),
    ],
    tables: [
      doc.Table(
        title: "table",
        columns: [doc.Column(label: "n", numeric: True)],
        rows: [list.map(every_value(), doc.cell)],
        note: "",
      ),
    ],
    definitions: [
      doc.Definition(term: "t", formula: "a / b", columns: ["a", "b"], note: ""),
    ],
    references: [
      doc.Reference(used_for: "u", citation: "c", url: "https://x", read: "r"),
    ],
    sources: catalog.sources(),
    deferred: catalog.reviews(),
    matches: [
      doc.Match(
        id: "m1",
        name: "ACME",
        records: [
          doc.MatchRecord(
            uei: "U1",
            spellings: ["ACME", "Acme Inc"],
            reports: 3,
            registered: "",
            parent: "",
            address: "",
            url: "",
          ),
        ],
        shared: ["address"],
        verdict: "",
        decided_at: "",
        suggestion: Ok(doc.Suggestion(
          reading: "same",
          reasons: ["r"],
          model: "jev",
        )),
      ),
      doc.Match(
        id: "m2",
        name: "Other",
        records: [],
        shared: [],
        verdict: "different",
        decided_at: "2026-12-01",
        suggestion: Error(Nil),
      ),
    ],
    readings: [
      doc.Reading(
        title: "reading",
        model: "jev",
        question: "When?",
        options: [#("early", "first"), #("late", "last")],
        checks: ["Only answers at 0.7 or more are used."],
        figures: [
          doc.Bars(title: "b", unit: doc.Shares, rows: [#("a", 0.5)], note: ""),
        ],
      ),
    ],
  )
}

pub fn a_document_reads_back_whole_test() {
  let sent = sample()
  let assert Ok(got) =
    sent |> doc.to_json |> json.to_string |> json.parse(api.document_decoder())

  assert got.slug == sent.slug
  assert got.title == sent.title
  assert got.question == sent.question
  assert got.how == "make stats-data"
  assert option.is_some(got.basis)
  assert list.length(got.tiles) == list.length(sent.tiles)
  assert list.length(got.figures) == list.length(sent.figures)
  assert list.length(got.tables) == 1
  assert list.length(got.definitions) == 1
  assert list.length(got.references) == 1
  assert list.length(got.sources) == list.length(sent.sources)
  assert list.length(got.deferred) == list.length(sent.deferred)
  assert list.length(got.matches) == 2
}

pub fn a_model_reading_keeps_its_question_and_checks_test() {
  let assert Ok(got) =
    sample()
    |> doc.to_json
    |> json.to_string
    |> json.parse(api.document_decoder())
  let assert [reading] = got.readings
  assert reading.model == "jev"
  assert reading.question == "When?"
  assert reading.options == [#("early", "first"), #("late", "last")]
  assert reading.checks == ["Only answers at 0.7 or more are used."]
  assert list.length(reading.figures) == 1
}

pub fn every_value_keeps_its_kind_test() {
  let assert Ok(got) =
    sample()
    |> doc.to_json
    |> json.to_string
    |> json.parse(api.document_decoder())
  let values = list.map(got.tiles, fn(tile) { tile.value })
  assert values
    == [
      api.Count(7),
      api.Share(0.0751),
      api.Ratio(1.25),
      api.Dollars(1500.5),
      api.Words("about half"),
      api.Deferred(reason: "not fetched yet"),
    ]
}

pub fn every_figure_keeps_its_kind_test() {
  let assert Ok(got) =
    sample()
    |> doc.to_json
    |> json.to_string
    |> json.parse(api.document_decoder())
  let kinds =
    list.map(got.figures, fn(figure) {
      case figure {
        api.Columns(..) -> "columns"
        api.Bars(..) -> "bars"
        api.Ranges(..) -> "ranges"
        api.Steps(..) -> "steps"
        api.Links(..) -> "links"
      }
    })
  assert kinds == ["columns", "bars", "ranges", "steps", "links"]
}

pub fn a_match_without_a_suggestion_reads_as_none_test() {
  let assert Ok(got) =
    sample()
    |> doc.to_json
    |> json.to_string
    |> json.parse(api.document_decoder())
  let suggestions = list.map(got.matches, fn(match) { match.suggestion })
  assert suggestions
    == [
      Some(api.Suggestion(reading: "same", reasons: ["r"], model: "jev")),
      None,
    ]
}

pub fn the_source_list_reads_back_test() {
  let body =
    json.object([
      #("checked_on", json.string(catalog.checked_on)),
      #("sources", json.array(catalog.sources(), catalog.source_to_json)),
    ])
  let assert Ok(got) =
    body |> json.to_string |> json.parse(api.sources_decoder())
  assert list.map(got, fn(source) { source.id })
    == list.map(catalog.sources(), fn(source) { source.id })
}

pub fn the_review_queue_reads_back_test() {
  let body =
    json.object([
      #("items", json.array(catalog.reviews(), catalog.review_to_json)),
    ])
  let assert Ok(got) =
    body |> json.to_string |> json.parse(api.review_decoder())
  assert list.map(got, fn(review) { review.id })
    == list.map(catalog.reviews(), fn(review) { review.id })
}
