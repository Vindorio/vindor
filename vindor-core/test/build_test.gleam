//// The `io.vindor.build.*` records: a good join, link and update decode;
//// an update over 300 graphemes, a link with a non-URL `url`, and a
//// subject not on We Could've Built That are refused. The seeded wall
//// finds all six projects by slug and refuses an unknown one.

import gleam/dynamic
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import vindor_core/atproto/build

const subject = "https://wecouldhavebuiltthat.github.io/projects/empowersf/"

const created_at = "2026-12-22T10:00:00Z"

fn join_record(subject: String) -> dynamic.Dynamic {
  dynamic.properties([
    #(dynamic.string("subject"), dynamic.string(subject)),
    #(dynamic.string("createdAt"), dynamic.string(created_at)),
  ])
}

fn link_record(url: String, title: Option(String)) -> dynamic.Dynamic {
  let fields = [
    #(dynamic.string("subject"), dynamic.string(subject)),
    #(dynamic.string("url"), dynamic.string(url)),
    #(dynamic.string("kind"), dynamic.string("repo")),
    #(dynamic.string("createdAt"), dynamic.string(created_at)),
  ]
  let fields = case title {
    Some(t) -> [#(dynamic.string("title"), dynamic.string(t)), ..fields]
    None -> fields
  }
  dynamic.properties(fields)
}

fn update_record(text: String) -> dynamic.Dynamic {
  dynamic.properties([
    #(dynamic.string("subject"), dynamic.string(subject)),
    #(dynamic.string("text"), dynamic.string(text)),
    #(dynamic.string("createdAt"), dynamic.string(created_at)),
  ])
}

pub fn a_join_of_a_wcbt_project_page_reads_test() {
  assert build.join(join_record(subject))
    == Ok(build.Join(subject:, created_at:))
}

pub fn a_join_whose_subject_is_not_on_wcbt_is_refused_test() {
  assert build.join(join_record("https://example.org/projects/empowersf/"))
    == Error(Nil)
}

pub fn a_link_with_a_title_reads_test() {
  assert build.link(link_record("https://example.org/repo", Some("Our repo")))
    == Ok(build.Link(
      subject:,
      url: "https://example.org/repo",
      title: Some("Our repo"),
      kind: "repo",
      created_at:,
    ))
}

pub fn a_link_without_a_title_reads_test() {
  assert build.link(link_record("https://example.org/repo", None))
    == Ok(build.Link(
      subject:,
      url: "https://example.org/repo",
      title: None,
      kind: "repo",
      created_at:,
    ))
}

pub fn a_link_whose_url_is_not_a_uri_is_refused_test() {
  assert build.link(link_record("not a url", None)) == Error(Nil)
}

pub fn an_update_reads_test() {
  assert build.update(update_record("Shipped a first login page."))
    == Ok(build.Update(
      subject:,
      text: "Shipped a first login page.",
      created_at:,
    ))
}

pub fn an_update_over_300_graphemes_is_refused_test() {
  let text = string.repeat("a", 301)
  assert build.update(update_record(text)) == Error(Nil)
}

pub fn by_slug_finds_all_six_seeded_projects_test() {
  let slugs = [
    "baltimore-workday-payroll", "cal-access-replacement",
    "california-edd-fraud", "empowersf", "florida-connect", "tenncare-connect",
  ]
  assert slugs
    |> list.all(fn(slug) {
      case build.by_slug(slug) {
        Ok(_) -> True
        Error(_) -> False
      }
    })
}

pub fn by_slug_refuses_an_unknown_slug_test() {
  assert build.by_slug("not-a-real-project") == Error(Nil)
}

pub fn subject_of_a_known_slug_matches_its_wall_entry_test() {
  assert build.subject_of("empowersf") == Ok(subject)
}
