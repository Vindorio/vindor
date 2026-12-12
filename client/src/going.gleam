//// "I'm going for this": who has said so on a notice, and the button to
//// say so yourself. One part of a match card, with its own state.
////
//// A post is a public record in the member's own atproto repository
//// (`io.vindor.teaming.lookingFor`). The server writes it there; this only
//// asks.

import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import lustre/attribute.{class}
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import remote.{describe}
import rsvp
import ui_system/alert
import ui_system/button
import ui_system/field
import ui_system/layout/cluster
import ui_system/layout/stack
import ui_system/role
import ui_system/textarea
import ui_system/toggle_group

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

/// The open form: one at a time, on one notice.
pub type Form {
  Form(notice: String, offering: String, summary: String)
}

pub type Model {
  Model(
    posts: List(Post),
    form: Option(Form),
    /// A post or a take-down is on its way to the server.
    busy: Bool,
    error: String,
  )
}

pub fn init() -> Model {
  Model(posts: [], form: None, busy: False, error: "")
}

pub type Msg {
  ApiReturnedPosts(Result(List(Post), rsvp.Error(String)))
  /// Open the form on a notice, starting from this text.
  UserOpenedForm(notice: String, offering: String, summary: String)
  UserClosedForm
  UserPickedOffering(String)
  UserTypedSummary(String)
  UserClickedPost
  UserClickedTakeDown(notice: String)
  ApiChanged(Result(Nil, rsvp.Error(String)))
}

/// Ask for every post. Cheap: one request, whatever the number of cards.
pub fn load() -> Effect(Msg) {
  let post = {
    use notice <- decode.field("notice_id", decode.string)
    use handle <- decode.field("handle", decode.optional(decode.string))
    use name <- decode.field("name", decode.optional(decode.string))
    use offering <- decode.field("offering", decode.string)
    use summary <- decode.field("summary", decode.string)
    use mine <- decode.field("mine", decode.bool)
    decode.success(Post(notice:, handle:, name:, offering:, summary:, mine:))
  }
  rsvp.get(
    "/api/going",
    rsvp.expect_json(decode.at(["posts"], decode.list(post)), ApiReturnedPosts),
  )
}

pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ApiReturnedPosts(Ok(posts)) -> #(Model(..model, posts:), effect.none())
    // The cards work without it; say nothing.
    ApiReturnedPosts(Error(_)) -> #(model, effect.none())
    UserOpenedForm(notice:, offering:, summary:) -> #(
      Model(..model, form: Some(Form(notice:, offering:, summary:)), error: ""),
      effect.none(),
    )
    UserClosedForm -> #(Model(..model, form: None, error: ""), effect.none())
    UserPickedOffering(offering) -> #(
      Model(
        ..model,
        form: option.map(model.form, fn(f) { Form(..f, offering:) }),
      ),
      effect.none(),
    )
    UserTypedSummary(summary) -> #(
      Model(
        ..model,
        form: option.map(model.form, fn(f) { Form(..f, summary:) }),
      ),
      effect.none(),
    )
    UserClickedPost ->
      case model.form {
        Some(form) -> #(
          Model(..model, busy: True, error: ""),
          rsvp.post(
            "/api/notices/" <> form.notice <> "/going",
            json.object([
              #("offering", json.string(form.offering)),
              #("summary", json.string(form.summary)),
            ]),
            changed(),
          ),
        )
        None -> #(model, effect.none())
      }
    UserClickedTakeDown(notice:) -> #(
      Model(..model, busy: True, error: ""),
      rsvp.delete(
        "/api/notices/" <> notice <> "/going",
        json.object([]),
        changed(),
      ),
    )
    ApiChanged(Ok(Nil)) -> #(
      Model(..model, busy: False, form: None, error: ""),
      load(),
    )
    ApiChanged(Error(e)) -> #(
      Model(..model, busy: False, error: describe(e)),
      effect.none(),
    )
  }
}

fn changed() -> rsvp.Handler(String, Msg) {
  rsvp.expect_ok_response(fn(outcome) {
    case outcome {
      Ok(_) -> ApiChanged(Ok(Nil))
      Error(e) -> ApiChanged(Error(e))
    }
  })
}

/// This notice's part of its card. `signed_in`: whether to offer the
/// button. `starter`: what the form starts with, from your profile.
pub fn view(
  model: Model,
  notice: String,
  signed_in: Bool,
  starter: String,
) -> Element(Msg) {
  let here = list.filter(model.posts, fn(p) { p.notice == notice })
  let mine = list.find(here, fn(p) { p.mine })
  let others = list.filter(here, fn(p) { !p.mine })
  let form = case model.form {
    Some(f) if f.notice == notice -> Some(f)
    _ -> None
  }
  case here, signed_in {
    [], False -> element.none()
    _, _ ->
      stack.stack([stack.tight(), class("going")], [
        case others {
          [] -> element.none()
          _ ->
            html.div([], [
              html.p([class("muted small")], [
                html.text(case list.length(others) {
                  1 -> "1 member is going for this"
                  n -> int.to_string(n) <> " members are going for this"
                }),
                html.text(" · "),
                // A page of its own, without script: one to pass on.
                html.a(
                  [
                    attribute.href("/notices/" <> notice),
                    attribute.target("_blank"),
                  ],
                  [html.text("public page")],
                ),
              ]),
              html.ul(
                [class("going-list small")],
                list.append(
                  list.map(list.take(others, 5), post_line),
                  case list.length(others) > 5 {
                    True -> [
                      html.li([class("muted")], [
                        html.text(
                          "and "
                          <> int.to_string(list.length(others) - 5)
                          <> " more",
                        ),
                      ]),
                    ]
                    False -> []
                  },
                ),
              ),
            ])
        },
        case signed_in, form, mine {
          False, _, _ -> element.none()
          True, Some(f), _ -> form_view(f, model)
          True, None, Ok(post) ->
            cluster.cluster([cluster.tight()], [
              html.span([class("small")], [
                html.text("✓ You're going for this " <> as_role(post.offering)),
              ]),
              button.button(
                [
                  button.outline(),
                  button.small(),
                  role.base(),
                  attribute.disabled(model.busy),
                  event.on_click(UserOpenedForm(
                    notice:,
                    offering: post.offering,
                    summary: post.summary,
                  )),
                ],
                [html.text("Change")],
              ),
              button.button(
                [
                  button.outline(),
                  button.small(),
                  role.base(),
                  attribute.disabled(model.busy),
                  attribute.title(
                    "Delete the post from your own atproto repository.",
                  ),
                  event.on_click(UserClickedTakeDown(notice:)),
                ],
                [html.text("Take down")],
              ),
              error_view(model, form),
            ])
          True, None, Error(Nil) ->
            cluster.cluster([cluster.tight()], [
              button.button(
                [
                  button.outline(),
                  button.small(),
                  role.base(),
                  attribute.title(
                    "Say so in public: a post in your own atproto repository "
                    <> "that other members see on this notice.",
                  ),
                  event.on_click(UserOpenedForm(
                    notice:,
                    offering: "sub",
                    summary: starter,
                  )),
                ],
                [html.text("I'm going for this")],
              ),
            ])
        },
      ])
  }
}

fn post_line(post: Post) -> Element(Msg) {
  let who = case post.name, post.handle {
    Some(name), Some(handle) -> name <> " (@" <> handle <> ")"
    Some(name), None -> name
    None, Some(handle) -> "@" <> handle
    None, None -> "A member"
  }
  html.li([], [
    html.strong([], [html.text(who)]),
    html.text(" " <> as_role(post.offering) <> ": " <> post.summary),
  ])
}

fn as_role(offering: String) -> String {
  case offering {
    "prime" -> "as the prime"
    "sub" -> "as a sub"
    _ -> "as a partner"
  }
}

fn form_view(form: Form, model: Model) -> Element(Msg) {
  let id = "going-" <> form.notice
  stack.stack([stack.tight(), class("going-form")], [
    toggle_group.toggle_group(
      [
        class("segmented"),
        toggle_group.label("The role you would take"),
        toggle_group.required(),
        toggle_group.small(),
        toggle_group.value([form.offering]),
        toggle_group.on_change(fn(pressed) {
          case pressed {
            [offering, ..] -> UserPickedOffering(offering)
            [] -> UserPickedOffering(form.offering)
          }
        }),
      ],
      [
        toggle_group.item(value: "sub", label: "As a sub"),
        toggle_group.item(value: "prime", label: "As the prime"),
        toggle_group.item(value: "partner", label: "As a partner"),
      ],
    ),
    field.wired(
      [],
      id:,
      label: [html.text("What you bring")],
      help: [
        html.text(
          "Public. Saved in your own atproto repository, where anyone can "
          <> "read it.",
        ),
      ],
      error: [],
      control: fn(wiring) {
        textarea.textarea(
          [
            textarea.rows(2),
            attribute.maxlength(1000),
            event.on_input(UserTypedSummary),
            ..wiring
          ],
          form.summary,
        )
      },
    ),
    cluster.cluster([cluster.tight()], [
      button.button(
        [
          button.small(),
          attribute.disabled(model.busy || string.trim(form.summary) == ""),
          event.on_click(UserClickedPost),
        ],
        [
          html.text(case model.busy {
            True -> "Posting…"
            False -> "Post"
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
    error_view(model, Some(form)),
  ])
}

/// What went wrong, shown where the last action was: in the open form, or
/// beside the buttons when there is none.
fn error_view(model: Model, _form: Option(Form)) -> Element(Msg) {
  case model.error {
    "" -> element.none()
    why ->
      alert.alert([role.danger(), class("failure")], [
        alert.content([], [html.text(why)]),
      ])
  }
}
