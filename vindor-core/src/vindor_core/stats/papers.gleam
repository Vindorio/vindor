//// The papers behind the methods on the Stats pages. Each entry says which
//// page of the paper's was read, because a publisher's page was sometimes
//// closed and the authors' working paper was read in its place. Nothing
//// here is cited from memory.

import vindor_core/stats/doc.{type Reference, Reference}

pub fn bid_rigging() -> List(Reference) {
  [
    Reference(
      used_for: "Spread of bids",
      citation: "Abrantes-Metz, Froeb, Geweke and Taylor (2006), \"A variance screen for collusion\", International Journal of Industrial Organization 24(3), 467–486.",
      url: "https://www.ftc.gov/reports/variance-screen-collusion",
      read: "Read as FTC Working Paper 275 (2005): the screen is the standard deviation of price divided by its mean. The paper applies it to retail gasoline prices. The journal's text was not read.",
    ),
    Reference(
      used_for: "Relative distance",
      citation: "Imhof, Karagök and Rutz (2018), \"Screening for Bid Rigging—Does It Work?\", Journal of Competition Law & Economics 14(2), 235–261.",
      url: "https://crese.univ-fcomte.fr/uploads/wp/WP-2017-09.pdf",
      read: "Read as CRESE Working Paper 2017-09: the difference between the two lowest bids over the standard deviation of the losing bids, for lettings with three bids or more. It reads a value near 1 as no difference between the winner and the rest, in 282 Swiss road tenders. The journal's text was not read.",
    ),
    Reference(
      used_for: "Gap from Benford's law",
      citation: "Nigrini (2012), Benford's Law, Wiley.",
      url: "https://raw.githubusercontent.com/carloscinelli/benford.analysis/master/R/internal.functions-new-code-2.R",
      read: "The book was not read. The ranges for first digits are as the benford.analysis R package gives them, citing the book: under 0.006 close conformity, to 0.012 acceptable, to 0.015 marginally acceptable, above that nonconformity.",
    ),
  ]
}

pub fn winners_curse() -> List(Reference) {
  [
    Reference(
      used_for: "A test for common values, not run here",
      citation: "Haile, Hong and Shum (2003), \"Nonparametric Tests for Common Values at First-Price Sealed-Bid Auctions\", NBER Working Paper 10105.",
      url: "https://www.nber.org/papers/w10105",
      read: "The abstract was read: the tests use only the bids, and rest on what each bidder expected winning to be worth, which with common values falls as the number of opponents rises.",
    ),
  ]
}
