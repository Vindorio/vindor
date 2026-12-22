//// Ready-to-post text about one notice: a Bluesky post and a Reddit reply.
//// Used by `make picks` and by the share link on the notice page.
////
//// Same rule as the scorer: say what the notice says, never who will win,
//// and nothing about what an award is worth.

import gleam/bool
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri
import vindor/config
import vindor/db
import vindor/embed/vectors
import vindor/finder
import vindor/finder/naics
import vindor/finder/store
import vindor_core/clock
import vindor_core/finder/breakin.{type Found, BidNow, Upcoming}
import vindor_core/finder/notice.{type Notice}
import vindor_core/finder/setaside
import vindor_core/finder/signals
import vindor_core/finder/text
import wisp

/// Bluesky's limit on a post, in characters.
pub const max_post = 300

/// SAM.gov registration takes weeks, so a contract closing sooner than this
/// isn't one to send a newcomer after.
pub const min_days = 14

/// A deadline further out than this is an open-ended announcement, not a
/// job to bid on.
pub const max_days = 120

/// Is this one worth posting about? Open for offers, reserved for small
/// businesses, enough time left, and nothing a reader would need a partner
/// or a prior relationship for.
pub fn worth_posting(found: Found) -> Bool {
  let n = found.notice
  let enough_time = case found.days_left {
    Some(days) -> days >= min_days && days <= max_days
    None -> False
  }
  let reserved = case setaside.normalize(n.contract.set_aside) {
    Ok(code) -> !list.contains(breakin.sole_source_codes, code)
    Error(Nil) -> False
  }
  found.stage == BidNow
  && enough_time
  && reserved
  && found.needs_partner == []
  && !n.signals.sole_source
}

/// The notice's page, tagged with where the link is being posted.
pub fn link(site: String, notice_id: String, from: Option(String)) -> String {
  site
  <> "/notices/"
  <> uri.percent_encode(notice_id)
  <> case from {
    Some(source) -> "?from=" <> source
    None -> ""
  }
}

/// A Bluesky post, at most `max_post` characters including the link.
pub fn bluesky(notice: Notice, found: Option(Found), link: String) -> String {
  let opening = case option.map(found, fn(f) { f.stage }) {
    Some(BidNow) -> "Open now: "
    Some(Upcoming) -> "Coming up: "
    None -> ""
  }
  let closing = case option.map(found, worth_posting) {
    Some(True) -> "\n\nThe reasons, and who has won work like it:\n" <> link
    Some(False) ->
      "\n\nWhat to know before bidding, and who has won work like it:\n" <> link
    None -> "\n\n" <> link
  }
  let place = case place(notice) {
    Some(place) -> " (" <> place <> ")"
    None -> ""
  }
  // The set-aside, the deadline and the past-performance line are the
  // post; a long title gives way to them.
  let key = facts(notice, found)
  let reserved =
    list.fold(key, 0, fn(total, sentence) {
      total + string.length(sentence) + 1
    })
  let fixed =
    string.length(opening) + string.length(place) + string.length(closing) + 1
  let title =
    text.clip(headline(notice), int.clamp(max_post - fixed - reserved, 24, 90))
  let head = opening <> title <> place <> "."
  let room = max_post - string.length(head) - string.length(closing)
  head <> fit(key, room) <> closing
}

/// A Reddit reply (Markdown) to someone asking how to find a first contract.
pub fn reddit(notice: Notice, found: Found, link: String) -> String {
  let where = case place(notice) {
    Some(place) -> " (" <> place <> ")"
    None -> ""
  }
  let agency = case notice.contract.agency {
    "" -> ""
    agency -> ", " <> text.agency(agency)
  }
  let closes = case notice.contract.deadline, found.days_left {
    "", _ -> []
    date, Some(days) -> [
      "Closes "
      <> text.long_date(date)
      <> " ("
      <> int.to_string(days)
      <> " days left)",
    ]
    date, None -> ["Closes " <> text.long_date(date)]
  }
  let points =
    list.flatten([
      // How the search matched is no use to the person being answered.
      found.reasons
        |> list.filter(fn(reason) {
          !string.starts_with(reason, "Title m")
          && !string.starts_with(reason, "Classed as")
        })
        |> list.take(3),
      list.take(found.cautions, 2),
      closes,
    ])
    |> list.map(fn(point) { "- " <> point })
    |> string.join("\n")
  string.concat([
    "There's one open right now that fits: **",
    headline(notice),
    "**",
    where,
    agency,
    ".\n\n",
    points,
    "\n\n",
    case notice.contract.link {
      "" -> ""
      sam -> "The notice on SAM.gov: " <> sam <> "\n\n"
    },
    "The reasons in full, who has won work like it, and people looking to team on it: ",
    link,
    "\n\n",
    "(I built Vindor. It's free, searching needs no login, and the data is SAM.gov's public file. Read the full notice before you bid.)",
  ])
}

/// The title as a person would say it.
pub fn headline(notice: Notice) -> String {
  notice.contract.title
  |> string.trim
  |> text.without_code_prefix
  |> text.soften
}

/// A post about "hvac" should be about a contract that says HVAC: every
/// search word has to be in the title. Stricter than the finder, which also
/// lists contracts that are only classed in the right industry.
pub fn on_topic(found: Found, terms: List(String)) -> Bool {
  let title = string.lowercase(found.notice.contract.title)
  terms != [] && list.all(terms, string.contains(title, _))
}

/// Where the work is, unless the title already says.
fn place(notice: Notice) -> Option(String) {
  let c = notice.contract
  let named =
    notice.city != ""
    && string.contains(string.lowercase(c.title), string.lowercase(notice.city))
  use <- bool.guard(named, None)
  case notice.city, c.state {
    "", "" -> None
    "", state -> Some(state)
    city, "" -> Some(text.soften(city))
    city, state -> Some(text.soften(city) <> ", " <> state)
  }
}

/// Short factual sentences a post shouldn't go without: who it is reserved
/// for, whether the summary asks for a track record, and the time left.
fn facts(notice: Notice, found: Option(Found)) -> List(String) {
  let s = notice.signals
  let days = case found {
    Some(f) ->
      case f.days_left, f.stage {
        Some(days), BidNow if days >= 2 -> [
          int.to_string(days) <> " days left to bid.",
        ]
        Some(days), Upcoming if days >= 2 -> [
          int.to_string(days) <> " days left to respond.",
        ]
        _, _ -> []
      }
    None -> []
  }
  list.flatten([
    case setaside.normalize(notice.contract.set_aside) {
      Ok(code) -> [text.capitalise(setaside.label(code)) <> "."]
      Error(Nil) -> []
    },
    case found, s.past_performance, s.text_length >= signals.enough_text {
      Some(_), False, True -> [
        "The notice summary doesn't mention past performance.",
      ]
      _, _, _ -> []
    },
    days,
  ])
}

/// As many sentences as fit in `room` characters, each led by a space.
fn fit(sentences: List(String), room: Int) -> String {
  case sentences {
    [] -> ""
    [first, ..rest] ->
      case string.length(first) + 1 <= room {
        True -> " " <> first <> fit(rest, room - string.length(first) - 1)
        False -> fit(rest, room)
      }
  }
}

// --- `make picks` and `make numbers` --------------------------------------------

/// `make picks TRADE=janitorial [STATE=TX] [COUNT=3] [CERT=small]` prints
/// drafts for the best notices to post about. `make numbers
/// TRADES="janitorial,landscaping"` prints today's counts for a numbers
/// post. Both read the database; neither posts anything.
pub fn main() -> Nil {
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(conn)
  let assert Ok(Nil) = naics.ensure(conn, priv)
  let _ = store.sync(conn, None)
  let find = fn(q, state, certifications, limit) {
    finder.find(
      conn,
      model,
      finder.Params(q:, naics: [], state:, certifications:, limit:),
      clock.today(),
    )
  }
  case setting("VINDOR_PICKS_NUMBERS"), setting("VINDOR_PICKS_TRADE") {
    Some(trades), _ ->
      numbers(
        string.split(trades, ",")
          |> list.map(string.trim)
          |> list.filter(fn(t) { t != "" }),
        fn(trade) { find(trade, None, [], 1000) },
      )
    None, Some(trade) -> {
      let state = setting("VINDOR_PICKS_STATE") |> option.map(string.uppercase)
      let count =
        setting("VINDOR_PICKS_COUNT")
        |> option.then(fn(n) { option.from_result(int.parse(n)) })
        |> option.unwrap(3)
      let certifications = case setting("VINDOR_PICKS_CERT") {
        Some(cert) -> [string.lowercase(cert)]
        None -> ["small"]
      }
      let site =
        setting("VINDOR_PUBLIC_URL") |> option.unwrap("https://vindor.io")
      io.println(drafts(
        find(trade, state, certifications, 200),
        trade:,
        state:,
        count:,
        site:,
      ))
    }
    None, None ->
      io.println(
        "make picks TRADE=janitorial [STATE=TX] [COUNT=3] [CERT=small]\nmake numbers TRADES=\"janitorial,landscaping\"",
      )
  }
}

fn setting(name: String) -> Option(String) {
  case config.get(name) |> result.map(string.trim) {
    Ok(value) if value != "" -> Some(value)
    _ -> None
  }
}

/// The drafts for the `count` best notices of a search that are worth
/// posting about and say the trade in their title.
pub fn drafts(
  results: finder.Results,
  trade trade: String,
  state state: Option(String),
  count count: Int,
  site site: String,
) -> String {
  let chosen =
    results.found
    |> list.filter(worth_posting)
    |> list.filter(on_topic(_, results.terms))
    |> list.filter(fn(f) {
      case state {
        Some(code) -> f.notice.contract.state == code
        None -> True
      }
    })
    |> list.take(count)
  case chosen {
    [] ->
      "No small-business set-aside naming \""
      <> trade
      <> "\" in its title is open with "
      <> int.to_string(min_days)
      <> "+ days left"
      <> case state {
        Some(code) -> " in " <> code <> ". Try without STATE."
        None -> "."
      }
    _ ->
      list.map(chosen, fn(found) {
        let n = found.notice
        let post =
          bluesky(n, Some(found), link(site, n.contract.id, Some("bluesky")))
        string.concat([
          "\n================================================================\n",
          n.contract.title,
          "\n",
          n.contract.link,
          "\n\n--- Bluesky (",
          int.to_string(string.length(post)),
          " of ",
          int.to_string(max_post),
          " characters) ---\n",
          post,
          "\n\n--- Reddit reply ---\n",
          reddit(n, found, link(site, n.contract.id, Some("reddit"))),
        ])
      })
      |> string.join("\n")
  }
}

/// Today's counts for a numbers post: per trade, how many notices are open
/// for offers, how many of those are reserved for small businesses, and how
/// many of those never mention past performance.
fn numbers(trades: List(String), find: fn(String) -> finder.Results) -> Nil {
  io.println(
    "trade: open for offers / reserved for small businesses / of those, no mention of past performance",
  )
  list.each(trades, fn(trade) { io.println(count_line(trade, find(trade))) })
}

pub fn count_line(trade: String, results: finder.Results) -> String {
  let open =
    list.filter(results.found, fn(f) { f.stage == BidNow })
    |> list.map(fn(f) { f.notice })
  let reserved =
    list.filter(open, fn(n) {
      case setaside.normalize(n.contract.set_aside) {
        Ok(code) ->
          !list.contains(breakin.sole_source_codes, code)
          && result.unwrap(setaside.accepted(code), []) != []
        Error(Nil) -> False
      }
    })
  let no_track_record =
    list.filter(reserved, fn(n) {
      !n.signals.past_performance
      && n.signals.text_length >= signals.enough_text
    })
  trade
  <> ": "
  <> int.to_string(list.length(open))
  <> " / "
  <> int.to_string(list.length(reserved))
  <> " / "
  <> int.to_string(list.length(no_track_record))
  // Say what was counted, so the post can word it accurately.
  <> case results.industries {
    [] -> "   (title matches only)"
    industries ->
      "   (counted: "
      <> string.join(list.map(industries, fn(i) { i.1 }), "; ")
      <> ")"
  }
}
