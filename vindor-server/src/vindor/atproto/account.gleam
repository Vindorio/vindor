//// Sign in with a Vindor account, and act as it. Accounts live on Vindor's
//// own account server, rookery (`VINDOR_PDS_URL`); an account from any
//// other server is refused after the token exchange.
////
//// GET  /oauth/client-metadata.json   the client document (hosted mode)
//// GET  /oauth/login                  start a sign-in at rookery's page
//// GET  /oauth/login?prompt=create    the same, asking it for its sign-up form
//// GET  /oauth/callback               finish it, set the session cookie
//// POST /oauth/logout                 forget the session
//// GET  /api/me                       who is signed in
//// POST /api/me/profile               publish your profile to your repo
////                                    as io.vindor.teaming.profile/self
//// GET  /api/records?collection=…     records folded from the Jetstream log
//// GET  /api/members                   members: active accounts with a valid profile
////
//// The browser only ever holds a signed cookie with a session id. Tokens
//// and keys stay on the server, sealed (`vindor/atproto/sessions`).

import envoy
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
import vindor/atproto/board
import vindor/atproto/log
import vindor/atproto/note
import vindor/atproto/oauth.{type Session}
import vindor/atproto/repo
import vindor/atproto/sessions
import vindor/atproto/vault.{type Vault}
import vindor/config
import vindor/db
import vindor/finder/sources
import vindor_core/atproto/teaming
import vindor_core/clock
import wisp.{type Request, type Response}

/// What sign-in needs: who we are to the authorization server, the key
/// that seals what we store, and the account server members sign in at.
/// `public_accounts`: whether the account server's identities can be looked
/// up from outside (`config.public_accounts`), so the page may link to an
/// outside viewer.
pub type Auth {
  Auth(config: oauth.Config, vault: Vault, pds: String, public_accounts: Bool)
}

const cookie = "vindor_session"

/// Thirty days. The tokens behind it are refreshed as they are used.
const cookie_age = 2_592_000

/// `public_url` (VINDOR_OAUTH_URL) is where this server can be reached from
/// the internet. Without it, the spec's localhost development client is
/// used, which needs no hosting. The account server is `VINDOR_PDS_URL`.
pub fn auth(public_url: Option(String), port: Int, secret: String) -> Auth {
  Auth(
    config: oauth.config(public_url, port, oauth.default_scope()),
    vault: vault.from_secret(secret),
    pds: config.pds_url(envoy.get),
    public_accounts: config.public_accounts(envoy.get),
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

/// GET /oauth/login?return_to=/…[&prompt=create]
///
/// There is no handle to type: the person signs in, or creates an account,
/// on the account server's own page, with their email and password.
fn login(req: Request, conn: Connection, auth: Auth) -> Response {
  let query = wisp.get_query(req)
  let return_to =
    list.key_find(query, "return_to")
    |> result.try(local_path)
    |> result.unwrap("/matches")
  let prompt = case list.key_find(query, "prompt") {
    Ok("create") -> Some("create")
    _ -> None
  }
  let started = {
    use #(url, pending) <- result.try(
      oauth.begin_at(auth.config, auth.pds, prompt, return_to)
      |> result.map_error(fn(reason) {
        note.warning("auth", "sign-in could not start", [
          #("pds", auth.pds),
          #("reason", reason),
        ])
        reason
      }),
    )
    use _ <- result.try(
      sessions.save_pending(conn, auth.vault, pending)
      |> result.replace_error("We couldn't start the sign-in. Try again."),
    )
    note.info("auth", "sign-in started", [
      #("pds", auth.pds),
      #("create", case prompt {
        Some(_) -> "yes"
        None -> "no"
      }),
    ])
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
      |> result.replace_error(#("/matches", "The sign-in link was incomplete.")),
    )
    use pending <- result.try(
      sessions.take_pending(conn, auth.vault, state)
      |> result.replace_error(Nil)
      |> result.try(option.to_result(_, Nil))
      |> result.replace_error(#(
        "/matches",
        "That sign-in has expired. Start again.",
      )),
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
      // Jetstream only reports a handle when it changes, so keep the one
      // this account has now.
      let _ =
        board.saw_handle(
          conn,
          did: session.did,
          handle: session.handle,
          time_us: note.now_us(),
        )
      // Best effort: which post brought this member. Only the first
      // sign-in counts (see `vindor/finder/sources`).
      let source =
        wisp.get_cookie(req, sources.cookie, wisp.PlainText)
        |> result.try(sources.clean)
        |> result.unwrap(sources.direct)
      // A first sign-in lands on the welcome card, which shows the new
      // account; everyone else goes back where they were.
      let first =
        sources.record_signup(conn, session.did, source, clock.now())
        |> result.unwrap(False)
      note.info("auth", "signed in", [
        #("did", session.did),
        #("handle", session.handle),
        #("source", source),
      ])
      wisp.redirect(case first {
        True -> "/welcome"
        False -> return_to
      })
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
      // Best effort: the local session row is deleted either way, so a
      // server with no revocation endpoint, or one that refuses this,
      // costs nothing here.
      case oauth.revoke(session) {
        Ok(Nil) -> Nil
        Error(reason) ->
          note.warning("auth", "revoke at the member's server failed", [
            #("did", session.did),
            #("reason", reason),
          ])
      }
      let _ = sessions.delete(conn, session.id)
      note.info("auth", "signed out", [#("did", session.did)])
    }
    None -> Nil
  }
  wisp.redirect("/")
  |> wisp.set_cookie(req, cookie, "", wisp.Signed, 0)
}

/// GET /api/me: who is signed in, whether this copy has sign-in at all
/// (`signin`), whether the asker may save a profile here (`can_edit`), and
/// whether accounts can be looked up from outside (`public_accounts`).
pub fn me(
  req: Request,
  conn: Connection,
  auth: Option(Auth),
  can_edit: Bool,
) -> Response {
  let session = option.then(auth, current(req, conn, _))
  let about = [
    #("signin", json.bool(option.is_some(auth))),
    #("can_edit", json.bool(can_edit)),
    #(
      "public_accounts",
      json.bool(case auth {
        Some(a) -> a.public_accounts
        None -> False
      }),
    ),
  ]
  wisp.json_response(
    json.to_string(json.object(list.append(me_fields(session), about))),
    200,
  )
}

fn me_fields(session: Option(Session)) -> List(#(String, json.Json)) {
  case session {
    Some(s) -> [
      #("signed_in", json.bool(True)),
      #("did", json.string(s.did)),
      #("handle", json.string(s.handle)),
    ]
    None -> [#("signed_in", json.bool(False))]
  }
}

/// POST /api/me/profile: write your profile to your own repo. `profile` is
/// the one to publish, or why there is none: the router knows whose it is.
/// `put` writes to the member's server (`going.Pds.put`), so a test or the
/// dev server can stand in for it.
pub fn publish_profile(
  req: Request,
  conn: Connection,
  auth: Auth,
  put: fn(Session, String, String, json.Json) ->
    Result(#(repo.Written, Session), String),
  profile: Result(db.Profile, String),
) -> Response {
  case current(req, conn, auth), profile {
    None, _ -> error(401, "Sign in first.")
    _, Error(why) -> error(400, why)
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
      case put(session, teaming.nsid_profile, "self", record) {
        Error(reason) -> error(502, reason)
        Ok(#(written, session)) -> {
          // The session may hold refreshed tokens; losing them signs the
          // member out early.
          let _ = sessions.save(conn, auth.vault, session)
          // Show it now; Jetstream brings the same record a moment later.
          let _ =
            log.wrote(
              conn,
              did: session.did,
              collection: teaming.nsid_profile,
              rkey: "self",
              cid: written.cid,
              record:,
            )
          note.info("auth", "profile published", [#("uri", written.uri)])
          wisp.json_response(
            json.to_string(json.object([#("uri", json.string(written.uri))])),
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

/// DELETE /api/profile: unpublish your profile from your own repo.
/// `delete` removes the member's `self` record from their server
/// (`going.Pds.delete`), so a test or the dev server can stand in for it.
pub fn unpublish_profile(
  req: Request,
  conn: Connection,
  auth: Auth,
  delete: fn(Session, String, String) -> Result(Session, String),
) -> Response {
  case current(req, conn, auth) {
    None -> error(401, "Sign in first.")
    Some(session) -> {
      case delete(session, teaming.nsid_profile, "self") {
        Error(reason) -> error(502, reason)
        Ok(session) -> {
          let _ = sessions.save(conn, auth.vault, session)
          let _ =
            log.removed(
              conn,
              did: session.did,
              collection: teaming.nsid_profile,
              rkey: "self",
            )
          note.info("auth", "profile unpublished", [#("did", session.did)])
          wisp.json_response(json.to_string(json.object([])), 200)
        }
      }
    }
  }
}

/// GET /api/members: every member, as the teaming board has them.
pub fn members(conn: Connection) -> Response {
  let rows = board.members(conn)
  wisp.json_response(
    json.to_string(
      json.object([
        #(
          "members",
          json.array(rows, fn(m) {
            json.object([
              #("did", json.string(m.did)),
              #("handle", json.nullable(m.handle, json.string)),
              #("name", json.string(m.profile.name)),
              #(
                "capabilities",
                json.string(option.unwrap(m.profile.capabilities, "")),
              ),
              #("naics", json.array(m.profile.naics, json.string)),
              #(
                "certifications",
                json.array(m.profile.certifications, json.string),
              ),
              #("states", json.array(m.profile.states, json.string)),
              #(
                "first_contract",
                json.bool(option.unwrap(m.profile.first_contract, False)),
              ),
            ])
          }),
        ),
      ]),
    ),
    200,
  )
}

pub fn error(status: Int, message: String) -> Response {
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
