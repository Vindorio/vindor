//// The two readings of the clock the daily jobs need.

import gleam/float
import gleam/result
import gleam/string
import gleam/time/calendar
import gleam/time/duration
import gleam/time/timestamp

/// This moment in UTC, as RFC 3339. Times stored in the database are all
/// written this way, so they compare as text.
pub fn now() -> String {
  timestamp.to_rfc3339(timestamp.system_time(), calendar.utc_offset)
}

/// Today's date where this machine is, YYYY-MM-DD. Deadlines are dates, and
/// "due tomorrow" should mean tomorrow here, not in Greenwich.
pub fn today() -> String {
  timestamp.to_rfc3339(timestamp.system_time(), calendar.local_offset())
  |> string.slice(0, 10)
}

/// Whole days from `today` to `deadline` (both start with YYYY-MM-DD).
pub fn days_until(today: String, deadline: String) -> Result(Int, Nil) {
  use from <- result.try(midnight(today))
  use to <- result.map(midnight(deadline))
  float.round(duration.to_seconds(timestamp.difference(from, to)) /. 86_400.0)
}

/// Midnight UTC on a date that starts with YYYY-MM-DD.
pub fn midnight(date: String) -> Result(timestamp.Timestamp, Nil) {
  timestamp.parse_rfc3339(string.slice(date, 0, 10) <> "T00:00:00Z")
}

/// Jetstream's `time_us` (microseconds since 1970), as RFC 3339 in UTC:
/// how `records.time_us` is shown wherever a record's own time is read back.
pub fn from_unix_micros(time_us: Int) -> String {
  timestamp.from_unix_seconds_and_nanoseconds(
    time_us / 1_000_000,
    { time_us % 1_000_000 } * 1000,
  )
  |> timestamp.to_rfc3339(calendar.utc_offset)
}
