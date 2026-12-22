//// `make import-unsubscribes`: copies every unsubscribe token, and the
//// do-not-email list, from the portal's Postgres into Vindor's own tables
//// (`vindor/web/unsubscribe`), so the links in emails already sent keep working
//// after that database is deleted. Only SHA-256 hashes of addresses are
//// kept. It only reads the portal's database, and running it again adds
//// nothing twice.
////
//// Env: VINDOR_OUTREACH_DATABASE_URL (the portal's Postgres),
//// VINDOR_DB (vindor.db, next to gleam.toml).

import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/result
import gleam/string
import pog
import vindor/config
import vindor/db
import vindor/web/unsubscribe

const tokens_sql = "
select unsubscribe_token, coalesce(email, ''), 'warm'
  from outreach_contacts where unsubscribe_token is not null
union all
select unsubscribe_token,
       coalesce(nullif(trim(email), ''), enrichment -> 'email' ->> 'email', ''),
       'cold_outreach'
  from prospects where unsubscribe_token is not null
union all
select unsubscribe_token, coalesce(email, ''), 'digest'
  from users where unsubscribe_token is not null
"

const suppressions_sql = "
select email, coalesce(reason, 'unsubscribed'), coalesce(source, ''),
       to_char(coalesce(suppressed_at, created_at) at time zone 'utc',
               'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"')
  from email_suppressions
"

pub fn main() -> Nil {
  case run() {
    Ok(#(tokens, suppressions)) ->
      io.println(
        "imported "
        <> int.to_string(tokens)
        <> " unsubscribe tokens and "
        <> int.to_string(suppressions)
        <> " suppressions (hashes only)",
      )
    Error(message) -> {
      io.println_error("import-unsubscribes: " <> message)
      halt(1)
    }
  }
}

fn run() -> Result(#(Int, Int), String) {
  use url <- result.try(
    config.get("VINDOR_OUTREACH_DATABASE_URL")
    |> result.replace_error("VINDOR_OUTREACH_DATABASE_URL is not set"),
  )
  use pg <- result.try(connect(url))
  use tokens <- result.try(
    pog.query(tokens_sql)
    |> pog.returning({
      use token <- decode.field(0, decode.string)
      use email <- decode.field(1, decode.string)
      use source <- decode.field(2, decode.string)
      decode.success(#(token, email, source))
    })
    |> pog.execute(pg)
    |> result.map(fn(returned) { returned.rows })
    |> result.map_error(fn(e) { "reading tokens: " <> describe(e) }),
  )
  use suppressions <- result.try(
    pog.query(suppressions_sql)
    |> pog.returning({
      use email <- decode.field(0, decode.string)
      use reason <- decode.field(1, decode.string)
      use source <- decode.field(2, decode.string)
      use at <- decode.field(3, decode.string)
      decode.success(#(email, reason, source, at))
    })
    |> pog.execute(pg)
    |> result.map(fn(returned) { returned.rows })
    |> result.map_error(fn(e) { "reading suppressions: " <> describe(e) }),
  )
  let path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  use conn <- result.try(
    db.open(path) |> result.replace_error("could not open " <> path),
  )
  use _ <- result.try(
    db.migrate(conn) |> result.replace_error("could not create tables"),
  )
  unsubscribe.import_rows(conn, tokens:, suppressions:)
  |> result.map_error(fn(e) { "writing: " <> string.inspect(e) })
}

fn connect(url: String) -> Result(pog.Connection, String) {
  let name = process.new_name("vindor_unsubscribe_import")
  use config <- result.try(
    pog.url_config(name, url)
    |> result.replace_error("VINDOR_OUTREACH_DATABASE_URL is not a valid URL"),
  )
  case pog.start(config |> pog.pool_size(1)) {
    Ok(_) -> Ok(pog.named_connection(name))
    Error(_) -> Error("could not connect to the portal's Postgres")
  }
}

/// Errors without the query's parameters or the URL, which holds a password.
fn describe(error: pog.QueryError) -> String {
  case error {
    pog.PostgresqlError(code:, name:, message:) ->
      code <> " " <> name <> ": " <> message
    pog.ConnectionUnavailable -> "the connection is unavailable"
    pog.QueryTimeout -> "the query timed out"
    _ -> "the query failed"
  }
}

@external(erlang, "erlang", "halt")
fn halt(code: Int) -> a
