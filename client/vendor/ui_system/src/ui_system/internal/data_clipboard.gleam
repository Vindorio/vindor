//// Clipboard and timer access for `ui_system/copy_button`. Both do nothing
//// outside a browser.

@external(javascript, "./data_clipboard.ffi.mjs", "write_text")
pub fn write_text(_text: String) -> Nil {
  Nil
}

@external(javascript, "./data_clipboard.ffi.mjs", "set_timeout")
pub fn set_timeout(_ms: Int, _callback: fn() -> Nil) -> Nil {
  Nil
}
