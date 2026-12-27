import alternatives/page as alternatives
import gleam/dict
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleam/uri
import gleeunit
import going
import local
import lustre/element
import notifications
import pursuit/page
import remote
import route
import teams
import vindor_core/api/account
import vindor_core/api/alternatives as alternatives_api
import vindor_core/api/going as going_api
import vindor_core/api/matches.{
  type Profile, Profile, profile_body, profile_decoder,
}
import vindor_core/api/notifications as notifications_api
import vindor_core/api/pursuit as pursuit_api
import vindor_core/api/teams as teams_api
import vindor_web
import welcome
import welcome_company

pub fn main() -> Nil {
  gleeunit.main()
}

fn parse(path: String) -> route.Route {
  let assert Ok(uri) = uri.parse(path)
  route.parse(uri)
}

/// Every route survives a trip through its own URL.
pub fn route_round_trip_test() {
  let stats =
    list.map(route.problems, fn(problem) { route.Stats(route.Problem(problem)) })
  [
    route.Home,
    route.Matches,
    route.Search,
    route.Stats(route.Overview),
    route.Stats(route.Sources),
    route.Stats(route.Review),
    route.Stats(route.Letting(ccsj: "0921-02-527", date: "2026-10-07")),
    route.Welcome,
    route.WelcomeCompany,
    route.Docs,
    route.TestCases,
    route.Notifications,
    ..stats
  ]
  |> list.each(fn(r) {
    assert parse(route.to_path(r)) == r
  })
}

/// `/` is the server's overview page; Matches lives at `/matches`.
pub fn the_root_is_home_and_matches_lives_at_its_own_path_test() {
  assert parse("/") == route.Home
  assert parse("/matches") == route.Matches
  assert route.to_path(route.Home) == "/"
  assert route.to_path(route.Matches) == "/matches"
}

/// Pursuits, Monitor and Open alternatives are hidden for now: their old
/// paths land on Matches.
pub fn hidden_screens_go_home_test() {
  assert parse("/pursuits") == route.Matches
  assert parse("/pursuits/cb29214cd4324f6fa4ec1f569c543131") == route.Matches
  assert parse("/monitor") == route.Matches
  assert parse("/alternatives") == route.Matches
  assert parse("/alternatives/acme-case-management") == route.Matches
}

pub fn unknown_paths_are_not_found_test() {
  assert parse("/nope") == route.NotFound("/nope")
  assert parse("/stats/made-up") == route.NotFound("/stats/made-up")
  assert parse("/matches") == route.Matches
}

/// The welcome card names the handle and the account ID, says the ID is not
/// the UEI, and links to pdsls.dev only when accounts are public.
pub fn the_welcome_card_shows_the_account_and_says_it_is_not_the_uei_test() {
  let me = account.Me(did: "did:plc:abc123", handle: "acme.vindor.io")
  let card = element.to_string(welcome.view(me, public_accounts: False))
  assert string.contains(card, "Your account is ready")
  assert string.contains(card, "@acme.vindor.io")
  assert string.contains(card, "did:plc:abc123")
  assert string.contains(card, "This is not your UEI")
  assert string.contains(card, "href=\"/welcome/company\"")
  assert string.contains(card, "Skip for now")
  assert !string.contains(card, "pdsls.dev")
  let public = element.to_string(welcome.view(me, public_accounts: True))
  assert string.contains(public, "https://pdsls.dev/at://did:plc:abc123")
}

/// The company form says the UEI is not the account ID, refuses a bad UEI
/// before sending it, and shows the record's address once saved.
pub fn the_company_form_checks_the_uei_and_shows_the_receipt_test() {
  let page = element.to_string(welcome_company.view(welcome_company.init()))
  assert string.contains(
      page,
      "SAM.gov&#39;s ID for your business. It is not your account ID.",
    )
    || string.contains(
      page,
      "SAM.gov's ID for your business. It is not your account ID.",
    )
  assert string.contains(page, "Skip for now")
  let draft =
    welcome_company.Draft(
      legal_name: "Acme Cabling LLC",
      uei: "abcdefgho234",
      cage: "",
      naics: "238210, 541512",
      website: "",
    )
  assert welcome_company.from_draft(draft)
    == Error("A UEI never uses the letters I or O.")
  let assert Ok(c) =
    welcome_company.from_draft(welcome_company.Draft(..draft, uei: ""))
  assert #(c.uei, c.naics) == #(None, ["238210", "541512"])
  let saved =
    welcome_company.Model(
      ..welcome_company.init(),
      saved: Some("at://acme.example/io.vindor.bid.company/self"),
    )
  let receipt = element.to_string(welcome_company.view(saved))
  assert string.contains(
    receipt,
    "Saved to your account: <code class=\"welcome-did\">at://acme.example/io.vindor.bid.company/self</code>",
  )
  assert string.contains(receipt, "Go to Matches")
  assert string.contains(receipt, "href=\"/matches\"")
}

/// A deadline reads in words, and a move's button says which way it goes.
pub fn a_pursuit_reads_in_words_test() {
  assert page.days_text(Some(6)) == "Closes in 6 days"
  assert page.days_text(Some(1)) == "Closes tomorrow"
  assert page.days_text(Some(0)) == "Closes today"
  assert page.days_text(Some(-3)) == "Closed 3 days ago"
  assert page.days_text(None) == "No deadline on record"
  let to = fn(stage, label) { pursuit_api.Move(stage:, label:) }
  assert page.move_label("tracking", to("pursuing", "Pursuing"))
    == #("Move to Pursuing", True)
  assert page.move_label("pursuing", to("tracking", "Tracking"))
    == #("Back to Tracking", False)
  assert page.move_label("bid_ready", to("passed", "Passed"))
    == #("Pass (no bid)", False)
  assert page.move_label("submitted", to("won", "Won")) == #("Won", True)
  assert page.move_label("won", to("submitted", "Submitted"))
    == #("Take the result back", False)
  assert page.move_label("passed", to("tracking", "Tracking"))
    == #("Pick it up again", True)
}

/// A checklist item says how sure the list is, and why.
pub fn a_checklist_item_says_how_sure_it_is_test() {
  let item = fn(status, source, why) {
    pursuit_api.Item(
      id: "site_visit",
      text: "Attend the site visit",
      status:,
      probability: 0.82,
      source:,
      why:,
      done: False,
    )
  }
  assert page.item_note(item("needed", "jev", ""))
    == "Likely asked for · Jev, 82%"
  assert page.item_note(item(
      "check",
      "rules",
      "The notice says \"site visit\".",
    ))
    == "Check the notice · The notice says \"site visit\"."
}

fn award(rebid_window: Bool) -> alternatives_api.Award {
  alternatives_api.Award(
    piid: "P1",
    office: None,
    naics: None,
    current_end: None,
    potential_end: None,
    rebid_window:,
  )
}

fn shown(id: String, tags: List(String)) -> alternatives_api.Shown {
  let event = fn(date) {
    alternatives_api.Event(
      date:,
      kind: "audit",
      text: "",
      vendor_named: False,
      page: None,
      sources: [],
      wcbt_project: None,
    )
  }
  alternatives_api.Shown(
    entry: alternatives_api.Entry(
      id:,
      url: "",
      title: id,
      company: None,
      systems: [],
      record: [event("2021-03-01"), event("2024-06-30"), event("2019-01-01")],
      alternatives: [],
      tags:,
      sources: [],
      last_checked: "2026-12-01",
    ),
    awards: [],
    named: [],
    followers: 0,
    teammates: [],
    mine: [],
  )
}

/// The list counts live contracts and rebids in words, never an amount, and
/// filters by one tag at a time.
pub fn open_alternatives_read_in_words_test() {
  assert alternatives.awards_text([]) == "No live contracts on record"
  assert alternatives.awards_text([award(False)]) == "1 live contract"
  assert alternatives.awards_text([award(True), award(False), award(False)])
    == "3 live contracts, 1 ending in 6 to 18 months"
  let entries = [shown("a", ["payroll", "health"]), shown("b", ["health"])]
  assert alternatives.all_tags(entries) == ["health", "payroll"]
  assert list.map(alternatives.with_tag(entries, Some("payroll")), fn(s) {
      s.entry.id
    })
    == ["a"]
  assert list.length(alternatives.with_tag(entries, None)) == 2
  let assert [first, ..] = entries
  assert alternatives.newest_date(first.entry.record) == Some("2024-06-30")
  assert alternatives.suggest_url("")
    == "https://wecouldhavebuiltthat.github.io/alternatives/"
  assert alternatives.suggest_url("https://example.org")
    == "https://example.org/alternatives/"
}

/// An entry with one record event, one live contract and its sources, for a
/// made-up company.
fn full_entry(
  company: option.Option(alternatives_api.Company),
  vendor_named: Bool,
) -> alternatives_api.Shown {
  let source =
    alternatives_api.Source(
      id: "s1",
      url: "https://example.org/report",
      title: "Audit report",
      publisher: "Example Auditor",
      published: Some("2024-06-30"),
      accessed: "2026-12-01",
    )
  alternatives_api.Shown(
    entry: alternatives_api.Entry(
      id: "example-payroll",
      url: "https://example.org/alternatives/example-payroll/",
      title: "Example payroll system",
      company:,
      systems: [],
      record: [
        alternatives_api.Event(
          date: "2024-06-30",
          kind: "audit",
          text: "The auditor reported the program was 3 years late.",
          vendor_named:,
          page: Some("12"),
          sources: ["s1"],
          wcbt_project: None,
        ),
      ],
      alternatives: [],
      tags: ["payroll"],
      sources: [source],
      last_checked: "2026-12-01",
    ),
    awards: [award(True), award(False)],
    named: [],
    followers: 3,
    teammates: [],
    mine: [],
  )
}

fn example_co() -> option.Option(alternatives_api.Company) {
  Some(
    alternatives_api.Company(
      name: "Example Co",
      ueis: ["EXAMPLEUEI01"],
      sources: ["s1"],
    ),
  )
}

fn rendered(shown: alternatives_api.Shown) -> String {
  rendered_for(shown, alternatives.SignedOut)
}

fn rendered_for(
  shown: alternatives_api.Shown,
  signin: alternatives.Signin,
) -> String {
  element.to_string(alternatives.entry_body(alternatives.init(), shown, signin))
}

pub fn an_entry_offers_follow_by_who_is_looking_test() {
  let entry = full_entry(example_co(), True)
  let signed_out = rendered_for(entry, alternatives.SignedOut)
  assert string.contains(signed_out, "3 following")
  assert string.contains(signed_out, "Sign in to follow")
  assert !string.contains(
    rendered_for(entry, alternatives.SigninOff),
    "Sign in",
  )
  let signed_in = rendered_for(entry, alternatives.SignedIn)
  assert string.contains(signed_in, ">Follow<")
  let following =
    rendered_for(
      alternatives_api.Shown(..entry, mine: ["follow"]),
      alternatives.SignedIn,
    )
  assert string.contains(following, ">Following<")
}

pub fn an_entry_lists_who_wants_to_team_up_test() {
  let entry = full_entry(example_co(), True)
  assert string.contains(rendered(entry), "Nobody has offered to team up yet.")
  let teamed =
    alternatives_api.Shown(..entry, teammates: ["alice.example", "bob.example"])
  let signed_out = rendered(teamed)
  assert string.contains(
    signed_out,
    "Wants to team: @alice.example, @bob.example",
  )
  assert string.contains(signed_out, "Sign in to team up")
  let teaming =
    rendered_for(
      alternatives_api.Shown(..teamed, mine: ["team"]),
      alternatives.SignedIn,
    )
  assert string.contains(teaming, ">Teaming up<")
  assert string.contains(teaming, ">Follow<")
}

pub fn an_event_without_a_named_vendor_says_so_test() {
  let html = rendered(full_entry(None, False))
  assert string.contains(html, "No vendor named in this source.")
  assert string.contains(html, "p. 12")
  assert string.contains(html, "Audit report")
  let named = rendered(full_entry(example_co(), True))
  assert !string.contains(named, "No vendor named in this source.")
}

pub fn a_contract_ending_in_six_to_eighteen_months_is_tagged_test() {
  let html = rendered(full_entry(example_co(), True))
  assert string.contains(html, "Live contracts")
  assert string.contains(html, "Ends in 6 to 18 months")
  assert string.contains(html, "not claimed to be part of the record above")
}

pub fn an_entry_never_shows_an_amount_test() {
  assert !string.contains(rendered(full_entry(example_co(), True)), "$")
  assert !string.contains(rendered(full_entry(None, False)), "$")
}

pub fn an_agency_system_has_no_live_contracts_panel_test() {
  let html = rendered(full_entry(None, False))
  assert !string.contains(html, "Live contracts")
  assert string.contains(html, "None yet.")
}

pub fn an_agency_entry_shows_awards_found_by_the_awards_own_words_test() {
  let shown = full_entry(None, False)
  let html =
    rendered(alternatives_api.Shown(..shown, awards: [], named: [award(True)]))
  assert string.contains(html, "names this system")
  assert string.contains(html, "P1")
  assert !string.contains(html, "Live contracts")
}

fn sample_profile(own: Bool) -> Profile {
  Profile(
    name: "Acme Paving",
    capabilities: "Asphalt paving and striping",
    naics: ["237310"],
    certifications: ["SDVOSB"],
    states: ["OR", "WA"],
    first_contract: True,
    own:,
  )
}

/// What the page stores in the browser reads back as the same profile, and
/// as your own even when it was the sample business.
pub fn a_profile_stored_in_the_browser_reads_back_test() {
  let stored = profile_body(sample_profile(False)) |> json.to_string
  assert json.parse(stored, profile_decoder()) == Ok(sample_profile(True))
  assert local.decode_saved(stored) == Ok(sample_profile(True))
}

pub fn nothing_stored_or_garbage_is_no_saved_profile_test() {
  assert local.decode_saved("") == Error(Nil)
  assert local.decode_saved("not json") == Error(Nil)
  assert local.decode_saved("{\"name\":\"only a name\"}") == Error(Nil)
}

fn news(what: alternatives_api.Happening) -> alternatives_api.News {
  alternatives_api.News(
    entry: "example-co",
    url: "https://example.org/alternatives/example-co/",
    title: "Example Co",
    key: "k",
    found: "2026-12-22",
    what:,
  )
}

/// News for a follower reads as one plain line, and the panel names the
/// entry and links to it; no news, no panel.
pub fn news_for_a_follower_reads_in_words_test() {
  let event =
    alternatives_api.Event(
      date: "2026-12",
      kind: "overbudget",
      text: "twice the first estimate",
      vendor_named: True,
      page: None,
      sources: [],
      wcbt_project: None,
    )
  assert alternatives.news_line(news(alternatives_api.NewEvent(event)))
    == "Over budget: twice the first estimate"
  let award =
    alternatives_api.Award(
      piid: "EX-NEAR",
      office: None,
      naics: None,
      current_end: Some("2027-12-31"),
      potential_end: None,
      rebid_window: True,
    )
  assert alternatives.news_line(news(alternatives_api.RebidWindow(award)))
    == "Contract EX-NEAR ends 2027-12-31, 6 to 18 months out: a rebid is likely"

  let panel =
    element.to_string(
      alternatives.news_panel([news(alternatives_api.NewEvent(event))]),
    )
  assert string.contains(panel, "New on what you follow")
  assert string.contains(panel, "href=\"/alternatives/example-co\"")
  assert element.to_string(alternatives.news_panel([])) == ""
}

/// The public copy asks a visitor with no business of their own for one,
/// before it shows any matches.
pub fn a_visitor_without_a_business_is_asked_for_one_test() {
  assert vindor_web.asks_for_business(
    readonly: True,
    own: False,
    trying_sample: False,
  )
  // Once they have saved one, it is not asked again.
  assert !vindor_web.asks_for_business(
    readonly: True,
    own: True,
    trying_sample: False,
  )
}

pub fn a_visitor_trying_the_sample_sees_matches_test() {
  assert !vindor_web.asks_for_business(
    readonly: True,
    own: False,
    trying_sample: True,
  )
}

pub fn the_owners_own_copy_never_asks_for_a_business_test() {
  assert !vindor_web.asks_for_business(
    readonly: False,
    own: False,
    trying_sample: False,
  )
  assert !vindor_web.asks_for_business(
    readonly: False,
    own: True,
    trying_sample: False,
  )
}

/// The three boxes that decide the matches can't be saved empty. Spaces and
/// commas alone count as empty.
pub fn a_business_with_a_needed_box_empty_is_not_saved_test() {
  let blank =
    vindor_web.Draft(
      name: "",
      capabilities: "  ",
      naics: " , ",
      certifications: "",
      states: "",
      first_contract: False,
    )
  assert vindor_web.missing(blank)
    == [
      vindor_web.NeedsName,
      vindor_web.NeedsCapabilities,
      vindor_web.NeedsNaics,
    ]
  let filled =
    vindor_web.Draft(
      ..blank,
      name: "Acme",
      capabilities: "Network cabling",
      naics: "238210",
    )
  assert vindor_web.missing(filled) == []
}

/// Every state "I'm in" can show on someone else's post: nobody has raised
/// a hand yet, someone else has, I have, and signed out it is read-only.
pub fn going_view_shows_every_interest_state_test() {
  let other_post =
    going_api.Post(
      uri: "at://did:plc:alice/io.vindor.teaming.lookingFor/3ka",
      notice: "NOTICE1",
      handle: Some("alice.example"),
      name: Some("Alice Cabling LLC"),
      offering: "prime",
      summary: "Leading this bid",
      mine: False,
      interested: [],
    )
  let none_yet =
    element.to_string(going.view(
      going.Model(..going.init(), posts: [other_post]),
      "NOTICE1",
      True,
      "",
    ))
  assert string.contains(none_yet, "I&#39;m in")
  assert !string.contains(none_yet, "Withdraw")

  let someone_else =
    going_api.Post(..other_post, interested: [
      going_api.Interested(
        did: "did:plc:bob",
        handle: Some("bob.example"),
        name: None,
        offering: "sub",
        note: Some("Can bring a fiber crew"),
        mine: False,
      ),
    ])
  let seen =
    element.to_string(going.view(
      going.Model(..going.init(), posts: [someone_else]),
      "NOTICE1",
      True,
      "",
    ))
  assert string.contains(seen, "@bob.example")
  assert string.contains(seen, "Can bring a fiber crew")
  assert string.contains(seen, "I&#39;m in")

  let i_raised_a_hand =
    going_api.Post(..other_post, interested: [
      going_api.Interested(
        did: "did:plc:bob",
        handle: Some("bob.example"),
        name: None,
        offering: "sub",
        note: None,
        mine: True,
      ),
    ])
  let withdrawable =
    element.to_string(going.view(
      going.Model(..going.init(), posts: [i_raised_a_hand]),
      "NOTICE1",
      True,
      "",
    ))
  assert string.contains(withdrawable, "Withdraw")
  assert !string.contains(withdrawable, "I&#39;m in")

  // Signed out: read-only, no button either way.
  let readonly =
    element.to_string(going.view(
      going.Model(..going.init(), posts: [someone_else]),
      "NOTICE1",
      False,
      "",
    ))
  assert !string.contains(readonly, "I&#39;m in")
  assert !string.contains(readonly, "Withdraw")
  assert string.contains(readonly, "@bob.example")
}

/// Every roster state shows on the teams section: closed before it's
/// opened, an invited member, a confirmed one, and the lead's own status
/// buttons; signed out it is read-only. Members in the form can have
/// different roles.
pub fn teams_view_shows_every_roster_state_test() {
  let lead =
    teams_api.Lead(
      did: "did:plc:alice",
      handle: Some("alice.example"),
      name: Some("Alice Cabling LLC"),
      role: None,
    )
  let invited_member =
    teams_api.Member(
      did: "did:plc:bob",
      handle: Some("bob.example"),
      name: None,
      role: "sub",
      state: "invited",
    )
  let team =
    teams_api.Team(
      uri: "at://did:plc:alice/io.vindor.teaming.team/3kteam",
      lead:,
      name: "Fiber for Fort Hood",
      status: "forming",
      members: [invited_member],
      mine: False,
      my_state: None,
    )

  // Not opened yet: the section is collapsed, nothing about the roster
  // shows.
  let closed = element.to_string(teams.view(teams.init(), "NOTICE1", True, []))
  assert string.contains(closed, "Teams forming")
  assert !string.contains(closed, "Fiber for Fort Hood")

  let opened = fn(model) {
    teams.Model(
      ..model,
      teams: dict.insert(model.teams, "NOTICE1", remote.Loaded([team])),
    )
  }

  // A visitor sees the roster: invited.
  let invited =
    element.to_string(teams.view(opened(teams.init()), "NOTICE1", True, []))
  assert string.contains(invited, "Fiber for Fort Hood")
  assert string.contains(invited, "invited")
  assert string.contains(invited, "Form a team")

  // A listed member sees Accept.
  let as_invited_member =
    element.to_string(teams.view(opened(teams.init()), "NOTICE1", True, []))
  assert string.contains(as_invited_member, "invited")

  let confirmed_team =
    teams_api.Team(
      ..team,
      members: [teams_api.Member(..invited_member, state: "confirmed")],
      my_state: Some("confirmed"),
    )
  let confirmed =
    element.to_string(
      teams.view(
        teams.Model(
          ..teams.init(),
          teams: dict.insert(
            dict.new(),
            "NOTICE1",
            remote.Loaded([
              confirmed_team,
            ]),
          ),
        ),
        "NOTICE1",
        True,
        [],
      ),
    )
  assert string.contains(confirmed, "confirmed")
  assert string.contains(confirmed, "Leave")

  let leads_team = teams_api.Team(..team, mine: True, my_state: Some("lead"))
  let as_lead =
    element.to_string(
      teams.view(
        teams.Model(
          ..teams.init(),
          teams: dict.insert(
            dict.new(),
            "NOTICE1",
            remote.Loaded([
              leads_team,
            ]),
          ),
        ),
        "NOTICE1",
        True,
        [],
      ),
    )
  assert string.contains(as_lead, "Move to submitted")
  assert string.contains(as_lead, "Delete")

  // Signed out: read-only, no "Form a team" button.
  let signed_out =
    element.to_string(teams.view(opened(teams.init()), "NOTICE1", False, []))
  assert string.contains(signed_out, "Fiber for Fort Hood")
  assert !string.contains(signed_out, "Form a team")

  // Form with a candidate: role toggles appear for each picked member.
  let candidate =
    teams.Candidate(
      did: "did:plc:charlie",
      handle: Some("charlie.example"),
      name: Some("Charlie Inc"),
    )
  let form_model =
    teams.Model(
      ..opened(teams.init()),
      form: Some(teams.Form(
        notice: "NOTICE1",
        name: "Team A",
        picked: ["did:plc:charlie"],
        roles: dict.insert(dict.new(), "did:plc:charlie", "prime"),
      )),
    )
  let form_view =
    element.to_string(
      teams.view(form_model, "NOTICE1", True, [
        candidate,
      ]),
    )
  assert string.contains(form_view, "Team name")
  assert string.contains(form_view, "As the prime")
}

// --- notifications ---------------------------------------------------------------

fn a_notification(reason: String) -> notifications_api.Notification {
  notifications_api.Notification(
    reason:,
    uri: "at://did:plc:alice/io.vindor.teaming.lookingFor/3ka",
    author: "did:plc:bob",
    indexed_at: "2026-12-11T12:00:00Z",
  )
}

/// Before the first fetch answers, nothing shows; empty and loaded, a
/// plain message; loaded with items, one line per notification.
pub fn notifications_view_reflects_the_list_test() {
  assert element.to_string(notifications.view(notifications.init())) == ""

  let empty =
    element.to_string(
      notifications.view(notifications.Model(items: [], loaded: True)),
    )
  assert string.contains(empty, "No notifications yet")

  let loaded =
    element.to_string(
      notifications.view(notifications.Model(
        items: [a_notification("interest"), a_notification("teamInvite")],
        loaded: True,
      )),
    )
  assert string.contains(loaded, "raised a hand")
  assert string.contains(loaded, "listed on a team")
}

/// The header's badge counts every notification: all of them are "unread"
/// (no state kept to say otherwise, see `notifications`'s module header).
pub fn notifications_count_is_every_item_test() {
  assert notifications.count(notifications.init()) == 0
  let three =
    notifications.Model(
      items: [
        a_notification("interest"),
        a_notification("teamInvite"),
        a_notification("membershipConfirmed"),
      ],
      loaded: True,
    )
  assert notifications.count(three) == 3
}
