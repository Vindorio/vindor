import gleam/list
import gleam/string
import help
import help/cases
import lustre/element

/// Every case is either matched or missed, and never both.
pub fn the_test_cases_split_into_matched_and_missed_test() {
  let missed = help.shown(help.Missed)
  let matched = help.shown(help.Matched)
  assert missed != [] && matched != []
  assert list.length(missed) + list.length(matched) == list.length(cases.all)
  assert help.shown(help.All) == cases.all
  assert list.all(missed, fn(c) { c.expected != c.picked })
}

/// The tallies on the page add up to the list under them.
pub fn the_tallies_add_up_test() {
  let tallies = list.map(["prime", "team", "pass"], help.tally)
  let matched = list.fold(tallies, 0, fn(n, t) { n + t.0 })
  let expected = list.fold(tallies, 0, fn(n, t) { n + t.1 })
  assert matched == list.length(help.shown(help.Matched))
  assert expected == list.length(cases.all)
}

/// The page lists only the cases asked for, says who drafted the answers,
/// and says what isn't built.
pub fn the_test_cases_page_shows_its_misses_and_its_todos_test() {
  let page = element.to_string(help.cases_view(help.Missed, rules_decide: True))
  let rows = list.length(string.split(page, "class=\"help-case\"")) - 1
  assert rows == list.length(help.shown(help.Missed))
  assert string.contains(page, "Claude, an AI, drafted them")
  assert string.contains(page, "TODO: ")
}

/// With no key, or past the day's limit, the pages must not credit Jev with
/// matches the rules made.
pub fn the_help_says_when_rules_decide_test() {
  let public = element.to_string(help.who_decides(True))
  assert string.contains(public, "simple rules decide")
  assert element.to_string(help.who_decides(False)) == ""
  assert string.contains(
    element.to_string(help.docs_view(rules_decide: True)),
    "simple rules decide",
  )
}

pub fn the_docs_page_links_to_the_test_cases_test() {
  let page = element.to_string(help.docs_view(rules_decide: True))
  assert string.contains(page, "href=\"/docs/tests\"")
  assert string.contains(page, "make test")
}
