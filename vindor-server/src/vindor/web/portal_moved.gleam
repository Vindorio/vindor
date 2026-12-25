//// Addresses of the old Rails portal, which served vindor.io until the
//// cutover (`docs/prd/cutover.md`). Links to them sit in emails people
//// already have and in search engines, so each one answers with where the
//// nearest thing lives now instead of a blank page.
////
//// - Pages of the old app (dashboard, account, sign-in, billing, teams) go
////   to Matches: accounts now live on rookery and start from the top bar.
////   Its sign-up, pricing and about pages go to the overview at `/`. A contract page goes to the search, because the portal's contract
////   numbers mean nothing here.
//// - Old query strings are dropped: some held reset or invite tokens.
//// - What other services used to call (Stripe, Resend and Tango webhooks,
////   checkout) answers 410 Gone, so they stop retrying.
//// - `/unsubscribe/<token>` is not here: it still works (`vindor/web/unsubscribe`).
//// - `/welcome` and `/welcome/<step>` are not here: they are the app's
////   welcome card, where a first sign-in lands, and the setup after it.
//// - `/terms` and `/privacy` are not here either: they need pages of their
////   own, which the owner writes.

import gleam/http.{type Method, Get, Head}
import gleam/option.{type Option, None, Some}

pub type Answer {
  /// 301 to this path.
  MovedTo(String)
  /// 410: nothing answers this any more.
  Gone
}

pub fn answer(method: Method, segments: List(String)) -> Option(Answer) {
  case method, segments {
    _, ["webhooks", _]
    | _, ["checkout", "sessions"]
    | _, ["billing_portal", "sessions"]
    | _, ["landing", "match"]
    -> Some(Gone)
    Get, _ | Head, _ -> option.map(page(segments), MovedTo)
    _, _ -> None
  }
}

fn page(segments: List(String)) -> Option(String) {
  case segments {
    ["contracts", _] | ["contracts", _, "pursuit"] -> Some("/find")
    // What the old portal sold itself with: the overview at `/`.
    ["signup"] | ["pricing"] | ["about"] -> Some("/")
    ["dashboard"]
    | ["dashboard", "export"]
    | ["account"]
    | ["account", "notifications"]
    | ["login"]
    | ["forgot-password"]
    | ["reset-password"]
    | ["after-login"]
    | ["invite", _]
    | ["updates"]
    | ["vehicles"]
    | ["insights"]
    | ["teaming"]
    | ["matching"]
    | ["past_pursuits"]
    | ["past_pursuits", _]
    | ["organization", ..]
    | ["billing", ..]
    | ["up"] -> Some("/matches")
    _ -> None
  }
}
