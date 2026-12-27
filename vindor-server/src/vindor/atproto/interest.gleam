//// "I'm in": a member raises a hand on someone else's `io.vindor.teaming.
//// lookingFor` post.
////
//// POST   /api/going/:did/:rkey/interest   raise a hand, or change it
//// DELETE /api/going/:did/:rkey/interest   withdraw
////
//// An interest is an `io.vindor.teaming.interest` record in the member's
//// own repository, with the post as its subject by plain at-uri (not a
//// strongRef: `going.post` edits a post in place, so a pinned cid would
//// orphan the interest on every edit). One interest per member per post:
//// a second write replaces the first, at the same rkey (`going.gleam`'s
//// one-per-notice pattern).
////
//// `states` (per member, post): none — no interest record; raised — the
//// member's interest record exists, with its `offering` and optional
//// `note`; withdrawn — same as none, the record is gone. Two more states
//// are not rows here: the post itself was deleted (an orphaned interest
//// is ignored by `going.list`, which only asks about posts still on the
//// board), and the member's account is inactive (hidden by `active_only`
//// in every reader).

import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleam/time/calendar
import gleam/time/timestamp
import sqlight.{type Connection}
import vindor/atproto/account.{type Auth}
import vindor/atproto/board
import vindor/atproto/going.{type Pds}
import vindor/atproto/log
import vindor/atproto/note
import vindor/atproto/oauth.{type Session}
import vindor/atproto/repo
import vindor/atproto/sessions
import vindor_core/atproto/teaming
import wisp.{type Request, type Response}

/// The roles a raised hand can offer: the same set `going.gleam` accepts.
const roles = ["prime", "sub", "partner"]

/// POST /api/going/:did/:rkey/interest, body `{"offering": …, "note": …}`.
pub fn add(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  did: String,
  rkey: String,
) -> Response {
  use session <- signed_in(req, conn, auth)
  use body <- wisp.require_json(req)
  let wanted = {
    use offering <- decode.field("offering", decode.string)
    use note <- decode.optional_field(
      "note",
      None,
      decode.optional(decode.string),
    )
    decode.success(#(offering, note))
  }
  case decode.run(body, wanted) {
    Error(_) -> account.error(400, "an interest needs an offering")
    Ok(#(offering, note)) ->
      case list.contains(roles, offering) {
        False -> account.error(400, "offering is prime, sub or partner")
        True ->
          case board.post_by_uri(conn, subject(did, rkey)) {
            Error(Nil) -> account.error(404, "no such post")
            Ok(post) ->
              case post.did == session.did {
                True ->
                  account.error(400, "you can't raise a hand on your own post")
                False ->
                  write(conn, auth, pds, session, post.uri, offering, note)
              }
          }
      }
  }
}

fn write(
  conn: Connection,
  auth: Auth,
  pds: Pds,
  session: Session,
  subject: String,
  offering: String,
  note: Option(String),
) -> Response {
  let now = timestamp.to_rfc3339(timestamp.system_time(), calendar.utc_offset)
  let record = repo.interest_record(subject:, offering:, note:, now:)
  // One interest per member per post: write over the one already there.
  let written = case board.own_interests(conn, session.did, subject) {
    [uri, ..] ->
      pds.put(session, teaming.nsid_interest, repo.rkey_of(uri), record)
    [] -> pds.create(session, teaming.nsid_interest, record)
  }
  case written {
    Error(reason) -> refused(reason)
    Ok(#(written, session)) -> {
      let _ = sessions.save(conn, auth.vault, session)
      let _ =
        log.wrote(
          conn,
          did: session.did,
          collection: teaming.nsid_interest,
          rkey: repo.rkey_of(written.uri),
          cid: written.cid,
          record:,
        )
      note.info("auth", "raised a hand", [
        #("uri", written.uri),
        #("subject", subject),
      ])
      wisp.json_response(
        json.to_string(json.object([#("uri", json.string(written.uri))])),
        200,
      )
    }
  }
}

/// DELETE /api/going/:did/:rkey/interest: delete the member's interest
/// records on this post from their repository.
pub fn withdraw(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  did: String,
  rkey: String,
) -> Response {
  use session <- signed_in(req, conn, auth)
  let subject = subject(did, rkey)
  let outcome =
    board.own_interests(conn, session.did, subject)
    |> list.try_fold(session, fn(session, uri) {
      case pds.delete(session, teaming.nsid_interest, repo.rkey_of(uri)) {
        Error(reason) -> Error(reason)
        Ok(session) -> {
          let _ =
            log.removed(
              conn,
              did: session.did,
              collection: teaming.nsid_interest,
              rkey: repo.rkey_of(uri),
            )
          Ok(session)
        }
      }
    })
  case outcome {
    Error(reason) -> refused(reason)
    Ok(session) -> {
      let _ = sessions.save(conn, auth.vault, session)
      wisp.json_response(
        json.to_string(json.object([#("withdrawn", json.bool(True))])),
        200,
      )
    }
  }
}

/// The post's own at:// address, from the route's `:did` and `:rkey`.
fn subject(did: String, rkey: String) -> String {
  "at://" <> did <> "/" <> teaming.nsid_looking_for <> "/" <> rkey
}

/// Why the member's server refused the write: missing the scope asked at
/// sign-in means they must sign in again; anything else is the server
/// refusing the request outright.
fn refused(reason: String) -> Response {
  case string.contains(reason, "ScopeMissingError") {
    True -> account.error(403, "Sign in again to raise a hand on posts.")
    False -> account.error(502, reason)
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
