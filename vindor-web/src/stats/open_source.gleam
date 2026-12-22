//// Build in the open: live federal software contracts ranked by how much of
//// an opening they leave for an open-source replacement, with the headline
//// counts above them. Every reason is a signal from public data, shown in
//// words. The list can be narrowed to one agency or one signal, and a panel
//// at the bottom says how it was counted. No amount, price or rate of any
//// award is on this page, and no contract here is called a failure.

import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import gleam/uri
import lustre/attribute.{class}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import remote.{type Remote, Failed, Loaded, Loading, NotAsked}
import ui/kit
import ui_system/alert
import ui_system/field
import ui_system/icon
import ui_system/layout/cluster
import ui_system/layout/stack
import ui_system/role
import ui_system/select
import ui_system/table
import vindor_core/api/open_candidates.{
  type Candidate, type Counts, type Listing,
}
import vindor_core/candidates

/// How many candidates the page asks for.
pub const limit = 50

/// What the list is narrowed to: an agency's name, a signal's code and an
/// alternatives-feed entry id, each "" for all of them.
pub type Filters {
  Filters(agency: String, signal: String, entry: String)
}

/// The list unfiltered.
pub const no_filters = Filters(agency: "", signal: "", entry: "")

/// What to ask the server for the list under `filters`.
pub fn path(filters: Filters) -> String {
  let param = fn(name: String, value: String) {
    case value {
      "" -> ""
      _ -> "&" <> name <> "=" <> uri.percent_encode(value)
    }
  }
  "/api/open-candidates?limit="
  <> int.to_string(limit)
  <> param("agency", filters.agency)
  <> param("signal", filters.signal)
  <> param("entry", filters.entry)
}

/// The filters a link's query string asks for: `?signal=` and `?entry=`
/// (an agency is never linked to). Anything else, or none at all, is
/// `no_filters`.
pub fn filters_from_query(query: String) -> Filters {
  let params = uri.parse_query(query) |> result.unwrap([])
  let get = fn(key) { list.key_find(params, key) |> result.unwrap("") }
  Filters(agency: "", signal: get("signal"), entry: get("entry"))
}

/// The signals a reader can narrow the list to: code and plain words, in the
/// order the chips come in.
pub fn signal_choices() -> List(#(String, String)) {
  [
    #(candidates.kind_code(candidates.Custom), "Custom software work"),
    #(candidates.kind_code(candidates.OneWay), "Not competed or one offer"),
    #(
      candidates.kind_code(candidates.Hold),
      "Same company there 8 years or more",
    ),
    #(candidates.kind_code(candidates.Rebid), "Ends in 6 to 18 months"),
    #(candidates.kind_code(candidates.Shared), "Other offices buy similar work"),
    #(candidates.kind_code(candidates.Cited), "Cited record"),
  ]
}

/// WCBT's open alternatives list.
pub const wcbt_list_url = "https://wecouldhavebuiltthat.github.io/alternatives/"

/// The entry's own page on WCBT, for the cited-record chip's link.
pub fn wcbt_entry_url(entry_id: String) -> String {
  wcbt_list_url <> entry_id <> "/"
}

/// The screen. `on_agency` and `on_signal` take the value a reader picked.
pub fn view(
  state: Remote(Listing),
  filters: Filters,
  on_agency on_agency: fn(String) -> msg,
  on_signal on_signal: fn(String) -> msg,
) -> Element(msg) {
  stack.stack([stack.relaxed()], [
    kit.page_head(
      "Stats",
      "Contracts the public could build in the open",
      "Live federal software contracts ranked by how much of an opening they leave for an open-source replacement. Every reason is a fact from public data; no prices, and no contract here is a failure.",
      [],
    ),
    html.p([class("section-lede")], [
      html.text("Some incumbents have a cited record on "),
      html.a(
        [
          attribute.href(wcbt_list_url),
          attribute.target("_blank"),
          attribute.rel("noopener noreferrer"),
        ],
        [
          html.text("We Could've Built That"),
        ],
      ),
      html.text(", a list of government software built or bought in the open."),
    ]),
    case state {
      NotAsked | Loading -> html.p([class("muted")], [html.text("Loading…")])
      Failed(_) ->
        alert.alert([role.danger()], [
          alert.indicator(icon.exclamation_triangle([])),
          alert.content([], [
            html.text("Couldn't load the list. Try again later."),
          ]),
        ])
      Loaded(listing) -> listing_view(listing, filters, on_agency, on_signal)
    },
  ])
}

fn listing_view(
  listing: Listing,
  filters: Filters,
  on_agency: fn(String) -> msg,
  on_signal: fn(String) -> msg,
) -> Element(msg) {
  case listing.built {
    "" ->
      alert.polite([role.warning(), alert.soft()], [
        alert.indicator(icon.exclamation_triangle([])),
        alert.content([], [
          html.text(
            "The list hasn't been built yet. It is built each night from the contract data.",
          ),
        ]),
      ])
    _ ->
      stack.stack([stack.relaxed()], [
        counts_view(listing.counts),
        ranked(listing, filters, on_agency, on_signal),
        how_it_was_counted(listing),
      ])
  }
}

/// `part` as a whole-number share of `whole`: "41%". "0%" when `whole` is 0.
pub fn percent(part: Int, whole: Int) -> String {
  case whole > 0 {
    True -> int.to_string({ part * 200 + whole } / { whole * 2 }) <> "%"
    False -> "0%"
  }
}

fn counts_view(counts: Counts) -> Element(msg) {
  let live = counts.live_software
  kit.panel("The headline counts", [
    html.div([class("tiles")], [
      kit.tile(
        "Live software contracts",
        kit.thousands(live),
        "Federal awards for software work that have not ended.",
      ),
      kit.tile(
        "Not competed",
        percent(counts.not_competed, live),
        kit.thousands(counts.not_competed) <> " awarded without competition.",
      ),
      kit.tile(
        "One offer",
        percent(counts.one_offer, live),
        kit.thousands(counts.one_offer) <> " drew a single offer.",
      ),
      kit.tile(
        "Offices buying",
        kit.thousands(counts.offices),
        "Contracting offices holding at least one.",
      ),
      kit.tile(
        "Ending in 6 to 18 months",
        kit.thousands(counts.rebid_soon),
        "Likely to be rebid soon.",
      ),
    ]),
  ])
}

fn filters_view(
  listing: Listing,
  filters: Filters,
  on_agency: fn(String) -> msg,
  on_signal: fn(String) -> msg,
) -> Element(msg) {
  let pick = fn(
    id: String,
    label: String,
    on: fn(String) -> msg,
    options: List(Element(msg)),
  ) {
    field.wired(
      [field.eyebrow()],
      id:,
      label: [html.text(label)],
      help: [],
      error: [],
      control: fn(wiring) {
        select.select([select.small(), event.on_change(on), ..wiring], options)
      },
    )
  }
  cluster.cluster([class("open-source-filters")], [
    pick("open-source-agency", "Agency", on_agency, [
      select.option("", "All agencies", selected: filters.agency == ""),
      ..list.map(listing.agencies, fn(agency) {
        select.option(
          agency.0,
          agency.0 <> " (" <> kit.thousands(agency.1) <> ")",
          selected: filters.agency == agency.0,
        )
      })
    ]),
    pick("open-source-signal", "Signal", on_signal, [
      select.option("", "All signals", selected: filters.signal == ""),
      ..list.map(signal_choices(), fn(choice) {
        select.option(choice.0, choice.1, selected: filters.signal == choice.0)
      })
    ]),
  ])
}

fn ranked(
  listing: Listing,
  filters: Filters,
  on_agency: fn(String) -> msg,
  on_signal: fn(String) -> msg,
) -> Element(msg) {
  let shown = list.length(listing.candidates)
  let columns = [
    "Office",
    "What the award says",
    "Incumbent",
    "Ends",
    "Signals",
  ]
  kit.panel("Ranked by their openings", [
    stack.stack([], [
      filters_view(listing, filters, on_agency, on_signal),
      case listing.total, filters == no_filters {
        0, False ->
          html.p([class("muted")], [
            html.text("No contracts match these filters."),
          ])
        0, True ->
          html.p([class("muted")], [html.text("No contracts in the list.")])
        _, _ -> table_view(listing, shown, columns)
      },
    ]),
  ])
}

fn table_view(
  listing: Listing,
  shown: Int,
  columns: List(String),
) -> Element(msg) {
  stack.stack([], [
    html.p([class("section-lede")], [
      html.text(
        "Showing "
        <> kit.thousands(shown)
        <> " of "
        <> kit.thousands(listing.total)
        <> ".",
      ),
    ]),
    table.scroll(
      [
        class("table-scroll"),
        attribute.attribute("aria-label", "Ranked contracts"),
      ],
      [
        table.table([table.compact()], [
          table.head([], [
            table.row(
              [],
              list.map(columns, fn(c) { table.header([], [html.text(c)]) }),
            ),
          ]),
          table.body([], list.map(listing.candidates, candidate_row)),
        ]),
      ],
    ),
  ])
}

/// The code list, each signal's rule, the data dates, the rules' version and
/// the JSON the list is drawn from.
fn how_it_was_counted(listing: Listing) -> Element(msg) {
  let codes = fn(items: List(String)) { string.join(items, ", ") }
  let rule = fn(name: String, text: String) {
    html.li([], [html.strong([], [html.text(name <> ": ")]), html.text(text)])
  }
  kit.panel("How it was counted", [
    stack.stack([], [
      html.p([], [
        html.text(
          "A contract is on the list when it has not ended and its work is software: NAICS "
          <> codes(candidates.software_naics)
          <> " or any NAICS starting 5415, or a product and service code starting "
          <> string.join(candidates.software_psc_prefixes, " or ")
          <> " (IT services, IT equipment and software).",
        ),
      ]),
      html.ul([class("open-source-rules")], [
        rule(
          "Custom software work",
          "NAICS 541511 (custom programming), or a product and service code starting DA or D3.",
        ),
        rule(
          "Not competed or one offer",
          "The award was not competed (extent competed "
            <> codes(candidates.not_competed_codes)
            <> "), or it drew a single offer.",
        ),
        rule(
          "Same company there 8 years or more",
          "The company's first award at this office started eight years ago or more.",
        ),
        rule(
          "Ends in 6 to 18 months",
          "The current end date, or the potential one when that is empty, is 180 to 540 days away, so a rebid is likely.",
        ),
        rule(
          "Other offices buy similar work",
          "At least "
            <> int.to_string(candidates.shared_need_offices)
            <> " other offices hold a live software contract whose description means nearly the same thing (cosine "
            <> float.to_string(candidates.shared_need_cosine)
            <> " or more between the two descriptions' vectors).",
        ),
      ]),
      html.p([], [
        html.text(
          "Ranked by how many signals a contract shows, then by the soonest end date. Counted from awards with actions from "
          <> listing.data_from
          <> " to "
          <> listing.data_to
          <> "; the list was built on "
          <> string.slice(listing.built, 0, 10)
          <> ", with the rules of "
          <> listing.rules_version
          <> ".",
        ),
      ]),
      html.p([], [
        html.text("The same list as open data: "),
        // Served by the server, so a plain link.
        html.a([attribute.href("/api/open-candidates")], [
          html.text("/api/open-candidates"),
        ]),
        html.text("."),
      ]),
    ]),
  ])
}

/// The shared-need chip, opening to the other offices that buy similar
/// work: "Office name — Agency", closest first. A native disclosure, so no
/// state.
fn buyers(words: String, buyers: List(#(String, String))) -> Element(msg) {
  html.details([class("candidate-buyers")], [
    html.summary([], [kit.chip(words)]),
    html.ul(
      [],
      list.map(buyers, fn(buyer) {
        let text = case buyer.1 {
          "" -> buyer.0
          agency -> buyer.0 <> " — " <> agency
        }
        // Names in capitals read as small capitals, as in the office column.
        html.li([attribute.classes([#("caps", kit.shouts(text))])], [
          html.text(text),
        ])
      }),
    ),
  ])
}

fn candidate_row(candidate: Candidate) -> Element(msg) {
  let caps = fn(text: String) {
    attribute.classes([#("caps", kit.shouts(text))])
  }
  table.row([class("candidate")], [
    table.cell([caps(candidate.office_name)], [
      html.text(candidate.office_name),
    ]),
    table.cell([], [html.text(candidate.text)]),
    table.cell([caps(candidate.company)], [
      case candidate.uei {
        "" -> html.text(candidate.company)
        uei ->
          // A page the server draws, so a plain link.
          html.a([attribute.href("/company/" <> uei)], [
            html.text(candidate.company),
          ])
      },
    ]),
    table.cell([], [html.text(candidate.end_date)]),
    table.cell([], [
      cluster.cluster(
        [cluster.space("6px")],
        list.map(candidate.signals, fn(signal) {
          case signal.0 == candidates.kind_code(candidates.Cited) {
            True ->
              // WCBT's own page, so a plain link.
              html.a([attribute.href(wcbt_entry_url(candidate.cited_entry))], [
                kit.chip(signal.1),
              ])
            False ->
              case
                signal.0 == candidates.kind_code(candidates.Shared),
                candidate.buyers
              {
                True, [_, ..] -> buyers(signal.1, candidate.buyers)
                _, _ -> kit.chip(signal.1)
              }
          }
        }),
      ),
    ]),
  ])
}
