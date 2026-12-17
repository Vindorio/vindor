//// The atproto event log and the records folded from it.
////
//// `atproto_events` keeps every Jetstream event we received, as it came,
//// and is never trimmed. `records` is the document store: one row per
//// record, keyed by its at:// URI, the record kept as JSON. The teaming
//// board (`vindor/atproto/board`) holds the valid ones in tables of their
//// own. Both are derived: `replay` throws them away and folds the whole
//// log again.
////
//// Records are untrusted input ("there is no lexicon police"). They are
//// stored as they came and checked when read (`vindor_core/atproto/teaming`).

import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import sqlight.{type Connection}
import vindor/atproto/board
import vindor_core/atproto/jetstream.{type Event}

pub const schema = "
create table if not exists atproto_events (
  seq integer primary key autoincrement,
  received_at text not null default (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  time_us integer not null, kind text not null, did text not null,
  collection text not null default '', rkey text not null default '',
  op text not null default '', raw text not null,
  -- How the event got here: 'jetstream' (the reader), 'import' (a file of
  -- an older log) or 'backfill' (read from the account's own server).
  via text not null default 'jetstream');
-- Jetstream is resumed a few seconds early, so the same event can arrive
-- twice; the second copy is dropped here.
create unique index if not exists atproto_events_once
  on atproto_events (time_us, did, kind, collection, rkey);
create table if not exists records (
  uri text primary key, did text not null, collection text not null,
  rkey text not null, cid text not null, json text not null,
  time_us integer not null);
create index if not exists records_of on records (collection, did);
"

pub type StoredRecord {
  StoredRecord(
    uri: String,
    did: String,
    collection: String,
    rkey: String,
    cid: String,
    json: String,
    time_us: Int,
  )
}

/// Create the tables, and bring a database from before `via` up to date.
pub fn migrate(conn: Connection) -> Result(Nil, sqlight.Error) {
  use _ <- result.try(sqlight.exec(schema, conn))
  use have <- result.try(sqlight.query(
    "select count(*) from pragma_table_info('atproto_events')
     where name = 'via'",
    on: conn,
    with: [],
    expecting: decode.at([0], decode.int),
  ))
  case have {
    [0] ->
      sqlight.exec(
        "alter table atproto_events
         add column via text not null default 'jetstream'",
        conn,
      )
    _ -> Ok(Nil)
  }
}

/// Append one raw Jetstream event to the log and fold it into `records`.
/// Returns False when the event was already in the log.
pub fn append(
  conn: Connection,
  event: Event,
  raw: String,
) -> Result(Bool, sqlight.Error) {
  append_from(conn, event, raw, "jetstream")
}

/// The same, for an event that did not come from the reader: `via` is
/// "import" or "backfill". Such an event never moves the reader's cursor.
pub fn append_from(
  conn: Connection,
  event: Event,
  raw: String,
  via: String,
) -> Result(Bool, sqlight.Error) {
  let #(kind, collection, rkey, op) = describe(event)
  use rows <- result.try(sqlight.query(
    "insert or ignore into atproto_events
       (time_us, kind, did, collection, rkey, op, raw, via)
     values (?, ?, ?, ?, ?, ?, ?, ?) returning seq",
    on: conn,
    with: [
      sqlight.int(event.time_us),
      sqlight.text(kind),
      sqlight.text(event.did),
      sqlight.text(collection),
      sqlight.text(rkey),
      sqlight.text(op),
      sqlight.text(raw),
      sqlight.text(via),
    ],
    expecting: decode.at([0], decode.int),
  ))
  case rows {
    [] -> Ok(False)
    _ -> fold(conn, event) |> result.replace(True)
  }
}

/// Apply one event to `records` and to the teaming board. Idempotent, and
/// never moves anything back to an older version: `records` keeps the
/// newest version of each record, and the board is brought in line with
/// whatever `records` holds afterwards.
pub fn fold(conn: Connection, event: Event) -> Result(Nil, sqlight.Error) {
  use _ <- result.try(fold_record(conn, event))
  case event {
    jetstream.Commit(did:, collection:, rkey:, ..) ->
      board.project(conn, did:, collection:, rkey:)
    jetstream.Account(did:, time_us:, active:, ..) ->
      board.set_active(conn, did:, active:, time_us:)
    jetstream.Identity(did:, time_us:, handle: Some(handle)) ->
      board.set_handle(conn, did:, handle:, time_us:)
    jetstream.Identity(handle: None, ..) -> Ok(Nil)
  }
}

fn fold_record(conn: Connection, event: Event) -> Result(Nil, sqlight.Error) {
  case event {
    jetstream.Commit(
      did:,
      time_us:,
      operation: jetstream.Delete,
      collection:,
      rkey:,
      ..,
    ) ->
      sqlight.query(
        "delete from records where uri = ? and time_us <= ?",
        on: conn,
        with: [
          sqlight.text(jetstream.at_uri(did, collection, rkey)),
          sqlight.int(time_us),
        ],
        expecting: decode.success(Nil),
      )
      |> result.replace(Nil)
    jetstream.Commit(
      did:,
      time_us:,
      collection:,
      rkey:,
      cid:,
      record: Some(record),
      ..,
    ) ->
      sqlight.query(
        "insert into records (uri, did, collection, rkey, cid, json, time_us)
         values (?, ?, ?, ?, ?, ?, ?)
         on conflict (uri) do update set
           cid = excluded.cid, json = excluded.json, time_us = excluded.time_us
         where excluded.time_us >= records.time_us",
        on: conn,
        with: [
          sqlight.text(jetstream.at_uri(did, collection, rkey)),
          sqlight.text(did),
          sqlight.text(collection),
          sqlight.text(rkey),
          sqlight.text(option.unwrap(cid, "")),
          sqlight.text(encode_json(record)),
          sqlight.int(time_us),
        ],
        expecting: decode.success(Nil),
      )
      |> result.replace(Nil)
    // A create or update without a record body, and account or identity
    // events: nothing to put in `records`.
    _ -> Ok(Nil)
  }
}

/// A record this server has just written to a member's own repository:
/// put it in `records` and on the board at once, so the member sees it
/// without waiting for Jetstream. It is not logged. The same change comes
/// back through Jetstream and is logged then.
///
/// It takes no place on Jetstream's clock: it keeps the time of the version
/// it replaces (0 for a new record), so the event that follows, and every
/// later one, still wins.
pub fn wrote(
  conn: Connection,
  did did: String,
  collection collection: String,
  rkey rkey: String,
  cid cid: String,
  record record: json.Json,
) -> Result(Nil, sqlight.Error) {
  use _ <- result.try(sqlight.query(
    "insert into records (uri, did, collection, rkey, cid, json, time_us)
       values (?, ?, ?, ?, ?, ?, 0)
       on conflict (uri) do update set
         cid = excluded.cid, json = excluded.json",
    on: conn,
    with: [
      sqlight.text(jetstream.at_uri(did, collection, rkey)),
      sqlight.text(did),
      sqlight.text(collection),
      sqlight.text(rkey),
      sqlight.text(cid),
      sqlight.text(json.to_string(record)),
    ],
    expecting: decode.success(Nil),
  ))
  board.project(conn, did:, collection:, rkey:)
}

/// A record this server has just deleted from a member's own repository.
pub fn removed(
  conn: Connection,
  did did: String,
  collection collection: String,
  rkey rkey: String,
) -> Result(Nil, sqlight.Error) {
  use _ <- result.try(sqlight.query(
    "delete from records where uri = ?",
    on: conn,
    with: [sqlight.text(jetstream.at_uri(did, collection, rkey))],
    expecting: decode.success(Nil),
  ))
  board.project(conn, did:, collection:, rkey:)
}

/// Throw `records` and the teaming board away and fold the whole log
/// again, oldest first, in one transaction: a reader sees the old tables
/// or the new ones, never half. Returns how many events were folded.
pub fn replay(conn: Connection) -> Result(Int, sqlight.Error) {
  use _ <- result.try(sqlight.exec("begin immediate", conn))
  let folded = {
    use _ <- result.try(sqlight.exec("delete from records", conn))
    use _ <- result.try(board.clear(conn))
    use raws <- result.try(sqlight.query(
      "select raw from atproto_events order by seq",
      on: conn,
      with: [],
      expecting: decode.at([0], decode.string),
    ))
    use count <- result.try(
      list.try_fold(raws, 0, fn(count, raw) {
        case jetstream.parse(raw) {
          Ok(event) -> fold(conn, event) |> result.replace(count + 1)
          // Only parsed events are appended, so this can't happen; skip it.
          Error(_) -> Ok(count)
        }
      }),
    )
    board.restore_handles(conn) |> result.replace(count)
  }
  case folded {
    Ok(count) -> sqlight.exec("commit", conn) |> result.replace(count)
    Error(e) -> {
      let _ = sqlight.exec("rollback", conn)
      Error(e)
    }
  }
}

/// Where to resume Jetstream: the newest `time_us` the reader itself
/// received. Imported and backfilled events do not count: they say nothing
/// about how far the reader got.
pub fn cursor(conn: Connection) -> Option(Int) {
  sqlight.query(
    "select max(time_us) from atproto_events where via = 'jetstream'",
    on: conn,
    with: [],
    expecting: decode.at([0], decode.optional(decode.int)),
  )
  |> result.replace_error(Nil)
  |> result.try(list.first)
  |> result.unwrap(None)
}

/// Every DID that has written a record we keep. Account and identity events
/// are kept only for these.
pub fn known_dids(conn: Connection) -> List(String) {
  sqlight.query(
    "select distinct did from atproto_events where kind = 'commit'",
    on: conn,
    with: [],
    expecting: decode.at([0], decode.string),
  )
  |> result.unwrap([])
}

/// The records we hold for one account in one collection: each key with
/// its cid.
pub fn held(
  conn: Connection,
  did: String,
  collection: String,
) -> List(#(String, String)) {
  sqlight.query(
    "select rkey, cid from records where did = ? and collection = ?",
    on: conn,
    with: [sqlight.text(did), sqlight.text(collection)],
    expecting: {
      use rkey <- decode.field(0, decode.string)
      use cid <- decode.field(1, decode.string)
      decode.success(#(rkey, cid))
    },
  )
  |> result.unwrap([])
}

pub fn records(conn: Connection, collection: String) -> List(StoredRecord) {
  sqlight.query(
    "select uri, did, collection, rkey, cid, json, time_us from records
     where collection = ? order by time_us desc",
    on: conn,
    with: [sqlight.text(collection)],
    expecting: record_decoder(),
  )
  |> result.unwrap([])
}

pub fn record(conn: Connection, uri: String) -> Result(StoredRecord, Nil) {
  sqlight.query(
    "select uri, did, collection, rkey, cid, json, time_us from records
     where uri = ?",
    on: conn,
    with: [sqlight.text(uri)],
    expecting: record_decoder(),
  )
  |> result.replace_error(Nil)
  |> result.try(list.first)
}

pub fn count_events(conn: Connection) -> Int {
  sqlight.query(
    "select count(*) from atproto_events",
    on: conn,
    with: [],
    expecting: decode.at([0], decode.int),
  )
  |> result.replace_error(Nil)
  |> result.try(list.first)
  |> result.unwrap(0)
}

fn record_decoder() -> decode.Decoder(StoredRecord) {
  use uri <- decode.field(0, decode.string)
  use did <- decode.field(1, decode.string)
  use collection <- decode.field(2, decode.string)
  use rkey <- decode.field(3, decode.string)
  use cid <- decode.field(4, decode.string)
  use json <- decode.field(5, decode.string)
  use time_us <- decode.field(6, decode.int)
  decode.success(StoredRecord(
    uri:,
    did:,
    collection:,
    rkey:,
    cid:,
    json:,
    time_us:,
  ))
}

fn describe(event: Event) -> #(String, String, String, String) {
  case event {
    jetstream.Commit(collection:, rkey:, operation:, ..) -> #(
      "commit",
      collection,
      rkey,
      case operation {
        jetstream.Create -> "create"
        jetstream.Update -> "update"
        jetstream.Delete -> "delete"
      },
    )
    jetstream.Account(..) -> #("account", "", "", "")
    jetstream.Identity(..) -> #("identity", "", "", "")
  }
}

@external(erlang, "vindor_atproto_ffi", "encode_json")
pub fn encode_json(value: Dynamic) -> String
