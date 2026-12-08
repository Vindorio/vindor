//// `make stats-data`: fetch the open data the Stats pages are built on into
//// stats.db. Safe to run again: bids are replaced, and item prices are fetched
//// only for the letting months that changed at the source.

import gleam/int
import gleam/io
import gleam/list
import vgj/clock
import vgj/stats/federal
import vgj/stats/http
import vgj/stats/items
import vgj/stats/store
import vgj/stats/supply
import vgj/stats/txdot

pub fn main() -> Nil {
  io.println("TxDOT bid tabulations: fetching every bid…")
  let outcome = store.with(fn(conn) { txdot.pull_bids(conn) })
  case outcome {
    Ok(Ok(pulled)) ->
      io.println(
        "  "
        <> int.to_string(pulled.bids)
        <> " bids in "
        <> int.to_string(pulled.lettings)
        <> " lettings; "
        <> int.to_string(pulled.findings)
        <> " things to review, on /stats/review",
      )
    Ok(Error(message)) -> fail(message)
    Error(message) -> fail(message)
  }

  io.println("TxDOT item prices: one request per letting month…")
  let outcome =
    store.with(fn(conn) {
      items.pull(conn, fn(line) { io.println("  " <> line) })
    })
  case outcome {
    Ok(Ok(pulled)) ->
      io.println(
        "  "
        <> int.to_string(pulled.rows)
        <> " item prices stored; "
        <> int.to_string(pulled.fetched)
        <> " of "
        <> int.to_string(pulled.months)
        <> " months fetched; "
        <> int.to_string(pulled.findings)
        <> " things to review",
      )
    Ok(Error(message)) -> fail(message)
    Error(message) -> fail(message)
  }

  io.println("USAspending: " <> federal.cohort <> "…")
  let outcome =
    store.with(fn(conn) {
      federal.pull(conn, fn(line) { io.println("  " <> line) })
    })
  case outcome {
    Ok(Ok(pulled)) ->
      io.println(
        "  "
        <> int.to_string(pulled.awards)
        <> " awards with "
        <> int.to_string(pulled.actions)
        <> " actions; "
        <> int.to_string(pulled.findings)
        <> " things to review",
      )
    Ok(Error(message)) -> fail(message)
    Error(message) -> fail(message)
  }

  io.println("USAspending: the ceiling each of those awards had when signed…")
  let outcome =
    store.with(fn(conn) {
      federal.pull_ceilings(conn, fn(line) { io.println("  " <> line) })
    })
  case outcome {
    Ok(Ok(found)) ->
      io.println(
        "  " <> int.to_string(found) <> " awards with a ceiling at award",
      )
    Ok(Error(message)) -> fail(message)
    Error(message) -> fail(message)
  }

  io.println("USAspending: " <> federal.sub_cohort <> "…")
  let outcome = store.with(fn(conn) { supply.pull(conn) })
  case outcome {
    Ok(Ok(pulled)) ->
      io.println(
        "  "
        <> int.to_string(pulled.reports)
        <> " reports of "
        <> int.to_string(pulled.subawards)
        <> " subawards; "
        <> int.to_string(pulled.findings)
        <> " things to review",
      )
    Ok(Error(message)) -> fail(message)
    Error(message) -> fail(message)
  }

  io.println(
    "USAspending: what is on record for each company in those reports…",
  )
  let outcome =
    store.with(fn(conn) {
      supply.pull_evidence(conn, fn(line) { io.println("  " <> line) })
    })
  case outcome {
    Ok(Ok(found)) ->
      io.println("  " <> int.to_string(found) <> " companies with a profile")
    Ok(Error(message)) -> fail(message)
    Error(message) -> fail(message)
  }

  io.println("Requests this run:")
  log_requests()
}

/// Record what this run sent to each host, so the sources page can say what
/// a pull of this size looked like.
fn log_requests() -> Nil {
  let sent =
    list.map(http.tallies(), fn(t) {
      #(t.host, t.requests, t.refused, t.seconds)
    })
  let _ = store.with(fn(conn) { store.log_pull(conn, clock.now(), sent) })
  list.each(http.tallies(), fn(t) {
    io.println(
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

fn fail(message: String) -> Nil {
  io.println_error("  failed: " <> message)
  log_requests()
  halt(1)
}

@external(erlang, "erlang", "halt")
fn halt(code: Int) -> Nil
