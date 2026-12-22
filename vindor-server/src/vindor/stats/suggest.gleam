//// `make stats-suggest`: ask a model whether the name of each group of
//// matching names is distinctive, and keep its answer.
////
//// The answer is one reason behind the suggestion on a card; the table in
//// `names` decides the suggestion, and only a person's answer joins two
//// identifiers. The model is not asked whether the records are one company:
//// that is the decision, and the records alone do not settle it.
////
//// The questions can go to two places only. With `VINDOR_JEV_ENDPOINT` unset
//// they go to TypeSafe's Jev, with the key in `TYPESAFE_API_KEY`; the one
//// thing sent is a registered company name, a public record. With the
//// endpoint set to an address on this computer they go to that model and
//// nothing leaves. Any other endpoint is refused.

import gleam/dict
import gleam/float
import gleam/int
import gleam/io
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri
import sqlight.{type Connection}
import vindor/config
import vindor/db
import vindor/matching/jev
import vindor/stats/federal
import vindor/stats/names
import vindor/stats/store
import vindor/stats/supply
import vindor_core/clock
import vindor_core/stats/doc

/// The name a model is asked about: the registered name of the identifier
/// most reports use (the first such in the group's order), or the name as
/// the group is listed when no identifier has a profile.
pub fn asked_name(match: doc.Match) -> String {
  let registered =
    list.filter(match.records, fn(r) { r.registered != "" })
    |> list.sort(fn(a, b) { int.compare(b.reports, a.reports) })
  case registered {
    [most, ..] -> most.registered
    [] -> match.name
  }
}

/// What the model is shown: the name, and nothing else. A field it does not
/// need could sway the answer.
pub fn state(match: doc.Match) -> Json {
  json.object([#("company_name", json.string(asked_name(match)))])
}

/// Whether an address is on this computer.
pub fn local(url: String) -> Bool {
  case uri.parse(url) {
    Ok(parsed) ->
      case parsed.host {
        Some(host) ->
          list.contains(["localhost", "127.0.0.1", "::1", "[::1]"], host)
          || string.ends_with(host, ".localhost")
        _ -> False
      }
    Error(Nil) -> False
  }
}

/// Where the questions go.
pub type Target {
  /// TypeSafe's Jev, with the key from `TYPESAFE_API_KEY`.
  Hosted(key: String)
  /// A model on this computer, at `VINDOR_JEV_ENDPOINT`.
  Local(url: String)
  /// No endpoint is set and there is no key, so there is no model to ask.
  NoKey
  /// `VINDOR_JEV_ENDPOINT` names another computer that is not TypeSafe's.
  Refused(url: String)
}

/// Decide where to ask from what `VINDOR_JEV_ENDPOINT` holds ("" when unset) and
/// the TypeSafe key. The key only matters when no endpoint is set: it is
/// never sent to another server.
pub fn target(endpoint: String, key: Option(String)) -> Target {
  case string.trim(endpoint), key {
    "", Some(key) -> Hosted(key)
    "", None -> NoKey
    url, _ ->
      case local(url) {
        True -> Local(url)
        False -> Refused(url)
      }
  }
}

/// Ask about the name of every group and store each answer. `ask` gives the
/// probability that a group's name is distinctive and the model's name.
/// Returns how many groups got a reading. It stops at the first failure and
/// stores nothing for that group: a failed call is not an answer.
pub fn run(
  conn: Connection,
  ask: fn(doc.Match) -> Result(#(Float, String), String),
  at: String,
) -> Result(Int, String) {
  let groups =
    supply.matches(
      federal.reports(conn),
      federal.recipients(conn),
      store.verdicts(conn),
      [],
    )
  list.try_fold(groups, 0, fn(done, group) {
    use #(distinctive, model) <- result.try(ask(group))
    case distinctive >=. 0.0 && distinctive <=. 1.0 {
      True -> {
        store.set_reading(conn, group.id, distinctive, model, at)
        Ok(done + 1)
      }
      False -> Error("the model gave a probability outside 0 to 1")
    }
  })
}

pub fn main() -> Nil {
  let endpoint = config.get("VINDOR_JEV_ENDPOINT") |> result.unwrap("")
  case target(endpoint, jev.env_key()) {
    Hosted(key) ->
      suggest(
        key,
        "Asking Jev at api.typesafe.ai whether each group's name is distinctive. Only the registered company name is sent…",
      )
    // The key is a placeholder: a local model needs none, and the TypeSafe
    // key is never sent to another server.
    Local(url) ->
      suggest(
        "local",
        "Asking the model at "
          <> url
          <> " whether each group's name is distinctive…",
      )
    NoKey ->
      io.println(
        "TYPESAFE_API_KEY is not set, and VINDOR_JEV_ENDPOINT names no model on this computer, so there is no model to ask. Nothing was asked and nothing changed.",
      )
    Refused(url) -> {
      io.println_error(
        "VINDOR_JEV_ENDPOINT is "
        <> url
        <> ", which is not on this computer. Suggestions are asked only of TypeSafe's Jev (leave the endpoint unset) or of a model on this computer; nothing was asked.",
      )
      halt(1)
    }
  }
}

fn suggest(key: String, saying: String) -> Nil {
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let assert Ok(app) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(app)
  io.println(saying)
  let outcome =
    store.with(fn(conn) {
      run(
        conn,
        fn(group) {
          jev.ask(app, key, "Name: " <> asked_name(group), state(group), [
            #("distinctive", jev.Noul(names.question)),
          ])
          |> result.map_error(jev.describe_error)
          |> result.try(fn(reply) {
            case dict.get(reply.answers, "distinctive") {
              Ok(jev.NoulAnswer(probability)) -> {
                io.println(
                  "  "
                  <> group.name
                  <> ": "
                  <> int.to_string(float_percent(probability))
                  <> "% distinctive",
                )
                Ok(#(probability, reply.model))
              }
              _ -> Error("the model did not answer the question")
            }
          })
        },
        clock.now(),
      )
    })
  case outcome {
    Ok(Ok(done)) ->
      io.println(
        "  "
        <> int.to_string(done)
        <> " readings stored. Each card on /stats/supply-chain shows the suggestion they lead to; no number changes.",
      )
    Ok(Error(message)) -> {
      io.println_error("  failed: " <> message)
      halt(1)
    }
    Error(message) -> {
      io.println_error("  failed: " <> message)
      halt(1)
    }
  }
}

fn float_percent(x: Float) -> Int {
  float.round(x *. 100.0)
}

@external(erlang, "erlang", "halt")
fn halt(code: Int) -> Nil
