//// Build in the open: live federal software contracts ranked by how much of
//// an opening they leave for an open-source replacement, with the headline
//// counts above them. Every reason is a signal from public data, shown in
//// words. No amount, price or rate of any award is on this page, and no
//// contract here is called a failure.

import gleam/int
import gleam/list
import lustre/attribute.{class}
import lustre/element.{type Element}
import lustre/element/html
import remote.{type Remote, Failed, Loaded, Loading, NotAsked}
import ui/kit
import ui_system/alert
import ui_system/icon
import ui_system/layout/cluster
import ui_system/layout/stack
import ui_system/role
import ui_system/table
import vindor_core/api/open_candidates.{
  type Candidate, type Counts, type Listing,
}

/// How many candidates the page asks for.
pub const limit = 50

pub fn view(state: Remote(Listing)) -> Element(msg) {
  stack.stack([stack.relaxed()], [
    kit.page_head(
      "Stats",
      "Contracts the public could build in the open",
      "Live federal software contracts ranked by how much of an opening they leave for an open-source replacement. Every reason is a fact from public data; no prices, and no contract here is a failure.",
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
      Loaded(listing) -> listing_view(listing)
    },
  ])
}

fn listing_view(listing: Listing) -> Element(msg) {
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
        ranked(listing),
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

fn ranked(listing: Listing) -> Element(msg) {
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
    ]),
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
        list.map(candidate.signals, fn(signal) { kit.chip(signal.1) }),
      ),
    ]),
  ])
}
