//// Your business profile kept in this browser. The public copy of the site
//// stores nothing of yours on the server, so the page keeps the profile
//// itself and sends it along when it asks for matches.

import gleam/json
import vindor_core/api/matches.{
  type Profile, Profile, profile_body, profile_decoder,
}

const key = "vindor.profile.v1"

/// The profile saved in this browser, if there is one.
pub fn saved_profile() -> Result(Profile, Nil) {
  decode_saved(storage_get(key))
}

/// Keep this profile in the browser, in place of any saved before. If the
/// browser refuses (private mode, storage blocked), it just isn't kept.
pub fn save_profile_locally(p: Profile) -> Nil {
  let _kept = storage_set(key, profile_body(p) |> json.to_string)
  Nil
}

/// Read a stored profile back. Nothing stored, or text that isn't a profile,
/// is an error. A stored profile is always your own.
pub fn decode_saved(stored: String) -> Result(Profile, Nil) {
  case json.parse(stored, profile_decoder()) {
    Ok(p) -> Ok(Profile(..p, own: True))
    Error(_) -> Error(Nil)
  }
}

@external(javascript, "./client_ffi.mjs", "storage_get")
fn storage_get(key: String) -> String

@external(javascript, "./client_ffi.mjs", "storage_set")
fn storage_set(key: String, value: String) -> Bool
