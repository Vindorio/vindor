//// `ui_system/popover` under lustre_ui's `lustre/ui/primitives/popover`
//// path, so code written for lustre_ui only needs its import renamed. Every
//// function forwards to `ui_system/popover`; see that module for the docs.

import lustre
import lustre/attribute.{type Attribute}
import lustre/element.{type Element}
import ui_system/popover

/// Where the panel sits around the trigger: a side, then where along it.
/// The same values as `ui_system/popover.Anchor`, repeated here because
/// Gleam cannot re-export constructors.
pub type Anchor {
  TopLeft
  TopMiddle
  TopRight
  RightTop
  RightMiddle
  RightBottom
  BottomLeft
  BottomMiddle
  BottomRight
  LeftTop
  LeftMiddle
  LeftBottom
}

/// The custom element's tag name: `"lustre-ui-popover"`.
pub const name = popover.name

/// Define `<lustre-ui-popover>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  popover.register()
}

/// A trigger and the content it opens.
pub fn popover(
  attributes: List(Attribute(msg)),
  trigger trigger: Element(msg),
  content content: Element(msg),
) -> Element(msg) {
  popover.popover(attributes, trigger:, content:)
}

/// Control whether the popover is open. Pair it with `on_change`.
pub fn open(is_open: Bool) -> Attribute(msg) {
  popover.open(is_open)
}

/// Where the panel goes relative to the trigger.
pub fn anchor(direction: Anchor) -> Attribute(msg) {
  popover.anchor(case direction {
    TopLeft -> popover.TopLeft
    TopMiddle -> popover.TopMiddle
    TopRight -> popover.TopRight
    RightTop -> popover.RightTop
    RightMiddle -> popover.RightMiddle
    RightBottom -> popover.RightBottom
    BottomLeft -> popover.BottomLeft
    BottomMiddle -> popover.BottomMiddle
    BottomRight -> popover.BottomRight
    LeftTop -> popover.LeftTop
    LeftMiddle -> popover.LeftMiddle
    LeftBottom -> popover.LeftBottom
  })
}

/// Make the panel at least as wide as the trigger.
pub fn equal_width() -> Attribute(msg) {
  popover.equal_width()
}

/// The distance between trigger and panel, as any CSS length (`--gap`).
pub fn gap(value: String) -> Attribute(msg) {
  popover.gap(value)
}

/// The user asked to open (`True`) or close (`False`) the popover.
pub fn on_change(handler: fn(Bool) -> msg) -> Attribute(msg) {
  popover.on_change(handler)
}

/// The user asked to open the popover.
pub fn on_open(handler: msg) -> Attribute(msg) {
  popover.on_open(handler)
}

/// The user asked to close the popover.
pub fn on_close(handler: msg) -> Attribute(msg) {
  popover.on_close(handler)
}
