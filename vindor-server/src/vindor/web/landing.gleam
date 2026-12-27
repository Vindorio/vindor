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

const subhead = "SAM.gov tells you a contract exists. Vindor tells you whether to bid, team up or pass, and names the partner. Your company's record stays in an account you own."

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
      grid(),
      case l.showcase {
        Some(#(found, industry)) -> showcase(found, industry)
        None -> ""
      },
      account(l.signin),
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
    "</head>\n<body>\n",
    pages.site_banner(),
    "<div class=\"landing\" data-ui-theme=\"light\" data-ui-radius=\"square\">\n",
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
    "<a href=\"/docs\">Docs</a>",
    "<a href=\"/matches\">Matches</a>",
    "<a href=\"/find\">Finder</a>",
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
    "<a href=\"/docs\">Docs</a>",
    "<a href=\"https://github.com/Vindorio/vindor\">Code</a>",
    "<a href=\"https://github.com/Vindorio/rookery\">Rookery</a>",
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

fn hero(_l: Landing) -> String {
  band(
    "landing-hero",
    string.concat([
      eyebrow("VINDOR · OPEN SOURCE · ON AT PROTOCOL"),
      "<h1>The people can work for the people.</h1>\n",
      "<p class=\"landing-lede\">",
      subhead,
      "</p>\n",
      "<div class=\"landing-buttons\"><a class=\"ui-button ui-button-solid ui-button-medium ui-button-square\" href=\"/docs\">Read the docs</a>",
      "<a class=\"ui-button ui-button-outline ui-button-medium ui-button-square\" href=\"/matches\">See today's matches</a></div>\n",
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
      <> "</b> open federal contracts&emsp;<b>"
      <> txdot.thousands(l.partners)
      <> "</b> partners&emsp;<b>06:15</b> new file every morning, New York time"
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

fn icon(path: String) -> String {
  "<svg class=\"ui-icon\" viewBox=\"0 0 15 15\" fill=\"currentColor\" aria-hidden=\"true\" focusable=\"false\"><path d=\""
  <> path
  <> "\"></path></svg>"
}

fn icon_target() -> String {
  icon(
    "M7.50061 0.899994C11.1454 0.900311 14.1002 3.8557 14.1002 7.50058C14.0999 11.1452 11.1452 14.0999 7.50061 14.1002C3.85573 14.1002 0.900341 11.1454 0.900024 7.50058C0.900024 3.8555 3.85554 0.899994 7.50061 0.899994ZM7.50061 1.80038C4.35259 1.80038 1.80042 4.35256 1.80042 7.50058C1.80073 10.6483 4.35279 13.1998 7.50061 13.1998C10.6481 13.1995 13.1995 10.6481 13.1998 7.50058C13.1998 4.35276 10.6483 1.8007 7.50061 1.80038ZM7.49963 3.0748C9.94334 3.0748 11.9242 5.05592 11.9244 7.4996C11.9244 9.94344 9.94347 11.9244 7.49963 11.9244C5.05596 11.9242 3.07483 9.94331 3.07483 7.4996C3.07504 5.05606 5.05609 3.07502 7.49963 3.0748ZM7.49963 3.92441C5.52554 3.92463 3.92465 5.5255 3.92444 7.4996C3.92444 9.47387 5.52541 11.0746 7.49963 11.0748C9.47403 11.0748 11.0748 9.474 11.0748 7.4996C11.0746 5.52537 9.4739 3.92441 7.49963 3.92441ZM7.49963 5.2496C8.74213 5.2496 9.74942 6.25714 9.74963 7.4996C9.74963 8.74224 8.74227 9.7496 7.49963 9.7496C6.25718 9.74938 5.24963 8.7421 5.24963 7.4996C5.24985 6.25728 6.25731 5.24982 7.49963 5.2496ZM7.49963 6.05038C6.69914 6.0506 6.05063 6.69911 6.05042 7.4996C6.05042 8.30027 6.69901 8.94958 7.49963 8.9498C8.30044 8.9498 8.94983 8.30041 8.94983 7.4996C8.94962 6.69897 8.30031 6.05038 7.49963 6.05038Z",
  )
}

fn icon_check_circled() -> String {
  icon(
    "M7.49915 0.877045C11.1566 0.877045 14.1218 3.84178 14.1222 7.49911C14.1222 11.1568 11.1568 14.1222 7.49915 14.1222C3.84181 14.1218 0.877075 11.1565 0.877075 7.49911C0.877486 3.84203 3.84206 0.877456 7.49915 0.877045ZM7.49915 1.82626C4.36673 1.82667 1.8267 4.3667 1.82629 7.49911C1.82629 10.6319 4.36648 13.1716 7.49915 13.172C10.6321 13.172 13.172 10.6321 13.172 7.49911C13.1716 4.36645 10.6319 1.82626 7.49915 1.82626ZM9.34094 4.96201C9.49988 4.73626 9.81241 4.68202 10.0382 4.84091C10.2639 4.99988 10.3182 5.31242 10.1593 5.53818L6.99231 10.0382C6.90692 10.1594 6.7719 10.236 6.62415 10.2481C6.47636 10.2602 6.33063 10.2064 6.22668 10.1007L4.64368 8.4874L5.00012 8.13779L5.35657 7.7872L6.51965 8.97079L9.34094 4.96201ZM4.64954 7.78036C4.84653 7.58696 5.16309 7.5903 5.35657 7.7872L4.64368 8.4874C4.45023 8.29035 4.4525 7.97382 4.64954 7.78036Z",
  )
}

fn icon_reader() -> String {
  icon(
    "M10.7998 1C11.1175 1 11.3914 0.999318 11.6143 1.02051C11.8445 1.04243 12.0723 1.09085 12.2842 1.22071L12.4287 1.32227C12.5674 1.43161 12.6865 1.56449 12.7793 1.71582L12.8623 1.87793C12.9317 2.04202 12.9631 2.21314 12.9795 2.38574C13.0007 2.60863 13 2.88254 13 3.2002V11.7998C13 12.1175 13.0007 12.3914 12.9795 12.6143C12.9631 12.7869 12.9317 12.958 12.8623 13.1221L12.7793 13.2842C12.6865 13.4355 12.5674 13.5684 12.4287 13.6777L12.2842 13.7793C12.0723 13.9092 11.8445 13.9576 11.6143 13.9795C11.3914 14.0007 11.1175 14 10.7998 14H4.2002C3.88254 14 3.60863 14.0007 3.38574 13.9795C3.21314 13.9631 3.04202 13.9317 2.87793 13.8623L2.71582 13.7793C2.56449 13.6865 2.43161 13.5674 2.32227 13.4287L2.22071 13.2842C2.09085 13.0723 2.04243 12.8445 2.02051 12.6143C1.99932 12.3914 2 12.1175 2 11.7998V3.2002C2 2.88254 1.99932 2.60863 2.02051 2.38574C2.04243 2.15553 2.09085 1.92772 2.22071 1.71582L2.32227 1.57129C2.43161 1.43264 2.56449 1.31347 2.71582 1.22071L2.87793 1.1377C3.04202 1.06828 3.21314 1.03694 3.38574 1.02051C3.60863 0.999318 3.88254 1 4.2002 1H10.7998ZM4.2002 2C3.86317 2 3.64504 2.00096 3.48047 2.0166C3.4021 2.02407 3.34877 2.03364 3.31153 2.04395L3.23828 2.07324C3.2047 2.09384 3.17415 2.11882 3.14649 2.14649L3.07324 2.23828C3.05581 2.26673 3.03155 2.32358 3.0166 2.48047C3.00096 2.64504 3 2.86317 3 3.2002V11.7998C3 12.1368 3.00096 12.355 3.0166 12.5195C3.03155 12.6764 3.05581 12.7333 3.07324 12.7617L3.14649 12.8535C3.17415 12.8812 3.2047 12.9062 3.23828 12.9268L3.31153 12.9561C3.34877 12.9664 3.4021 12.9759 3.48047 12.9834C3.64504 12.999 3.86317 13 4.2002 13H10.7998C11.1368 13 11.355 12.999 11.5195 12.9834C11.6764 12.9685 11.7333 12.9442 11.7617 12.9268L11.8535 12.8535C11.8812 12.8259 11.9062 12.7953 11.9268 12.7617L11.9561 12.6885C11.9664 12.6512 11.9759 12.5979 11.9834 12.5195C11.999 12.355 12 12.1368 12 11.7998V3.2002C12 2.86317 11.999 2.64504 11.9834 2.48047C11.9759 2.4021 11.9664 2.34877 11.9561 2.31153L11.9268 2.23828C11.9062 2.2047 11.8812 2.17415 11.8535 2.14649L11.7617 2.07324C11.7333 2.05581 11.6764 2.03155 11.5195 2.0166C11.355 2.00096 11.1368 2 10.7998 2H4.2002ZM8 10C8.27614 10 8.5 10.2239 8.5 10.5C8.5 10.7761 8.27614 11 8 11H5C4.72386 11 4.5 10.7761 4.5 10.5C4.5 10.2239 4.72386 10 5 10H8ZM10 7C10.2761 7 10.5 7.22386 10.5 7.5C10.5 7.77614 10.2761 8 10 8H5C4.72386 8 4.5 7.77614 4.5 7.5C4.5 7.22386 4.72386 7 5 7H10ZM10.1006 4.00977C10.3286 4.05629 10.5 4.25829 10.5 4.5C10.5 4.74172 10.3286 4.94371 10.1006 4.99024L10 5H5C4.72386 5 4.5 4.77614 4.5 4.5C4.5 4.22386 4.72386 4 5 4H10L10.1006 4.00977Z",
  )
}

fn icon_checkbox() -> String {
  icon(
    "M12.1025 2.00488C12.6067 2.05621 13 2.48232 13 3V12L12.9951 12.1025C12.9472 12.573 12.573 12.9472 12.1025 12.9951L12 13H3L2.89746 12.9951C2.42703 12.9472 2.05278 12.573 2.00488 12.1025L2 12V3C2 2.48232 2.39333 2.05621 2.89746 2.00488L3 2H12L12.1025 2.00488ZM3 12H12V3H3V12ZM9.52539 4.94531C9.6817 4.71784 9.99311 4.66021 10.2207 4.81641C10.448 4.97276 10.5058 5.28418 10.3496 5.51172L7.09082 10.2607C7.00213 10.3898 6.8576 10.4704 6.70117 10.4775C6.54468 10.4847 6.39306 10.4174 6.29297 10.2969L4.42773 8.04785L4.37109 7.96387C4.2615 7.75883 4.30741 7.49807 4.49316 7.34375C4.67904 7.18956 4.94366 7.19251 5.125 7.33789L5.19727 7.40918L6.63965 9.14746L9.52539 4.94531Z",
  )
}

fn icon_id_card() -> String {
  icon(
    "M14 3.00006C14.5523 3.00006 15 3.44778 15 4.00006V11.0001C15 11.5523 14.5523 12.0001 14 12.0001H1L0.897461 11.9952C0.393331 11.9438 0 11.5177 0 11.0001V4.00006C0 3.44778 0.447715 3.00006 1 3.00006H14ZM1 11.0001H14V4.00006H1V11.0001ZM5.75 5.00006C5.88807 5.00006 6 5.11199 6 5.25006V9.75006C5.99997 9.8881 5.88805 10.0001 5.75 10.0001H2.25C2.11195 10.0001 2.00003 9.8881 2 9.75006V5.25006C2 5.11199 2.11193 5.00006 2.25 5.00006H5.75ZM12.5 9.00006C12.7761 9.00006 13 9.22392 13 9.50006C13 9.77618 12.7761 10.0001 12.5 10.0001H7.5C7.22388 10.0001 7.00003 9.77618 7 9.50006C7 9.22392 7.22386 9.00006 7.5 9.00006H12.5ZM10.5 7.00006C10.7761 7.00006 11 7.22392 11 7.50006C11 7.77618 10.7761 8.00006 10.5 8.00006H7.5C7.22388 8.00006 7.00003 7.77618 7 7.50006C7 7.22392 7.22386 7.00006 7.5 7.00006H10.5ZM11.5 5.00006C11.7761 5.00006 12 5.22392 12 5.50006C12 5.77618 11.7761 6.00006 11.5 6.00006H7.5C7.22388 6.00006 7.00003 5.77618 7 5.50006C7 5.22392 7.22386 5.00006 7.5 5.00006H11.5Z",
  )
}

fn icon_code() -> String {
  icon(
    "M9.03606 2.31408C9.13865 2.05778 9.42913 1.93325 9.68548 2.03576C9.94183 2.1383 10.0663 2.42881 9.9638 2.68517L5.9638 12.6852C5.86124 12.9416 5.57077 13.066 5.31438 12.9635C5.05802 12.8609 4.93351 12.5705 5.03606 12.3141L9.03606 2.31408ZM11.1464 5.14611C11.3173 4.97532 11.5813 4.95355 11.7753 5.08166L11.8534 5.14611L13.8534 7.14611L13.9179 7.22423C14.046 7.41829 14.0242 7.68227 13.8534 7.85314L11.8534 9.85314C11.6582 10.0484 11.3417 10.0484 11.1464 9.85314C10.9512 9.65787 10.9512 9.34135 11.1464 9.14611L12.7929 7.49962L11.1464 5.85314L11.082 5.77501C10.9539 5.58094 10.9756 5.31695 11.1464 5.14611ZM3.14641 5.14611C3.34166 4.95094 3.6582 4.95094 3.85344 5.14611C4.04868 5.34135 4.04864 5.65787 3.85344 5.85314L2.20696 7.49962L3.85344 9.14611L3.9179 9.22423C4.04605 9.41829 4.02425 9.68227 3.85344 9.85314C3.68258 10.024 3.41862 10.0458 3.22454 9.91759L3.14641 9.85314L1.14641 7.85314C0.951218 7.65787 0.951173 7.34135 1.14641 7.14611L3.14641 5.14611Z",
  )
}

fn grid() -> String {
  let card = fn(href, ico, head, body) {
    "<a class=\"ui-card ui-card-square ui-card-interactive landing-feature\" href=\""
    <> href
    <> "\">"
    <> ico
    <> "<h3 class=\"ui-card-title\">"
    <> head
    <> "</h3><p class=\"ui-card-content\">"
    <> body
    <> "</p></a>"
  }
  band(
    "",
    string.concat([
      h2("Start here"),
      "<div class=\"landing-grid two\">",
      card(
        "/matches",
        icon_target(),
        "Matches",
        "Prime, team or pass for each notice, with the partner to bring.",
      ),
      card(
        "/find",
        icon_check_circled(),
        "First-timer finder",
        "Notices a business with no federal awards can still win, and what to check first.",
      ),
      card(
        "/docs",
        icon_reader(),
        "How a match is decided",
        "Five questions, one rank, and the places it can mislead you.",
      ),
      card(
        "/docs/tests",
        icon_checkbox(),
        "Test cases",
        "Every test Jev is checked against, including the ones it gets wrong.",
      ),
      card(
        "#account",
        icon_id_card(),
        "Your company's account",
        "Your profile and bid records, in an account you own.",
      ),
      card(
        "https://github.com/Vindorio/vindor",
        icon_code(),
        "The code",
        "Apache-2.0. Run it on your computer, change it, or fork it.",
      ),
      "</div>\n",
      "<p class=\"landing-note\">Pursuits and the daily alert run on your own copy of Vindor.</p>\n",
    ]),
  )
}

fn account(signin: Bool) -> String {
  "<section class=\"landing-band landing-alt\" id=\"account\"><div class=\"landing-inner\">\n"
  <> string.concat([
    eyebrow("AT PROTOCOL"),
    h2("Your company's account, not ours"),
    "<p>Vindor builds its own product and decides how it works, so it can change fast. What it builds on stays open. When you sign up, Vindor makes your company an account on the AT Protocol network, the same open network Bluesky runs on. Your profile and your bid records live in that account. Vindor is one app that reads them; any other app can read them too.</p>\n",
    "<p>So you don't have to trust Vindor to stay good. If it stops working for you, move your account to another server and take your record with you. The code is open source too: anyone can run their own copy or change it.</p>\n",
    "<table class=\"landing-table\"><tbody>",
    "<tr><th scope=\"row\">Handle</th><td>Your company's name on the network, like <code>acme.vindor.io</code>. You can change it.</td></tr>",
    "<tr><th scope=\"row\">Account ID</th><td>Permanent. It stays the same if you change your handle or move servers.</td></tr>",
    "<tr><th scope=\"row\">UEI</th><td>SAM.gov's ID for your business. It is saved in your account as a record. It is not your account ID.</td></tr>",
    "</tbody></table>\n",
    case signin {
      True ->
        create_account(
          "ui-button ui-button-solid ui-button-medium ui-button-square",
        )
      False ->
        "<p class=\"landing-soon\">Company accounts open on vindor.io soon.</p>"
    },
    "<p class=\"landing-links\"><a href=\"https://github.com/Vindorio/rookery\">How the accounts work</a>",
    "<a href=\"https://gudetimes.com/blog/we-couldve-built-that\">Why we built it this way</a>",
    "<a href=\"https://github.com/Vindorio/vindor\">Read the code</a></p>\n",
  ])
  <> "</div></section>\n"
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
        "Does it show notices before the RFP?",
        "Yes. Sources sought, pre-solicitations and special notices sit next to the solicitations, so you can answer an agency while it is still describing its problem.",
      ),
      qa(
        "Who is it for?",
        "Businesses of one to twenty people, including ones that have never won a federal contract. Vindor does the reading, so you can spend your time on the bids worth writing.",
      ),
      qa(
        "Where does the data come from?",
        "SAM.gov's public contract file and USAspending's award data, both published by the federal government. Vindor pulls them every morning at 06:15 New York time, and a notice past its deadline drops out the same day. The search vectors are <a href=\"/vectors/notice.jsonl\">published</a> too, so anyone can rebuild the search.",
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
        "Is it open source?",
        "Yes, under Apache-2.0. The code is on <a href=\"https://github.com/Vindorio/vindor\">GitHub</a>, and <a href=\"/docs\">the docs</a> say how to run it on your computer.",
      ),
      qa(
        "What does it cost to look?",
        "Nothing. Matches, the finder and search are open to anyone, signed in or not.",
      ),
    ]),
  )
}
