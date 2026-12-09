//// DOM helpers for `<lustre-ui-toggle>`, whose host element is the button.

import gleam/dynamic.{type Dynamic}
import lustre/effect.{type Effect}

/// Call `press` when the host is clicked or gets Enter / Space. Listens
/// once per element, however often it runs.
pub fn listen(press: msg) -> Effect(msg) {
  use dispatch, root <- effect.before_paint
  do_listen(root, fn() { dispatch(press) })
}

/// Put `role="button"`, the tab stop, `aria-pressed` and `aria-disabled` on
/// the host.
pub fn sync(pressed: Bool, disabled: Bool) -> Effect(msg) {
  use _, root <- effect.before_paint
  do_sync(root, pressed, disabled)
}

/// Read a presence-only attribute from the host and hand it to `to_msg`.
pub fn read_attribute(name: String, to_msg: fn(Bool) -> msg) -> Effect(msg) {
  use dispatch, root <- effect.before_paint
  dispatch(to_msg(has_attribute(root, name)))
}

@external(javascript, "./toggle_dom.ffi.mjs", "listen")
fn do_listen(root: Dynamic, press: fn() -> Nil) -> Nil

@external(javascript, "./toggle_dom.ffi.mjs", "sync")
fn do_sync(root: Dynamic, pressed: Bool, disabled: Bool) -> Nil

@external(javascript, "./toggle_dom.ffi.mjs", "has_attribute")
fn has_attribute(root: Dynamic, name: String) -> Bool
