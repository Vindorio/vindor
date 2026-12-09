//// ui_system: a Lustre component library. Plain elements are view functions
//// in `ui_system/*`; interactive widgets are custom elements that must be
//// registered once in the browser before use.
////
//// Serve `priv/static/ui_system.css` (tokens + every component's styles)
//// and call `register()` (or `register_all()`, the same thing) at startup.

import gleam/list
import gleam/result
import lustre
import ui_system/accordion
import ui_system/collapse
import ui_system/combobox
import ui_system/copy_button
import ui_system/dialog
import ui_system/menu
import ui_system/popover
import ui_system/reveal
import ui_system/tabs
import ui_system/ticker
import ui_system/toast
import ui_system/toggle
import ui_system/toggle_group
import ui_system/tooltip

/// Register every custom element. Safe to call more than once; returns the
/// first error if any registration fails (for example outside a browser).
pub fn register_all() -> Result(Nil, lustre.Error) {
  [
    accordion.register,
    collapse.register,
    combobox.register,
    copy_button.register,
    dialog.register,
    menu.register,
    popover.register,
    reveal.register,
    tabs.register,
    ticker.register,
    toast.register,
    toggle.register,
    toggle_group.register,
    tooltip.register,
  ]
  |> list.try_each(fn(register) { register() })
  |> result.map(fn(_) { Nil })
}

/// lustre_ui's name for `register_all`: register every custom element.
pub fn register() -> Result(Nil, lustre.Error) {
  register_all()
}
