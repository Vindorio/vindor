//// Export CSV on the Matches page: the pure CSV-building helpers, so they
//// can be checked without a browser.

import gleam/option.{None, Some}
import gleam/string
import matches_export.{csv_field, matches_to_csv}
import vindor_core/api/matches.{
  type Match, Contract, Evidence, Match, Partner, Score,
}

fn contract(title: String) -> matches.Contract {
  Contract(
    id: "c1",
    title:,
    agency: "GSA",
    kind: "SOLICITATION",
    naics: "541511",
    set_aside_label: "Small Business",
    state: "DC",
    deadline: "2026-01-15",
    link: "https://sam.gov/opp/c1",
    excerpt: "",
  )
}

fn score(value: Float) -> matches.Score {
  Score(score: value, top: 5, label: "fits")
}

fn match_with(title: String, partner: option.Option(matches.Partner)) -> Match {
  Match(
    contract: contract(title),
    similarity: 0.9,
    rank: 1.0,
    source: "vector",
    source_detail: "",
    fit: score(0.8),
    capacity: score(0.7),
    eligible: 1.0,
    route: "prime",
    route_confidence: 0.95,
    rules_route: "team",
    partner:,
    evidence: Evidence([], [], 1.0, 0.0, 0, 0, 0),
  )
}

pub fn matches_to_csv_has_a_header_row_test() {
  let assert [header, ..] = matches_to_csv([]) |> string.split("\n")
  assert header
    == "title,agency,kind,naics,set_aside_label,state,deadline,link,route,rules_route,similarity,fit_score,capacity_score,eligible,partner"
}

pub fn a_match_becomes_one_csv_row_test() {
  let m = match_with("Janitorial services", None)
  let csv = matches_to_csv([m])
  let assert [_, row] = string.split(csv, "\n")
  assert row
    == "Janitorial services,GSA,SOLICITATION,541511,Small Business,DC,2026-01-15,https://sam.gov/opp/c1,prime,team,0.9,0.8,0.7,1.0,"
}

pub fn a_matchs_partner_name_shows_when_there_is_one_test() {
  let partner =
    Some(Partner(
      name: "Acme LLC",
      capabilities: "",
      certifications: [],
      probability: 0.5,
    ))
  let m = match_with("Roof repair", partner)
  let csv = matches_to_csv([m])
  let assert [_, row] = string.split(csv, "\n")
  assert string.ends_with(row, "Acme LLC")
}

pub fn a_field_with_a_comma_or_quote_is_quoted_and_escaped_test() {
  assert csv_field("plain") == "plain"
  assert csv_field("has, a comma") == "\"has, a comma\""
  assert csv_field("has \"quotes\"") == "\"has \"\"quotes\"\"\""
  assert csv_field("has\na newline") == "\"has\na newline\""
}
