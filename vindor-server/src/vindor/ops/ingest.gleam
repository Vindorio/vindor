//// The daily ingest: `make ingest`.
////
//// `scripts/refresh-contracts.py --all` turns SAM.gov's public file into
//// `data/notices.jsonl`, every open notice, one per line. This reads that
//// file and brings the `contracts` table in line with it:
////
//// - a notice not seen before is added, with today as `first_seen` (the
////   alert only looks at notices first seen since the last alert);
//// - a notice whose text changed is replaced and embedded again;
//// - a notice whose deadline has passed is closed;
//// - a notice missing from the file is closed, unless more than a fifth of
////   the open ones went missing at once, which means a bad download, not
////   a busy day: then none are closed.

import gleam/bit_array
import gleam/crypto
import gleam/dict
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/result
import gleam/set
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import sqlight.{type Connection}
import vindor/config
import vindor/db
import vindor/embed/model2vec
import vindor/embed/vectors
import vindor/finder/awards
import vindor/finder/store as finder_store
import vindor_core/clock
import vindor_core/contract.{type Contract}
import wisp

pub type Report {
  Report(
    read: Int,
    added: Int,
    changed: Int,
    /// Closed because the deadline passed.
    expired: Int,
    /// Closed because SAM.gov no longer lists them.
    withdrawn: Int,
    /// True when too many went missing at once and none were closed.
    guarded: Bool,
  )
}

pub fn main() -> Nil {
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let path = notices_path()
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(conn)
  let assert Ok(_) = db.seed(conn, priv)
  case run(conn, model, path) {
    Ok(summary) -> io.println(summary)
    Error(why) -> io.println_error(why <> ". Run `make pull` first.")
  }
}

/// Where `make pull` leaves the notices: `VINDOR_NOTICES`, or `data/` beside
/// the server.
pub fn notices_path() -> String {
  config.get("VINDOR_NOTICES") |> result.unwrap("../data/notices.jsonl")
}

/// The award notices `scripts/refresh-contracts.py --all` writes next to the
/// notices: `awards.jsonl` in the same folder.
pub fn awards_path(notices: String) -> String {
  case list.reverse(string.split(notices, "/")) {
    [_, ..folders] ->
      string.join(list.reverse(["awards.jsonl", ..folders]), "/")
    [] -> "awards.jsonl"
  }
}

/// Read `path` into the database and embed what is new. The outcome is
/// also stored for the Monitor and the health check. `Ok` carries the
/// summary; `Error` says why nothing was read, or that the file looked bad
/// enough that no notice was closed.
pub fn run(
  conn: Connection,
  model: model2vec.Model,
  path: String,
) -> Result(String, String) {
  let started = timestamp.system_time()
  case db.read_contracts(path) {
    Error(why) -> {
      remember(conn, clock.now(), False, why)
      db.log_event(
        conn,
        kind: "ingest",
        ok: False,
        ms: 0,
        cached: False,
        tokens: 0,
        summary: "Ingest failed: " <> why,
        detail: json.object([]),
      )
      Error(why)
    }
    Ok(notices) -> {
      let now = clock.now()
      let report = apply_on(conn, notices, now, clock.today())
      // The finder's facts and word index follow the same file.
      let _ = finder_store.sync(conn, Some(path))
      // Who won what, when the file beside the notices is there.
      let awarded = case awards.read(awards_path(path)) {
        Ok(found) -> Some(#(list.length(found), awards.apply(conn, found, now)))
        Error(_) -> None
      }
      let embedded = db.embed_missing(conn, model)
      let ms =
        timestamp.difference(started, timestamp.system_time())
        |> duration.to_milliseconds
      let summary =
        describe(report)
        <> ", "
        <> int.to_string(embedded)
        <> " embedded"
        <> case awarded {
          Some(#(read, new)) ->
            ", "
            <> int.to_string(read)
            <> " award notices read: "
            <> int.to_string(new)
            <> " new"
          None -> ""
        }
      remember(conn, now, !report.guarded, summary)
      db.log_event(
        conn,
        kind: "ingest",
        ok: !report.guarded,
        ms:,
        cached: False,
        tokens: 0,
        summary:,
        detail: json.object([
          #("read", json.int(report.read)),
          #("added", json.int(report.added)),
          #("changed", json.int(report.changed)),
          #("expired", json.int(report.expired)),
          #("withdrawn", json.int(report.withdrawn)),
          #("guarded", json.bool(report.guarded)),
          #("embedded", json.int(embedded)),
          #(
            "awards_read",
            json.int(option.map(awarded, fn(a) { a.0 }) |> option.unwrap(0)),
          ),
          #(
            "awards_new",
            json.int(option.map(awarded, fn(a) { a.1 }) |> option.unwrap(0)),
          ),
        ]),
      )
      let said = summary <> " in " <> int.to_string(ms) <> " ms"
      case report.guarded {
        True -> Error(said)
        False -> Ok(said)
      }
    }
  }
}

/// What the Monitor and the health check read.
fn remember(conn: Connection, at: String, ok: Bool, summary: String) -> Nil {
  db.set_setting(conn, "ingest_last_run", at)
  db.set_setting(conn, "ingest_last_ok", case ok {
    True -> "1"
    False -> "0"
  })
  db.set_setting(conn, "ingest_last_summary", summary)
}

pub fn describe(report: Report) -> String {
  int.to_string(report.read)
  <> " open notices read: "
  <> int.to_string(report.added)
  <> " new, "
  <> int.to_string(report.changed)
  <> " changed, "
  <> int.to_string(report.expired)
  <> " past their deadline, "
  <> case report.guarded {
    True -> "too many missing at once so none closed"
    False -> int.to_string(report.withdrawn) <> " withdrawn"
  }
}

/// What the text of a notice looked like, so a change is noticed.
pub fn hash(c: Contract) -> String {
  [db.contract_text(c), c.deadline, c.set_aside, c.state, c.kind]
  |> string.join("\u{1f}")
  |> bit_array.from_string
  |> crypto.hash(crypto.Sha256, _)
  |> bit_array.base16_encode
}

/// `apply_on`, taking today's date from the first ten characters of `now`.
pub fn apply(conn: Connection, notices: List(Contract), now: String) -> Report {
  apply_on(conn, notices, now, string.slice(now, 0, 10))
}

/// Bring the table in line with `notices`. `now` (RFC 3339, UTC) becomes
/// `first_seen` on new rows; `today` (YYYY-MM-DD) decides which deadlines
/// have passed.
pub fn apply_on(
  conn: Connection,
  notices: List(Contract),
  now: String,
  today: String,
) -> Report {
  let known = db.known_contracts(conn) |> dict.from_list
  let listed = notices |> list.map(fn(c) { c.id }) |> set.from_list
  use <- db.transaction(conn)

  let #(added, changed) =
    list.fold(notices, #(0, 0), fn(counts, c) {
      let hash = hash(c)
      case dict.get(known, c.id) {
        Error(Nil) -> {
          db.put_contract(conn, c, hash, now)
          #(counts.0 + 1, counts.1)
        }
        // Seed rows have no hash yet: record it, but that is not a change.
        Ok(#("", _, _)) -> {
          db.put_contract(conn, c, hash, "")
          counts
        }
        Ok(#(before, _, _)) if before != hash -> {
          db.put_contract(conn, c, hash, "")
          #(counts.0, counts.1 + 1)
        }
        Ok(#(_, False, _)) -> {
          db.set_active(conn, c.id, True)
          counts
        }
        Ok(_) -> counts
      }
    })

  let open =
    dict.to_list(known)
    |> list.filter(fn(row) { row.1.1 })
  let past = fn(deadline: String) {
    string.compare(deadline, today) == order.Lt
  }
  let unlisted = list.filter(open, fn(row) { !set.contains(listed, row.0) })
  let #(expired, missing) = list.partition(unlisted, fn(row) { past(row.1.2) })
  // Seed rows no file has listed (no hash yet) are the sample the app
  // starts with, not yesterday's download: they close without counting
  // towards the guard. On an empty volume the first ingest is all this.
  let #(sample, missing) = list.partition(missing, fn(row) { row.1.0 == "" })
  let ingested = list.count(open, fn(row) { row.1.0 != "" })
  list.each(expired, fn(row) { db.set_active(conn, row.0, False) })
  list.each(sample, fn(row) { db.set_active(conn, row.0, False) })
  // More than a fifth gone at once is a bad file, not real withdrawals.
  let guarded = list.length(missing) * 5 > ingested
  case guarded {
    True -> Nil
    False -> list.each(missing, fn(row) { db.set_active(conn, row.0, False) })
  }
  Report(
    read: list.length(notices),
    added:,
    changed:,
    expired: list.length(expired),
    withdrawn: list.length(sample)
      + case guarded {
      True -> 0
      False -> list.length(missing)
    },
    guarded:,
  )
}
