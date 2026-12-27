//// The plain public pages: the finder (`/find`), one notice
//// (`/notices/:id`) and one industry (`/trades/:code`). No script, no
//// sign-in: links anyone can open and a search engine can read.
////
//// Everything shown came from somewhere public: notices and awards from
//// SAM.gov, industry names from the Census Bureau, posts from members' own
//// atproto repositories. All of it is escaped here; a record is text
//// someone else wrote. Nothing on these pages is a price.

import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri
import vindor/atproto/board
import vindor/finder.{type Params, type Results, type Trade}
import vindor/finder/awards.{type Award}
import vindor/finder/picks
import vindor_core/finder/breakin.{type Found}
import vindor_core/finder/notice.{type Notice}
import vindor_core/finder/setaside
import vindor_core/finder/text.{capitalise, clip, long_date, soften}
import wisp

/// An industry page is listed and indexed once it has this many notices.
/// Fewer than that and the page is too thin to be worth a search result.
pub const trade_min = 5

pub type NoticePage {
  NoticePage(
    notice: Notice,
    /// `None` when the notice can no longer be answered.
    found: Option(Found),
    /// Members who said they are going for it.
    posts: List(board.Post),
    /// Recent awards for work like it, and whether each came from the same
    /// office.
    awards: List(#(Award, Bool)),
    /// Who does this kind of work, from the contract graph, already as
    /// HTML (`vindor/graph/page.doers`). "" without a graph.
    doers: String,
    /// The searcher's state and certifications, carried in the query string.
    context: List(#(String, String)),
    /// Where this site lives, e.g. "https://vindor.io". Canonical links
    /// have to be absolute.
    site: String,
  )
}

pub type TradePage {
  TradePage(
    trade: Trade,
    found: List(Found),
    /// Industries in the same four-digit group with something open, shown
    /// when this one has next to nothing.
    nearby: List(Trade),
    site: String,
  )
}

pub type FindPage {
  FindPage(
    params: Params,
    /// `None` before anything has been searched for.
    results: Option(Results),
    /// Industries with enough listed notices for a page of their own.
    trades: List(Trade),
    site: String,
  )
}

pub fn notice_url(site: String, id: String) -> String {
  site <> "/notices/" <> uri.percent_encode(id)
}

pub fn trade_url(site: String, code: String) -> String {
  site <> "/trades/" <> uri.percent_encode(code)
}

// --- a notice -------------------------------------------------------------------

pub fn notice(page: NoticePage) -> String {
  let c = page.notice.contract
  layout(
    title: c.title,
    description: summary(page),
    canonical: Some(notice_url(page.site, c.id)),
    // A closed notice stays up for anyone who has the link, but isn't a
    // search result anyone should land on.
    index: option.is_some(page.found),
    here: "/find",
    body: string.concat([
      "<p class=\"meta\"><a href=\"/find",
      query_string(page.context),
      "\">← Find contracts</a></p>\n",
      page_head(
        "Contract notice",
        c.title,
        [
          text.agency(c.agency),
          soften(c.office),
          place(page.notice),
          case c.deadline {
            "" -> ""
            deadline -> "Closes " <> long_date(deadline)
          },
        ]
          |> list.filter(fn(part) { part != "" })
          |> string.join(" · "),
      ),
      panel("Details", facts(page)),
      verdict(page),
      panel("Going for this", going(page.posts) <> share(page)),
      won(page.awards),
      page.doers,
      panel("What you need to bid", checklist(c.set_aside)),
      description(c.description, c.link),
    ]),
  )
}

/// The page for a notice id we do not have.
pub fn missing() -> String {
  layout(
    title: "No such notice",
    description: "Vindor has no notice at this address.",
    canonical: None,
    index: False,
    here: "",
    body: page_head(
      "Not found",
      "No such notice",
      "Vindor has no notice at this address. It may have closed, or the link may be wrong.",
    )
      <> panel(
      "Where to next",
      "<p><a class=\"button\" href=\"/find\">Find contracts</a></p>\n",
    ),
  )
}

fn facts(page: NoticePage) -> String {
  let n = page.notice
  let c = n.contract
  let fact = fn(label, value) {
    case value {
      "" -> ""
      _ ->
        "<div class=\"fact\"><b>" <> label <> "</b>" <> esc(value) <> "</div>"
    }
  }
  string.concat([
    "<div class=\"facts\">",
    fact("Closes", case c.deadline {
      "" -> ""
      deadline ->
        long_date(deadline)
        <> days_note(option.then(page.found, fn(f) { f.days_left }))
    }),
    fact("Stage", c.kind),
    fact("Who can bid", case setaside.normalize(c.set_aside) {
      Ok(code) -> capitalise(setaside.label(code))
      Error(Nil) -> "Any size company"
    }),
    fact("Where", place(n)),
    case c.naics {
      "" -> ""
      code ->
        "<div class=\"fact\"><b>Industry code</b><a href=\"/trades/"
        <> esc(uri.percent_encode(code))
        <> "\">"
        <> esc(code)
        <> ": more like this</a></div>"
    },
    fact("Solicitation", n.solicitation),
    fact("Posted", case n.posted {
      "" -> ""
      posted -> long_date(posted)
    }),
    "</div>\n",
  ])
}

fn verdict(page: NoticePage) -> String {
  case page.found {
    None ->
      panel(
        "Not open for offers",
        "<p>This notice has closed, or is not a request for offers.</p>\n",
      )
    Some(f) ->
      panel(
        case f.stage, f.needs_partner {
          breakin.BidNow, [] -> "Why a first-timer has a shot"
          breakin.BidNow, _ -> "How you could get in on this"
          breakin.Upcoming, _ -> "Why reply now"
        },
        string.concat([
          case f.stage, f.reasons {
            breakin.Upcoming, _ ->
              "<p style=\"margin-top:0\">The agency is still planning this purchase. Replying is how a small business gets on its radar before the contract is written.</p>"
            breakin.BidNow, [] ->
              "<p style=\"margin-top:0\">Nothing in the notice summary makes this especially friendly to a first-time bidder.</p>"
            breakin.BidNow, _ -> ""
          },
          bullets("why", f.reasons),
          bullets("watch", f.cautions),
          "\n",
        ]),
      )
  }
}

fn going(posts: List(board.Post)) -> String {
  case posts {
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

/// Pass it on: the notice's link, to copy. Plain links, no script.
fn share(page: NoticePage) -> String {
  let id = page.notice.contract.id
  string.concat([
    "<div class=\"share\"><label class=\"muted\">Know someone who should bid ",
    "on this? Copy the link ",
    "<input type=\"text\" readonly value=\"",
    esc(picks.link(page.site, id, None)),
    "\"></label></div>\n",
  ])
}

fn post(p: board.Post) -> String {
  "<li><strong>"
  <> esc(who(p.name, p.handle))
  <> "</strong> "
  <> esc(as_role(p.post.offering))
  <> ", looking for "
  <> esc(a_role(p.post.seeking))
  <> ": "
  <> esc(p.post.summary)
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

/// Who has won work like this: the public record of awards in the same
/// industry, this notice's own office first. Names and dates, no amounts,
/// and no street addresses: some winners are one person working from home.
fn won(awards: List(#(Award, Bool))) -> String {
  case awards {
    [] -> ""
    _ ->
      panel(
        "Who has won work like this",
        "<p class=\"muted\">Recent award "
          <> "notices in the same industry, from SAM.gov. A company that wins "
          <> "this kind of work is one to watch, and sometimes one to team "
          <> "with.</p>\n<ul class=\"won\">\n"
          <> string.concat(
          list.map(awards, fn(row) {
            let #(a, same_office) = row
            "<li><strong>"
            <> esc(soften(awards.name(a)))
            <> "</strong> won "
            <> award_title(a)
            <> " on "
            <> esc(long_date(a.award_date))
            <> case same_office {
              True -> ", from this same office"
              False ->
                case a.office {
                  "" -> ""
                  office -> ", from " <> esc(soften(office))
                }
            }
            <> "</li>\n"
          }),
        )
          <> "</ul>\n",
      )
  }
}

fn award_title(a: Award) -> String {
  let title = esc(soften(text.without_code_prefix(a.title)))
  case string.starts_with(a.link, "https://") {
    True ->
      "<a href=\""
      <> esc(a.link)
      <> "\" rel=\"noopener nofollow\">"
      <> title
      <> "</a>"
    False -> title
  }
}

fn checklist(set_aside: String) -> String {
  string.concat([
    "<ol class=\"steps\">",
    "<li>Register your business at <a href=\"https://sam.gov\" rel=\"noopener\">SAM.gov</a>. It's free and can take a few weeks, so start now.</li>",
    case setaside.normalize(set_aside) {
      Ok(code) ->
        "<li>Check that you (or your team's lead) qualify for the "
        <> esc(setaside.label(code))
        <> ".</li>"
      Error(Nil) -> ""
    },
    "<li>Read the full notice and every attachment. The summary here leaves things out.</li>",
    "<li>Note the deadline for questions and any site visit.</li>",
    "<li>Send your offer exactly the way the notice says, before the deadline.</li>",
    "</ol>\n",
  ])
}

/// Only an https address becomes a link: the value is from a data file.
fn description(body: String, link: String) -> String {
  let source = case string.starts_with(link, "https://") {
    True ->
      "<p><a class=\"button\" href=\""
      <> esc(link)
      <> "\" rel=\"noopener nofollow\">Read the full notice on SAM.gov</a></p>\n"
    False -> ""
  }
  case string.trim(body), source {
    "", "" -> ""
    "", _ -> panel("The full notice", source)
    body, _ ->
      panel(
        "From the notice",
        "<p class=\"description\">"
          <> esc(clip(body, 1500))
          <> "</p>\n"
          <> source,
      )
  }
}

/// One line for search results and link previews.
fn summary(page: NoticePage) -> String {
  let c = page.notice.contract
  [
    case setaside.normalize(c.set_aside) {
      Ok(code) -> capitalise(setaside.label(code))
      Error(Nil) -> ""
    },
    case c.deadline {
      "" -> ""
      deadline -> "closes " <> long_date(deadline)
    },
    text.agency(c.agency),
  ]
  |> list.filter(fn(part) { part != "" })
  |> string.join(" · ")
  |> string.append(
    ". Why a first-time contractor has a shot, who has won work like it, and who's looking to team.",
  )
}

// --- an industry ----------------------------------------------------------------

/// Every open notice in one industry that a small business can bid on, each
/// with why a first-timer has a shot. Indexed once there are enough of them
/// to be worth a search result.
pub fn trade(page: TradePage) -> String {
  let t = page.trade
  let name = trade_name(t)
  let count = list.length(page.found)
  let contracts = case count {
    1 -> "1 open contract"
    n -> int.to_string(n) <> " open contracts"
  }
  layout(
    title: name <> " government contracts for small businesses",
    description: contracts
      <> " in "
      <> name
      <> " (industry code "
      <> t.code
      <> "), reserved for small businesses and ranked for first-time bidders.",
    canonical: Some(trade_url(page.site, t.code)),
    index: count >= trade_min,
    here: "/find",
    body: string.concat([
      "<p class=\"meta\"><a href=\"/find\">← Find contracts</a></p>\n",
      page_head(
        "Trade",
        name,
        contracts
          <> " in industry code "
          <> t.code
          <> ", reserved for small businesses and not promised to one company. Ranked for a company bidding for the first time.",
      ),
      panel("Open contracts", case page.found {
        [] ->
          "<p>Nothing in this industry is open to small businesses on SAM.gov today. New notices are posted every weekday.</p>\n"
        found ->
          "<div class=\"results\">\n"
          <> string.concat(list.map(found, fn(f) { card(f, 0, []) }))
          <> "</div>\n"
      }),
      case count < 3 {
        True -> why_so_few(page.nearby)
        False -> ""
      },
      "<p><a class=\"button\" href=\"/find\">Search by what you do</a></p>\n",
    ]),
  )
}

/// Why an industry page can be nearly empty, and where else to look.
fn why_so_few(nearby: List(Trade)) -> String {
  panel(
    "Why so few",
    "<p>Agencies buy much of this work without a public notice: they order from companies that already hold a contract vehicle, such as a GSA schedule or a governmentwide contract. Those orders don't appear on SAM.gov, so they can't appear here.</p>\n"
      <> "<p><a href=\"/stats/open-source\">See which live software contracts the public could build in the open.</a></p>\n"
      <> case nearby {
      [] -> ""
      _ ->
        "<p>Nearby industries with open contracts</p>\n<ul class=\"trades\">\n"
        <> string.concat(
          list.map(nearby, fn(t) {
            "<li><a href=\"/trades/"
            <> esc(uri.percent_encode(t.code))
            <> "\">"
            <> esc(t.code)
            <> ": "
            <> esc(trade_name(t))
            <> "</a> ("
            <> int.to_string(t.open)
            <> " open)</li>\n"
          }),
        )
        <> "</ul>\n"
    },
  )
}

fn trade_name(t: Trade) -> String {
  case t.title {
    Some(title) -> title
    None -> "Industry " <> t.code
  }
}

// --- the finder -----------------------------------------------------------------

const certifications = [
  #("small", "Small business"),
  #("8a", "8(a)"),
  #("wosb", "Woman-owned (WOSB)"),
  #("edwosb", "EDWOSB"),
  #("sdvosb", "Service-disabled veteran-owned"),
  #("vosb", "Veteran-owned"),
  #("hubzone", "HUBZone"),
  #("indian", "Native American-owned"),
]

/// The finder: say what you do, see the open notices a company with no
/// federal track record has a real shot at, and why.
pub fn find(page: FindPage) -> String {
  let p = page.params
  let context = context(p)
  layout(
    title: case p.q {
      "" -> "Government contracts a first-time bidder can win"
      q -> q <> ": government contracts a first-time bidder can win"
    },
    description: "Say what your business does. Vindor lists the open federal contracts a company with no government track record has a real shot at, and says why.",
    canonical: Some(page.site <> "/find"),
    // The form is worth a search result; a page of results for one search
    // is not.
    index: option.is_none(page.results),
    here: "/find",
    body: string.concat([
      page_head(
        "First-timer finder",
        "Find government contracts you can actually win",
        "Say what your business does, in your own words. You get the open federal contracts a company with no government track record has a real shot at, each with the reasons.",
      ),
      panel("Search", form(p)),
      case page.results {
        None -> browse(page.trades)
        Some(r) -> results(r, context)
      },
    ]),
  )
}

fn form(p: Params) -> String {
  string.concat([
    "<form class=\"find\" method=\"get\" action=\"/find\">\n<div class=\"row\">",
    "<input type=\"search\" name=\"q\" maxlength=\"200\" required placeholder=\"office cleaning, tree trimming, IT support…\" aria-label=\"What your business does\" value=\"",
    esc(p.q),
    "\"><input name=\"state\" maxlength=\"2\" placeholder=\"State\" aria-label=\"Your state, two letters\" value=\"",
    esc(option.unwrap(p.state, "")),
    "\"><button type=\"submit\">Find contracts</button></div>\n",
    "<fieldset><legend>Tick any that describe your business (optional)</legend>",
    string.concat(
      list.map(certifications, fn(c) {
        "<label><input type=\"checkbox\" name=\"certifications\" value=\""
        <> c.0
        <> "\""
        <> case list.contains(p.certifications, c.0) {
          True -> " checked"
          False -> ""
        }
        <> "> "
        <> esc(c.1)
        <> "</label>"
      }),
    ),
    "</fieldset>\n</form>\n",
  ])
}

fn browse(trades: List(Trade)) -> String {
  case trades {
    [] -> ""
    _ ->
      panel(
        "Browse by trade",
        "<ul class=\"trades\">\n"
          <> string.concat(
          list.map(trades, fn(t) {
            "<li><a href=\"/trades/"
            <> esc(uri.percent_encode(t.code))
            <> "\">"
            <> esc(trade_name(t))
            <> "</a> <span class=\"muted\">"
            <> int.to_string(t.open)
            <> " open</span></li>\n"
          }),
        )
          <> "</ul>\n",
      )
  }
}

fn results(r: Results, context: List(#(String, String))) -> String {
  let meant = case r.industries {
    [] -> ""
    industries ->
      "<p class=\"meta\">Taken to mean: "
      <> string.join(
        list.map(industries, fn(i) {
          "<a href=\"/trades/"
          <> esc(uri.percent_encode(i.0))
          <> "\">"
          <> esc(i.1)
          <> "</a>"
        }),
        ", ",
      )
      <> "</p>\n"
  }
  panel("Results", case r.found {
    [] ->
      meant
      <> "<p>No open contract matches that today. Try other words for the same work, or fewer of them. New contracts are posted every weekday.</p>\n"
    found ->
      "<h2>"
      <> case list.length(found) {
        1 -> "1 contract"
        n -> int.to_string(n) <> " contracts"
      }
      <> ", best for a first-timer first</h2>\n"
      <> meant
      <> "<div class=\"results\">\n"
      <> string.concat(
        list.map(found, fn(f) {
          card(
            f,
            dict.get(r.teammates, f.notice.contract.id) |> result.unwrap(0),
            context,
          )
        }),
      )
      <> "</div>\n"
  })
}

/// The searcher's state and certifications, to carry from a result to the
/// notice's page.
fn context(p: Params) -> List(#(String, String)) {
  list.append(
    case p.state {
      Some(state) -> [#("state", state)]
      None -> []
    },
    list.map(p.certifications, fn(c) { #("certifications", c) }),
  )
}

// --- shared ---------------------------------------------------------------------

/// One notice in a list: its title, where and when, the best reasons and
/// the first caution.
fn card(f: Found, teammates: Int, context: List(#(String, String))) -> String {
  let c = f.notice.contract
  string.concat([
    "<article class=\"card\"><h3><a href=\"/notices/",
    esc(uri.percent_encode(c.id)),
    query_string(context),
    "\">",
    esc(soften(text.without_code_prefix(c.title))),
    "</a></h3><p class=\"meta\">",
    [
      text.agency(c.agency),
      place(f.notice),
      case c.deadline {
        "" -> ""
        deadline -> "Closes " <> long_date(deadline) <> days_note(f.days_left)
      },
      case teammates {
        0 -> ""
        1 -> "1 member going for it"
        n -> int.to_string(n) <> " members going for it"
      },
    ]
      |> list.filter(fn(part) { part != "" })
      |> list.map(esc)
      |> string.join(" · "),
    "</p>",
    bullets("why", list.take(f.reasons, 3)),
    bullets("watch", list.take(f.cautions, 1)),
    "</article>\n",
  ])
}

fn place(n: Notice) -> String {
  case n.city, n.contract.state {
    "", state -> state
    city, "" -> soften(city)
    city, state -> soften(city) <> ", " <> state
  }
}

fn days_note(days_left: Option(Int)) -> String {
  case days_left {
    Some(0) -> " (today)"
    Some(1) -> " (tomorrow)"
    Some(days) -> " (" <> int.to_string(days) <> " days)"
    None -> ""
  }
}

fn bullets(class: String, items: List(String)) -> String {
  case items {
    [] -> ""
    _ ->
      "<ul class=\""
      <> class
      <> "\">"
      <> string.concat(list.map(items, fn(i) { "<li>" <> esc(i) <> "</li>" }))
      <> "</ul>"
  }
}

fn query_string(params: List(#(String, String))) -> String {
  case params {
    [] -> ""
    _ -> "?" <> esc(uri.query_to_string(params))
  }
}

pub fn esc(value: String) -> String {
  wisp.escape_html(value)
}

/// Title, summary and link-preview tags, then the page in the same frame as
/// the app: the bar with the brand, the sections down the left, the page in
/// the main column. Always light, square corners, as the app is. `here` is
/// the path of the section link to mark as the current one, "" for none.
pub fn layout(
  title title: String,
  description description: String,
  canonical canonical: Option(String),
  index index: Bool,
  here here: String,
  body body: String,
) -> String {
  layout_with(
    title:,
    description:,
    canonical:,
    index:,
    sidebar: sidebar(here),
    body:,
  )
}

/// `layout`, but with the sidebar's markup built by the caller: the docs
/// pages (`vindor/docs`) pass their own grouped, slug-marked nav in place
/// of the app's four sections.
pub fn layout_with(
  title title: String,
  description description: String,
  canonical canonical: Option(String),
  index index: Bool,
  sidebar sidebar: String,
  body body: String,
) -> String {
  string.concat([
    "<!DOCTYPE html>\n<html lang=\"en\" data-ui-theme=\"light\">\n<head>\n<meta charset=\"utf-8\">\n",
    "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n",
    "<meta name=\"color-scheme\" content=\"light\">\n",
    case index {
      True -> ""
      False -> "<meta name=\"robots\" content=\"noindex\">\n"
    },
    "<title>",
    esc(title),
    " · Vindor</title>\n<meta name=\"description\" content=\"",
    esc(description),
    "\">\n<meta property=\"og:title\" content=\"",
    esc(title),
    "\">\n<meta property=\"og:description\" content=\"",
    esc(description),
    "\">\n<meta property=\"og:site_name\" content=\"Vindor\">\n",
    "<meta property=\"og:type\" content=\"website\">\n",
    case canonical {
      Some(url) ->
        "<meta property=\"og:url\" content=\""
        <> esc(url)
        <> "\">\n<link rel=\"canonical\" href=\""
        <> esc(url)
        <> "\">\n"
      None -> ""
    },
    "<link rel=\"icon\" href=\"/assets/logo.svg\" type=\"image/svg+xml\">\n",
    "<link rel=\"apple-touch-icon\" href=\"/assets/logo-180.png\">\n",
    "<link href=\"/assets/ui_system.css\" rel=\"stylesheet\">\n",
    "<link href=\"/assets/app.css\" rel=\"stylesheet\">\n",
    "<link href=\"/assets/css/pages.css\" rel=\"stylesheet\">\n",
    "</head>\n<body>\n",
    site_banner(),
    "<div class=\"shell\" data-ui-theme=\"light\" data-ui-radius=\"square\">\n",
    "<header class=\"shell-header\"><a class=\"brand\" href=\"/\"><img class=\"brand-mark\" src=\"/assets/logo.svg\" alt=\"\" width=\"24\" height=\"24\"><span class=\"brand-name\">Vindor</span></a>",
    "<div class=\"shell-account\"><a href=\"/matches\">Sign in</a></div></header>\n",
    sidebar,
    "<main class=\"shell-main page\">\n",
    body,
    "<p class=\"page-foot\">Contract data: SAM.gov's public files. Reasons describe what each notice says; they aren't a prediction of who will win. Always read the full notice before you bid.</p>\n",
    "</main>\n</div>\n</body>\n</html>\n",
  ])
}

/// The strip across the top of every page: Vindor is live, and still being
/// built. The app draws the same words (`vindor_web.site_banner`); change
/// both together.
pub fn site_banner() -> String {
  "<div class=\"site-banner\" role=\"note\"><p><b>Live, and still being built.</b> Search engines can find Vindor now and the docs are up, so look around and learn how it works. Some pages may break while we build.</p>"
  <> "<p class=\"site-banner-links\"><a href=\"/docs\">Read the docs</a><a href=\"https://github.com/Vindorio/vindor/issues/new\">Tell us what broke</a></p></div>\n"
}

/// The app's sections, as plain links: the same four as the app's own sidebar.
fn sidebar(here: String) -> String {
  let link = fn(href, text) {
    "<li><a class=\"shell-link\" href=\""
    <> href
    <> "\""
    <> case href == here {
      True -> " aria-current=\"page\""
      False -> ""
    }
    <> ">"
    <> text
    <> "</a></li>"
  }
  let group = fn(label, links) {
    "<section class=\"shell-group\"><h2 class=\"shell-group-label\">"
    <> label
    <> "</h2><ul>"
    <> string.concat(links)
    <> "</ul></section>\n"
  }
  string.concat([
    "<nav class=\"shell-sidebar\" aria-label=\"Sections\">\n",
    group("Find", [
      link("/matches", "Matches"),
      link("/search", "Search"),
    ]),
    group("Learn", [
      link("/stats", "Stats"),
      link("/docs", "Docs"),
    ]),
    "</nav>\n",
  ])
}

/// The top of a page: a small uppercase eyebrow, the title, the lede ("" leaves
/// it out). The markup of the app's `kit.page_head`.
pub fn page_head(eyebrow: String, title: String, lede: String) -> String {
  "<header class=\"page-head\"><p class=\"page-eyebrow\">"
  <> esc(eyebrow)
  <> "</p><h1 class=\"page-title\">"
  <> esc(title)
  <> "</h1>"
  <> case lede {
    "" -> ""
    _ -> "<p class=\"page-lede\">" <> esc(lede) <> "</p>"
  }
  <> "</header>\n"
}

/// A bordered panel with a small uppercase label in its head row, as the
/// app's `kit.panel`. `body` is HTML, already escaped.
pub fn panel(eyebrow: String, body: String) -> String {
  "<section class=\"kit-panel\"><div class=\"kit-panel-head\"><p class=\"kit-panel-eyebrow\">"
  <> esc(eyebrow)
  <> "</p></div><div class=\"kit-panel-body\">\n"
  <> body
  <> "</div></section>\n"
}
