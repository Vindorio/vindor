//// Pursuits: the notices you follow, from tracking to the award result.
////
//// - `/pursuits` lists them by stage.
//// - `/pursuits/<id>` is the workspace for one: its stage and the moves on
////   offer, the facts you fill in, the reading saved when tracking started,
////   and the history.
////
//// The server decides which moves are allowed and says so in `moves`; this
//// page only draws them.

import gleam/dynamic/decode
import gleam/http
import gleam/http/request
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import lustre/attribute.{class}
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import modem
import remote.{type Remote, Failed, Loaded, Loading, NotAsked, describe}
import rsvp
import ui/kit.{badge, panel, pct, tile}

// --- model ------------------------------------------------------------------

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

pub type Detail {
  Detail(pursuit: Pursuit, events: List(Event), readings: List(Reading))
}

pub type Model {
  Model(
    list: Remote(List(Pursuit)),
    detail: Remote(Detail),
    /// The partner's name as typed, before it is saved.
    partner: String,
    note: String,
    /// Why the last change was refused, in the server's words.
    problem: String,
    /// A change is on its way to the server.
    busy: Bool,
  )
}

pub fn init() -> Model {
  Model(
    list: NotAsked,
    detail: NotAsked,
    partner: "",
    note: "",
    problem: "",
    busy: False,
  )
}

/// Load the list (`None`) or one pursuit. The list is fetched on every
/// visit: a notice may have been tracked from another screen since.
pub fn enter(model: Model, id: Option(String)) -> #(Model, Effect(Msg)) {
  case id {
    None -> #(
      Model(
        ..model,
        list: case model.list {
          Loaded(known) -> Loaded(known)
          _ -> Loading
        },
        problem: "",
      ),
      rsvp.get(
        "/api/pursuits",
        rsvp.expect_json(
          decode.at(["pursuits"], decode.list(pursuit_decoder())),
          ApiReturnedList,
        ),
      ),
    )
    Some(id) -> #(
      Model(..model, detail: Loading, partner: "", note: "", problem: ""),
      rsvp.get(
        "/api/pursuits/" <> id,
        rsvp.expect_json(detail_decoder(), ApiReturnedDetail),
      ),
    )
  }
}

// --- update -----------------------------------------------------------------

pub type Msg {
  ApiReturnedList(Result(List(Pursuit), rsvp.Error(String)))
  ApiReturnedDetail(Result(Detail, rsvp.Error(String)))
  /// The server's answer to a change: the pursuit as it is now.
  ApiChanged(Result(Detail, rsvp.Error(String)))
  UserClickedMove(String)
  UserPickedRole(String)
  UserPickedHeld(String)
  UserTypedPartner(String)
  UserPressedKeyInPartner(String)
  UserToggledSecured(Bool)
  UserClickedSavePartner
  UserTypedNote(String)
  UserClickedAddNote
  UserClickedStopTracking
  ApiUntracked(String, Result(Nil, rsvp.Error(String)))
}

/// The id of the notice a message says is no longer tracked, so the other
/// screens can show its Track button again.
pub fn untracked(msg: Msg) -> Option(String) {
  case msg {
    ApiUntracked(id, Ok(Nil)) -> Some(id)
    _ -> None
  }
}

pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ApiReturnedList(Ok(found)) -> #(
      Model(..model, list: Loaded(found)),
      effect.none(),
    )
    ApiReturnedList(Error(e)) -> #(
      Model(..model, list: Failed(describe(e))),
      effect.none(),
    )
    ApiReturnedDetail(Ok(detail)) -> #(
      Model(..model, detail: Loaded(detail), partner: detail.pursuit.partner),
      effect.none(),
    )
    ApiReturnedDetail(Error(e)) -> #(
      Model(..model, detail: Failed(problem_of(e))),
      effect.none(),
    )
    ApiChanged(Ok(detail)) -> #(
      Model(
        ..model,
        detail: Loaded(detail),
        partner: detail.pursuit.partner,
        problem: "",
        busy: False,
      ),
      effect.none(),
    )
    ApiChanged(Error(e)) -> #(
      Model(..model, problem: problem_of(e), busy: False),
      effect.none(),
    )
    UserClickedMove(stage) ->
      change(model, fn(p) {
        put(p.id, json.object([#("stage", json.string(stage))]))
      })
    UserPickedRole(role) ->
      change(model, fn(p) { put_facts(Pursuit(..p, role:)) })
    UserPickedHeld(held_before) ->
      change(model, fn(p) { put_facts(Pursuit(..p, held_before:)) })
    UserTypedPartner(partner) -> #(Model(..model, partner:), effect.none())
    UserPressedKeyInPartner("Enter") -> save_partner(model)
    UserPressedKeyInPartner(_) -> #(model, effect.none())
    UserClickedSavePartner -> save_partner(model)
    UserToggledSecured(partner_secured) ->
      change(model, fn(p) {
        put_facts(Pursuit(..p, partner: model.partner, partner_secured:))
      })
    UserTypedNote(note) -> #(Model(..model, note:), effect.none())
    UserClickedAddNote ->
      case string.trim(model.note) {
        "" -> #(model, effect.none())
        text -> {
          let #(model, sending) =
            change(model, fn(p) {
              rsvp.post(
                "/api/pursuits/" <> p.id <> "/notes",
                json.object([#("text", json.string(text))]),
                rsvp.expect_json(detail_decoder(), ApiChanged),
              )
            })
          #(Model(..model, note: ""), sending)
        }
      }
    UserClickedStopTracking ->
      change(model, fn(p) {
        send(
          http.Delete,
          "/api/pursuits/" <> p.id,
          "",
          rsvp.expect_ok_response(fn(answer) {
            ApiUntracked(p.id, result.replace(answer, Nil))
          }),
        )
      })
    ApiUntracked(_, Ok(Nil)) -> #(
      Model(..model, detail: NotAsked, busy: False),
      modem.push("/pursuits", None, None),
    )
    ApiUntracked(_, Error(e)) -> #(
      Model(..model, problem: problem_of(e), busy: False),
      effect.none(),
    )
  }
}

/// Send a change for the pursuit on screen, if there is one.
fn change(
  model: Model,
  sending: fn(Pursuit) -> Effect(Msg),
) -> #(Model, Effect(Msg)) {
  case model.detail {
    Loaded(detail) -> #(
      Model(..model, busy: True, problem: ""),
      sending(detail.pursuit),
    )
    _ -> #(model, effect.none())
  }
}

fn save_partner(model: Model) -> #(Model, Effect(Msg)) {
  change(model, fn(p) {
    let partner = string.trim(model.partner)
    put_facts(
      Pursuit(
        ..p,
        partner:,
        // A new name has not been secured yet.
          partner_secured: p.partner_secured && partner == p.partner,
      ),
    )
  })
}

fn put_facts(p: Pursuit) -> Effect(Msg) {
  put(
    p.id,
    json.object([
      #("role", json.string(p.role)),
      #("partner", json.string(p.partner)),
      #("partner_secured", json.bool(p.partner_secured)),
      #("held_before", json.string(p.held_before)),
    ]),
  )
}

fn put(id: String, body: json.Json) -> Effect(Msg) {
  send(
    http.Put,
    "/api/pursuits/" <> id,
    json.to_string(body),
    rsvp.expect_json(detail_decoder(), ApiChanged),
  )
}

fn send(
  method: http.Method,
  path: String,
  body: String,
  handler: rsvp.Handler(String, Msg),
) -> Effect(Msg) {
  case rsvp.parse_relative_uri(path) |> result.try(request.from_uri) {
    Ok(req) ->
      req
      |> request.set_method(method)
      |> request.set_header("content-type", "application/json")
      |> request.set_body(body)
      |> rsvp.send(handler)
    Error(Nil) -> effect.none()
  }
}

/// The server explains a refusal in `error`; show that sentence, not the
/// status code around it.
fn problem_of(e: rsvp.Error(String)) -> String {
  case e {
    rsvp.HttpError(response) ->
      json.parse(response.body, decode.at(["error"], decode.string))
      |> result.unwrap(describe(e))
    _ -> describe(e)
  }
}

// --- decoders ---------------------------------------------------------------

fn number() -> decode.Decoder(Float) {
  decode.one_of(decode.float, [decode.int |> decode.map(int.to_float)])
}

fn contract_decoder() -> decode.Decoder(Contract) {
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

fn pursuit_decoder() -> decode.Decoder(Pursuit) {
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

fn detail_decoder() -> decode.Decoder(Detail) {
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
  decode.success(Detail(pursuit:, events:, readings:))
}

// --- words ------------------------------------------------------------------

/// How far the deadline is, in words.
pub fn days_text(days: Option(Int)) -> String {
  case days {
    None -> "No deadline on record"
    Some(0) -> "Closes today"
    Some(1) -> "Closes tomorrow"
    Some(-1) -> "Closed yesterday"
    Some(d) if d > 1 -> "Closes in " <> int.to_string(d) <> " days"
    Some(d) -> "Closed " <> int.to_string(-d) <> " days ago"
  }
}

/// A stored time, as a date and a minute where the reader is.
@external(javascript, "../client_ffi.mjs", "local_moment")
fn when(at: String) -> String

/// Where a stage sits on the way from tracking to a result.
fn order(stage: String) -> Int {
  case stage {
    "tracking" -> 0
    "pursuing" -> 1
    "bid_ready" -> 2
    "submitted" -> 3
    "won" | "lost" -> 4
    _ -> 9
  }
}

/// What a move's button says, and whether it is the way forward.
pub fn move_label(from: String, to: Move) -> #(String, Bool) {
  case from, to.stage {
    _, "passed" -> #("Pass (no bid)", False)
    _, "won" -> #("Won", True)
    _, "lost" -> #("Lost", True)
    "passed", _ -> #("Pick it up again", True)
    "won", _ | "lost", _ -> #("Take the result back", False)
    _, _ ->
      case order(to.stage) > order(from) {
        True -> #("Move to " <> to.label, True)
        False -> #("Back to " <> to.label, False)
      }
  }
}

// --- view -------------------------------------------------------------------

pub fn view(model: Model, id: Option(String)) -> Element(Msg) {
  case id {
    None -> list_view(model)
    Some(_) -> workspace(model)
  }
}

fn list_view(model: Model) -> Element(Msg) {
  html.main([class("pursuits")], [
    html.div([class("page-head")], [
      html.h1([], [html.text("Pursuits")]),
      html.p([class("lede")], [
        html.text(
          "The notices you follow, from the day you start tracking to the award result.",
        ),
      ]),
    ]),
    case model.list {
      NotAsked | Loading -> html.p([class("muted")], [html.text("Loading…")])
      Failed(why) -> html.p([class("error")], [html.text(why)])
      Loaded([]) ->
        html.div([class("callout")], [
          html.strong([], [html.text("Nothing tracked yet.")]),
          html.p([], [
            html.text("Press Track on a notice in "),
            html.a([attribute.href("/")], [html.text("Matches")]),
            html.text(" or "),
            html.a([attribute.href("/search")], [html.text("Search")]),
            html.text(
              ". It shows up here, and the alert email reminds you 7 days and 2 days before it closes.",
            ),
          ]),
        ])
      Loaded(found) -> {
        let at = fn(stages: List(String)) {
          list.filter(found, fn(p) { list.contains(stages, p.stage) })
        }
        let count = fn(stages) { int.to_string(list.length(at(stages))) }
        html.div([], [
          html.div([class("tiles")], [
            tile(
              "In progress",
              count(["tracking", "pursuing", "bid_ready"]),
              "a bid can still go in",
            ),
            tile("Submitted", count(["submitted"]), "waiting for the award"),
            tile("Won", count(["won"]), ""),
            tile("Lost", count(["lost"]), ""),
            tile("Passed", count(["passed"]), "no bid"),
          ]),
          element.fragment(
            [
              #("Tracking", ["tracking"]),
              #("Pursuing", ["pursuing"]),
              #("Bid ready", ["bid_ready"]),
              #("Submitted", ["submitted"]),
              #("Finished", ["won", "lost", "passed"]),
            ]
            |> list.filter_map(fn(group) {
              case at(group.1) {
                [] -> Error(Nil)
                rows -> Ok(stage_group(group.0, rows))
              }
            }),
          ),
        ])
      }
    },
  ])
}

fn stage_group(title: String, rows: List(Pursuit)) -> Element(Msg) {
  html.section([class("stage-group")], [
    html.h2([], [
      html.text(title),
      html.span([class("count")], [html.text(int.to_string(list.length(rows)))]),
    ]),
    html.div([class("cards")], list.map(rows, pursuit_row)),
  ])
}

fn pursuit_row(p: Pursuit) -> Element(Msg) {
  let c = p.contract
  html.a(
    [
      attribute.href("/pursuits/" <> p.id),
      attribute.classes([#("card", True), #("pursuit-row", True)]),
    ],
    [
      html.div([class("bar")], [
        stage_badge(p),
        html.span([class("spacer")], []),
        html.span([class("muted small")], [
          html.text(case p.closed || p.stage == "submitted" {
            True -> "Due " <> c.deadline
            False -> days_text(p.days_left) <> " · " <> c.deadline
          }),
        ]),
      ]),
      html.h3([], [html.text(c.title)]),
      html.p([class("muted small")], [
        html.text(
          [c.agency, c.kind, "NAICS " <> c.naics, c.set_aside_label, c.state]
          |> list.filter(fn(s) { s != "" && s != "None" && s != "NAICS " })
          |> string.join(" · "),
        ),
      ]),
      html.p([class("small facts-line")], [html.text(facts_line(p))]),
    ],
  )
}

fn stage_badge(p: Pursuit) -> Element(Msg) {
  case p.stage {
    "won" -> badge("good", "✓", "Won")
    "lost" -> badge("bad", "×", "Lost")
    "passed" -> badge("quiet", "", "Passed")
    "submitted" -> badge("info", "→", "Submitted")
    _ -> badge("info", "", p.stage_label)
  }
}

/// The facts in one line, for the list.
fn facts_line(p: Pursuit) -> String {
  [
    case p.role {
      "prime" -> "You as prime"
      "sub" -> "You as subcontractor"
      _ -> "Role not set"
    },
    case p.partner, p.partner_secured {
      "", _ -> "no partner named"
      name, True -> name <> " secured"
      name, False -> name <> " not secured yet"
    },
    case p.held_before {
      "yes" -> "you held this work before"
      "no" -> "new work for you"
      _ -> ""
    },
  ]
  |> list.filter(fn(s) { s != "" })
  |> string.join(" · ")
}

fn workspace(model: Model) -> Element(Msg) {
  html.main([class("pursuits")], [
    html.p([class("crumb")], [
      html.a([attribute.href("/pursuits")], [html.text("Pursuits")]),
      html.span([class("sep")], [html.text("/")]),
      html.text(case model.detail {
        Loaded(d) -> d.pursuit.stage_label
        _ -> "…"
      }),
    ]),
    case model.detail {
      NotAsked | Loading -> html.p([class("muted")], [html.text("Loading…")])
      Failed(why) ->
        html.div([class("callout")], [
          html.strong([], [html.text(why)]),
          html.p([], [
            html.a([attribute.href("/pursuits")], [
              html.text("Back to your pursuits"),
            ]),
          ]),
        ])
      Loaded(detail) -> {
        let p = detail.pursuit
        let c = p.contract
        html.div([], [
          html.div([class("page-head")], [
            html.h1([], [html.text(c.title)]),
            html.p([class("muted")], [
              html.text(
                [
                  c.agency,
                  c.office,
                  c.kind,
                  "NAICS " <> c.naics,
                  c.set_aside_label,
                  c.state,
                ]
                |> list.filter(fn(s) { s != "" && s != "None" && s != "NAICS " })
                |> string.join(" · "),
              ),
            ]),
            html.p([class("deadline")], [
              // Once the bid is in or the pursuit is over, the countdown
              // says nothing useful.
              html.strong([], [
                html.text(case p.closed || p.stage == "submitted" {
                  True -> "Due " <> c.deadline
                  False -> days_text(p.days_left) <> " · due " <> c.deadline
                }),
              ]),
              html.text(" · "),
              html.a([attribute.href(c.link), attribute.target("_blank")], [
                html.text("Open the notice on SAM.gov"),
              ]),
            ]),
          ]),
          stage_panel(p, model),
          facts_panel(p, model),
          reading_panel(detail.readings),
          history_panel(detail.events, model),
        ])
      }
    },
  ])
}

fn stage_panel(p: Pursuit, model: Model) -> Element(Msg) {
  let now = order(p.stage)
  let step = fn(at: Int, label: String) {
    html.li(
      [
        attribute.classes([
          #("step", True),
          #("done", now < 9 && at < now),
          #("now", at == now),
        ]),
        ..case at == now {
          True -> [attribute.attribute("aria-current", "step")]
          False -> []
        }
      ],
      [
        html.span([class("dot")], [
          html.text(case now < 9 && at < now {
            True -> "✓"
            False -> int.to_string(at + 1)
          }),
        ]),
        html.span([class("step-label")], [html.text(label)]),
      ],
    )
  }
  panel("Stage", [
    html.ol([class("steps")], [
      step(0, "Tracking"),
      step(1, "Pursuing"),
      step(2, "Bid ready"),
      step(3, "Submitted"),
      step(4, case p.stage {
        "won" -> "Won"
        "lost" -> "Lost"
        _ -> "Result"
      }),
    ]),
    case p.stage {
      "passed" ->
        html.p([class("muted")], [
          html.text("Passed: you decided not to bid on this one."),
        ])
      _ -> element.none()
    },
    html.div(
      [class("moves")],
      list.map(p.moves, fn(move) {
        let #(label, forward) = move_label(p.stage, move)
        html.button(
          [
            attribute.classes([#("primary", forward)]),
            attribute.disabled(model.busy),
            event.on_click(UserClickedMove(move.stage)),
          ],
          [html.text(label)],
        )
      }),
    ),
    case model.problem {
      "" -> element.none()
      why -> html.p([class("error small")], [html.text(why)])
    },
    case p.stage {
      "tracking" ->
        html.p([class("muted small")], [
          html.text("Tracked by mistake? "),
          html.button(
            [
              class("sublink"),
              attribute.disabled(model.busy),
              event.on_click(UserClickedStopTracking),
            ],
            [html.text("Stop tracking")],
          ),
          html.text(" removes it and its history."),
        ])
      _ -> element.none()
    },
  ])
}

fn facts_panel(p: Pursuit, model: Model) -> Element(Msg) {
  let pick = fn(
    value: String,
    current: String,
    label: String,
    on: fn(String) -> Msg,
  ) {
    html.button(
      [
        attribute.classes([#("small", True), #("on", value == current)]),
        attribute.attribute("aria-pressed", case value == current {
          True -> "true"
          False -> "false"
        }),
        attribute.disabled(model.busy),
        event.on_click(on(value)),
      ],
      [html.text(label)],
    )
  }
  panel("Your part", [
    html.div([class("fact")], [
      html.div([class("fact-label")], [html.text("Your role")]),
      html.div([class("picks")], [
        pick("prime", p.role, "Prime contractor", UserPickedRole),
        pick("sub", p.role, "Subcontractor", UserPickedRole),
        pick("", p.role, "Not set", UserPickedRole),
      ]),
    ]),
    html.div([class("fact")], [
      html.div([class("fact-label")], [
        html.text(case p.role {
          "sub" -> "The prime you are teaming with"
          "prime" -> "Your teaming partner"
          _ -> "Your prime or teaming partner"
        }),
      ]),
      html.div([class("picks")], [
        html.input([
          attribute.type_("text"),
          attribute.value(model.partner),
          attribute.placeholder("Company name"),
          attribute.attribute("aria-label", "Partner's company name"),
          event.on_input(UserTypedPartner),
          event.on_keydown(UserPressedKeyInPartner),
        ]),
        html.button(
          [
            class("small"),
            attribute.disabled(
              model.busy || string.trim(model.partner) == p.partner,
            ),
            event.on_click(UserClickedSavePartner),
          ],
          [html.text("Save name")],
        ),
        case p.partner {
          "" -> element.none()
          _ ->
            html.label([class("check")], [
              html.input([
                attribute.type_("checkbox"),
                attribute.checked(p.partner_secured),
                attribute.disabled(model.busy),
                event.on_check(UserToggledSecured),
              ]),
              html.text("Secured: they have agreed"),
            ])
        },
      ]),
    ]),
    html.div([class("fact")], [
      html.div([class("fact-label")], [
        html.text("Have you held this work before, as the prime?"),
      ]),
      html.div([class("picks")], [
        pick("yes", p.held_before, "Yes", UserPickedHeld),
        pick("no", p.held_before, "No", UserPickedHeld),
        pick("", p.held_before, "Not known", UserPickedHeld),
      ]),
    ]),
  ])
}

fn reading_panel(readings: List(Reading)) -> Element(Msg) {
  panel("The reading when you started tracking", case list.last(readings) {
    Error(Nil) -> [
      html.p([class("muted")], [
        html.text(
          "No reading was saved: there was no profile to read the notice against when tracking started.",
        ),
      ]),
    ]
    Ok(r) -> [
      html.p([class("reading-head")], [
        case r.source {
          "jev" -> badge("info", "", "Jev · " <> r.detail)
          _ -> badge("quiet", "", "Rules")
        },
        html.strong([], [html.text(" " <> r.route_label)]),
        html.text(case r.source {
          "jev" -> " · " <> pct(r.route_probability)
          _ -> ""
        }),
      ]),
      html.dl([class("reading")], [
        html.dt([], [html.text("Fit")]),
        html.dd([], [
          html.text(
            int.to_string(r.fit)
            <> " of "
            <> int.to_string(r.fit_of)
            <> ". "
            <> r.fit_label,
          ),
        ]),
        html.dt([], [html.text("May bid as prime")]),
        html.dd([], [html.text(pct(r.eligible))]),
        html.dt([], [html.text("Can deliver alone")]),
        html.dd([], [
          html.text(
            int.to_string(r.capacity)
            <> " of "
            <> int.to_string(r.capacity_of)
            <> ". "
            <> r.capacity_label,
          ),
        ]),
        html.dt([], [html.text("Partner it picked")]),
        html.dd([], [
          html.text(case r.partner {
            "" -> "None"
            name -> name
          }),
        ]),
      ]),
      html.p([class("muted small")], [
        html.text(
          "Read on "
          <> when(r.at)
          <> case r.source {
            "jev" -> "."
            _ -> ". Jev was not asked: " <> r.detail <> "."
          }
          <> " A guess, kept as it was: it moves no stage.",
        ),
      ]),
    ]
  })
}

fn history_panel(events: List(Event), model: Model) -> Element(Msg) {
  panel("History", [
    html.div([class("note-box")], [
      html.textarea(
        [
          attribute.rows(2),
          attribute.placeholder(
            "Add a note: a call, a question, what you decided",
          ),
          attribute.attribute("aria-label", "Note"),
          event.on_input(UserTypedNote),
        ],
        model.note,
      ),
      html.button(
        [
          attribute.disabled(model.busy || string.trim(model.note) == ""),
          event.on_click(UserClickedAddNote),
        ],
        [html.text("Add note")],
      ),
    ]),
    html.ol(
      [class("history")],
      list.map(events, fn(e) {
        html.li([class("history-item kind-" <> e.kind)], [
          html.span([class("history-at")], [html.text(when(e.at))]),
          html.span([class("history-text")], [
            html.text(case e.kind, e.from, e.to, e.text {
              "stage", "", _, "" -> "Started tracking."
              "stage", "", _, text -> "Started tracking. " <> text
              "stage", from, to, _ ->
                "Moved from " <> from <> " to " <> to <> "."
              "note", _, _, text -> "Note: " <> text
              _, _, _, text -> text
            }),
          ]),
        ])
      }),
    ),
  ])
}
