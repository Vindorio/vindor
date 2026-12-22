//// `make import-log FILE=…`: append a file of older events to the log.
////
//// One JSON object a line. A line is a Jetstream event, or an envelope
//// whose `payload` is one: what the old finder kept on its `at.record.v1`
//// topic. Lines that are neither are counted and skipped. Importing the
//// same file twice adds nothing the second time.
////
//// The history is the point: who posted what, and when. To learn only what
//// members have now, `make backfill` needs no file.

import gleam/dynamic/decode
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/result
import gleam/string
import simplifile
import sqlight.{type Connection}
import vindor/atproto/board
import vindor/atproto/log
import vindor/config
import vindor/db
import vindor_core/atproto/jetstream

pub type Summary {
  Summary(added: Int, already: Int, skipped: Int)
}

pub fn lines(conn: Connection, text: String) -> Summary {
  string.split(text, "\n")
  |> list.map(string.trim)
  |> list.filter(fn(line) { line != "" })
  |> list.fold(Summary(0, 0, 0), fn(summary, line) {
    case event_in(line) {
      Error(Nil) -> Summary(..summary, skipped: summary.skipped + 1)
      Ok(raw) ->
        case jetstream.parse(raw) {
          Error(_) -> Summary(..summary, skipped: summary.skipped + 1)
          Ok(event) ->
            case log.append_from(conn, event, raw, "import") {
              Ok(True) -> Summary(..summary, added: summary.added + 1)
              Ok(False) -> Summary(..summary, already: summary.already + 1)
              Error(_) -> Summary(..summary, skipped: summary.skipped + 1)
            }
        }
    }
  })
}

/// The event a line holds: the line itself, or its `payload`.
fn event_in(line: String) -> Result(String, Nil) {
  case json.parse(line, decode.at(["payload"], decode.dynamic)) {
    Ok(payload) -> Ok(log.encode_json(payload))
    Error(_) ->
      json.parse(line, decode.at(["did"], decode.string))
      |> result.replace(line)
      |> result.replace_error(Nil)
  }
}

pub fn main() -> Nil {
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  case config.get("VINDOR_IMPORT_FILE") {
    Error(Nil) -> io.println_error("Name the file: make import-log FILE=…")
    Ok(path) ->
      case simplifile.read(path) {
        Error(_) -> io.println_error("Can't read " <> path)
        Ok(text) -> {
          let assert Ok(conn) = db.open(db_path)
          let assert Ok(Nil) = db.migrate(conn)
          let summary = lines(conn, text)
          io.println(
            int.to_string(summary.added)
            <> " events added, "
            <> int.to_string(summary.already)
            <> " already there, "
            <> int.to_string(summary.skipped)
            <> " lines skipped",
          )
          list.each(board.counts(conn), fn(row) {
            io.println("  " <> row.0 <> ": " <> int.to_string(row.1))
          })
        }
      }
  }
}
