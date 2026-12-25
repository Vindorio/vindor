//// The stable interface to a model running on this computer (E1), behind an
//// unauthenticated OpenAI-style chat completions endpoint. Ollama serves
//// both models this way, no key needed:
////
//// - `VINDOR_LOCAL_ENDPOINT`: the chat completions URL, for example
////   `http://127.0.0.1:11434/v1/chat/completions` (Ollama's default port).
//// - `VINDOR_LOCAL_MODELS`: the model names to ask, comma-separated, exactly
////   as Ollama tags them (`gemma4:e2b`, `qwen3.5:4b` here — `make
////   model-server-pull` fetches both; `make model-server-health` checks
////   they answer).
////
//// `vindor/matching/eval` and `vindor/matching/eval/names` use this same
//// request shape for E1, E2 and E3 (docs/prd/model-evals.md) and keep their
//// own copies, pinned by their tests. This module is what new code — a tier
//// engine wrapping tier 2, or anything else that wants one question
//// answered by a model on this computer — should call: one function in,
//// one answer and a score out, plus a health check to run before any of it.
////
//// Every answer is cached by the hash of its request (`vindor/db`), so
//// asking the same question twice costs one call.

import gleam/bit_array
import gleam/crypto
import gleam/dynamic/decode
import gleam/float
import gleam/http
import gleam/http/request
import gleam/httpc
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/config
import vindor/db

/// One question answered: the reply's own text, the probability read out of
/// it when the text is a plain number (`Error(Nil)` when it is not, for a
/// prompt that was never asking for one — a tier engine checks this against
/// its E4 threshold), and the prompt tokens the reply billed.
pub type Answer {
  Answer(text: String, score: Result(Float, Nil), tokens: Int)
}

/// An OpenAI-style chat completion body: no history, one system and one
/// user message, temperature pinned to 0 for a repeatable answer.
/// `reasoning_effort: "none"` turns off thinking — without it, Gemma 4 and
/// Qwen 3.5 spend every token on thinking before any answer (seen
/// 2026-12-09, see `vindor/matching/eval/names`).
pub fn chat_body(
  model: String,
  max_tokens: Int,
  system: String,
  user: String,
) -> String {
  json.object([
    #("model", json.string(model)),
    #("temperature", json.float(0.0)),
    #("max_tokens", json.int(max_tokens)),
    #("reasoning_effort", json.string("none")),
    #(
      "messages",
      json.preprocessed_array([
        json.object([
          #("role", json.string("system")),
          #("content", json.string(system)),
        ]),
        json.object([
          #("role", json.string("user")),
          #("content", json.string(user)),
        ]),
      ]),
    ),
  ])
  |> json.to_string
}

/// The probability in a chat reply: the first number in the text, read as a
/// percentage. `Error` when there is none or it is over 100.
pub fn parse_percent(text: String) -> Result(Float, Nil) {
  let digits =
    string.to_graphemes(text)
    |> list.drop_while(fn(g) { !is_digit(g) })
    |> list.take_while(fn(g) { is_digit(g) || g == "." })
    |> string.concat
  use number <- result.try(
    float.parse(digits)
    |> result.lazy_or(fn() { int.parse(digits) |> result.map(int.to_float) }),
  )
  case number >=. 0.0 && number <=. 100.0 {
    True -> Ok(number /. 100.0)
    False -> Error(Nil)
  }
}

fn is_digit(g: String) -> Bool {
  string.contains("0123456789", g)
}

/// The text and prompt tokens of an OpenAI-style chat completion.
pub fn parse_chat(body: String) -> Result(#(String, Int), Nil) {
  json.parse(body, {
    use content <- decode.subfield(
      ["choices"],
      decode.at([0], decode.at(["message", "content"], decode.string)),
    )
    use tokens <- decode.then(decode.optionally_at(
      ["usage", "prompt_tokens"],
      0,
      decode.int,
    ))
    decode.success(#(content, tokens))
  })
  |> result.replace_error(Nil)
}

/// The cache key of one request: the hash of the URL and the body, the
/// same key `vindor/matching/eval/names` uses, so the two share answers.
pub fn cache_key(url: String, body: String) -> String {
  crypto.hash(crypto.Sha256, bit_array.from_string(url <> "\n" <> body))
  |> bit_array.base16_encode
}

/// Whether this request's answer is already cached, so asking it costs no
/// call (and its latency says nothing about the model).
pub fn is_cached(app: Connection, url: String, body: String) -> Bool {
  db.cached(app, cache_key(url, body)) |> result.is_ok
}

/// Send one chat request to a model on this computer, or read its answer
/// from the cache: the reply's text and prompt tokens.
pub fn chat(
  app: Connection,
  url: String,
  body: String,
) -> Result(#(String, Int), String) {
  let key = cache_key(url, body)
  use text <- result.try(case db.cached(app, key) {
    Ok(text) -> Ok(text)
    Error(Nil) -> {
      use text <- result.try(post(url, body))
      db.cache(app, key, text)
      Ok(text)
    }
  })
  parse_chat(text) |> result.replace_error("unexpected reply")
}

/// One question, one answer: builds the chat body, sends or reads it from
/// the cache, and reads a score out of the text when there is one.
pub fn ask(
  app: Connection,
  url: String,
  model: String,
  max_tokens: Int,
  system: String,
  user: String,
) -> Result(Answer, String) {
  use #(text, tokens) <- result.try(chat(
    app,
    url,
    chat_body(model, max_tokens, system, user),
  ))
  Ok(Answer(text:, score: parse_percent(text), tokens:))
}

fn post(url: String, body: String) -> Result(String, String) {
  use req <- result.try(
    request.to(url) |> result.replace_error("not a URL: " <> url),
  )
  let req =
    req
    |> request.set_method(http.Post)
    |> request.set_header("content-type", "application/json")
    |> request.set_body(body)
  case httpc.configure() |> httpc.timeout(120_000) |> httpc.dispatch(req) {
    Ok(resp) if resp.status == 200 -> Ok(resp.body)
    Ok(resp) ->
      Error(
        int.to_string(resp.status) <> ": " <> string.slice(resp.body, 0, 200),
      )
    Error(e) -> Error("could not reach " <> url <> ": " <> string.inspect(e))
  }
}

/// `VINDOR_LOCAL_ENDPOINT`'s `/chat/completions` URL, turned into the
/// OpenAI-style `/models` URL on the same server (no `/chat/completions`
/// suffix left to replace means the two share a server oddly set up; this
/// appends `/models` to it rather than guess further).
pub fn models_url(chat_url: String) -> String {
  case string.ends_with(chat_url, "/chat/completions") {
    True ->
      string.slice(
        chat_url,
        0,
        string.length(chat_url) - string.length("/chat/completions"),
      )
      <> "/models"
    False -> chat_url <> "/models"
  }
}

/// The models a server behind `url` (a chat completions URL) says it has
/// loaded, by id.
pub fn models(url: String) -> Result(List(String), String) {
  use req <- result.try(
    request.to(models_url(url))
    |> result.replace_error("not a URL: " <> url),
  )
  use resp <- result.try(
    httpc.configure()
    |> httpc.timeout(10_000)
    |> httpc.dispatch(req)
    |> result.map_error(fn(e) {
      "could not reach " <> url <> ": " <> string.inspect(e)
    }),
  )
  case resp.status {
    200 ->
      json.parse(resp.body, {
        use ids <- decode.field(
          "data",
          decode.list({
            use id <- decode.field("id", decode.string)
            decode.success(id)
          }),
        )
        decode.success(ids)
      })
      |> result.replace_error(
        "unexpected reply: " <> string.slice(resp.body, 0, 200),
      )
    status ->
      Error(int.to_string(status) <> ": " <> string.slice(resp.body, 0, 200))
  }
}

/// `Ok(Nil)` when `url`'s server answers and every name in `want` is one of
/// its loaded models; `Error` says what is missing or unreachable. Run this
/// before anything asks the server a question — `make model-server-health`
/// does, reading `VINDOR_LOCAL_ENDPOINT` and `VINDOR_LOCAL_MODELS`.
pub fn health(url: String, want: List(String)) -> Result(Nil, String) {
  use have <- result.try(models(url))
  case list.filter(want, fn(name) { !list.contains(have, name) }) {
    [] -> Ok(Nil)
    missing ->
      Error(
        "not loaded: "
        <> string.join(missing, ", ")
        <> " (have: "
        <> string.join(have, ", ")
        <> ")",
      )
  }
}

fn env(name: String) -> Option(String) {
  case config.get(name) |> result.map(string.trim) {
    Ok(value) if value != "" -> Some(value)
    _ -> None
  }
}

const smoke_system = "Reply with only the number 7."

const smoke_user = "What is the answer?"

/// `make model-server-health`: checks `VINDOR_LOCAL_ENDPOINT` is up and both
/// names in `VINDOR_LOCAL_MODELS` are loaded, then asks each one the smoke
/// prompt above and prints what it said back. Exits non-zero (via a crashing
/// `let assert`) on any failure, for a script to catch.
pub fn main() -> Nil {
  let url = case env("VINDOR_LOCAL_ENDPOINT") {
    Some(url) -> url
    None -> {
      io.println(
        "VINDOR_LOCAL_ENDPOINT not set (try http://127.0.0.1:11434/v1/chat/completions)",
      )
      panic as "VINDOR_LOCAL_ENDPOINT not set"
    }
  }
  let names = case env("VINDOR_LOCAL_MODELS") {
    Some(names) ->
      string.split(names, ",")
      |> list.map(string.trim)
      |> list.filter(fn(name) { name != "" })
    None -> {
      io.println("VINDOR_LOCAL_MODELS not set (try gemma4:e2b,qwen3.5:4b)")
      panic as "VINDOR_LOCAL_MODELS not set"
    }
  }
  io.println("checking " <> url <> " for " <> string.join(names, ", ") <> " …")
  let assert Ok(Nil) = case health(url, names) {
    Ok(Nil) -> Ok(Nil)
    Error(reason) -> {
      io.println("not healthy: " <> reason)
      Error(reason)
    }
  }
  io.println("healthy")

  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let assert Ok(app) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(app)
  list.each(names, fn(model) {
    case ask(app, url, model, 16, smoke_system, smoke_user) {
      Ok(answer) ->
        io.println(
          model
          <> ": \""
          <> answer.text
          <> "\" ("
          <> int.to_string(answer.tokens)
          <> " prompt tokens)",
        )
      Error(reason) -> {
        io.println(model <> ": failed: " <> reason)
        panic as { model <> " did not answer" }
      }
    }
  })
  Nil
}
