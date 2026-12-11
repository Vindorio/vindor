//// vindor-gleam-jev: matches decided by Jev, plus local vector search.
////
////     gleam run              # http://127.0.0.1:3000
////
//// Env: TYPESAFE_API_KEY (Jev; without it matches use simple rules),
//// VGJ_PORT (3000), VGJ_DB (vindor-gleam-jev.db, next to gleam.toml).
//// Hosted: PORT (listen on 0.0.0.0), VGJ_READONLY=1 (no writes, no Jev),
//// VGJ_DAILY_REFRESH=1 (see `vgj/refresh`), VGJ_OUTREACH_DATABASE_URL (for
//// unsubscribe links). See `vgj/config`.
//// atproto: VGJ_SECRET_KEY (seals sign-ins and signs the session cookie;
//// without it sign-ins last until restart), VGJ_OAUTH_URL (this server's
//// public URL for OAuth; without it the localhost dev client is used),
//// VGJ_JETSTREAM=1 (run the Jetstream reader). See `vgj/atproto/account`.

import envoy
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/json
import gleam/option
import gleam/result
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import mist
import vgj/atproto/account as atproto
import vgj/atproto/jetstream_live
import vgj/config
import vgj/db
import vgj/health
import vgj/ingest
import vgj/jev
import vgj/refresh
import vgj/router
import vgj/unsubscribe
import vgj/vectors
import wisp
import wisp/wisp_mist

pub fn main() -> Nil {
  wisp.configure_logger()
  let port = config.port(envoy.get)
  let host = config.host(envoy.get)
  let readonly = config.readonly(envoy.get)
  let db_path = envoy.get("VGJ_DB") |> result.unwrap("vindor-gleam-jev.db")
  let assert Ok(priv) = wisp.priv_directory("server")

  let model = must("load the Model2Vec model", vectors.load(priv))
  let conn = must("open " <> db_path, db.open(db_path))
  must("create tables", db.migrate(conn))
  let #(contracts, partners) = must("seed", db.seed(conn, priv))
  io.println(
    "seeded "
    <> int.to_string(contracts)
    <> " contracts, "
    <> int.to_string(partners)
    <> " partners",
  )
  let embed_started = timestamp.system_time()
  let embedded = db.embed_missing(conn, model)
  let embed_ms =
    timestamp.difference(embed_started, timestamp.system_time())
    |> duration.to_milliseconds
  io.println("embedded " <> int.to_string(embedded) <> " new vectors")
  case embedded {
    0 -> Nil
    _ ->
      db.log_event(
        conn,
        kind: "embed",
        ok: True,
        ms: embed_ms,
        cached: False,
        tokens: 0,
        summary: "Embedded "
          <> int.to_string(embedded)
          <> " texts with "
          <> vectors.recipe,
        detail: json.object([#("vectors", json.int(embedded))]),
      )
  }

  // The public copy never asks Jev, whatever keys are set: every question
  // costs money and nobody there can see the answer change.
  let jev_key = case readonly {
    True -> fn() { option.None }
    False -> jev.env_key
  }
  case jev_key() {
    option.Some(_) -> io.println("Jev: live (" <> "jev-latest" <> ")")
    option.None ->
      io.println("Jev: off, set TYPESAFE_API_KEY; matches use simple rules")
  }

  db.log_event(
    conn,
    kind: "boot",
    ok: True,
    ms: 0,
    cached: False,
    tokens: 0,
    summary: "Server started on port "
      <> int.to_string(port)
      <> ", Jev "
      <> case jev_key() {
      option.Some(_) -> "live"
      option.None -> "off (no key)"
    },
    detail: json.object([
      #("seeded_contracts", json.int(contracts)),
      #("seeded_partners", json.int(partners)),
    ]),
  )

  process.spawn(fn() {
    health.loop(db_path, model, fn() { option.is_some(jev_key()) })
  })

  case config.daily_refresh(envoy.get) {
    True -> {
      let now = config.refresh_on_boot(envoy.get) || refresh.first_boot(conn)
      let scripts = envoy.get("VGJ_SCRIPTS") |> result.unwrap("../scripts")
      io.println(case now {
        True -> "refresh: daily at 06:15 New York time; first run now"
        False -> "refresh: daily at 06:15 New York time"
      })
      refresh.start(
        refresh.Deps(
          db_path:,
          model:,
          pull_script: scripts <> "/pull-notices.sh",
          notices: ingest.notices_path(),
        ),
        now,
      )
    }
    False -> Nil
  }

  let outreach = case envoy.get("VGJ_OUTREACH_DATABASE_URL") {
    Ok(url) ->
      case unsubscribe.connect(url) {
        Ok(conn) -> option.Some(conn)
        Error(Nil) -> {
          io.println_error(
            "VGJ_OUTREACH_DATABASE_URL is not a postgres:// URL; unsubscribe links can't be honoured",
          )
          option.None
        }
      }
    Error(Nil) -> option.None
  }

  // One secret signs the session cookie and seals stored tokens, so both
  // survive a restart when it is set.
  let secret = case envoy.get("VGJ_SECRET_KEY") {
    Ok(key) if key != "" -> key
    _ -> {
      io.println(
        "atproto: VGJ_SECRET_KEY not set; sign-ins last until the server restarts",
      )
      wisp.random_string(64)
    }
  }
  // Sign-in writes sessions, so the read-only site has none.
  let atproto_auth = case readonly {
    True -> option.None
    False ->
      option.Some(atproto.auth(
        option.from_result(envoy.get("VGJ_OAUTH_URL")),
        port,
        secret,
      ))
  }
  case config.jetstream(envoy.get) {
    True -> {
      io.println("atproto: Jetstream reader on")
      jetstream_live.start(db_path)
    }
    False -> Nil
  }

  let ctx =
    router.Context(
      db_path:,
      static: priv <> "/static",
      assets: priv <> "/assets",
      model:,
      jev_key:,
      readonly:,
      outreach:,
      atproto: atproto_auth,
    )
  let assert Ok(_) =
    wisp_mist.handler(router.handle(_, ctx), secret)
    |> mist.new
    |> mist.bind(host)
    |> mist.port(port)
    |> mist.start
  io.println(
    "listening on http://"
    <> host
    <> ":"
    <> int.to_string(port)
    <> case readonly {
      True -> " (read-only)"
      False -> ""
    },
  )
  process.sleep_forever()
}

fn must(what: String, r: Result(a, e)) -> a {
  case r {
    Ok(value) -> value
    Error(e) -> {
      io.println_error("could not " <> what <> ": " <> string.inspect(e))
      halt(1)
      panic as "unreachable"
    }
  }
}

@external(erlang, "erlang", "halt")
fn halt(code: Int) -> Nil
