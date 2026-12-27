//// Vindor in the browser: five screens, each with its own URL.
////
//// - Matches: your profile, then the contracts Jev thinks you should go
////   after, each with prime / team / pass and the partner to bring.
//// - Search: a plain box over the local vector search, for contracts or
////   partners.
//// - Pursuits: the notices you track, each followed from here to its award
////   result (see `pursuit/page`).
//// - Monitor: health checks, what Jev and the vector database are doing,
////   and a live feed of events. It polls while it is open.
//// - Stats: six procurement statistics problems (see `stats/page`).
//// - Welcome: where a first sign-in lands, your new account (see `welcome`),
////   then your company (see `welcome_company`).
//// - Docs: server-rendered Markdown pages (`vindor/docs` on the server);
////   this app only hands off to `/docs`.
//// - Test cases: how often Jev matched the answer expected, and why
////   (see `help`).

import alternatives/page as alternatives
import describe as writer
import gleam/bool
import gleam/dynamic/decode
import gleam/float
import gleam/http
import gleam/http/request
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri as gleam_uri
import going
import help
import local
import lustre
import lustre/attribute.{class}
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/keyed
import lustre/event
import modem
import notifications
import pursuit/page as pursuit
import remote.{type Remote, Failed, Loaded, Loading, NotAsked, describe}
import route.{type Route}
import rsvp
import site
import stats/open_source
import stats/page as stats
import teams
import ui/kit.{
  bytes, chip, compact, meter, ms_text, ordinal, panel, pct, thousands, tile,
  two,
}
import ui/shell
import ui_system
import ui_system/alert
import ui_system/badge
import ui_system/button
import ui_system/card
import ui_system/checkbox
import ui_system/collapse
import ui_system/eyebrow
import ui_system/field
import ui_system/icon
import ui_system/input
import ui_system/layout/cluster
import ui_system/layout/stack
import ui_system/meter as ui_meter
import ui_system/role
import ui_system/table
import ui_system/textarea
import ui_system/theme
import ui_system/toggle_group
import vindor_core/api/account.{type Account, type Me, me_decoder}
import vindor_core/api/matches.{
  type Hit, type Match, type Matches, type Profile, type Question, type Results,
  type Status, Matches, Profile, Status, matches_decoder, profile_body,
  profile_decoder, results_decoder, status_decoder,
}
import vindor_core/api/monitor.{
  type Alerts, type Check, type Event, type Health, type JevStats, type Monitor,
  type Run, type VectorStats, Ingest, LastError, monitor_decoder,
}
import welcome
import welcome_company

pub fn main() -> Nil {
  // ui_system's interactive widgets are custom elements: register them once,
  // before the first render.
  let assert Ok(Nil) = ui_system.register_all()
  let app = lustre.application(init, update, view)
  let assert Ok(_) = lustre.start(app, "#app", Nil)
  Nil
}

// --- model ------------------------------------------------------------------

/// Who is signed in with an atproto account (`/api/me`).
/// The profile form as typed. The list fields stay raw text until save, so
/// a comma or space you type isn't reformatted away under the cursor.
pub type Draft {
  Draft(
    name: String,
    capabilities: String,
    naics: String,
    certifications: String,
    states: String,
    first_contract: Bool,
  )
}

fn to_draft(p: Profile) -> Draft {
  Draft(
    name: p.name,
    capabilities: p.capabilities,
    naics: string.join(p.naics, ", "),
    certifications: string.join(p.certifications, ", "),
    states: string.join(p.states, ", "),
    first_contract: p.first_contract,
  )
}

fn from_draft(d: Draft) -> Profile {
  Profile(
    name: string.trim(d.name),
    capabilities: string.trim(d.capabilities),
    naics: split(d.naics),
    certifications: split(d.certifications),
    states: split(d.states),
    first_contract: d.first_contract,
    own: True,
  )
}

/// The boxes that must not be empty: with one of these missing, every match
/// would be a guess.
pub type Needed {
  NeedsName
  NeedsCapabilities
  NeedsNaics
}

/// Which needed boxes are still empty, in the order the form shows them.
pub fn missing(d: Draft) -> List(Needed) {
  let p = from_draft(d)
  [
    #(NeedsName, p.name == ""),
    #(NeedsCapabilities, p.capabilities == ""),
    #(NeedsNaics, p.naics == []),
  ]
  |> list.filter_map(fn(pair) {
    case pair.1 {
      True -> Ok(pair.0)
      False -> Error(Nil)
    }
  })
}

pub type Model {
  Model(
    /// The screen the URL names.
    route: Route,
    status: Option(Status),
    profile: Remote(Profile),
    editing: Bool,
    draft: Draft,
    /// On the public copy: the visitor chose to look at the sample business
    /// instead of telling Vindor about their own.
    trying_sample: Bool,
    matches: Remote(Matches),
    query: String,
    kind: String,
    results: Remote(Results),
    monitor: Remote(Monitor),
    /// The feed, newest first.
    events: List(Event),
    /// The highest event id seen; the next poll asks for newer ones.
    last_id: Int,
    /// Whether the polling timer is running.
    polling: Bool,
    /// What the last button press did.
    notice: String,
    /// Which sample search comes next.
    sample: Int,
    /// Whether the cards show the numbers behind each decision.
    numbers: Bool,
    /// Ids of the tracked notices: each has a pursuit.
    tracked: List(String),
    /// Ids being tracked right now: the click is on its way to the server.
    pending: List(String),
    /// The Pursuits screens keep their own state.
    pursuit: pursuit.Model,
    /// The Stats screens keep their own state.
    stats: stats.Model,
    /// The Open alternatives screens keep their own state.
    alternatives: alternatives.Model,
    /// The signed-in atproto account, if any.
    me: Option(Me),
    /// Whether /api/me has answered, so a signed-in member's page doesn't
    /// flash the sign-in box first.
    me_checked: Bool,
    /// Whether this copy has sign-in, and whether you may save a profile.
    signin: Bool,
    can_edit: Bool,
    /// Whether accounts can be looked up from outside (`VINDOR_PUBLIC_ACCOUNTS`).
    public_accounts: Bool,
    /// What the last sign-in or publish did.
    account_note: String,
    /// "I'm going for this": members' posts on notices.
    going: going.Model,
    /// Teams forming on notices, and joining them.
    teams: teams.Model,
    /// The company form after the welcome card.
    company: welcome_company.Model,
    /// Which test cases the Test cases page lists.
    cases: help.Shown,
    /// Interest in your posts, team invites and confirmations.
    notifications: notifications.Model,
    /// Save was pressed with a box empty: the form says which.
    tried_save: Bool,
    /// The pop-up that helps write what the business does.
    writer: writer.Model,
  )
}

fn blank_draft() -> Draft {
  Draft("", "", "", "", "", False)
}

fn init(_flags: Nil) -> #(Model, Effect(Msg)) {
  // The server renders `/` itself. If this page is ever served there, it
  // starts on Matches rather than reloading `/` forever.
  let first = case modem.initial_uri() {
    Ok(uri) ->
      case route.parse(uri) {
        route.Home -> route.Matches
        other -> other
      }
    Error(Nil) -> route.Matches
  }
  let #(model, entered) =
    enter(Model(
      route: first,
      status: None,
      profile: NotAsked,
      editing: False,
      draft: blank_draft(),
      trying_sample: False,
      matches: NotAsked,
      query: "",
      kind: "contract",
      results: NotAsked,
      monitor: NotAsked,
      events: [],
      last_id: 0,
      polling: False,
      notice: "",
      sample: 0,
      numbers: True,
      tracked: [],
      pending: [],
      pursuit: pursuit.init(),
      stats: stats.Model(..stats.init(), open_filters: initial_open_filters()),
      alternatives: alternatives.init(),
      me: None,
      me_checked: False,
      signin: !site.readonly(),
      // Anyone may edit on the public copy: the profile stays in their browser.
      can_edit: True,
      public_accounts: False,
      account_note: signin_error(),
      going: going.init(),
      teams: teams.init(),
      company: welcome_company.init(),
      cases: help.Missed,
      notifications: notifications.init(),
      tried_save: False,
      writer: writer.init(),
    ))
  #(
    model,
    effect.batch([
      modem.init(fn(uri) { UserNavigatedTo(route.parse(uri)) }),
      get_status(),
      get_me(),
      effect.map(going.load(), GoingMsg),
      entered,
    ]),
  )
}

/// Whether Matches asks for your business before showing any matches: only
/// on the public copy, to a visitor who has saved no business of their own
/// and hasn't chosen to try the sample.
pub fn asks_for_business(
  readonly readonly: Bool,
  own own: Bool,
  trying_sample trying_sample: Bool,
) -> Bool {
  readonly && !own && !trying_sample
}

/// Load what the current screen needs and doesn't have yet. A deep link to
/// Stats must not run the matches: that calls Jev.
fn enter(model: Model) -> #(Model, Effect(Msg)) {
  case model.route {
    // The overview at `/` is the server's page: the browser fetches it.
    route.Home -> #(
      model,
      modem.load(gleam_uri.Uri(..gleam_uri.empty, path: "/")),
    )
    // Docs are server-rendered Markdown now (`vindor/docs`): the browser
    // fetches the page the same way it does the overview.
    route.Docs -> #(
      model,
      modem.load(gleam_uri.Uri(..gleam_uri.empty, path: "/docs")),
    )
    route.Matches -> {
      // On the public copy a profile saved in this browser comes first: the
      // server isn't asked for one.
      let #(profile, draft, load_profile) = case model.profile, kept_profile() {
        NotAsked, Ok(p) -> #(Loaded(p), to_draft(p), effect.none())
        NotAsked, Error(Nil) -> #(Loading, model.draft, get_profile())
        other, _ -> #(other, model.draft, effect.none())
      }
      // A visitor to the public copy with no business of their own yet is
      // asked for one first: no matches until then.
      let own = case profile {
        Loaded(p) -> p.own
        _ -> False
      }
      let asks = asks_for_business(site.readonly(), own, model.trying_sample)
      let #(matches, load_matches) = case model.matches, asks {
        NotAsked, False -> #(Loading, get_matches())
        other, _ -> #(other, effect.none())
      }
      #(
        Model(..model, profile:, draft:, matches:),
        effect.batch([load_profile, load_matches]),
      )
    }
    route.Monitor ->
      case model.polling {
        True -> #(model, get_monitor(model.last_id))
        False -> #(
          Model(..model, polling: True),
          effect.batch([get_monitor(model.last_id), tick()]),
        )
      }
    route.Stats(screen) -> {
      let #(page, loading) = stats.enter(model.stats, screen)
      #(Model(..model, stats: page), effect.map(loading, StatsMsg))
    }
    route.Pursuits -> {
      let #(page, loading) = pursuit.enter(model.pursuit, None)
      #(Model(..model, pursuit: page), effect.map(loading, PursuitMsg))
    }
    route.Pursuit(id:) -> {
      let #(page, loading) = pursuit.enter(model.pursuit, Some(id))
      #(Model(..model, pursuit: page), effect.map(loading, PursuitMsg))
    }
    route.Alternatives -> {
      let #(page, loading) =
        alternatives.enter(model.alternatives, None, alternatives_signin(model))
      #(
        Model(..model, alternatives: page),
        effect.map(loading, AlternativesMsg),
      )
    }
    route.Alternative(id:) -> {
      let #(page, loading) =
        alternatives.enter(
          model.alternatives,
          Some(id),
          alternatives_signin(model),
        )
      #(
        Model(..model, alternatives: page),
        effect.map(loading, AlternativesMsg),
      )
    }
    route.WelcomeCompany -> {
      let #(page, loading) = welcome_company.enter(model.company)
      #(Model(..model, company: page), effect.map(loading, CompanyMsg))
    }
    // A direct visit, signed in already: load it now. Reached before
    // `/api/me` answers, it loads once `ApiReturnedMe` does instead.
    route.Notifications ->
      case model.me {
        Some(_) -> #(model, effect.map(notifications.load(), NotificationsMsg))
        None -> #(model, effect.none())
      }
    route.Search | route.Welcome | route.TestCases | route.NotFound(_) -> #(
      model,
      effect.none(),
    )
  }
}

// --- update -----------------------------------------------------------------

pub type Msg {
  /// The URL changed: a link was clicked, or back / forward was pressed.
  UserNavigatedTo(Route)
  StatsMsg(stats.Msg)
  AlternativesMsg(alternatives.Msg)
  ApiReturnedStatus(Result(Status, rsvp.Error(String)))
  ApiReturnedProfile(Result(Profile, rsvp.Error(String)))
  ApiSavedProfile(Result(Profile, rsvp.Error(String)))
  ApiReturnedMatches(Result(Matches, rsvp.Error(String)))
  UserClickedAskJev
  UserToggledNumbers
  UserClickedEdit
  UserClickedCancel
  UserClickedTrySample
  UserClickedSave
  UserEditedName(String)
  UserEditedCapabilities(String)
  UserEditedNaics(String)
  UserEditedCerts(String)
  UserEditedStates(String)
  UserToggledFirst(Bool)
  UserTypedQuery(String)
  UserPressedKey(String)
  UserPickedKind(String)
  UserClickedSearch
  ApiReturnedResults(Result(Results, rsvp.Error(String)))
  ClockTicked
  ApiReturnedMonitor(Result(Monitor, rsvp.Error(String)))
  UserClickedPing
  UserClickedRunMatches
  UserClickedSampleSearch
  UserClickedClearCache
  UserPickedFakeMode(String)
  ApiReturnedAction(Result(String, rsvp.Error(String)))
  ApiRanSample(Result(Results, rsvp.Error(String)))
  PursuitMsg(pursuit.Msg)
  UserClickedTrack(String)
  ApiTracked(String, Result(String, rsvp.Error(String)))
  UserClickedSendAlert
  ApiReturnedMe(Result(Account, rsvp.Error(String)))
  UserClickedPublishProfile
  ApiPublishedProfile(Result(String, rsvp.Error(String)))
  GoingMsg(going.Msg)
  TeamsMsg(teams.Msg)
  CompanyMsg(welcome_company.Msg)
  NotificationsMsg(notifications.Msg)
  HelpMsg(help.Msg)
  WriterMsg(writer.Msg)
}

fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ApiReturnedMe(Ok(account)) -> {
      let model =
        Model(
          ..model,
          me: account.me,
          me_checked: True,
          signin: account.signin,
          can_edit: account.can_edit || site.readonly(),
          public_accounts: account.public_accounts,
        )
      // The list may have been entered before we knew who is looking.
      let news = case model.route, alternatives_signin(model) {
        route.Alternatives, alternatives.SignedIn ->
          effect.map(alternatives.load_news(), AlternativesMsg)
        _, _ -> effect.none()
      }
      let badge = case account.me {
        Some(_) -> effect.map(notifications.load(), NotificationsMsg)
        None -> effect.none()
      }
      #(model, effect.batch([news, badge]))
    }
    ApiReturnedMe(Error(_)) -> #(
      Model(..model, me_checked: True),
      effect.none(),
    )
    WriterMsg(msg) -> {
      let draft = case msg {
        writer.UserTyped(text) -> Draft(..model.draft, capabilities: text)
        _ -> model.draft
      }
      let #(next, asked) =
        writer.update(model.writer, msg, draft.capabilities, split(draft.naics))
      #(Model(..model, draft:, writer: next), effect.map(asked, WriterMsg))
    }
    HelpMsg(help.UserPickedShown(shown)) -> #(
      Model(..model, cases: shown),
      effect.none(),
    )
    NotificationsMsg(inner) -> {
      let #(page, then) = notifications.update(model.notifications, inner)
      #(Model(..model, notifications: page), effect.map(then, NotificationsMsg))
    }
    GoingMsg(inner) -> {
      let #(page, then) = going.update(model.going, inner)
      #(Model(..model, going: page), effect.map(then, GoingMsg))
    }
    TeamsMsg(inner) -> {
      let #(page, then) = teams.update(model.teams, inner)
      #(Model(..model, teams: page), effect.map(then, TeamsMsg))
    }
    CompanyMsg(inner) -> {
      let #(page, then) = welcome_company.update(model.company, inner)
      // A saved company may have filled the profile: Matches asks again.
      let model = case inner {
        welcome_company.ApiSavedCompany(Ok(Some(_))) ->
          Model(..model, profile: NotAsked, matches: NotAsked)
        _ -> model
      }
      #(Model(..model, company: page), effect.map(then, CompanyMsg))
    }
    UserClickedPublishProfile -> #(
      Model(..model, account_note: "Publishing your profile…"),
      publish_profile(model.profile),
    )
    ApiPublishedProfile(Ok(uri)) -> #(
      Model(..model, account_note: "Published " <> uri),
      effect.none(),
    )
    ApiPublishedProfile(Error(e)) -> #(
      Model(..model, account_note: describe(e)),
      effect.none(),
    )
    UserNavigatedTo(to) -> enter(Model(..model, route: to))
    StatsMsg(inner) -> {
      let #(page, then) = stats.update(model.stats, inner)
      #(Model(..model, stats: page), effect.map(then, StatsMsg))
    }
    AlternativesMsg(inner) -> {
      let #(page, then) = alternatives.update(model.alternatives, inner)
      #(Model(..model, alternatives: page), effect.map(then, AlternativesMsg))
    }
    // The timer stops itself once the Monitor screen is closed.
    ClockTicked ->
      case model.route {
        route.Monitor -> #(
          model,
          effect.batch([get_monitor(model.last_id), tick()]),
        )
        _ -> #(Model(..model, polling: False), effect.none())
      }
    ApiReturnedMonitor(Ok(m)) -> {
      let fresh = list.filter(m.events, fn(e) { e.id > model.last_id })
      #(
        Model(
          ..model,
          monitor: Loaded(m),
          events: list.append(fresh, model.events) |> list.take(feed_length),
          last_id: list.fold(fresh, model.last_id, fn(top, e) {
            int.max(top, e.id)
          }),
        ),
        effect.none(),
      )
    }
    ApiReturnedMonitor(Error(e)) ->
      case model.monitor {
        // Keep showing the last good numbers; say the poll failed.
        Loaded(_) -> #(Model(..model, notice: describe(e)), effect.none())
        _ -> #(Model(..model, monitor: Failed(describe(e))), effect.none())
      }
    UserClickedPing -> #(
      Model(..model, notice: "Pinging Jev…"),
      act("/api/jev/ping"),
    )
    UserClickedRunMatches -> #(
      Model(..model, matches: Loading, notice: "Running the matches…"),
      get_matches(),
    )
    UserClickedSampleSearch -> {
      let query =
        sample_queries
        |> list.drop(model.sample % list.length(sample_queries))
        |> list.first
        |> result.unwrap("janitorial services")
      #(
        Model(
          ..model,
          sample: model.sample + 1,
          notice: "Searched “" <> query <> "”",
        ),
        rsvp.get(
          "/api/search?kind=contract&q=" <> percent_encode(query),
          rsvp.expect_json(results_decoder(), ApiRanSample),
        ),
      )
    }
    UserClickedClearCache -> #(model, act("/api/jev/cache/clear"))
    UserPickedFakeMode(mode) -> #(model, act("/api/fake/" <> mode))
    ApiReturnedAction(Ok(message)) -> #(
      Model(..model, notice: message),
      get_monitor(model.last_id),
    )
    ApiReturnedAction(Error(e)) -> #(
      Model(..model, notice: describe(e)),
      effect.none(),
    )
    ApiRanSample(_) -> #(model, get_monitor(model.last_id))
    PursuitMsg(inner) -> {
      let #(page, then) = pursuit.update(model.pursuit, inner)
      // A notice dropped on its own page can be tracked again elsewhere.
      let tracked = case pursuit.untracked(inner) {
        Some(id) -> list.filter(model.tracked, fn(other) { other != id })
        None -> model.tracked
      }
      #(Model(..model, pursuit: page, tracked:), effect.map(then, PursuitMsg))
    }
    UserClickedTrack(id) -> #(
      Model(..model, pending: [id, ..model.pending]),
      rsvp.post(
        "/api/pursuits/" <> id,
        json.object([]),
        rsvp.expect_json(
          decode.at(["pursuit", "id"], decode.string),
          ApiTracked(id, _),
        ),
      ),
    )
    ApiTracked(id, outcome) -> {
      let pending = list.filter(model.pending, fn(other) { other != id })
      case outcome {
        Ok(_) -> #(
          Model(..model, pending:, tracked: [
            id,
            ..list.filter(model.tracked, fn(other) { other != id })
          ]),
          effect.none(),
        )
        Error(e) -> #(
          Model(..model, pending:, notice: describe(e)),
          effect.none(),
        )
      }
    }
    UserClickedSendAlert -> #(
      Model(..model, notice: "Building the alert…"),
      act("/api/alert/send"),
    )
    ApiReturnedStatus(Ok(status)) -> #(
      Model(..model, status: Some(status)),
      effect.none(),
    )
    ApiReturnedStatus(Error(_)) -> #(model, effect.none())
    ApiReturnedProfile(Ok(p)) ->
      case asks_for_business(site.readonly(), p.own, model.trying_sample) {
        // The sample came back, but the visitor is asked for their own
        // business first: an empty form.
        True -> #(
          Model(
            ..model,
            profile: Loaded(p),
            draft: blank_draft(),
            editing: True,
          ),
          effect.none(),
        )
        False -> {
          // The matches wait for the profile only when enter held them back.
          let #(matches, load_matches) = case model.matches {
            NotAsked -> #(Loading, post_matches(p))
            other -> #(other, effect.none())
          }
          #(
            Model(..model, profile: Loaded(p), draft: to_draft(p), matches:),
            effect.batch([
              // A member whose profile the server already has: keep a copy
              // in the browser, which the public copy reads from then on.
              case site.readonly() && p.own {
                True -> keep_locally(p)
                False -> effect.none()
              },
              load_matches,
            ]),
          )
        }
      }
    ApiReturnedProfile(Error(e)) -> #(
      Model(..model, profile: Failed(describe(e))),
      effect.none(),
    )
    ApiSavedProfile(Ok(p)) -> #(
      Model(
        ..model,
        profile: Loaded(p),
        draft: to_draft(p),
        editing: False,
        matches: Loading,
      ),
      // The public copy sends the profile it just saved, so matching works
      // even when the browser refused to keep it.
      case site.readonly() {
        True -> post_matches(p)
        False -> get_matches()
      },
    )
    ApiSavedProfile(Error(e)) -> #(
      Model(..model, profile: Failed(describe(e))),
      effect.none(),
    )
    ApiReturnedMatches(Ok(m)) -> #(
      Model(
        ..model,
        matches: Loaded(m),
        tracked: m.tracked,
        notice: case model.route {
          route.Monitor ->
            "Matched "
            <> int.to_string(list.length(m.matches))
            <> " contracts in "
            <> ms_text(m.took_ms)
          _ -> model.notice
        },
      ),
      effect.batch([get_status(), get_monitor(model.last_id)]),
    )
    ApiReturnedMatches(Error(e)) -> #(
      Model(..model, matches: Failed(describe(e))),
      effect.none(),
    )
    UserClickedAskJev -> #(Model(..model, matches: Loading), get_matches())
    UserToggledNumbers -> #(
      Model(..model, numbers: !model.numbers),
      effect.none(),
    )
    UserClickedEdit -> #(Model(..model, editing: True), effect.none())
    UserClickedCancel -> {
      let draft = case model.profile {
        Loaded(p) -> to_draft(p)
        _ -> model.draft
      }
      #(Model(..model, editing: False, draft:), effect.none())
    }
    UserClickedTrySample -> {
      let draft = case model.profile {
        Loaded(p) -> to_draft(p)
        _ -> model.draft
      }
      #(
        Model(
          ..model,
          draft:,
          editing: False,
          trying_sample: True,
          matches: Loading,
        ),
        get_matches(),
      )
    }
    // An empty box would only give bad matches, so nothing is saved until the
    // three that decide them are filled in.
    UserClickedSave ->
      case missing(model.draft) {
        [] -> #(
          Model(..model, tried_save: False),
          save_profile(from_draft(model.draft)),
        )
        _ -> #(Model(..model, tried_save: True), effect.none())
      }
    UserEditedName(v) -> #(
      Model(..model, draft: Draft(..model.draft, name: v)),
      effect.none(),
    )
    UserEditedCapabilities(v) -> #(
      Model(..model, draft: Draft(..model.draft, capabilities: v)),
      effect.none(),
    )
    UserEditedNaics(v) -> #(
      Model(..model, draft: Draft(..model.draft, naics: v)),
      effect.none(),
    )
    UserEditedCerts(v) -> #(
      Model(..model, draft: Draft(..model.draft, certifications: v)),
      effect.none(),
    )
    UserEditedStates(v) -> #(
      Model(..model, draft: Draft(..model.draft, states: v)),
      effect.none(),
    )
    UserToggledFirst(v) -> #(
      Model(..model, draft: Draft(..model.draft, first_contract: v)),
      effect.none(),
    )
    UserTypedQuery(q) -> #(Model(..model, query: q), effect.none())
    UserPressedKey("Enter") -> search(model)
    UserPressedKey(_) -> #(model, effect.none())
    UserPickedKind(kind) -> search(Model(..model, kind:))
    UserClickedSearch -> search(model)
    ApiReturnedResults(Ok(r)) -> #(
      Model(..model, results: Loaded(r), tracked: r.tracked),
      effect.none(),
    )
    ApiReturnedResults(Error(e)) -> #(
      Model(..model, results: Failed(describe(e))),
      effect.none(),
    )
  }
}

fn search(model: Model) -> #(Model, Effect(Msg)) {
  case string.trim(model.query) {
    "" -> #(model, effect.none())
    q -> #(
      Model(..model, results: Loading),
      rsvp.get(
        "/api/search?kind=" <> model.kind <> "&q=" <> percent_encode(q),
        rsvp.expect_json(results_decoder(), ApiReturnedResults),
      ),
    )
  }
}

/// Commas or spaces separate list fields in the profile form.
fn split(v: String) -> List(String) {
  v
  |> string.replace(",", " ")
  |> string.split(" ")
  |> list.filter(fn(s) { s != "" })
}

// --- effects ----------------------------------------------------------------

fn get_status() -> Effect(Msg) {
  rsvp.get("/api/status", rsvp.expect_json(status_decoder(), ApiReturnedStatus))
}

fn get_me() -> Effect(Msg) {
  let decoder = me_decoder(default: !site.readonly())
  rsvp.get("/api/me", rsvp.expect_json(decoder, ApiReturnedMe))
}

/// Write your profile to your own atproto repo.
/// On the public copy the profile lives in this browser, so it goes along;
/// elsewhere the server publishes the one it holds.
fn publish_profile(profile: Remote(Profile)) -> Effect(Msg) {
  let body = case profile, site.readonly() {
    Loaded(p), True -> profile_body(p)
    _, _ -> json.object([])
  }
  rsvp.post(
    "/api/me/profile",
    body,
    rsvp.expect_json(decode.at(["uri"], decode.string), ApiPublishedProfile),
  )
}

/// `?entry=` and `?signal=` on a deep link to the open-source stats: open it
/// already narrowed to that alternatives-feed entry or signal.
fn initial_open_filters() -> open_source.Filters {
  case modem.initial_uri() {
    Ok(uri) ->
      option.unwrap(uri.query, "")
      |> open_source.filters_from_query
    Error(Nil) -> open_source.no_filters
  }
}

/// `?signin_error=…`: the server sends a failed sign-in back with its reason.
fn signin_error() -> String {
  case modem.initial_uri() {
    Ok(uri) ->
      option.unwrap(uri.query, "")
      |> uri_query
      |> list.key_find("signin_error")
      |> result.unwrap("")
    Error(Nil) -> ""
  }
}

fn uri_query(query: String) -> List(#(String, String)) {
  gleam_uri.parse_query(query) |> result.unwrap([])
}

fn get_profile() -> Effect(Msg) {
  rsvp.get(
    "/api/profile",
    rsvp.expect_json(profile_decoder(), ApiReturnedProfile),
  )
}

/// The closest notices. On the public copy, a profile saved in this browser
/// goes along with the request; otherwise the server matches the profile it
/// has.
fn get_matches() -> Effect(Msg) {
  case kept_profile() {
    Ok(p) -> post_matches(p)
    Error(Nil) ->
      rsvp.get(
        "/api/matches?limit=12",
        rsvp.expect_json(matches_decoder(), ApiReturnedMatches),
      )
  }
}

/// The closest notices for this profile, which the server matches and keeps
/// nowhere.
fn post_matches(p: Profile) -> Effect(Msg) {
  rsvp.post(
    "/api/matches?limit=12",
    profile_body(p),
    rsvp.expect_json(matches_decoder(), ApiReturnedMatches),
  )
}

/// The profile saved in this browser. Only the public copy keeps one; the
/// owner's own copy always uses the server's.
fn kept_profile() -> Result(Profile, Nil) {
  case site.readonly() {
    True -> local.saved_profile()
    False -> Error(Nil)
  }
}

fn keep_locally(p: Profile) -> Effect(Msg) {
  use _dispatch <- effect.from
  local.save_profile_locally(p)
}

/// Save your profile. The public copy keeps it in this browser and tells the
/// server nothing; the owner's copy writes it to the server.
fn save_profile(p: Profile) -> Effect(Msg) {
  use <- bool.lazy_guard(site.readonly(), fn() {
    let p = Profile(..p, own: True)
    use dispatch <- effect.from
    local.save_profile_locally(p)
    dispatch(ApiSavedProfile(Ok(p)))
  })
  let body = profile_body(p) |> json.to_string
  let handler = rsvp.expect_json(profile_decoder(), ApiSavedProfile)
  case rsvp.parse_relative_uri("/api/profile") |> result.try(request.from_uri) {
    Ok(req) ->
      req
      |> request.set_method(http.Put)
      |> request.set_header("content-type", "application/json")
      |> request.set_body(body)
      |> rsvp.send(handler)
    Error(Nil) -> effect.none()
  }
}

@external(javascript, "./client_ffi.mjs", "percent_encode")
fn percent_encode(s: String) -> String

// --- view -------------------------------------------------------------------

fn view(model: Model) -> Element(Msg) {
  html.div([], [site_banner(), app_view(model)])
}

/// The strip across the top of every screen: Vindor is live, and still
/// being built. The server's pages draw the same words
/// (`vindor/finder/pages.site_banner`); change both together.
fn site_banner() -> Element(msg) {
  html.div([class("site-banner"), attribute.role("note")], [
    html.p([], [
      html.b([], [html.text("Live, and still being built.")]),
      html.text(
        " Search engines can find Vindor now and the docs are up, so look "
        <> "around and learn how it works. Some pages may break while we build.",
      ),
    ]),
    html.p([class("site-banner-links")], [
      html.a([attribute.href(route.to_path(route.Docs))], [
        html.text("Read the docs"),
      ]),
      html.a([attribute.href("https://github.com/Vindorio/vindor/issues/new")], [
        html.text("Tell us what broke"),
      ]),
    ]),
  ])
}

fn app_view(model: Model) -> Element(Msg) {
  // Always light, with square corners: the playground's look.
  shell.view(
    [
      theme.mode(theme.Light),
      theme.corners(theme.Square),
    ],
    header: header(model),
    sidebar: sidebar(model),
    main: [
      account_note(model),
      case model.route {
        route.Home -> element.none()
        route.Matches -> matches_view(model)
        route.Search -> search_view(model)
        route.Pursuits ->
          element.map(pursuit.view(model.pursuit, None), PursuitMsg)
        route.Pursuit(id:) ->
          element.map(pursuit.view(model.pursuit, Some(id)), PursuitMsg)
        route.Monitor -> monitor_view(model)
        route.Alternatives ->
          element.map(
            alternatives.view(
              model.alternatives,
              None,
              alternatives_signin(model),
            ),
            AlternativesMsg,
          )
        route.Alternative(id:) ->
          element.map(
            alternatives.view(
              model.alternatives,
              Some(id),
              alternatives_signin(model),
            ),
            AlternativesMsg,
          )
        route.Stats(_) -> element.map(stats.view(model.stats), StatsMsg)
        route.Welcome -> welcome_view(model)
        route.WelcomeCompany -> welcome_company_view(model)
        route.Notifications ->
          signed_in_only(model, fn(_me) {
            notifications.view(model.notifications)
          })
        // The server's page is what shows: a browser navigation to /docs
        // happens before this draws again.
        route.Docs -> element.none()
        route.TestCases ->
          element.map(
            help.cases_view(model.cases, rules_decide: rules_decide(model)),
            HelpMsg,
          )
        route.NotFound(path) -> not_found(path)
      },
      status_line(model),
    ],
  )
}

/// Whether the server said Jev is off. Unknown until its status arrives, and
/// then the help pages say nothing about it.
fn rules_decide(model: Model) -> Bool {
  case model.status {
    Some(s) -> s.jev != "live"
    None -> False
  }
}

/// Whether the Open alternatives entry offers Follow, a sign-in link, or
/// neither.
fn alternatives_signin(model: Model) -> alternatives.Signin {
  case model.signin, model.me {
    False, _ -> alternatives.SigninOff
    True, Some(_) -> alternatives.SignedIn
    True, None -> alternatives.SignedOut
  }
}

/// What an account action said last ("Published at://…", or why it could
/// not): a line under the bar, where a long message has room.
fn account_note(model: Model) -> Element(Msg) {
  case model.account_note {
    "" -> element.none()
    text ->
      html.div([class("account-strip"), attribute.role("status")], [
        html.p([class("muted account-note")], [html.text(text)]),
      ])
  }
}

/// Whether Jev is answering and how much there is to match: at the foot of
/// every screen. In the bar these two pushed the tabs out of sight.
fn status_line(model: Model) -> Element(Msg) {
  case model.status {
    None -> element.none()
    Some(s) ->
      html.footer([class("app-foot")], [
        case s.jev {
          "live" ->
            badge.badge([badge.outline(), role.success()], [
              badge.indicator([badge.live()]),
              html.text("Jev live"),
            ])
          _ ->
            badge.badge([badge.outline(), role.base()], [
              html.text("Jev off: rules"),
            ])
        },
        html.span([class("muted status-counts")], [
          html.text(
            thousands(s.contracts)
            <> " contracts · "
            <> thousands(s.partners)
            <> " partners",
          ),
        ]),
      ])
  }
}

/// The bar across the top: the brand, then the account.
fn header(model: Model) -> List(Element(Msg)) {
  [
    html.a([class("brand"), attribute.href("/")], [
      html.img([
        class("brand-mark"),
        attribute.src("/assets/logo.svg"),
        attribute.alt(""),
        attribute.width(24),
        attribute.height(24),
      ]),
      html.span([class("brand-name")], [html.text("Vindor")]),
    ]),
    html.div([class("shell-account")], account(model)),
  ]
}

/// The sections down the left: four links and no more, so they fit one row on
/// a phone. Every other page is reached from one of these: the problems,
/// Sources, Review, Build in the open and Open alternatives from Stats, and
/// the test cases from Docs.
fn sidebar(model: Model) -> List(Element(Msg)) {
  let link = fn(to: Route, text: String, on: Bool) {
    shell.link([], route.to_path(to), text, current: on)
  }
  let in_stats = case model.route {
    route.Stats(_) | route.Alternatives | route.Alternative(_) -> True
    _ -> False
  }
  let in_docs = case model.route {
    route.Docs | route.TestCases -> True
    _ -> False
  }
  [
    // Pursuits and Monitor are hidden for now (T380): no links to them.
    shell.group([], "Find", [
      link(route.Matches, "Matches", model.route == route.Matches),
      link(route.Search, "Search", model.route == route.Search),
      // The build wall is a plain page the server draws.
      shell.link([], "/build", "Build", current: False),
    ]),
    shell.group([], "Learn", [
      link(route.Stats(route.Overview), "Stats", in_stats),
      link(route.Docs, "Docs", in_docs),
    ]),
  ]
}

/// Sign in with a Vindor account, or create one, on Vindor's own account
/// server's page (email and password there, nothing typed here); publish
/// your profile to it, sign out. Left out on a copy that has sign-in off.
fn account(model: Model) -> List(Element(Msg)) {
  use <- bool.guard(!model.signin, [])
  case model.me {
    Some(me) -> [
      badge.badge([badge.outline(), role.success()], [
        html.span([class("handle"), attribute.title("@" <> me.handle)], [
          html.text("@" <> me.handle),
        ]),
      ]),
      notifications_link(model),
      button.button(
        [
          button.outline(),
          button.small(),
          event.on_click(UserClickedPublishProfile),
        ],
        [html.text("Publish profile")],
      ),
      html.form([attribute.method("post"), attribute.action("/oauth/logout")], [
        button.submit([button.ghost(), button.small()], [html.text("Sign out")]),
      ]),
    ]
    None -> [signin_buttons(model)]
  }
}

/// A link to Notifications, beside the account badge, with a count badge
/// when there are any. Nothing shown before the first fetch answers, or
/// when it comes back empty.
fn notifications_link(model: Model) -> Element(Msg) {
  case notifications.count(model.notifications) {
    0 -> element.none()
    n ->
      html.a(
        [
          class("notifications-link"),
          attribute.href(route.to_path(route.Notifications)),
        ],
        [
          html.text("Notifications "),
          badge.badge([role.accent()], [html.text(int.to_string(n))]),
        ],
      )
  }
}

/// The signed-out sign-in box: what the account is, then Create (the main
/// button) and Sign in. Each comes back to the page it was pressed on.
fn signin_buttons(model: Model) -> Element(Msg) {
  html.div([class("signin-box")], [
    html.p([class("signin-pitch muted")], [
      html.text(
        "Your company gets its own account on the open network. You own it; "
        <> "Vindor is one app that uses it.",
      ),
    ]),
    html.div([class("signin-buttons")], [
      signin_form(
        model,
        "Create your company's account",
        [#("prompt", "create")],
        [button.small()],
      ),
      signin_form(model, "Sign in", [], [button.outline(), button.small()]),
    ]),
  ])
}

/// A button that starts a sign-in at the account server: a plain form, so
/// it works before the script has loaded.
fn signin_form(
  model: Model,
  label: String,
  fields: List(#(String, String)),
  look: List(attribute.Attribute(Msg)),
) -> Element(Msg) {
  let hidden = fn(field: #(String, String)) {
    html.input([
      attribute.type_("hidden"),
      attribute.name(field.0),
      attribute.value(field.1),
    ])
  }
  html.form(
    [class("signin"), attribute.method("get"), attribute.action("/oauth/login")],
    list.append(
      list.map([#("return_to", route.to_path(model.route)), ..fields], hidden),
      [button.submit(look, [html.text(label)])],
    ),
  )
}

/// The welcome card, for whoever is signed in. Signed out it offers the
/// sign-in buttons, which come back here.
fn welcome_view(model: Model) -> Element(Msg) {
  signed_in_only(model, fn(me) {
    welcome.view(me, public_accounts: model.public_accounts)
  })
}

/// The company form, for whoever is signed in; signed out, the same
/// sign-in buttons as the welcome card.
fn welcome_company_view(model: Model) -> Element(Msg) {
  signed_in_only(model, fn(_me) {
    welcome_company.view(model.company) |> element.map(CompanyMsg)
  })
}

fn signed_in_only(model: Model, page: fn(Me) -> Element(Msg)) -> Element(Msg) {
  case model.me, model.me_checked {
    Some(me), _ -> page(me)
    None, False -> element.none()
    None, True ->
      html.main([class("not-found")], [
        alert.polite([role.base()], [
          alert.title([], [html.text("Sign in to see your account")]),
          alert.content([], [
            case model.signin {
              True -> signin_buttons(model)
              False ->
                html.p([], [
                  html.text("Sign-in is off on this copy. "),
                  html.a([attribute.href("/matches")], [
                    html.text("Go to Matches"),
                  ]),
                  html.text("."),
                ])
            },
          ]),
        ]),
      ])
  }
}

fn not_found(path: String) -> Element(Msg) {
  html.main([class("not-found")], [
    alert.polite([role.warning()], [
      alert.indicator(icon.exclamation_triangle([])),
      alert.title([], [html.text("There is no page at " <> path)]),
      alert.content([], [
        html.p([], [
          html.a([attribute.href("/matches")], [html.text("Go to your matches")]),
          html.text(" or "),
          html.a([attribute.href("/stats")], [html.text("open Stats")]),
          html.text("."),
        ]),
      ]),
    ]),
  ])
}

// Matches

fn matches_view(model: Model) -> Element(Msg) {
  html.div([class("matches-page")], [
    kit.page_head(
      "Find",
      "What to go after",
      "The open notices closest to the business below, each with a route: "
        <> "bid as prime, team up, or pass.",
      [],
    ),
    profile_view(model),
    case model.editing && asking(model) {
      True -> element.none()
      False ->
        element.fragment([
          help.guide(new_here: case model.profile {
            Loaded(p) -> !p.own
            _ -> False
          }),
          notices_panel(model),
        ])
    },
  ])
}

/// Whether this visitor is being asked for their business: the form shows
/// in place of the matches.
fn asking(model: Model) -> Bool {
  case model.profile {
    Loaded(p) -> asks_for_business(site.readonly(), p.own, model.trying_sample)
    _ -> False
  }
}

fn notices_panel(model: Model) -> Element(Msg) {
  kit.panel_with(
    "Closest notices",
    cluster.cluster([class("matches-actions"), cluster.tight()], [
      button.button(
        [
          button.outline(),
          button.small(),
          event.on_click(UserToggledNumbers),
        ],
        [
          html.text(case model.numbers {
            True -> "Hide the numbers"
            False -> "Show the numbers"
          }),
        ],
      ),
      case site.readonly() {
        True -> element.none()
        False ->
          button.button(
            [
              button.small(),
              event.on_click(UserClickedAskJev),
              attribute.disabled(model.matches == Loading),
            ],
            [
              html.text(case model.matches {
                Loading -> "Asking Jev…"
                _ -> "Ask Jev again"
              }),
            ],
          )
      },
    ]),
    [
      case model.matches {
        NotAsked -> element.none()
        Loading ->
          html.p([class("muted")], [
            // Without a key the rules rank; say Jev only when Jev is asked.
            html.text(case model.status {
              Some(Status(jev: "live", ..)) -> "Jev is reading each notice…"
              _ -> "Finding the closest notices…"
            }),
          ])
        Failed(why) -> failure(why)
        // Nothing to rank: say why, not "0 closest contracts".
        Loaded(Matches(matches: [], ..)) ->
          html.p([class("muted no-open")], [
            html.text(
              "No open notices. Every notice this copy holds is past its "
              <> "deadline or no longer listed.",
            ),
          ])
        Loaded(m) ->
          stack.stack([], [
            stack.stack([stack.packed()], [
              html.p([class("muted")], [
                html.text(
                  int.to_string(list.length(m.matches))
                  <> " closest contracts, decided in "
                  <> int.to_string(m.took_ms)
                  <> " ms"
                  <> agreement(m.matches),
                ),
              ]),
              case model.numbers {
                True ->
                  html.p([class("muted small")], [
                    html.text(
                      "The numbers: each bar is the probability Jev gave that "
                      <> "answer. A close call means the two most likely answers "
                      <> "are within 20 points of each other.",
                    ),
                  ])
                False -> element.none()
              },
            ]),
            stack.stack(
              [class("match-list")],
              list.map(m.matches, fn(match) {
                match_card(
                  match,
                  model.numbers,
                  following(model, match.contract.id),
                  going_view(model, match.contract.id),
                  teams_view(model, match.contract.id),
                )
              }),
            ),
          ])
      },
    ],
  )
}

/// A request that failed: the reason, in a danger alert.
fn failure(why: String) -> Element(Msg) {
  alert.alert([role.danger(), class("failure")], [
    alert.indicator(icon.cross_circled([])),
    alert.content([], [html.text(why)]),
  ])
}

fn profile_view(model: Model) -> Element(Msg) {
  case model.profile, model.editing {
    Loading, _ -> html.p([class("muted")], [html.text("Loading profile…")])
    NotAsked, _ -> element.none()
    Failed(why), _ -> failure(why)
    Loaded(p), True ->
      profile_form(
        model.draft,
        p,
        asking(model),
        model.tried_save,
        model.writer,
      )
    Loaded(p), False -> profile_bar(p, model.can_edit)
  }
}

/// The business the matches are for, in one line: its name, NAICS codes and
/// certifications, and a button to change it.
fn profile_bar(p: Profile, can_edit: Bool) -> Element(Msg) {
  cluster.cluster(
    [class("profile-bar"), cluster.tight()],
    list.flatten([
      [html.strong([class("profile-bar-name")], [html.text(p.name)])],
      case p.own {
        True -> []
        False -> [
          badge.badge([badge.outline(), role.base()], [
            html.text("Sample business"),
          ]),
        ]
      },
      list.map(p.naics, fn(n) { chip("NAICS " <> n) }),
      list.map(p.certifications, fn(c) { chip(string.uppercase(c)) }),
      [html.span([class("spacer")], [])],
      case can_edit {
        False -> []
        True -> [
          button.button(
            [button.outline(), button.small(), event.on_click(UserClickedEdit)],
            [html.text("Change")],
          ),
        ]
      },
    ]),
  )
}

/// The profile form. `asking`: the public copy asks a new visitor for their
/// business, and offers the sample instead; there is nothing to cancel back to.
fn profile_form(
  d: Draft,
  sample: Profile,
  asking: Bool,
  tried_save: Bool,
  pop_up: writer.Model,
) -> Element(Msg) {
  let empty = missing(d)
  // The message under a needed box, once Save was pressed with it empty.
  let error = fn(needed, message) {
    case tried_save && list.contains(empty, needed) {
      True -> [html.text(message)]
      False -> []
    }
  }
  let required = fn(label) {
    [
      html.text(label <> " "),
      html.span([class("needed")], [html.text("Required")]),
    ]
  }
  let text_field = fn(id, label, help, error, value, placeholder, on_input) {
    field.wired(
      [],
      id:,
      label:,
      help: [html.text(help)],
      error:,
      control: fn(wiring) {
        input.input([
          attribute.value(value),
          case placeholder {
            "" -> attribute.none()
            _ -> attribute.placeholder(placeholder)
          },
          event.on_input(on_input),
          ..wiring
        ])
      },
    )
  }
  let title = case asking {
    True -> "Tell Vindor about your business"
    False -> "Matching for"
  }
  kit.panel(title, [
    case asking {
      False -> element.none()
      True ->
        html.div([class("profile-ask")], [
          html.p([class("muted")], [
            html.text(
              "Vindor finds the open notices closest to what you do. "
              <> "Your business is saved in this browser only. To find "
              <> "matches, it is sent to Jev, the AI model that reads each "
              <> "notice.",
            ),
          ]),
          button.button(
            [
              button.ghost(),
              button.small(),
              class("try-sample"),
              event.on_click(UserClickedTrySample),
            ],
            [
              html.text("Try it with a sample business (" <> sample.name <> ")"),
            ],
          ),
        ])
    },
    stack.stack([class("profile-form")], [
      text_field(
        "profile-name",
        required("Name"),
        "Your business's name.",
        error(NeedsName, "Add your business's name."),
        d.name,
        "",
        UserEditedName,
      ),
      field.wired(
        [],
        id: "profile-capabilities",
        label: required("What you do"),
        help: [
          html.text(
            "Name the work, the tools you use, and who you do it for. Specific "
            <> "words find better matches than long ones.",
          ),
        ],
        error: error(NeedsCapabilities, "Say what your business does."),
        control: fn(wiring) {
          textarea.textarea(
            [textarea.rows(3), event.on_input(UserEditedCapabilities), ..wiring],
            d.capabilities,
          )
        },
      ),
      element.map(writer.opener(), WriterMsg),
      text_field(
        "profile-naics",
        required("NAICS codes"),
        "The 6-digit codes for your kind of work. They're in your SAM.gov "
          <> "registration, or look them up at census.gov/naics.",
        error(NeedsNaics, "Add at least one NAICS code."),
        d.naics,
        "541512, 541519",
        UserEditedNaics,
      ),
      text_field(
        "profile-certs",
        [html.text("Certifications")],
        "Type small if you're a small business. Leave this empty and we'll "
          <> "say you can't bid on work set aside for small businesses.",
        [],
        d.certifications,
        "small, wosb, sdvosb, 8a, hubzone",
        UserEditedCerts,
      ),
      text_field(
        "profile-states",
        [html.text("States")],
        "Where you can work.",
        [],
        d.states,
        "VA, MD",
        UserEditedStates,
      ),
      checkbox.with_label(
        [attribute.checked(d.first_contract), event.on_check(UserToggledFirst)],
        [html.text("This would be our first federal contract")],
      ),
    ]),
    case tried_save && empty != [] {
      True -> failure("Not saved yet. Fill in every box marked Required.")
      False -> element.none()
    },
    cluster.cluster([class("profile-buttons"), cluster.tight()], [
      button.button([event.on_click(UserClickedSave)], [
        html.text("Save and find matches"),
      ]),
      case asking {
        True -> element.none()
        False ->
          button.button([button.outline(), event.on_click(UserClickedCancel)], [
            html.text("Cancel"),
          ])
      },
    ]),
    element.map(writer.view(pop_up, d.capabilities), WriterMsg),
  ])
}

/// Whether a notice is tracked, or a click to track it is on its way.
pub type Following {
  Untracked
  Starting
  Tracked
}

fn following(model: Model, id: String) -> Following {
  case list.contains(model.tracked, id), list.contains(model.pending, id) {
    True, _ -> Tracked
    False, True -> Starting
    False, False -> Untracked
  }
}

/// Pursuits are hidden for now (T380): no Track button, no links to them.
const pursuits_shown = False

/// Track a notice: it becomes a pursuit, and the alert email reminds you 7
/// days and 2 days before it closes. A tracked notice links to its pursuit.
fn track_button(id: String, state: Following) -> Element(Msg) {
  case state, site.readonly() || !pursuits_shown {
    _, True -> element.none()
    Tracked, False ->
      button.link(
        [
          class("track-button"),
          button.soft(),
          button.small(),
          role.success(),
          attribute.href(route.to_path(route.Pursuit(id:))),
          attribute.title("Tracked. Open its pursuit: stage, facts, history."),
        ],
        [html.text("✓ Tracked · open")],
      )
    _, False ->
      button.button(
        [
          class("track-button"),
          button.outline(),
          button.small(),
          role.base(),
          attribute.disabled(state == Starting),
          attribute.title(
            "Track it: follow it from here to the award result. The alert "
            <> "email reminds you 7 days and 2 days before it closes.",
          ),
          event.on_click(UserClickedTrack(id)),
        ],
        [
          html.text(case state {
            Starting -> "Tracking…"
            _ -> "+ Track"
          }),
        ],
      )
  }
}

/// The colour of a route, as a ui_system role: prime is the primary blue,
/// team the warning amber (a go, with a condition), pass the neutral greys.
/// Jev's answer takes the primary blue too (app.css overrides the accent).
fn route_role(route: String) -> attribute.Attribute(msg) {
  case route {
    "prime" -> role.primary()
    "team" -> role.warning()
    _ -> role.base()
  }
}

fn route_badge(route: String) -> Element(Msg) {
  badge.badge([badge.soft(), route_role(route), class("route-badge")], [
    badge.indicator([]),
    html.text(route_label(route)),
  ])
}

/// Who is going for a notice, and the button to say so. The form starts
/// from what your own profile says you do.
fn going_view(model: Model, notice: String) -> Element(Msg) {
  let starter = case model.profile {
    Loaded(p) if p.own -> string.slice(p.capabilities, 0, 1000)
    _ -> ""
  }
  going.view(model.going, notice, option.is_some(model.me), starter)
  |> element.map(GoingMsg)
}

/// Teams forming on a notice, and the button to form one. The member
/// picker suggests whoever raised interest on this notice's posts
/// (`going.gleam`'s `interested`, deduplicated by did).
fn teams_view(model: Model, notice: String) -> Element(Msg) {
  let candidates =
    model.going.posts
    |> list.filter(fn(p) { p.notice == notice })
    |> list.flat_map(fn(p) { p.interested })
    |> list.fold([], fn(found, i) {
      case list.any(found, fn(c: teams.Candidate) { c.did == i.did }) {
        True -> found
        False -> [
          teams.Candidate(did: i.did, handle: i.handle, name: i.name),
          ..found
        ]
      }
    })
    |> list.reverse
  teams.view(model.teams, notice, option.is_some(model.me), candidates)
  |> element.map(TeamsMsg)
}

fn match_card(
  m: Match,
  numbers: Bool,
  state: Following,
  going: Element(Msg),
  teams: Element(Msg),
) -> Element(Msg) {
  let c = m.contract
  card.of(html.article, [class("match-card route-" <> m.route)], [
    cluster.cluster([class("match-top"), cluster.tight()], [
      route_badge(m.route),
      html.span([class("spacer")], []),
      html.span([class("muted small num")], [html.text("rank " <> pct(m.rank))]),
      track_button(c.id, state),
    ]),
    help.card_notes(m),
    card.header([], [
      card.title([class("match-title")], [
        html.a([attribute.href("/notices/" <> c.id)], [
          html.text(c.title),
        ]),
      ]),
      html.p([class("muted small")], [
        html.text(
          [
            c.agency,
            c.kind,
            "NAICS " <> c.naics,
            c.set_aside_label,
            c.state,
            "due " <> c.deadline,
          ]
          |> list.filter(fn(s) { s != "" && s != "None" })
          |> string.join(" · "),
        ),
      ]),
    ]),
    stack.stack([stack.tight(), class("match-meters")], [
      meter("Fit", m.fit.score /. int.to_float(m.fit.top), m.fit.label),
      meter("May bid as prime", m.eligible, case m.eligible >=. 0.5 {
        True -> "Yes, under this set-aside"
        False -> "No: the set-aside needs a certification you don't have"
      }),
      meter(
        "Can deliver alone",
        m.capacity.score /. int.to_float(m.capacity.top),
        m.capacity.label,
      ),
    ]),
    case m.partner {
      Some(p) ->
        collapse.collapse(
          [class("partner"), collapse.default_expanded(True)],
          trigger: html.span([], [
            html.text("Team with " <> p.name),
            html.span([class("muted partner-p")], [
              html.text(case p.probability >. 0.0 {
                True -> " (" <> pct(p.probability) <> ")"
                False -> ""
              }),
            ]),
          ]),
          content: html.p([class("muted small")], [
            html.text(
              p.capabilities
              <> " "
              <> string.uppercase(string.join(p.certifications, ", ")),
            ),
          ]),
        )
      None -> element.none()
    },
    collapse.collapse(
      [class("excerpt")],
      trigger: html.text("Notice excerpt"),
      content: html.p([class("small")], [html.text(c.excerpt <> "…")]),
    ),
    help.card_limits(m),
    going,
    teams,
    case numbers, m.evidence.terms {
      False, _ | True, [] -> element.none()
      True, _ -> evidence_view(m)
    },
    html.p([class("muted tiny match-source")], [
      html.text(case m.source {
        "jev" ->
          "Decided by "
          <> m.source_detail
          <> " · route confidence "
          <> pct(m.route_confidence)
          <> " · similarity "
          <> two(m.similarity)
          <> case m.rules_route == m.route {
            True -> " · the rules agree"
            False ->
              " · the rules would say "
              <> string.lowercase(route_label(m.rules_route))
          }
        _ ->
          "Rules, not Jev ("
          <> m.source_detail
          <> ") · similarity "
          <> two(m.similarity)
      }),
    ]),
  ])
}

/// How often Jev and the simple rules chose the same route. Empty when the
/// cards came from the rules themselves.
fn agreement(matches: List(Match)) -> String {
  case list.filter(matches, fn(m) { m.source == "jev" }) {
    [] -> ""
    by_jev ->
      " · Jev and the rules agree on "
      <> int.to_string(list.count(by_jev, fn(m) { m.rules_route == m.route }))
      <> " of "
      <> int.to_string(list.length(by_jev))
  }
}

fn route_label(route: String) -> String {
  case route {
    "prime" -> "Bid as prime"
    "team" -> "Team up"
    _ -> "Pass"
  }
}

// Search

fn search_view(model: Model) -> Element(Msg) {
  html.div([class("search-page")], [
    kit.page_head(
      "Find",
      "Search by meaning",
      "Describe the work in your own words. The closest contracts, or the "
        <> "businesses to partner with, come back even when the words differ.",
      [],
    ),
    kit.panel("Vector search, on this computer", [
      cluster.cluster([class("search-row"), cluster.tight()], [
        input.container([input.large(), class("search-box")], [
          input.leading([], [icon.magnifying_glass([])]),
          input.input([
            attribute.value(model.query),
            attribute.placeholder("e.g. janitorial services at an air base"),
            attribute.aria_label("Search"),
            event.on_input(UserTypedQuery),
            event.on_keydown(UserPressedKey),
          ]),
        ]),
        button.button(
          [
            button.large(),
            class("search-go"),
            event.on_click(UserClickedSearch),
          ],
          [html.text("Search")],
        ),
      ]),
      toggle_group.toggle_group(
        [
          class("segmented"),
          toggle_group.label("What to search"),
          toggle_group.required(),
          toggle_group.small(),
          toggle_group.value([model.kind]),
          toggle_group.on_change(fn(pressed) {
            case pressed {
              [kind, ..] -> UserPickedKind(kind)
              // Pressing the pressed one again searches again, as before.
              [] -> UserPickedKind(model.kind)
            }
          }),
        ],
        [
          toggle_group.item(value: "contract", label: "Contracts"),
          toggle_group.item(value: "partner", label: "Partners"),
        ],
      ),
    ]),
    case model.results {
      NotAsked ->
        html.p([class("muted")], [
          html.text("Search by meaning: words don't have to match."),
        ])
      Loading -> html.p([class("muted")], [html.text("Searching…")])
      Failed(why) -> failure(why)
      Loaded(r) ->
        kit.panel("Results", [
          html.p([class("muted results-count")], [
            html.text(
              int.to_string(list.length(r.hits))
              <> " results in "
              <> int.to_string(r.took_ms)
              <> " ms",
            ),
          ]),
          stack.stack(
            [class("hit-list"), stack.tight()],
            list.map(r.hits, fn(hit) {
              hit_row(hit, case r.kind {
                "contract" -> Some(following(model, hit.id))
                _ -> None
              })
            }),
          ),
        ])
    },
  ])
}

/// `state` is `None` for a partner, which can't be tracked.
fn hit_row(h: Hit, state: Option(Following)) -> Element(Msg) {
  card.of(html.article, [class("hit")], [
    cluster.cluster([class("hit-top"), cluster.tight()], [
      html.span([class("hit-score num")], [html.text(two(h.score))]),
      ui_meter.meter(
        [
          ui_meter.smooth(),
          class("hit-meter"),
          attribute.aria_label("Similarity"),
        ],
        value: float.clamp(h.score, 0.0, 1.0),
        max: 1.0,
      ),
      html.span([class("spacer")], []),
      case state {
        Some(state) -> track_button(h.id, state)
        None -> element.none()
      },
    ]),
    card.header([], [
      card.title([class("hit-title")], [
        case h.link {
          "" -> html.text(h.title)
          link ->
            html.a([attribute.href(link), attribute.target("_blank")], [
              html.text(h.title),
            ])
        },
      ]),
      html.p([class("muted small")], [html.text(h.meta)]),
    ]),
    html.p([class("small hit-text")], [html.text(h.text)]),
  ])
}

// Numbers

// --- Monitor ----------------------------------------------------------------

/// How often the Monitor tab asks the server for news, in milliseconds.
const poll_ms = 2000

/// How many events the feed keeps on screen.
const feed_length = 200

const sample_queries = [
  "janitorial services", "network cabling", "cybersecurity assessment",
  "HVAC maintenance", "software development support", "fire alarm inspection",
]

const fake_modes = ["healthy", "slow", "flaky", "failing"]

// Effects

@external(javascript, "./client_ffi.mjs", "after")
fn after(ms: Int, callback: fn() -> Nil) -> Nil

@external(javascript, "./client_ffi.mjs", "local_time")
fn local_time(iso: String) -> String

fn tick() -> Effect(Msg) {
  use dispatch <- effect.from
  after(poll_ms, fn() { dispatch(ClockTicked) })
}

fn get_monitor(after_id: Int) -> Effect(Msg) {
  rsvp.get(
    "/api/monitor?after=" <> int.to_string(after_id),
    rsvp.expect_json(monitor_decoder(), ApiReturnedMonitor),
  )
}

/// Press a button on the server; it answers `{"message": "…"}`.
fn act(path: String) -> Effect(Msg) {
  rsvp.post(
    path,
    json.object([]),
    rsvp.expect_json(decode.at(["message"], decode.string), ApiReturnedAction),
  )
}

// Decoders

// Views

fn monitor_view(model: Model) -> Element(Msg) {
  html.div([class("monitor-page")], [
    kit.page_head(
      "Work",
      "Monitor",
      "Whether each part of Vindor is working, what Jev and the vector "
        <> "search have done, and every call as it happens.",
      [],
    ),
    case model.monitor {
      Loaded(m) ->
        stack.stack([class("monitor")], [
          health_panel(m.health),
          actions(model),
          case m.alerts.mail {
            "" -> element.none()
            _ -> alerts_panel(m.alerts)
          },
          jev_panel(m.jev),
          vectors_panel(m.vectors),
          feed(model.events),
        ])
      Failed(e) -> failure(e)
      _ -> html.p([class("muted")], [html.text("Loading…")])
    },
  ])
}

// Health

fn status_words(status: String) -> #(String, String) {
  case status {
    "ok" -> #("✓", "OK")
    "slow" -> #("!", "Slow")
    "fail" -> #("✕", "Failing")
    _ -> #("–", "Off")
  }
}

/// A check's status as a kit badge: glyph and word, in the status's tone.
fn status_badge(status: String) -> Element(Msg) {
  let #(mark, word) = status_words(status)
  kit.badge(
    case status {
      "ok" -> "good"
      "slow" -> "warn"
      "fail" -> "bad"
      _ -> "quiet"
    },
    mark,
    word,
  )
}

fn health_panel(h: Health) -> Element(Msg) {
  let named = fn(status) {
    h.checks
    |> list.filter(fn(c) { c.status == status })
    |> list.map(fn(c) { c.name })
    |> string.join(", ")
  }
  let #(tone, glyph, headline) = case h.status {
    "ok" -> #(
      role.success(),
      icon.check_circled([icon.sized("20px")]),
      "Everything is working",
    )
    "degraded" -> #(
      role.warning(),
      icon.exclamation_triangle([icon.sized("20px")]),
      "Slow: " <> named("slow"),
    )
    _ -> #(
      role.danger(),
      icon.cross_circled([icon.sized("20px")]),
      "Failing: " <> named("fail"),
    )
  }
  panel("Health", [
    stack.stack([], [
      alert.polite([tone, alert.soft(), class("verdict")], [
        alert.indicator(glyph),
        alert.title([], [html.text(headline)]),
      ]),
      html.div([class("checks")], list.map(h.checks, check_row(_, h.fake_mode))),
      html.p([class("muted small")], [
        html.text(
          "Checked every 5 seconds. Each bar is one check, newest on the right: "
          <> "short is OK, medium is slow, tall is failing, a dash is off. "
          <> "The same checks run on demand at /health, which answers 200, "
          <> "or 503 when one is failing.",
        ),
      ]),
    ]),
  ])
}

fn check_row(c: Check, fake_mode: String) -> Element(Msg) {
  html.div([class("hcheck")], [
    html.div([class("check-name")], [html.text(c.name)]),
    html.div([class("check-status")], [status_badge(c.status)]),
    html.div(
      [
        class("beats"),
        attribute.role("img"),
        attribute.aria_label(
          c.name
          <> ": the last "
          <> int.to_string(list.length(c.history))
          <> " checks",
        ),
      ],
      list.map(c.history, fn(b) {
        html.span(
          [
            attribute.classes([#("beat", True), #(b.status, True)]),
            attribute.title(
              local_time(b.at)
              <> " · "
              <> status_words(b.status).1
              <> " · "
              <> ms_text(b.ms),
            ),
          ],
          [],
        )
      }),
    ),
    html.div([class("check-ms num")], [html.text(ms_text(c.ms))]),
    html.div([class("check-detail")], [
      // The buttons come first so they stay put when the detail changes.
      case c.name {
        "fake feature" ->
          case site.readonly() {
            True -> element.none()
            False -> fake_switch(fake_mode)
          }
        _ -> element.none()
      },
      html.span([class("muted")], [html.text(c.detail)]),
    ]),
  ])
}

/// The fake feature is a pretend dependency. These toggles choose how it
/// behaves, so you can watch the health check react.
fn fake_switch(current: String) -> Element(Msg) {
  cluster.cluster([class("fake-switch"), cluster.tight()], [
    html.span([class("muted")], [html.text("Make it:")]),
    toggle_group.toggle_group(
      [
        class("segmented"),
        toggle_group.label("Make the fake feature"),
        toggle_group.required(),
        toggle_group.small(),
        toggle_group.value([current]),
        toggle_group.on_change(fn(pressed) {
          case pressed {
            [mode, ..] -> UserPickedFakeMode(mode)
            [] -> UserPickedFakeMode(current)
          }
        }),
      ],
      list.map(fake_modes, fn(mode) {
        toggle_group.item(value: mode, label: mode)
      }),
    ),
  ])
}

// Buttons

fn actions(model: Model) -> Element(Msg) {
  use <- bool.guard(site.readonly(), element.none())
  cluster.cluster([class("monitor-actions"), cluster.tight()], [
    button.button([button.outline(), event.on_click(UserClickedPing)], [
      html.text("Ping Jev"),
    ]),
    button.button(
      [
        button.outline(),
        event.on_click(UserClickedRunMatches),
        attribute.disabled(model.matches == Loading),
      ],
      [html.text("Run matches")],
    ),
    button.button([button.outline(), event.on_click(UserClickedSampleSearch)], [
      html.text("Run a sample search"),
    ]),
    button.button([button.outline(), event.on_click(UserClickedClearCache)], [
      html.text("Clear Jev cache"),
    ]),
    html.span([class("notice"), attribute.role("status")], [
      html.text(model.notice),
    ]),
  ])
}

// The daily alert

fn alerts_panel(a: Alerts) -> Element(Msg) {
  panel("Daily alert", [
    stack.stack([], [
      html.div([class("tiles")], [
        tile("Open notices", thousands(a.open), case a.ingest {
          Some(ingest) -> "refreshed " <> local_time(ingest.at)
          None -> "sample only: run make pull ingest"
        }),
        tile(
          "Waiting",
          thousands(a.waiting),
          "new since the last alert; Jev judges the "
            <> int.to_string(a.pool)
            <> " closest",
        ),
        tile("Emailed so far", thousands(a.emailed), "never sent twice"),
        tile("Tracked", int.to_string(a.tracked), "reminded at 7 and 2 days"),
      ]),
      html.p([class("small")], [
        html.text(case a.live {
          True -> "Mail is live: the alert goes to " <> a.to <> "."
          False ->
            "Mail is a "
            <> a.mail
            <> ". The email is written to data/last-alert.html instead of sent."
        }),
        html.text(
          " It keeps notices that are not a pass and rank "
          <> two(a.min_rank)
          <> " or higher, the best "
          <> int.to_string(a.max_items)
          <> ".",
        ),
      ]),
      cluster.cluster([cluster.tight()], [
        case site.readonly() {
          True -> element.none()
          False ->
            button.button(
              [button.outline(), event.on_click(UserClickedSendAlert)],
              [
                html.text(case a.live {
                  True -> "Send alert now"
                  False -> "Run the alert now (dry run)"
                }),
              ],
            )
        },
        button.link(
          [
            button.ghost(),
            attribute.href("/alert/preview"),
            attribute.target("_blank"),
          ],
          [html.text("Preview the email")],
        ),
      ]),
      case a.ingest {
        Some(Ingest(ok: False, summary:, ..)) ->
          alert.polite([role.danger()], [
            alert.indicator(icon.cross_circled([])),
            alert.content([], [html.text("Last ingest: " <> summary)]),
          ])
        _ -> element.none()
      },
      case a.last {
        [] ->
          html.p([class("muted small")], [
            html.text("No alert has run yet."),
          ])
        runs ->
          table.scroll([attribute.aria_label("The last alerts")], [
            table.table([table.compact(), class("runs")], [
              table.head([], [
                table.row([], [
                  table.header([], [html.text("Ran")]),
                  table.header([], [html.text("Status")]),
                  table.header([], [html.text("Email")]),
                ]),
              ]),
              table.body(
                [],
                list.map(runs, fn(run) {
                  table.row([], [
                    table.cell([class("muted num")], [
                      html.text(local_time(run.at)),
                    ]),
                    table.cell([], [
                      kit.badge(
                        case run.status {
                          "failed" -> "bad"
                          "sent" -> "good"
                          _ -> "quiet"
                        },
                        "",
                        run.status,
                      ),
                    ]),
                    table.cell([], [
                      html.text(case run.subject {
                        "" -> run.detail
                        subject -> subject
                      }),
                      case run.status, run.detail {
                        "failed", detail if detail != "" ->
                          html.span([class("muted")], [
                            html.text(" · " <> detail),
                          ])
                        _, _ -> element.none()
                      },
                    ]),
                  ])
                }),
              ),
            ]),
          ])
      },
    ]),
  ])
}

// Jev

fn jev_panel(j: JevStats) -> Element(Msg) {
  panel("Jev", [
    stack.stack([], [
      html.div([class("tiles")], [
        tile(
          "State",
          case j.state {
            "live" -> "Live"
            _ -> "Off"
          },
          case j.state, j.answered_by {
            "live", "" -> "key set, no answers yet"
            "live", model -> "answered by " <> model
            _, _ -> "no key, or today's limit is reached: matches use the rules"
          },
        ),
        tile(
          "Calls",
          compact(j.calls),
          int.to_string(j.live)
            <> " live · "
            <> int.to_string(j.cached)
            <> " cached · "
            <> int.to_string(j.failed)
            <> " failed",
        ),
        tile(
          "Cache hit rate",
          case j.live + j.cached {
            0 -> "–"
            _ -> pct(j.hit_rate)
          },
          compact(j.cache_rows) <> " answers stored",
        ),
        tile(
          "Input tokens paid for",
          compact(j.tokens_spent),
          money(j.cost_usd)
            <> " · "
            <> compact(j.tokens_saved)
            <> " saved by cache",
        ),
        tile(
          "Median live call",
          case j.live {
            0 -> "–"
            _ -> ms_text(j.p50)
          },
          case j.live {
            0 -> "no live calls yet"
            _ -> "95 in 100 under " <> ms_text(j.p95)
          },
        ),
      ]),
      case j.last_error {
        Some(LastError(at:, summary:, current: True)) ->
          alert.polite([role.danger()], [
            alert.indicator(icon.cross_circled([])),
            alert.content([], [
              html.text(
                "Last call failed at " <> local_time(at) <> ". " <> summary,
              ),
            ]),
          ])
        Some(LastError(at:, summary:, current: False)) ->
          html.p([class("muted small")], [
            html.text(
              "A call failed at "
              <> local_time(at)
              <> "; calls since then worked. "
              <> summary,
            ),
          ])
        None -> element.none()
      },
      chart(
        "Time of each live call, last "
          <> int.to_string(list.length(j.latencies)),
        "No live calls yet. Press Ping Jev.",
        j.latencies,
      ),
      case j.last_run {
        Some(run) -> last_run(run)
        None ->
          html.p([class("muted small")], [
            html.text("No match run yet. Press Run matches."),
          ])
      },
    ]),
  ])
}

fn last_run(run: Run) -> Element(Msg) {
  let parts = [
    #("prime", "Bid as prime", run.prime),
    #("team", "Team up", run.team),
    #("pass", "Pass", run.pass),
  ]
  let of_total = " of " <> int.to_string(run.contracts)
  stack.stack([stack.tight(), class("run")], [
    html.div([class("chart-title")], [
      html.text(
        "Last match run, "
        <> local_time(run.at)
        <> ": "
        <> int.to_string(run.contracts)
        <> " contracts for "
        <> run.business
        <> " in "
        <> ms_text(run.ms),
      ),
    ]),
    html.div(
      [
        class("segbar"),
        attribute.role("img"),
        attribute.aria_label(
          parts
          |> list.map(fn(p) { p.1 <> " " <> int.to_string(p.2) })
          |> string.join(", "),
        ),
      ],
      parts
        |> list.filter(fn(p) { p.2 > 0 })
        |> list.map(fn(p) {
          html.div(
            [
              class("seg"),
              route_role(p.0),
              attribute.style("flex-grow", int.to_string(p.2)),
              attribute.title(p.1 <> ": " <> int.to_string(p.2) <> of_total),
            ],
            [html.text(int.to_string(p.2))],
          )
        }),
    ),
    cluster.cluster(
      [class("run-legend"), cluster.tight()],
      list.map(parts, fn(p) {
        html.span([class("run-key")], [
          html.span([class("run-swatch"), route_role(p.0)], []),
          html.text(case p.2 {
            // A part at zero draws no block, so its number goes here.
            0 -> p.1 <> " 0"
            _ -> p.1
          }),
        ])
      }),
    ),
    html.p([class("muted small")], [
      html.text(case run.by_jev {
        0 -> "The rules decided all of them; Jev was not asked."
        _ ->
          "Jev decided "
          <> int.to_string(run.by_jev)
          <> ", the rules "
          <> int.to_string(run.by_rules)
          <> ". Jev and the rules chose the same route for "
          <> int.to_string(run.agree)
          <> " of "
          <> int.to_string(run.by_jev)
          <> "."
      }),
    ]),
  ])
}

// Vector database

fn vectors_panel(v: VectorStats) -> Element(Msg) {
  let problems = v.stale + v.zero + v.missing
  panel("Vector database", [
    stack.stack([], [
      html.div([class("tiles")], [
        tile(
          "Vectors",
          compact(v.contract + v.partner),
          int.to_string(v.contract)
            <> " contracts · "
            <> int.to_string(v.partner)
            <> " partners",
        ),
        tile("Dimensions", int.to_string(v.dims), v.recipe),
        tile("Database file", bytes(v.db_bytes), "SQLite, all tables"),
        tile("Searches", compact(v.searches), case v.searches {
          0 -> "none yet"
          _ ->
            "median "
            <> ms_text(v.p50)
            <> " · 95 in 100 under "
            <> ms_text(v.p95)
        }),
        tile(
          "Problems",
          int.to_string(problems),
          int.to_string(v.missing)
            <> " missing · "
            <> int.to_string(v.zero)
            <> " all zeros · "
            <> int.to_string(v.stale)
            <> " old recipe",
        ),
      ]),
      chart(
        "Time of each search, last " <> int.to_string(list.length(v.latencies)),
        "No searches yet. Press Run a sample search.",
        v.latencies,
      ),
      case v.last_embed {
        Some(#(at, summary)) ->
          html.p([class("muted small")], [
            html.text(
              "Last embedding run, " <> local_time(at) <> ": " <> summary,
            ),
          ])
        None -> element.none()
      },
    ]),
  ])
}

// Column chart: one thin column per call, oldest on the left.

const svg_ns = "http://www.w3.org/2000/svg"

fn svg(
  tag: String,
  attrs: List(#(String, String)),
  children: List(Element(Msg)),
) -> Element(Msg) {
  element.namespaced(
    svg_ns,
    tag,
    list.map(attrs, fn(a) { attribute.attribute(a.0, a.1) }),
    children,
  )
}

/// The smallest of 10, 20, 50, 100, 200, 500… that is at least `n`.
fn nice_ceiling(n: Int, step: Int) -> Int {
  case n <= step, n <= step * 2, n <= step * 5 {
    True, _, _ -> step
    _, True, _ -> step * 2
    _, _, True -> step * 5
    _, _, _ -> nice_ceiling(n, step * 10)
  }
}

fn chart(title: String, empty: String, values: List(Int)) -> Element(Msg) {
  // Geometry, in SVG units. 40 slots of 14: a 12-wide column and a 2 gap.
  let left = 52.0
  let slot = 14.0
  let bar = 12.0
  let top_y = 10.0
  let base_y = 110.0
  let width = left +. 40.0 *. slot
  let top = nice_ceiling(list.fold(values, 1, int.max), 10)
  let y = fn(value: Int) {
    base_y -. int.to_float(value) /. int.to_float(top) *. { base_y -. top_y }
  }
  let f = float.to_string
  let gridline = fn(value: Int, label: String) {
    [
      svg(
        "line",
        [
          #("class", "grid"),
          #("x1", f(left)),
          #("x2", f(width)),
          #("y1", f(y(value))),
          #("y2", f(y(value))),
        ],
        [],
      ),
      svg(
        "text",
        [
          #("class", "tick"),
          #("x", f(left -. 8.0)),
          #("y", f(y(value))),
          #("text-anchor", "end"),
          #("dominant-baseline", "middle"),
        ],
        [html.text(label)],
      ),
    ]
  }
  let column = fn(value: Int, index: Int) {
    let x = left +. int.to_float(index) *. slot
    // At least 2 units tall, so a 0 ms call is still a visible mark.
    let cap = float.min(y(value), base_y -. 2.0)
    let r = float.min(4.0, base_y -. cap)
    let path =
      "M"
      <> f(x)
      <> ","
      <> f(base_y)
      <> " V"
      <> f(cap +. r)
      <> " Q"
      <> f(x)
      <> ","
      <> f(cap)
      <> " "
      <> f(x +. r)
      <> ","
      <> f(cap)
      <> " H"
      <> f(x +. bar -. r)
      <> " Q"
      <> f(x +. bar)
      <> ","
      <> f(cap)
      <> " "
      <> f(x +. bar)
      <> ","
      <> f(cap +. r)
      <> " V"
      <> f(base_y)
      <> " Z"
    svg("g", [#("class", "col")], [
      svg("title", [], [html.text(ms_text(value))]),
      // The hover target is the whole slot, not just the column.
      svg(
        "rect",
        [
          #("class", "hit"),
          #("x", f(x -. 1.0)),
          #("y", f(top_y)),
          #("width", f(slot)),
          #("height", f(base_y -. top_y)),
        ],
        [],
      ),
      svg("path", [#("class", "colmark"), #("d", path)], []),
    ])
  }
  html.div([class("chart")], [
    html.div([class("chart-title")], [html.text(title)]),
    case values {
      [] -> html.p([class("muted small")], [html.text(empty)])
      _ ->
        svg(
          "svg",
          [
            #("viewBox", "0 0 " <> f(width) <> " 120"),
            #("role", "img"),
            #(
              "aria-label",
              title
                <> ". Slowest "
                <> ms_text(list.fold(values, 0, int.max))
                <> ".",
            ),
          ],
          list.flatten([
            gridline(top, ms_text(top)),
            gridline(top / 2, ms_text(top / 2)),
            gridline(0, "0"),
            list.index_map(values, column),
          ]),
        )
    },
  ])
}

// Feed

fn feed(events: List(Event)) -> Element(Msg) {
  panel("Live feed", [
    case events {
      [] -> html.p([class("muted small")], [html.text("Nothing yet.")])
      _ ->
        keyed.ul(
          [class("feed")],
          list.map(events, fn(e) { #(int.to_string(e.id), feed_row(e)) }),
        )
    },
  ])
}

fn feed_row(e: Event) -> Element(Msg) {
  html.li([attribute.classes([#("feed-row", True), #("failed", !e.ok)])], [
    html.span([class("feed-time num")], [html.text(local_time(e.at))]),
    html.span([class("feed-kind")], [
      html.text(case e.kind {
        "jev" -> "Jev"
        "search" -> "Search"
        "matches" -> "Matches"
        "embed" -> "Embed"
        "boot" -> "Start"
        "health" -> "Health"
        other -> other
      }),
    ]),
    html.span([class("feed-what")], [
      case e.ok {
        True -> element.none()
        False ->
          html.span([class("feed-fail")], [
            icon.labelled(icon.cross_circled, "Failed", []),
          ])
      },
      html.text(e.summary),
    ]),
    html.span([class("feed-num num")], [
      html.text(case e.kind, e.cached {
        "jev", True -> "cached"
        "boot", _ -> ""
        "health", _ if e.ms == 0 -> ""
        _, _ -> ms_text(e.ms)
      }),
    ]),
    html.span([class("feed-num num")], [
      html.text(case e.kind, e.ok {
        "jev", True -> thousands(e.tokens) <> " tok"
        _, _ -> ""
      }),
    ]),
  ])
}

// Numbers as text

/// Jev is cheap, so show hundredths of a cent: 0.00097 -> "$0.00097".
fn money(usd: Float) -> String {
  let units = float.round(usd *. 100_000.0)
  "$"
  <> int.to_string(units / 100_000)
  <> "."
  <> string.pad_start(int.to_string(units % 100_000), 5, "0")
}

// --- the numbers behind a card ----------------------------------------------

/// Two answers this close together are a close call.
const close_call_gap = 0.2

fn evidence_view(m: Match) -> Element(Msg) {
  let e = m.evidence
  stack.stack([class("evidence")], [
    eyebrow.eyebrow([], [html.text("The numbers")]),
    case e.questions {
      [] ->
        html.p([class("muted small")], [
          html.text(
            "The rules decided this card, not Jev, so there are no "
            <> "probabilities to show.",
          ),
        ])
      questions -> stack.stack([], list.map(questions, question_view))
    },
    rank_table(m),
    stack.stack([stack.packed()], [
      html.p([class("muted small")], [
        html.text(
          "Vector search: similarity "
          <> two(m.similarity)
          <> case e.boost >. 0.0 {
            True ->
              " + "
              <> two(e.boost)
              <> " for a matching NAICS code = "
              <> two(m.similarity +. e.boost)
            False -> ", no NAICS boost"
          }
          <> case e.position {
            0 -> "."
            n ->
              ". "
              <> ordinal(n)
              <> " closest of "
              <> int.to_string(e.pool)
              <> " contracts before Jev read it."
          },
        ),
      ]),
      case e.tokens {
        0 -> element.none()
        tokens ->
          html.p([class("muted small")], [
            html.text(
              m.source_detail
              <> " read "
              <> thousands(tokens)
              <> " input tokens for this card, about "
              <> money(int.to_float(tokens) *. 0.042 /. 1_000_000.0)
              <> ".",
            ),
          ])
      },
    ]),
  ])
}

/// One question Jev answered: a row per answer with the probability Jev gave
/// it. The rows use ui_system's probability list, built here rather than with
/// `probability.probability`, which normalises the scores and picks the
/// largest: these show Jev's numbers as they came, and the server marks which
/// row is Jev's answer. That row wears the accent.
fn question_view(q: Question) -> Element(Msg) {
  let gap = case
    list.sort(q.rows, fn(a, b) { float.compare(b.probability, a.probability) })
  {
    [first, second, ..] -> first.probability -. second.probability
    _ -> 1.0
  }
  stack.stack([stack.tight(), class("question")], [
    cluster.cluster([class("q-head"), cluster.tight()], [
      html.strong([], [html.text(q.title)]),
      case q.score {
        Some(#(value, top)) ->
          html.span([class("muted")], [
            html.text(
              "average level " <> two(value) <> " of " <> int.to_string(top),
            ),
          ])
        None -> element.none()
      },
      case q.confidence {
        Some(confidence) ->
          html.span([class("muted")], [
            html.text("Jev's confidence " <> pct(confidence)),
          ])
        None -> element.none()
      },
      case gap <. close_call_gap {
        True -> kit.badge("warn", "!", "Close call")
        False -> element.none()
      },
    ]),
    html.ul(
      [class("ui-probability jev-rows")],
      list.map(q.rows, fn(row) {
        html.li(
          [
            attribute.classes([
              #("ui-probability-row", True),
              #("ui-probability-winner", row.chosen),
            ]),
            attribute.style(
              "--_p",
              float.to_string(float.clamp(row.probability, 0.0, 1.0)),
            ),
          ],
          [
            html.span([class("ui-probability-label")], [
              html.span([class("jev-row-name")], [html.text(row.label)]),
              case row.text {
                "" -> element.none()
                text -> html.span([class("muted")], [html.text(" " <> text)])
              },
              case row.chosen, q.kind {
                True, "score" ->
                  html.span([class("jev-row-tag")], [html.text("most likely")])
                True, _ ->
                  html.span([class("jev-row-tag")], [html.text("Jev's answer")])
                False, _ -> element.none()
              },
            ]),
            html.span(
              [
                class("ui-probability-track"),
                attribute.attribute("aria-hidden", "true"),
              ],
              [html.span([class("ui-probability-fill")], [])],
            ),
            html.span([class("ui-probability-pct")], [
              html.text(pct(row.probability)),
            ]),
          ],
        )
      }),
    ),
  ])
}

/// The rank, worked out in the open: weight × value for each part.
fn rank_table(m: Match) -> Element(Msg) {
  let e = m.evidence
  let sum = list.fold(e.terms, 0.0, fn(total, t) { total +. t.points })
  let num = fn(text: String) {
    table.cell([table.numeric()], [html.text(text)])
  }
  let total_row = fn(label: String, value: Float) {
    table.row([class("rank-total")], [
      table.row_header([], [html.text(label)]),
      num(""),
      num(""),
      num(two(value)),
    ])
  }
  stack.stack([stack.tight(), class("question")], [
    cluster.cluster([class("q-head"), cluster.tight()], [
      html.strong([], [html.text("Rank " <> pct(m.rank))]),
      html.span([class("muted")], [
        html.text("our weights, not Jev's: weight × value = points"),
      ]),
    ]),
    table.scroll([class("rank-scroll"), attribute.aria_label("Rank")], [
      table.table([table.compact(), class("rank")], [
        table.head([], [
          table.row([], [
            table.header([], [html.text("Part")]),
            table.header([table.numeric()], [html.text("Weight")]),
            table.header([table.numeric()], [html.text("Value")]),
            table.header([table.numeric()], [html.text("Points")]),
          ]),
        ]),
        table.body(
          [],
          list.flatten([
            list.map(e.terms, fn(t) {
              table.row([], [
                table.row_header([], [html.text(t.name)]),
                num(two(t.weight)),
                num(two(t.value)),
                num(two(t.points)),
              ])
            }),
            [total_row("Sum", sum)],
            case e.pass_factor <. 1.0 {
              True -> [
                total_row(
                  "× " <> two(e.pass_factor) <> " because the route is pass",
                  m.rank,
                ),
              ]
              False -> []
            },
          ]),
        ),
      ]),
    ]),
  ])
}
