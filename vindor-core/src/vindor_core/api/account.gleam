//// What /api/me sends, as the page reads it: who is signed in, whether this
//// copy has sign-in at all, whether the visitor may save a profile, and
//// whether accounts can be looked up from outside (`public_accounts`). The
//// server's answer is checked against this decoder in vindor-server's
//// api_test.

import gleam/dynamic/decode
import gleam/option.{type Option, None, Some}

pub type Me {
  Me(did: String, handle: String)
}

/// On the public copy only a signed-in member may save a profile, and it is
/// their own. `public_accounts` lets the page link to an outside viewer.
pub type Account {
  Account(me: Option(Me), signin: Bool, can_edit: Bool, public_accounts: Bool)
}

/// `default` stands in for `signin` and `can_edit` when an older server
/// leaves them out. The page passes "this copy is not read-only".
pub fn me_decoder(default default: Bool) -> decode.Decoder(Account) {
  use signed_in <- decode.field("signed_in", decode.bool)
  use signin <- decode.optional_field("signin", default, decode.bool)
  use can_edit <- decode.optional_field("can_edit", default, decode.bool)
  use public_accounts <- decode.optional_field(
    "public_accounts",
    False,
    decode.bool,
  )
  case signed_in {
    False ->
      decode.success(Account(me: None, signin:, can_edit:, public_accounts:))
    True -> {
      use did <- decode.field("did", decode.string)
      use handle <- decode.field("handle", decode.string)
      decode.success(Account(
        me: Some(Me(did:, handle:)),
        signin:,
        can_edit:,
        public_accounts:,
      ))
    }
  }
}
