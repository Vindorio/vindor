//// The contract graph's plain pages: a company (`/company/:uei`), and the
//// "who does this kind of work" block on a notice's page. No script, no
//// sign-in. Everything shown is from a public record and is escaped here.
//// Nothing is a dollar amount.

import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleam/uri
import vindor/finder/pages.{esc, layout, page_head, panel}
import vindor/graph/companies.{type Edge, type Profile}
import vindor/graph/search.{type Company, type Evidence}
import vindor_core/finder/text.{clip, long_date}

pub fn company_url(uei: String) -> String {
  "/company/" <> uri.percent_encode(uei)
}

/// Who does this kind of work, for a notice's page: who won it as a prime,
/// who subcontracted it out, who was hired as a sub for it. "" when the
/// graph has no one.
pub fn doers(
  winners winners: List(Company),
  primes primes: List(Company),
  subs subs: List(Company),
) -> String {
  case winners, primes, subs {
    [], [], [] -> ""
    _, _, _ ->
      panel(
        "Who does this kind of work",
        "<p class=\"muted\">From public "
          <> "award and subaward reports whose descriptions read like this "
          <> "notice. A subcontract counts as experience on your next bid.</p>\n"
          <> doer_group("Won it as a prime", winners)
          <> doer_group("Subcontracted it out", primes)
          <> doer_group("Were hired as a sub for it", subs),
      )
  }
}

fn doer_group(title: String, companies: List(Company)) -> String {
  case companies {
    [] -> ""
    _ ->
      "<h3>"
      <> esc(title)
      <> "</h3>\n<ul class=\"people\">\n"
      <> string.concat(list.map(list.take(companies, 4), company_item))
      <> "</ul>\n"
  }
}

fn company_item(c: Company) -> String {
  "<li><strong><a href=\""
  <> esc(company_url(c.uei))
  <> "\">"
  <> esc(c.name)
  <> "</a></strong><span>"
  <> esc(
    [
      case c.small {
        Some(True) -> "Small business"
        _ -> ""
      },
      ..c.reasons
    ]
    |> list.filter(fn(part) { part != "" })
    |> string.join(" · "),
  )
  <> "</span>"
  <> case c.evidence {
    [e, ..] -> "<span>“" <> esc(clip(e.text, 140)) <> "”</span>"
    [] -> ""
  }
  <> "</li>\n"
}

/// A company, as public contract records show it. Not offered to search
/// engines: it is a page about a named business, built from records about
/// it, and there to be followed to, not landed on.
pub fn company(p: Profile) -> String {
  let group = fn(kind, direction, title) {
    case
      list.filter(p.edges, fn(e) { e.kind == kind && e.direction == direction })
    {
      [] -> ""
      edges ->
        panel(
          title,
          "<ul class=\"people\">\n"
            <> string.concat(list.map(edges, edge_item))
            <> "</ul>\n",
        )
    }
  }
  layout(
    title: p.name,
    description: "What public contract records say " <> p.name <> " does.",
    canonical: None,
    index: False,
    here: "",
    body: string.concat([
      "<p class=\"meta\"><a href=\"/find\">← Find contracts</a></p>\n",
      page_head(
        "Company",
        p.name,
        [
          "UEI " <> p.uei,
          case p.small {
            Some(True) -> "small business"
            Some(False) -> "not a small business"
            None -> ""
          },
          option.map(p.parent, fn(parent) { "part of " <> parent })
            |> option.unwrap(""),
        ]
          |> list.filter(fn(part) { part != "" })
          |> string.join(" · "),
      ),
      panel(
        "On the record",
        "<div class=\"facts\">\n"
          <> fact("Prime contracts won", p.awards_won)
          <> fact("Subawards it gave", p.subs_given)
          <> fact("Subawards it got", p.subs_got)
          <> "</div>\n",
      ),
      case p.open_notices {
        [] -> ""
        notices ->
          panel(
            "Open contracts closest to its work",
            "<ul class=\"people\">\n"
              <> string.concat(
              list.map(notices, fn(n) {
                "<li><strong><a href=\"/notices/"
                <> esc(uri.percent_encode(n.0))
                <> "\">"
                <> esc(n.1)
                <> "</a></strong><span>"
                <> int.to_string(float.round(n.2 *. 100.0))
                <> "% close</span></li>\n"
              }),
            )
              <> "</ul>\n",
          )
      },
      case p.awards {
        [] -> ""
        awards ->
          panel(
            "Newest prime contracts",
            "<ul class=\"people\">\n"
              <> string.concat(list.map(awards, award_item))
              <> "</ul>\n",
          )
      },
      group("bought-by", "in", "Offices that buy from it"),
      group("subbed-to", "out", "Subcontracted to"),
      group("subbed-to", "in", "Was a sub for"),
      group("mentor-of", "out", "SBA mentor to"),
      group("mentor-of", "in", "SBA protégé of"),
      group("parent-of", "out", "Parent of"),
      group("parent-of", "in", "Owned by"),
      case p.similar {
        [] -> ""
        similar ->
          panel(
            "Companies whose work reads like this one's",
            "<ul class=\"people\">\n"
              <> string.concat(list.map(similar, company_item))
              <> "</ul>\n",
          )
      },
      panel(
        "Where this comes from",
        "<p class=\"muted\">Every link here comes from a government record "
          <> "that names both sides: awards and subawards from USAspending since "
          <> "October 2021, and SBA's list of mentor-protégé agreements. A missing "
          <> "link isn't a missing relationship: only first-tier subcontracts are "
          <> "reported, and small firms don't have to report theirs.</p>\n",
      ),
    ]),
  )
}

fn fact(label: String, n: Int) -> String {
  "<div class=\"fact\"><b>"
  <> esc(label)
  <> "</b>"
  <> int.to_string(n)
  <> "</div>\n"
}

fn award_item(e: Evidence) -> String {
  "<li><strong>"
  <> esc(clip(e.text, 140))
  <> "</strong><span>"
  <> esc(
    [
      option.map(e.date, long_date) |> option.unwrap(""),
      option.unwrap(e.office, ""),
    ]
    |> list.filter(fn(part) { part != "" })
    |> string.join(" · "),
  )
  <> "</span></li>\n"
}

fn edge_item(e: Edge) -> String {
  let name = case e.other_kind {
    "company" ->
      "<a href=\""
      <> esc(company_url(e.other))
      <> "\">"
      <> esc(e.other_name)
      <> "</a>"
    _ -> esc(e.other_name)
  }
  "<li><strong>"
  <> name
  <> "</strong><span>"
  <> esc(
    [
      case e.count {
        1 -> ""
        n -> int.to_string(n) <> " times"
      },
      option.map(e.last, fn(d) { "last " <> long_date(d) }) |> option.unwrap(""),
    ]
    |> list.filter(fn(part) { part != "" })
    |> string.join(" · "),
  )
  <> "</span></li>\n"
}
