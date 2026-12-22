//// The stream reader says when it is unwell. See docs/prd/members.md,
//// step 5, and docs/prd/own-network.md.

import vindor/atproto/jetstream_live

pub fn a_reader_that_is_off_is_not_a_fault_test() {
  let #(status, _) = jetstream_live.health(False, 0, 1_000_000)
  assert status == "off"
}

pub fn a_reader_that_hears_the_network_is_well_test() {
  let #(status, detail) = jetstream_live.health(True, 1_000_000 - 20, 1_000_000)
  assert status == "ok"
  assert detail == "heard from the stream 20 s ago"
}

pub fn a_reader_that_never_connected_or_went_silent_fails_test() {
  let #(never, _) = jetstream_live.health(True, 0, 1_000_000)
  assert never == "fail"
  let after = jetstream_live.silent_after_s + 1
  let #(silent, detail) =
    jetstream_live.health(True, 1_000_000 - after, 1_000_000)
  assert silent == "fail"
  assert detail == "nothing from the stream for 121 s"
  // The watchdog uses the same line: at the limit it waits, past it it acts.
  assert !jetstream_live.silent(
    1_000_000 - jetstream_live.silent_after_s,
    1_000_000,
  )
  assert jetstream_live.silent(1_000_000 - after, 1_000_000)
}

/// Vindor's network is quiet for hours: the reader pings, and counts the
/// connection heard when anything came back since the last ping.
pub fn a_quiet_stream_that_answers_pings_is_heard_test() {
  assert jetstream_live.answered(before: Ok(100), now: Ok(106))
  // Nothing came back: not heard, and after the silent window, reconnected.
  assert !jetstream_live.answered(before: Ok(106), now: Ok(106))
  // The first ping has nothing to compare with; a socket with no count
  // claims nothing.
  assert !jetstream_live.answered(before: Error(Nil), now: Ok(106))
  assert !jetstream_live.answered(before: Ok(106), now: Error(Nil))
}
