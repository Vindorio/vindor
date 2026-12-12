//// Which copy of Vindor served this page.

/// True on the public, read-only copy (`VINDOR_READONLY=1`): the server marks
/// the page `<html data-readonly>` and refuses every write under `/api`, so
/// the screens leave out every button that would write or ask Jev.
@external(javascript, "./client_ffi.mjs", "readonly")
pub fn readonly() -> Bool
