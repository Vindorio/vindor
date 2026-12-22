//// How the disclosure widgets pass values through HTML attributes. Lists go
//// as JSON arrays so values may hold commas or spaces; booleans as
//// "true"/"false". Attributes (rather than properties) keep everything
//// visible in server-rendered markup.

import gleam/dynamic/decode
import gleam/json
import gleam/list

/// `["a","b"]`.
pub fn encode_list(values: List(String)) -> String {
  json.array(values, json.string) |> json.to_string
}

/// Parse an attribute written by `encode_list`. An empty attribute (the
/// attribute was removed) is an error, so callers can tell "no value" from
/// "empty list".
pub fn decode_list(value: String) -> Result(List(String), Nil) {
  case value {
    "" -> Error(Nil)
    _ ->
      json.parse(value, decode.list(decode.string))
      |> result_nil
  }
}

pub fn encode_bool(value: Bool) -> String {
  case value {
    True -> "true"
    False -> "false"
  }
}

/// "true" is `Ok(True)`, "false" is `Ok(False)`, anything else (including a
/// removed attribute) is an error.
pub fn decode_bool(value: String) -> Result(Bool, Nil) {
  case value {
    "true" -> Ok(True)
    "false" -> Ok(False)
    _ -> Error(Nil)
  }
}

/// Add `value` to the list, or take it out if it is already there.
pub fn toggle_in(values: List(String), value: String) -> List(String) {
  case list.contains(values, value) {
    True -> list.filter(values, fn(v) { v != value })
    False -> list.append(values, [value])
  }
}

fn result_nil(result: Result(a, e)) -> Result(a, Nil) {
  case result {
    Ok(value) -> Ok(value)
    Error(_) -> Error(Nil)
  }
}
