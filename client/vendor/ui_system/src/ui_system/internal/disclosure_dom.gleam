//// DOM helpers for the disclosure widgets: moving focus inside a shadow
//// root, measuring the tabs indicator, and telling a widget's own `change`
//// event apart from one that bubbled up from slotted content.

import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode.{type Decoder}
import lustre/effect.{type Effect}

/// Focus the first element in the component's shadow root that matches
/// `selector`, once the next render is on the page.
pub fn focus(selector: String) -> Effect(msg) {
  use _, root <- effect.before_paint
  do_focus(root, selector)
}

/// Place the tabs indicator (`.ui-tabs-indicator`) under the selected tab
/// (`[aria-selected="true"]`) by setting `--_x`, `--_y`, `--_w` and `--_h`
/// on it.
pub fn sync_indicator() -> Effect(msg) {
  use _, root <- effect.before_paint
  do_sync_indicator(root)
}

/// Re-place the tabs indicator whenever the tab list or a tab changes size
/// (fonts loading, labels changing, the page resizing). Safe to run more
/// than once: the root keeps a single observer.
pub fn watch_indicator() -> Effect(msg) {
  use _, root <- effect.after_paint
  do_watch_indicator(root)
}

/// Decode an event's `detail` with `decoder`, but only when the event was
/// dispatched by the element the listener is on. A widget's `change` event
/// bubbles, so without this check an outer accordion would also hear the
/// `change` of an accordion nested in one of its panels (or a native
/// `change` from an `<input>` there). When the event carries no target (as in
/// `lustre/dev/simulate`), the detail is decoded as is.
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

/// Dispatch the event `event` with detail `{ name: value }` on the host's
/// light-DOM child in slot `slot`, after the next render. It bubbles to the
/// host, so a listener on either hears it.
pub fn dispatch_on_slotted(
  slot: String,
  event: String,
  value: String,
) -> Effect(msg) {
  use _, root <- effect.after_paint
  do_dispatch_on_slotted(root, slot, event, value)
}

@external(javascript, "./disclosure_dom.ffi.mjs", "dispatch_on_slotted")
fn do_dispatch_on_slotted(
  root: Dynamic,
  slot: String,
  event: String,
  value: String,
) -> Nil

@external(javascript, "./disclosure_dom.ffi.mjs", "is_same")
fn is_same(a: Dynamic, b: Dynamic) -> Bool

@external(javascript, "./disclosure_dom.ffi.mjs", "focus")
fn do_focus(root: Dynamic, selector: String) -> Nil

@external(javascript, "./disclosure_dom.ffi.mjs", "sync_indicator")
fn do_sync_indicator(root: Dynamic) -> Nil

@external(javascript, "./disclosure_dom.ffi.mjs", "watch_indicator")
fn do_watch_indicator(root: Dynamic) -> Nil
