@external(javascript, "./dom.ffi.mjs", "get_hash")
pub fn get_hash() -> String

@external(javascript, "./dom.ffi.mjs", "on_hash_change")
pub fn on_hash_change(callback: fn(String) -> Nil) -> Nil

@external(javascript, "./dom.ffi.mjs", "set_root_attribute")
pub fn set_root_attribute(name: String, value: String) -> Nil

@external(javascript, "./dom.ffi.mjs", "load")
pub fn load(key: String, fallback: String) -> String

@external(javascript, "./dom.ffi.mjs", "save")
pub fn save(key: String, value: String) -> Nil

@external(javascript, "./dom.ffi.mjs", "copy")
pub fn copy(text: String) -> Nil

@external(javascript, "./dom.ffi.mjs", "scroll_top")
pub fn scroll_top() -> Nil
