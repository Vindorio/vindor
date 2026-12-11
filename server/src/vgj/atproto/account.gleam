//// Sign in with an atproto account (Bluesky or any PDS), and act as it.
////
//// GET  /oauth/client-metadata.json   the client document (hosted mode)
//// GET  /oauth/login?handle=…         start a sign-in, redirect to the PDS
//// GET  /oauth/callback               finish it, set the session cookie
//// POST /oauth/logout                 forget the session
//// GET  /api/me                       who is signed in
//// POST /api/me/profile               publish your vgj profile to your repo
////                                    as io.vindor.teaming.profile/self
//// GET  /api/records?collection=…     records folded from the Jetstream log
////
//// The browser only ever holds a signed cookie with a session id. Tokens
//// and keys stay on the server, sealed (`vgj/atproto/sessions`).

import gleam/http
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/calendar
import gleam/time/timestamp
import gleam/uri
import sqlight.{type Connection}
import vgj/atproto/identity
import vgj/atproto/log
import vgj/atproto/note
import vgj/atproto/oauth.{type Session}
import vgj/atproto/repo
import vgj/atproto/sessions
import vgj/atproto/teaming
import vgj/atproto/vault.{type Vault}
import vgj/db
import wisp.{type Request, type Response}

/// What sign-in needs: who we are to the authorization server, and the key
/// that seals what we store.
pub type Auth {
  Auth(config: oauth.Config, vault: Vault)
}

const cookie = "vgj_session"

/// Thirty days. The tokens behind it are refreshed as they are used.
const cookie_age = 2_592_000

/// `public_url` (VGJ_OAUTH_URL) is where this server can be reached from
/// the internet. Without it, the spec's localhost development client is
/// used, which needs no hosting.
pub fn auth(public_url: Option(String), port: Int, secret: String) -> Auth {
  Auth(
    config: oauth.config(public_url, port, oauth.default_scope()),
    vault: vault.from_secret(secret),
  )
}

pub fn current(req: Request, conn: Connection, auth: Auth) -> Option(Session) {
  wisp.get_cookie(req, cookie, wisp.Signed)
  |> result.try(fn(id) {
    sessions.get(conn, auth.vault, id) |> result.replace_error(Nil)
  })
  |> result.unwrap(None)
}

/// Routes under /oauth.
pub fn oauth_routes(
  req: Request,
  path: List(String),
  conn: Connection,
  auth: Auth,
) -> Response {
  case req.method, path {
    http.Get, ["client-metadata.json"] ->
      wisp.json_response(
        json.to_string(oauth.client_metadata(auth.config)),
        200,
      )
    http.Get, ["login"] -> login(req, conn, auth)
    http.Get, ["callback"] -> callback(req, conn, auth)
    http.Post, ["logout"] -> logout(req, conn, auth)
    _, _ -> wisp.not_found()
  }
}

/// GET /oauth/login?handle=…&return_to=/…
fn login(req: Request, conn: Connection, auth: Auth) -> Response {
  let query = wisp.get_query(req)
  let return_to =
    list.key_find(query, "return_to")
    |> result.try(local_path)
    |> result.unwrap("/")
  let started = {
    use handle <- result.try(
      list.key_find(query, "handle")
      |> result.try(identity.normalize_handle)
      |> result.replace_error(
        "That doesn't look like a handle. It should look like you.bsky.social.",
      ),
    )
    use #(url, pending) <- result.try(
      oauth.begin(auth.config, handle, return_to)
      |> result.map_error(fn(reason) {
        note.warning("auth", "sign-in could not start", [
          #("handle", handle),
          #("reason", reason),
        ])
        reason
      }),
    )
    use _ <- result.try(
      sessions.save_pending(conn, auth.vault, pending)
      |> result.replace_error("We couldn't start the sign-in. Try again."),
    )
    note.info("auth", "sign-in started", [#("did", pending.did)])
    Ok(url)
  }
  case started {
    Ok(url) -> wisp.redirect(url)
    Error(message) -> wisp.redirect(with_error(return_to, message))
  }
}

/// GET /oauth/callback?code=…&state=…&iss=…
fn callback(req: Request, conn: Connection, auth: Auth) -> Response {
  let query = wisp.get_query(req)
  let finished = {
    use state <- result.try(
      list.key_find(query, "state")
      |> result.replace_error(#("/", "The sign-in link was incomplete.")),
    )
    use pending <- result.try(
      sessions.take_pending(conn, auth.vault, state)
      |> result.replace_error(Nil)
      |> result.try(option.to_result(_, Nil))
      |> result.replace_error(#("/", "That sign-in has expired. Start again.")),
    )
    let failed = fn(message) { #(pending.return_to, message) }
    use code <- result.try(
      list.key_find(query, "code")
      |> result.replace_error(
        failed(case list.key_find(query, "error") {
          Ok("access_denied") -> "Sign-in was cancelled."
          _ -> "The sign-in didn't complete."
        }),
      ),
    )
    use iss <- result.try(
      list.key_find(query, "iss")
      |> result.replace_error(failed("The sign-in didn't complete.")),
    )
    use session <- result.try(
      oauth.complete(auth.config, pending, code:, iss:)
      |> result.map_error(failed),
    )
    use _ <- result.try(
      sessions.save(conn, auth.vault, session)
      |> result.replace_error(failed("We couldn't save the sign-in. Try again.")),
    )
    Ok(#(session, pending.return_to))
  }
  case finished {
    Ok(#(session, return_to)) -> {
      note.info("auth", "signed in", [
        #("did", session.did),
        #("handle", session.handle),
      ])
      wisp.redirect(return_to)
      |> wisp.set_cookie(req, cookie, session.id, wisp.Signed, cookie_age)
    }
    Error(#(return_to, message)) -> {
      note.warning("auth", "sign-in failed", [#("reason", message)])
      wisp.redirect(with_error(return_to, message))
    }
  }
}

/// POST /oauth/logout
fn logout(req: Request, conn: Connection, auth: Auth) -> Response {
  case current(req, conn, auth) {
    Some(session) -> {
      let _ = sessions.delete(conn, session.id)
      note.info("auth", "signed out", [#("did", session.did)])
    }
    None -> Nil
  }
  wisp.json_response(json.to_string(me_json(None)), 200)
  |> wisp.set_cookie(req, cookie, "", wisp.Signed, 0)
}

/// GET /api/me
pub fn me(req: Request, conn: Connection, auth: Option(Auth)) -> Response {
  let session = option.then(auth, current(req, conn, _))
  wisp.json_response(json.to_string(me_json(session)), 200)
}

pub fn me_json(session: Option(Session)) -> json.Json {
  case session {
    Some(s) ->
      json.object([
        #("signed_in", json.bool(True)),
        #("did", json.string(s.did)),
        #("handle", json.string(s.handle)),
      ])
    None -> json.object([#("signed_in", json.bool(False))])
  }
}

/// POST /api/me/profile: write your vgj profile to your own repo.
pub fn publish_profile(req: Request, conn: Connection, auth: Auth) -> Response {
  case current(req, conn, auth), db.profile(conn) {
    None, _ -> error(401, "Sign in first.")
    _, Error(Nil) -> error(400, "Save your profile first.")
    Some(session), Ok(p) -> {
      let now =
        timestamp.to_rfc3339(timestamp.system_time(), calendar.utc_offset)
      let record =
        repo.profile_record(
          name: p.name,
          capabilities: case string.trim(p.capabilities) {
            "" -> None
            text -> Some(text)
          },
          naics: p.naics,
          states: p.states,
          certifications: p.certifications,
          first_contract: p.first_contract,
          now:,
        )
      case
        repo.put(auth.config, session, teaming.nsid_profile, "self", record)
      {
        Error(reason) -> error(502, reason)
        Ok(#(uri, session)) -> {
          // The session may hold refreshed tokens; losing them signs the
          // member out early.
          let _ = sessions.save(conn, auth.vault, session)
          note.info("auth", "profile published", [#("uri", uri)])
          wisp.json_response(
            json.to_string(json.object([#("uri", json.string(uri))])),
            200,
          )
        }
      }
    }
  }
}

/// GET /api/records?collection=…  What the Jetstream reader has folded.
pub fn records(req: Request, conn: Connection) -> Response {
  let collection =
    list.key_find(wisp.get_query(req), "collection")
    |> result.unwrap(teaming.nsid_profile)
  let rows = log.records(conn, collection)
  wisp.json_response(
    json.to_string(
      json.object([
        #("events", json.int(log.count_events(conn))),
        #(
          "records",
          json.array(rows, fn(r) {
            json.object([
              #("uri", json.string(r.uri)),
              #("did", json.string(r.did)),
              #("cid", json.string(r.cid)),
              #("time_us", json.int(r.time_us)),
              #("json", json.string(r.json)),
            ])
          }),
        ),
      ]),
    ),
    200,
  )
}

fn error(status: Int, message: String) -> Response {
  wisp.json_response(
    json.to_string(json.object([#("error", json.string(message))])),
    status,
  )
}

/// Only paths on this site, so a sign-in can't be used to bounce a visitor
/// somewhere else.
pub fn local_path(path: String) -> Result(String, Nil) {
  case path {
    "/" <> rest ->
      case string.starts_with(rest, "/") || string.contains(path, "\\") {
        True -> Error(Nil)
        False -> Ok(path)
      }
    _ -> Error(Nil)
  }
}

fn with_error(return_to: String, message: String) -> String {
  let joiner = case string.contains(return_to, "?") {
    True -> "&"
    False -> "?"
  }
  return_to <> joiner <> uri.query_to_string([#("signin_error", message)])
}
