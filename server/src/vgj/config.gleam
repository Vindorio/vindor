//// Where the server listens, and whether it takes writes. Each reads the
//// environment through `env`, so the tests can hand it a pretend one.
////
//// - `PORT` is what a host such as Railway sets. With it the server listens
////   on every interface (`0.0.0.0`), because the host's proxy is not on this
////   machine.
//// - Without it, `VGJ_PORT` (3000) on `127.0.0.1`: only this computer.
//// - `VGJ_HOST` overrides the interface either way.
//// - `VGJ_READONLY=1` is the public site: every write under `/api` is
////   refused and the client hides the buttons that would make one.

import gleam/int
import gleam/result
import gleam/string

pub type Env =
  fn(String) -> Result(String, Nil)

pub const default_port = 3000

pub fn port(env: Env) -> Int {
  env("PORT")
  |> result.lazy_or(fn() { env("VGJ_PORT") })
  |> result.try(fn(text) { int.parse(string.trim(text)) })
  |> result.unwrap(default_port)
}

pub fn host(env: Env) -> String {
  case env("VGJ_HOST"), env("PORT") {
    Ok(host), _ if host != "" -> host
    _, Ok(_) -> "0.0.0.0"
    _, Error(Nil) -> "127.0.0.1"
  }
}

pub fn readonly(env: Env) -> Bool {
  flag(env, "VGJ_READONLY")
}

/// Whether the server runs pull, ingest and stats by itself once a day
/// (`vgj/refresh`). The Docker image turns it on; `make run` leaves it to
/// you and `make daily`.
pub fn daily_refresh(env: Env) -> Bool {
  flag(env, "VGJ_DAILY_REFRESH")
}

/// Run the refresh as soon as the server starts, even when the data is
/// already there. For trying the refresh by hand on a host.
pub fn refresh_on_boot(env: Env) -> Bool {
  flag(env, "VGJ_REFRESH_ON_BOOT")
}

/// Whether the server reads the AT Protocol Jetstream into the event log
/// (`vgj/atproto/jetstream_live`). Off unless asked for, so tests and the
/// public site open no socket.
pub fn jetstream(env: Env) -> Bool {
  flag(env, "VGJ_JETSTREAM")
}

fn flag(env: Env, name: String) -> Bool {
  case env(name) |> result.map(string.trim) |> result.map(string.lowercase) {
    Ok("1") | Ok("true") | Ok("yes") | Ok("on") -> True
    _ -> False
  }
}
