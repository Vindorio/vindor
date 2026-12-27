//// "I'm going for this": a member's public post on one notice.
////
//// GET    /api/going                  every post, for the cards to count
//// POST   /api/notices/:id/going      post, or change your post
//// DELETE /api/notices/:id/going      take your post down
////
//// A post is an `io.vindor.teaming.lookingFor` record in the member's own
//// repository. This server writes it there as the member, and reads it
//// back like anyone else's: off the teaming board.

import gleam/dynamic/decode
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleam/time/calendar
import gleam/time/timestamp
import sqlight.{type Connection}
import vindor/atproto/account.{type Auth}
import vindor/atproto/board
import vindor/atproto/log
import vindor/atproto/note
import vindor/atproto/oauth.{type Session}
import vindor/atproto/repo.{type Written}
import vindor/atproto/sessions
import vindor/db
import vindor_core/atproto/teaming
import wisp.{type Request, type Response}

/// The three writes a post needs, and the one read the company form needs,
/// as functions, so a test can stand in for the member's server.
pub type Pds {
  Pds(
    get: fn(Session, String, String) ->
      Result(#(Option(repo.Stored), Session), String),
    create: fn(Session, String, Json) -> Result(#(Written, Session), String),
    put: fn(Session, String, String, Json) ->
      Result(#(Written, Session), String),
    delete: fn(Session, String, String) -> Result(Session, String),
  )
}

/// The member's real server.
pub fn pds(auth: Auth) -> Pds {
  Pds(
    get: fn(session, collection, rkey) {
      repo.get(auth.config, session, collection, rkey)
    },
    create: fn(session, collection, record) {
      repo.create(auth.config, session, collection, record)
    },
    put: fn(session, collection, rkey, record) {
      repo.put(auth.config, session, collection, rkey, record)
    },
    delete: fn(session, collection, rkey) {
      repo.delete(auth.config, session, collection, rkey)
    },
  )
}

/// The most posts sent to the browser at once.
const most = 500

/// GET /api/going: the newest posts on notices, each marked `mine` when the
/// signed-in member wrote it.
pub fn list(req: Request, conn: Connection, auth: Option(Auth)) -> Response {
  let me = case auth {
    Some(auth) ->
      account.current(req, conn, auth) |> option.map(fn(s) { s.did })
    None -> None
  }
  let now = timestamp.to_rfc3339(timestamp.system_time(), calendar.utc_offset)
  let posts =
    board.posts(conn, None, Some(now))
    |> list.filter(fn(p) { option.is_some(p.post.notice) })
    |> list.take(most)
  let interests = board.interests_for(conn, list.map(posts, fn(p) { p.uri }))
  wisp.json_response(
    json.to_string(
      json.object([
        #("posts", json.array(posts, post_json(_, me, interests))),
      ]),
    ),
    200,
  )
}

fn post_json(
  p: board.Post,
  me: Option(String),
  interests: List(#(String, board.Interested)),
) -> Json {
  let interested =
    interests
    |> list.filter_map(fn(pair) {
      case pair.0 == p.uri {
        True -> Ok(pair.1)
        False -> Error(Nil)
      }
    })
  json.object([
    #("uri", json.string(p.uri)),
    #(
      "notice_id",
      json.string(case p.post.notice {
        Some(n) -> n.notice_id
        None -> ""
      }),
    ),
    #("did", json.string(p.did)),
    #("handle", json.nullable(p.handle, json.string)),
    #("name", json.nullable(p.name, json.string)),
    #("offering", json.string(p.post.offering)),
    #("seeking", json.string(p.post.seeking)),
    #("summary", json.string(p.post.summary)),
    #("created_at", json.string(p.post.created_at)),
    #("mine", json.bool(me == Some(p.did))),
    #("interested", json.array(interested, interested_json(_, me))),
  ])
}

fn interested_json(i: board.Interested, me: Option(String)) -> Json {
  json.object([
    #("did", json.string(i.did)),
    #("handle", json.nullable(i.handle, json.string)),
    #("name", json.nullable(i.name, json.string)),
    #("offering", json.string(i.offering)),
    #("note", json.nullable(i.note, json.string)),
    #("mine", json.bool(me == Some(i.did))),
  ])
}

/// POST /api/notices/:id/going with `{"offering": "prime"|"sub"|"partner",
/// "summary": "…"}`. A member has one post per notice: a second one
/// replaces the first.
pub fn post(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  notice_id: String,
) -> Response {
  use session <- signed_in(req, conn, auth)
  use body <- wisp.require_json(req)
  let wanted = {
    use offering <- decode.field("offering", decode.string)
    use summary <- decode.field("summary", decode.string)
    decode.success(#(offering, string.trim(summary)))
  }
  case decode.run(body, wanted), db.contracts_by_ids(conn, [notice_id]) {
    Error(_), _ -> account.error(400, "a post needs offering and summary")
    Ok(#(_, "")), _ ->
      account.error(400, "Say in a line or two what you bring.")
    _, [] -> account.error(404, "no such notice")
    Ok(#(offering, summary)), [contract, ..] ->
      case list.contains(["prime", "sub", "partner"], offering) {
        False -> account.error(400, "offering is prime, sub or partner")
        True -> {
          let record =
            repo.looking_for_record(
              offering:,
              summary:,
              notice_id:,
              naics: [contract.naics],
              states: [contract.state],
              expires_at: end_of(contract.deadline),
              now: timestamp.to_rfc3339(
                timestamp.system_time(),
                calendar.utc_offset,
              ),
            )
          // One post per notice: write over the one already there.
          let written = case board.own_posts(conn, session.did, notice_id) {
            [uri, ..] ->
              pds.put(
                session,
                teaming.nsid_looking_for,
                repo.rkey_of(uri),
                record,
              )
            [] -> pds.create(session, teaming.nsid_looking_for, record)
          }
          case written {
            Error(reason) -> account.error(502, reason)
            Ok(#(written, session)) -> {
              let _ = sessions.save(conn, auth.vault, session)
              let _ =
                log.wrote(
                  conn,
                  did: session.did,
                  collection: teaming.nsid_looking_for,
                  rkey: repo.rkey_of(written.uri),
                  cid: written.cid,
                  record:,
                )
              note.info("auth", "going for a notice", [
                #("uri", written.uri),
                #("notice", notice_id),
              ])
              wisp.json_response(
                json.to_string(
                  json.object([#("uri", json.string(written.uri))]),
                ),
                200,
              )
            }
          }
        }
      }
  }
}

/// DELETE /api/notices/:id/going: delete the member's posts on this notice
/// from their repository.
pub fn withdraw(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  notice_id: String,
) -> Response {
  use session <- signed_in(req, conn, auth)
  let outcome =
    board.own_posts(conn, session.did, notice_id)
    |> list.try_fold(#(session, 0), fn(state, uri) {
      let #(session, count) = state
      let rkey = repo.rkey_of(uri)
      case pds.delete(session, teaming.nsid_looking_for, rkey) {
        Error(reason) -> Error(reason)
        Ok(session) -> {
          let _ =
            log.removed(
              conn,
              did: session.did,
              collection: teaming.nsid_looking_for,
              rkey:,
            )
          Ok(#(session, count + 1))
        }
      }
    })
  case outcome {
    Error(reason) -> account.error(502, reason)
    Ok(#(session, count)) -> {
      let _ = sessions.save(conn, auth.vault, session)
      wisp.json_response(
        json.to_string(json.object([#("removed", json.int(count))])),
        200,
      )
    }
  }
}

fn signed_in(
  req: Request,
  conn: Connection,
  auth: Auth,
  next: fn(Session) -> Response,
) -> Response {
  case account.current(req, conn, auth) {
    Some(session) -> next(session)
    None -> account.error(401, "Sign in first.")
  }
}

/// A notice's deadline is a date; the post lasts to the end of that day.
fn end_of(deadline: String) -> Option(String) {
  case string.length(deadline), string.split(deadline, "-") {
    10, [_, _, _] -> Some(deadline <> "T23:59:59Z")
    _, _ -> None
  }
}
