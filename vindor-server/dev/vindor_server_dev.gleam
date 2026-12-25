//// `gleam dev`: Vindor for looking at in a browser, signed in, without a
//// real account. It is the same router as `server.gleam` with two swaps:
//// a made-up member's server is a stand-in that stores nothing and says
//// yes, and one extra address signs a made-up member in:
////
////   GET /dev/sign-in?as=<handle>     a session for that handle, then /
////
//// Real sign-in works too, against the rookery at `VINDOR_PDS_URL`: an
//// account made or signed in on rookery's page writes to rookery for real.
//// `VINDOR_JETSTREAM=1` also runs the stream reader on `VINDOR_STREAM_URL`,
//// so a record written there comes back through the stream.
////
//// It listens on 127.0.0.1 only and never opens `vindor.db`: its database
//// is VINDOR_DB, or else build/browser/app.db, made fresh from the samples.
//// VINDOR_READONLY=0 makes it the copy on your own computer (one profile);
//// the default is the public copy, where each member has their own.
//// `make browser-check` starts it; see scripts/browser-check.py.
////
//// Nothing in `dev/` is in the build that ships, so the hosted site has
//// no such address.

import envoy
import gleam/bit_array
import gleam/crypto
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import mist
import simplifile
import sqlight
import stand_in
import vindor/alternatives
import vindor/atproto/account
import vindor/atproto/going
import vindor/atproto/jetstream_live
import vindor/atproto/oauth
import vindor/config
import vindor/db
import vindor/embed/vectors
import vindor/finder/naics
import vindor/finder/store as finder_store
import vindor/graph
import vindor/web/router
import wisp.{type Request, type Response}
import wisp/wisp_mist

const default_db = "build/browser/app.db"

pub fn main() -> Nil {
  wisp.configure_logger()
  let port =
    envoy.get("VINDOR_PORT") |> result.try(int.parse) |> result.unwrap(3111)
  let readonly = envoy.get("VINDOR_READONLY") != Ok("0")
  let db_path = case config.get("VINDOR_DB") {
    Ok(path) if path != "" && path != "vindor.db" -> path
    _ -> {
      let _ = simplifile.create_directory_all("build/browser")
      list.each(["", "-wal", "-shm"], fn(suffix) {
        simplifile.delete(default_db <> suffix)
      })
      default_db
    }
  }
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(conn)
  let assert Ok(_) = db.seed(conn, priv)
  let assert Ok(Nil) = naics.ensure(conn, priv)
  let _ = finder_store.sync(conn, None)
  let _ = db.embed_missing(conn, model)
  // A made-up open alternatives feed, so the pages have an entry to show.
  let _ = case alternatives.latest(conn) {
    Some(_) -> Ok(Nil)
    None ->
      simplifile.read(priv <> "/seed/alternatives.json")
      |> result.replace_error(Nil)
      |> result.try(fn(body) {
        alternatives.store(conn, body) |> result.replace_error(Nil)
      })
  }
  let reader = config.jetstream(envoy.get)
  db.set_setting(conn, "jetstream_on", case reader {
    True -> "1"
    False -> "0"
  })
  let _ = sqlight.close(conn)
  case reader {
    True -> jetstream_live.start(db_path)
    False -> Nil
  }

  let secret = wisp.random_string(64)
  let auth = account.auth(None, port, secret)
  let ctx =
    router.Context(
      db_path:,
      static: priv <> "/static",
      assets: priv <> "/assets",
      model:,
      jev_key: fn() { None },
      readonly:,
      outreach: None,
      atproto: Some(auth),
      pds: pds,
      graph: graph.path(),
    )
  let assert Ok(_) =
    wisp_mist.handler(handle(_, ctx, auth), secret)
    |> mist.new
    |> mist.bind("127.0.0.1")
    |> mist.port(port)
    |> mist.start
  io.println(
    "dev server on http://127.0.0.1:"
    <> int.to_string(port)
    <> case readonly {
      True -> " (the public copy)"
      False -> " (your own copy)"
    }
    <> ", database "
    <> db_path
    <> ", stand-in member server; /dev/sign-in?as=<handle> signs in"
    <> ", or sign in at "
    <> auth.pds
    <> case reader {
      True -> ", reading " <> config.stream_url(envoy.get)
      False -> ""
    },
  )
  process.sleep_forever()
}

/// A made-up member's reads and writes go to the stand-in; a real
/// account's go to its real server, rookery.
fn pds(auth: account.Auth) -> going.Pds {
  let real = going.pds(auth)
  let fake = stand_in.pds()
  let made_up = fn(session: oauth.Session) { session.pds == stand_in.made_up }
  going.Pds(
    get: fn(session, collection, rkey) {
      case made_up(session) {
        True -> fake.get(session, collection, rkey)
        False -> real.get(session, collection, rkey)
      }
    },
    create: fn(session, collection, record) {
      case made_up(session) {
        True -> fake.create(session, collection, record)
        False -> real.create(session, collection, record)
      }
    },
    put: fn(session, collection, rkey, record) {
      case made_up(session) {
        True -> fake.put(session, collection, rkey, record)
        False -> real.put(session, collection, rkey, record)
      }
    },
    delete: fn(session, collection, rkey) {
      case made_up(session) {
        True -> fake.delete(session, collection, rkey)
        False -> real.delete(session, collection, rkey)
      }
    },
  )
}

fn handle(req: Request, ctx: router.Context, auth: account.Auth) -> Response {
  case wisp.path_segments(req) {
    ["dev", "sign-in"] -> sign_in(req, ctx, auth)
    _ -> router.handle(req, ctx)
  }
}

/// A session for a made-up member, and its cookie. The account's DID is
/// made from the handle, so the same handle is the same member each time.
fn sign_in(req: Request, ctx: router.Context, auth: account.Auth) -> Response {
  let handle =
    list.key_find(wisp.get_query(req), "as")
    |> result.map(string.trim)
    |> result.map(string.lowercase)
    |> result.unwrap("")
  let handle = case handle {
    "" -> "browser-test.example"
    handle -> handle
  }
  let did =
    "did:plc:"
    <> crypto.hash(crypto.Sha256, bit_array.from_string(handle))
    |> bit_array.base16_encode
    |> string.lowercase
    |> string.slice(0, 24)
  let id = wisp.random_string(32)
  let saved = {
    use conn <- sqlight.with_connection(ctx.db_path)
    stand_in.sign_in(conn, auth, id, did, handle)
  }
  case saved {
    Ok(Nil) ->
      wisp.redirect("/")
      |> wisp.set_cookie(req, "vindor_session", id, wisp.Signed, 86_400)
    Error(_) -> wisp.internal_server_error()
  }
}
