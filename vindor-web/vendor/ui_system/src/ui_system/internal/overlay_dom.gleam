//// DOM helpers shared by the overlay widgets: finding the slotted trigger and
//// content, setting ARIA attributes on them, dismiss layers (Escape and
//// outside presses), hover on the host, timers, and watching light-DOM
//// children. Every function that takes `root` expects the component's shadow
//// root, as `effect.before_paint` / `effect.after_paint` provide it.

import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode.{type Decoder}
import gleam/list
import ui_system/internal/overlay_position.{type Node}

/// Why an overlay was dismissed.
pub type Dismissal {
  /// Escape was pressed while this overlay was the top layer.
  Escape
  /// A pointer was pressed outside the overlay's element.
  Outside
}

/// The shadow-DOM element matching `selector`.
@external(javascript, "./overlay_dom.ffi.mjs", "inner")
pub fn inner(root: Dynamic, selector: String) -> Result(Node, Nil)

/// The light-DOM child with `slot="<name>"`.
@external(javascript, "./overlay_dom.ffi.mjs", "slotted")
pub fn slotted(root: Dynamic, name: String) -> Result(Node, Nil)

/// The element that acts as the trigger: the first focusable element inside
/// the `slot="trigger"` child (or that child itself).
@external(javascript, "./overlay_dom.ffi.mjs", "trigger")
pub fn trigger(root: Dynamic) -> Result(Node, Nil)

/// The element's id, giving it a fresh `<prefix>-<n>` id if it has none.
@external(javascript, "./overlay_dom.ffi.mjs", "ensure_id")
pub fn ensure_id(node: Node, prefix: String) -> String

@external(javascript, "./overlay_dom.ffi.mjs", "set_attribute")
pub fn set_attribute(node: Node, name: String, value: String) -> Nil

@external(javascript, "./overlay_dom.ffi.mjs", "remove_attribute")
pub fn remove_attribute(node: Node, name: String) -> Nil

@external(javascript, "./overlay_dom.ffi.mjs", "focus")
pub fn focus(node: Node) -> Nil

@external(javascript, "./overlay_dom.ffi.mjs", "scroll_into_view")
pub fn scroll_into_view(node: Node) -> Nil

/// Light-DOM descendants of the host matching `selector`.
@external(javascript, "./overlay_dom.ffi.mjs", "light_all")
pub fn light_all(root: Dynamic, selector: String) -> List(Node)

/// An attribute's value, or `""` when it is missing.
@external(javascript, "./overlay_dom.ffi.mjs", "attribute")
pub fn attribute(node: Node, name: String) -> String

@external(javascript, "./overlay_dom.ffi.mjs", "has_attribute")
pub fn has_attribute(node: Node, name: String) -> Bool

/// Whether the host element carries the attribute `name` (set to anything
/// but `"false"`). For presence-only boolean attributes, which
/// `component.on_attribute_change` reports as `""` both when set and when
/// removed.
@external(javascript, "./overlay_dom.ffi.mjs", "host_has_attribute")
pub fn host_has_attribute(root: Dynamic, name: String) -> Bool

/// Trimmed text content.
@external(javascript, "./overlay_dom.ffi.mjs", "text")
pub fn text(node: Node) -> String

/// Run `callback` after `ms` milliseconds.
@external(javascript, "./overlay_dom.ffi.mjs", "after")
pub fn after(ms: Int, callback: fn() -> Nil) -> Nil

/// Run `callback` now and whenever the host's light DOM changes.
@external(javascript, "./overlay_dom.ffi.mjs", "observe")
pub fn observe(root: Dynamic, callback: fn() -> Nil) -> Nil

@external(javascript, "./overlay_dom.ffi.mjs", "unobserve")
pub fn unobserve(root: Dynamic) -> Nil

/// Call `on_enter` / `on_leave` when a mouse or pen enters or leaves the
/// host (including its open overlay, which lives inside it).
@external(javascript, "./overlay_dom.ffi.mjs", "listen_hover")
pub fn listen_hover(
  root: Dynamic,
  on_enter: fn() -> Nil,
  on_leave: fn() -> Nil,
) -> Nil

@external(javascript, "./overlay_dom.ffi.mjs", "unlisten_hover")
pub fn unlisten_hover(root: Dynamic) -> Nil

/// Register an open overlay as a dismiss layer: `outside` dismisses it on a
/// pointer press outside its host, `escape` on Escape while it is the top
/// layer. Calling it again updates the layer in place.
pub fn push_layer(
  root: Dynamic,
  outside outside: Bool,
  escape escape: Bool,
  dismiss dismiss: fn(Dismissal) -> Nil,
) -> Nil {
  do_push_layer(root, outside, escape, fn(reason) {
    dismiss(case reason {
      "escape" -> Escape
      _ -> Outside
    })
  })
}

@external(javascript, "./overlay_dom.ffi.mjs", "push_layer")
fn do_push_layer(
  root: Dynamic,
  outside: Bool,
  escape: Bool,
  dismiss: fn(String) -> Nil,
) -> Nil

@external(javascript, "./overlay_dom.ffi.mjs", "remove_layer")
pub fn remove_layer(root: Dynamic) -> Nil

/// Set `aria-*` style attributes on a node: `Ok(value)` sets, `Error(Nil)`
/// removes.
pub fn set_attributes(
  node: Node,
  attributes: List(#(String, Result(String, Nil))),
) -> Nil {
  list.each(attributes, fn(pair) {
    case pair.1 {
      Ok(value) -> set_attribute(node, pair.0, value)
      Error(Nil) -> remove_attribute(node, pair.0)
    }
  })
}

// EVENTS ----------------------------------------------------------------------

/// Decode an event's `detail` with `decoder`, but only when the event was
/// dispatched by the element the listener is on, so an overlay's handler
/// does not hear the same-named event of a widget nested inside it. When the
/// event carries no target (as in `lustre/dev/simulate`) the detail is
/// decoded as is.
pub fn own_detail(decoder: Decoder(a)) -> Decoder(a) {
  use detail <- decode.field("detail", decoder)
  use target <- decode.optional_field("target", dynamic.nil(), decode.dynamic)
  use current <- decode.optional_field(
    "currentTarget",
    dynamic.nil(),
    decode.dynamic,
  )
  case is_same(target, current) {
    True -> decode.success(detail)
    False -> decode.failure(detail, "own event")
  }
}

@external(javascript, "./overlay_dom.ffi.mjs", "is_same")
fn is_same(a: Dynamic, b: Dynamic) -> Bool

/// `"true"` or `"false"`.
pub fn bool_string(value: Bool) -> String {
  case value {
    True -> "true"
    False -> "false"
  }
}
