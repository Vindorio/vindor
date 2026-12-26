//// San Francisco city software contracts: live supplier contracts from
//// DataSF, narrowed by department or by the signal they show (sole source,
//// a rebid likely soon, the same supplier at several departments). Every
//// signal is a fact from the public listing, shown in words. No amount,
//// price or rate of any contract is on this page.

import gleam/int
import gleam/list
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
import vindor_core/api/sf_contracts.{type Contract, type Listing}
import vindor_core/sf_contracts as core

/// How many contracts the page asks for.
pub const limit = 50

/// What the list is narrowed to: a department's name and a signal's code,
/// each "" for all of them.
pub type Filters {
  Filters(department: String, signal: String)
}

/// The list unfiltered.
pub const no_filters = Filters(department: "", signal: "")

/// What to ask the server for the list under `filters`.
pub fn path(filters: Filters) -> String {
  let param = fn(name: String, value: String) {
    case value {
      "" -> ""
      _ -> "&" <> name <> "=" <> uri.percent_encode(value)
    }
  }
  "/api/sf-contracts?limit="
  <> int.to_string(limit)
  <> param("department", filters.department)
  <> param("signal", filters.signal)
}

/// The signals a reader can narrow the list to: code and plain words.
pub fn signal_choices() -> List(#(String, String)) {
  [
    #(core.code(core.SoleSource), "Sole source"),
    #(core.code(core.RebidSoon(ends: "")), "Ends in 6 to 18 months"),
    #(
      core.code(core.SeveralDepartments(count: 0)),
      "Same supplier at several departments",
    ),
  ]
}

/// The screen.
pub fn view(
  state: Remote(Listing),
  filters: Filters,
  on_department on_department: fn(String) -> msg,
  on_signal on_signal: fn(String) -> msg,
) -> Element(msg) {
  stack.stack([stack.relaxed()], [
    kit.page_head(
      "Stats",
      "San Francisco city software contracts",
      "Live supplier contracts for software work, from DataSF. Every signal is a fact from the public listing; no prices, and no contract here is called a failure.",
      [],
    ),
    case state {
      NotAsked | Loading -> html.p([class("muted")], [html.text("Loading…")])
      Failed(_) ->
        alert.alert([role.danger()], [
          alert.indicator(icon.exclamation_triangle([])),
          alert.content([], [
            html.text("Couldn't load the list. Try again later."),
          ]),
        ])
      Loaded(listing) ->
        listing_view(listing, filters, on_department, on_signal)
    },
  ])
}

fn listing_view(
  listing: Listing,
  filters: Filters,
  on_department: fn(String) -> msg,
  on_signal: fn(String) -> msg,
) -> Element(msg) {
  case listing.as_of {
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
      kit.panel("San Francisco city software contracts", [
        stack.stack([], [
          filters_view(listing, filters, on_department, on_signal),
          case listing.total, filters == no_filters {
            0, False ->
              html.p([class("muted")], [
                html.text("No contracts match these filters."),
              ])
            0, True ->
              html.p([class("muted")], [html.text("No contracts in the list.")])
            _, _ -> table_view(listing)
          },
        ]),
      ])
  }
}

fn filters_view(
  listing: Listing,
  filters: Filters,
  on_department: fn(String) -> msg,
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
    pick("sf-contracts-department", "Department", on_department, [
      select.option("", "All departments", selected: filters.department == ""),
      ..list.map(listing.departments, fn(department) {
        select.option(
          department,
          department,
          selected: filters.department == department,
        )
      })
    ]),
    pick("sf-contracts-signal", "Signal", on_signal, [
      select.option("", "All signals", selected: filters.signal == ""),
      ..list.map(signal_choices(), fn(choice) {
        select.option(choice.0, choice.1, selected: filters.signal == choice.0)
      })
    ]),
  ])
}

fn table_view(listing: Listing) -> Element(msg) {
  let shown = list.length(listing.contracts)
  let columns = [
    "Title",
    "Department",
    "Ends",
    "Signals",
    "Prime",
  ]
  stack.stack([], [
    html.p([class("section-lede")], [
      html.text(
        "Showing "
        <> kit.thousands(shown)
        <> " of "
        <> kit.thousands(listing.total)
        <> ". As of "
        <> listing.as_of
        <> ".",
      ),
    ]),
    table.scroll(
      [
        class("table-scroll"),
        attribute.attribute(
          "aria-label",
          "San Francisco city software contracts",
        ),
      ],
      [
        table.table([table.compact()], [
          table.head([], [
            table.row(
              [],
              list.map(columns, fn(c) { table.header([], [html.text(c)]) }),
            ),
          ]),
          table.body([], list.map(listing.contracts, contract_row)),
        ]),
      ],
    ),
  ])
}

fn contract_row(contract: Contract) -> Element(msg) {
  let caps = fn(text: String) {
    attribute.classes([#("caps", kit.shouts(text))])
  }
  table.row([class("candidate")], [
    table.cell([], [html.text(contract.title)]),
    table.cell([caps(contract.department)], [html.text(contract.department)]),
    table.cell([], [html.text(contract.term_end)]),
    table.cell([], [
      cluster.cluster(
        [cluster.space("6px")],
        list.map(contract.signals, fn(signal) { kit.chip(signal.1) }),
      ),
    ]),
    table.cell([caps(contract.prime)], [
      stack.stack([stack.tight()], [
        html.span([], [html.text(contract.prime)]),
        case contract.team {
          [] -> element.none()
          team ->
            html.span([class("muted small")], [
              html.text("with " <> string.join(team, ", ")),
            ])
        },
      ]),
    ]),
  ])
}
