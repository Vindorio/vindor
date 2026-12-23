//// What /api/pursuits and /api/pursuits/:id send, as the Pursuits page reads
//// it. The server's encoders are checked against these decoders in
//// vindor-server's api_test.

import gleam/dynamic/decode
import gleam/json.{type Json}
import gleam/option.{type Option}
import vindor_core/api/wire.{number}

pub type Contract {
  Contract(
    id: String,
    title: String,
    agency: String,
    office: String,
    kind: String,
    naics: String,
    set_aside_label: String,
    state: String,
    deadline: String,
    link: String,
    excerpt: String,
  )
}

pub type Move {
  Move(stage: String, label: String)
}

pub type Pursuit {
  Pursuit(
    id: String,
    contract: Contract,
    stage: String,
    stage_label: String,
    closed: Bool,
    /// "prime", "sub", or "" while not set.
    role: String,
    partner: String,
    partner_secured: Bool,
    /// "yes", "no", or "" while not known.
    held_before: String,
    created_at: String,
    updated_at: String,
    /// Whole days to the deadline; negative once it has passed.
    days_left: Option(Int),
    moves: List(Move),
  )
}

pub type Event {
  Event(
    id: Int,
    at: String,
    kind: String,
    from: String,
    to: String,
    text: String,
  )
}

pub type Reading {
  Reading(
    at: String,
    /// "jev" or "rules".
    source: String,
    detail: String,
    route: String,
    route_label: String,
    route_probability: Float,
    fit: Int,
    fit_of: Int,
    fit_label: String,
    capacity: Int,
    capacity_of: Int,
    capacity_label: String,
    eligible: Float,
    partner: String,
  )
}

/// What the pursuit needs next (`vindor_core/pursuit_guide`).
pub type Guide {
  Guide(
    /// One next step, worked out by code from the stage and the checklist.
    next: String,
    items: List(Item),
    /// Who answered the questions: "jev", "rules", or "" before anyone did.
    source: String,
  )
}

/// One thing the notice asks for.
pub type Item {
  Item(
    id: String,
    text: String,
    /// "needed" (likely asked for) or "check" (read the notice to be sure).
    status: String,
    probability: Float,
    /// "jev" or "rules".
    source: String,
    why: String,
    /// The owner ticked it.
    done: Bool,
  )
}

pub type Detail {
  Detail(
    pursuit: Pursuit,
    events: List(Event),
    readings: List(Reading),
    guide: Guide,
  )
}

pub fn contract_decoder() -> decode.Decoder(Contract) {
  use id <- decode.field("id", decode.string)
  use title <- decode.field("title", decode.string)
  use agency <- decode.field("agency", decode.string)
  use office <- decode.field("office", decode.string)
  use kind <- decode.field("type", decode.string)
  use naics <- decode.field("naics", decode.string)
  use set_aside_label <- decode.field("set_aside_label", decode.string)
  use state <- decode.field("state", decode.string)
  use deadline <- decode.field("deadline", decode.string)
  use link <- decode.field("link", decode.string)
  use excerpt <- decode.optional_field("excerpt", "", decode.string)
  decode.success(Contract(
    id:,
    title:,
    agency:,
    office:,
    kind:,
    naics:,
    set_aside_label:,
    state:,
    deadline:,
    link:,
    excerpt:,
  ))
}

pub fn pursuit_decoder() -> decode.Decoder(Pursuit) {
  use id <- decode.field("id", decode.string)
  use contract <- decode.field("contract", contract_decoder())
  use stage <- decode.field("stage", decode.string)
  use stage_label <- decode.field("stage_label", decode.string)
  use closed <- decode.field("closed", decode.bool)
  use role <- decode.field("role", decode.string)
  use partner <- decode.field("partner", decode.string)
  use partner_secured <- decode.field("partner_secured", decode.bool)
  use held_before <- decode.field("held_before", decode.string)
  use created_at <- decode.field("created_at", decode.string)
  use updated_at <- decode.field("updated_at", decode.string)
  use days_left <- decode.field("days_left", decode.optional(decode.int))
  use moves <- decode.field(
    "moves",
    decode.list({
      use stage <- decode.field("stage", decode.string)
      use label <- decode.field("label", decode.string)
      decode.success(Move(stage:, label:))
    }),
  )
  decode.success(Pursuit(
    id:,
    contract:,
    stage:,
    stage_label:,
    closed:,
    role:,
    partner:,
    partner_secured:,
    held_before:,
    created_at:,
    updated_at:,
    days_left:,
    moves:,
  ))
}

pub fn detail_decoder() -> decode.Decoder(Detail) {
  use pursuit <- decode.field("pursuit", pursuit_decoder())
  use events <- decode.field(
    "events",
    decode.list({
      use id <- decode.field("id", decode.int)
      use at <- decode.field("at", decode.string)
      use kind <- decode.field("kind", decode.string)
      use from <- decode.field("from", decode.string)
      use to <- decode.field("to", decode.string)
      use text <- decode.field("text", decode.string)
      decode.success(Event(id:, at:, kind:, from:, to:, text:))
    }),
  )
  use readings <- decode.field(
    "readings",
    decode.list({
      use at <- decode.field("at", decode.string)
      use source <- decode.field("source", decode.string)
      use detail <- decode.field("detail", decode.string)
      use route <- decode.field("route", decode.string)
      use route_label <- decode.field("route_label", decode.string)
      use route_probability <- decode.field("route_probability", number())
      use fit <- decode.field("fit", decode.int)
      use fit_of <- decode.field("fit_of", decode.int)
      use fit_label <- decode.field("fit_label", decode.string)
      use capacity <- decode.field("capacity", decode.int)
      use capacity_of <- decode.field("capacity_of", decode.int)
      use capacity_label <- decode.field("capacity_label", decode.string)
      use eligible <- decode.field("eligible", number())
      use partner <- decode.field("partner", decode.string)
      decode.success(Reading(
        at:,
        source:,
        detail:,
        route:,
        route_label:,
        route_probability:,
        fit:,
        fit_of:,
        fit_label:,
        capacity:,
        capacity_of:,
        capacity_label:,
        eligible:,
        partner:,
      ))
    }),
  )
  use guide <- decode.field("guide", guide_decoder())
  decode.success(Detail(pursuit:, events:, readings:, guide:))
}

pub fn guide_decoder() -> decode.Decoder(Guide) {
  use next <- decode.field("next", decode.string)
  use items <- decode.field(
    "items",
    decode.list({
      use id <- decode.field("id", decode.string)
      use text <- decode.field("text", decode.string)
      use status <- decode.field("status", decode.string)
      use probability <- decode.field("probability", number())
      use source <- decode.field("source", decode.string)
      use why <- decode.field("why", decode.string)
      use done <- decode.field("done", decode.bool)
      decode.success(Item(
        id:,
        text:,
        status:,
        probability:,
        source:,
        why:,
        done:,
      ))
    }),
  )
  use source <- decode.field("source", decode.string)
  decode.success(Guide(next:, items:, source:))
}

pub fn guide_to_json(guide: Guide) -> Json {
  json.object([
    #("next", json.string(guide.next)),
    #(
      "items",
      json.array(guide.items, fn(item) {
        json.object([
          #("id", json.string(item.id)),
          #("text", json.string(item.text)),
          #("status", json.string(item.status)),
          #("probability", json.float(item.probability)),
          #("source", json.string(item.source)),
          #("why", json.string(item.why)),
          #("done", json.bool(item.done)),
        ])
      }),
    ),
    #("source", json.string(guide.source)),
  ])
}

// --- what the page sends -------------------------------------------------------

/// The body of PUT /api/pursuits/:id that moves a pursuit to another stage.
pub fn move_body(stage: String) -> Json {
  json.object([#("stage", json.string(stage))])
}

/// The body of PUT /api/pursuits/:id that saves what you know about it.
pub fn facts_body(p: Pursuit) -> Json {
  json.object([
    #("role", json.string(p.role)),
    #("partner", json.string(p.partner)),
    #("partner_secured", json.bool(p.partner_secured)),
    #("held_before", json.string(p.held_before)),
  ])
}

/// The body of POST /api/pursuits/:id/checklist that ticks or unticks an item.
pub fn checklist_body(item: String, done: Bool) -> Json {
  json.object([#("item", json.string(item)), #("done", json.bool(done))])
}
