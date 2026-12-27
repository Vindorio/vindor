//// A team, declared by its lead; and the member's side of joining one.
////
//// GET    /api/notices/:id/teams              teams forming on a notice
//// GET    /api/me/teams                       teams you lead or are listed on
//// POST   /api/notices/:id/teams               form a team on a notice
//// PUT    /api/teams/:did/:rkey                change it (author only)
//// DELETE /api/teams/:did/:rkey                delete it (author only)
//// POST   /api/teams/:did/:rkey/membership     accept your place on it
//// DELETE /api/teams/:did/:rkey/membership     leave it
////
//// A team is an `io.vindor.teaming.team` record in the lead's own
//// repository, naming who is on it; a membership is an
//// `io.vindor.teaming.membership` record in a listed member's own
//// repository, pointing back at the team. Both address each other by
//// plain at-uri, not a strongRef: the lead changing the team's status
//// changes its cid, which would orphan a pinned reference.
////
//// `states` (per listed member, on one team, see `board.roster`):
//// **invited** — listed by the lead, no membership record yet;
//// **confirmed** — listed, with their own membership record pointing at
//// this team, and both the lead's and the member's accounts active. A
//// membership whose did the lead didn't list, or whose team is gone, is
//// ignored: `board.roster` only ever starts from the lead's listing.
////
//// `status` moves forming → submitted → won | lost; forming or submitted
//// → disbanded; won, lost and disbanded are final. This is enforced only
//// here, on write: the fold (`board.gleam`) accepts any status string,
//// and every reader shows it as written ("no lexicon police" on read).

import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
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
import vindor_core/clock
import wisp.{type Request, type Response}

/// The roles a lead or a listed member may hold: the same set
/// `going.gleam` and `interest.gleam` accept.
const roles = ["prime", "sub", "partner"]

/// A status can only be reached from the ones listed here (or stay the
/// same, which is not a transition). Anything else is refused with 400.
fn transition_ok(from: String, to: String) -> Bool {
  case from, to {
    _, _ if from == to -> True
    "forming", "submitted" -> True
    "forming", "disbanded" -> True
    "submitted", "won" -> True
    "submitted", "lost" -> True
    "submitted", "disbanded" -> True
    _, _ -> False
  }
}

// --- reads -------------------------------------------------------------------

/// GET /api/notices/:id/teams: every team forming on this notice.
pub fn for_notice(
  req: Request,
  conn: Connection,
  auth: Option(Auth),
  notice_id: String,
) -> Response {
  let me = viewer(req, conn, auth)
  let teams = board.teams_for_notice(conn, notice_id, clock.now())
  teams_json(teams, me)
}

/// GET /api/me/teams: the teams you lead, or are listed on. Empty, signed
/// out.
pub fn mine(req: Request, conn: Connection, auth: Option(Auth)) -> Response {
  let me = viewer(req, conn, auth)
  let teams = case me {
    Some(did) -> board.my_teams(conn, did)
    None -> []
  }
  teams_json(teams, me)
}

fn viewer(
  req: Request,
  conn: Connection,
  auth: Option(Auth),
) -> Option(String) {
  case auth {
    Some(auth) ->
      account.current(req, conn, auth) |> option.map(fn(s) { s.did })
    None -> None
  }
}

fn teams_json(teams: List(board.TeamRow), me: Option(String)) -> Response {
  wisp.json_response(
    json.to_string(
      json.object([#("teams", json.array(teams, team_json(_, me)))]),
    ),
    200,
  )
}

fn team_json(row: board.TeamRow, me: Option(String)) -> json.Json {
  let my_state = case me {
    Some(did) if did == row.did -> Some("lead")
    Some(did) ->
      list.find(row.members, fn(m) { m.did == did })
      |> result.map(fn(m) { board.roster_state_to_string(m.state) })
      |> option.from_result
    None -> None
  }
  json.object([
    #("uri", json.string(row.uri)),
    #(
      "lead",
      json.object([
        #("did", json.string(row.did)),
        #("handle", json.nullable(row.handle, json.string)),
        #("name", json.nullable(row.name, json.string)),
        #("role", json.nullable(row.team.lead_role, json.string)),
      ]),
    ),
    #("name", json.string(row.team.name)),
    #("status", json.string(row.team.status)),
    #("members", json.array(row.members, member_json)),
    #("mine", json.bool(me == Some(row.did))),
    #("my_state", json.nullable(my_state, json.string)),
  ])
}

fn member_json(m: board.RosterMember) -> json.Json {
  json.object([
    #("did", json.string(m.did)),
    #("handle", json.nullable(m.handle, json.string)),
    #("name", json.nullable(m.name, json.string)),
    #("role", json.string(m.role)),
    #("state", json.string(board.roster_state_to_string(m.state))),
  ])
}

// --- forming, changing and deleting a team ------------------------------------

/// POST /api/notices/:id/teams, body `{"name": …, "lead_role": …,
/// "members": [{"did": …, "role": …}]}`. `lead_role` is optional.
pub fn form(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  notice_id: String,
) -> Response {
  use session <- signed_in(req, conn, auth)
  use body <- wisp.require_json(req)
  let wanted = {
    use name <- decode.field("name", decode.string)
    use lead_role <- decode.optional_field(
      "lead_role",
      None,
      decode.optional(decode.string),
    )
    use members <- decode.field("members", decode.list(member_field()))
    decode.success(#(string.trim(name), lead_role, members))
  }
  case decode.run(body, wanted) {
    Error(_) -> account.error(400, "a team needs a name and its members")
    Ok(#("", _, _)) -> account.error(400, "give the team a name")
    Ok(#(name, lead_role, members)) ->
      case
        valid_lead_role(lead_role),
        valid_members(conn, session.did, members)
      {
        False, _ ->
          account.error(400, "the lead's role is prime, sub or partner")
        _, Error(message) -> account.error(400, message)
        True, Ok(members) ->
          write(
            conn,
            auth,
            pds,
            session,
            name,
            Some(notice_id),
            lead_role,
            members,
            "forming",
          )
      }
  }
}

fn write(
  conn: Connection,
  auth: Auth,
  pds: Pds,
  session: Session,
  name: String,
  notice_id: Option(String),
  lead_role: Option(String),
  members: List(#(String, String)),
  status: String,
) -> Response {
  let record =
    repo.team_record(
      name:,
      notice_id:,
      lead_role:,
      members:,
      status:,
      now: clock.now(),
    )
  case pds.create(session, teaming.nsid_team, record) {
    Error(reason) -> refused(reason)
    Ok(#(written, session)) -> {
      let _ = sessions.save(conn, auth.vault, session)
      let _ =
        log.wrote(
          conn,
          did: session.did,
          collection: teaming.nsid_team,
          rkey: repo.rkey_of(written.uri),
          cid: written.cid,
          record:,
        )
      note.info("auth", "formed a team", [#("uri", written.uri)])
      written_json(written.uri)
    }
  }
}

/// PUT /api/teams/:did/:rkey, body `{"name": …, "members": […], "status":
/// …}`, every field optional: only the author (the record's own did) may
/// change it, and a status that is not a legal move from the current one
/// is refused with 400.
pub fn change(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  did: String,
  rkey: String,
) -> Response {
  use session <- signed_in(req, conn, auth)
  let uri = team_uri(did, rkey)
  case board.team(conn, uri) {
    Error(Nil) -> {
      drain(req)
      account.error(404, "no such team")
    }
    Ok(current) ->
      case current.did == session.did {
        False -> {
          drain(req)
          account.error(403, "only the team's lead may change it")
        }
        True -> {
          use body <- wisp.require_json(req)
          let wanted = {
            use name <- decode.optional_field(
              "name",
              None,
              decode.optional(decode.string),
            )
            use members <- decode.optional_field(
              "members",
              None,
              decode.optional(decode.list(member_field())),
            )
            use status <- decode.optional_field(
              "status",
              None,
              decode.optional(decode.string),
            )
            decode.success(#(name, members, status))
          }
          case decode.run(body, wanted) {
            Error(_) -> account.error(400, "send name, members and/or status")
            Ok(#(name, members, status)) ->
              apply_change(
                conn,
                auth,
                pds,
                session,
                uri,
                current,
                name,
                members,
                status,
              )
          }
        }
      }
  }
}

fn apply_change(
  conn: Connection,
  auth: Auth,
  pds: Pds,
  session: Session,
  uri: String,
  current: board.TeamRow,
  name: Option(String),
  members: Option(List(#(String, String))),
  status: Option(String),
) -> Response {
  let name = string.trim(option.unwrap(name, current.team.name))
  let status = option.unwrap(status, current.team.status)
  case name == "", transition_ok(current.team.status, status) {
    True, _ -> account.error(400, "give the team a name")
    _, False ->
      account.error(
        400,
        "can't move from " <> current.team.status <> " to " <> status,
      )
    False, True ->
      case members {
        None ->
          update_team(
            conn,
            auth,
            pds,
            session,
            uri,
            name,
            current.team,
            status,
            raw_members(current.team.members),
          )
        Some(members) ->
          case valid_members(conn, session.did, members) {
            Error(message) -> account.error(400, message)
            Ok(members) ->
              update_team(
                conn,
                auth,
                pds,
                session,
                uri,
                name,
                current.team,
                status,
                members,
              )
          }
      }
  }
}

fn update_team(
  conn: Connection,
  auth: Auth,
  pds: Pds,
  session: Session,
  uri: String,
  name: String,
  current: teaming.Team,
  status: String,
  members: List(#(String, String)),
) -> Response {
  let record =
    repo.team_record(
      name:,
      notice_id: option.map(current.notice, fn(n) { n.notice_id }),
      lead_role: current.lead_role,
      members:,
      status:,
      now: clock.now(),
    )
  case pds.put(session, teaming.nsid_team, repo.rkey_of(uri), record) {
    Error(reason) -> refused(reason)
    Ok(#(written, session)) -> {
      let _ = sessions.save(conn, auth.vault, session)
      let _ =
        log.wrote(
          conn,
          did: session.did,
          collection: teaming.nsid_team,
          rkey: repo.rkey_of(written.uri),
          cid: written.cid,
          record:,
        )
      note.info("auth", "changed a team", [
        #("uri", written.uri),
        #("status", status),
      ])
      written_json(written.uri)
    }
  }
}

/// DELETE /api/teams/:did/:rkey: only the author may delete it.
pub fn delete_team(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  did: String,
  rkey: String,
) -> Response {
  use session <- signed_in(req, conn, auth)
  let uri = team_uri(did, rkey)
  case board.team(conn, uri) {
    Error(Nil) -> account.error(404, "no such team")
    Ok(current) ->
      case current.did == session.did {
        False -> account.error(403, "only the team's lead may delete it")
        True ->
          case pds.delete(session, teaming.nsid_team, rkey) {
            Error(reason) -> refused(reason)
            Ok(session) -> {
              let _ = sessions.save(conn, auth.vault, session)
              let _ =
                log.removed(
                  conn,
                  did: session.did,
                  collection: teaming.nsid_team,
                  rkey:,
                )
              wisp.json_response(
                json.to_string(json.object([#("removed", json.bool(True))])),
                200,
              )
            }
          }
      }
  }
}

// --- membership ----------------------------------------------------------------

/// POST /api/teams/:did/:rkey/membership: accept your place on this team.
/// Idempotent: a second accept writes over the first, at the same rkey.
pub fn accept(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  did: String,
  rkey: String,
) -> Response {
  drain(req)
  use session <- signed_in(req, conn, auth)
  let uri = team_uri(did, rkey)
  case board.team(conn, uri) {
    Error(Nil) -> account.error(404, "no such team")
    Ok(current) ->
      case list.any(current.members, fn(m) { m.did == session.did }) {
        False -> account.error(403, "You're not on this team")
        True -> {
          let record = repo.membership_record(team: uri, now: clock.now())
          let written = case board.own_memberships(conn, session.did, uri) {
            [existing, ..] ->
              pds.put(
                session,
                teaming.nsid_membership,
                repo.rkey_of(existing),
                record,
              )
            [] -> pds.create(session, teaming.nsid_membership, record)
          }
          case written {
            Error(reason) -> refused(reason)
            Ok(#(written, session)) -> {
              let _ = sessions.save(conn, auth.vault, session)
              let _ =
                log.wrote(
                  conn,
                  did: session.did,
                  collection: teaming.nsid_membership,
                  rkey: repo.rkey_of(written.uri),
                  cid: written.cid,
                  record:,
                )
              note.info("auth", "joined a team", [
                #("uri", written.uri),
                #("team", uri),
              ])
              written_json(written.uri)
            }
          }
        }
      }
  }
}

/// DELETE /api/teams/:did/:rkey/membership: leave the team.
pub fn leave(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  did: String,
  rkey: String,
) -> Response {
  drain(req)
  use session <- signed_in(req, conn, auth)
  let uri = team_uri(did, rkey)
  let outcome =
    board.own_memberships(conn, session.did, uri)
    |> list.try_fold(session, fn(session, m_uri) {
      case pds.delete(session, teaming.nsid_membership, repo.rkey_of(m_uri)) {
        Error(reason) -> Error(reason)
        Ok(session) -> {
          let _ =
            log.removed(
              conn,
              did: session.did,
              collection: teaming.nsid_membership,
              rkey: repo.rkey_of(m_uri),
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
        json.to_string(json.object([#("left", json.bool(True))])),
        200,
      )
    }
  }
}

// --- shared --------------------------------------------------------------------

fn member_field() -> decode.Decoder(#(String, String)) {
  use did <- decode.field("did", decode.string)
  use role <- decode.field("role", decode.string)
  decode.success(#(did, role))
}

fn valid_lead_role(role: Option(String)) -> Bool {
  case role {
    None -> True
    Some(role) -> list.contains(roles, role)
  }
}

/// At most 20, each a known board member, a valid role, and never the
/// lead (the lead is implicit as the record's author).
fn valid_members(
  conn: Connection,
  lead_did: String,
  members: List(#(String, String)),
) -> Result(List(#(String, String)), String) {
  case list.length(members) > 20 {
    True -> Error("a team has at most 20 members")
    False ->
      members
      |> list.try_each(fn(m) {
        let #(did, role) = m
        case did == lead_did {
          True -> Error("the lead is already on the team")
          False ->
            case list.contains(roles, role) {
              False -> Error("a member's role is prime, sub or partner")
              True ->
                case board.member(conn, did) {
                  Ok(_) -> Ok(Nil)
                  Error(Nil) -> Error("unknown member: " <> did)
                }
            }
        }
      })
      |> result.map(fn(_) { members })
  }
}

fn raw_members(members: List(teaming.TeamMember)) -> List(#(String, String)) {
  list.map(members, fn(m) { #(m.did, m.role) })
}

fn written_json(uri: String) -> Response {
  wisp.json_response(
    json.to_string(json.object([#("uri", json.string(uri))])),
    200,
  )
}

/// The team's own at:// address, from the route's `:did` and `:rkey`.
fn team_uri(did: String, rkey: String) -> String {
  "at://" <> did <> "/" <> teaming.nsid_team <> "/" <> rkey
}

/// Why the member's server refused the write: missing the scope asked at
/// sign-in means they must sign in again; anything else is the server
/// refusing the request outright.
fn refused(reason: String) -> Response {
  case string.contains(reason, "ScopeMissingError") {
    True -> account.error(403, "Sign in again to work with teams.")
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

/// Read and drop the body: nothing in it is used.
fn drain(req: Request) -> Nil {
  let _ = wisp.read_body_bits(req)
  Nil
}
