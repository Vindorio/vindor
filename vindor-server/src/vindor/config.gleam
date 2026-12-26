//// Where the server listens, and whether it takes writes. Each reads the
//// environment through `env`, so the tests can hand it a pretend one.
////
//// - `PORT` is what a host such as Railway sets. With it the server listens
////   on every interface (`0.0.0.0`), because the host's proxy is not on this
////   machine.
//// - Without it, `VINDOR_PORT` (3000) on `127.0.0.1`: only this computer.
//// - `VINDOR_HOST` overrides the interface either way.
//// - `VINDOR_READONLY=1` is the public site: every write under `/api` is
////   refused and the client hides the buttons that would make one.
//// - `VINDOR_JEV_DAILY` is how many paid questions Jev may be asked in one
////   day (UTC). After that the rules decide until the next day. The public
////   site gets 5,000 unless it is set; your own computer has no limit.
////   `0` turns Jev off.
////
//// Vindor's own network, rookery, where members' accounts live. Each
//// defaults to a rookery on this computer (`make dev` starts one):
////
//// - `VINDOR_PDS_URL` (`http://localhost:2583`): the account server. Sign-in
////   starts there, and only accounts it holds may sign in.
//// - `VINDOR_PLC_URL` (`http://localhost:2583/plc`): where `did:plc`
////   identity documents are read. Rookery's stand-in locally; the public
////   directory, `https://plc.directory`, in production.
//// - `VINDOR_STREAM_URL` (`ws://localhost:2583/subscribe`): the
////   Jetstream-shaped stream the reader follows.
//// - `VINDOR_PUBLIC_ACCOUNTS=1`: the account server's identities can be
////   looked up from outside (rookery with a real PLC directory), so the
////   welcome card links to an outside viewer, pdsls.dev. Off by default:
////   a local rookery's accounts resolve only on this computer.

import envoy
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

pub type Env =
  fn(String) -> Result(String, Nil)

pub const default_port = 3000

/// An environment variable. Every `VINDOR_X` used to be `VGJ_X` (the repo
/// was vindor-gleam-jev). A host may still set the old name, and while it
/// does, the old name wins: the Docker image sets defaults under the new
/// names, and a default must not override what the host chose. This matters
/// most for the database paths and for `VINDOR_READONLY`: a public copy must
/// not open an empty database or start taking writes because a variable was
/// renamed. A host that has moved to the new names removes the old ones.
pub fn get(name: String) -> Result(String, Nil) {
  lookup(envoy.get, name)
}

pub fn lookup(env: Env, name: String) -> Result(String, Nil) {
  case name {
    "VINDOR_" <> rest ->
      env("VGJ_" <> rest) |> result.lazy_or(fn() { env(name) })
    _ -> env(name)
  }
}

/// Whether people can sign in on this copy. Always on your own computer.
/// On the public copy only once `VINDOR_OAUTH_URL` says where the internet
/// reaches it (a sign-in has to come back to that address), or when it only
/// listens on this computer, where the localhost client works.
pub fn signin(env: Env) -> Bool {
  !readonly(env)
  || result.is_ok(lookup(env, "VINDOR_OAUTH_URL"))
  || host(env) == "127.0.0.1"
}

pub fn port(env: Env) -> Int {
  env("PORT")
  |> result.lazy_or(fn() { lookup(env, "VINDOR_PORT") })
  |> result.try(fn(text) { int.parse(string.trim(text)) })
  |> result.unwrap(default_port)
}

pub fn host(env: Env) -> String {
  case lookup(env, "VINDOR_HOST"), env("PORT") {
    Ok(host), _ if host != "" -> host
    _, Ok(_) -> "0.0.0.0"
    _, Error(Nil) -> "127.0.0.1"
  }
}

pub fn readonly(env: Env) -> Bool {
  flag(env, "VINDOR_READONLY")
}

/// Enough for about 400 businesses a day: one new business asks 12.
pub const default_public_jev_daily = 5000

/// The most questions Jev may be asked in a day, or `None` for no limit. A
/// value that is not a whole number counts as unset, so on the public copy a
/// typo falls back to the limit and never lifts it.
pub fn jev_daily(env: Env) -> Option(Int) {
  let set =
    lookup(env, "VINDOR_JEV_DAILY")
    |> result.try(fn(text) { int.parse(string.trim(text)) })
  case set, readonly(env) {
    Ok(most), _ -> Some(int.max(most, 0))
    Error(Nil), True -> Some(default_public_jev_daily)
    Error(Nil), False -> None
  }
}

/// Whether the server runs pull, ingest and stats by itself once a day
/// (`vindor/ops/refresh`). The Docker image turns it on; `make run` leaves it to
/// you and `make daily`.
pub fn daily_refresh(env: Env) -> Bool {
  flag(env, "VINDOR_DAILY_REFRESH")
}

/// Run the refresh as soon as the server starts, even when the data is
/// already there. For trying the refresh by hand on a host.
pub fn refresh_on_boot(env: Env) -> Bool {
  flag(env, "VINDOR_REFRESH_ON_BOOT")
}

/// Whether the daily refresh also runs the owner's alert
/// (`vindor/alerts/alert`). Off unless asked for, and never on a read-only
/// copy.
pub fn daily_alert(env: Env) -> Bool {
  flag(env, "VINDOR_DAILY_ALERT") && !readonly(env)
}

/// Whether the server reads the AT Protocol Jetstream into the event log
/// (`vindor/atproto/jetstream_live`). Off unless asked for, so tests and the
/// public site open no socket.
pub fn jetstream(env: Env) -> Bool {
  flag(env, "VINDOR_JETSTREAM")
}

/// Whether members' accounts can be looked up from outside this server.
pub fn public_accounts(env: Env) -> Bool {
  flag(env, "VINDOR_PUBLIC_ACCOUNTS")
}

pub const default_pds_url = "http://localhost:2583"

pub const default_plc_url = "http://localhost:2583/plc"

pub const default_stream_url = "ws://localhost:2583/subscribe"

/// The account server members sign in at, without a trailing slash.
pub fn pds_url(env: Env) -> String {
  url(env, "VINDOR_PDS_URL", default_pds_url)
}

/// The PLC directory, without a trailing slash: a document is at
/// `<this>/<did>`.
pub fn plc_url(env: Env) -> String {
  url(env, "VINDOR_PLC_URL", default_plc_url)
}

/// The Jetstream-shaped stream, `ws://` or `wss://`, up to `/subscribe`.
pub fn stream_url(env: Env) -> String {
  url(env, "VINDOR_STREAM_URL", default_stream_url)
}

fn url(env: Env, name: String, default: String) -> String {
  let value = case lookup(env, name) |> result.map(string.trim) {
    Ok(value) if value != "" -> value
    _ -> default
  }
  case string.ends_with(value, "/") {
    True -> string.drop_end(value, 1)
    False -> value
  }
}

fn flag(env: Env, name: String) -> Bool {
  case
    lookup(env, name) |> result.map(string.trim) |> result.map(string.lowercase)
  {
    Ok("1") | Ok("true") | Ok("yes") | Ok("on") -> True
    _ -> False
  }
}
