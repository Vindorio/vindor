//// Tags: TypeSafe's mono labels for types, topics and filters: 11px mono
//// text on a light tint of the role, with a 1px inset ring. A tag can carry
//// a remove button, and a selected tag takes the magenta accent.
////
//// ```gleam
//// tag.tag([role.base()], [html.text("bool")])
//// tag.removable([], [html.text("gleam")],
////   on_remove: UserRemovedTag("gleam"),
////   label: "gleam",
//// )
//// tag.of(html.button, [tag.selected(True), attribute.aria_pressed("true")], [
////   html.text("lustre"),
//// ])
//// ```
////
//// The API matches lustre_ui v0.6's `lustre/ui/tag`: the variants `solid`,
//// `soft` and `outline` and the colour modifiers `primary`, `greyscale`,
//// `error`, `warning`, `success` and `info`, which set the role.

import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import ui_system/icon
import ui_system/role

/// A `<span>` tag.
pub fn tag(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  of(html.span, attributes, children)
}

/// Any element styled as a tag. Use `html.button` (with `aria-pressed`) for
/// tags that toggle a filter, or `html.a` for tags that link.
pub fn of(
  element: fn(List(Attribute(msg)), List(Element(msg))) -> Element(msg),
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  element([class("ui-tag"), ..attributes], children)
}

/// A tag with a remove button after its text. The button is labelled
/// "Remove <label>" for screen readers and sends `on_remove` when clicked.
pub fn removable(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
  on_remove on_remove: msg,
  label label: String,
) -> Element(msg) {
  tag([class("ui-tag-removable"), ..attributes], [
    html.span([class("ui-tag-label")], children),
    remove_button(on_remove, label),
  ])
}

/// Just the remove button, for tags built with `of`.
pub fn remove_button(on_remove: msg, label: String) -> Element(msg) {
  html.button(
    [
      class("ui-tag-remove"),
      attribute.type_("button"),
      attribute.aria_label("Remove " <> label),
      event.on_click(on_remove),
    ],
    [icon.cross_2([])],
  )
}

/// Mark the tag as chosen: it takes the magenta accent. On a button, also
/// set `aria-pressed` so the state is announced.
pub fn selected(is_selected: Bool) -> Attribute(msg) {
  case is_selected {
    True -> class("ui-tag-selected")
    False -> attribute.none()
  }
}

/// A slightly larger tag (12px), for tags that stand on their own.
pub fn large() -> Attribute(msg) {
  class("ui-tag-large")
}

// VARIANTS --------------------------------------------------------------------
// The default is TypeSafe's tint with a 1px inset ring.

/// The role's solid colour with its on-solid ink.
pub fn solid() -> Attribute(msg) {
  class("ui-tag-solid")
}

/// The role's tint with no ring.
pub fn soft() -> Attribute(msg) {
  class("ui-tag-soft")
}

/// Just the ring, no fill.
pub fn outline() -> Attribute(msg) {
  class("ui-tag-outline")
}

// COLOURS ---------------------------------------------------------------------
// lustre_ui's colour modifiers. Each sets the role (`ui_system/role`).

/// The primary (Bluesky blue) role.
pub fn primary() -> Attribute(msg) {
  role.primary()
}

/// Slate greys: the base role.
pub fn greyscale() -> Attribute(msg) {
  role.base()
}

/// The danger role.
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
