//// Sending one email through Resend (https://resend.com/docs/api-reference/emails/send-email).
////
//// Env: RESEND_API_KEY, VINDOR_ALERT_TO (who gets the alert), RESEND_FROM
//// (default: Resend's test sender, which only delivers to the address the
//// Resend account was opened with), VINDOR_PUBLIC_URL (where the app lives,
//// for the link in the email).
////
//// Without a key or a recipient nothing is sent: the email is written to
//// `data/last-alert.html` instead, and the caller is told so.

import gleam/dynamic/decode
import gleam/http
import gleam/http/request
import gleam/httpc
import gleam/json
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import simplifile
import vindor/config

pub const endpoint = "https://api.resend.com/emails"

pub const default_from = "Vindor <onboarding@resend.dev>"

pub type Email {
  Email(subject: String, html: String, text: String)
}

pub type Config {
  Config(
    key: Option(String),
    from: String,
    to: Option(String),
    public_url: String,
    /// Where a dry run writes the email.
    out_dir: String,
  )
}

pub type Delivery {
  /// Resend took it; this is its id for the email.
  Accepted(id: String)
  /// A dry run: the HTML is in this file.
  Written(path: String)
  Refused(why: String)
}

pub fn config() -> Config {
  Config(
    key: env("RESEND_API_KEY"),
    from: env("RESEND_FROM") |> option.unwrap(default_from),
    to: env("VINDOR_ALERT_TO"),
    public_url: env("VINDOR_PUBLIC_URL")
      |> option.unwrap("http://127.0.0.1:3000"),
    out_dir: env("VINDOR_ALERT_OUT") |> option.unwrap("../data"),
  )
}

/// A variable that is unset or blank is `None`.
fn env(name: String) -> Option(String) {
  config.get(name)
  |> result.map(string.trim)
  |> result.try(fn(value) {
    case value {
      "" -> Error(Nil)
      _ -> Ok(value)
    }
  })
  |> option.from_result
}

/// True when an email would really go out.
pub fn live(config: Config) -> Bool {
  option.is_some(config.key) && option.is_some(config.to)
}

/// Why this is a dry run, in words for the Monitor.
pub fn mode(config: Config) -> String {
  case config.key, config.to {
    Some(_), Some(_) -> "live"
    None, _ -> "dry run: no RESEND_API_KEY"
    _, None -> "dry run: no VINDOR_ALERT_TO"
  }
}

pub fn request_body(from: String, to: String, email: Email) -> String {
  json.object([
    #("from", json.string(from)),
    #("to", json.array([to], json.string)),
    #("subject", json.string(email.subject)),
    #("html", json.string(email.html)),
    #("text", json.string(email.text)),
  ])
  |> json.to_string
}

/// Send, or write the file when this is a dry run. `idempotency_key` makes
/// a repeat of the same email within a day a no-op at Resend, so a crash
/// between "accepted" and "recorded" cannot send it twice.
pub fn deliver(
  config: Config,
  email: Email,
  idempotency_key: String,
) -> Delivery {
  case config.key, config.to {
    Some(key), Some(to) -> send(key, config.from, to, email, idempotency_key)
    _, _ -> write(config.out_dir, email)
  }
}

fn write(dir: String, email: Email) -> Delivery {
  let path = dir <> "/last-alert.html"
  let _ = simplifile.create_directory_all(dir)
  case simplifile.write(to: path, contents: email.html) {
    Ok(Nil) -> {
      let _ =
        simplifile.write(to: dir <> "/last-alert.txt", contents: email.text)
      Written(path)
    }
    Error(why) ->
      Refused("could not write " <> path <> ": " <> string.inspect(why))
  }
}

fn send(
  key: String,
  from: String,
  to: String,
  email: Email,
  idempotency_key: String,
) -> Delivery {
  let assert Ok(base) = request.to(endpoint)
  let req =
    base
    |> request.set_method(http.Post)
    |> request.set_header("authorization", "Bearer " <> key)
    |> request.set_header("content-type", "application/json")
    |> request.set_header("user-agent", "vindor")
    |> request.set_header("idempotency-key", idempotency_key)
    |> request.set_body(request_body(from, to, email))
  case httpc.configure() |> httpc.timeout(30_000) |> httpc.dispatch(req) {
    Ok(resp) if resp.status >= 200 && resp.status < 300 ->
      case json.parse(resp.body, decode.at(["id"], decode.string)) {
        Ok(id) -> Accepted(id)
        Error(_) ->
          Refused(
            "Resend answered without an id: " <> string.slice(resp.body, 0, 200),
          )
      }
    Ok(resp) -> Refused(refusal(resp.status, resp.body))
    Error(why) -> Refused("could not reach Resend: " <> string.inspect(why))
  }
}

/// Resend's errors are `{"statusCode", "name", "message"}`.
pub fn refusal(status: Int, body: String) -> String {
  let message =
    json.parse(body, decode.at(["message"], decode.string))
    |> result.unwrap(string.slice(body, 0, 200))
  "Resend refused it (" <> string.inspect(status) <> "): " <> message
}
