//// Interest in your posts, team invites and confirmations, from
//// `GET /api/notifications`: one line each, newest first.
////
//// There is no read state kept anywhere (no new table, see T498): every
//// notification shown here counts as "unread" every time. That's a known
//// gap, not an oversight, until the board grows one.

import gleam/list
import lustre/attribute.{class}
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import rsvp
import ui_system/alert
import ui_system/role
import vindor_core/api/notifications.{type Notification} as notifications_api

pub type Model {
  Model(items: List(Notification), loaded: Bool)
}

pub fn init() -> Model {
  Model(items: [], loaded: False)
}

pub type Msg {
  ApiReturnedNotifications(Result(List(Notification), rsvp.Error(String)))
}

/// Ask for every notification. Call this once you know someone is signed
/// in: signed out, the server answers 401.
pub fn load() -> Effect(Msg) {
  rsvp.get(
    "/api/notifications",
    rsvp.expect_json(
      notifications_api.notifications_decoder(),
      ApiReturnedNotifications,
    ),
  )
}

pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ApiReturnedNotifications(Ok(items)) -> #(
      Model(items:, loaded: True),
      effect.none(),
    )
    // The badge and the list work without it; say nothing more than that
    // nothing arrived.
    ApiReturnedNotifications(Error(_)) -> #(
      Model(..model, loaded: True),
      effect.none(),
    )
  }
}

/// How many to show on the header's badge. All of them, every time: see
/// the module header.
pub fn count(model: Model) -> Int {
  list.length(model.items)
}

/// One line per notification, newest first.
pub fn view(model: Model) -> Element(msg) {
  case model.loaded, model.items {
    False, _ -> element.none()
    True, [] ->
      alert.alert([role.base()], [
        alert.content([], [html.text("No notifications yet.")]),
      ])
    True, items ->
      html.ul([class("notifications-list")], list.map(items, item_view))
  }
}

fn item_view(n: Notification) -> Element(msg) {
  html.li([], [html.text(describe(n))])
}

fn describe(n: Notification) -> String {
  case n.reason {
    "interest" -> "Someone raised a hand on one of your posts."
    "teamInvite" -> "You were listed on a team."
    "membershipConfirmed" -> "A member confirmed their place on your team."
    other -> other
  }
}
