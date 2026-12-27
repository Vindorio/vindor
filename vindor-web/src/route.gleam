//// The URLs of the app, as a type. `parse` never fails: an unknown path is
//// `NotFound`, so a mistyped link shows a page instead of a blank screen.

import gleam/uri.{type Uri}

pub type Route {
  /// The overview page at `/`. The server renders it: entering it loads the
  /// page from the server instead of drawing a screen.
  Home
  Matches
  Search
  /// Every notice you follow, by stage.
  Pursuits
  /// The workspace for one tracked notice.
  Pursuit(id: String)
  Monitor
  /// Government software that failed and the open projects that could
  /// replace it.
  Alternatives
  /// One open-alternatives entry.
  Alternative(id: String)
  Stats(StatsRoute)
  /// The welcome card a first sign-in lands on: your new account.
  Welcome
  /// After the welcome card: your company, saved as a record you own.
  WelcomeCompany
  /// The docs: a server-rendered Markdown page at this same address.
  Docs
  /// Interest in your posts, team invites and confirmations: see
  /// `notifications`.
  Notifications
  /// The route test cases, and which of them Jev got right.
  TestCases
  NotFound(path: String)
}

pub type StatsRoute {
  Overview
  Problem(Problem)
  /// Live federal software contracts ranked by how much of an opening they
  /// leave for an open-source replacement.
  OpenSource
  /// San Francisco city software contracts, live from DataSF.
  SfContracts
  Sources
  Review
  /// One review item's own page: the rule and the rows it touched.
  ReviewItem(id: String)
  /// One TxDOT letting: its controlling CCSJ and the day it was let.
  Letting(ccsj: String, date: String)
}

/// The six statistics problems, in the order they are shown.
pub type Problem {
  WinnersCurse
  BidRigging
  CostOverrun
  ContractRisk
  UnbalancedBidding
  SupplyChain
}

pub const problems = [
  WinnersCurse,
  BidRigging,
  CostOverrun,
  ContractRisk,
  UnbalancedBidding,
  SupplyChain,
]

pub fn slug(problem: Problem) -> String {
  case problem {
    WinnersCurse -> "winners-curse"
    BidRigging -> "bid-rigging"
    CostOverrun -> "cost-overrun"
    ContractRisk -> "contract-risk"
    UnbalancedBidding -> "unbalanced-bidding"
    SupplyChain -> "supply-chain"
  }
}

/// The page's name in menus, shown before the server has answered.
pub fn title(problem: Problem) -> String {
  case problem {
    WinnersCurse -> "Winner's curse"
    BidRigging -> "Bid rigging screens"
    CostOverrun -> "Cost overrun"
    ContractRisk -> "Contract risk"
    UnbalancedBidding -> "Unbalanced bidding"
    SupplyChain -> "Supply chain"
  }
}

pub fn from_slug(text: String) -> Result(Problem, Nil) {
  case text {
    "winners-curse" -> Ok(WinnersCurse)
    "bid-rigging" -> Ok(BidRigging)
    "cost-overrun" -> Ok(CostOverrun)
    "contract-risk" -> Ok(ContractRisk)
    "unbalanced-bidding" -> Ok(UnbalancedBidding)
    "supply-chain" -> Ok(SupplyChain)
    _ -> Error(Nil)
  }
}

pub fn parse(uri: Uri) -> Route {
  case uri.path_segments(uri.path) {
    [] -> Home
    ["matches"] -> Matches
    ["search"] -> Search
    // Pursuits and Monitor are hidden for now (T380): their paths go to Matches.
    ["pursuits"] | ["pursuits", _] | ["monitor"] -> Matches
    // Open alternatives is hidden for now (T450): its paths go to Matches,
    // waiting on real entries (T468).
    ["alternatives"] | ["alternatives", _] -> Matches
    ["welcome"] -> Welcome
    ["welcome", "company"] -> WelcomeCompany
    ["docs"] -> Docs
    ["docs", "tests"] -> TestCases
    ["notifications"] -> Notifications
    ["stats"] -> Stats(Overview)
    ["stats", "open-source"] -> Stats(OpenSource)
    ["stats", "sf-contracts"] -> Stats(SfContracts)
    ["stats", "sources"] -> Stats(Sources)
    ["stats", "review"] -> Stats(Review)
    ["stats", "review", id] -> Stats(ReviewItem(id:))
    ["stats", "lettings", ccsj, date] -> Stats(Letting(ccsj:, date:))
    ["stats", text] ->
      case from_slug(text) {
        Ok(problem) -> Stats(Problem(problem))
        Error(Nil) -> NotFound(uri.path)
      }
    _ -> NotFound(uri.path)
  }
}

pub fn to_path(route: Route) -> String {
  case route {
    Home -> "/"
    Matches -> "/matches"
    Search -> "/search"
    Pursuits -> "/pursuits"
    Pursuit(id:) -> "/pursuits/" <> id
    Monitor -> "/monitor"
    Alternatives -> "/alternatives"
    Alternative(id:) -> "/alternatives/" <> id
    Stats(Overview) -> "/stats"
    Stats(Problem(problem)) -> "/stats/" <> slug(problem)
    Stats(OpenSource) -> "/stats/open-source"
    Stats(SfContracts) -> "/stats/sf-contracts"
    Stats(Sources) -> "/stats/sources"
    Stats(Review) -> "/stats/review"
    Stats(ReviewItem(id:)) -> "/stats/review/" <> id
    Stats(Letting(ccsj:, date:)) -> "/stats/lettings/" <> ccsj <> "/" <> date
    Welcome -> "/welcome"
    WelcomeCompany -> "/welcome/company"
    Docs -> "/docs"
    TestCases -> "/docs/tests"
    Notifications -> "/notifications"
    NotFound(path) -> path
  }
}
