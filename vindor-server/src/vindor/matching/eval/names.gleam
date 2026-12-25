//// The name-match eval: `make eval-names` (E1 and E4 in
//// docs/prd/model-evals.md).
////
//// `priv/eval/names.jsonl` holds pairs of company names and whether they are
//// the same registered entity (built by scripts/build-names-eval.py). Every
//// contender reads each pair and gives the probability that they are the
//// same. This runs the contenders it can reach, saves their readings under
//// `priv/eval/results/`, and writes `docs/eval-report.md` from every saved
//// reading:
////
//// - per contender: accuracy, Brier score, a reliability table, how many
////   pairs it left unsettled, tokens, dollars and time;
//// - the escalation sweep: for each confidence threshold, how many pairs the
////   first tier would hand on and how accurate the result is.
////
//// Contenders: two baselines that need nothing, Jev when `TYPESAFE_API_KEY`
//// is set, a model on this computer when `VINDOR_LOCAL_ENDPOINT` (an
//// OpenAI-style chat completions URL) and `VINDOR_LOCAL_MODELS` (names,
//// comma-separated) are set, and a hosted model (tier 3, Claude Haiku 5.5)
//// when `ANTHROPIC_API_KEY` is set. The hosted model prints what new
//// questions would cost before asking any; `VINDOR_EVAL_SPEND=1` allows a
//// run over the $0.05 ceiling. Model answers are cached by request, so a
//// rerun costs nothing.

import gleam/bit_array
import gleam/crypto
import gleam/dict.{type Dict}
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
import gleam/order
import gleam/result
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import simplifile
import sqlight.{type Connection}
import vindor/config
import vindor/db
import vindor/embed/vectors
import vindor/matching/jev
import wisp

// --- the data -----------------------------------------------------------------

pub type Pair {
  Pair(
    a: String,
    b: String,
    expect: Bool,
    kind: String,
    sample: Bool,
    checked: Bool,
  )
}

/// One contender's answer for one pair: `p` is the probability that the two
/// names are the same entity.
pub type Reading {
  Reading(a: String, b: String, p: Float, tokens: Int, ms: Int)
}

pub type Contender {
  Contender(
    name: String,
    /// Dollars per million input tokens; 0 for anything that runs here.
    price: Float,
    ask: fn(Pair) -> Result(#(Float, Int), String),
  )
}

/// A bar a contender has to clear to take a tier (docs/prd/model-evals.md).
pub const accuracy_bar = 0.95

/// How far stated confidence may sit from what was observed, per bin.
pub const calibration_bar = 0.1

/// A bin needs this many pairs before it counts against calibration.
pub const bin_floor = 5

/// The most a threshold may hand on to the next tier.
pub const escalation_bar = 0.2

/// The most one run may spend on Jev without `VINDOR_EVAL_SPEND=1`.
pub const spend_ceiling = 0.05

pub const jev_price = 0.042

// --- baselines ----------------------------------------------------------------

const suffixes = [
  "INC", "INCORPORATED", "LLC", "LC", "LLP", "LP", "CO", "COMPANY", "CORP",
  "CORPORATION", "LTD", "LIMITED", "THE", "PLLC", "PC",
]

/// The words of a name that tell companies apart: upper case, punctuation
/// gone, `&` read as AND, and legal endings such as INC and LLC dropped.
pub fn words(name: String) -> List(String) {
  string.uppercase(name)
  |> string.to_graphemes
  |> list.map(fn(g) {
    case g {
      "&" -> " AND "
      "." | "'" -> ""
      _ ->
        case string.contains("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789", g) {
          True -> g
          False -> " "
        }
    }
  })
  |> string.concat
  |> string.split(" ")
  |> list.filter(fn(w) { w != "" && !list.contains(suffixes, w) })
}

/// Shared words over all words: 1.0 when the names normalise to the same
/// words, 0.0 when they share none.
pub fn overlap(a: String, b: String) -> Float {
  let x = list.unique(words(a))
  let y = list.unique(words(b))
  let shared = list.count(x, list.contains(y, _))
  let all = list.length(x) + list.length(y) - shared
  case all {
    0 -> 0.0
    _ -> int.to_float(shared) /. int.to_float(all)
  }
}

fn normalise_contender() -> Contender {
  Contender(name: "normalise", price: 0.0, ask: fn(pair) {
    Ok(#(overlap(pair.a, pair.b), 0))
  })
}

fn cosine_contender(model) -> Contender {
  Contender(name: vectors.model_name <> "-cosine", price: 0.0, ask: fn(pair) {
    let a = vectors.encode_or_zero(model, pair.a)
    let b = vectors.encode_or_zero(model, pair.b)
    Ok(#(float.clamp(vectors.cosine(a, b), 0.0, 1.0), 0))
  })
}

// --- Jev ----------------------------------------------------------------------

pub const question = "Both names refer to the same registered company: one legal entity written two ways. A parent, a subsidiary, an affiliate or a different company with a similar name does not count."

fn jev_state(pair: Pair) -> json.Json {
  json.object([
    #("name_a", json.string(pair.a)),
    #("name_b", json.string(pair.b)),
  ])
}

fn jev_questions() -> List(#(String, jev.Question)) {
  [#("same", jev.Noul(question))]
}

fn jev_contender(app: Connection, key: String) -> Contender {
  Contender(name: "jev", price: jev_price, ask: fn(pair) {
    jev.ask(app, key, "Eval name: " <> pair.a, jev_state(pair), jev_questions())
    |> result.map_error(jev.describe_error)
    |> result.try(fn(reply) {
      case dict.get(reply.answers, "same") {
        Ok(jev.NoulAnswer(p)) -> Ok(#(p, reply.input_tokens))
        _ -> Error("no answer")
      }
    })
  })
}

/// What asking Jev about the pairs not yet in the cache would cost, in dollars.
pub fn jev_estimate(app: Connection, pairs: List(Pair)) -> Float {
  let tokens =
    list.filter(pairs, fn(pair) {
      !jev.answered_before(app, jev_state(pair), jev_questions())
    })
    |> list.map(fn(pair) {
      jev.estimate_tokens(jev_state(pair), jev_questions())
    })
    |> int.sum
  int.to_float(tokens) /. 1_000_000.0 *. jev_price
}

// --- a model on this computer ---------------------------------------------------

pub const local_system = "You compare two company names from US federal contracting records. Reply with only a number from 0 to 100: the probability that both names are the same registered company, one legal entity written two ways. A parent, a subsidiary, an affiliate or a different company with a similar name is a different entity."

pub fn local_body(model: String, pair: Pair) -> String {
  json.object([
    #("model", json.string(model)),
    #("temperature", json.float(0.0)),
    #("max_tokens", json.int(16)),
    // Gemma 4 and Qwen 3.5 think by default, and the thinking used up all 16
    // tokens before any answer (2026-12-09). "none" turns thinking off in
    // Ollama's OpenAI-compatible endpoint.
    #("reasoning_effort", json.string("none")),
    #(
      "messages",
      json.preprocessed_array([
        json.object([
          #("role", json.string("system")),
          #("content", json.string(local_system)),
        ]),
        json.object([
          #("role", json.string("user")),
          #("content", json.string("A: " <> pair.a <> "\nB: " <> pair.b)),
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

fn local_contender(app: Connection, url: String, model: String) -> Contender {
  Contender(name: model, price: 0.0, ask: fn(pair) {
    use #(content, tokens) <- result.try(local_chat(
      app,
      url,
      local_body(model, pair),
    ))
    parse_percent(content)
    |> result.map(fn(p) { #(p, tokens) })
    |> result.replace_error("no number in: " <> string.slice(content, 0, 60))
  })
}

/// Send one chat request to a model on this computer, or read its answer
/// from the cache: the reply's text and prompt tokens.
pub fn local_chat(
  app: Connection,
  url: String,
  body: String,
) -> Result(#(String, Int), String) {
  let key =
    crypto.hash(crypto.Sha256, bit_array.from_string(url <> "\n" <> body))
    |> bit_array.base16_encode
  use text <- result.try(case db.cached(app, key) {
    Ok(text) -> Ok(text)
    Error(Nil) -> {
      use text <- result.try(post(url, body, []))
      db.cache(app, key, text)
      Ok(text)
    }
  })
  parse_chat(text) |> result.replace_error("unexpected reply")
}

/// A JSON POST. `headers` are added on top of `content-type`, for anything
/// that needs more (an API key, a version pin).
fn post(
  url: String,
  body: String,
  headers: List(#(String, String)),
) -> Result(String, String) {
  use base <- result.try(
    request.to(url) |> result.replace_error("not a URL: " <> url),
  )
  let req =
    list.fold(headers, base, fn(req, header) {
      request.set_header(req, header.0, header.1)
    })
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

// --- a hosted model (tier 3) ----------------------------------------------------

/// Claude Haiku 5.5: $0.10 per million input tokens, $0.50 per million
/// output tokens (docs/prd/model-evals.md). Every reply is capped at 16
/// tokens with thinking off, so output cost is a few thousandths of a cent
/// across the whole eval; only input tokens are tracked and priced here,
/// matching `Contender.price`'s "per million input tokens".
pub const hosted_model = "claude-haiku-5-5"

pub const hosted_price = 0.1

const hosted_url = "https://api.anthropic.com/v1/messages"

const hosted_version = "2026-10-21"

pub fn hosted_body(pair: Pair) -> String {
  json.object([
    #("model", json.string(hosted_model)),
    #("max_tokens", json.int(16)),
    // Thinking is on by default on Haiku 5.5 and billed as output tokens
    // even when not shown; this is a short, deterministic classification
    // with nothing worth thinking about, so it is turned off.
    #("thinking", json.object([#("type", json.string("disabled"))])),
    #("system", json.string(local_system)),
    #(
      "messages",
      json.preprocessed_array([
        json.object([
          #("role", json.string("user")),
          #("content", json.string("A: " <> pair.a <> "\nB: " <> pair.b)),
        ]),
      ]),
    ),
  ])
  |> json.to_string
}

/// The text and input tokens of an Anthropic Messages API reply. `Error` on
/// a refusal (no text worth reading) or an unexpected shape.
pub fn parse_message(body: String) -> Result(#(String, Int), Nil) {
  use #(stop_reason, text, tokens) <- result.try(
    json.parse(body, {
      use stop_reason <- decode.field("stop_reason", decode.string)
      use text <- decode.subfield(
        ["content"],
        decode.at([0], decode.at(["text"], decode.string)),
      )
      use tokens <- decode.then(decode.optionally_at(
        ["usage", "input_tokens"],
        0,
        decode.int,
      ))
      decode.success(#(stop_reason, text, tokens))
    })
    |> result.replace_error(Nil),
  )
  case stop_reason {
    "refusal" -> Error(Nil)
    _ -> Ok(#(text, tokens))
  }
}

fn hosted_cache_key(body: String) -> String {
  crypto.hash(crypto.Sha256, bit_array.from_string(hosted_url <> "\n" <> body))
  |> bit_array.base16_encode
}

fn hosted_contender(app: Connection, key: String) -> Contender {
  Contender(name: hosted_model, price: hosted_price, ask: fn(pair) {
    let body = hosted_body(pair)
    let cache_key = hosted_cache_key(body)
    use text <- result.try(case db.cached(app, cache_key) {
      Ok(text) -> Ok(text)
      Error(Nil) -> {
        use text <- result.try(
          post(hosted_url, body, [
            #("x-api-key", key),
            #("anthropic-version", hosted_version),
          ]),
        )
        db.cache(app, cache_key, text)
        Ok(text)
      }
    })
    use #(content, tokens) <- result.try(
      parse_message(text) |> result.replace_error("unexpected reply"),
    )
    parse_percent(content)
    |> result.map(fn(p) { #(p, tokens) })
    |> result.replace_error("no number in: " <> string.slice(content, 0, 60))
  })
}

/// What asking the hosted model about the pairs not yet in the cache would
/// cost, in dollars. Counts a token every 4 characters of the request body
/// (close enough at these dollar amounts); the capped, thinking-off reply
/// adds only a few tokens of output, too small to price separately.
pub fn hosted_estimate(app: Connection, pairs: List(Pair)) -> Float {
  let tokens =
    list.map(pairs, hosted_body)
    |> list.filter(fn(body) {
      case db.cached(app, hosted_cache_key(body)) {
        Ok(_) -> False
        Error(Nil) -> True
      }
    })
    |> list.map(fn(body) { string.length(body) / 4 })
    |> int.sum
  int.to_float(tokens) /. 1_000_000.0 *. hosted_price
}

// --- scoring ------------------------------------------------------------------

pub type Bin {
  Bin(from: Float, to: Float, n: Int, mean_p: Float, observed: Float)
}

pub type Scores {
  Scores(
    n: Int,
    right: Int,
    brier: Float,
    unsettled: Int,
    tokens: Int,
    mean_ms: Float,
    bins: List(Bin),
    by_kind: List(#(String, Int, Int)),
  )
}

fn key_of(a: String, b: String) -> String {
  a <> "\u{0}" <> b
}

/// Each reading beside the pair it answers. Readings for pairs no longer in
/// the set are dropped.
pub fn join(
  pairs: List(Pair),
  readings: List(Reading),
) -> List(#(Pair, Reading)) {
  let by_key =
    list.map(pairs, fn(p) { #(key_of(p.a, p.b), p) }) |> dict.from_list
  list.filter_map(readings, fn(r) {
    dict.get(by_key, key_of(r.a, r.b)) |> result.map(fn(p) { #(p, r) })
  })
}

pub fn says_same(p: Float) -> Bool {
  p >=. 0.5
}

fn confidence(p: Float) -> Float {
  float.max(p, 1.0 -. p)
}

fn mean(values: List(Float)) -> Float {
  case values {
    [] -> 0.0
    _ -> float.sum(values) /. int.to_float(list.length(values))
  }
}

pub fn score(judged: List(#(Pair, Reading))) -> Scores {
  let truth = fn(pair: Pair) {
    case pair.expect {
      True -> 1.0
      False -> 0.0
    }
  }
  let is_right = fn(j: #(Pair, Reading)) {
    says_same({ j.1 }.p) == { j.0 }.expect
  }
  let bins =
    list.map([0, 1, 2, 3, 4], fn(i) {
      let from = int.to_float(i) *. 0.2
      let to = from +. 0.2
      let inside =
        list.filter(judged, fn(j) {
          let p = { j.1 }.p
          p >=. from && { p <. to || i == 4 }
        })
      Bin(
        from:,
        to:,
        n: list.length(inside),
        mean_p: mean(list.map(inside, fn(j) { { j.1 }.p })),
        observed: mean(list.map(inside, fn(j) { truth(j.0) })),
      )
    })
  let by_kind =
    list.map(judged, fn(j) { { j.0 }.kind })
    |> list.unique
    |> list.sort(string.compare)
    |> list.map(fn(kind) {
      let of_kind = list.filter(judged, fn(j) { { j.0 }.kind == kind })
      #(kind, list.count(of_kind, is_right), list.length(of_kind))
    })
  Scores(
    n: list.length(judged),
    right: list.count(judged, is_right),
    brier: mean(
      list.map(judged, fn(j) {
        let d = { j.1 }.p -. truth(j.0)
        d *. d
      }),
    ),
    unsettled: list.count(judged, fn(j) { { j.1 }.p >. 0.3 && { j.1 }.p <. 0.7 }),
    tokens: int.sum(list.map(judged, fn(j) { { j.1 }.tokens })),
    mean_ms: mean(list.map(judged, fn(j) { int.to_float({ j.1 }.ms) })),
    bins:,
    by_kind:,
  )
}

pub fn accuracy(scores: Scores) -> Float {
  case scores.n {
    0 -> 0.0
    n -> int.to_float(scores.right) /. int.to_float(n)
  }
}

/// Every bin with enough pairs has its stated probability within
/// `calibration_bar` of what was observed.
pub fn calibrated(scores: Scores) -> Bool {
  list.all(scores.bins, fn(bin) {
    bin.n < bin_floor
    || float.absolute_value(bin.mean_p -. bin.observed) <=. calibration_bar
  })
}

pub fn clears_bar(scores: Scores) -> Bool {
  scores.n > 0 && accuracy(scores) >=. accuracy_bar && calibrated(scores)
}

// --- the escalation sweep -------------------------------------------------------

pub type Step {
  Step(
    threshold: Float,
    n: Int,
    /// Pairs the first tier keeps, and how many of those it gets right.
    kept: Int,
    kept_right: Int,
    /// Of the pairs handed on, how many the second tier gets right.
    /// `None` when there is no second tier to ask.
    handed_right: Option(Int),
  )
}

pub const thresholds = [0.6, 0.65, 0.7, 0.75, 0.8, 0.85, 0.9, 0.95]

/// For each threshold: the first tier keeps a pair when its confidence (how
/// far `p` is from a coin flip) reaches the threshold, and hands on the rest.
pub fn sweep(
  first: List(#(Pair, Reading)),
  second: Option(List(#(Pair, Reading))),
) -> List(Step) {
  let second_by_key =
    option.map(second, fn(judged) {
      list.map(judged, fn(j) { #(key_of({ j.0 }.a, { j.0 }.b), j.1) })
      |> dict.from_list
    })
  list.map(thresholds, fn(threshold) {
    let #(kept, handed) =
      list.partition(first, fn(j) { confidence({ j.1 }.p) >=. threshold })
    Step(
      threshold:,
      n: list.length(first),
      kept: list.length(kept),
      kept_right: list.count(kept, fn(j) {
        says_same({ j.1 }.p) == { j.0 }.expect
      }),
      handed_right: option.map(second_by_key, fn(by_key: Dict(String, Reading)) {
        list.count(handed, fn(j) {
          case dict.get(by_key, key_of({ j.0 }.a, { j.0 }.b)) {
            Ok(r) -> says_same(r.p) == { j.0 }.expect
            Error(Nil) -> False
          }
        })
      }),
    )
  })
}

pub fn escalated(step: Step) -> Float {
  ratio(step.n - step.kept, step.n)
}

/// Accuracy over every pair. Without a second tier this assumes each pair
/// handed on comes back right, so it is the most the threshold could give.
pub fn final_accuracy(step: Step) -> Float {
  let handed_right = option.unwrap(step.handed_right, step.n - step.kept)
  ratio(step.kept_right + handed_right, step.n)
}

/// The lowest threshold that reaches `accuracy_bar` overall while handing on
/// no more than `escalation_bar` of the pairs.
pub fn choose_threshold(steps: List(Step)) -> Result(Step, Nil) {
  list.find(steps, fn(step) {
    final_accuracy(step) >=. accuracy_bar && escalated(step) <=. escalation_bar
  })
}

fn ratio(part: Int, whole: Int) -> Float {
  case whole {
    0 -> 0.0
    _ -> int.to_float(part) /. int.to_float(whole)
  }
}

// --- files --------------------------------------------------------------------

pub fn read_pairs(path: String) -> Result(List(Pair), String) {
  read_lines(path, {
    use a <- decode.field("a", decode.string)
    use b <- decode.field("b", decode.string)
    use expect <- decode.field("expect", decode.bool)
    use kind <- decode.optional_field("kind", "", decode.string)
    use sample <- decode.optional_field("sample", False, decode.bool)
    use checked <- decode.optional_field("checked", False, decode.bool)
    decode.success(Pair(a:, b:, expect:, kind:, sample:, checked:))
  })
}

pub fn read_readings(path: String) -> Result(List(Reading), String) {
  read_lines(path, {
    use a <- decode.field("a", decode.string)
    use b <- decode.field("b", decode.string)
    use p <- decode.field("p", decode.float)
    use tokens <- decode.optional_field("tokens", 0, decode.int)
    use ms <- decode.optional_field("ms", 0, decode.int)
    decode.success(Reading(a:, b:, p:, tokens:, ms:))
  })
}

fn read_lines(
  path: String,
  decoder: decode.Decoder(a),
) -> Result(List(a), String) {
  use text <- result.try(
    simplifile.read(path) |> result.replace_error("cannot read " <> path),
  )
  string.split(text, "\n")
  |> list.filter(fn(line) { string.trim(line) != "" })
  |> list.try_map(fn(line) {
    json.parse(line, decoder)
    |> result.replace_error("bad line in " <> path <> ": " <> line)
  })
}

fn write_readings(path: String, readings: List(Reading)) -> Nil {
  let text =
    list.map(readings, fn(r) {
      json.object([
        #("a", json.string(r.a)),
        #("b", json.string(r.b)),
        #("p", json.float(r.p)),
        #("tokens", json.int(r.tokens)),
        #("ms", json.int(r.ms)),
      ])
      |> json.to_string
    })
    |> string.join("\n")
  let assert Ok(Nil) = simplifile.write(path, text <> "\n")
  Nil
}

// --- the run ------------------------------------------------------------------

pub fn env(name: String) -> Option(String) {
  case config.get(name) |> result.map(string.trim) {
    Ok(value) if value != "" -> Some(value)
    _ -> None
  }
}

fn run(contender: Contender, pairs: List(Pair)) -> List(Reading) {
  io.print(pad(contender.name, 28))
  let outcomes =
    list.map(pairs, fn(pair) {
      let started = timestamp.system_time()
      let asked = contender.ask(pair)
      let ms =
        timestamp.difference(started, timestamp.system_time())
        |> duration.to_milliseconds
      result.map(asked, fn(answer) {
        Reading(a: pair.a, b: pair.b, p: answer.0, tokens: answer.1, ms:)
      })
    })
  let readings = result.values(outcomes)
  let failed = list.length(outcomes) - list.length(readings)
  io.println(
    int.to_string(list.length(readings))
    <> " answered"
    <> case failed, list.find(outcomes, result.is_error) {
      0, _ -> ""
      n, Ok(Error(why)) ->
        ", " <> int.to_string(n) <> " failed (first: " <> why <> ")"
      n, _ -> ", " <> int.to_string(n) <> " failed"
    },
  )
  readings
}

pub fn main() -> Nil {
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(pairs) = read_pairs(priv <> "/eval/names.jsonl")
  let results = priv <> "/eval/results"
  let assert Ok(Nil) = simplifile.create_directory_all(results)
  let assert Ok(model) = vectors.load(priv)
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let assert Ok(app) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(app)

  let jev = case env("TYPESAFE_API_KEY") {
    None -> {
      io.println("jev: off, set TYPESAFE_API_KEY (make key)")
      []
    }
    Some(key) -> {
      let dollars = jev_estimate(app, pairs)
      io.println("jev: new questions would cost about $" <> fixed(dollars, 4))
      case dollars <=. spend_ceiling || env("VINDOR_EVAL_SPEND") == Some("1") {
        True -> [jev_contender(app, key)]
        False -> {
          io.println(
            "jev: over the $"
            <> fixed(spend_ceiling, 2)
            <> " ceiling, not asked. VINDOR_EVAL_SPEND=1 allows it",
          )
          []
        }
      }
    }
  }
  let local = case env("VINDOR_LOCAL_ENDPOINT"), env("VINDOR_LOCAL_MODELS") {
    Some(url), Some(names) ->
      string.split(names, ",")
      |> list.map(string.trim)
      |> list.filter(fn(name) { name != "" })
      |> list.map(local_contender(app, url, _))
    _, _ -> {
      io.println(
        "local models: off, set VINDOR_LOCAL_ENDPOINT and VINDOR_LOCAL_MODELS",
      )
      []
    }
  }
  let hosted = case env("ANTHROPIC_API_KEY") {
    None -> {
      io.println("hosted: off, set ANTHROPIC_API_KEY")
      []
    }
    Some(key) -> {
      let dollars = hosted_estimate(app, pairs)
      io.println(
        "hosted: new questions would cost about $" <> fixed(dollars, 4),
      )
      case dollars <=. spend_ceiling || env("VINDOR_EVAL_SPEND") == Some("1") {
        True -> [hosted_contender(app, key)]
        False -> {
          io.println(
            "hosted: over the $"
            <> fixed(spend_ceiling, 2)
            <> " ceiling, not asked. VINDOR_EVAL_SPEND=1 allows it",
          )
          []
        }
      }
    }
  }
  let contenders =
    list.flatten([
      [normalise_contender(), cosine_contender(model)],
      jev,
      local,
      hosted,
    ])

  io.println("")
  list.each(contenders, fn(contender) {
    let readings = run(contender, pairs)
    // A run where every call failed must not wipe an earlier good one.
    case readings {
      [] -> Nil
      _ ->
        write_readings(
          results <> "/names-" <> slug(contender.name) <> ".jsonl",
          readings,
        )
    }
  })

  let prices =
    list.map(contenders, fn(c) { #(slug(c.name), c.price) })
    |> dict.from_list
    |> dict.insert("jev", jev_price)
  let assert Ok(files) = simplifile.read_directory(results)
  let saved =
    list.sort(files, string.compare)
    |> list.filter_map(fn(file) {
      case
        string.starts_with(file, "names-"),
        string.ends_with(file, ".jsonl")
      {
        True, True -> {
          let name = file |> string.drop_start(6) |> string.drop_end(6)
          read_readings(results <> "/" <> file)
          |> result.map(fn(readings) { #(name, join(pairs, readings)) })
          |> result.replace_error(Nil)
        }
        _, _ -> Error(Nil)
      }
    })

  let text = report(pairs, saved, prices)
  let assert Ok(Nil) = simplifile.write("../docs/eval-report.md", text)
  io.println("")
  io.println(text)
  io.println("wrote docs/eval-report.md")
}

pub fn slug(name: String) -> String {
  string.lowercase(name)
  |> string.to_graphemes
  |> list.map(fn(g) {
    case string.contains("abcdefghijklmnopqrstuvwxyz0123456789.-", g) {
      True -> g
      False -> "-"
    }
  })
  |> string.concat
}

// --- the report ---------------------------------------------------------------

pub fn report(
  pairs: List(Pair),
  saved: List(#(String, List(#(Pair, Reading)))),
  prices: Dict(String, Float),
) -> String {
  let scored = list.map(saved, fn(s) { #(s.0, score(s.1)) })
  let price = fn(name) { dict.get(prices, name) |> result.unwrap(0.0) }
  let dollars = fn(name, scores: Scores) {
    int.to_float(scores.tokens) /. 1_000_000.0 *. price(name)
  }
  let sample = list.filter(pairs, fn(p) { p.sample })
  let checked = list.count(sample, fn(p) { p.checked })

  let labels = case checked == list.length(sample) {
    True ->
      "All "
      <> int.to_string(checked)
      <> " labels that Jev disputed were checked by hand."
    False ->
      "**Provisional.** "
      <> int.to_string(checked)
      <> " of "
      <> int.to_string(list.length(sample))
      <> " labels that Jev disputed are checked by hand (`scripts/check-names.py`). No tier is chosen until all are."
  }

  let table =
    [
      "| Contender | Pairs | Accuracy | Brier | Unsettled | Calibrated | Tokens | Dollars | Mean ms | Clears the bar |",
      "|---|---|---|---|---|---|---|---|---|---|",
      ..list.map(scored, fn(s) {
        let #(name, scores) = s
        "| "
        <> string.join(
          [
            name,
            int.to_string(scores.n),
            percent(accuracy(scores)),
            fixed(scores.brier, 3),
            int.to_string(scores.unsettled),
            yes_no(calibrated(scores)),
            int.to_string(scores.tokens),
            "$" <> fixed(dollars(name, scores), 4),
            fixed(scores.mean_ms, 1),
            yes_no(clears_bar(scores)),
          ],
          " | ",
        )
        <> " |"
      })
    ]
    |> string.join("\n")

  let kinds =
    list.map(scored, fn(s) {
      "- **"
      <> s.0
      <> ":** "
      <> string.join(
        list.map({ s.1 }.by_kind, fn(k) {
          k.0 <> " " <> int.to_string(k.1) <> "/" <> int.to_string(k.2)
        }),
        ", ",
      )
    })
    |> string.join("\n")

  let reliability =
    list.map(scored, fn(s) {
      "**"
      <> s.0
      <> "**\n\n| Stated | Pairs | Mean stated | Observed same |\n|---|---|---|---|\n"
      <> string.join(
        list.map({ s.1 }.bins, fn(bin) {
          "| "
          <> percent(bin.from)
          <> " to "
          <> percent(bin.to)
          <> " | "
          <> int.to_string(bin.n)
          <> " | "
          <> case bin.n {
            0 -> "- | -"
            _ -> percent(bin.mean_p) <> " | " <> percent(bin.observed)
          }
          <> " |"
        }),
        "\n",
      )
    })
    |> string.join("\n\n")

  // Cheapest first; among equals, the more accurate.
  let ranked =
    list.sort(scored, fn(x, y) {
      float.compare(price(x.0), price(y.0))
      |> order.break_tie(float.compare(accuracy(y.1), accuracy(x.1)))
    })
  let winner = list.find(ranked, fn(s) { clears_bar(s.1) })
  let verdict = case checked == list.length(sample), winner {
    False, _ -> "Not chosen: the labels Jev disputed are not all checked."
    True, Ok(#(name, _)) ->
      "**"
      <> name
      <> "** is the cheapest contender that clears the bar ("
      <> percent(accuracy_bar)
      <> " accuracy, calibrated)."
    True, Error(Nil) ->
      "No contender clears the bar ("
      <> percent(accuracy_bar)
      <> " accuracy, calibrated). Nothing changes in the app."
  }

  let sweeps =
    list.filter(saved, fn(s) { s.0 == "jev" })
    |> list.flat_map(fn(first) {
      let alone = #("no second tier (every handed pair assumed right)", None)
      let seconds =
        list.filter(saved, fn(s) { s.0 != first.0 })
        |> list.map(fn(s) { #("second tier: " <> s.0, Some(s.1)) })
      list.map([alone, ..seconds], fn(second) {
        let steps = sweep(first.1, second.1)
        "**First tier: "
        <> first.0
        <> ", "
        <> second.0
        <> "**\n\n| Threshold | Handed on | Kept right | Final accuracy |\n|---|---|---|---|\n"
        <> string.join(
          list.map(steps, fn(step) {
            "| "
            <> fixed(step.threshold, 2)
            <> " | "
            <> percent(escalated(step))
            <> " | "
            <> int.to_string(step.kept_right)
            <> "/"
            <> int.to_string(step.kept)
            <> " | "
            <> percent(final_accuracy(step))
            <> " |"
          }),
          "\n",
        )
        <> "\n\n"
        <> case choose_threshold(steps) {
          Ok(step) ->
            "Lowest threshold inside both limits: "
            <> fixed(step.threshold, 2)
            <> "."
          Error(Nil) ->
            "No threshold reaches "
            <> percent(accuracy_bar)
            <> " while handing on "
            <> percent(escalation_bar)
            <> " or less."
        }
      })
    })
  let sweep_text = case sweeps {
    [] -> "Jev has no saved readings yet, so there is nothing to sweep."
    _ -> string.join(sweeps, "\n\n")
  }

  string.join(
    [
      "# Eval report: name match",
      "Written by `make eval-names`. The rules are in [`prd/model-evals.md`](prd/model-evals.md).",
      int.to_string(list.length(pairs))
        <> " pairs in `vindor-server/priv/eval/names.jsonl`. "
        <> labels,
      "## E1: are two names the same entity?",
      table,
      "A same-UEI pair is the same entity by definition. A two-UEI pair is labelled different, and a person checks the ones Jev reads as the same; a wrong label that Jev agrees with is not caught. A contender says \"same\" at 50% or more. Unsettled counts answers between 30% and 70%. Calibrated means every 20-point bin with "
        <> int.to_string(bin_floor)
        <> " or more pairs has its mean stated probability within "
        <> percent(calibration_bar)
        <> " of the share that really were the same.",
      "### Right answers by kind of pair",
      kinds,
      "### Reliability",
      reliability,
      "### Tier 1",
      verdict,
      "## E4: the escalation threshold",
      "The first tier keeps a pair when its confidence reaches the threshold and hands on the rest. The limits: final accuracy of "
        <> percent(accuracy_bar)
        <> " or more, and "
        <> percent(escalation_bar)
        <> " or less handed on.",
      sweep_text,
    ],
    "\n\n",
  )
  <> "\n"
}

fn yes_no(value: Bool) -> String {
  case value {
    True -> "yes"
    False -> "no"
  }
}

pub fn percent(value: Float) -> String {
  fixed(value *. 100.0, 1) <> "%"
}

/// A float with exactly `places` decimals.
pub fn fixed(value: Float, places: Int) -> String {
  let text = float.to_string(float.to_precision(value, places))
  case string.split_once(text, ".") {
    Ok(#(whole, decimals)) ->
      case places {
        0 -> whole
        _ -> whole <> "." <> string.pad_end(decimals, places, "0")
      }
    Error(Nil) -> text
  }
}

pub fn pad(text: String, width: Int) -> String {
  string.pad_end(text, width, " ")
}
