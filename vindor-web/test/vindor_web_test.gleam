import gleam/list
import gleam/option.{None, Some}
import gleam/uri
import gleeunit
import pursuit/page
import route
import vindor_core/api/pursuit as pursuit_api

pub fn main() -> Nil {
  gleeunit.main()
}

fn parse(path: String) -> route.Route {
  let assert Ok(uri) = uri.parse(path)
  route.parse(uri)
}

/// Every route survives a trip through its own URL.
pub fn route_round_trip_test() {
  let stats =
    list.map(route.problems, fn(problem) { route.Stats(route.Problem(problem)) })
  [
    route.Matches,
    route.Search,
    route.Pursuits,
    route.Pursuit(id: "cb29214cd4324f6fa4ec1f569c543131"),
    route.Monitor,
    route.Stats(route.Overview),
    route.Stats(route.Sources),
    route.Stats(route.Review),
    route.Stats(route.Letting(ccsj: "0921-02-527", date: "2026-10-07")),
    ..stats
  ]
  |> list.each(fn(r) {
    assert parse(route.to_path(r)) == r
  })
}

pub fn unknown_paths_are_not_found_test() {
  assert parse("/nope") == route.NotFound("/nope")
  assert parse("/stats/made-up") == route.NotFound("/stats/made-up")
  assert parse("/matches") == route.Matches
}

/// A deadline reads in words, and a move's button says which way it goes.
pub fn a_pursuit_reads_in_words_test() {
  assert page.days_text(Some(6)) == "Closes in 6 days"
  assert page.days_text(Some(1)) == "Closes tomorrow"
  assert page.days_text(Some(0)) == "Closes today"
  assert page.days_text(Some(-3)) == "Closed 3 days ago"
  assert page.days_text(None) == "No deadline on record"
  let to = fn(stage, label) { pursuit_api.Move(stage:, label:) }
  assert page.move_label("tracking", to("pursuing", "Pursuing"))
    == #("Move to Pursuing", True)
  assert page.move_label("pursuing", to("tracking", "Tracking"))
    == #("Back to Tracking", False)
  assert page.move_label("bid_ready", to("passed", "Passed"))
    == #("Pass (no bid)", False)
  assert page.move_label("submitted", to("won", "Won")) == #("Won", True)
  assert page.move_label("won", to("submitted", "Submitted"))
    == #("Take the result back", False)
  assert page.move_label("passed", to("tracking", "Tracking"))
    == #("Pick it up again", True)
}
