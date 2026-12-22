//// News for followers: what a member who follows an open-alternatives entry
//// (or offers to team up on it) is told about it. Two things count: a new
//// cited event in the entry's record, and one of the entry company's federal
//// awards entering its rebid window (`vindor_core/api/alternatives.happenings`).
////
//// Only what happens after the member started following is news. When a
//// member follows an entry (`watch`, from `vindor/atproto/follow`), or the
//// daily refresh first sees a follow made elsewhere, every happening already
//// there is stored as baseline and never shown. Each refresh after that
//// stores what is new, with the day it was first seen. GET
//// /api/alternatives/news reads it back with `for_member`.

import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import sqlight.{type Connection}
import vindor/alternatives
import vindor_core/api/alternatives.{type Entry, type Happening, type News, News} as alternatives_api

/// Start watching `subject` (an entry's web page) for `did`: every happening
/// there today becomes baseline. Nothing changes when it is watched already,
/// or when no stored feed has the entry (the next refresh takes the baseline
/// then).
pub fn watch(
  conn: Connection,
  graph_path: String,
  did: String,
  subject: String,
  today: String,
) -> Result(Nil, sqlight.Error) {
  use watched <- result.try(is_watched(conn, did, subject))
  let entry = case alternatives.latest(conn) {
    Some(feed) -> list.find(feed.entries, fn(e) { e.url == subject })
    None -> Error(Nil)
  }
  case watched, entry {
    False, Ok(entry) ->
      in_transaction(conn, fn() {
        baseline(
          conn,
          did,
          entry,
          happenings_of(graph_path, entry, today),
          today,
        )
      })
    _, _ -> Ok(Nil)
  }
}

/// The daily step: forget watches whose follow is gone, take the baseline
/// for follows not yet watched, and store what is new for the rest. Returns
/// how many pieces of news were stored. Without a stored feed it touches
/// nothing.
pub fn refresh(
  conn: Connection,
  graph_path: String,
  today: String,
) -> Result(Int, sqlight.Error) {
  case alternatives.latest(conn) {
    None -> Ok(0)
    Some(feed) -> {
      use follows <- result.try(follows(conn))
      let by_url =
        list.fold(feed.entries, dict.new(), fn(acc, entry) {
          dict.insert(acc, entry.url, entry)
        })
      let followed: Dict(String, List(String)) =
        list.fold(follows, dict.new(), fn(acc, follow) {
          let #(did, subject) = follow
          dict.upsert(acc, subject, fn(dids) {
            case dids {
              Some(dids) -> [did, ..dids]
              None -> [did]
            }
          })
        })
      in_transaction(conn, fn() {
        use _ <- result.try(forget_unfollowed(conn))
        dict.to_list(followed)
        |> list.try_fold(0, fn(total, pair) {
          let #(subject, dids) = pair
          case dict.get(by_url, subject) {
            Error(Nil) -> Ok(total)
            Ok(entry) -> {
              let found = happenings_of(graph_path, entry, today)
              list.try_fold(dids, total, fn(total, did) {
                use watched <- result.try(is_watched(conn, did, subject))
                case watched {
                  False ->
                    baseline(conn, did, entry, found, today)
                    |> result.replace(total)
                  True ->
                    store(conn, did, entry, found, today, False)
                    |> result.map(fn(added) { total + added })
                }
              })
            }
          }
        })
      })
    }
  }
}

/// A member's news, newest first, at most `limit`, for the entries they
/// still follow. A stored item that no longer decodes is left out.
pub fn for_member(conn: Connection, did: String, limit: Int) -> List(News) {
  sqlight.query(
    "select n.body from follow_news n
     where n.did = ?1 and n.baseline = 0
       and exists (select 1 from net_follows f
                   where f.did = n.did and f.subject = n.subject)
     order by n.found_at desc, n.key
     limit ?2",
    on: conn,
    with: [sqlight.text(did), sqlight.int(limit)],
    expecting: decode.at([0], decode.string),
  )
  |> result.unwrap([])
  |> list.filter_map(fn(body) {
    json.parse(body, alternatives_api.news_decoder())
    |> result.replace_error(Nil)
  })
}

// --- inside ------------------------------------------------------------------

fn happenings_of(
  graph_path: String,
  entry: Entry,
  today: String,
) -> List(#(String, Happening)) {
  let awards = case entry.company {
    Some(company) -> alternatives.awards(graph_path, company.ueis, today)
    None -> []
  }
  alternatives_api.happenings(entry, awards)
}

/// Every (did, subject) that some follow or team record holds.
fn follows(conn: Connection) -> Result(List(#(String, String)), sqlight.Error) {
  sqlight.query(
    "select distinct did, subject from net_follows order by subject, did",
    on: conn,
    with: [],
    expecting: {
      use did <- decode.field(0, decode.string)
      use subject <- decode.field(1, decode.string)
      decode.success(#(did, subject))
    },
  )
}

fn forget_unfollowed(conn: Connection) -> Result(Nil, sqlight.Error) {
  let gone =
    " where not exists (select 1 from net_follows f
        where f.did = t.did and f.subject = t.subject)"
  use _ <- result.try(sqlight.exec("delete from follow_news as t" <> gone, conn))
  sqlight.exec("delete from follow_watch as t" <> gone, conn)
}

fn is_watched(
  conn: Connection,
  did: String,
  subject: String,
) -> Result(Bool, sqlight.Error) {
  sqlight.query(
    "select count(*) from follow_watch where did = ?1 and subject = ?2",
    on: conn,
    with: [sqlight.text(did), sqlight.text(subject)],
    expecting: decode.at([0], decode.int),
  )
  |> result.map(fn(rows) { rows != [0] })
}

/// Watch from `today`, with everything found so far as baseline.
fn baseline(
  conn: Connection,
  did: String,
  entry: Entry,
  found: List(#(String, Happening)),
  today: String,
) -> Result(Nil, sqlight.Error) {
  use _ <- result.try(sqlight.query(
    "insert or ignore into follow_watch (did, subject, since)
       values (?1, ?2, ?3)",
    on: conn,
    with: [sqlight.text(did), sqlight.text(entry.url), sqlight.text(today)],
    expecting: decode.success(Nil),
  ))
  store(conn, did, entry, found, today, True) |> result.replace(Nil)
}

/// Store each happening not stored before; how many were new.
fn store(
  conn: Connection,
  did: String,
  entry: Entry,
  found: List(#(String, Happening)),
  today: String,
  is_baseline: Bool,
) -> Result(Int, sqlight.Error) {
  list.try_fold(found, 0, fn(added, pair) {
    let #(key, what) = pair
    let body =
      News(
        entry: entry.id,
        url: entry.url,
        title: entry.title,
        key:,
        found: today,
        what:,
      )
      |> alternatives_api.news_to_json
      |> json.to_string
    sqlight.query(
      "insert or ignore into follow_news
         (did, subject, key, found_at, baseline, body)
       values (?1, ?2, ?3, ?4, ?5, ?6)
       returning 1",
      on: conn,
      with: [
        sqlight.text(did),
        sqlight.text(entry.url),
        sqlight.text(key),
        sqlight.text(today),
        sqlight.bool(is_baseline),
        sqlight.text(body),
      ],
      expecting: decode.success(Nil),
    )
    |> result.map(fn(rows) { added + list.length(rows) })
  })
}

fn in_transaction(
  conn: Connection,
  work: fn() -> Result(a, sqlight.Error),
) -> Result(a, sqlight.Error) {
  use _ <- result.try(sqlight.exec("begin immediate", conn))
  case work() {
    Ok(value) -> sqlight.exec("commit", conn) |> result.replace(value)
    Error(e) -> {
      let _ = sqlight.exec("rollback", conn)
      Error(e)
    }
  }
}
