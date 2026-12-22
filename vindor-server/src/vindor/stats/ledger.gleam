//// Everything the Stats pages could not simply state, each with how it ended
//// up: in the app, handled by a rule, left out with reasons, or waiting for
//// a person. The catalog knows the method questions and the source facts;
//// the data pulls add what they found.

import gleam/int
import gleam/json.{type Json}
import gleam/list
import sqlight.{type Connection}
import vindor/stats/store
import vindor_core/stats/catalog.{
  type Review, Handled, InApp, LeftOut, Review, Yours,
}

/// How a finding from a data pull ended up. `page` is the problem page it
/// belongs on.
type Settled {
  Settled(
    page: String,
    outcome: catalog.Outcome,
    links: List(#(String, String)),
    detail: Bool,
  )
}

fn settled(id: String, problem: String) -> Settled {
  case id {
    "txdot-item-sum" -> Settled("winners-curse", Handled, [], True)
    "txdot-joint-bids" -> Settled("winners-curse", Handled, [], True)
    "txdot-rank-order" -> Settled("winners-curse", Handled, [], True)
    "txdot-items-unpriced" -> Settled("unbalanced-bidding", Handled, [], True)
    "txdot-items-duplicate" -> Settled("unbalanced-bidding", Handled, [], True)
    "txdot-items-time" -> Settled("unbalanced-bidding", Handled, [], True)
    "fed-zero-base" -> Settled("cost-overrun", Handled, [], True)
    "sub-amounts-differ" -> Settled("supply-chain", Handled, [], True)
    "sub-names-alike" ->
      Settled(
        "supply-chain",
        Yours,
        [#("The names that match", "/stats/supply-chain")],
        False,
      )
    _ -> Settled(problem, Handled, [], False)
  }
}

/// Every item: method questions and source facts from the catalog, then
/// what the data pulls found.
pub fn entries(conn: Connection) -> List(Review) {
  let found =
    store.findings(conn)
    |> list.map(fn(f) {
      let how = settled(f.id, f.problem)
      let item =
        Review(
          id: f.id,
          problem: how.page,
          kind: "data",
          title: f.title,
          reason: f.reason,
          count: f.count,
          outcome: how.outcome,
          links: how.links,
          reasons: [],
          needs: "",
          detail: how.detail,
        )
      // The names that match wait for a person only while some group has
      // no answer; the count is the groups still waiting.
      case f.id, store.undecided(conn) {
        "sub-names-alike", 0 ->
          Review(
            ..item,
            outcome: Handled,
            reason: "Names equal once punctuation and words like INC and LLC are removed, under different UEIs. You have answered every group; the ones you called the same company are joined.",
          )
        "sub-names-alike", waiting -> Review(..item, count: waiting)
        _, _ -> item
      }
    })
  list.append(catalog.reviews_of(sources(conn)), found)
}

/// The catalog's sources, with what the data pulls saw filled in.
pub fn sources(conn: Connection) -> List(catalog.Source) {
  catalog.observe(catalog.sources(), fn(host) {
    case store.pulls(conn, host) {
      Ok(p) ->
        Ok(catalog.Seen(
          at: p.at,
          requests: p.requests,
          refused: p.refused,
          seconds: p.seconds,
          pulls: p.pulls,
          refused_ever: p.refused_ever,
        ))
      Error(Nil) -> Error(Nil)
    }
  })
}

/// A page's sources, with what the data pulls saw filled in.
pub fn observed(
  conn: Connection,
  of: List(catalog.Source),
) -> List(catalog.Source) {
  let filled = sources(conn)
  list.filter_map(of, fn(s) { list.find(filled, fn(f) { f.id == s.id }) })
}

/// The items that belong on one problem page.
pub fn for_page(conn: Connection, slug: String) -> List(Review) {
  list.filter(entries(conn), fn(r) { r.problem == slug })
}

pub fn find(conn: Connection, id: String) -> Result(Review, Nil) {
  list.find(entries(conn), fn(r) { r.id == id })
}

pub type Counts {
  Counts(in_app: Int, handled: Int, left_out: Int, yours: Int)
}

pub fn counts(all: List(Review)) -> Counts {
  let of = fn(outcome) { list.count(all, fn(r) { r.outcome == outcome }) }
  Counts(
    in_app: of(InApp),
    handled: of(Handled),
    left_out: of(LeftOut),
    // What waits for a person is counted in answers still to give.
    yours: list.filter(all, fn(r) { r.outcome == Yours })
      |> list.fold(0, fn(n, r) { n + int.max(r.count, 1) }),
  )
}

pub fn counts_to_json(c: Counts) -> Json {
  json.object([
    #("in_app", json.int(c.in_app)),
    #("handled", json.int(c.handled)),
    #("left_out", json.int(c.left_out)),
    #("yours", json.int(c.yours)),
  ])
}
