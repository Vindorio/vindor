//// Stand-ins for the parts of sign-in that need a real account: a member's
//// server that says yes, and a stored session nobody typed a password for.
//// Only the tests and the dev server (`gleam dev`) use them; nothing in
//// `dev/` or `test/` is in the build that ships.

import gleam/option.{None}
import sqlight.{type Connection}
import vindor/atproto/account.{type Auth}
import vindor/atproto/dpop
import vindor/atproto/going
import vindor/atproto/oauth
import vindor/atproto/repo
import vindor/atproto/sessions
import wisp

/// The server a made-up member's session names.
pub const made_up = "https://pds.example"

/// A member's server that stores nothing and says yes: a new record gets a
/// key of its own, a replaced one keeps its key, and a read finds nothing.
pub fn pds() -> going.Pds {
  let written = fn(session: oauth.Session, collection, rkey) {
    Ok(#(
      repo.Written(
        uri: "at://" <> session.did <> "/" <> collection <> "/" <> rkey,
        cid: "bafyfake" <> rkey,
      ),
      session,
    ))
  }
  going.Pds(
    get: fn(session, _collection, _rkey) { Ok(#(None, session)) },
    create: fn(session, collection, _record) {
      written(session, collection, "3k" <> wisp.random_string(8))
    },
    put: fn(session, collection, rkey, _record) {
      written(session, collection, rkey)
    },
    delete: fn(session, _collection, _rkey) { Ok(session) },
  )
}

/// Sign an account in the way a finished OAuth round trip would: a stored
/// session under `id`, which is what the `vindor_session` cookie holds.
pub fn sign_in(
  conn: Connection,
  auth: Auth,
  id: String,
  did: String,
  handle: String,
) -> Result(Nil, sqlight.Error) {
  sessions.save(
    conn,
    auth.vault,
    oauth.Session(
      id:,
      did:,
      handle:,
      pds: made_up,
      issuer: made_up,
      token_endpoint: made_up <> "/oauth/token",
      access_token: "not a real token",
      refresh_token: None,
      key: dpop.generate(),
      auth_nonce: None,
      pds_nonce: None,
      expires_at: 4_000_000_000,
    ),
  )
}
