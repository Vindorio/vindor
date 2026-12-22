//// Something fetched from the server: not asked for yet, on its way, here,
//// or failed with a sentence a person can read.

import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/string
import rsvp

pub type Remote(a) {
  NotAsked
  Loading
  Loaded(a)
  Failed(String)
}

pub fn describe(e: rsvp.Error(String)) -> String {
  case e {
    rsvp.HttpError(resp) ->
      // Our own errors are {"error": "a sentence"}: show the sentence.
      case json.parse(resp.body, decode.at(["error"], decode.string)) {
        Ok(sentence) -> sentence
        Error(_) ->
          "The server answered "
          <> int.to_string(resp.status)
          <> ": "
          <> string.slice(resp.body, 0, 200)
      }
    rsvp.NetworkError -> "Can't reach the server. Is `make run` running?"
    rsvp.JsonError(_) -> "The server's answer didn't decode."
    rsvp.BadUrl(url) -> "Bad URL: " <> url
    rsvp.BadBody -> "The server's answer had no body."
    rsvp.UnhandledResponse(resp) ->
      "Unexpected response " <> int.to_string(resp.status)
  }
}
