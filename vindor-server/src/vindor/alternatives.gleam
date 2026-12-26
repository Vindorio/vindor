//// Open alternatives: the public `alternatives.json` feed, kept in the
//// database as the daily refresh last fetched it, and what /api/alternatives
//// sends the page: each entry with the live federal contracts its company
//// holds, read from the contract graph, how many members follow it and who
//// offers to team up on it (`vindor/atproto/follow`). No amount of any award is read.

import gleam/dynamic/decode
import gleam/io
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/atproto/board
import vindor/graph
import vindor/graph/search
import vindor_core/alternatives as system_names
import vindor_core/api/alternatives.{
  type Award, type Entry, type Feed, type Listing, type Shown, Award, Listing,
  Shown,
}
import vindor_core/clock

/// The most awards shown for one entry, soonest to end first.
pub const awards_per_entry = 20

/// Keep `body` as the feed, in place of the one before.
pub fn store(conn: Connection, body: String) -> Result(Nil, sqlight.Error) {
  use _ <- result.try(sqlight.exec("delete from alternatives_feed", conn))
  sqlight.query(
    "insert into alternatives_feed (fetched_at, body) values (?1, ?2)",
    on: conn,
    with: [sqlight.text(clock.now()), sqlight.text(body)],
    expecting: decode.success(Nil),
  )
  |> result.replace(Nil)
}

/// The feed last stored. A stored body that no longer decodes counts as
/// none, and says so in the log.
pub fn latest(conn: Connection) -> Option(Feed) {
  let rows =
    sqlight.query(
      "select body from alternatives_feed order by fetched_at desc limit 1",
      on: conn,
      with: [],
      expecting: decode.at([0], decode.string),
    )
  case rows {
    Ok([body, ..]) ->
      case json.parse(body, alternatives.feed_decoder()) {
        Ok(feed) -> Some(feed)
        Error(_) -> {
          io.println_error(
            "alternatives: the stored feed does not decode; showing none",
          )
          None
        }
      }
    _ -> None
  }
}

/// The live awards held by any of `ueis`: ending today or later, soonest
/// first, at most `awards_per_entry`. Empty without a graph file.
///
/// `rebid_window` is the rule `vindor/graph/companies.recompetes` uses: the
/// current end date is 180 to 540 days after `today`.
/// Decodes one row shared by `awards` and `named_awards`: piid, office,
/// naics, current end, potential end, in the rebid window.
fn award_decoder() -> decode.Decoder(Award) {
  use piid <- decode.field(0, decode.string)
  use office <- decode.field(1, decode.string)
  use naics <- decode.field(2, decode.string)
  use current_end <- decode.field(3, decode.string)
  use potential_end <- decode.field(4, decode.string)
  use rebid_window <- decode.field(5, sqlight.decode_bool())
  decode.success(Award(
    piid:,
    office: search.filled(office),
    naics: search.filled(naics),
    current_end: search.filled(current_end),
    potential_end: search.filled(potential_end),
    rebid_window:,
  ))
}

pub fn awards(
  graph_path: String,
  ueis: List(String),
  today: String,
) -> List(Award) {
  case ueis {
    [] -> []
    _ ->
      graph.with(graph_path, fn(conn) {
        sqlight.query(
          "select a.piid, a.office_code, a.naics, a.current_end_date,
             a.potential_end_date,
             a.current_end_date between date(?2, '+180 days')
               and date(?2, '+540 days')
           from awards a
           where a.recipient_uei in (select value from json_each(?1))
             and a.current_end_date >= ?2
           order by a.current_end_date, a.piid
           limit ?3",
          on: conn,
          with: [
            search.json_strings(ueis),
            sqlight.text(today),
            sqlight.int(awards_per_entry),
          ],
          expecting: award_decoder(),
        )
        |> result.unwrap([])
      })
      |> result.unwrap([])
  }
}

/// The live awards whose own description names one of these systems
/// (`vindor_core/alternatives.system_phrases`), ending today or later,
/// soonest first, at most `awards_per_entry`. Empty without a graph file,
/// or when `products` gives no phrase worth searching.
pub fn named_awards(
  graph_path: String,
  products: List(String),
  today: String,
) -> List(Award) {
  let phrases =
    products
    |> list.flat_map(system_names.system_phrases)
    |> list.unique
  case phrases {
    [] -> []
    _ ->
      graph.with(graph_path, fn(conn) {
        sqlight.query(
          "select a.piid, a.office_code, a.naics, a.current_end_date,
             a.potential_end_date,
             a.current_end_date between date(?2, '+180 days')
               and date(?2, '+540 days')
           from awards a
           where a.text_id in (
               select rowid from texts_fts where texts_fts match ?1
             )
             and a.current_end_date >= ?2
           order by a.current_end_date, a.piid
           limit ?3",
          on: conn,
          with: [
            sqlight.text("award : (" <> string.join(phrases, " OR ") <> ")"),
            sqlight.text(today),
            sqlight.int(awards_per_entry),
          ],
          expecting: award_decoder(),
        )
        |> result.unwrap([])
      })
      |> result.unwrap([])
  }
}

/// One entry as the page shows it. An entry about an agency's own system
/// (no company) has no awards. `viewer` is the signed-in member's did, for
/// `mine`: the intents they hold on this entry.
pub fn shown(
  conn: Connection,
  graph_path: String,
  entry: Entry,
  today: String,
  viewer: Option(String),
) -> Shown {
  let held = case entry.company {
    Some(company) -> awards(graph_path, company.ueis, today)
    None -> []
  }
  let named = case entry.company {
    Some(_) -> []
    None -> {
      let products = entry.systems |> list.map(fn(s) { s.product })
      named_awards(graph_path, products, today)
    }
  }
  let mine = case viewer {
    Some(did) ->
      board.own_follows(conn, did, entry.url)
      |> list.map(fn(follow) { follow.1 })
      |> list.unique
    None -> []
  }
  Shown(
    entry:,
    awards: held,
    named:,
    followers: board.follow_count(conn, entry.url, "follow"),
    teammates: board.team_handles(conn, entry.url),
    mine:,
  )
}

/// Every entry of the stored feed; empty when none is stored.
pub fn listing(conn: Connection, graph_path: String, today: String) -> Listing {
  case latest(conn) {
    Some(feed) ->
      Listing(
        site: feed.site,
        license: feed.license,
        generated: feed.generated,
        entries: list.map(feed.entries, shown(conn, graph_path, _, today, None)),
      )
    None -> Listing(site: "", license: "", generated: "", entries: [])
  }
}

/// The entry with this id in the stored feed; Error when there is none.
pub fn entry(conn: Connection, id: String) -> Result(Entry, Nil) {
  use feed <- result.try(latest(conn) |> option.to_result(Nil))
  list.find(feed.entries, fn(e) { e.id == id })
}

/// The entry with this id, shown to `viewer`; Error when there is none.
pub fn one(
  conn: Connection,
  graph_path: String,
  id: String,
  today: String,
  viewer: Option(String),
) -> Result(Shown, Nil) {
  use entry <- result.map(entry(conn, id))
  shown(conn, graph_path, entry, today, viewer)
}
