//// Every data source the Stats pages know, with what was checked and where.
////
//// The rule of this module: a fact is either `Verified`, with the page it was
//// read from, or `Deferred`, with two reasons it is left out and what would
//// change that. There is no third way to put a value on a page, so a guess
//// cannot be shown as a fact. Deferred facts and unverified sources are
//// listed on /stats/review.
////
//// Everything here was read from the source's own documentation or from a
//// live response on 2026-12-05. When a source changes, edit it here.

import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/result
import gleam/string

pub const checked_on = "2026-12-05"

pub type Checked {
  Verified(value: String, source_url: String)
  /// The source publishes no figure, so the page says what this app's own
  /// data pull saw: what the source does say and where, the host the pull
  /// calls, and the pulls on record (none until `observe` fills them in).
  Observed(
    published: String,
    source_url: String,
    host: String,
    seen: Result(Seen, Nil),
  )
  /// Left out: why, a second reason, and what would change it.
  Deferred(reason: String, also: String, needs: String)
}

/// The pulls on record for one host: the one that sent the most requests,
/// then how many pulls there are and how many requests were ever refused.
pub type Seen {
  Seen(
    at: String,
    requests: Int,
    refused: Int,
    seconds: Int,
    pulls: Int,
    refused_ever: Int,
  )
}

pub type Fact {
  Fact(label: String, value: Checked)
}

pub type Access {
  /// No key, no account.
  Open(note: String)
  /// A free key or account.
  Key(note: String)
  Paid(note: String)
  /// Not available to the public.
  Restricted(note: String)
}

pub type Verdict {
  /// It is what the starting list said it was.
  Confirmed
  /// It exists, but the starting list described it wrongly.
  Corrected(note: String)
  /// Only part of the claim holds.
  Partly(note: String)
  /// It could not be checked against an official page: why, a second
  /// reason it is left out, and what would change it.
  Unverified(note: String, also: String, needs: String)
  /// Only the source's own description of itself exists.
  SelfDescribed(note: String, also: String, needs: String)
}

pub type Source {
  Source(
    id: String,
    name: String,
    publisher: String,
    url: String,
    format: String,
    access: Access,
    verdict: Verdict,
    /// Whether the app pulls numbers from it.
    live: Bool,
    /// Slugs of the problems it can feed.
    problems: List(String),
    summary: String,
    facts: List(Fact),
  )
}

const bids = ["winners-curse", "bid-rigging", "unbalanced-bidding"]

const usaspending_docs = "https://api.usaspending.gov/docs/endpoints"

const usaspending_dictionary = "https://api.usaspending.gov/api/v2/references/data_dictionary/"

const txdot_api = "https://data.texas.gov/resource/de7b-7dna.json"

const txdot_columns = "https://data.texas.gov/api/views/de7b-7dna.json"

pub fn sources() -> List(Source) {
  [
    Source(
      id: "txdot-bid-tabs",
      name: "TxDOT bid tabulations",
      publisher: "Texas Department of Transportation, on the Texas Open Data Portal",
      url: txdot_api,
      format: "JSON API (Socrata)",
      access: Open("No key. An app token is optional."),
      verdict: Confirmed,
      live: True,
      problems: bids,
      summary: "Every bidder on every highway letting, item by item, with the engineer's estimate beside each price.",
      facts: [
        Fact(
          "Dataset",
          Verified("de7b-7dna, \"Bid Tabulations\"", txdot_columns),
        ),
        Fact("Size", Verified("1,040,649 rows on 2026-12-05", txdot_api)),
        Fact(
          "Let dates covered",
          Verified("2024-09-06 to 2026-12-03", txdot_api),
        ),
        Fact(
          "One row is",
          Verified(
            "One bidder's price for one pay item. The engineer's estimate is also a set of rows, with rank EE.",
            txdot_api,
          ),
        ),
        Fact(
          "A letting is",
          Verified(
            "controlling_project_id_ccsj with project_actual_let_date. project_id alone is one project, not one contract.",
            txdot_api,
          ),
        ),
        Fact(
          "Engineer's unit estimate",
          Verified(
            "engineer_s_estimate_unit, on every bidder row",
            txdot_columns,
          ),
        ),
        Fact(
          "Bid total",
          Verified(
            "bid_total_amount is the whole contract on bidder rows",
            txdot_api,
          ),
        ),
        Fact(
          "Request limit without a token",
          Observed(
            published: "Socrata says requests without an app token share a pool by IP address that may be throttled, and gives no number.",
            source_url: "https://dev.socrata.com/docs/app-tokens.html",
            host: "data.texas.gov",
            seen: Error(Nil),
          ),
        ),
      ],
    ),
    Source(
      id: "usaspending-api",
      name: "USAspending API",
      publisher: "U.S. Department of the Treasury, Bureau of the Fiscal Service",
      url: usaspending_docs,
      format: "JSON API",
      access: Open("No key and no account."),
      verdict: Corrected(
        "The starting list named reason_for_modification and ultimate_parent_uei. Neither is a USAspending field: the reason for modification is action_type (terminations are E, F and X), and the parent is recipient parent UEI.",
      ),
      live: True,
      problems: ["cost-overrun", "contract-risk", "supply-chain"],
      summary: "Federal contract awards with every modification, and the subawards reported under them.",
      facts: [
        Fact(
          "Modifications of one award",
          Verified(
            "POST /api/v2/transactions/ returns modification_number, action_date, action_type and federal_action_obligation",
            usaspending_docs,
          ),
        ),
        Fact(
          "The base award",
          Verified(
            "modification_number \"0\"",
            "https://api.usaspending.gov/api/v2/transactions/",
          ),
        ),
        Fact(
          "Reason for each modification",
          Verified(
            "action_type is the contract record's Reason for Modification (action_type_code in the transaction file): A additional work, B supplemental agreement within scope, C funding only, D change order, G exercise an option, K close out, and so on to Y",
            usaspending_dictionary,
          ),
        ),
        Fact(
          "Termination codes",
          Verified(
            "action_type E (terminate for default), F (terminate for convenience), X (terminate for cause)",
            usaspending_dictionary,
          ),
        ),
        Fact(
          "Search filters for pricing and competition",
          Verified(
            "contract_pricing_type_codes, extent_competed_type_codes, set_aside_type_codes",
            usaspending_docs,
          ),
        ),
        Fact(
          "A filter key it does not know",
          Verified(
            "Is ignored without an error, so a typo returns unfiltered numbers",
            "https://api.usaspending.gov/api/v2/search/spending_by_transaction/",
          ),
        ),
        Fact(
          "A filter for terminations",
          Verified(
            "None. Action type can only be read per transaction.",
            usaspending_docs,
          ),
        ),
        Fact(
          "Prime to subcontractor links",
          Verified(
            "POST /api/v2/search/spending_by_award/ with \"subawards\": true returns both UEIs and the amount",
            usaspending_docs,
          ),
        ),
        Fact(
          "Subaward reports repeat",
          Verified(
            "The list holds reports, not subawards: 1,667 reports describe 864 subawards (NAICS 237310, subaward dates FY2021 to FY2025), and the subaward number repeats within one prime award. Adding up reports overstates the dollars.",
            usaspending_docs,
          ),
        ),
        Fact(
          "Where subawards come from",
          Verified(
            "SAM.gov. FSRS.gov was retired on 2025-03-08.",
            "https://sam.gov/fsrs",
          ),
        ),
        Fact(
          "How far back search reaches",
          Verified(
            "2007-10-01. Earlier years need the downloads.",
            usaspending_docs,
          ),
        ),
        Fact(
          "Request limit",
          Observed(
            published: "The API's documentation gives no limit, and no rate-limit headers came back on live calls.",
            source_url: usaspending_docs,
            host: "api.usaspending.gov",
            seen: Error(Nil),
          ),
        ),
      ],
    ),
    Source(
      id: "usaspending-archive",
      name: "USAspending Award Data Archive",
      publisher: "U.S. Department of the Treasury, Bureau of the Fiscal Service",
      url: "https://api.usaspending.gov/api/v2/bulk_download/list_monthly_files/",
      format: "Zipped CSV, one set per fiscal year",
      access: Open("No key."),
      verdict: Confirmed,
      live: False,
      problems: ["cost-overrun", "contract-risk"],
      summary: "The full contract files. Needed for anything counted over all awards, such as a termination rate.",
      facts: [
        Fact(
          "Columns confirmed",
          Verified(
            "award_id_piid, action_date, modification_number, number_of_offers_received, type_of_contract_pricing, extent_competed, solicitation_procedures, action_type_code",
            usaspending_dictionary,
          ),
        ),
        Fact(
          "Original ceiling of an award",
          Verified(
            "base_and_all_options_value on the action numbered modification 0, in Contracts_PrimeTransactions.csv. On a modification the column holds the change, not the total.",
            usaspending_dictionary,
          ),
        ),
      ],
    ),
    Source(
      id: "nyc-bid-tabs",
      name: "NYC bid tabulations (historical)",
      publisher: "New York City, Mayor's Office of Contract Services",
      url: "https://data.cityofnewyork.us/resource/9k82-ys7w.json",
      format: "JSON API (Socrata)",
      access: Open("No key."),
      verdict: Partly(
        "It is historical only: bid openings from 2016-01-05 to 2021-03-24, and nothing since. It holds unit prices without quantities, so bids cannot be totalled.",
      ),
      live: False,
      problems: ["winners-curse", "bid-rigging"],
      summary: "Item prices by bidder for city solicitations, for five years.",
      facts: [
        Fact(
          "Size",
          Verified(
            "57,704 rows",
            "https://data.cityofnewyork.us/resource/9k82-ys7w.json",
          ),
        ),
        Fact(
          "Columns",
          Verified(
            "bid_number, bid_title, bid_item_number, bid_item, bidder_name, bid_price (stored as text), bid_opening_date",
            "https://data.cityofnewyork.us/api/views/9k82-ys7w.json",
          ),
        ),
        Fact(
          "An estimate to compare against",
          Verified(
            "None: there is no estimate column",
            "https://data.cityofnewyork.us/api/views/9k82-ys7w.json",
          ),
        ),
        Fact(
          "Bid totals",
          Verified(
            "None. Every row is a unit price for one item; there is no quantity and no total column, and 300 prices read \"NO CHARGE\". So no bid totals, and none of the letting statistics, are computed from it.",
            "https://data.cityofnewyork.us/api/views/9k82-ys7w.json",
          ),
        ),
      ],
    ),
    Source(
      id: "wsdot-bid-tabs",
      name: "WSDOT bid tabulations",
      publisher: "Washington State Department of Transportation",
      url: "https://wsdot.wa.gov/business-wsdot/contracts/about-public-works-contracts/public-works-contract-history/bid-tabulations",
      format: "PDF, by month, 2000 to 2026",
      access: Open("No key. There is no API."),
      verdict: Confirmed,
      live: False,
      problems: bids,
      summary: "Full bid tabs: the engineer's estimate and every bidder, with item quantities and unit prices.",
      facts: [
        Fact(
          "Sample read",
          Verified(
            "Bid Check Report 23W161: the estimate and all 4 bidders, item by item",
            "https://wsdot.wa.gov/business-wsdot/contracts/about-public-works-contracts/public-works-contract-history/bid-tabulations",
          ),
        ),
      ],
    ),
    Source(
      id: "nysdot-bid-tabs",
      name: "NYSDOT construction tabulations",
      publisher: "New York State Department of Transportation",
      url: "https://www.dot.ny.gov/doing-business/opportunities/const-tabulations",
      format: "PDF per contract",
      access: Open("No key. There is no API."),
      verdict: Partly(
        "Every bidder with item quantities and unit prices, but the sample read has no engineer's estimate.",
      ),
      live: False,
      problems: ["winners-curse", "bid-rigging"],
      summary: "Vendor ranking and spread reports for each letting.",
      facts: [
        Fact(
          "Sample read",
          Verified(
            "D265837, let 2026-11-12",
            "https://www.dot.ny.gov/doing-business/opportunities/const-tabulations",
          ),
        ),
      ],
    ),
    Source(
      id: "fdot-bid-tabs",
      name: "FDOT letting results",
      publisher: "Florida Department of Transportation",
      url: "https://www.fdot.gov/contracts/lettings/letting-project-info.shtm",
      format: "PDF per letting, folders back to 2003",
      access: Open("No key. There is no API."),
      verdict: Partly(
        "Every bidder with unit prices and quantities, but no engineer's estimate in the samples read.",
      ),
      live: False,
      problems: ["winners-curse", "bid-rigging"],
      summary: "Bid tabs for state lettings.",
      facts: [
        Fact(
          "Samples read",
          Verified(
            "T3845 and E7V16",
            "https://www.fdot.gov/contracts/lettings/letting-project-info.shtm",
          ),
        ),
      ],
    ),
    Source(
      id: "caltrans-cost-data",
      name: "Caltrans contract cost data",
      publisher: "California Department of Transportation",
      url: "https://sv08data.dot.ca.gov/",
      format: "HTML, 1993 to 2026",
      access: Open("No key. No export was seen."),
      verdict: Partly(
        "Item unit prices for the top 2 to 5 bidders only, not all.",
      ),
      live: False,
      problems: ["unbalanced-bidding"],
      summary: "Unit prices by pay item for the lowest bidders on each contract.",
      facts: [
        Fact(
          "Engineer's estimate before bids open",
          Verified(
            "A rounded estimate is listed with each advertised contract: 33 contracts on 2026-12-06, each with one.",
            "https://ppmoe.dot.ca.gov/cc?id=cc_advertisement",
          ),
        ),
        Fact(
          "Engineer's estimate beside the bids",
          Deferred(
            "The advertisement gives a rounded estimate. No page read prints the estimate beside the bids received.",
            "Caltrans feeds no page here, so no number depends on it.",
            "A Caltrans bid summary that shows the estimate with the bids.",
          ),
        ),
      ],
    ),
    Source(
      id: "bidtabs-us",
      name: "BidTabs.us",
      publisher: "DOTestimate",
      url: "https://bidtabs.us",
      format: "Website",
      access: Open("The site says no account is needed."),
      verdict: SelfDescribed(
        "Only the site's own description was read. It says it is a free viewer for 29 state DOTs; nothing independent confirms it. Oman Systems BidTabs is a different, paid product.",
        "No page here uses it, so no number depends on the claim.",
        "An independent description, such as a state DOT page that points to it.",
      ),
      live: False,
      problems: bids,
      summary: "A viewer that says it normalises state DOT bid tabs.",
      facts: [],
    ),
    Source(
      id: "city-contracts",
      name: "Austin and Chicago open data",
      publisher: "City of Austin; City of Chicago",
      url: "https://data.cityofchicago.org/resource/rsxa-ify5.json",
      format: "JSON API (Socrata)",
      access: Open("No key."),
      verdict: Corrected(
        "The starting list said both cities publish bid openings. Neither does: Austin 84ih-p28j and Chicago rsxa-ify5 are awarded contracts, with no losing bids.",
      ),
      live: False,
      problems: [],
      summary: "Awarded contracts only. Not usable for auction or collusion statistics.",
      facts: [],
    ),
    Source(
      id: "sam-contract-awards",
      name: "SAM.gov Contract Awards API",
      publisher: "U.S. General Services Administration",
      url: "https://open.gsa.gov/api/contract-awards/",
      format: "JSON, or CSV extract",
      access: Key(
        "A free key tied to a SAM.gov account. Without a role on the account: 10 calls a day. With a role: 1,000.",
      ),
      verdict: Confirmed,
      live: False,
      problems: ["contract-risk", "cost-overrun"],
      summary: "The contract award records that used to be FPDS.",
      facts: [
        Fact(
          "FPDS.gov",
          Verified(
            "Shut down on 2026-02-24; its data is now in SAM.gov",
            "https://sam.gov/announcements/fpdsgov-decommissions-february-24-2026-0",
          ),
        ),
        Fact(
          "Reason for modification",
          Verified(
            "contractId.reasonForModification, with a code and a name. This is where the starting list's field name comes from.",
            "https://open.gsa.gov/api/contract-awards/",
          ),
        ),
        Fact(
          "Change coming",
          Verified(
            "CSV headers change on 2026-12-15",
            "https://open.gsa.gov/api/contract-awards/",
          ),
        ),
      ],
    ),
    Source(
      id: "sam-entity-extract",
      name: "SAM.gov public entity extract",
      publisher: "U.S. General Services Administration",
      url: "https://open.gsa.gov/api/sam-entity-extracts-api/",
      format: "Monthly zip of a .dat file",
      access: Key("A personal account key for the API."),
      verdict: Corrected(
        "The public file has UEI, CAGE code and physical address, but no parent company. The parent UEI is in the controlled level of the Entity API, not the public one.",
      ),
      live: False,
      problems: ["supply-chain"],
      summary: "Every active registered entity, and those expired in the last six months.",
      facts: [
        Fact(
          "File",
          Verified(
            "SAM_PUBLIC_MONTHLY_V2_YYYYMMDD.ZIP, made on the first Sunday of the month",
            "https://open.gsa.gov/api/sam-entity-extracts-api/",
          ),
        ),
        Fact(
          "Download from the website without signing in",
          Deferred(
            "Only old user guides say it is possible. GSA's page for the extracts says the public files need a SAM.gov account and its API key.",
            "The public extract has no parent company, so no page here would use it.",
            "A current SAM.gov page that says so, or a download that works without an account.",
          ),
        ),
        Fact(
          "Who can fetch the public extract through the API",
          Verified(
            "Anyone with a SAM.gov personal account and its API key, or a system account with the Read Public permission.",
            "https://open.gsa.gov/api/sam-entity-extracts-api/",
          ),
        ),
      ],
    ),
    Source(
      id: "sam-opportunities",
      name: "SAM.gov Opportunities API",
      publisher: "U.S. General Services Administration",
      url: "https://open.gsa.gov/api/get-opportunities-public-api/",
      format: "JSON",
      access: Key(
        "A SAM.gov key. Posted-from and posted-to dates are required.",
      ),
      verdict: Unverified(
        "The starting list said award notices sometimes carry full bid abstracts as attachments. That was not checked.",
        "Attachments are PDFs, so no page here could compute a number from them.",
        "A SAM.gov key, to read a sample of award notices.",
      ),
      live: False,
      problems: ["bid-rigging"],
      summary: "Solicitation and award notices.",
      facts: [
        Fact(
          "Request limit",
          Deferred(
            "The API page says requests per day are limited by the account's role, and gives no number.",
            "The API needs a key, so this app never calls it and has nothing to observe.",
            "A limit published by GSA for this API.",
          ),
        ),
      ],
    ),
    Source(
      id: "dod-msar",
      name: "DoD Modernized Selected Acquisition Reports",
      publisher: "U.S. Department of Defense",
      url: "https://www.law.cornell.edu/uscode/text/10/4351",
      format: "PDF",
      access: Open("Published in the DoD FOIA reading room."),
      verdict: Corrected(
        "The starting list called SARs annual. The SAR requirement ended with the fiscal year 2023 submission; the replacement is the Modernized SAR.",
      ),
      live: False,
      problems: ["cost-overrun"],
      summary: "Baseline against current cost for the largest defense programs.",
      facts: [
        Fact(
          "How often they are published",
          Verified(
            "Once a year. DoD's release on the last annual SARs says the Modernized SARs will go on being released to the public annually.",
            "https://www.war.gov/News/Releases/Release/Article/3535172/department-of-defense-selected-acquisition-reports-sars/",
          ),
        ),
      ],
    ),
    Source(
      id: "cpars",
      name: "CPARS performance evaluations",
      publisher: "U.S. federal government",
      url: "https://www.acquisition.gov/far/42.1503",
      format: "Not published",
      access: Restricted(
        "Evaluations go only to government staff and the contractor rated. Integrity records in FAPIIS are the public exception.",
      ),
      verdict: Confirmed,
      live: False,
      problems: ["contract-risk"],
      summary: "Contractor scorecards. Terminations are the public stand-in.",
      facts: [
        Fact(
          "Rule",
          Verified("FAR 42.1503(d)", "https://www.acquisition.gov/far/42.1503"),
        ),
      ],
    ),
    Source(
      id: "opencorporates",
      name: "OpenCorporates API",
      publisher: "OpenCorporates",
      url: "https://api.opencorporates.com/documentation/API-Reference",
      format: "JSON API",
      access: Paid(
        "A key is always required. Free only for open-data projects under a share-alike licence (200 calls a month, 50 a day); paid plans start at £225 a month.",
      ),
      verdict: Confirmed,
      live: False,
      problems: ["supply-chain"],
      summary: "Company registry records, for matching names to legal entities.",
      facts: [],
    ),
    Source(
      id: "sec-edgar",
      name: "SEC EDGAR, Exhibit 21",
      publisher: "U.S. Securities and Exchange Commission",
      url: "https://www.sec.gov/search-filings/edgar-application-programming-interfaces",
      format: "Filing documents",
      access: Open(
        "No key, but every request must declare a company name and contact email in its User-Agent. At most 10 requests a second.",
      ),
      verdict: Partly(
        "Subsidiary lists are in Exhibit 21 of annual filings, but no structured API returns exhibits. They have to be found through the filing indexes.",
      ),
      live: False,
      problems: ["supply-chain"],
      summary: "Subsidiary lists of public companies.",
      facts: [
        Fact(
          "Full-text search as an API",
          Deferred(
            "The SEC documents the search page, not an endpoint, so none is named here.",
            "EDGAR asks for a name and an email address in every request, which this app does not send.",
            "SEC documentation for the endpoint, and your decision to send contact details.",
          ),
        ),
      ],
    ),
  ]
}

pub fn for_problem(slug: String) -> List(Source) {
  list.filter(sources(), fn(s) { list.contains(s.problems, slug) })
}

// --- what waits for review -----------------------------------------------------

/// How an item that could not simply be stated ended up.
pub type Outcome {
  /// It became a number, figure or table.
  InApp
  /// A stated rule was applied to the data.
  Handled
  /// It cannot be stated precisely: two reasons, and what would change that.
  LeftOut
  /// It needs a person's verdict.
  Yours
}

pub type Review {
  Review(
    id: String,
    /// The problem's slug, or "" when it is about a source.
    problem: String,
    /// "method", "source" or "data".
    kind: String,
    title: String,
    /// What the item is, in a sentence.
    reason: String,
    count: Int,
    outcome: Outcome,
    /// Where it lives in the app: #(label, path).
    links: List(#(String, String)),
    /// Why it is left out. Two for every `LeftOut` item.
    reasons: List(String),
    /// What would change the outcome.
    needs: String,
    /// Whether /stats/review/<id> has a page of its own.
    detail: Bool,
  )
}

/// Questions of method. A source cannot settle them, so each one says what
/// the app does about it.
pub fn method_reviews() -> List(Review) {
  [
    Review(
      id: "method-thresholds",
      problem: "bid-rigging",
      kind: "method",
      title: "What counts as suspicious",
      reason: "The screens give a number for every letting, and say where each letting sits among the others. No cutoff is applied.",
      count: 0,
      outcome: LeftOut,
      links: [#("Where each letting sits", "/stats/bid-rigging")],
      reasons: [
        "The values published for these screens come from Swiss road tenders. None was read for highway lettings in the United States.",
        "A cutoff would label named lettings as suspect without evidence. A screen says where to look, not what happened.",
      ],
      needs: "A threshold from a study of comparable lettings, read at its source.",
      detail: False,
    ),
    Review(
      id: "method-benford-vendor",
      problem: "bid-rigging",
      kind: "method",
      title: "Benford's law for one vendor",
      reason: "Every vendor with 1,000 or more unit prices is compared with Benford's law, beside the gap that chance alone would give that many prices.",
      count: 0,
      outcome: InApp,
      links: [#("First digits, vendor by vendor", "/stats/bid-rigging")],
      reasons: [],
      needs: "",
      detail: False,
    ),
    Review(
      id: "method-citations",
      problem: "bid-rigging",
      kind: "method",
      title: "Citations for the screens",
      reason: "The papers behind the spread screen, the relative distance and the ranges for the Benford gap are cited on the page, each with the page that was read.",
      count: 0,
      outcome: InApp,
      links: [#("References", "/stats/bid-rigging")],
      reasons: [
        "Two publishers' pages were closed to this app, so the authors' working papers were read in their place.",
        "Nigrini's book was not read. Its ranges are quoted as a software package gives them.",
      ],
      needs: "The published texts, to check the working papers against.",
      detail: False,
    ),
    Review(
      id: "method-structural",
      problem: "winners-curse",
      kind: "method",
      title: "A test for common values",
      reason: "The page shows how bids spread and how the gap changes with the number of bidders. It does not say whether a winner's curse is at work.",
      count: 0,
      outcome: LeftOut,
      links: [#("The test, in the references", "/stats/winners-curse")],
      reasons: [
        "A published test exists (Haile, Hong and Shum, 2003). It first estimates what each bidder expected winning to be worth, then compares that across lettings with different numbers of bidders. Each step has choices that change the answer, and this app does not make them for you.",
        "The comparison needs lettings with more bidders to be otherwise alike, or the difference to be modelled. The bid tabs do not say why a letting drew the bidders it did.",
      ],
      needs: "A model you choose, with its assumptions printed beside the result.",
      detail: False,
    ),
    Review(
      id: "method-overrun",
      problem: "cost-overrun",
      kind: "method",
      title: "True cost overrun",
      reason: "The page shows ceiling growth: each award's ceiling now against the ceiling its base action set, beside growth in obligations. It splits that growth by the reason for modification the contracting officer recorded: options exercised, work added, change orders, funding and the rest.",
      count: 0,
      outcome: InApp,
      links: [
        #("Ceiling growth", "/stats/cost-overrun"),
        #("Growth by type of modification", "/stats/cost-overrun"),
      ],
      reasons: [
        "A ceiling rises when work is added as well as when the same work costs more, and the record does not say which.",
        "The recorded reason names the kind of change, such as an option exercised or a change order. It does not say whether the change was planned or fairly priced, so no type is called overrun.",
      ],
      needs: "The contract file for each change: what was added, and why.",
      detail: False,
    ),
    Review(
      id: "method-termination-rate",
      problem: "contract-risk",
      kind: "method",
      title: "A termination rate over all contracts",
      reason: "The page counts terminations in its own cohort, by kind, and lists each terminated award. It gives no rate for federal contracts as a whole.",
      count: 0,
      outcome: LeftOut,
      links: [#("Terminations in the cohort", "/stats/contract-risk")],
      reasons: [
        "The API cannot filter on the type of action, so terminations can only be counted award by award.",
        "Every award would have to be read from the bulk archive, which is gigabytes for each fiscal year.",
      ],
      needs: "A pull of the award archive for the years you want.",
      detail: False,
    ),
    Review(
      id: "method-hazard-selection",
      problem: "contract-risk",
      kind: "method",
      title: "Moral hazard or adverse selection",
      reason: "The tables describe growth and terminations by competition and offers. They give no verdict on cause.",
      count: 0,
      outcome: LeftOut,
      links: [],
      reasons: [
        "All but one award in the cohort is firm fixed price, so the pricing type does not vary.",
        "A table of outcomes cannot separate a contractor's behaviour after award from which contractors won.",
      ],
      needs: "A cohort with mixed pricing types and a design that separates the two.",
      detail: False,
    ),
    Review(
      id: "method-front-loading",
      problem: "unbalanced-bidding",
      kind: "method",
      title: "Front-loading and quantity errors",
      reason: "The page compares mobilization, the lump-sum item every bidder prices, as a share of the low bid and of the engineer's estimate. A model reads each item's description as early, late or throughout work, and code computes every dollar share from those labels.",
      count: 0,
      outcome: InApp,
      links: [
        #("Mobilization as a share of the total", "/stats/unbalanced-bidding"),
        #("Early work, a model reading", "/stats/unbalanced-bidding"),
      ],
      reasons: [
        "The bid tabs hold the quantities bid on, not the quantities finally built, so a quantity that was wrong cannot be seen.",
        "They have no payment schedule, so when an item's work is done is a model's reading of its description. It is shown as a model reading, with the question as asked, a 0.7 confidence cutoff, the share of the dollars the labels cover, and how often a person agreed on a sample checked by hand.",
        "The labels are asked by make stats-timing-go, a billed run, once the owner approves it; until then the page shows no reading.",
      ],
      needs: "TxDOT's final quantities and payment estimates for the same contracts.",
      detail: False,
    ),
    Review(
      id: "method-entity-match",
      problem: "supply-chain",
      kind: "method",
      title: "Names that may be the same company",
      reason: "Two records are joined only when they share a UEI. Names that look alike are listed, not joined, until a person says they are one company.",
      count: 0,
      outcome: Handled,
      links: [#("The names that match", "/stats/supply-chain")],
      reasons: [],
      needs: "",
      detail: False,
    ),
  ]
}

/// Facts that were open questions when the review began and have since
/// been read at their source: #(source, fact, where it is used).
const settled = [
  #(
    "usaspending-archive",
    "Original ceiling of an award",
    #("Ceiling growth", "/stats/cost-overrun"),
  ),
  #(
    "caltrans-cost-data",
    "Engineer's estimate before bids open",
    #("On the sources page", "/stats/sources"),
  ),
  #(
    "sam-entity-extract",
    "Who can fetch the public extract through the API",
    #("On the sources page", "/stats/sources"),
  ),
  #(
    "dod-msar",
    "How often they are published",
    #("On the sources page", "/stats/sources"),
  ),
]

/// Fill in what the data pulls saw, for every fact that rests on it.
pub fn observe(
  sources: List(Source),
  seen: fn(String) -> Result(Seen, Nil),
) -> List(Source) {
  list.map(sources, fn(source) {
    Source(
      ..source,
      facts: list.map(source.facts, fn(fact) {
        case fact.value {
          Observed(published:, source_url:, host:, ..) ->
            Fact(
              fact.label,
              Observed(published:, source_url:, host:, seen: seen(host)),
            )
          _ -> fact
        }
      }),
    )
  })
}

/// What the pulls on record saw, in words.
pub fn seen_text(seen: Seen) -> String {
  let which = case seen.pulls {
    1 -> "The one data pull recorded here"
    n ->
      "The largest of the " <> int.to_string(n) <> " data pulls recorded here"
  }
  which
  <> ", on "
  <> string.slice(seen.at, 0, 10)
  <> ", sent "
  <> plural(seen.requests, "request")
  <> " in "
  <> plural(seen.seconds, "second")
  <> ". "
  <> case seen.refused, seen.refused_ever, seen.pulls {
    0, 0, 1 -> "None was refused."
    0, 0, _ -> "None was refused, in that pull or any other."
    0, n, _ ->
      "None was refused in that pull. Across all pulls, " <> refused_words(n)
    n, _, _ -> string.capitalise(refused_words(n))
  }
}

fn refused_words(n: Int) -> String {
  case n {
    1 -> "1 request was refused with status 429 and sent again."
    _ ->
      thousands(n) <> " requests were refused with status 429 and sent again."
  }
}

fn plural(n: Int, word: String) -> String {
  case n {
    1 -> "1 " <> word
    _ -> thousands(n) <> " " <> word <> "s"
  }
}

fn thousands(n: Int) -> String {
  case n < 1000 {
    True -> int.to_string(n)
    False ->
      thousands(n / 1000)
      <> ","
      <> string.pad_start(int.to_string(n % 1000), 3, "0")
  }
}

pub const no_pull = "No data pull has been recorded on this computer yet."

/// Every item from the catalog: method questions, then each unverified
/// source and each fact that was ever an open question.
pub fn reviews() -> List(Review) {
  reviews_of(sources())
}

/// The same, for sources that `observe` has filled in.
pub fn reviews_of(sources: List(Source)) -> List(Review) {
  let on_sources = #("On the sources page", "/stats/sources")
  let from_sources =
    list.flat_map(sources, fn(source) {
      let item = fn(id, title, reason, outcome, links, reasons, needs) {
        Review(
          id:,
          problem: "",
          kind: "source",
          title:,
          reason:,
          count: 0,
          outcome:,
          links:,
          reasons:,
          needs:,
          detail: False,
        )
      }
      let unverified = case source.verdict {
        Unverified(note:, also:, needs:) -> [
          item(
            "source-" <> source.id,
            source.name,
            note,
            LeftOut,
            [],
            ["It could not be checked against an official page.", also],
            needs,
          ),
        ]
        SelfDescribed(note:, also:, needs:) -> [
          item(
            "source-" <> source.id,
            source.name,
            note,
            LeftOut,
            [],
            ["Only the source's own description of itself exists.", also],
            needs,
          ),
        ]
        _ -> []
      }
      let facts =
        list.filter_map(source.facts, fn(fact) {
          let id = "fact-" <> source.id <> "-" <> slugify(fact.label)
          let title = source.name <> ": " <> fact.label
          case fact.value {
            Deferred(reason:, also:, needs:) ->
              Ok(item(id, title, "", LeftOut, [], [reason, also], needs))
            Observed(published:, seen: Ok(seen), ..) ->
              Ok(item(
                id,
                title,
                published <> " " <> seen_text(seen),
                InApp,
                [on_sources],
                [],
                "",
              ))
            Observed(published:, seen: Error(Nil), ..) ->
              Ok(item(
                id,
                title,
                "",
                LeftOut,
                [],
                [published, no_pull],
                "One run of make stats-data, which records what it sent.",
              ))
            Verified(value:, ..) ->
              list.find(settled, fn(s) { s.0 == source.id && s.1 == fact.label })
              |> result.map(fn(s) {
                item(id, title, value, InApp, [s.2], [], "")
              })
          }
        })
      list.append(unverified, facts)
    })
  list.append(method_reviews(), from_sources)
}

fn slugify(text: String) -> String {
  text
  |> string.lowercase
  |> string.to_graphemes
  |> list.map(fn(c) {
    case string.contains("abcdefghijklmnopqrstuvwxyz0123456789", c) {
      True -> c
      False -> "-"
    }
  })
  |> string.concat
}

// --- JSON ----------------------------------------------------------------------

pub fn source_to_json(source: Source) -> Json {
  let #(access, access_note) = case source.access {
    Open(note) -> #("open", note)
    Key(note) -> #("key", note)
    Paid(note) -> #("paid", note)
    Restricted(note) -> #("restricted", note)
  }
  let #(verdict, verdict_note) = case source.verdict {
    Confirmed -> #("confirmed", "")
    Corrected(note) -> #("corrected", note)
    Partly(note) -> #("partly", note)
    Unverified(note:, ..) -> #("unverified", note)
    SelfDescribed(note:, ..) -> #("self-described", note)
  }
  json.object([
    #("id", json.string(source.id)),
    #("name", json.string(source.name)),
    #("publisher", json.string(source.publisher)),
    #("url", json.string(source.url)),
    #("format", json.string(source.format)),
    #("access", json.string(access)),
    #("access_note", json.string(access_note)),
    #("verdict", json.string(verdict)),
    #("verdict_note", json.string(verdict_note)),
    #("live", json.bool(source.live)),
    #("problems", json.array(source.problems, json.string)),
    #("summary", json.string(source.summary)),
    #("facts", json.array(source.facts, fact_to_json)),
    #("checked_on", json.string(checked_on)),
  ])
}

fn fact_to_json(fact: Fact) -> Json {
  case fact.value {
    Verified(value:, source_url:) ->
      json.object([
        #("label", json.string(fact.label)),
        #("status", json.string("verified")),
        #("value", json.string(value)),
        #("source_url", json.string(source_url)),
      ])
    Observed(published:, source_url:, seen:, ..) ->
      json.object([
        #("label", json.string(fact.label)),
        #("status", json.string("observed")),
        #("value", json.string(published)),
        #("source_url", json.string(source_url)),
        #(
          "observed",
          json.string(case seen {
            Ok(seen) -> seen_text(seen)
            Error(Nil) -> no_pull
          }),
        ),
      ])
    Deferred(reason:, also:, needs:) ->
      json.object([
        #("label", json.string(fact.label)),
        #("status", json.string("deferred")),
        #("reason", json.string(reason)),
        #("also", json.string(also)),
        #("needs", json.string(needs)),
      ])
  }
}

pub fn outcome_word(outcome: Outcome) -> String {
  case outcome {
    InApp -> "in-app"
    Handled -> "handled"
    LeftOut -> "left-out"
    Yours -> "yours"
  }
}

pub fn review_to_json(review: Review) -> Json {
  json.object([
    #("id", json.string(review.id)),
    #("problem", json.string(review.problem)),
    #("kind", json.string(review.kind)),
    #("title", json.string(review.title)),
    #("reason", json.string(review.reason)),
    #("count", json.int(review.count)),
    #("outcome", json.string(outcome_word(review.outcome))),
    #(
      "links",
      json.array(review.links, fn(link) {
        json.object([
          #("label", json.string(link.0)),
          #("href", json.string(link.1)),
        ])
      }),
    ),
    #("reasons", json.array(review.reasons, json.string)),
    #("needs", json.string(review.needs)),
    #("detail", json.bool(review.detail)),
  ])
}
