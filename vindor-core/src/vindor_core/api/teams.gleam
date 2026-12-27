//// What GET /api/notices/:id/teams and GET /api/me/teams send: the teams
//// forming on a notice, or the ones the signed-in member leads or is
//// listed on, each with its roster and the viewer's own place on it. The
//// server's encoder is checked against this decoder in vindor-server's
//// api_test.

import gleam/dynamic/decode
import gleam/option.{type Option}

/// A team's lead: who they are, and the role they named for themself
/// (`leadRole`), when they gave one.
pub type Lead {
  Lead(
    did: String,
    handle: Option(String),
    name: Option(String),
    role: Option(String),
  )
}

/// One member the lead listed, and their state: "confirmed" or "invited"
/// (`vindor/atproto/board`'s `RosterState`).
pub type Member {
  Member(
    did: String,
    handle: Option(String),
    name: Option(String),
    role: String,
    state: String,
  )
}

pub type Team {
  Team(
    uri: String,
    lead: Lead,
    name: String,
    status: String,
    members: List(Member),
    mine: Bool,
    /// The signed-in viewer's own place on this team: "lead", "confirmed",
    /// "invited", or absent when they are neither the lead nor listed.
    my_state: Option(String),
  )
}

pub fn lead_decoder() -> decode.Decoder(Lead) {
  use did <- decode.field("did", decode.string)
  use handle <- decode.field("handle", decode.optional(decode.string))
  use name <- decode.field("name", decode.optional(decode.string))
  use role <- decode.field("role", decode.optional(decode.string))
  decode.success(Lead(did:, handle:, name:, role:))
}

pub fn member_decoder() -> decode.Decoder(Member) {
  use did <- decode.field("did", decode.string)
  use handle <- decode.field("handle", decode.optional(decode.string))
  use name <- decode.field("name", decode.optional(decode.string))
  use role <- decode.field("role", decode.string)
  use state <- decode.field("state", decode.string)
  decode.success(Member(did:, handle:, name:, role:, state:))
}

pub fn team_decoder() -> decode.Decoder(Team) {
  use uri <- decode.field("uri", decode.string)
  use lead <- decode.field("lead", lead_decoder())
  use name <- decode.field("name", decode.string)
  use status <- decode.field("status", decode.string)
  use members <- decode.field("members", decode.list(member_decoder()))
  use mine <- decode.field("mine", decode.bool)
  use my_state <- decode.field("my_state", decode.optional(decode.string))
  decode.success(Team(uri:, lead:, name:, status:, members:, mine:, my_state:))
}

/// The whole list, as GET /api/notices/:id/teams and GET /api/me/teams
/// send it.
pub fn teams_decoder() -> decode.Decoder(List(Team)) {
  decode.at(["teams"], decode.list(team_decoder()))
}
