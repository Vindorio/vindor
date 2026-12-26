//// A small client for Jev, TypeSafe's System One model
//// (https://docs.typesafe.ai). Jev doesn't write prose: you send a `state`
//// and typed questions, and it returns calibrated numbers. A `score` is a
//// position on ordered levels, a `choice` picks one option and reports the
//// distribution, a `noul` is the probability that a statement holds.
////
//// Answers are cached in SQLite by the SHA-256 of the request body, so asking
//// the same thing twice costs nothing.

import gleam/bit_array
import gleam/crypto
import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/float
import gleam/http
import gleam/http/request
import gleam/httpc
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import sqlight.{type Connection}
import vindor/config
import vindor/db

pub const endpoint = "https://api.typesafe.ai/v1/systemone"

pub const model = "jev-latest"

/// Where questions are sent: `VINDOR_JEV_ENDPOINT` when set, for a server that
/// speaks the same API (a local uzu model, say), otherwise TypeSafe.
pub fn endpoint_url() -> String {
  case config.get("VINDOR_JEV_ENDPOINT") |> result.map(string.trim) {
    Ok(url) if url != "" -> url
    _ -> endpoint
  }
}

/// The key from `TYPESAFE_API_KEY`, read each time so a restart is not
/// needed to notice it. `None` when unset or blank.
pub fn env_key() -> Option(String) {
  config.get("TYPESAFE_API_KEY")
  |> result.map(string.trim)
  |> result.try(fn(key) {
    case key {
      "" -> Error(Nil)
      _ -> Ok(key)
    }
  })
  |> option.from_result
}

/// The key, while today's limit has room (`config.jev_daily`). `None` once the
/// limit is reached, so the rules decide until the next day (UTC). A run that
/// has started finishes, so a day can end a few questions over.
pub fn key_within(
  key: Option(String),
  most: Option(Int),
  db_path: String,
) -> Option(String) {
  case key, most {
    Some(_), Some(most) -> {
      let asked = {
        use conn <- result.try(db.open(db_path))
        let asked = db.jev_questions_today(conn)
        let _ = sqlight.close(conn)
        asked
      }
      case asked {
        Ok(asked) if asked < most -> key
        _ -> None
      }
    }
    _, _ -> key
  }
}

pub type Question {
  /// Levels low to high; each describes a situation, not a degree.
  Score(instructions: String, levels: List(String))
  /// Option id → what that option means.
  Choice(instructions: String, options: List(#(String, String)))
  /// A statement that is true or false about the state.
  Noul(instructions: String)
}

pub type Answer {
  ScoreAnswer(
    score: Float,
    top: Int,
    confidence: Float,
    probabilities: Dict(String, Float),
  )
  ChoiceAnswer(
    choice: String,
    confidence: Float,
    probabilities: Dict(String, Float),
  )
  NoulAnswer(probability: Float)
}

pub type Reply {
  Reply(model: String, answers: Dict(String, Answer), input_tokens: Int)
}

pub type JevError {
  NoKey
  Http(status: Int, body: String)
  Unreachable(String)
  BadReply(String)
}

pub fn describe_error(error: JevError) -> String {
  case error {
    NoKey -> "TYPESAFE_API_KEY is not set"
    Http(status, body) ->
      "typesafe.ai answered " <> int.to_string(status) <> ": " <> body
    Unreachable(why) -> "could not reach typesafe.ai: " <> why
    BadReply(why) -> "unexpected reply from typesafe.ai: " <> why
  }
}

pub fn request_body(
  state: Json,
  questions: List(#(String, Question)),
) -> String {
  json.object([
    #("model", json.string(model)),
    #("state", state),
    #(
      "questions",
      json.object(list.map(questions, fn(q) { #(q.0, question_json(q.1)) })),
    ),
  ])
  |> json.to_string
}

fn question_json(q: Question) -> Json {
  case q {
    Score(instructions, levels) ->
      json.object([
        #("type", json.string("score")),
        #("instructions", json.string(instructions)),
        #("criteria", json.array(levels, json.string)),
      ])
    Choice(instructions, options) ->
      json.object([
        #("type", json.string("choice")),
        #("instructions", json.string(instructions)),
        #(
          "criteria",
          json.object(list.map(options, fn(o) { #(o.0, json.string(o.1)) })),
        ),
      ])
    Noul(instructions) ->
      json.object([
        #("type", json.string("noul")),
        #("instructions", json.string(instructions)),
      ])
  }
}

/// Ask Jev, or read the answer from the cache if this exact request was
/// asked before. Either way one `jev` event is logged under `label`, which
/// says what the question was about.
pub fn ask(
  conn: Connection,
  key: String,
  label: String,
  state: Json,
  questions: List(#(String, Question)),
) -> Result(Reply, JevError) {
  let body = request_body(state, questions)
  let cache_key = cache_key(body)
  let started = timestamp.system_time()
  let #(cached, result) = case
    db.cached(conn, cache_key)
    |> result.try(fn(t) { parse_reply(t) |> result.replace_error(Nil) })
  {
    Ok(reply) -> #(True, Ok(reply))
    Error(Nil) -> #(False, {
      // Counted before the answer: a call that fails may still be billed.
      db.count_jev_question(conn)
      use text <- result.try(post(key, body, 4, 1000))
      use reply <- result.try(parse_reply(text))
      db.cache(conn, cache_key, text)
      Ok(reply)
    })
  }
  log(conn, label, cached, since_ms(started), result)
  result
}

/// The cache key of a request body. Another endpoint is another model: its
/// answers get their own cache.
fn cache_key(body: String) -> String {
  let asked = case endpoint_url() {
    url if url == endpoint -> body
    url -> url <> "\n" <> body
  }
  crypto.hash(crypto.Sha256, bit_array.from_string(asked))
  |> bit_array.base16_encode
}

/// The input tokens Jev billed for this exact request when it was first
/// asked, if it is in the cache. Asking it again is free.
pub fn cached_tokens(
  conn: Connection,
  state: Json,
  questions: List(#(String, Question)),
) -> Result(Int, Nil) {
  db.cached(conn, cache_key(request_body(state, questions)))
  |> result.try(fn(t) { parse_reply(t) |> result.replace_error(Nil) })
  |> result.map(fn(reply) { reply.input_tokens })
}

/// Whether this exact request was answered before. A dry run uses this to
/// say what a run would cost.
pub fn answered_before(
  conn: Connection,
  state: Json,
  questions: List(#(String, Question)),
) -> Bool {
  cached_tokens(conn, state, questions) |> result.is_ok
}

/// Roughly how many input tokens a request is billed: a third of its length
/// in bytes, plus what a request seems to carry on top (see `ping`). Checked
/// on 2026-12-07 against 24 billed requests: 3% over. An estimate for a dry
/// run; the reply says the real number.
pub fn estimate_tokens(
  state: Json,
  questions: List(#(String, Question)),
) -> Int {
  request_overhead
  + bit_array.byte_size(bit_array.from_string(request_body(state, questions)))
  / 3
}

pub const request_overhead = 240

/// One tiny question that skips the cache: proves the key works and shows
/// how long a round trip takes. Billed 277 input tokens on 2026-12-07: the
/// text is about 40, and a request seems to carry the rest.
pub fn ping(conn: Connection, key: String) -> Result(Reply, JevError) {
  let body =
    request_body(json.string("The sky is blue."), [
      #("ping", Noul("The text mentions a colour.")),
    ])
  let started = timestamp.system_time()
  db.count_jev_question(conn)
  let result = post(key, body, 1, 0) |> result.try(parse_reply)
  log(conn, "Ping", False, since_ms(started), result)
  result
}

/// Record a call that never reached Jev (no key).
pub fn log_failure(conn: Connection, label: String, error: JevError) -> Nil {
  log(conn, label, False, 0, Error(error))
}

fn log(
  conn: Connection,
  label: String,
  cached: Bool,
  ms: Int,
  result: Result(Reply, JevError),
) -> Nil {
  case result {
    Ok(reply) ->
      db.log_event(
        conn,
        kind: "jev",
        ok: True,
        ms:,
        cached:,
        tokens: reply.input_tokens,
        summary: label <> " → " <> brief(reply),
        detail: json.object([
          #("label", json.string(label)),
          #("model", json.string(reply.model)),
        ]),
      )
    Error(e) ->
      db.log_event(
        conn,
        kind: "jev",
        ok: False,
        ms:,
        cached: False,
        tokens: 0,
        summary: label <> ": " <> describe_error(e),
        detail: json.object([#("label", json.string(label))]),
      )
  }
}

/// A reply on one line: `route team · fit 2.1/3 · eligible 97%`.
pub fn brief(reply: Reply) -> String {
  reply.answers
  |> dict.to_list
  |> list.sort(fn(a, b) { int.compare(brief_order(a.0), brief_order(b.0)) })
  |> list.map(fn(pair) {
    let #(id, answer) = pair
    id
    <> " "
    <> case answer {
      ChoiceAnswer(choice:, ..) -> choice
      ScoreAnswer(score:, top:, ..) ->
        float.to_string(float.to_precision(score, 1))
        <> "/"
        <> int.to_string(top)
      NoulAnswer(probability) ->
        int.to_string(float.round(probability *. 100.0)) <> "%"
    }
  })
  |> string.join(" · ")
}

/// The decision first, then what it rests on.
fn brief_order(id: String) -> Int {
  case id {
    "route" -> 0
    "partner" -> 1
    "fit" -> 2
    "eligible" -> 3
    "capacity" -> 4
    _ -> 5
  }
}

fn since_ms(started: timestamp.Timestamp) -> Int {
  timestamp.difference(started, timestamp.system_time())
  |> duration.to_milliseconds
}

fn post(
  key: String,
  body: String,
  attempts: Int,
  delay: Int,
) -> Result(String, JevError) {
  use base <- result.try(
    request.to(endpoint_url())
    |> result.replace_error(Unreachable(
      "VINDOR_JEV_ENDPOINT is not a URL: " <> endpoint_url(),
    )),
  )
  let req =
    base
    |> request.set_method(http.Post)
    |> request.set_header("authorization", "Bearer " <> key)
    |> request.set_header("content-type", "application/json")
    |> request.set_body(body)
  case httpc.configure() |> httpc.timeout(60_000) |> httpc.dispatch(req) {
    Ok(resp) if resp.status == 200 -> Ok(resp.body)
    Ok(resp) if { resp.status == 429 || resp.status >= 500 } && attempts > 1 -> {
      process.sleep(delay)
      post(key, body, attempts - 1, delay * 2)
    }
    Ok(resp) -> Error(Http(resp.status, string.slice(resp.body, 0, 400)))
    Error(_) if attempts > 1 -> {
      process.sleep(delay)
      post(key, body, attempts - 1, delay * 2)
    }
    Error(e) -> Error(Unreachable(string.inspect(e)))
  }
}

pub fn parse_reply(text: String) -> Result(Reply, JevError) {
  json.parse(text, reply_decoder())
  |> result.map_error(fn(e) { BadReply(string.inspect(e)) })
}

fn reply_decoder() -> decode.Decoder(Reply) {
  use model <- decode.optional_field("model", model, decode.string)
  use answers <- decode.field("answers", decode.dict(decode.string, answer()))
  use input_tokens <- decode.optional_field(
    "usage",
    0,
    decode.optional_field("input_tokens", 0, decode.int, decode.success),
  )
  decode.success(Reply(model:, answers:, input_tokens:))
}

fn answer() -> decode.Decoder(Answer) {
  use kind <- decode.field("type", decode.string)
  case kind {
    "score" -> {
      use score <- decode.field("score", number())
      use confidence <- decode.optional_field("confidence", 0.0, number())
      use probabilities <- decode.optional_field(
        "probabilities",
        dict.new(),
        decode.dict(decode.string, number()),
      )
      let top = int.max(dict.size(probabilities) - 1, 1)
      decode.success(ScoreAnswer(score:, top:, confidence:, probabilities:))
    }
    "choice" -> {
      use choice <- decode.field("choice", decode.string)
      use confidence <- decode.optional_field("confidence", 0.0, number())
      use probabilities <- decode.optional_field(
        "probabilities",
        dict.new(),
        decode.dict(decode.string, number()),
      )
      decode.success(ChoiceAnswer(choice:, confidence:, probabilities:))
    }
    _ -> {
      use probability <- decode.field("noul", number())
      decode.success(NoulAnswer(probability:))
    }
  }
}

/// JSON numbers come back as `1` as often as `1.0`.
fn number() -> decode.Decoder(Float) {
  decode.one_of(decode.float, [decode.int |> decode.map(int.to_float)])
}

/// A score as 0–1, whatever the number of levels.
pub fn normalized(answer: Answer) -> Float {
  case answer {
    ScoreAnswer(score:, top:, ..) -> score /. int.to_float(top)
    NoulAnswer(probability) -> probability
    ChoiceAnswer(confidence:, ..) -> confidence
  }
}

/// The most likely level of a score (rounded position).
pub fn level(answer: Answer) -> Int {
  case answer {
    ScoreAnswer(score:, ..) -> float.round(score)
    _ -> 0
  }
}
