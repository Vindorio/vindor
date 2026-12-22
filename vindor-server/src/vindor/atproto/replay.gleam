//// `make replay`: throw away everything built from the atproto event log
//// (`records` and the teaming board) and build it again from the log.
//// Safe to run at any time, as often as you like: the log is not touched.

import gleam/int
import gleam/io
import gleam/list
import gleam/result
import vindor/atproto/board
import vindor/atproto/log
import vindor/config
import vindor/db

pub fn main() -> Nil {
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let assert Ok(conn) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(conn)
  case log.replay(conn) {
    Ok(events) -> {
      io.println("replayed " <> int.to_string(events) <> " events")
      list.each(board.counts(conn), fn(row) {
        io.println("  " <> row.0 <> ": " <> int.to_string(row.1))
      })
    }
    Error(e) -> io.println_error("replay failed: " <> e.message)
  }
}
