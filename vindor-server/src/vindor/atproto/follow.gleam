//// Following an open-alternatives entry.
////
//// POST   /api/alternatives/:id/follow    follow the entry
//// DELETE /api/alternatives/:id/follow    stop following it
////
//// A follow is an `io.vindor.alternatives.follow` record in the member's
//// own repository, with the entry's web page as its subject and an intent
//// ("follow"; "team" is the same record offering to team up). This server
//// writes it there as the member, and reads it back like anyone else's: off
//// the teaming board. Both answer with the entry as
//// GET /api/alternatives/:id shows it to the member. A new follow also
//// starts the member's news on the entry (`vindor/alternatives/news`).

import gleam/io
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import sqlight.{type Connection}
import vindor/alternatives
import vindor/alternatives/news
import vindor/atproto/account.{type Auth}
import vindor/atproto/board
import vindor/atproto/going.{type Pds}
import vindor/atproto/log
import vindor/atproto/note
import vindor/atproto/oauth.{type Session}
import vindor/atproto/repo
import vindor/atproto/sessions
import vindor_core/api/alternatives as alternatives_api
import vindor_core/atproto/teaming
import vindor_core/clock
import wisp.{type Request, type Response}

/// POST: hold `intent` on the entry `id`. Holding it already changes
/// nothing.
pub fn add(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  graph: String,
  id: String,
  intent: String,
) -> Response {
  drain(req)
  use session <- signed_in(req, conn, auth)
  use subject <- known(conn, id)
  case create(conn, auth, pds, session, subject, intent) {
    Error(_) -> refused(intent)
    Ok(session) -> {
      // What is already there is not news: take the baseline now.
      case news.watch(conn, graph, session.did, subject, clock.today()) {
        Ok(Nil) -> Nil
        Error(e) ->
          io.println_error(
            "alternatives news: could not start watching "
            <> subject
            <> ": "
            <> e.message,
          )
      }
      answer(conn, graph, id, session)
    }
  }
}

/// Write an `io.vindor.alternatives.follow` record with this `subject`
/// and `intent` to the member's own repository, if they do not already
/// hold one, and fold it into the local log. Shared by every caller that
/// holds a follow on something: the alternatives entry above, and the
/// build wall's "I'm building this" (`vindor/web/build`, intent
/// `build.follow_intent`).
pub fn create(
  conn: Connection,
  auth: Auth,
  pds: Pds,
  session: Session,
  subject: String,
  intent: String,
) -> Result(Session, Nil) {
  let held =
    board.own_follows(conn, session.did, subject)
    |> list.any(fn(follow) { follow.1 == intent })
  case held {
    True -> Ok(session)
    False -> {
      let record = repo.follow_record(subject:, intent:, now: clock.now())
      case pds.create(session, teaming.nsid_follow, record) {
        Error(_) -> Error(Nil)
        Ok(#(written, session)) -> {
          let _ = sessions.save(conn, auth.vault, session)
          let _ =
            log.wrote(
              conn,
              did: session.did,
              collection: teaming.nsid_follow,
              rkey: repo.rkey_of(written.uri),
              cid: written.cid,
              record:,
            )
          note.info("auth", "following", [
            #("uri", written.uri),
            #("subject", subject),
            #("intent", intent),
          ])
          Ok(session)
        }
      }
    }
  }
}

/// Delete the member's `io.vindor.alternatives.follow` records with this
/// `subject` and `intent` from their own repository. Shared the same way
/// as `create`.
pub fn remove(
  conn: Connection,
  pds: Pds,
  session: Session,
  subject: String,
  intent: String,
) -> Result(Session, Nil) {
  board.own_follows(conn, session.did, subject)
  |> list.filter(fn(follow) { follow.1 == intent })
  |> list.try_fold(session, fn(session, follow) {
    let rkey = repo.rkey_of(follow.0)
    case pds.delete(session, teaming.nsid_follow, rkey) {
      Error(_) -> Error(Nil)
      Ok(session) -> {
        let _ =
          log.removed(
            conn,
            did: session.did,
            collection: teaming.nsid_follow,
            rkey:,
          )
        Ok(session)
      }
    }
  })
}

/// DELETE: delete the member's records with `intent` on the entry `id`
/// from their repository.
pub fn withdraw(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  graph: String,
  id: String,
  intent: String,
) -> Response {
  drain(req)
  use session <- signed_in(req, conn, auth)
  use subject <- known(conn, id)
  let outcome = remove(conn, pds, session, subject, intent)
  case outcome {
    Error(_) -> refused(intent)
    Ok(session) -> {
      let _ = sessions.save(conn, auth.vault, session)
      answer(conn, graph, id, session)
    }
  }
}

/// The entry as GET /api/alternatives/:id shows it to this member.
fn answer(
  conn: Connection,
  graph: String,
  id: String,
  session: Session,
) -> Response {
  case alternatives.one(conn, graph, id, clock.today(), Some(session.did)) {
    Ok(shown) ->
      wisp.json_response(
        json.to_string(alternatives_api.shown_to_json(shown)),
        200,
      )
    Error(Nil) -> account.error(404, "no such alternative")
  }
}

/// The member's server said no: most often a session from before this
/// record type was in the scope asked for at sign-in.
fn refused(intent: String) -> Response {
  account.error(403, case intent {
    "follow" -> "Sign in again to follow entries."
    _ -> "Sign in again to team up on entries."
  })
}

/// The entry's web page, the subject of its follow records.
fn known(
  conn: Connection,
  id: String,
  next: fn(String) -> Response,
) -> Response {
  case alternatives.entry(conn, id) {
    Ok(entry) -> next(entry.url)
    Error(Nil) -> account.error(404, "no such alternative")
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

/// Read and drop the body: nothing in it is used.
fn drain(req: Request) -> Nil {
  let _ = wisp.read_body_bits(req)
  Nil
}
