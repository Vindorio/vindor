//// GET /notices/:id: one notice and the members going for it, as a plain
//// page. No script, no sign-in: a link anyone can open, and a search
//// engine can read.
////
//// Everything shown came from somewhere public: the notice from SAM.gov,
//// the posts from members' own atproto repositories. All of it is escaped
//// here; a record is text someone else wrote.

import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import vindor/atproto/board
import vindor/db
import wisp

/// The page for a notice we have. `posts` are the "looking for" posts on it.
pub fn found(contract: db.Contract, posts: List(board.Post)) -> String {
  let facts =
    [
      contract.agency,
      contract.kind,
      "NAICS " <> contract.naics,
      contract.set_aside_label,
      contract.state,
      "due " <> contract.deadline,
    ]
    |> list.filter(fn(fact) {
      fact != "" && fact != "None" && fact != "NAICS " && fact != "due "
    })
    |> string.join(" · ")
  document(
    title: contract.title,
    description: "Who is going for "
      <> contract.title
      <> ", and who they are looking for.",
    body: "<h1>"
      <> text(contract.title)
      <> "</h1>\n<p class=\"muted\">"
      <> text(facts)
      <> "</p>\n"
      <> source_link(contract.link)
      <> going(posts)
      <> "<h2>The notice</h2>\n<p>"
      <> text(string.slice(contract.description, 0, 1200))
      <> case string.length(contract.description) > 1200 {
      True -> "…"
      False -> ""
    }
      <> "</p>\n",
  )
}

/// The page for a notice id we do not have.
pub fn missing() -> String {
  document(
    title: "No such notice",
    description: "Vindor has no notice at this address.",
    body: "<h1>No such notice</h1>\n<p class=\"muted\">Vindor has no notice at "
      <> "this address. It may have closed, or the link may be wrong.</p>\n",
  )
}

fn going(posts: List(board.Post)) -> String {
  "<h2>Going for this</h2>\n"
  <> case posts {
    [] ->
      "<p class=\"muted\">No member has said they are going for this yet.</p>\n"
    _ ->
      "<p class=\"muted\">"
      <> case list.length(posts) {
        1 -> "1 member has"
        n -> int.to_string(n) <> " members have"
      }
      <> " said so. Each line is a public post in that member's own "
      <> "repository.</p>\n<ul class=\"going\">\n"
      <> string.concat(list.map(posts, post))
      <> "</ul>\n"
  }
  <> "<p><a href=\"/\">Open Vindor</a> to sign in and say you are going for "
  <> "it too.</p>\n"
}

fn post(p: board.Post) -> String {
  "<li><strong>"
  <> text(who(p.name, p.handle))
  <> "</strong> "
  <> text(as_role(p.post.offering))
  <> ", looking for "
  <> text(a_role(p.post.seeking))
  <> ": "
  <> text(p.post.summary)
  <> "</li>\n"
}

fn who(name: Option(String), handle: Option(String)) -> String {
  case name, handle {
    Some(name), Some(handle) -> name <> " (@" <> handle <> ")"
    Some(name), None -> name
    None, Some(handle) -> "@" <> handle
    None, None -> "A member"
  }
}

fn as_role(role: String) -> String {
  case role {
    "prime" -> "as the prime"
    "sub" -> "as a sub"
    "partner" -> "as a partner"
    other -> "as " <> other
  }
}

fn a_role(role: String) -> String {
  case role {
    "prime" -> "a prime"
    "sub" -> "subs"
    "partner" -> "a partner"
    other -> other
  }
}

/// Only an https address becomes a link: the value is from a data file.
fn source_link(link: String) -> String {
  case string.starts_with(link, "https://") {
    True ->
      "<p><a href=\""
      <> text(link)
      <> "\" rel=\"noopener nofollow\">Read the notice at its source</a></p>\n"
    False -> ""
  }
}

fn text(value: String) -> String {
  wisp.escape_html(value)
}

fn document(
  title title: String,
  description description: String,
  body body: String,
) -> String {
  "<!DOCTYPE html>
<html lang=\"en\">
<head>
<meta charset=\"utf-8\">
<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">
<meta name=\"color-scheme\" content=\"light dark\">
<title>" <> text(title) <> " · Vindor</title>
<meta name=\"description\" content=\"" <> text(description) <> "\">
<link href=\"/assets/ui_system.css\" rel=\"stylesheet\">
<link href=\"/assets/app.css\" rel=\"stylesheet\">
<style>
  .notice-page { max-width: 46rem; margin: 0 auto; padding: var(--ui-space-lg) var(--ui-space-md) var(--ui-space-3xl); }
  .notice-page h1 { font-size: var(--ui-text-2xl); margin: var(--ui-space-lg) 0 var(--ui-space-xs); }
  .notice-page h2 { font-size: var(--ui-text-lg); margin: var(--ui-space-xl) 0 var(--ui-space-xs); }
  .notice-page .going { padding-left: var(--ui-space-lg); }
  .notice-page .going li + li { margin-top: var(--ui-space-xs); }
  .notice-page .muted { color: var(--ui-muted); }
</style>
</head>
<body>
<main class=\"notice-page\">
<p><a href=\"/\"><strong>Vindor</strong></a></p>
" <> body <> "</main>
</body>
</html>
"
}
