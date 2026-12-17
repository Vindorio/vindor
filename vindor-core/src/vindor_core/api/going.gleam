//// What /api/going sends: who has said "I'm going for this" on which notice.
//// The server's encoder is checked against this decoder in vindor-server's
//// api_test.

import gleam/dynamic/decode
import gleam/option.{type Option}

pub type Post {
  Post(
    notice: String,
    handle: Option(String),
    /// The poster's business name, when they have published a profile.
    name: Option(String),
    offering: String,
    summary: String,
    mine: Bool,
  )
}

pub fn post_decoder() -> decode.Decoder(Post) {
  use notice <- decode.field("notice_id", decode.string)
  use handle <- decode.field("handle", decode.optional(decode.string))
  use name <- decode.field("name", decode.optional(decode.string))
  use offering <- decode.field("offering", decode.string)
  use summary <- decode.field("summary", decode.string)
  use mine <- decode.field("mine", decode.bool)
  decode.success(Post(notice:, handle:, name:, offering:, summary:, mine:))
}

/// The whole list, as GET /api/going sends it.
pub fn posts_decoder() -> decode.Decoder(List(Post)) {
  decode.at(["posts"], decode.list(post_decoder()))
}
