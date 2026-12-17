//// Log lines for the atproto modules, in the old repo's shape
//// (`area`, message, key=value fields), written through wisp's logger like
//// the rest of the server. Keeps the ported code close to what it was.

import gleam/int
import gleam/list
import gleam/string
import gleam/time/timestamp
import wisp

pub type Field =
  #(String, String)

pub fn int(name: String, value: Int) -> Field {
  #(name, int.to_string(value))
}

pub fn debug(area: String, message: String, fields: List(Field)) -> Nil {
  wisp.log_debug(line(area, message, fields))
}

pub fn info(area: String, message: String, fields: List(Field)) -> Nil {
  wisp.log_info(line(area, message, fields))
}

pub fn warning(area: String, message: String, fields: List(Field)) -> Nil {
  wisp.log_warning(line(area, message, fields))
}

pub fn error(area: String, message: String, fields: List(Field)) -> Nil {
  wisp.log_error(line(area, message, fields))
}

/// `area: message key=value key="two words"`.
pub fn line(area: String, message: String, fields: List(Field)) -> String {
  let pairs =
    list.map(fields, fn(field) {
      let #(key, value) = field
      key <> "=" <> quote(value)
    })
  string.join([area <> ": " <> message, ..pairs], " ")
}

fn quote(value: String) -> String {
  case string.contains(value, " ") || value == "" {
    True -> "\"" <> string.replace(value, "\"", "'") <> "\""
    False -> value
  }
}

@external(erlang, "vindor_atproto_ffi", "monotonic_ms")
pub fn monotonic_ms() -> Int

/// Now, in microseconds since 1970: the unit of Jetstream's `time_us`.
pub fn now_us() -> Int {
  let #(seconds, nanoseconds) =
    timestamp.to_unix_seconds_and_nanoseconds(timestamp.system_time())
  seconds * 1_000_000 + nanoseconds / 1000
}
