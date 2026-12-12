//// Keep a piece of long-running work going: run it in its own process and,
//// whenever that process ends, say why and start it again. Ported from
//// vindor/atproto's `worker`.
////
//// The wait before a restart doubles from 3 s up to a minute while the work
//// keeps dying young, so a fault that won't clear leaves a line a minute in
//// the log instead of twenty.

import gleam/erlang/process
import gleam/int
import vindor/atproto/note

/// A run this long counts as healthy: the next restart waits 3 s again.
const settled_ms = 60_000

/// Run `work` forever under `name` in a new process. Returns at once.
pub fn start(name: String, work: fn() -> Nil) -> Nil {
  process.spawn_unlinked(fn() { supervise(name, work) })
  Nil
}

/// Run `work` forever under `name`. Never returns.
pub fn supervise(name: String, work: fn() -> Nil) -> Nil {
  run(name, work, 0, 0)
}

fn run(name: String, work: fn() -> Nil, restarts: Int, failures: Int) -> Nil {
  let started = note.monotonic_ms()
  note.info("worker", "started", [
    #("worker", name),
    note.int("restarts", restarts),
  ])
  let pid = process.spawn_unlinked(fn() { quietly(work) })
  let monitor = process.monitor(pid)
  let reason =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(down) {
      case down {
        process.ProcessDown(reason:, ..) -> reason
        process.PortDown(reason:, ..) -> reason
      }
    })
    |> process.selector_receive_forever
  let ran = note.monotonic_ms() - started
  let failures = case ran >= settled_ms {
    True -> 0
    False -> failures
  }
  let wait = backoff_ms(failures)
  let fields = [
    #("worker", name),
    #("reason", describe_exit(reason)),
    note.int("ran_ms", ran),
    note.int("restart_in_ms", wait),
  ]
  case reason {
    // The work chose to end, e.g. a connection closed by the other side.
    process.Normal -> note.warning("worker", "stopped", fields)
    _ -> note.error("worker", "stopped", fields)
  }
  process.sleep(wait)
  run(name, work, restarts + 1, failures + 1)
}

/// How long to wait before the next try after `failures` in a row:
/// 3 s, 6 s, 12 s, 24 s, 48 s, then a minute.
pub fn backoff_ms(failures: Int) -> Int {
  case failures {
    n if n <= 0 -> 3000
    n if n >= 5 -> 60_000
    n -> int.min(60_000, 3000 * int.bitwise_shift_left(1, n))
  }
}

/// Why a process ended, as one line.
pub fn describe_exit(reason: process.ExitReason) -> String {
  case reason {
    process.Normal -> "returned"
    process.Killed -> "killed"
    process.Abnormal(reason) -> describe_abnormal(reason)
  }
}

@external(erlang, "vindor_atproto_ffi", "describe_exit")
fn describe_abnormal(reason: a) -> String

@external(erlang, "vindor_atproto_ffi", "quietly")
fn quietly(work: fn() -> Nil) -> Nil

/// End the calling worker's process with `reason`, to be started again.
/// Unlike a panic this leaves no crash report: the supervisor's "stopped"
/// line, which carries the reason, is the whole record.
@external(erlang, "vindor_atproto_ffi", "give_up")
pub fn give_up(reason: String) -> a
