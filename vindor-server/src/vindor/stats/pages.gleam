//// The six Stats pages: which exist, and the document for each.

import gleam/list
import sqlight.{type Connection}
import vindor/stats/federal_pages
import vindor/stats/ledger
import vindor/stats/screens
import vindor/stats/supply
import vindor/stats/txdot
import vindor_core/stats/doc.{type Document, type Tile}

pub type Page {
  Page(
    slug: String,
    title: String,
    question: String,
    /// The label of the tile shown on the overview card.
    headline: String,
  )
}

pub const pages = [
  Page(
    "winners-curse",
    "Winner's curse",
    "How much do winners leave on the table, and does it change with the number of bidders?",
    "Money left on the table",
  ),
  Page(
    "bid-rigging",
    "Bid rigging screens",
    "Do the bids in a letting look like they were made independently?",
    "Spread of bids",
  ),
  Page(
    "cost-overrun",
    "Cost overrun",
    "How far do obligations grow past the base award?",
    "Awards that grew",
  ),
  Page(
    "contract-risk",
    "Contract risk",
    "How do pricing type and competition relate to growth and terminations?",
    "One offer",
  ),
  Page(
    "unbalanced-bidding",
    "Unbalanced bidding",
    "Which bids price pay items far from the engineer's estimate?",
    "Unbalance index",
  ),
  Page(
    "supply-chain",
    "Supply chain",
    "Who subcontracts to whom, and which names are the same company?",
    "Subcontractors",
  ),
]

pub fn find(slug: String) -> Result(Page, Nil) {
  list.find(pages, fn(p) { p.slug == slug })
}

pub fn document(conn: Connection, page: Page) -> Document {
  let built = case page.slug {
    "winners-curse" -> txdot.winners_curse(conn)
    "bid-rigging" -> screens.bid_rigging(conn)
    "cost-overrun" -> federal_pages.cost_overrun(conn)
    "contract-risk" -> federal_pages.contract_risk(conn)
    "unbalanced-bidding" -> screens.unbalanced(conn)
    "supply-chain" -> supply.page(conn)
    _ ->
      txdot.without_data(page.slug, page.title, page.question, doc.Planned, [])
  }
  // What the page leaves out, handles by a rule or leaves to a person:
  // the catalog's items and what the data pulls found.
  doc.Document(..built, deferred: ledger.for_page(conn, page.slug))
}

/// The one number that goes on the overview card.
pub fn headline(page: Page, document: Document) -> Result(Tile, Nil) {
  list.find(document.tiles, fn(t) { t.label == page.headline })
}
