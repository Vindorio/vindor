//// `ui_system/collapse` under lustre_ui's `lustre/ui/primitives/collapse`
//// path, so code written for lustre_ui only needs its import renamed. Every
//// function forwards to `ui_system/collapse`; see that module for the docs.

import lustre
import lustre/attribute.{type Attribute}
import lustre/element.{type Element}
import ui_system/collapse

/// The custom element's tag name: `"lustre-ui-collapse"`.
pub const name = collapse.name

/// Define `<lustre-ui-collapse>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  collapse.register()
}

/// A `<lustre-ui-collapse>`: `trigger` goes inside its toggle button and
/// `content` makes up the panel.
pub fn collapse(
  attributes: List(Attribute(msg)),
  trigger trigger: Element(msg),
  content content: Element(msg),
) -> Element(msg) {
  collapse.collapse(attributes, trigger:, content:)
}

/// Control the state from your model. Pair it with `on_change`.
pub fn expanded(is_expanded: Bool) -> Attribute(msg) {
  collapse.expanded(is_expanded)
}

/// How long the height animation takes, in milliseconds.
pub fn duration(ms: Int) -> Attribute(msg) {
  collapse.duration(ms)
}

/// Fires with the new state when the user toggles the trigger.
pub fn on_change(handler: fn(Bool) -> msg) -> Attribute(msg) {
  collapse.on_change(handler)
}

/// Fires when the user asks to expand the panel.
pub fn on_expand(handler: msg) -> Attribute(msg) {
  collapse.on_expand(handler)
}

/// Fires when the user asks to collapse the panel.
pub fn on_collapse(handler: msg) -> Attribute(msg) {
  collapse.on_collapse(handler)
}
