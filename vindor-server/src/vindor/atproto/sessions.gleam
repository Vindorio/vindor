//// Where sign-ins are kept. Unlike `records`, these are not derived from
//// the log and can't be rebuilt: they hold a member's tokens and the key
//// the tokens are bound to. Losing them only means signing in again.
////
//// Tokens, keys and the PKCE verifier are sealed (`vindor/atproto/vault`)
//// before they are written. Ported from vindor/atproto (Postgres there).

import gleam/dynamic/decode
import gleam/list
import gleam/option.{type Option}
import gleam/result
import sqlight.{type Connection}
import vindor/atproto/dpop
import vindor/atproto/note
import vindor/atproto/oauth.{type Pending, type Session, Pending, Session}
import vindor/atproto/vault.{type Vault}

pub const schema = "
create table if not exists oauth_requests (
  state text primary key, did text not null, handle text not null,
  pds text not null, issuer text not null, token_endpoint text not null,
  verifier text not null, dpop_private text not null, dpop_x text not null,
  dpop_y text not null, nonce text, return_to text not null,
  created_at integer not null default (unixepoch()));
create table if not exists oauth_sessions (
  id text primary key, did text not null, handle text not null,
  pds text not null, issuer text not null, token_endpoint text not null,
  access_token text not null, refresh_token text,
  dpop_private text not null, dpop_x text not null, dpop_y text not null,
  auth_nonce text, pds_nonce text, expires_at integer not null,
  created_at integer not null default (unixepoch()));
"

pub fn save_pending(
  conn: Connection,
  keys: Vault,
  p: Pending,
) -> Result(Nil, sqlight.Error) {
  let #(private, x, y) = dpop.encode(p.key)
  // Sign-ins nobody came back from are dropped after an hour.
  use _ <- result.try(
    exec(
      conn,
      "delete from oauth_requests where created_at < unixepoch() - 3600",
      [],
    ),
  )
  exec(
    conn,
    "insert into oauth_requests (state, did, handle, pds, issuer,
       token_endpoint, verifier, dpop_private, dpop_x, dpop_y, nonce, return_to)
     values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    [
      sqlight.text(p.state),
      sqlight.text(p.did),
      sqlight.text(p.handle),
      sqlight.text(p.pds),
      sqlight.text(p.issuer),
      sqlight.text(p.token_endpoint),
      sqlight.text(vault.seal(keys, p.verifier)),
      sqlight.text(vault.seal(keys, private)),
      sqlight.text(x),
      sqlight.text(y),
      sqlight.nullable(sqlight.text, p.nonce),
      sqlight.text(p.return_to),
    ],
  )
}

/// Fetch and remove a pending sign-in: each `state` can be used once.
pub fn take_pending(
  conn: Connection,
  keys: Vault,
  state: String,
) -> Result(Option(Pending), sqlight.Error) {
  sqlight.query(
    "delete from oauth_requests where state = ?
     returning state, did, handle, pds, issuer, token_endpoint, verifier,
               dpop_private, dpop_x, dpop_y, nonce, return_to",
    on: conn,
    with: [sqlight.text(state)],
    expecting: {
      use state <- decode.field(0, decode.string)
      use did <- decode.field(1, decode.string)
      use handle <- decode.field(2, decode.string)
      use pds <- decode.field(3, decode.string)
      use issuer <- decode.field(4, decode.string)
      use token_endpoint <- decode.field(5, decode.string)
      use verifier <- sealed_at(6, keys)
      use key <- key_at(7, keys)
      use nonce <- decode.field(10, decode.optional(decode.string))
      use return_to <- decode.field(11, decode.string)
      decode.success(Pending(
        state:,
        did:,
        handle:,
        pds:,
        issuer:,
        token_endpoint:,
        verifier:,
        key:,
        nonce:,
        return_to:,
      ))
    },
  )
  |> result.map(fn(rows) { list.first(rows) |> option.from_result })
}

/// Insert or update a session (tokens and nonces change as it is used).
pub fn save(
  conn: Connection,
  keys: Vault,
  s: Session,
) -> Result(Nil, sqlight.Error) {
  let #(private, x, y) = dpop.encode(s.key)
  exec(
    conn,
    "insert into oauth_sessions (id, did, handle, pds, issuer, token_endpoint,
       access_token, refresh_token, dpop_private, dpop_x, dpop_y, auth_nonce,
       pds_nonce, expires_at)
     values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
     on conflict (id) do update set
       access_token = excluded.access_token,
       refresh_token = excluded.refresh_token,
       auth_nonce = excluded.auth_nonce, pds_nonce = excluded.pds_nonce,
       expires_at = excluded.expires_at",
    [
      sqlight.text(s.id),
      sqlight.text(s.did),
      sqlight.text(s.handle),
      sqlight.text(s.pds),
      sqlight.text(s.issuer),
      sqlight.text(s.token_endpoint),
      sqlight.text(vault.seal(keys, s.access_token)),
      sqlight.nullable(
        sqlight.text,
        option.map(s.refresh_token, vault.seal(keys, _)),
      ),
      sqlight.text(vault.seal(keys, private)),
      sqlight.text(x),
      sqlight.text(y),
      sqlight.nullable(sqlight.text, s.auth_nonce),
      sqlight.nullable(sqlight.text, s.pds_nonce),
      sqlight.int(s.expires_at),
    ],
  )
}

pub fn get(
  conn: Connection,
  keys: Vault,
  id: String,
) -> Result(Option(Session), sqlight.Error) {
  sqlight.query(
    "select id, did, handle, pds, issuer, token_endpoint, access_token,
            refresh_token, dpop_private, dpop_x, dpop_y, auth_nonce, pds_nonce,
            expires_at
     from oauth_sessions where id = ?",
    on: conn,
    with: [sqlight.text(id)],
    expecting: {
      use id <- decode.field(0, decode.string)
      use did <- decode.field(1, decode.string)
      use handle <- decode.field(2, decode.string)
      use pds <- decode.field(3, decode.string)
      use issuer <- decode.field(4, decode.string)
      use token_endpoint <- decode.field(5, decode.string)
      use access_token <- sealed_at(6, keys)
      use sealed_refresh <- decode.field(7, decode.optional(decode.string))
      // A refresh token that can't be opened is treated as absent: the
      // session then simply ends when its access token does.
      let refresh_token =
        option.then(sealed_refresh, fn(sealed) {
          option.from_result(vault.open(keys, sealed))
        })
      use key <- key_at(8, keys)
      use auth_nonce <- decode.field(11, decode.optional(decode.string))
      use pds_nonce <- decode.field(12, decode.optional(decode.string))
      use expires_at <- decode.field(13, decode.int)
      decode.success(Session(
        id:,
        did:,
        handle:,
        pds:,
        issuer:,
        token_endpoint:,
        access_token:,
        refresh_token:,
        key:,
        auth_nonce:,
        pds_nonce:,
        expires_at:,
      ))
    },
  )
  |> result.map(fn(rows) { list.first(rows) |> option.from_result })
}

pub fn delete(conn: Connection, id: String) -> Result(Nil, sqlight.Error) {
  exec(conn, "delete from oauth_sessions where id = ?", [sqlight.text(id)])
}

fn exec(
  conn: Connection,
  sql: String,
  with: List(sqlight.Value),
) -> Result(Nil, sqlight.Error) {
  sqlight.query(sql, on: conn, with:, expecting: decode.success(Nil))
  |> result.replace(Nil)
}

/// Decode a sealed text column. A value that can't be opened fails the
/// row, which callers treat as "no such sign-in".
fn sealed_at(
  index: Int,
  keys: Vault,
  next: fn(String) -> decode.Decoder(a),
) -> decode.Decoder(a) {
  use sealed <- decode.field(index, decode.string)
  case vault.open(keys, sealed) {
    Ok(text) -> next(text)
    Error(_) -> {
      // Every stored sign-in fails this way after the secret key changes.
      note.warning(
        "auth",
        "a stored sign-in value can't be opened; has VINDOR_SECRET_KEY changed?",
        [],
      )
      decode.failure("", "a sealed value") |> decode.then(next)
    }
  }
}

/// Decode the three key columns starting at `index`. The private part is
/// sealed.
fn key_at(
  index: Int,
  keys: Vault,
  next: fn(dpop.Key) -> decode.Decoder(a),
) -> decode.Decoder(a) {
  use private <- sealed_at(index, keys)
  use x <- decode.field(index + 1, decode.string)
  use y <- decode.field(index + 2, decode.string)
  case dpop.decode(private, x, y) {
    Ok(key) -> next(key)
    Error(_) ->
      decode.failure(dpop.Key(<<>>, <<>>, <<>>), "a stored key")
      |> decode.then(next)
  }
}
