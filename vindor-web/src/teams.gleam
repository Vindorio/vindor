//// Forming a team on a notice, and joining one: who's listed, invited vs
//// confirmed, and the lead's status buttons. One part of a match card,
//// like going.gleam, with its own state.
////
//// A team is a public record in the lead's own atproto repository
//// (`io.vindor.teaming.team`), naming who is on it; a listed member's own
//// `io.vindor.teaming.membership` record is what makes them confirmed. The
//// server writes both; this only asks.

import gleam/dict.{type Dict}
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
import remote.{type Remote, Loaded, Loading, NotAsked, describe}
import rsvp
import ui_system/alert
import ui_system/button
import ui_system/checkbox
import ui_system/field
import ui_system/input
import ui_system/layout/cluster
import ui_system/layout/stack
import ui_system/role
import ui_system/toggle_group
import vindor_core/api/teams.{type Member, type Team}

/// Someone the member picker may suggest: who raised interest on this
/// notice (`going.gleam`'s posts), by did.
pub type Candidate {
  Candidate(did: String, handle: Option(String), name: Option(String))
}

/// The open "form a team" form, on one notice.
pub type Form {
  Form(
    notice: String,
    name: String,
    picked: List(String),
    roles: Dict(String, String),
  )
}

pub type Model {
  Model(
    /// Teams forming on a notice, fetched the first time its section opens.
    teams: Dict(String, Remote(List(Team))),
    form: Option(Form),
    /// A write is on its way to the server.
    busy: Bool,
    error: String,
  )
}

pub fn init() -> Model {
  Model(teams: dict.new(), form: None, busy: False, error: "")
}

pub type Msg {
  UserOpenedTeams(notice: String, open: Bool)
  ApiReturnedTeams(
    notice: String,
    outcome: Result(List(Team), rsvp.Error(String)),
  )
  UserOpenedForm(notice: String)
  UserClosedForm
  UserTypedTeamName(String)
  UserToggledPicked(did: String, picked: Bool)
  UserPickedMemberRole(did: String, role: String)
  UserClickedFormTeam
  UserClickedAcceptMembership(uri: String)
  UserClickedLeaveTeam(uri: String)
  UserClickedAdvance(uri: String, status: String)
  UserClickedDeleteTeam(uri: String)
  ApiChanged(notice: String, outcome: Result(Nil, rsvp.Error(String)))
}

fn load(notice: String) -> Effect(Msg) {
  rsvp.get(
    "/api/notices/" <> notice <> "/teams",
    rsvp.expect_json(teams.teams_decoder(), fn(outcome) {
      ApiReturnedTeams(notice, outcome)
    }),
  )
}

pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    UserOpenedTeams(notice:, open: True) ->
      case dict.get(model.teams, notice) {
        Ok(_) -> #(model, effect.none())
        Error(Nil) -> #(
          Model(..model, teams: dict.insert(model.teams, notice, Loading)),
          load(notice),
        )
      }
    UserOpenedTeams(..) -> #(model, effect.none())
    ApiReturnedTeams(notice:, outcome: Ok(found)) -> #(
      Model(..model, teams: dict.insert(model.teams, notice, Loaded(found))),
      effect.none(),
    )
    ApiReturnedTeams(notice:, outcome: Error(e)) -> #(
      Model(
        ..model,
        teams: dict.insert(model.teams, notice, remote.Failed(describe(e))),
      ),
      effect.none(),
    )
    UserOpenedForm(notice:) -> #(
      Model(
        ..model,
        form: Some(Form(notice:, name: "", picked: [], roles: dict.new())),
        error: "",
      ),
      effect.none(),
    )
    UserClosedForm -> #(Model(..model, form: None, error: ""), effect.none())
    UserTypedTeamName(name) -> #(
      Model(..model, form: option.map(model.form, fn(f) { Form(..f, name:) })),
      effect.none(),
    )
    UserToggledPicked(did:, picked:) -> #(
      Model(
        ..model,
        form: option.map(model.form, fn(f) {
          let picked_dids = case picked {
            True -> [did, ..list.filter(f.picked, fn(d) { d != did })]
            False -> list.filter(f.picked, fn(d) { d != did })
          }
          let roles = case picked {
            True -> dict.insert(f.roles, did, "sub")
            False -> dict.delete(f.roles, did)
          }
          Form(..f, picked: picked_dids, roles:)
        }),
      ),
      effect.none(),
    )
    UserPickedMemberRole(did:, role:) -> #(
      Model(
        ..model,
        form: option.map(model.form, fn(f) {
          Form(..f, roles: dict.insert(f.roles, did, role))
        }),
      ),
      effect.none(),
    )
    UserClickedFormTeam ->
      case model.form {
        Some(form) if form.name != "" -> #(
          Model(..model, busy: True, error: ""),
          rsvp.post(
            "/api/notices/" <> form.notice <> "/teams",
            json.object([
              #("name", json.string(form.name)),
              #(
                "members",
                json.array(form.picked, fn(did) {
                  let role = dict.get(form.roles, did) |> result.unwrap("sub")
                  json.object([
                    #("did", json.string(did)),
                    #("role", json.string(role)),
                  ])
                }),
              ),
            ]),
            changed(form.notice),
          ),
        )
        _ -> #(model, effect.none())
      }
    UserClickedAcceptMembership(uri:) -> {
      let #(did, rkey, notice) = team_path(model, uri)
      #(
        Model(..model, busy: True, error: ""),
        rsvp.post(
          "/api/teams/" <> did <> "/" <> rkey <> "/membership",
          json.object([]),
          changed(notice),
        ),
      )
    }
    UserClickedLeaveTeam(uri:) -> {
      let #(did, rkey, notice) = team_path(model, uri)
      #(
        Model(..model, busy: True, error: ""),
        rsvp.delete(
          "/api/teams/" <> did <> "/" <> rkey <> "/membership",
          json.object([]),
          changed(notice),
        ),
      )
    }
    UserClickedAdvance(uri:, status:) -> {
      let #(did, rkey, notice) = team_path(model, uri)
      #(
        Model(..model, busy: True, error: ""),
        rsvp.put(
          "/api/teams/" <> did <> "/" <> rkey,
          json.object([#("status", json.string(status))]),
          changed(notice),
        ),
      )
    }
    UserClickedDeleteTeam(uri:) -> {
      let #(did, rkey, notice) = team_path(model, uri)
      #(
        Model(..model, busy: True, error: ""),
        rsvp.delete(
          "/api/teams/" <> did <> "/" <> rkey,
          json.object([]),
          changed(notice),
        ),
      )
    }
    ApiChanged(notice:, outcome: Ok(Nil)) -> #(
      Model(
        teams: dict.insert(model.teams, notice, Loading),
        form: None,
        busy: False,
        error: "",
      ),
      load(notice),
    )
    ApiChanged(outcome: Error(e), ..) -> #(
      Model(..model, busy: False, error: describe(e)),
      effect.none(),
    )
  }
}

fn changed(notice: String) -> rsvp.Handler(String, Msg) {
  rsvp.expect_ok_response(fn(outcome) {
    case outcome {
      Ok(_) -> ApiChanged(notice, Ok(Nil))
      Error(e) -> ApiChanged(notice, Error(e))
    }
  })
}

/// A team's own did and rkey, and the notice it is on (so a write can
/// reload the right section), from its at:// address and what is loaded.
fn team_path(model: Model, uri: String) -> #(String, String, String) {
  let #(did, rkey) = case string.split(uri, "/") {
    [_, _, did, _, rkey] -> #(did, rkey)
    _ -> #("", "")
  }
  let notice =
    dict.to_list(model.teams)
    |> list.find_map(fn(pair) {
      case pair.1 {
        Loaded(found) ->
          list.find(found, fn(t) { t.uri == uri })
          |> result_map_ok(fn(_) { pair.0 })
        _ -> Error(Nil)
      }
    })
    |> option.from_result
    |> option.unwrap("")
  #(did, rkey, notice)
}

fn result_map_ok(r: Result(a, Nil), f: fn(a) -> b) -> Result(b, Nil) {
  case r {
    Ok(a) -> Ok(f(a))
    Error(e) -> Error(e)
  }
}

/// This notice's teams, and the "form a team" button. `candidates`: who
/// raised interest on this notice, to suggest as members.
pub fn view(
  model: Model,
  notice: String,
  signed_in: Bool,
  candidates: List(Candidate),
) -> Element(Msg) {
  let open = case dict.get(model.teams, notice) {
    Ok(_) -> True
    Error(Nil) -> False
  }
  let form = case model.form {
    Some(f) if f.notice == notice -> Some(f)
    _ -> None
  }
  case open {
    False ->
      cluster.cluster([cluster.tight()], [
        button.button(
          [
            button.outline(),
            button.small(),
            role.base(),
            event.on_click(UserOpenedTeams(notice:, open: True)),
          ],
          [html.text("Teams forming")],
        ),
      ])
    True ->
      stack.stack([stack.tight(), class("teams")], [
        button.button(
          [
            button.outline(),
            button.small(),
            role.base(),
            event.on_click(UserOpenedTeams(notice:, open: False)),
          ],
          [html.text("Hide teams")],
        ),
        case dict.get(model.teams, notice) {
          Ok(Loaded(teams)) -> teams_list(teams, model.busy)
          Ok(Loading) | Error(Nil) ->
            html.p([class("muted small")], [html.text("Loading teams…")])
          Ok(NotAsked) -> element.none()
          Ok(remote.Failed(why)) ->
            alert.alert([role.danger(), class("failure")], [
              alert.content([], [html.text(why)]),
            ])
        },
        case signed_in, form {
          False, _ -> element.none()
          True, Some(f) -> form_view(f, model, candidates)
          True, None ->
            button.button(
              [
                button.small(),
                attribute.title(
                  "Declare a team in your own atproto repository: who is on "
                  <> "it, and whether it's forming, submitted, won, lost or "
                  <> "disbanded.",
                ),
                event.on_click(UserOpenedForm(notice:)),
              ],
              [html.text("Form a team")],
            )
        },
        error_view(model),
      ])
  }
}

fn teams_list(teams: List(Team), busy: Bool) -> Element(Msg) {
  case teams {
    [] -> html.p([class("muted small")], [html.text("No teams yet.")])
    _ -> html.ul([class("teams-list")], list.map(teams, team_view(_, busy)))
  }
}

fn team_view(team: Team, busy: Bool) -> Element(Msg) {
  html.li([], [
    stack.stack([stack.tight()], [
      html.div([], [
        html.strong([], [html.text(team.name)]),
        html.text(" · led by " <> who(team.lead.name, team.lead.handle)),
        html.text(" · " <> team.status),
      ]),
      html.ul(
        [class("roster-list small muted")],
        list.map(team.members, member_view),
      ),
      actions_view(team, busy),
    ]),
  ])
}

fn member_view(m: Member) -> Element(Msg) {
  html.li([], [
    html.text(who(m.name, m.handle) <> " (" <> m.role <> "): " <> m.state),
  ])
}

fn who(name: Option(String), handle: Option(String)) -> String {
  case name, handle {
    Some(name), Some(handle) -> name <> " (@" <> handle <> ")"
    Some(name), None -> name
    None, Some(handle) -> "@" <> handle
    None, None -> "A member"
  }
}

/// The buttons `my_state` allows: accept or leave for a listed member, the
/// next statuses or delete for the lead.
fn actions_view(team: Team, busy: Bool) -> Element(Msg) {
  case team.my_state {
    Some("invited") ->
      button.button(
        [
          button.small(),
          attribute.disabled(busy),
          event.on_click(UserClickedAcceptMembership(team.uri)),
        ],
        [html.text("Accept")],
      )
    Some("confirmed") ->
      button.button(
        [
          button.outline(),
          button.small(),
          attribute.disabled(busy),
          event.on_click(UserClickedLeaveTeam(team.uri)),
        ],
        [html.text("Leave")],
      )
    Some("lead") ->
      cluster.cluster(
        [cluster.tight()],
        list.append(
          list.map(next_statuses(team.status), fn(status) {
            button.button(
              [
                button.small(),
                attribute.disabled(busy),
                event.on_click(UserClickedAdvance(team.uri, status)),
              ],
              [html.text("Move to " <> status)],
            )
          }),
          [
            button.button(
              [
                button.outline(),
                button.small(),
                role.danger(),
                attribute.disabled(busy),
                event.on_click(UserClickedDeleteTeam(team.uri)),
              ],
              [html.text("Delete")],
            ),
          ],
        ),
      )
    _ -> element.none()
  }
}

/// The statuses a lead may move this team to, from where it stands: the
/// same lifecycle the server enforces (`vindor/atproto/team`).
fn next_statuses(status: String) -> List(String) {
  case status {
    "forming" -> ["submitted", "disbanded"]
    "submitted" -> ["won", "lost", "disbanded"]
    _ -> []
  }
}

fn form_view(
  form: Form,
  model: Model,
  candidates: List(Candidate),
) -> Element(Msg) {
  let id = "team-" <> form.notice
  stack.stack([stack.tight(), class("team-form")], [
    field.wired(
      [],
      id:,
      label: [html.text("Team name")],
      help: [],
      error: [],
      control: fn(wiring) {
        input.input([
          attribute.maxlength(64),
          attribute.value(form.name),
          event.on_input(UserTypedTeamName),
          ..wiring
        ])
      },
    ),
    case candidates {
      [] ->
        html.p([class("muted small")], [
          html.text(
            "Nobody has raised a hand on this notice yet: form the team "
            <> "without members and add them when they do.",
          ),
        ])
      _ ->
        html.ul(
          [class("member-picker small")],
          list.map(candidates, fn(c) {
            let is_picked = list.contains(form.picked, c.did)
            let role = dict.get(form.roles, c.did) |> result.unwrap("sub")
            html.li([], [
              stack.stack([stack.tight()], [
                checkbox.with_label(
                  [
                    checkbox.small(),
                    attribute.checked(is_picked),
                    event.on_check(UserToggledPicked(c.did, _)),
                  ],
                  [html.text(who(c.name, c.handle))],
                ),
                case is_picked {
                  True ->
                    toggle_group.toggle_group(
                      [
                        class("segmented"),
                        toggle_group.small(),
                        toggle_group.value([role]),
                        toggle_group.on_change(fn(pressed) {
                          case pressed {
                            [r, ..] -> UserPickedMemberRole(c.did, r)
                            [] -> UserPickedMemberRole(c.did, role)
                          }
                        }),
                      ],
                      [
                        toggle_group.item(value: "sub", label: "As a sub"),
                        toggle_group.item(value: "prime", label: "As the prime"),
                        toggle_group.item(
                          value: "partner",
                          label: "As a partner",
                        ),
                      ],
                    )
                  False -> element.none()
                },
              ]),
            ])
          }),
        )
    },
    cluster.cluster([cluster.tight()], [
      button.button(
        [
          button.small(),
          attribute.disabled(model.busy || string.trim(form.name) == ""),
          event.on_click(UserClickedFormTeam),
        ],
        [
          html.text(case model.busy {
            True -> "Forming…"
            False -> "Form team"
          }),
        ],
      ),
      button.button(
        [
          button.outline(),
          button.small(),
          attribute.disabled(model.busy),
          event.on_click(UserClosedForm),
        ],
        [html.text("Cancel")],
      ),
    ]),
  ])
}

fn error_view(model: Model) -> Element(Msg) {
  case model.error {
    "" -> element.none()
    why ->
      alert.alert([role.danger(), class("failure")], [
        alert.content([], [html.text(why)]),
      ])
  }
}
