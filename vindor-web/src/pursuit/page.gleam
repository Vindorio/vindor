//// Pursuits: the notices you follow, from tracking to the award result.
////
//// - `/pursuits` lists them by stage.
//// - `/pursuits/<id>` is the workspace for one: its stage and the moves on
////   offer, what the notice asks for (a checklist and the next step), the
////   facts you fill in, the reading saved when tracking started, and the
////   history.
////
//// The server decides which moves are allowed and says so in `moves`; this
//// page only draws them.

import gleam/dynamic/decode
import gleam/float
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
import site
import ui/kit.{pct, tile}
import ui_system/alert
import ui_system/badge
import ui_system/breadcrumb
import ui_system/button
import ui_system/card
import ui_system/checkbox
import ui_system/field
import ui_system/fieldset
import ui_system/icon
import ui_system/input
import ui_system/layout/cluster
import ui_system/layout/stack
import ui_system/radio
import ui_system/role
import ui_system/stepper
import ui_system/textarea
import vindor_core/api/pursuit.{
  type Detail, type Event, type Guide, type Item, type Move, type Pursuit,
  type Reading, Pursuit, checklist_body, detail_decoder, facts_body, move_body,
  pursuit_decoder,
}

// --- model ------------------------------------------------------------------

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
  /// Ask Jev (or the rules, when Jev is off) what the notice asks for.
  UserClickedReadNotice
  UserTickedItem(String, Bool)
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
      change(model, fn(p) { put(p.id, move_body(stage)) })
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
    UserClickedReadNotice ->
      change(model, fn(p) {
        rsvp.post(
          "/api/pursuits/" <> p.id <> "/guide",
          json.object([]),
          rsvp.expect_json(detail_decoder(), ApiChanged),
        )
      })
    UserTickedItem(item, done) ->
      change(model, fn(p) {
        rsvp.post(
          "/api/pursuits/" <> p.id <> "/checklist",
          checklist_body(item, done),
          rsvp.expect_json(detail_decoder(), ApiChanged),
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
  put(p.id, facts_body(p))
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
  stack.of(html.main, [class("pursuits"), stack.relaxed()], [
    kit.page_head(
      "Work",
      "Pursuits",
      "The notices you follow, from the day you start tracking to the award result.",
      [],
    ),
    case model.list {
      NotAsked | Loading -> loading()
      Failed(why) -> problem(why)
      Loaded([]) ->
        kit.panel("Nothing tracked yet.", [
          html.p([], [
            html.text("Press Track on a notice in "),
            html.a([attribute.href("/matches")], [html.text("Matches")]),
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
        stack.stack([stack.relaxed()], [
          html.div([class("tiles pursuit-tiles")], [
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
          ..[
            #("Tracking", "tracking", ["tracking"]),
            #("Pursuing", "pursuing", ["pursuing"]),
            #("Bid ready", "bid-ready", ["bid_ready"]),
            #("Submitted", "submitted", ["submitted"]),
            #("Finished", "finished", ["won", "lost", "passed"]),
          ]
          |> list.filter_map(fn(group) {
            let #(title, slug, stages) = group
            case at(stages) {
              [] -> Error(Nil)
              rows -> Ok(stage_group(title, slug, rows))
            }
          })
        ])
      }
    },
  ])
}

fn stage_group(
  title: String,
  slug: String,
  rows: List(Pursuit),
) -> Element(Msg) {
  html.div([class("pursuit-group pursuit-group-" <> slug)], [
    kit.panel_with(
      title,
      badge.count([badge.soft(), role.base()], list.length(rows)),
      [
        stack.of(
          html.ul,
          [stack.tight(), class("pursuit-list")],
          list.map(rows, fn(p) { html.li([], [pursuit_card(p)]) }),
        ),
      ],
    ),
  ])
}

/// One pursuit in the list: the whole card opens its workspace.
fn pursuit_card(p: Pursuit) -> Element(Msg) {
  let c = p.contract
  card.card([card.interactive(), class("pursuit-card")], [
    card.header([], [
      html.div([class("pursuit-card-top")], [
        stage_badge(p),
        html.span([class("pursuit-when")], [
          html.text(case p.closed || p.stage == "submitted" {
            True -> "Due " <> c.deadline
            False -> days_text(p.days_left) <> " · " <> c.deadline
          }),
        ]),
      ]),
      card.title_link([attribute.href("/pursuits/" <> p.id)], [
        html.text(c.title),
      ]),
    ]),
    card.content([], [
      stack.stack([stack.packed()], [
        html.p([class("pursuit-meta")], [
          html.text(
            [c.agency, c.kind, "NAICS " <> c.naics, c.set_aside_label, c.state]
            |> list.filter(fn(s) { s != "" && s != "None" && s != "NAICS " })
            |> string.join(" · "),
          ),
        ]),
        html.p([class("pursuit-facts-line")], [html.text(facts_line(p))]),
      ]),
    ]),
  ])
}

fn stage_badge(p: Pursuit) -> Element(Msg) {
  case p.stage {
    "won" -> kit.badge("good", "✓", "Won")
    "lost" -> kit.badge("bad", "×", "Lost")
    "passed" -> kit.badge("quiet", "", "Passed")
    "submitted" -> kit.badge("info", "→", "Submitted")
    _ -> kit.badge("info", "", p.stage_label)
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
  let trail = [
    breadcrumb.breadcrumb([breadcrumb.separators(breadcrumb.Slash)], [
      breadcrumb.link([attribute.href("/pursuits")], [html.text("Pursuits")]),
      breadcrumb.current([], [
        html.text(case model.detail {
          Loaded(d) -> d.pursuit.stage_label
          _ -> "…"
        }),
      ]),
    ]),
  ]
  stack.of(html.main, [class("pursuits"), stack.relaxed()], [
    case model.detail {
      Loaded(detail) -> notice_head(detail.pursuit, trail)
      _ -> kit.page_head("Work", "Pursuit", "", trail)
    },
    case model.detail {
      NotAsked | Loading -> loading()
      Failed(why) ->
        alert.alert([role.danger()], [
          alert.indicator(icon.exclamation_triangle([])),
          alert.title([], [html.text(why)]),
          alert.content([], [
            html.a([attribute.href("/pursuits")], [
              html.text("Back to your pursuits"),
            ]),
          ]),
        ])
      Loaded(detail) -> {
        let p = detail.pursuit
        stack.stack([stack.relaxed()], [
          deadline(p),
          stage_panel(p, detail.events, model),
          guide_panel(detail.guide, model),
          facts_panel(p, model),
          reading_panel(detail.readings),
          history_panel(detail.events, model),
        ])
      }
    },
  ])
}

/// The notice: its title and who put it out, under the way back to the list.
fn notice_head(p: Pursuit, trail: List(Element(Msg))) -> Element(Msg) {
  let c = p.contract
  kit.page_head(
    "Work",
    c.title,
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
    trail,
  )
}

/// When bids are due, and the way to the notice itself.
fn deadline(p: Pursuit) -> Element(Msg) {
  let c = p.contract
  cluster.cluster([cluster.tight(), class("pursuit-deadline")], [
    // Once the bid is in or the pursuit is over, the countdown says
    // nothing useful.
    html.strong([], [
      html.text(case p.closed || p.stage == "submitted" {
        True -> "Due " <> c.deadline
        False -> days_text(p.days_left) <> " · due " <> c.deadline
      }),
    ]),
    button.link(
      [
        button.outline(),
        button.small(),
        role.base(),
        attribute.href(c.link),
        attribute.target("_blank"),
      ],
      [
        html.text("Open the notice on SAM.gov"),
        icon.external_link([attribute.aria_hidden(True)]),
      ],
    ),
  ])
}

/// A section of the workspace: a playground panel with an eyebrow, and
/// something at the end of its head row when there is one.
fn panel(
  name: String,
  title: String,
  aside: Element(Msg),
  children: List(Element(Msg)),
) -> Element(Msg) {
  html.div([class("pursuit-panel pursuit-panel-" <> name)], [
    kit.panel_with(title, aside, [
      stack.stack([class("pursuit-panel-stack")], children),
    ]),
  ])
}

/// The steps on the way to a result. A passed pursuit shows how far it got
/// and strikes out the steps it never reached.
fn stage_steps(p: Pursuit, events: List(Event)) -> List(stepper.Step) {
  let labels = ["Tracking", "Pursuing", "Bid ready", "Submitted"]
  case p.stage {
    "won" -> stepper.progress(list.append(labels, ["Won"]), current: 4)
    "lost" -> stepper.progress(list.append(labels, ["Lost"]), current: 4)
    "passed" -> {
      // The newest move to Passed says which stage it left.
      let left =
        list.find(events, fn(e) { e.kind == "stage" && e.to == "Passed" })
        |> result.map(fn(e) { e.from })
        |> result.unwrap("Tracking")
      let reached =
        list.index_fold(labels, 0, fn(found, label, at) {
          case label == left {
            True -> at
            False -> found
          }
        })
      list.index_map(labels, fn(label, at) {
        stepper.Step(label, case at <= reached {
          True -> stepper.Done
          False -> stepper.Skipped
        })
      })
      |> list.append([stepper.Step("Passed", stepper.Current)])
    }
    stage ->
      stepper.progress(list.append(labels, ["Result"]), current: order(stage))
  }
}

fn stage_panel(p: Pursuit, events: List(Event), model: Model) -> Element(Msg) {
  panel("stage", "Stage", element.none(), [
    stepper.stepper(
      [
        attribute.aria_label("Pursuit stage"),
        case p.stage {
          "won" -> role.success()
          "lost" -> role.danger()
          "passed" -> role.base()
          _ -> role.primary()
        },
      ],
      stage_steps(p, events),
    ),
    case p.stage {
      "passed" ->
        html.p([class("pursuit-quiet")], [
          html.text("Passed: you decided not to bid on this one."),
        ])
      _ -> element.none()
    },
    cluster.cluster(
      [cluster.tight()],
      list.map(moves(p), fn(move) {
        let #(label, forward) = move_label(p.stage, move)
        button.button(
          [
            case move.stage {
              "won" -> role.success()
              "lost" -> role.danger()
              _ -> role.primary()
            },
            case forward {
              True -> attribute.none()
              False -> button.outline()
            },
            attribute.disabled(model.busy),
            event.on_click(UserClickedMove(move.stage)),
          ],
          [html.text(label)],
        )
      }),
    ),
    case model.problem {
      "" -> element.none()
      why -> problem(why)
    },
    case p.stage, site.readonly() {
      "tracking", False ->
        html.p([class("pursuit-quiet pursuit-stop")], [
          html.text("Tracked by mistake? "),
          button.button(
            [
              button.ghost(),
              button.small(),
              role.danger(),
              attribute.disabled(model.busy),
              event.on_click(UserClickedStopTracking),
            ],
            [html.text("Stop tracking")],
          ),
          html.text(" removes it and its history."),
        ])
      _, _ -> element.none()
    },
  ])
}

/// The stages this pursuit can move to; none on the read-only copy.
fn moves(p: Pursuit) {
  case site.readonly() {
    True -> []
    False -> p.moves
  }
}

/// What the notice asks for: the next step, worked out by code, and a
/// checklist from Jev's answers (or the rules' when Jev is off).
fn guide_panel(guide: Guide, model: Model) -> Element(Msg) {
  let locked = model.busy || site.readonly()
  panel(
    "guide",
    "What the notice asks for",
    case guide.source {
      "jev" -> kit.badge("info", "", "Model reading")
      "rules" -> kit.badge("quiet", "", "Rules")
      _ -> element.none()
    },
    [
      html.p([class("pursuit-guide-next")], [
        html.strong([], [html.text("Next: ")]),
        html.text(guide.next),
      ]),
      case guide.items {
        [] ->
          html.p([class("pursuit-quiet")], [
            html.text(
              "Nothing on the list: the notice names none of the things it checks for.",
            ),
          ])
        items ->
          html.ul(
            [class("pursuit-checklist")],
            list.map(items, fn(item) {
              html.li([class("pursuit-check pursuit-check-" <> item.status)], [
                checkbox.with_label(
                  [
                    attribute.checked(item.done),
                    attribute.disabled(locked),
                    event.on_check(fn(done) { UserTickedItem(item.id, done) }),
                  ],
                  [html.text(item.text)],
                ),
                html.p([class("pursuit-check-why")], [
                  html.text(item_note(item)),
                ]),
              ])
            }),
          )
      },
      case site.readonly() {
        True -> element.none()
        False ->
          cluster.cluster([cluster.tight()], [
            button.button(
              [
                button.outline(),
                button.small(),
                role.primary(),
                attribute.disabled(model.busy),
                event.on_click(UserClickedReadNotice),
              ],
              [
                html.text(case guide.source {
                  "jev" -> "Ask Jev again"
                  _ -> "Ask Jev about the notice"
                }),
              ],
            ),
            html.span([class("pursuit-quiet")], [
              html.text(
                "Its answers go in the history. Without a key, the rules read it.",
              ),
            ]),
          ])
      },
    ],
  )
}

/// How sure the list is about one item, and why, in words.
pub fn item_note(item: Item) -> String {
  let how = case item.status {
    "needed" -> "Likely asked for"
    _ -> "Check the notice"
  }
  case item.source {
    "jev" -> how <> " · Jev, " <> pct(item.probability)
    _ -> how <> " · " <> item.why
  }
}

fn facts_panel(p: Pursuit, model: Model) -> Element(Msg) {
  // On the read-only copy the facts show but can't be changed.
  let locked = model.busy || site.readonly()
  let pick = fn(
    name: String,
    value: String,
    current: String,
    label: String,
    on: fn(String) -> Msg,
  ) {
    radio.with_label(
      [
        attribute.name(name),
        attribute.value(value),
        attribute.checked(value == current),
        attribute.disabled(locked),
        event.on_change(on),
      ],
      [html.text(label)],
    )
  }
  panel("facts", "Your part", element.none(), [
    fieldset.fieldset([fieldset.horizontal()], [html.text("Your role")], [
      pick("role", "prime", p.role, "Prime contractor", UserPickedRole),
      pick("role", "sub", p.role, "Subcontractor", UserPickedRole),
      pick("role", "", p.role, "Not set", UserPickedRole),
    ]),
    stack.stack([stack.tight()], [
      field.wired(
        [field.eyebrow()],
        id: "pursuit-partner",
        label: [
          html.text(case p.role {
            "sub" -> "The prime you are teaming with"
            "prime" -> "Your teaming partner"
            _ -> "Your prime or teaming partner"
          }),
        ],
        help: [],
        error: [],
        control: fn(wiring) {
          cluster.cluster([cluster.tight(), class("pursuit-partner")], [
            input.input([
              attribute.type_("text"),
              attribute.disabled(site.readonly()),
              attribute.value(model.partner),
              attribute.placeholder("Company name"),
              event.on_input(UserTypedPartner),
              event.on_keydown(UserPressedKeyInPartner),
              ..wiring
            ]),
            case site.readonly() {
              True -> element.none()
              False ->
                button.button(
                  [
                    button.outline(),
                    role.primary(),
                    attribute.disabled(
                      model.busy || string.trim(model.partner) == p.partner,
                    ),
                    event.on_click(UserClickedSavePartner),
                  ],
                  [html.text("Save name")],
                )
            },
          ])
        },
      ),
      case p.partner {
        "" -> element.none()
        _ ->
          checkbox.with_label(
            [
              attribute.checked(p.partner_secured),
              attribute.disabled(locked),
              event.on_check(UserToggledSecured),
            ],
            [html.text("Secured: they have agreed")],
          )
      },
    ]),
    fieldset.fieldset(
      [fieldset.horizontal()],
      [html.text("Have you held this work before, as the prime?")],
      [
        pick("held", "yes", p.held_before, "Yes", UserPickedHeld),
        pick("held", "no", p.held_before, "No", UserPickedHeld),
        pick("held", "", p.held_before, "Not known", UserPickedHeld),
      ],
    ),
  ])
}

fn reading_panel(readings: List(Reading)) -> Element(Msg) {
  let title = "The reading when you started tracking"
  case list.last(readings) {
    Error(Nil) ->
      panel("reading", title, element.none(), [
        html.p([class("pursuit-quiet")], [
          html.text(
            "No reading was saved: there was no profile to read the notice against when tracking started.",
          ),
        ]),
      ])
    Ok(r) ->
      panel(
        "reading",
        title,
        case r.source {
          "jev" -> kit.badge("info", "", "Model reading")
          _ -> kit.badge("quiet", "", "Rules")
        },
        [
          case r.source {
            "jev" ->
              stack.stack([stack.tight()], [
                html.p([class("pursuit-reading-who")], [
                  html.text("Jev · " <> r.detail <> " · the route it picked"),
                ]),
                route_reading(r),
              ])
            _ ->
              html.p([class("pursuit-reading-route")], [
                html.text("Route: "),
                html.strong([], [html.text(r.route_label)]),
              ])
          },
          html.dl([class("pursuit-reading")], [
            reading_row(
              "Fit",
              int.to_string(r.fit)
                <> " of "
                <> int.to_string(r.fit_of)
                <> ". "
                <> r.fit_label,
            ),
            reading_row("May bid as prime", pct(r.eligible)),
            reading_row(
              "Can deliver alone",
              int.to_string(r.capacity)
                <> " of "
                <> int.to_string(r.capacity_of)
                <> ". "
                <> r.capacity_label,
            ),
            reading_row("Partner it picked", case r.partner {
              "" -> "None"
              name -> name
            }),
          ]),
          html.p([class("pursuit-quiet")], [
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
        ],
      )
  }
}

/// Jev's route and the probability it gave it, drawn as a ui_system
/// probability row: the answer it picked is the accent. The reading keeps
/// only that route's probability, and `probability.probability` scales its
/// rows to add up to 1, so the one row is built from the same classes.
fn route_reading(r: Reading) -> Element(Msg) {
  html.ul([class("ui-probability"), attribute.aria_label("Jev's route")], [
    html.li(
      [
        class("ui-probability-row ui-probability-winner"),
        attribute.style("--_p", float.to_string(r.route_probability)),
      ],
      [
        html.span([class("ui-probability-label")], [html.text(r.route_label)]),
        html.span([class("ui-probability-track"), attribute.aria_hidden(True)], [
          html.span([class("ui-probability-fill")], []),
        ]),
        html.span([class("ui-probability-pct")], [
          html.text(pct(r.route_probability)),
        ]),
      ],
    ),
  ])
}

fn reading_row(term: String, value: String) -> Element(Msg) {
  html.div([class("pursuit-reading-row")], [
    html.dt([], [html.text(term)]),
    html.dd([], [html.text(value)]),
  ])
}

fn history_panel(events: List(Event), model: Model) -> Element(Msg) {
  panel("history", "History", element.none(), [
    case site.readonly() {
      True -> element.none()
      False ->
        stack.stack([stack.tight(), class("pursuit-note-box")], [
          textarea.textarea(
            [
              textarea.rows(2),
              attribute.placeholder(
                "Add a note: a call, a question, what you decided",
              ),
              attribute.aria_label("Note"),
              event.on_input(UserTypedNote),
            ],
            model.note,
          ),
          cluster.cluster([cluster.from_end()], [
            button.button(
              [
                role.primary(),
                attribute.disabled(model.busy || string.trim(model.note) == ""),
                event.on_click(UserClickedAddNote),
              ],
              [html.text("Add note")],
            ),
          ]),
        ])
    },
    html.ol(
      [class("pursuit-history")],
      list.map(events, fn(e) {
        html.li([class("pursuit-event pursuit-event-" <> e.kind)], [
          html.span([class("pursuit-event-at")], [html.text(when(e.at))]),
          html.span([class("pursuit-event-text")], [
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

fn loading() -> Element(Msg) {
  html.p([class("pursuit-quiet")], [html.text("Loading…")])
}

/// Why the server refused, in its words.
fn problem(why: String) -> Element(Msg) {
  alert.alert([role.danger()], [
    alert.indicator(icon.exclamation_triangle([])),
    alert.content([], [html.text(why)]),
  ])
}
