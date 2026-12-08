//// vindor-gleam-jev: matches decided by Jev, plus local vector search.
////
////     gleam run              # http://127.0.0.1:3000
////
//// Env: TYPESAFE_API_KEY (Jev; without it matches use simple rules),
//// VGJ_PORT (3000), VGJ_DB (vindor-gleam-jev.db, next to gleam.toml).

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
import vgj/db
import vgj/health
import vgj/jev
import vgj/router
import vgj/vectors
import wisp
import wisp/wisp_mist

pub fn main() -> Nil {
  wisp.configure_logger()
  let port =
    envoy.get("VGJ_PORT") |> result.try(int.parse) |> result.unwrap(3000)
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

  let jev_key = jev.env_key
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

  let ctx =
    router.Context(
      db_path:,
      static: priv <> "/static",
      assets: priv <> "/assets",
      model:,
      jev_key:,
    )
  let assert Ok(_) =
    wisp_mist.handler(router.handle(_, ctx), wisp.random_string(64))
    |> mist.new
    |> mist.bind("127.0.0.1")
    |> mist.port(port)
    |> mist.start
  io.println("listening on http://127.0.0.1:" <> int.to_string(port))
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
