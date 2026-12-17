//// Form fields: a label, the control and a message.
////
//// `field` is lustre_ui's: a `<label>` holding the label text, the input
//// and a message under it. Wrapping the input in the `<label>` names it for
//// screen readers with no ids to manage:
////
//// ```gleam
//// field.field(
////   [field.error()],
////   [html.text("Email")],
////   input.input([attribute.type_("email"), event.on_input(UserTypedEmail)]),
////   [html.text("Needs an @.")],
//// )
//// ```
////
//// `with_label` leaves out the message and `with_message` the label.
//// `label_start/centre/end` and `message_start/centre/end` align them, and
//// `primary`, `greyscale`, `error`, `warning`, `success` and `info` colour
//// them by setting the role.
////
//// `wired` is the fuller field: a label, the control, help text and an
//// error message, tied together with ids so screen readers announce them
//// with the control (`for`, `aria-describedby`, `aria-errormessage`,
//// `aria-invalid`). The control is a function that receives those wiring
//// attributes; add them to whatever control you render:
////
//// ```gleam
//// field.wired(
////   [field.required()],
////   id: "email",
////   label: [html.text("Email")],
////   help: [html.text("We'll send a confirmation link.")],
////   error: case model.email_error {
////     Some(message) -> [html.text(message)]
////     None -> []
////   },
////   control: fn(wiring) {
////     input.input([
////       attribute.type_("email"),
////       attribute.required(True),
////       event.on_input(UserTypedEmail),
////       ..wiring
////     ])
////   },
//// )
//// ```
////
//// An empty `help` or `error` list renders nothing. A non-empty `error`
//// marks the control invalid. `required()` only draws the marker: also give
//// the control `attribute.required(True)` so browsers and screen readers know.
////
//// For a different arrangement, use the parts (`label`, `help`,
//// `error_message` and `wiring`) directly.

import gleam/list
import gleam/string
import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/role

// LUSTRE_UI FIELDS ------------------------------------------------------------

/// lustre_ui's field: a `<label>` holding the label text, the `input` and a
/// `message` (help or an error) under it. An empty `label` or `message`
/// renders nothing.
pub fn field(
  attributes: List(Attribute(msg)),
  label: List(Element(msg)),
  input: Element(msg),
  message: List(Element(msg)),
) -> Element(msg) {
  of(html.label, attributes, label, input, message)
}

/// A field with a label and no message.
pub fn with_label(
  attributes: List(Attribute(msg)),
  label: List(Element(msg)),
  input: Element(msg),
) -> Element(msg) {
  of(html.label, attributes, label, input, [])
}

/// A field with a message and no label: a `<div>`, since there is nothing
/// to label the input with. Name the input another way (`aria-label`).
pub fn with_message(
  attributes: List(Attribute(msg)),
  input: Element(msg),
  message: List(Element(msg)),
) -> Element(msg) {
  of(html.div, attributes, [], input, message)
}

/// A lustre_ui field rendered as any element. Use `html.label` (as `field`
/// does) unless the input is labelled some other way.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  label: List(Element(msg)),
  input: Element(msg),
  message: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-field"), ..attributes], [
    case label {
      [] -> element.none()
      _ -> html.span([class("ui-field-label")], label)
    },
    input,
    case message {
      [] -> element.none()
      _ -> html.span([class("ui-field-message")], message)
    },
  ])
}

// THE WIRED FIELD -------------------------------------------------------------

/// Label, control, help and error, stacked (or side by side with
/// `horizontal()`), with the ids that tie them together.
pub fn wired(
  attributes: List(Attribute(msg)),
  id id: String,
  label label_children: List(Element(msg)),
  help help_children: List(Element(msg)),
  error error_children: List(Element(msg)),
  control control: fn(List(Attribute(msg))) -> Element(msg),
) -> Element(msg) {
  let has_help = help_children != []
  let has_error = error_children != []
  html.div([class("ui-field"), ..attributes], [
    label([], id, label_children),
    html.div([class("ui-field-control")], [
      control(wiring(id, has_help:, has_error:)),
    ]),
    case has_help {
      True -> help([], id, help_children)
      False -> element.none()
    },
    case has_error {
      True -> error_message([], id, error_children)
      False -> element.none()
    },
  ])
}

// PARTS -----------------------------------------------------------------------

/// The `<label for=id>` of a field.
pub fn label(
  attributes: List(Attribute(msg)),
  id: String,
  children: List(Element(msg)),
) -> Element(msg) {
  html.label(
    [class("ui-field-label"), attribute.for(id), ..attributes],
    children,
  )
}

/// Help text below the control, with the id `<id>-help`.
pub fn help(
  attributes: List(Attribute(msg)),
  id: String,
  children: List(Element(msg)),
) -> Element(msg) {
  html.p(
    [class("ui-field-help"), attribute.id(help_id(id)), ..attributes],
    children,
  )
}

/// The error message, with the id `<id>-error`. It is a polite live region,
/// so a message that appears while someone types gets read out.
pub fn error_message(
  attributes: List(Attribute(msg)),
  id: String,
  children: List(Element(msg)),
) -> Element(msg) {
  html.p(
    [
      class("ui-field-error"),
      attribute.id(error_id(id)),
      attribute("aria-live", "polite"),
      ..attributes
    ],
    children,
  )
}

/// The attributes that tie a control to its label, help and error: `id`,
/// `aria-describedby`, and, when there is an error, `aria-invalid` and
/// `aria-errormessage`.
pub fn wiring(
  id: String,
  has_help has_help: Bool,
  has_error has_error: Bool,
) -> List(Attribute(msg)) {
  let described_by =
    list.flatten([
      case has_help {
        True -> [help_id(id)]
        False -> []
      },
      case has_error {
        True -> [error_id(id)]
        False -> []
      },
    ])
  list.flatten([
    [attribute.id(id)],
    case described_by {
      [] -> []
      ids -> [attribute.aria_describedby(string.join(ids, " "))]
    },
    case has_error {
      True -> [
        attribute("aria-invalid", "true"),
        attribute.aria_errormessage(error_id(id)),
      ]
      False -> []
    },
  ])
}

/// The id of a field's help text.
pub fn help_id(id: String) -> String {
  id <> "-help"
}

/// The id of a field's error message.
pub fn error_id(id: String) -> String {
  id <> "-error"
}

// VARIANTS --------------------------------------------------------------------

/// Draw a required marker after the label. The marker is hidden from screen
/// readers: give the control `attribute.required(True)` too.
pub fn required() -> Attribute(msg) {
  class("ui-field-required")
}

/// Label on the left, control, help and error on the right.
pub fn horizontal() -> Attribute(msg) {
  class("ui-field-horizontal")
}

/// An uppercase 11px label, TypeSafe style.
pub fn eyebrow() -> Attribute(msg) {
  class("ui-field-eyebrow")
}

// ALIGNMENT -------------------------------------------------------------------

/// Align the label to the start of the field (the default).
pub fn label_start() -> Attribute(msg) {
  class("ui-field-label-start")
}

/// Centre the label.
pub fn label_centre() -> Attribute(msg) {
  class("ui-field-label-centre")
}

/// Align the label to the end of the field.
pub fn label_end() -> Attribute(msg) {
  class("ui-field-label-end")
}

/// Align the message to the start of the field (the default).
pub fn message_start() -> Attribute(msg) {
  class("ui-field-message-start")
}

/// Centre the message.
pub fn message_centre() -> Attribute(msg) {
  class("ui-field-message-centre")
}

/// Align the message to the end of the field.
pub fn message_end() -> Attribute(msg) {
  class("ui-field-message-end")
}

// COLOURS ---------------------------------------------------------------------
// lustre_ui's colour modifiers. Each sets the role (`ui_system/role`) and
// colours the message in it.

/// The primary (Bluesky blue) role.
pub fn primary() -> Attribute(msg) {
  role.primary()
}

/// Slate greys: the base role.
pub fn greyscale() -> Attribute(msg) {
  role.base()
}

/// The danger role, for a message saying what is wrong. Mark the input
/// itself with `input.invalid(True)` too.
pub fn error() -> Attribute(msg) {
  role.danger()
}

/// The warning role.
pub fn warning() -> Attribute(msg) {
  role.warning()
}

/// The success role.
pub fn success() -> Attribute(msg) {
  role.success()
}

/// Information: the primary role, as lustre_ui's blue info palette.
pub fn info() -> Attribute(msg) {
  role.primary()
}
