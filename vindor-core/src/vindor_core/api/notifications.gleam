//// What GET /api/notifications sends: the signed-in member's interest,
//// team invitations and confirmations, newest first. The shape matches
//// `lexicons/io/vindor/teaming/listNotifications.json` exactly. The
//// server's encoder is checked against this decoder in vindor-server's
//// api_test.

import gleam/dynamic/decode

/// One notification: `reason` is one of the lexicon's `knownValues`
/// ("interest", "teamInvite", "membershipConfirmed"); `uri` is the subject
/// at-uri (the post or team the notification is about); `author` is who
/// caused it.
pub type Notification {
  Notification(reason: String, uri: String, author: String, indexed_at: String)
}

pub fn notification_decoder() -> decode.Decoder(Notification) {
  use reason <- decode.field("reason", decode.string)
  use uri <- decode.field("uri", decode.string)
  use author <- decode.field("author", decode.string)
  use indexed_at <- decode.field("indexedAt", decode.string)
  decode.success(Notification(reason:, uri:, author:, indexed_at:))
}

/// The whole list, as GET /api/notifications sends it.
pub fn notifications_decoder() -> decode.Decoder(List(Notification)) {
  decode.at(["notifications"], decode.list(notification_decoder()))
}
