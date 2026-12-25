//// The overview page at `/`: what Vindor is, where its data comes from and
//// why to come back, for someone who has never seen it. A plain page built
//// on the server, with no script: its own top bar and footer, no sidebar.
////
//// Two parts of it are live: how many contracts are open and partners
//// known, and one real notice from today's file, as the finder ranks it for
//// a first-timer. Everything from the database is escaped here. Nothing on
//// this page is a price.

import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri
import sqlight.{type Connection}
import vindor/db
import vindor/finder
import vindor/finder/naics
import vindor/finder/pages.{esc}
import vindor/stats/txdot
import vindor_core/finder/breakin.{type Found}
import vindor_core/finder/setaside
import vindor_core/finder/text.{capitalise, long_date, soften}

const title = "Vindor: federal contracts you can win, and the partners to win them with"

const subhead = "Vindor reads every open federal notice against your business, says whether you could win it alone or with a partner, and names the partner."

pub type Landing {
  Landing(
    /// Whether sign-in is on (`ctx.atproto` is `Some`). It decides the
    /// account buttons.
    signin: Bool,
    /// Open contracts today, and partners known.
    contracts: Int,
    partners: Int,
    /// The top notice for a first-timer, with its industry's title. `None`
    /// leaves the section out.
    showcase: Option(#(Found, Option(String))),
    /// Where this site lives, e.g. "https://vindor.io", for canonical links.
    site: String,
  )
}

/// What the page shows today. No Jev: the numbers and the notice come from
/// the database and the finder alone.
pub fn load(
  conn: Connection,
  signin signin: Bool,
  site site: String,
  today today: String,
) -> Landing {
  // The finder needs words or codes to find anything, so the showcase reads
  // the listed notices instead: the newest 50, each judged the way a notice
  // page judges it, and the best of them shown.
  let no_one =
    finder.Params(q: "", naics: [], state: None, certifications: [], limit: 1)
  let showcase =
    finder.listed(conn, today, page: 1, size: 400)
    |> list.sort(fn(a, b) { string.compare(b.1, a.1) })
    |> list.take(50)
    |> list.filter_map(fn(row) {
      case finder.detail(conn, row.0, no_one, today) {
        Ok(#(_, Some(found))) -> Ok(found)
        _ -> Error(Nil)
      }
    })
    |> breakin.rank(1)
    |> list.first
    |> result.map(fn(f) {
      #(f, naics.title(conn, f.notice.contract.naics) |> option.from_result)
    })
    |> option.from_result
  Landing(
    signin:,
    contracts: db.open_contracts(conn, today),
    partners: db.count(conn, "partners"),
    showcase:,
    site:,
  )
}

pub fn page(l: Landing) -> String {
  layout(
    l,
    string.concat([
      hero(l),
      live(l),
      case l.showcase {
        Some(#(found, industry)) -> showcase(found, industry)
        None -> ""
      },
      how_it_works(),
      account(),
      decided(),
      open_data(),
      on_vindor(l.signin),
      small_shops(),
      questions(),
    ]),
  )
}

// --- the frame ------------------------------------------------------------------

fn layout(l: Landing, body: String) -> String {
  let root = l.site <> "/"
  string.concat([
    "<!DOCTYPE html>\n<html lang=\"en\" data-ui-theme=\"light\">\n<head>\n<meta charset=\"utf-8\">\n",
    "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n",
    "<meta name=\"color-scheme\" content=\"light\">\n",
    "<title>",
    esc(title),
    "</title>\n<meta name=\"description\" content=\"",
    esc(subhead),
    "\">\n<meta property=\"og:title\" content=\"",
    esc(title),
    "\">\n<meta property=\"og:description\" content=\"",
    esc(subhead),
    "\">\n<meta property=\"og:site_name\" content=\"Vindor\">\n",
    "<meta property=\"og:type\" content=\"website\">\n",
    "<meta property=\"og:url\" content=\"",
    esc(root),
    "\">\n<link rel=\"canonical\" href=\"",
    esc(root),
    "\">\n",
    "<link rel=\"icon\" href=\"/assets/logo.svg\" type=\"image/svg+xml\">\n",
    "<link rel=\"apple-touch-icon\" href=\"/assets/logo-180.png\">\n",
    "<link href=\"/assets/ui_system.css\" rel=\"stylesheet\">\n",
    "<link href=\"/assets/app.css\" rel=\"stylesheet\">\n",
    "<link href=\"/assets/css/pages.css\" rel=\"stylesheet\">\n",
    "</head>\n<body>\n<div class=\"landing\" data-ui-theme=\"light\" data-ui-radius=\"square\">\n",
    top_bar(l.signin),
    "<main>\n",
    body,
    "</main>\n",
    footer(),
    "</div>\n</body>\n</html>\n",
  ])
}

fn top_bar(signin: Bool) -> String {
  string.concat([
    "<header class=\"landing-bar\"><a class=\"brand\" href=\"/\"><img class=\"brand-mark\" src=\"/assets/logo.svg\" alt=\"\" width=\"24\" height=\"24\"><span class=\"brand-name\">Vindor</span></a>",
    "<nav class=\"landing-nav\" aria-label=\"Sections\">",
    "<a href=\"/matches\">Matches</a>",
    "<a href=\"/find\">Finder</a>",
    "<a href=\"/stats\">Stats</a>",
    case signin {
      True ->
        "<a href=\"/oauth/login?return_to=/matches\">Sign in</a>"
        <> create_account(
          "ui-button ui-button-solid ui-button-small ui-button-square",
        )
      False -> ""
    },
    "</nav></header>\n",
  ])
}

fn footer() -> String {
  string.concat([
    "<footer class=\"landing-foot\"><p>",
    "<span>Contract data from SAM.gov and USAspending.</span>",
    "<a href=\"https://github.com/Vindorio/rookery\">Rookery</a>",
    "<a href=\"/stats\">Stats</a>",
    "<a href=\"/sitemap.xml\">Sitemap</a>",
    "</p></footer>\n",
  ])
}

/// The sign-up button: a plain form that asks the account server for its
/// sign-up form, then lands on the welcome card.
fn create_account(class: String) -> String {
  "<form class=\"landing-signin\" method=\"get\" action=\"/oauth/login\">"
  <> "<input type=\"hidden\" name=\"return_to\" value=\"/welcome\">"
  <> "<input type=\"hidden\" name=\"prompt\" value=\"create\">"
  <> "<button type=\"submit\" class=\""
  <> class
  <> "\">Create your company's account</button></form>"
}

fn band(class: String, body: String) -> String {
  "<section class=\"landing-band "
  <> class
  <> "\"><div class=\"landing-inner\">\n"
  <> body
  <> "</div></section>\n"
}

fn eyebrow(words: String) -> String {
  "<p class=\"landing-eyebrow\">" <> words <> "</p>"
}

fn h2(words: String) -> String {
  "<h2>" <> words <> "</h2>\n"
}

// --- the sections ---------------------------------------------------------------

fn hero(l: Landing) -> String {
  let buttons = case l.signin {
    True ->
      "<div class=\"landing-buttons\">"
      <> create_account(
        "ui-button ui-button-solid ui-button-medium ui-button-square",
      )
      <> "<a class=\"ui-button ui-button-outline ui-button-medium ui-button-square\" href=\"/matches\">See today's matches</a></div>"
    False ->
      "<div class=\"landing-buttons\"><a class=\"ui-button ui-button-solid ui-button-medium ui-button-square\" href=\"/matches\">See today's matches</a>"
      <> "<a class=\"ui-button ui-button-outline ui-button-medium ui-button-square\" href=\"/find\">Find contracts you can win</a></div>"
      <> "<p class=\"landing-soon\">Company accounts open on vindor.io soon.</p>"
  }
  band(
    "landing-hero",
    string.concat([
      eyebrow("FEDERAL CONTRACTS FOR SMALL BUSINESSES"),
      "<h1>SAM.gov tells you a contract exists. Vindor tells you whether to bid, team up or pass.</h1>\n",
      "<p class=\"landing-lede\">",
      subhead,
      "</p>\n<ul class=\"landing-points\">",
      "<li><b>Find it early.</b> Sources-sought notices show up before the solicitation does. Vindor keeps them with the rest.</li>",
      "<li><b>Bring the right partner.</b> When you can't do it alone, Vindor shows who has the certifications and the past work to team with.</li>",
      "<li><b>Own your records.</b> Your company profile lives in an account your company owns, on the open AT Protocol network.</li>",
      "</ul>\n",
      buttons,
      "\n",
    ]),
  )
}

fn live(l: Landing) -> String {
  "<section class=\"landing-live\"><p>"
  <> case l.contracts {
    0 -> "The first file of the day is loading."
    n ->
      "<b>"
      <> txdot.thousands(n)
      <> "</b> open federal contracts · <b>"
      <> txdot.thousands(l.partners)
      <> "</b> partners · updated every morning at 06:15 New York time"
  }
  <> "</p></section>\n"
}

fn showcase(f: Found, industry: Option(String)) -> String {
  let c = f.notice.contract
  let href = "/notices/" <> esc(uri.percent_encode(c.id))
  let fact = fn(label, value) {
    case value {
      "" -> ""
      _ -> "<div><dt>" <> label <> "</dt><dd>" <> esc(value) <> "</dd></div>"
    }
  }
  band(
    "landing-alt",
    string.concat([
      eyebrow("TODAY'S FILE"),
      h2("One notice, in full"),
      "<p>This is the top notice for a first-time bidder in today's SAM.gov file, not a screenshot.</p>\n",
      "<article class=\"landing-notice\"><h3><a href=\"",
      href,
      "\">",
      esc(soften(text.without_code_prefix(c.title))),
      "</a></h3>\n<dl class=\"landing-facts\">",
      fact("Agency", text.agency(c.agency)),
      fact("Responses due", case c.deadline {
        "" -> ""
        deadline -> long_date(deadline) <> days_left(f.days_left)
      }),
      fact("Set-aside", case setaside.normalize(c.set_aside) {
        Ok(code) -> capitalise(setaside.label(code))
        Error(Nil) -> "Any size company"
      }),
      fact("NAICS", case c.naics, industry {
        "", _ -> ""
        code, Some(name) -> code <> ": " <> name
        code, None -> code
      }),
      "</dl>\n",
      bullets("why", list.take(f.reasons, 3)),
      bullets("watch", list.take(f.cautions, 2)),
      "<p><a class=\"ui-button ui-button-solid ui-button-medium ui-button-square\" href=\"",
      href,
      "\">Read the whole notice</a></p></article>\n",
    ]),
  )
}

fn days_left(days: Option(Int)) -> String {
  case days {
    Some(0) -> " (today)"
    Some(1) -> " (1 day left)"
    Some(n) -> " (" <> int.to_string(n) <> " days left)"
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
      <> "</ul>\n"
  }
}

fn how_it_works() -> String {
  band(
    "",
    string.concat([
      h2("From notice to decision"),
      "<div class=\"landing-grid three\">",
      card(
        "Matches.",
        "Each match says prime, team or pass, and why: how well the work fits, whether you are eligible, whether you have the capacity.",
      ),
      card(
        "Before the RFP.",
        "Sources sought, pre-solicitations and special notices, next to the solicitations, so you can answer early.",
      ),
      card(
        "First-timers.",
        "The finder ranks notices a business with no federal awards can still win, and says what to check before you bid.",
      ),
      "</div>\n",
    ]),
  )
}

fn card(head: String, body: String) -> String {
  "<div class=\"ui-card ui-card-square\"><h3 class=\"ui-card-title\">"
  <> head
  <> "</h3><p class=\"ui-card-content\">"
  <> body
  <> "</p></div>"
}

fn account() -> String {
  band(
    "landing-alt",
    string.concat([
      eyebrow("AT PROTOCOL"),
      h2("Your company's account, not ours"),
      "<p>When you sign up, Vindor makes your company an account on the AT Protocol network, the same open network Bluesky runs on. Your profile and your bid records live in that account. Vindor is one app that reads them; you can take them to any other.</p>\n",
      "<table class=\"landing-table\"><tbody>",
      "<tr><th scope=\"row\">Handle</th><td>Your company's name on the network, like <code>acme.vindor.io</code>. You can change it.</td></tr>",
      "<tr><th scope=\"row\">Account ID</th><td>Permanent. It stays the same if you change your handle or move servers.</td></tr>",
      "<tr><th scope=\"row\">UEI</th><td>SAM.gov's ID for your business. It is saved in your account as a record. It is not your account ID.</td></tr>",
      "</tbody></table>\n",
      "<p class=\"landing-links\"><a href=\"https://github.com/Vindorio/rookery\">How the accounts work</a>",
      "<a href=\"https://gudetimes.com/blog/we-couldve-built-that\">Why we built it this way</a></p>\n",
    ]),
  )
}

fn decided() -> String {
  band(
    "",
    h2("How a match is decided")
      <> "<p>Vindor finds the twelve contracts closest to your business, then four candidate partners for each. Jev, a model that answers typed questions with a probability, answers five about each pair: does the work fit, are you eligible, do you have the capacity, should you go as prime, team or pass, and is this the right partner. The rank is half fit, three tenths eligibility and one fifth capacity, and a pass counts for less than half. Every card shows the answers it was built from.</p>\n",
  )
}

fn open_data() -> String {
  band(
    "landing-alt",
    string.concat([
      h2("Built on public data"),
      "<ul class=\"landing-sources\">",
      "<li><b>SAM.gov contract opportunities</b>, from the public daily file.</li>",
      "<li><b>USAspending awards</b>, for who has won work like it.</li>",
      "<li><b><a href=\"/stats\">Stats</a></b> built from TxDOT and USAspending, where every number has its formula printed and <a href=\"/stats/review\">every source is checked</a>.</li>",
      "<li><b><a href=\"/vectors/notice.jsonl\">Published vectors</a></b>, so anyone can rebuild the search.</li>",
      "</ul>\n",
      "<h3>When the data moves.</h3>\n",
      "<p>Every morning at 06:15 New York time Vindor pulls the new file, reads it in and rebuilds Stats. A notice past its deadline drops out the same day.</p>\n",
    ]),
  )
}

fn on_vindor(signin: Bool) -> String {
  let link_card = fn(href, head, body) {
    "<a class=\"ui-card ui-card-square ui-card-interactive\" href=\""
    <> href
    <> "\"><h3 class=\"ui-card-title\">"
    <> head
    <> "</h3><p class=\"ui-card-content\">"
    <> body
    <> "</p></a>"
  }
  band(
    "",
    string.concat([
      h2("What's on vindor.io"),
      "<div class=\"landing-grid six\">",
      link_card("/matches", "Matches", "Prime, team or pass, with the partner."),
      link_card(
        "/search",
        "Search",
        "Every open notice, by words or NAICS code.",
      ),
      link_card(
        "/find",
        "First-timer finder",
        "Notices a new bidder can win, with reasons.",
      ),
      link_card("/stats", "Stats", "Who wins what, with every formula shown."),
      link_card(
        "/alternatives",
        "Open alternatives",
        "Open-source tools agencies already pay for in other forms.",
      ),
      case signin {
        True ->
          link_card(
            "/welcome",
            "Your account",
            "Your profile on the open network.",
          )
        False ->
          "<div class=\"ui-card ui-card-square\"><h3 class=\"ui-card-title\">Your account</h3><p class=\"ui-card-content\">Your profile on the open network.</p><p class=\"landing-soon\">Opening soon</p></div>"
      },
      "</div>\n",
      "<p class=\"landing-note\">Pursuits and the daily alert run on your own copy of Vindor.</p>\n",
    ]),
  )
}

fn small_shops() -> String {
  band(
    "landing-alt",
    h2("Built for the shops doing the work")
      <> "<p>Vindor is for businesses of one to twenty people, including ones that have never won a federal contract. It does the reading, so you can spend your time on the bids worth writing.</p>\n",
  )
}

fn questions() -> String {
  let qa = fn(q, a) {
    "<div class=\"landing-qa\"><h3>" <> q <> "</h3><p>" <> a <> "</p></div>"
  }
  band(
    "",
    string.concat([
      h2("Questions"),
      qa(
        "How is this different from a SAM.gov saved search?",
        "A saved search sends you every notice with the right words. Vindor reads each one against your business and says whether to bid, team or pass, and with whom.",
      ),
      qa(
        "Where does the data come from?",
        "SAM.gov's public contract file and USAspending's award data, both published by the federal government. Vindor refreshes them every morning.",
      ),
      qa(
        "Is my account ID my UEI?",
        "No. Your UEI is SAM.gov's ID for your business. Your account ID belongs to your account on the AT Protocol network. Vindor saves your UEI in the account as a record.",
      ),
      qa(
        "Can I take my records somewhere else?",
        "Yes. They live in your account, not in Vindor's database. Any AT Protocol app can read them, and you can move the account to another server.",
      ),
      qa(
        "What does it cost to look?",
        "Nothing. Matches, search, the finder and Stats are open to anyone, signed in or not.",
      ),
    ]),
  )
}
