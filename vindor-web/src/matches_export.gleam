//// Turns the matches already in the page's model into a CSV string, so a
//// visitor can save what Jev found without the server knowing anything
//// about it.

import gleam/float
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import vindor_core/api/matches.{type Match, Contract, Match, Score}

const header = "title,agency,kind,naics,set_aside_label,state,deadline,link,route,rules_route,similarity,fit_score,capacity_score,eligible,partner"

/// One row per match, with a header row first.
pub fn matches_to_csv(matches: List(Match)) -> String {
  let rows = list.map(matches, match_to_csv_row)
  string.join([header, ..rows], "\n")
}

fn match_to_csv_row(m: Match) -> String {
  let Match(
    contract: Contract(
      title:,
      agency:,
      kind:,
      naics:,
      set_aside_label:,
      state:,
      deadline:,
      link:,
      ..,
    ),
    similarity:,
    fit: Score(score: fit_score, ..),
    capacity: Score(score: capacity_score, ..),
    eligible:,
    route:,
    rules_route:,
    partner:,
    ..,
  ) = m

  let partner_name = case partner {
    Some(p) -> p.name
    None -> ""
  }

  [
    title,
    agency,
    kind,
    naics,
    set_aside_label,
    state,
    deadline,
    link,
    route,
    rules_route,
    float.to_string(similarity),
    float.to_string(fit_score),
    float.to_string(capacity_score),
    float.to_string(eligible),
    partner_name,
  ]
  |> list.map(csv_field)
  |> string.join(",")
}

/// Quotes a CSV field when it contains a comma, a double quote or a newline,
/// doubling any double quote inside it.
pub fn csv_field(s: String) -> String {
  case
    string.contains(s, ",")
    || string.contains(s, "\"")
    || string.contains(s, "\n")
  {
    True -> "\"" <> string.replace(s, "\"", "\"\"") <> "\""
    False -> s
  }
}
