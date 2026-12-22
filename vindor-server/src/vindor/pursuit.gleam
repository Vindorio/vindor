//// A pursuit: one notice you follow from the day you start tracking it to
//// its award result.
////
//// A pursuit has a stage, a few facts you fill in (your role, your partner,
//// whether you held this work before) and a history: every stage move, note
//// and reading is kept with its time. The first reading of the notice is
//// saved when tracking starts, so the result can be set beside it later.
////
//// The stages and the moves between them are a table in code (`moves`).
//// Nothing here asks a model what to do next.

import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/db
import vindor/matching/jev
import vindor/matching/matcher.{type Match}
import vindor_core/clock
import vindor_core/contract.{type Contract}

/// Whose pursuit this is. One person uses this copy, so it is a constant;
/// accounts will put a user here without rebuilding the tables.
pub const owner = "local"

pub type Stage {
  Tracking
  Pursuing
  BidReady
  Submitted
  Won
  Lost
  Passed
}

pub const stages = [Tracking, Pursuing, BidReady, Submitted, Won, Lost, Passed]

pub fn slug(stage: Stage) -> String {
  case stage {
    Tracking -> "tracking"
    Pursuing -> "pursuing"
    BidReady -> "bid_ready"
    Submitted -> "submitted"
    Won -> "won"
    Lost -> "lost"
    Passed -> "passed"
  }
}

pub fn label(stage: Stage) -> String {
  case stage {
    Tracking -> "Tracking"
    Pursuing -> "Pursuing"
    BidReady -> "Bid ready"
    Submitted -> "Submitted"
    Won -> "Won"
    Lost -> "Lost"
    Passed -> "Passed"
  }
}

pub fn parse(text: String) -> Result(Stage, Nil) {
  list.find(stages, fn(stage) { slug(stage) == text })
}

/// Where a pursuit may go from `from`. Forward one step, back one step to
/// fix a mistake, or out: Passed (no bid) from any stage where a bid has
/// not gone in. A result can be taken back to Submitted, and a passed
/// notice picked up again.
pub fn moves(from: Stage) -> List(Stage) {
  case from {
    Tracking -> [Pursuing, Passed]
    Pursuing -> [BidReady, Tracking, Passed]
    BidReady -> [Submitted, Pursuing, Passed]
    Submitted -> [Won, Lost, BidReady]
    Won -> [Submitted]
    Lost -> [Submitted]
    Passed -> [Tracking]
  }
}

/// A bid can still go in: these are the stages reminded about a deadline.
pub fn open(stage: Stage) -> Bool {
  case stage {
    Tracking | Pursuing | BidReady -> True
    Submitted | Won | Lost | Passed -> False
  }
}

/// The pursuit is over: won, lost or passed.
pub fn closed(stage: Stage) -> Bool {
  case stage {
    Won | Lost | Passed -> True
    Tracking | Pursuing | BidReady | Submitted -> False
  }
}

pub type Pursuit {
  Pursuit(
    contract: Contract,
    stage: Stage,
    /// "prime", "sub", or "" while not set.
    role: String,
    partner: String,
    partner_secured: Bool,
    /// "yes", "no", or "" while not known.
    held_before: String,
    reminded_7: Bool,
    reminded_2: Bool,
    created_at: String,
    updated_at: String,
  )
}

/// The facts a person fills in.
pub type Facts {
  Facts(
    role: String,
    partner: String,
    partner_secured: Bool,
    held_before: String,
  )
}

pub type Event {
  /// `kind` is "stage", "facts", "note" or "reading".
  Event(
    id: Int,
    at: String,
    kind: String,
    from: String,
    to: String,
    text: String,
  )
}

/// A saved reading of the notice for the profile, as the matcher gave it.
pub type Reading {
  Reading(
    id: Int,
    at: String,
    /// "jev" or "rules".
    source: String,
    /// The model's versioned name, or why the rules answered instead.
    detail: String,
    route: String,
    route_probability: Float,
    fit: Int,
    fit_label: String,
    capacity: Int,
    capacity_label: String,
    eligible: Float,
    partner: String,
    rank: Float,
    rules_route: String,
  )
}

pub type Refusal {
  NoSuchNotice
  NotTracked
  NotAllowed(from: Stage, to: Stage)
  Invalid(String)
}

pub fn describe(refusal: Refusal) -> String {
  case refusal {
    NoSuchNotice -> "There is no such notice."
    NotTracked -> "This notice is not tracked."
    NotAllowed(from:, to:) ->
      "A pursuit at "
      <> label(from)
      <> " cannot move to "
      <> label(to)
      <> ". From "
      <> label(from)
      <> " it can go to: "
      <> string.join(list.map(moves(from), label), ", ")
      <> "."
    Invalid(why) -> why
  }
}

// --- reading -----------------------------------------------------------------

type Row {
  Row(
    id: String,
    stage: String,
    role: String,
    partner: String,
    partner_secured: Bool,
    held_before: String,
    reminded_7: Bool,
    reminded_2: Bool,
    created_at: String,
    updated_at: String,
  )
}

const columns = "contract_id, stage, role, partner, partner_secured, held_before,
  reminded_7, reminded_2, created_at, updated_at"

fn row() -> decode.Decoder(Row) {
  use id <- decode.field(0, decode.string)
  use stage <- decode.field(1, decode.string)
  use role <- decode.field(2, decode.string)
  use partner <- decode.field(3, decode.string)
  use partner_secured <- decode.field(4, sqlight.decode_bool())
  use held_before <- decode.field(5, decode.string)
  use reminded_7 <- decode.field(6, sqlight.decode_bool())
  use reminded_2 <- decode.field(7, sqlight.decode_bool())
  use created_at <- decode.field(8, decode.string)
  use updated_at <- decode.field(9, decode.string)
  decode.success(Row(
    id:,
    stage:,
    role:,
    partner:,
    partner_secured:,
    held_before:,
    reminded_7:,
    reminded_2:,
    created_at:,
    updated_at:,
  ))
}

fn with_contracts(conn: Connection, rows: List(Row)) -> List(Pursuit) {
  let contracts =
    db.contracts_by_ids(conn, list.map(rows, fn(r) { r.id }))
    |> list.map(fn(c) { #(c.id, c) })
    |> dict.from_list
  list.filter_map(rows, fn(r) {
    use contract <- result.map(dict.get(contracts, r.id))
    Pursuit(
      contract:,
      stage: parse(r.stage) |> result.unwrap(Tracking),
      role: r.role,
      partner: r.partner,
      partner_secured: r.partner_secured,
      held_before: r.held_before,
      reminded_7: r.reminded_7,
      reminded_2: r.reminded_2,
      created_at: r.created_at,
      updated_at: r.updated_at,
    )
  })
}

/// Every pursuit, the one touched last first.
pub fn all(conn: Connection) -> List(Pursuit) {
  sqlight.query("select " <> columns <> " from pursuits where owner = ?
     order by updated_at desc, contract_id", on: conn, with: [
    sqlight.text(owner),
  ], expecting: row())
  |> result.unwrap([])
  |> with_contracts(conn, _)
}

/// The ids of every tracked notice, whatever its stage.
pub fn ids(conn: Connection) -> List(String) {
  sqlight.query(
    "select contract_id from pursuits where owner = ? order by created_at",
    on: conn,
    with: [sqlight.text(owner)],
    expecting: decode.at([0], decode.string),
  )
  |> result.unwrap([])
}

pub fn get(conn: Connection, id: String) -> Result(Pursuit, Nil) {
  sqlight.query("select " <> columns <> " from pursuits
     where owner = ? and contract_id = ?", on: conn, with: [
    sqlight.text(owner),
    sqlight.text(id),
  ], expecting: row())
  |> result.unwrap([])
  |> with_contracts(conn, _)
  |> list.first
}

/// The history of a pursuit, newest first.
pub fn events(conn: Connection, id: String) -> List(Event) {
  sqlight.query(
    "select id, at, kind, from_stage, to_stage, text from pursuit_events
     where owner = ? and contract_id = ? order by id desc",
    on: conn,
    with: [sqlight.text(owner), sqlight.text(id)],
    expecting: {
      use id <- decode.field(0, decode.int)
      use at <- decode.field(1, decode.string)
      use kind <- decode.field(2, decode.string)
      use from <- decode.field(3, decode.string)
      use to <- decode.field(4, decode.string)
      use text <- decode.field(5, decode.string)
      decode.success(Event(id:, at:, kind:, from:, to:, text:))
    },
  )
  |> result.unwrap([])
}

/// The saved readings of a pursuit, newest first.
pub fn readings(conn: Connection, id: String) -> List(Reading) {
  sqlight.query(
    "select id, at, source, detail, route, route_probability, fit, fit_label,
       capacity, capacity_label, eligible, partner, rank, rules_route
     from evaluations where owner = ? and contract_id = ? order by id desc",
    on: conn,
    with: [sqlight.text(owner), sqlight.text(id)],
    expecting: {
      use id <- decode.field(0, decode.int)
      use at <- decode.field(1, decode.string)
      use source <- decode.field(2, decode.string)
      use detail <- decode.field(3, decode.string)
      use route <- decode.field(4, decode.string)
      use route_probability <- decode.field(5, number())
      use fit <- decode.field(6, decode.int)
      use fit_label <- decode.field(7, decode.string)
      use capacity <- decode.field(8, decode.int)
      use capacity_label <- decode.field(9, decode.string)
      use eligible <- decode.field(10, number())
      use partner <- decode.field(11, decode.string)
      use rank <- decode.field(12, number())
      use rules_route <- decode.field(13, decode.string)
      decode.success(Reading(
        id:,
        at:,
        source:,
        detail:,
        route:,
        route_probability:,
        fit:,
        fit_label:,
        capacity:,
        capacity_label:,
        eligible:,
        partner:,
        rank:,
        rules_route:,
      ))
    },
  )
  |> result.unwrap([])
}

/// SQLite hands back a whole number stored in a real column as an integer.
fn number() -> decode.Decoder(Float) {
  decode.one_of(decode.float, [decode.map(decode.int, int.to_float)])
}

// --- writing -----------------------------------------------------------------

fn add_event(
  conn: Connection,
  id: String,
  now: String,
  kind: String,
  from: String,
  to: String,
  text: String,
) -> Nil {
  let _ =
    sqlight.query(
      "insert into pursuit_events
         (owner, contract_id, at, kind, from_stage, to_stage, text)
       values (?, ?, ?, ?, ?, ?, ?)",
      on: conn,
      with: [
        sqlight.text(owner),
        sqlight.text(id),
        sqlight.text(now),
        sqlight.text(kind),
        sqlight.text(from),
        sqlight.text(to),
        sqlight.text(text),
      ],
      expecting: decode.success(Nil),
    )
  Nil
}

fn touch(conn: Connection, id: String, now: String) -> Nil {
  let _ =
    sqlight.query(
      "update pursuits set updated_at = ? where owner = ? and contract_id = ?",
      on: conn,
      with: [sqlight.text(now), sqlight.text(owner), sqlight.text(id)],
      expecting: decode.success(Nil),
    )
  Nil
}

/// Start tracking a notice. Tracking one that is already tracked changes
/// nothing. Returns the pursuit and whether it is new.
pub fn track(
  conn: Connection,
  id: String,
  now: String,
) -> Result(#(Pursuit, Bool), Refusal) {
  case get(conn, id), db.contracts_by_ids(conn, [id]) {
    Ok(pursuit), _ -> Ok(#(pursuit, False))
    Error(Nil), [] -> Error(NoSuchNotice)
    Error(Nil), _ -> {
      {
        use <- db.transaction(conn)
        let _ =
          sqlight.query(
            "insert into pursuits
               (owner, contract_id, stage, created_at, updated_at)
             values (?, ?, ?, ?, ?)",
            on: conn,
            with: [
              sqlight.text(owner),
              sqlight.text(id),
              sqlight.text(slug(Tracking)),
              sqlight.text(now),
              sqlight.text(now),
            ],
            expecting: decode.success(Nil),
          )
        add_event(conn, id, now, "stage", "", slug(Tracking), "")
      }
      get(conn, id)
      |> result.map(fn(pursuit) { #(pursuit, True) })
      |> result.replace_error(NoSuchNotice)
    }
  }
}

/// Stop tracking. Only a pursuit still at Tracking can be dropped: once it
/// has moved on, Passed is the way out, so the history is kept.
pub fn untrack(conn: Connection, id: String) -> Result(Nil, Refusal) {
  use pursuit <- result.try(get(conn, id) |> result.replace_error(NotTracked))
  case pursuit.stage {
    Tracking -> {
      use <- db.transaction(conn)
      list.each(["pursuits", "pursuit_events", "evaluations"], fn(table) {
        sqlight.query(
          "delete from " <> table <> " where owner = ? and contract_id = ?",
          on: conn,
          with: [sqlight.text(owner), sqlight.text(id)],
          expecting: decode.success(Nil),
        )
      })
      Ok(Nil)
    }
    stage ->
      Error(Invalid(
        "A pursuit at "
        <> label(stage)
        <> " keeps its history. Move it to Passed instead.",
      ))
  }
}

/// Move a pursuit to another stage, if the table allows it.
pub fn move(
  conn: Connection,
  id: String,
  to: Stage,
  now: String,
) -> Result(Pursuit, Refusal) {
  use pursuit <- result.try(get(conn, id) |> result.replace_error(NotTracked))
  case list.contains(moves(pursuit.stage), to) {
    False -> Error(NotAllowed(pursuit.stage, to))
    True -> {
      {
        use <- db.transaction(conn)
        let _ =
          sqlight.query(
            "update pursuits set stage = ?, updated_at = ?
             where owner = ? and contract_id = ?",
            on: conn,
            with: [
              sqlight.text(slug(to)),
              sqlight.text(now),
              sqlight.text(owner),
              sqlight.text(id),
            ],
            expecting: decode.success(Nil),
          )
        add_event(conn, id, now, "stage", slug(pursuit.stage), slug(to), "")
      }
      Ok(Pursuit(..pursuit, stage: to, updated_at: now))
    }
  }
}

/// Save the facts a person filled in. Each fact that changed is written to
/// the history; saving the same facts again writes nothing.
pub fn set_facts(
  conn: Connection,
  id: String,
  facts: Facts,
  now: String,
) -> Result(Pursuit, Refusal) {
  use pursuit <- result.try(get(conn, id) |> result.replace_error(NotTracked))
  let partner = string.trim(facts.partner)
  let secured = facts.partner_secured && partner != ""
  use _ <- result.try(case facts.role {
    "" | "prime" | "sub" -> Ok(Nil)
    _ -> Error(Invalid("A role is prime, sub, or empty."))
  })
  use _ <- result.try(case facts.held_before {
    "" | "yes" | "no" -> Ok(Nil)
    _ -> Error(Invalid("Held before is yes, no, or empty."))
  })
  use _ <- result.try(case string.length(partner) > 200 {
    True -> Error(Invalid("A partner's name is at most 200 characters."))
    False -> Ok(Nil)
  })
  let changes =
    [
      #(pursuit.role != facts.role, case facts.role {
        "prime" -> "Role: prime contractor."
        "sub" -> "Role: subcontractor."
        _ -> "Role: not set."
      }),
      #(
        pursuit.partner != partner || pursuit.partner_secured != secured,
        case partner, secured {
          "", _ -> "Partner: none."
          name, True -> "Partner: " <> name <> ", secured."
          name, False -> "Partner: " <> name <> ", not secured yet."
        },
      ),
      #(pursuit.held_before != facts.held_before, case facts.held_before {
        "yes" -> "Held this work before: yes."
        "no" -> "Held this work before: no."
        _ -> "Held this work before: not known."
      }),
    ]
    |> list.filter(fn(change) { change.0 })
    |> list.map(fn(change) { change.1 })
  case changes {
    [] -> Ok(pursuit)
    _ -> {
      {
        use <- db.transaction(conn)
        let _ =
          sqlight.query(
            "update pursuits set role = ?, partner = ?, partner_secured = ?,
               held_before = ?, updated_at = ?
             where owner = ? and contract_id = ?",
            on: conn,
            with: [
              sqlight.text(facts.role),
              sqlight.text(partner),
              sqlight.bool(secured),
              sqlight.text(facts.held_before),
              sqlight.text(now),
              sqlight.text(owner),
              sqlight.text(id),
            ],
            expecting: decode.success(Nil),
          )
        add_event(conn, id, now, "facts", "", "", string.join(changes, " "))
      }
      Ok(
        Pursuit(
          ..pursuit,
          role: facts.role,
          partner:,
          partner_secured: secured,
          held_before: facts.held_before,
          updated_at: now,
        ),
      )
    }
  }
}

/// Add a note to the history.
pub fn note(
  conn: Connection,
  id: String,
  text: String,
  now: String,
) -> Result(Nil, Refusal) {
  use _ <- result.try(get(conn, id) |> result.replace_error(NotTracked))
  case string.trim(text) {
    "" -> Error(Invalid("A note needs some text."))
    text ->
      case string.length(text) > 4000 {
        True -> Error(Invalid("A note is at most 4,000 characters."))
        False -> {
          use <- db.transaction(conn)
          add_event(conn, id, now, "note", "", "", text)
          touch(conn, id, now)
          Ok(Nil)
        }
      }
  }
}

/// A reminder went out: 2 for the two-day one (which also settles the
/// seven-day one), anything else for the seven-day one.
pub fn mark_reminded(conn: Connection, id: String, which: Int) -> Nil {
  let _ =
    sqlight.query(
      case which {
        2 ->
          "update pursuits set reminded_2 = 1, reminded_7 = 1
           where owner = ? and contract_id = ?"
        _ ->
          "update pursuits set reminded_7 = 1
           where owner = ? and contract_id = ?"
      },
      on: conn,
      with: [sqlight.text(owner), sqlight.text(id)],
      expecting: decode.success(Nil),
    )
  Nil
}

// --- the saved reading ---------------------------------------------------------

pub fn route_label(route: String) -> String {
  case route {
    "prime" -> "Bid as prime"
    "team" -> "Team up"
    _ -> "Pass"
  }
}

/// What a match says, in the shape that is stored. Jev's answer and the
/// rules' answer are kept apart: `source` says which one this is.
pub fn reading_of(m: Match, now: String) -> Reading {
  let #(source, detail) = case m.source {
    matcher.FromJev(model) -> #("jev", model)
    matcher.FromRules(why) -> #("rules", why)
  }
  let route = matcher.route_of(m)
  let level = fn(levels: List(String), at: Int) {
    list.drop(levels, at) |> list.first |> result.unwrap("")
  }
  let fit = matcher.likeliest(m.fit)
  let capacity = matcher.likeliest(m.capacity)
  Reading(
    id: 0,
    at: now,
    source:,
    detail:,
    route:,
    route_probability: case m.route {
      jev.ChoiceAnswer(choice:, confidence:, probabilities:) ->
        dict.get(probabilities, choice) |> result.unwrap(confidence)
      _ -> 0.0
    },
    fit:,
    fit_label: level(matcher.fit_levels, fit),
    capacity:,
    capacity_label: level(matcher.capacity_levels, capacity),
    eligible: m.eligible,
    partner: case m.partner {
      option.Some(#(partner, _)) -> partner.name
      option.None -> ""
    },
    rank: m.rank,
    rules_route: m.rules_route,
  )
}

/// Keep a reading with the pursuit and note it in the history.
pub fn save_reading(
  conn: Connection,
  id: String,
  reading: Reading,
) -> Result(Nil, Refusal) {
  use _ <- result.try(get(conn, id) |> result.replace_error(NotTracked))
  use <- db.transaction(conn)
  let _ =
    sqlight.query(
      "insert into evaluations
         (owner, contract_id, at, source, detail, route, route_probability,
          fit, fit_label, capacity, capacity_label, eligible, partner, rank,
          rules_route)
       values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
      on: conn,
      with: [
        sqlight.text(owner),
        sqlight.text(id),
        sqlight.text(reading.at),
        sqlight.text(reading.source),
        sqlight.text(reading.detail),
        sqlight.text(reading.route),
        sqlight.float(reading.route_probability),
        sqlight.int(reading.fit),
        sqlight.text(reading.fit_label),
        sqlight.int(reading.capacity),
        sqlight.text(reading.capacity_label),
        sqlight.float(reading.eligible),
        sqlight.text(reading.partner),
        sqlight.float(reading.rank),
        sqlight.text(reading.rules_route),
      ],
      expecting: decode.success(Nil),
    )
  add_event(conn, id, reading.at, "reading", "", "", case reading.source {
    "jev" ->
      "Jev ("
      <> reading.detail
      <> ") read this notice as: "
      <> route_label(reading.route)
      <> ", "
      <> percent(reading.route_probability)
      <> "."
    _ ->
      "The rules read this notice as: "
      <> route_label(reading.route)
      <> ". Jev was not asked: "
      <> reading.detail
      <> "."
  })
  Ok(Nil)
}

fn percent(p: Float) -> String {
  int.to_string(float.round(p *. 100.0)) <> "%"
}

// --- JSON --------------------------------------------------------------------

pub fn to_json(p: Pursuit, today: String) -> Json {
  json.object([
    #("id", json.string(p.contract.id)),
    #("contract", db.contract_to_json(p.contract)),
    #("stage", json.string(slug(p.stage))),
    #("stage_label", json.string(label(p.stage))),
    #("closed", json.bool(closed(p.stage))),
    #("role", json.string(p.role)),
    #("partner", json.string(p.partner)),
    #("partner_secured", json.bool(p.partner_secured)),
    #("held_before", json.string(p.held_before)),
    #("created_at", json.string(p.created_at)),
    #("updated_at", json.string(p.updated_at)),
    #("days_left", case clock.days_until(today, p.contract.deadline) {
      Ok(days) -> json.int(days)
      Error(Nil) -> json.null()
    }),
    #(
      "moves",
      json.array(moves(p.stage), fn(stage) {
        json.object([
          #("stage", json.string(slug(stage))),
          #("label", json.string(label(stage))),
        ])
      }),
    ),
  ])
}

pub fn event_to_json(e: Event) -> Json {
  let named = fn(stage: String) {
    parse(stage) |> result.map(label) |> result.unwrap("")
  }
  json.object([
    #("id", json.int(e.id)),
    #("at", json.string(e.at)),
    #("kind", json.string(e.kind)),
    #("from", json.string(named(e.from))),
    #("to", json.string(named(e.to))),
    #("text", json.string(e.text)),
  ])
}

pub fn reading_to_json(r: Reading) -> Json {
  json.object([
    #("id", json.int(r.id)),
    #("at", json.string(r.at)),
    #("source", json.string(r.source)),
    #("detail", json.string(r.detail)),
    #("route", json.string(r.route)),
    #("route_label", json.string(route_label(r.route))),
    #("route_probability", json.float(r.route_probability)),
    #("fit", json.int(r.fit)),
    #("fit_of", json.int(list.length(matcher.fit_levels) - 1)),
    #("fit_label", json.string(r.fit_label)),
    #("capacity", json.int(r.capacity)),
    #("capacity_of", json.int(list.length(matcher.capacity_levels) - 1)),
    #("capacity_label", json.string(r.capacity_label)),
    #("eligible", json.float(r.eligible)),
    #("partner", json.string(r.partner)),
    #("rank", json.float(r.rank)),
    #("rules_route", json.string(route_label(r.rules_route))),
  ])
}

/// One pursuit with its history and its readings: what the workspace shows.
pub fn detail_json(conn: Connection, p: Pursuit, today: String) -> Json {
  json.object([
    #("pursuit", to_json(p, today)),
    #("events", json.array(events(conn, p.contract.id), event_to_json)),
    #("readings", json.array(readings(conn, p.contract.id), reading_to_json)),
  ])
}
