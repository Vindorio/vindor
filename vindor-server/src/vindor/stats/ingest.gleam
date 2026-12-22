//// `make stats-data`: fetch the open data the Stats pages are built on into
//// stats.db. Safe to run again: bids are replaced, and item prices are fetched
//// only for the letting months that changed at the source.
////
//// The server's daily refresh (`vindor/ops/refresh`) calls `run` too.

import gleam/int
import gleam/io
import gleam/list
import gleam/result
import sqlight
import vindor/stats/federal
import vindor/stats/http
import vindor/stats/items
import vindor/stats/store
import vindor/stats/supply
import vindor/stats/txdot
import vindor_core/clock

pub fn main() -> Nil {
  case run(io.println) {
    Ok(Nil) -> Nil
    Error(message) -> {
      io.println_error("  failed: " <> message)
      halt(1)
    }
  }
}

/// Every pull in order, each line of progress through `say`. Stops at the
/// first that fails. What was sent to each host is logged either way.
pub fn run(say: fn(String) -> Nil) -> Result(Nil, String) {
  let outcome = pulls(say)
  log_requests(say)
  outcome
}

fn pulls(say: fn(String) -> Nil) -> Result(Nil, String) {
  let line = fn(text) { say("  " <> text) }

  say("TxDOT bid tabulations: fetching every bid…")
  use pulled <- result.try(step(fn(conn) { txdot.pull_bids(conn) }))
  line(
    int.to_string(pulled.bids)
    <> " bids in "
    <> int.to_string(pulled.lettings)
    <> " lettings; "
    <> int.to_string(pulled.findings)
    <> " things to review, on /stats/review",
  )

  say("TxDOT item prices: one request per letting month…")
  use pulled <- result.try(step(fn(conn) { items.pull(conn, line) }))
  line(
    int.to_string(pulled.rows)
    <> " item prices stored; "
    <> int.to_string(pulled.fetched)
    <> " of "
    <> int.to_string(pulled.months)
    <> " months fetched; "
    <> int.to_string(pulled.findings)
    <> " things to review",
  )

  say("USAspending: " <> federal.cohort <> "…")
  use pulled <- result.try(step(fn(conn) { federal.pull(conn, line) }))
  line(
    int.to_string(pulled.awards)
    <> " awards with "
    <> int.to_string(pulled.actions)
    <> " actions; "
    <> int.to_string(pulled.findings)
    <> " things to review",
  )

  say("USAspending: the ceiling each of those awards had when signed…")
  use found <- result.try(step(fn(conn) { federal.pull_ceilings(conn, line) }))
  line(int.to_string(found) <> " awards with a ceiling at award")

  say("USAspending: " <> federal.sub_cohort <> "…")
  use pulled <- result.try(step(fn(conn) { supply.pull(conn) }))
  line(
    int.to_string(pulled.reports)
    <> " reports of "
    <> int.to_string(pulled.subawards)
    <> " subawards; "
    <> int.to_string(pulled.findings)
    <> " things to review",
  )

  say("USAspending: what is on record for each company in those reports…")
  use found <- result.try(step(fn(conn) { supply.pull_evidence(conn, line) }))
  line(int.to_string(found) <> " companies with a profile")
  Ok(Nil)
}

/// One pull with the Stats database open.
fn step(
  pull: fn(sqlight.Connection) -> Result(a, String),
) -> Result(a, String) {
  store.with(pull) |> result.flatten
}

/// Record what this run sent to each host, so the sources page can say what
/// a pull of this size looked like.
fn log_requests(say: fn(String) -> Nil) -> Nil {
  let sent =
    list.map(http.tallies(), fn(t) {
      #(t.host, t.requests, t.refused, t.seconds)
    })
  let _ = store.with(fn(conn) { store.log_pull(conn, clock.now(), sent) })
  say("Requests this run:")
  list.each(http.tallies(), fn(t) {
    say(
      "  "
      <> t.host
      <> ": "
      <> int.to_string(t.requests)
      <> " requests in "
      <> int.to_string(t.seconds)
      <> " seconds, "
      <> int.to_string(t.refused)
      <> " refused",
    )
  })
}

@external(erlang, "erlang", "halt")
fn halt(code: Int) -> Nil
