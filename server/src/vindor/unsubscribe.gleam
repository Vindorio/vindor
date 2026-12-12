//// `/unsubscribe/<token>`: the link in every email the old Rails portal and
//// the outreach sender sent. Those emails are already in inboxes, so the
//// route has to keep working after the portal is gone.
////
//// - `GET` is the footer link; it answers with a page.
//// - `POST` is RFC 8058 one-click (Gmail's and Yahoo's own Unsubscribe
////   button); it gets the same page.
////
//// The token is looked up the way the portal's UnsubscribesController did:
//// `outreach_contacts`, then `prospects`, then `users`, each by its
//// `unsubscribe_token`. The address it names goes into `email_suppressions`,
//// the do-not-email list every sending lane checks, in the columns the
//// portal's `EmailSuppression.suppress!` wrote: lower-cased, reason
//// `unsubscribed`, and the lane as `source`. A second click changes
//// nothing. That insert is the only write: the portal also flipped the
//// contact's or prospect's status, but the suppression is what stops mail.
//// A user's token used to turn their digest off instead; there is no digest
//// and no password-reset email any more, so their address is suppressed too.
////
//// The database is the outreach sender's Postgres, `VINDOR_OUTREACH_DATABASE_URL`.
//// An unknown token gets a neutral page, and a database that can't be
//// reached gets a "try again" page: never a 500.

import exception
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import pog

pub type Outcome {
  /// The token was known; its address is now (or was already) suppressed.
  Unsubscribed
  /// No email Vindor sent carries this token.
  Unknown
  /// The database could not be asked.
  Unavailable
}

/// Start a small connection pool for `url`, in a process of its own so a
/// database that is down can't take the server with it.
pub fn connect(url: String) -> Result(pog.Connection, Nil) {
  let name = process.new_name("vindor_outreach")
  case pog.url_config(name, url) {
    Error(Nil) -> Error(Nil)
    Ok(config) -> {
      let config = config |> pog.pool_size(2)
      process.spawn_unlinked(fn() {
        case pog.start(config) {
          Ok(_) -> process.sleep_forever()
          Error(e) ->
            io.println_error(
              "unsubscribe: could not start the outreach pool: "
              <> string.inspect(e),
            )
        }
      })
      Ok(pog.named_connection(name))
    }
  }
}

/// Tokens are URL-safe base64 (`SecureRandom.urlsafe_base64`): 32 characters
/// for users, 43 for contacts and prospects. Anything else isn't worth a
/// query.
pub fn valid_token(token: String) -> Bool {
  let length = string.length(token)
  length >= 16
  && length <= 128
  && string.to_graphemes(token)
  |> list.all(fn(c) { string.contains(token_chars, c) })
}

const token_chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

/// One statement: find the token's address, suppress it, and say whether
/// the token was found and whether a row was added.
const suppress_sql = "
with found as (
  select email, source from (
    select email, 'warm' as source, 1 as rank
      from outreach_contacts where unsubscribe_token = $1
    union all
    select coalesce(nullif(trim(email), ''), enrichment -> 'email' ->> 'email'),
      'cold_outreach', 2
      from prospects where unsubscribe_token = $1
    union all
    select email, 'digest', 3
      from users where unsubscribe_token = $1
  ) candidates
  order by rank
  limit 1
),
added as (
  insert into email_suppressions
    (email, reason, source, suppressed_at, created_at, updated_at)
  select lower(trim(email)), 'unsubscribed', source, now(), now(), now()
    from found
    where coalesce(trim(email), '') <> ''
  on conflict ((lower((email)::text))) do nothing
  returning 1
)
select (select count(*) from found)::int, (select count(*) from added)::int
"

pub fn unsubscribe(db: Option(pog.Connection), token: String) -> Outcome {
  case db, valid_token(token) {
    None, _ -> Unavailable
    _, False -> Unknown
    Some(conn), True -> {
      let query =
        pog.query(suppress_sql)
        |> pog.parameter(pog.text(token))
        |> pog.returning({
          use found <- decode.field(0, decode.int)
          use added <- decode.field(1, decode.int)
          decode.success(#(found, added))
        })
      case exception.rescue(fn() { pog.execute(query, conn) }) {
        Ok(Ok(pog.Returned(_, [#(found, added)]))) if found > 0 -> {
          io.println(
            "unsubscribe: token found, "
            <> int.to_string(added)
            <> " suppression added",
          )
          Unsubscribed
        }
        Ok(Ok(_)) -> Unknown
        Ok(Error(e)) -> {
          io.println_error("unsubscribe: " <> string.inspect(e))
          Unavailable
        }
        Error(e) -> {
          io.println_error("unsubscribe crashed: " <> string.inspect(e))
          Unavailable
        }
      }
    }
  }
}

/// The status and the page for an outcome. Styled like the portal's page,
/// which stood alone: no app, no script.
pub fn page(outcome: Outcome) -> #(Int, String) {
  case outcome {
    Unsubscribed -> #(
      200,
      document(
        "You're unsubscribed.",
        "You won't receive any more emails from Vindor at this address.",
      ),
    )
    Unknown -> #(
      200,
      document(
        "This link isn't one we know.",
        "Nothing was changed. If Vindor keeps emailing you, reply to that "
          <> "email and we'll take you off the list by hand.",
      ),
    )
    Unavailable -> #(
      503,
      document(
        "We couldn't do that just now.",
        "Please try the link again in a few minutes, or reply to the email "
          <> "and we'll take you off the list by hand.",
      ),
    )
  }
}

fn document(title: String, text: String) -> String {
  "<!DOCTYPE html>
<html lang=\"en\">
<head>
  <meta charset=\"utf-8\">
  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">
  <meta name=\"robots\" content=\"noindex\">
  <title>Unsubscribe — Vindor</title>
</head>
<body style=\"margin:0;padding:0;background-color:#FAF9F7;font-family:Inter,system-ui,-apple-system,sans-serif;\">
  <div style=\"max-width:520px;margin:80px auto;padding:40px;background:#fff;border:1px solid #e8e5df;border-radius:8px;text-align:center;\">
    <h1 style=\"font-size:20px;color:#0f1d31;margin:0 0 8px;\">" <> title <> "</h1>
    <p style=\"font-size:14px;color:#5f6d7e;margin:0;\">" <> text <> "</p>
  </div>
</body>
</html>
"
}
