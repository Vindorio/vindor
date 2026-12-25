//// The daily alert: `make alert`, or "Send alert now" on the Monitor tab.
////
//// 1. Candidates are open notices the ingest first saw since the last alert
////    and that were never emailed.
//// 2. Vector search keeps the closest `alert_pool` (40) to the profile and
////    Jev judges those, through the same matcher the Matches tab uses.
//// 3. Kept: route is not pass, rank at least `alert_min_rank` (0.45), the
////    best `alert_max_items` (10).
//// 4. Tracked notices (open pursuits) due in 7 days and in 2 days are added,
////    once each, each with the pursuit's stage and its next step from the
////    guide.
//// 5. Nothing to say means no email. Otherwise one email goes out, and only
////    once the mail provider has accepted it are its notices recorded as
////    sent. A failed send changes nothing, so the next run tries again.

import gleam/bit_array
import gleam/crypto
import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/io
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/calendar
import gleam/time/duration
import gleam/time/timestamp
import sqlight.{type Connection}
import vindor/alerts/mailer.{type Config, type Email, Email}
import vindor/config
import vindor/db.{type Profile}
import vindor/embed/model2vec.{type Model}
import vindor/embed/vectors
import vindor/matching/jev
import vindor/matching/matcher.{type Match}
import vindor/pursuit
import vindor_core/clock
import vindor_core/contract.{type Contract}
import wisp

/// Two route answers this close together are a close call (the same rule the
/// match cards use).
pub const close_call_gap = 0.2

/// A notice with an open pursuit, and which reminders already went out.
pub type Tracked {
  Tracked(
    contract: Contract,
    reminded_7: Bool,
    reminded_2: Bool,
    /// The pursuit's stage.
    stage: pursuit.Stage,
    /// The guide's next-step text for this pursuit right now.
    next: String,
  )
}

pub type Reminder {
  Reminder(
    contract: Contract,
    days: Int,
    /// `which` is 7 or 2: which of the two reminders this is.
    which: Int,
    /// The pursuit's stage.
    stage: pursuit.Stage,
    /// The guide's next-step text for this pursuit right now.
    next: String,
  )
}

pub type Digest {
  Digest(
    /// YYYY-MM-DD.
    today: String,
    fresh: List(Match),
    reminders: List(Reminder),
    /// New notices since the last alert, and how many of them Jev judged.
    new_notices: Int,
    judged: Int,
    cutoff: Float,
  )
}

pub type Outcome {
  Sent(provider_id: String, items: Int, reminders: Int)
  DryRun(path: String, items: Int, reminders: Int)
  NothingNew(new_notices: Int, judged: Int)
  NotSent(why: String)
}

pub fn main() -> Nil {
  let db_path = config.get("VINDOR_DB") |> result.unwrap("vindor.db")
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(conn)
  let outcome =
    run(
      conn,
      model,
      jev.env_key(),
      db_path,
      mailer.config(),
      clock.now(),
      clock.today(),
    )
  io.println(describe(outcome))
}

pub fn describe(outcome: Outcome) -> String {
  case outcome {
    Sent(_, items, reminders) -> "Alert sent: " <> counts(items, reminders)
    DryRun(path, items, reminders) ->
      "Dry run, nothing sent: "
      <> counts(items, reminders)
      <> " written to "
      <> path
    NothingNew(new_notices, judged) ->
      "Nothing new worth an email: "
      <> int.to_string(new_notices)
      <> " new "
      <> plural(new_notices, "notice", "notices")
      <> ", "
      <> int.to_string(judged)
      <> " judged, none kept"
    NotSent(why) -> "Alert not sent: " <> why
  }
}

fn counts(items: Int, reminders: Int) -> String {
  int.to_string(items)
  <> " new "
  <> plural(items, "notice", "notices")
  <> case reminders {
    0 -> ""
    _ ->
      ", "
      <> int.to_string(reminders)
      <> " "
      <> plural(reminders, "reminder", "reminders")
  }
}

fn plural(n: Int, one: String, many: String) -> String {
  case n {
    1 -> one
    _ -> many
  }
}

// --- choosing ----------------------------------------------------------------

pub fn min_rank(conn: Connection) -> Float {
  db.setting(conn, "alert_min_rank", "0.45")
  |> float.parse
  |> result.unwrap(0.45)
}

pub fn max_items(conn: Connection) -> Int {
  db.setting(conn, "alert_max_items", "10") |> int.parse |> result.unwrap(10)
}

pub fn pool(conn: Connection) -> Int {
  db.setting(conn, "alert_pool", "40") |> int.parse |> result.unwrap(40)
}

/// Open notices first seen since the last alert that were never emailed.
/// Seed notices have no `first_seen`, so they are never "new".
pub fn candidate_ids(conn: Connection, today: String) -> List(String) {
  sqlight.query(
    "select c.id from contracts c
     where c.active = 1 and c.first_seen > ? and c.deadline >= ?
       and not exists
         (select 1 from alert_items i where i.contract_id = c.id)",
    on: conn,
    with: [
      sqlight.text(db.setting(conn, "alert_since", "")),
      sqlight.text(today),
    ],
    expecting: decode.at([0], decode.string),
  )
  |> result.unwrap([])
}

/// What is worth emailing: not a pass, at or above the cutoff, best first,
/// at most `most`.
pub fn pick(matches: List(Match), cutoff: Float, most: Int) -> List(Match) {
  matches
  |> list.filter(fn(m) { matcher.route_of(m) != "pass" && m.rank >=. cutoff })
  |> list.sort(fn(a, b) { float.compare(b.rank, a.rank) })
  |> list.take(most)
}

/// Whole days from `today` to `deadline` (both start with YYYY-MM-DD).
pub fn days_until(today: String, deadline: String) -> Result(Int, Nil) {
  clock.days_until(today, deadline)
}

/// A tracked notice is reminded about twice: when it is 7 days away or
/// less, and when it is 2 days away or less. Tracked late, it gets only
/// the reminder that still applies.
pub fn due_reminders(tracked: List(Tracked), today: String) -> List(Reminder) {
  list.filter_map(tracked, fn(notice) {
    use days <- result.try(days_until(today, notice.contract.deadline))
    case days {
      d if d < 0 -> Error(Nil)
      d if d <= 2 && !notice.reminded_2 ->
        Ok(Reminder(notice.contract, d, 2, notice.stage, notice.next))
      d if d > 2 && d <= 7 && !notice.reminded_7 ->
        Ok(Reminder(notice.contract, d, 7, notice.stage, notice.next))
      _ -> Error(Nil)
    }
  })
  |> list.sort(fn(a, b) { int.compare(a.days, b.days) })
}

/// Notices with an open pursuit: a bid can still go in, so a reminder helps.
pub fn tracked(conn: Connection, today: String) -> List(Tracked) {
  pursuit.all(conn)
  |> list.filter(fn(p) { pursuit.open(p.stage) })
  |> list.map(fn(p) {
    Tracked(
      p.contract,
      p.reminded_7,
      p.reminded_2,
      p.stage,
      pursuit.guide(conn, p, today).next,
    )
  })
}

/// Everything the email would say right now. Asks Jev (answers are cached).
pub fn build(
  conn: Connection,
  profile: Profile,
  model: Model,
  key: Option(String),
  db_path: String,
  today: String,
) -> Digest {
  let ids = candidate_ids(conn, today)
  let cutoff = min_rank(conn)
  let judged = case ids {
    [] -> []
    _ ->
      matcher.run(
        conn,
        profile,
        model,
        matcher.Options(
          db_path:,
          key:,
          limit: pool(conn),
          only: Some(ids),
          today:,
        ),
      )
  }
  let fresh = pick(judged, cutoff, max_items(conn))
  let in_fresh = list.map(fresh, fn(m) { m.contract.id })
  let reminders =
    due_reminders(tracked(conn, today), today)
    |> list.filter(fn(r) { !list.contains(in_fresh, r.contract.id) })
  Digest(
    today:,
    fresh:,
    reminders:,
    new_notices: list.length(ids),
    judged: list.length(judged),
    cutoff:,
  )
}

// --- running -----------------------------------------------------------------

/// Build the alert, send it (or write it, on a dry run), and record what
/// happened.
pub fn run(
  conn: Connection,
  model: Model,
  key: Option(String),
  db_path: String,
  config: Config,
  now: String,
  today: String,
) -> Outcome {
  let started = timestamp.system_time()
  let outcome = case db.profile(conn) {
    Error(Nil) -> record(conn, None, config, mailer.Refused(no_profile), now)
    Ok(profile) -> {
      let digest = build(conn, profile, model, key, db_path, today)
      case digest.fresh, digest.reminders {
        [], [] -> record_nothing(conn, digest, config, now)
        _, _ -> {
          let email = render(digest, config.public_url)
          let delivery =
            mailer.deliver(config, email, idempotency_key(config, digest))
          record(conn, Some(#(digest, email)), config, delivery, now)
        }
      }
    }
  }
  let ms =
    timestamp.difference(started, timestamp.system_time())
    |> duration.to_milliseconds
  db.log_event(
    conn,
    kind: "alert",
    ok: case outcome {
      NotSent(_) -> False
      _ -> True
    },
    ms:,
    cached: False,
    tokens: 0,
    summary: describe(outcome),
    detail: json.object([#("mail", json.string(mailer.mode(config)))]),
  )
  outcome
}

const no_profile = "there is no profile yet; save one on the Profile tab"

/// The same email twice in a day is sent once.
pub fn idempotency_key(config: Config, digest: Digest) -> String {
  let parts =
    list.flatten([
      [option.unwrap(config.to, "")],
      list.map(digest.fresh, fn(m) { m.contract.id }),
      list.map(digest.reminders, fn(r) {
        r.contract.id <> "/" <> int.to_string(r.which)
      }),
    ])
  "vindor-alert/"
  <> string.join(parts, ",")
  |> bit_array.from_string
  |> crypto.hash(crypto.Sha256, _)
  |> bit_array.base16_encode
  |> string.slice(0, 40)
  |> string.lowercase
}

fn record_nothing(
  conn: Connection,
  digest: Digest,
  config: Config,
  now: String,
) -> Outcome {
  let outcome = NothingNew(digest.new_notices, digest.judged)
  insert_alert(conn, config, "", 0, 0, "", "nothing new", describe(outcome))
  // These notices were looked at and not kept: don't judge them again.
  db.set_setting(conn, "alert_since", now)
  outcome
}

/// Record a delivery. Public so tests can stand in for the mail provider.
pub fn record(
  conn: Connection,
  sent: Option(#(Digest, Email)),
  config: Config,
  delivery: mailer.Delivery,
  now: String,
) -> Outcome {
  let #(items, reminders, subject) = case sent {
    Some(#(digest, email)) -> #(
      list.length(digest.fresh),
      list.length(digest.reminders),
      email.subject,
    )
    None -> #(0, 0, "")
  }
  case delivery, sent {
    mailer.Accepted(id), Some(#(digest, _)) -> {
      use <- db.transaction(conn)
      let alert =
        insert_alert(conn, config, subject, items, reminders, id, "sent", "")
      list.each(digest.fresh, fn(m) {
        sqlight.query(
          "insert or ignore into alert_items (contract_id, alert_id)
           values (?, ?)",
          on: conn,
          with: [sqlight.text(m.contract.id), sqlight.int(alert)],
          expecting: decode.success(Nil),
        )
      })
      list.each(digest.reminders, fn(r) {
        // The 2-day reminder also settles the 7-day one.
        pursuit.mark_reminded(conn, r.contract.id, r.which)
      })
      db.set_setting(conn, "alert_since", now)
      Sent(id, items, reminders)
    }
    mailer.Written(path), _ -> {
      insert_alert(conn, config, subject, items, reminders, "", "dry run", path)
      DryRun(path, items, reminders)
    }
    mailer.Refused(why), _ -> {
      insert_alert(conn, config, subject, items, reminders, "", "failed", why)
      NotSent(why)
    }
    mailer.Accepted(_), None -> NotSent("nothing was built to send")
  }
}

fn insert_alert(
  conn: Connection,
  config: Config,
  subject: String,
  items: Int,
  reminders: Int,
  provider_id: String,
  status: String,
  detail: String,
) -> Int {
  let _ =
    sqlight.query(
      "insert into alerts
         (recipient, subject, items, reminders, provider_id, status, detail)
       values (?, ?, ?, ?, ?, ?, ?)",
      on: conn,
      with: [
        sqlight.text(option.unwrap(config.to, "")),
        sqlight.text(subject),
        sqlight.int(items),
        sqlight.int(reminders),
        sqlight.text(provider_id),
        sqlight.text(status),
        sqlight.text(detail),
      ],
      expecting: decode.success(Nil),
    )
  db.scalar(conn, "select max(id) from alerts", [])
}

// --- the email ---------------------------------------------------------------

pub fn render(digest: Digest, public_url: String) -> Email {
  Email(
    subject: subject(digest),
    html: html(digest, public_url),
    text: text(digest, public_url),
  )
}

pub fn subject(digest: Digest) -> String {
  let new = list.length(digest.fresh)
  let due = list.length(digest.reminders)
  let closes = case soonest(digest) {
    Some(#(count, when)) ->
      " ("
      <> int.to_string(count)
      <> " "
      <> plural(count, "closes", "close")
      <> " "
      <> when
      <> ")"
    None -> ""
  }
  "Vindor: "
  <> case new, due {
    0, _ ->
      int.to_string(due)
      <> " tracked "
      <> plural(due, "notice is", "notices are")
      <> " due soon"
    _, 0 ->
      int.to_string(new)
      <> " new "
      <> plural(new, "notice", "notices")
      <> " worth a look"
      <> closes
    _, _ ->
      int.to_string(new)
      <> " new "
      <> plural(new, "notice", "notices")
      <> " worth a look"
      <> closes
      <> ", "
      <> int.to_string(due)
      <> " tracked due soon"
  }
}

/// The nearest deadline among the new notices, when it is within 6 days:
/// how many close that day, and what to call the day.
fn soonest(digest: Digest) -> Option(#(Int, String)) {
  let days =
    list.filter_map(digest.fresh, fn(m) {
      days_until(digest.today, m.contract.deadline)
    })
    |> list.filter(fn(d) { d >= 0 && d <= 6 })
    |> list.sort(int.compare)
  case days {
    [first, ..] ->
      Some(#(
        list.count(days, fn(d) { d == first }),
        day_name(digest.today, first),
      ))
    [] -> None
  }
}

/// "today", "tomorrow", or the weekday `days` from `today`.
pub fn day_name(today: String, days: Int) -> String {
  case days {
    0 -> "today"
    1 -> "tomorrow"
    _ ->
      case clock.midnight(today) {
        Ok(start) ->
          timestamp.add(start, duration.hours(24 * days))
          |> timestamp.to_calendar(calendar.utc_offset)
          |> fn(pair) { calendar.day_of_week(pair.0) }
          |> string.inspect
        Error(Nil) -> "in " <> int.to_string(days) <> " days"
      }
  }
}

/// "Dec 18 (in 14 days)".
pub fn due_text(today: String, deadline: String) -> String {
  let date = case clock.midnight(deadline) {
    Ok(at) -> {
      let #(date, _) = timestamp.to_calendar(at, calendar.utc_offset)
      string.slice(calendar.month_to_string(date.month), 0, 3)
      <> " "
      <> int.to_string(date.day)
    }
    Error(Nil) -> deadline
  }
  case days_until(today, deadline) {
    Ok(0) -> date <> " (today)"
    Ok(1) -> date <> " (tomorrow)"
    Ok(days) -> date <> " (in " <> int.to_string(days) <> " days)"
    Error(Nil) -> date
  }
}

fn route_label(m: Match) -> String {
  case matcher.route_of(m) {
    "prime" -> "Bid alone"
    "team" -> "Bid with a partner"
    _ -> "Pass"
  }
}

fn route_colour(m: Match) -> String {
  case matcher.route_of(m) {
    "prime" -> "#257de0"
    "team" -> "#f47230"
    _ -> "#00b894"
  }
}

/// True when Jev's two likeliest routes were close together.
pub fn close_call(m: Match) -> Bool {
  case m.route {
    jev.ChoiceAnswer(probabilities:, ..) ->
      case
        dict.values(probabilities)
        |> list.sort(fn(a, b) { float.compare(b, a) })
      {
        [first, second, ..] -> first -. second <. close_call_gap
        _ -> False
      }
    _ -> False
  }
}

fn fit_line(m: Match) -> String {
  list.drop(matcher.fit_levels, matcher.likeliest(m.fit))
  |> list.first
  |> result.unwrap("")
}

fn two(x: Float) -> String {
  let hundredths = float.round(x *. 100.0)
  int.to_string(hundredths / 100)
  <> "."
  <> string.pad_start(int.to_string(hundredths % 100), 2, "0")
}

fn percent(x: Float) -> String {
  int.to_string(float.round(x *. 100.0)) <> "%"
}

fn meta_line(c: Contract) -> String {
  [
    c.agency,
    c.office,
    "NAICS " <> c.naics,
    case c.set_aside {
      "" | "NONE" -> ""
      _ -> c.set_aside_label
    },
  ]
  |> list.filter(fn(part) { part != "" })
  |> string.join(" · ")
}

fn footer(digest: Digest) -> String {
  "Vindor read "
  <> int.to_string(digest.new_notices)
  <> " new "
  <> plural(digest.new_notices, "notice", "notices")
  <> " on SAM.gov since the last alert, judged the "
  <> int.to_string(digest.judged)
  <> " closest to your profile, and kept those that are not a pass and rank "
  <> two(digest.cutoff)
  <> " or higher."
}

pub fn esc(text: String) -> String {
  text
  |> string.replace("&", "&amp;")
  |> string.replace("<", "&lt;")
  |> string.replace(">", "&gt;")
  |> string.replace("\"", "&quot;")
}

const ink = "#1a1a1a"

const soft = "#5f6368"

const line = "#e3e3e3"

fn html(digest: Digest, public_url: String) -> String {
  let heading = fn(text) {
    "<tr><td style=\"padding:24px 0 4px;font-size:12px;letter-spacing:.08em;"
    <> "text-transform:uppercase;color:"
    <> soft
    <> "\">"
    <> esc(text)
    <> "</td></tr>"
  }
  let fresh = case digest.fresh {
    [] -> ""
    items ->
      heading(
        int.to_string(list.length(items))
        <> " new "
        <> plural(list.length(items), "notice", "notices")
        <> " worth a look",
      )
      <> string.concat(list.map(items, item_html(_, digest.today)))
  }
  let reminders = case digest.reminders {
    [] -> ""
    items ->
      heading("Tracked and due soon")
      <> string.concat(list.map(items, reminder_html(_, digest.today)))
  }
  "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\">"
  <> "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">"
  <> "<meta name=\"color-scheme\" content=\"light dark\">"
  <> "<title>"
  <> esc(subject(digest))
  <> "</title>"
  <> "<style>@media (prefers-color-scheme: dark){"
  <> "body,.page{background:#151515 !important}"
  <> ".ink,.ink a{color:#f1f1f1 !important}"
  <> ".soft{color:#a8a8a8 !important}"
  <> ".rule{border-color:#333 !important}}</style></head>"
  <> "<body class=\"page\" style=\"margin:0;padding:0;background:#ffffff\">"
  <> "<table role=\"presentation\" width=\"100%\" cellpadding=\"0\" "
  <> "cellspacing=\"0\"><tr><td align=\"center\" style=\"padding:24px 16px\">"
  <> "<table role=\"presentation\" width=\"100%\" cellpadding=\"0\" "
  <> "cellspacing=\"0\" style=\"max-width:600px;font-family:-apple-system,"
  <> "'Segoe UI',Helvetica,Arial,sans-serif;font-size:15px;line-height:1.5;"
  <> "color:"
  <> ink
  <> "\">"
  <> "<tr><td class=\"ink\" style=\"font-size:20px;font-weight:700;color:"
  <> ink
  <> "\">Vindor</td></tr>"
  <> fresh
  <> reminders
  <> "<tr><td class=\"soft rule\" style=\"padding:20px 0 0;border-top:1px solid "
  <> line
  <> ";font-size:13px;color:"
  <> soft
  <> "\">"
  <> case digest.fresh {
    [] -> ""
    _ -> esc(footer(digest)) <> "<br><br>"
  }
  <> "<a href=\""
  <> esc(public_url)
  <> "\" style=\"color:"
  <> soft
  <> "\">Open Vindor</a> to see the numbers behind each one, or to track a "
  <> "notice and get a reminder 7 days and 2 days before it closes."
  <> "<br><br>You get this because VINDOR_ALERT_TO on your copy of "
  <> "Vindor names this address. Remove it to stop."
  <> "</td></tr></table></td></tr></table></body></html>"
}

fn item_html(m: Match, today: String) -> String {
  let c = m.contract
  let row = fn(text) {
    "<div class=\"soft\" style=\"font-size:13px;color:"
    <> soft
    <> "\">"
    <> text
    <> "</div>"
  }
  "<tr><td class=\"rule\" style=\"padding:16px 0;border-top:1px solid "
  <> line
  <> "\">"
  <> "<div class=\"ink\" style=\"font-size:13px;font-weight:600;color:"
  <> ink
  <> "\"><span style=\"display:inline-block;width:10px;height:10px;"
  <> "border-radius:2px;margin-right:6px;background:"
  <> route_colour(m)
  <> "\"></span>"
  <> esc(route_label(m))
  <> " · rank "
  <> two(m.rank)
  <> case close_call(m) {
    True -> " · close call"
    False -> ""
  }
  <> "</div>"
  <> "<div class=\"ink\" style=\"margin:4px 0;font-size:17px;font-weight:600\">"
  <> "<a href=\""
  <> esc(c.link)
  <> "\" style=\"color:"
  <> ink
  <> "\">"
  <> esc(c.title)
  <> "</a></div>"
  <> row(esc(meta_line(c)))
  <> "<div class=\"ink\" style=\"margin-top:6px;color:"
  <> ink
  <> "\"><strong>Due "
  <> esc(due_text(today, c.deadline))
  <> "</strong></div>"
  <> "<div class=\"ink\" style=\"margin-top:6px;color:"
  <> ink
  <> "\">"
  <> esc(fit_line(m))
  <> "</div>"
  <> case m.partner {
    Some(#(partner, probability)) ->
      "<div class=\"ink\" style=\"margin-top:6px;color:"
      <> ink
      <> "\">Partner: <strong>"
      <> esc(partner.name)
      <> "</strong>"
      <> case m.source {
        matcher.FromJev(_) -> " (Jev " <> percent(probability) <> ")"
        matcher.FromRules(_) -> ""
      }
      <> "</div>"
    None -> ""
  }
  <> case m.source {
    matcher.FromJev(_) -> ""
    matcher.FromRules(_) ->
      "<div style=\"margin-top:6px\">"
      <> row("Decided by simple rules, because Jev was off")
      <> "</div>"
  }
  <> "</td></tr>"
}

fn reminder_html(r: Reminder, today: String) -> String {
  let c = r.contract
  "<tr><td class=\"rule\" style=\"padding:16px 0;border-top:1px solid "
  <> line
  <> "\">"
  <> "<div class=\"ink\" style=\"font-size:17px;font-weight:600\"><a href=\""
  <> esc(c.link)
  <> "\" style=\"color:"
  <> ink
  <> "\">"
  <> esc(c.title)
  <> "</a></div>"
  <> "<div class=\"soft\" style=\"font-size:13px;color:"
  <> soft
  <> "\">"
  <> esc(meta_line(c))
  <> "</div><div class=\"ink\" style=\"margin-top:6px;color:"
  <> ink
  <> "\"><strong>Due "
  <> esc(due_text(today, c.deadline))
  <> "</strong></div>"
  <> "<div class=\"soft\" style=\"margin-top:6px;font-size:13px;color:"
  <> soft
  <> "\">"
  <> esc(pursuit.label(r.stage) <> " · Next: " <> r.next)
  <> "</div></td></tr>"
}

fn text(digest: Digest, public_url: String) -> String {
  let fresh = case digest.fresh {
    [] -> []
    items -> [
      string.uppercase(
        int.to_string(list.length(items))
        <> " new "
        <> plural(list.length(items), "notice", "notices")
        <> " worth a look",
      ),
      ..list.map(items, fn(m) {
        let c = m.contract
        [
          c.title,
          route_label(m)
            <> " · rank "
            <> two(m.rank)
            <> case close_call(m) {
            True -> " · close call"
            False -> ""
          },
          meta_line(c),
          "Due " <> due_text(digest.today, c.deadline),
          fit_line(m),
          case m.partner {
            Some(#(partner, _)) -> "Partner: " <> partner.name
            None -> ""
          },
          c.link,
        ]
        |> list.filter(fn(part) { part != "" })
        |> string.join("\n")
      })
    ]
  }
  let reminders = case digest.reminders {
    [] -> []
    items -> [
      "TRACKED AND DUE SOON",
      ..list.map(items, fn(r) {
        [
          r.contract.title,
          "Due " <> due_text(digest.today, r.contract.deadline),
          pursuit.label(r.stage) <> " · Next: " <> r.next,
          r.contract.link,
        ]
        |> string.join("\n")
      })
    ]
  }
  list.flatten([
    fresh,
    reminders,
    case digest.fresh {
      [] -> []
      _ -> [footer(digest)]
    },
    [
      "Open Vindor: " <> public_url,
      "You get this because VINDOR_ALERT_TO on your copy of Vindor "
        <> "names this address. Remove it to stop.",
    ],
  ])
  |> string.join("\n\n")
}

/// The page `/alert/preview` shows: the email as it would go out now, under
/// a bar that says nothing was sent.
pub fn preview(
  conn: Connection,
  model: Model,
  key: Option(String),
  db_path: String,
  config: Config,
  today: String,
) -> String {
  let bar = fn(message) {
    "<div style=\"font-family:system-ui,sans-serif;font-size:13px;"
    <> "padding:10px 16px;background:#fbb315;color:#1a1a1a\">"
    <> message
    <> "</div>"
  }
  let page = fn(message) {
    "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\">"
    <> "<title>Alert preview</title></head><body style=\"margin:0\">"
    <> bar(message)
    <> "</body></html>"
  }
  case db.profile(conn) {
    Error(Nil) -> page("No preview: " <> esc(no_profile) <> ".")
    Ok(profile) -> {
      let digest = build(conn, profile, model, key, db_path, today)
      case digest.fresh, digest.reminders {
        [], [] ->
          page(
            "Preview. No email would be sent: "
            <> esc(describe(NothingNew(digest.new_notices, digest.judged)))
            <> ".",
          )
        _, _ -> {
          let email = render(digest, config.public_url)
          string.replace(
            email.html,
            "<body class=\"page\" style=\"margin:0;padding:0;background:#ffffff\">",
            "<body class=\"page\" style=\"margin:0;padding:0;background:#ffffff\">"
              <> bar(
              "Preview, nothing was sent. Mail is "
              <> esc(mailer.mode(config))
              <> ". Subject: <strong>"
              <> esc(email.subject)
              <> "</strong>",
            ),
          )
        }
      }
    }
  }
}

// --- for the Monitor ---------------------------------------------------------

pub fn status_json(conn: Connection, config: Config, today: String) -> Json {
  let last =
    sqlight.query(
      "select at, status, subject, items, reminders, detail, recipient
       from alerts order by id desc limit 5",
      on: conn,
      with: [],
      expecting: {
        use at <- decode.field(0, decode.string)
        use status <- decode.field(1, decode.string)
        use subject <- decode.field(2, decode.string)
        use items <- decode.field(3, decode.int)
        use reminders <- decode.field(4, decode.int)
        use detail <- decode.field(5, decode.string)
        use recipient <- decode.field(6, decode.string)
        decode.success(
          json.object([
            #("at", json.string(at)),
            #("status", json.string(status)),
            #("subject", json.string(subject)),
            #("items", json.int(items)),
            #("reminders", json.int(reminders)),
            #("detail", json.string(detail)),
            #("recipient", json.string(recipient)),
          ]),
        )
      },
    )
    |> result.unwrap([])
  json.object([
    #("mail", json.string(mailer.mode(config))),
    #("live", json.bool(mailer.live(config))),
    #("to", json.string(option.unwrap(config.to, ""))),
    #("from", json.string(config.from)),
    #("waiting", json.int(list.length(candidate_ids(conn, today)))),
    #("tracked", json.int(list.length(pursuit.ids(conn)))),
    #("emailed", json.int(db.count(conn, "alert_items"))),
    #("open", json.int(db.open_contracts(conn, today))),
    #("min_rank", json.float(min_rank(conn))),
    #("max_items", json.int(max_items(conn))),
    #("pool", json.int(pool(conn))),
    #("ingest", case db.setting(conn, "ingest_last_run", "") {
      "" -> json.null()
      at ->
        json.object([
          #("at", json.string(at)),
          #("ok", json.bool(db.setting(conn, "ingest_last_ok", "1") == "1")),
          #("summary", json.string(db.setting(conn, "ingest_last_summary", ""))),
        ])
    }),
    #("last", json.preprocessed_array(last)),
  ])
}
