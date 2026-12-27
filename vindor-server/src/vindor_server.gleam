//// Vindor: matches decided by Jev, plus local vector search.
////
////     gleam run              # http://127.0.0.1:3000
////
//// Env: TYPESAFE_API_KEY (Jev; without it matches use simple rules),
//// VINDOR_PORT (3000), VINDOR_DB (vindor.db, next to gleam.toml).
//// Hosted: PORT (listen on 0.0.0.0), VINDOR_READONLY=1 (no writes),
//// VINDOR_DAILY_REFRESH=1 (see `vindor/ops/refresh`), VINDOR_DAILY_ALERT=1
//// (also send the owner's alert on that refresh; never on a read-only copy),
//// VINDOR_OUTREACH_DATABASE_URL (for unsubscribe links). See `vindor/config`.
//// atproto: VINDOR_SECRET_KEY (seals sign-ins and signs the session cookie;
//// without it sign-ins last until restart), VINDOR_OAUTH_URL (this server's
//// public URL for OAuth; without it the localhost dev client is used),
//// VINDOR_JETSTREAM=1 (run the stream reader), and where Vindor's own network
//// is: VINDOR_PDS_URL, VINDOR_PLC_URL, VINDOR_STREAM_URL (a rookery on this
//// computer by default; see `vindor/config`). See `vindor/atproto/account`.

import envoy
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/json
import gleam/option.{None}
import gleam/result
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import mist
import sqlight
import vindor/atproto/account as atproto
import vindor/atproto/going
import vindor/atproto/jetstream_live
import vindor/config
import vindor/db
import vindor/embed/vectors
import vindor/finder/naics
import vindor/finder/store as finder_store
import vindor/graph
import vindor/matching/jev
import vindor/ops/health
import vindor/ops/ingest
import vindor/ops/refresh
import vindor/web/router
import vindor/web/unsubscribe
import wisp
import wisp/wisp_mist

pub fn main() -> Nil {
  wisp.configure_logger()
  let port = config.port(envoy.get)
  let host = config.host(envoy.get)
  let readonly = config.readonly(envoy.get)
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let assert Ok(priv) = wisp.priv_directory("vindor_server")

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
  // The seed is for a copy on your own computer. Before the vectors are made.
  case readonly {
    True -> {
      let dropped = db.drop_sample_partners(conn)
      io.println(
        "public copy: left out "
        <> int.to_string(dropped)
        <> " made-up partners",
      )
    }
    False -> Nil
  }
  must("load the NAICS index", naics.ensure(conn, priv))
  let indexed = finder_store.sync(conn, None)
  io.println("indexed " <> int.to_string(indexed) <> " notice titles")
  io.println(case graph.status(graph.path()) {
    option.Some(g) ->
      "contract graph: "
      <> int.to_string(g.awards)
      <> " awards, "
      <> int.to_string(g.sub_edges)
      <> " subawards, "
      <> int.to_string(g.companies)
      <> " companies, built "
      <> g.built_at
    option.None -> "contract graph: not loaded (" <> graph.path() <> ")"
  })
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

  // Every question costs money, so the public copy asks only so many a day.
  let jev_daily = config.jev_daily(envoy.get)
  let jev_key = fn() { jev.key_within(jev.env_key(), jev_daily, db_path) }
  case jev_key() {
    option.Some(_) ->
      io.println(
        "Jev: live (jev-latest), "
        <> case jev_daily {
          option.Some(most) -> int.to_string(most) <> " questions a day at most"
          option.None -> "no daily limit"
        },
      )
    option.None ->
      io.println(
        "Jev: off, TYPESAFE_API_KEY is not set or today's limit is reached; "
        <> "matches use simple rules",
      )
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
      option.None -> "off (no key, or today's limit is reached)"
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
      let scripts = config.get("VINDOR_SCRIPTS") |> result.unwrap("../scripts")
      io.println(case now {
        True -> "refresh: daily at 06:15 New York time; first run now"
        False -> "refresh: daily at 06:15 New York time"
      })
      let alert_on = config.daily_alert(envoy.get)
      io.println(case alert_on {
        True -> "refresh: the owner's alert runs too"
        False -> "refresh: the owner's alert is off"
      })
      refresh.start(
        refresh.Deps(
          db_path:,
          model:,
          pull_script: scripts <> "/pull-notices.sh",
          notices: ingest.notices_path(),
          alert: alert_on,
        ),
        now,
      )
    }
    False -> Nil
  }

  // A host too small to build the contract graph fetches a finished one.
  // It does not hold up the start: until the file is in place the graph's
  // pages and queries say it is not loaded.
  case config.get("VINDOR_GRAPH_URL") {
    Ok(_) -> {
      let scripts = config.get("VINDOR_SCRIPTS") |> result.unwrap("../scripts")
      process.spawn(fn() {
        case graph.pull(scripts <> "/pull-graph.sh") {
          Ok(_) -> Nil
          Error(why) -> io.println_error("contract graph: not fetched: " <> why)
        }
      })
      Nil
    }
    Error(Nil) -> Nil
  }

  let outreach = case config.get("VINDOR_OUTREACH_DATABASE_URL") {
    Ok(url) ->
      case unsubscribe.connect(url) {
        Ok(conn) -> option.Some(conn)
        Error(Nil) -> {
          io.println_error(
            "VINDOR_OUTREACH_DATABASE_URL is not a postgres:// URL; unsubscribe links can't be honoured",
          )
          option.None
        }
      }
    Error(Nil) -> option.None
  }

  // One secret signs the session cookie and seals stored tokens, so both
  // survive a restart when it is set.
  let secret = case config.get("VINDOR_SECRET_KEY") {
    Ok(key) if key != "" -> key
    _ -> {
      io.println(
        "atproto: VINDOR_SECRET_KEY not set; sign-ins last until the server restarts",
      )
      wisp.random_string(64)
    }
  }
  // On the public copy a signed-in member edits their own profile and
  // nothing else (`router.Viewer`). It needs its public address first.
  let atproto_auth = case config.signin(envoy.get) {
    False -> {
      io.println(
        "atproto: sign-in is off; set VINDOR_OAUTH_URL to this site's https address to turn it on",
      )
      option.None
    }
    True ->
      option.Some(atproto.auth(
        option.from_result(config.get("VINDOR_OAUTH_URL")),
        port,
        secret,
      ))
  }
  // The health check needs to know whether silence is a fault.
  let reader = config.jetstream(envoy.get)
  let _ = {
    use conn <- sqlight.with_connection(db_path)
    db.set_setting(conn, "jetstream_on", case reader {
      True -> "1"
      False -> "0"
    })
  }
  case reader {
    True -> {
      io.println("atproto: stream reader on, " <> config.stream_url(envoy.get))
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
      pds: going.pds,
      graph: graph.path(),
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
