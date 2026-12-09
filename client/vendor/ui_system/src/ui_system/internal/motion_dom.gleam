//// DOM helpers for the motion and overlay widgets (ticker, reveal, dialog,
//// toaster). `root` is the shadow root Lustre passes to
//// `effect.before_paint` / `effect.after_paint`. Outside a browser every
//// function does nothing.

import gleam/dynamic.{type Dynamic}

/// Milliseconds on the same clock as `event.timeStamp`.
@external(javascript, "./motion_dom.ffi.mjs", "now")
pub fn now() -> Float {
  0.0
}

/// Call `callback` after `ms` milliseconds.
@external(javascript, "./motion_dom.ffi.mjs", "after")
pub fn after(_ms: Int, _callback: fn() -> Nil) -> Nil {
  Nil
}

@external(javascript, "./motion_dom.ffi.mjs", "prefers_reduced_motion")
pub fn prefers_reduced_motion() -> Bool {
  False
}

/// Call `on_frame(progress)` every animation frame while progress runs from
/// 0.0 to 1.0 over `duration` ms. With reduced motion it is called once, with
/// 1.0.
@external(javascript, "./motion_dom.ffi.mjs", "animate")
pub fn animate(_duration: Int, on_frame: fn(Float) -> Nil) -> Nil {
  on_frame(1.0)
}

/// Report whether the host element is in the viewport, each time it changes.
@external(javascript, "./motion_dom.ffi.mjs", "observe_visibility")
pub fn observe_visibility(_root: Dynamic, _callback: fn(Bool) -> Nil) -> Nil {
  Nil
}

@external(javascript, "./motion_dom.ffi.mjs", "unobserve_visibility")
pub fn unobserve_visibility(_root: Dynamic) -> Nil {
  Nil
}

/// Open (`showModal`) or close the host's `<dialog>` child. `dismiss(reason)`
/// runs on Escape (`"escape"`), a backdrop click (`"backdrop"`), a
/// `[data-ui-dialog-close]` click (`"button"`, or the attribute's value) and
/// an unrequested close (`"close"`).
@external(javascript, "./motion_dom.ffi.mjs", "sync_dialog")
pub fn sync_dialog(
  _root: Dynamic,
  _open: Bool,
  _dismiss: fn(String) -> Nil,
) -> Nil {
  Nil
}

/// Dispatch a `CustomEvent` on `window` whose `detail` is a JSON string.
@external(javascript, "./motion_dom.ffi.mjs", "send_window_event")
pub fn send_window_event(_name: String, _json: String) -> Nil {
  Nil
}

/// Listen for `send_window_event` events on behalf of the host; `callback`
/// gets the parsed detail and the time. Listening again replaces the
/// listener.
@external(javascript, "./motion_dom.ffi.mjs", "listen_window")
pub fn listen_window(
  _root: Dynamic,
  _name: String,
  _callback: fn(Dynamic, Float) -> Nil,
) -> Nil {
  Nil
}

@external(javascript, "./motion_dom.ffi.mjs", "unlisten_window")
pub fn unlisten_window(_root: Dynamic, _name: String) -> Nil {
  Nil
}
