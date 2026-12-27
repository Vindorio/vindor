//// What /api/going sends: who has said "I'm going for this" on which notice.
//// The server's encoder is checked against this decoder in vindor-server's
//// api_test.

import gleam/dynamic/decode
import gleam/option.{type Option}

pub type Post {
  Post(
    /// The post's own at:// address: `interest` addresses it by this.
    uri: String,
    notice: String,
    handle: Option(String),
    /// The poster's business name, when they have published a profile.
    name: Option(String),
    offering: String,
    summary: String,
    mine: Bool,
    /// Who has raised a hand on this post: see `vindor/atproto/interest`.
    interested: List(Interested),
  )
}

pub fn post_decoder() -> decode.Decoder(Post) {
  use uri <- decode.field("uri", decode.string)
  use notice <- decode.field("notice_id", decode.string)
  use handle <- decode.field("handle", decode.optional(decode.string))
  use name <- decode.field("name", decode.optional(decode.string))
  use offering <- decode.field("offering", decode.string)
  use summary <- decode.field("summary", decode.string)
  use mine <- decode.field("mine", decode.bool)
  use interested <- decode.field(
    "interested",
    decode.list(interested_decoder()),
  )
  decode.success(Post(
    uri:,
    notice:,
    handle:,
    name:,
    offering:,
    summary:,
    mine:,
    interested:,
  ))
}

/// "I'm in": a member's `io.vindor.teaming.interest` record on a post.
pub type Interested {
  Interested(
    did: String,
    handle: Option(String),
    /// The interested member's business name, when they have a profile.
    name: Option(String),
    offering: String,
    note: Option(String),
    mine: Bool,
  )
}

pub fn interested_decoder() -> decode.Decoder(Interested) {
  use did <- decode.field("did", decode.string)
  use handle <- decode.field("handle", decode.optional(decode.string))
  use name <- decode.field("name", decode.optional(decode.string))
  use offering <- decode.field("offering", decode.string)
  use note <- decode.field("note", decode.optional(decode.string))
  use mine <- decode.field("mine", decode.bool)
  decode.success(Interested(did:, handle:, name:, offering:, note:, mine:))
}

/// The whole list, as GET /api/going sends it.
pub fn posts_decoder() -> decode.Decoder(List(Post)) {
  decode.at(["posts"], decode.list(post_decoder()))
}
