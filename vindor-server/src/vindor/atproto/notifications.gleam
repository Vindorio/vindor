//// GET /api/notifications: interest on the signed-in member's own posts,
//// team invitations, and confirmations — built entirely from the board
//// tables (`vindor/atproto/board.notifications_for`), not a record type of
//// its own. The JSON matches
//// `lexicons/io/vindor/teaming/listNotifications.json`.
////
//// There is no read state kept anywhere, so every notification is shown
//// as unread every time; that is a known gap, not an oversight.

import gleam/int
import gleam/json
import gleam/list
import gleam/option.{Some}
import gleam/result
import sqlight.{type Connection}
import vindor/atproto/account.{type Auth}
import vindor/atproto/board
import vindor_core/clock
import wisp.{type Request, type Response}

/// 50 unless asked, 1 to 100: the lexicon's `limit` parameter.
const default_limit = 50

/// GET /api/notifications. 401 when no one is signed in.
pub fn list(req: Request, conn: Connection, auth: Auth) -> Response {
  case account.current(req, conn, auth) {
    Some(session) -> {
      let limit =
        list.key_find(wisp.get_query(req), "limit")
        |> result.try(int.parse)
        |> result.unwrap(default_limit)
        |> int.clamp(1, 100)
      let notifications = board.notifications_for(conn, session.did, limit)
      wisp.json_response(
        json.to_string(
          json.object([
            #("notifications", json.array(notifications, to_json)),
          ]),
        ),
        200,
      )
    }
    option.None -> account.error(401, "Sign in first.")
  }
}

fn to_json(n: board.Notification) -> json.Json {
  json.object([
    #("reason", json.string(n.reason)),
    #("uri", json.string(n.uri)),
    #("author", json.string(n.author)),
    #("indexedAt", json.string(clock.from_unix_micros(n.time_us))),
  ])
}
