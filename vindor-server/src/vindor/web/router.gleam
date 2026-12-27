//// HTTP: the JSON API under /api, the Lustre client everywhere else.
////
//// GET  /api/status                      what's loaded, and whether Jev is live
//// GET  /api/profile, PUT /api/profile   the business the matches are for
//// GET  /api/matches?limit=12            contracts ranked by Jev
//// POST /api/look                        how a description fits the closest notices (no Jev, stored nowhere)
//// POST /api/look/companies              companies on public record for that work
//// POST /api/matches?limit=12            the same, for a profile in the body (stored nowhere)
//// GET  /api/search?q=…&kind=contract    vector search (kind: contract | partner)
//// GET  /api/monitor?after=N             the Monitor tab: stats and new events
//// GET  /api/pursuits                    every tracked notice with its stage
//// GET  /api/pursuits/<id>               one pursuit: facts, history, readings
//// POST /api/pursuits/<id>               start tracking (saves the first reading)
//// PUT  /api/pursuits/<id>               {"stage": …} or the facts
//// POST /api/pursuits/<id>/notes         {"text": …}
//// DELETE /api/pursuits/<id>             stop tracking (only at Tracking)
//// GET  /api/pursuits/<id>/guide?at=N    the next step and checklist right after event N
//// POST /api/pursuits/<id>/guide         read the notice for the checklist (Jev, or the rules)
//// POST /api/pursuits/<id>/checklist     {"item": …, "done": true} tick an item
//// POST /api/jev/ping                    one uncached question, to test the key
//// POST /api/jev/cache/clear             forget Jev's cached answers
//// POST /api/fake/<mode>                 set the fake feature: healthy | slow | flaky | failing
//// GET  /health                          run every health check now: 200, or 503 if one fails
//// GET  /                                the overview page; 303 to /matches when signed in
//// GET  /find                            the first-timer finder, as a plain page
//// GET  /build, /build/:slug             the build wall: see `vindor/web/build`
//// POST /build/:slug/{join,leave,links,updates}   a member's build records
//// GET  /notices/:id                     a notice: why a first-timer has a shot, who is going for it
//// POST, DELETE /api/going/:did/:rkey/interest   raise a hand on another
////                                       member's post, or withdraw: see `vindor/atproto/interest`
//// GET  /api/notices/:id/teams, GET /api/me/teams   teams forming on a notice,
////                                       or the ones you lead or are listed on
//// GET  /api/notifications?limit=50     interest in your posts, team invites and
////                                       confirmations: see `vindor/atproto/notifications`
//// POST /api/notices/:id/teams           form a team on a notice
//// PUT, DELETE /api/teams/:did/:rkey     change or delete a team (author only)
//// POST, DELETE /api/teams/:did/:rkey/membership   accept your place on a
////                                       team, or leave it: see `vindor/atproto/team`
//// GET  /trades/:code                    one industry's notices open to small businesses
//// GET  /docs, /docs/<slug>              the docs: see `vindor/docs` (/docs/tests stays the app's)
//// GET  /robots.txt, /sitemap.xml, /sitemaps/*   for search engines
//// GET  /xrpc/io.vindor.breakin.findNotices      the finder, for other programs
//// GET  /xrpc/io.vindor.gov.*          the contract graph's queries: see `vindor/graph/http`
//// GET  /company/:uei                    a company, as public contract records show it
//// GET  /vectors/<kind>.jsonl             the vectors searched over, to download and check
//// GET  /notice/:id, /trade/:code, /for-you, /join, and / on a find.* host
////                                       the old site's addresses: 301 to where they live now
//// GET  /api/stats/…                     the Stats screens: see `vindor/stats/api`
//// GET  /api/alternatives                the open-alternatives feed, with each company's live awards
//// GET  /api/alternatives/news          what is new on the entries the signed-in member
////                                       follows: see `vindor/alternatives/news`
//// GET  /api/alternatives/<id>           one entry of it: see `vindor/alternatives`
//// POST, DELETE /api/alternatives/<id>/follow   follow it, or stop: see `vindor/atproto/follow`
//// POST, DELETE /api/alternatives/<id>/team     offer to team up on it, or withdraw the offer
//// GET  /api/open-candidates?agency=&entry=&signal=&limit=&offset=   live federal software
////                                       contracts the public could build in the open: see `vindor/candidates`
//// GET  /api/sf-contracts?department=&signal=&limit=&offset=   live San Francisco city
////                                       software contracts: see `vindor/sf_contracts`
//// POST /api/stats/verdict/<id>/<answer> an answer about names that match
//// GET or POST /unsubscribe/<token>      an email's unsubscribe link: see `vindor/web/unsubscribe`
//// /oauth/…, GET /api/me, POST /api/me/profile, GET /api/records, GET /api/members
////                                       atproto sign-in and records: see `vindor/atproto/account`
////                                       (POST /api/me/profile publishes the profile in its body,
////                                       or the saved one when the body is `{}`)
//// GET, POST /api/company                your company as a record in your own account:
////                                       see `vindor/atproto/company`
////
//// With `readonly` (VINDOR_READONLY=1, the public site) an `/api` request
//// other than GET is refused with 403 before it reaches its handler, and
//// the page tells the client to hide the buttons that would send one. The
//// one exception is a signed-in member, who may save and publish their own
//// profile: see `Viewer`.

import gleam/bool
import gleam/dynamic/decode
import gleam/float
import gleam/http
import gleam/http/request
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import pog
import simplifile
import sqlight
import vindor/alerts/alert
import vindor/alerts/mailer
import vindor/alternatives
import vindor/alternatives/news
import vindor/atproto/account as atproto
import vindor/atproto/company
import vindor/atproto/follow
import vindor/atproto/going
import vindor/atproto/interest
import vindor/atproto/notifications
import vindor/atproto/team
import vindor/candidates
import vindor/db
import vindor/docs
import vindor/embed/model2vec.{type Model}
import vindor/embed/vectors
import vindor/finder/http as finder_http
import vindor/finder/sources
import vindor/graph
import vindor/graph/http as graph_http
import vindor/graph/published
import vindor/matching/jev
import vindor/matching/look
import vindor/matching/matcher
import vindor/matching/members
import vindor/ops/health
import vindor/ops/monitor
import vindor/pursuit
import vindor/sf_contracts
import vindor/stats/api as stats_api
import vindor/web/build
import vindor/web/landing
import vindor/web/portal_moved
import vindor/web/unsubscribe
import vindor_core/api/alternatives as alternatives_api
import vindor_core/api/company as company_api
import vindor_core/api/look as look_api
import vindor_core/api/open_candidates as open_candidates_api
import vindor_core/api/pursuit as pursuit_api
import vindor_core/api/sf_contracts as sf_contracts_api
import vindor_core/candidates as core_candidates
import vindor_core/clock
import wisp.{type Request, type Response}

pub type Context {
  Context(
    db_path: String,
    static: String,
    assets: String,
    model: Model,
    jev_key: fn() -> Option(String),
    /// The public copy: refuse every write under /api, except a signed-in
    /// member's to their own profile and their own posts.
    readonly: Bool,
    /// The outreach sender's Postgres, for unsubscribe links.
    outreach: Option(pog.Connection),
    /// atproto sign-in. None where it is off (`config.signin`).
    atproto: Option(atproto.Auth),
    /// How to write to a member's own server: `going.pds`, or a stand-in
    /// in a test.
    pds: fn(atproto.Auth) -> going.Pds,
    /// Where the contract graph file is (`vindor/graph`). It need not exist.
    graph: String,
  )
}

/// Who is asking.
pub type Viewer {
  /// A copy on your own computer. One profile, and every write is yours.
  Owner
  /// The public copy, signed in. Their own profile, and no other write.
  Member(did: String, handle: String)
  /// The public copy, not signed in. The sample profile, and no write.
  Visitor
}

fn viewer(req: Request, conn: sqlight.Connection, ctx: Context) -> Viewer {
  case ctx.readonly {
    False -> Owner
    True ->
      case option.then(ctx.atproto, atproto.current(req, conn, _)) {
        option.Some(session) -> Member(did: session.did, handle: session.handle)
        option.None -> Visitor
      }
  }
}

/// The profile a viewer's matches are for, and whether it is their own. A
/// visitor, a member who has not saved one yet, and an owner who has not
/// edited theirs all get the sample.
fn profile_of(
  conn: sqlight.Connection,
  who: Viewer,
) -> Result(#(db.Profile, Bool), Nil) {
  let sample = fn() { db.profile(conn) |> result.map(fn(p) { #(p, False) }) }
  case who {
    Owner ->
      db.profile(conn) |> result.map(fn(p) { #(p, p.did == db.local_did) })
    Member(did:, ..) ->
      db.member_profile(conn, did)
      |> result.map(fn(p) { #(p, True) })
      |> result.lazy_or(sample)
    Visitor -> sample()
  }
}

/// The profile a viewer may publish to their repo, or why not. The sample
/// is never published: it would put a made-up business on a real account.
fn publishable(
  conn: sqlight.Connection,
  who: Viewer,
) -> Result(db.Profile, String) {
  case who, profile_of(conn, who) {
    Visitor, _ -> Error("Sign in first.")
    _, Ok(#(p, True)) -> Ok(p)
    _, _ ->
      Error(
        "This is still the sample profile. Save your own first, then publish it.",
      )
  }
}

/// The profile a member publishes: the one in the body when it is one (on
/// the public copy it lives in their browser), else the one they saved.
/// Only a member's body is read, so a visitor is still refused with 401.
fn to_publish(
  req: Request,
  conn: sqlight.Connection,
  who: Viewer,
  next: fn(Result(db.Profile, String)) -> Response,
) -> Response {
  case who {
    Member(did:, ..) -> {
      use body <- wisp.require_json(req)
      case decode.run(body, db.partner_decoder()) {
        Ok(p) -> next(Ok(db.Partner(..clean_profile(p), did:)))
        Error(_) -> next(publishable(conn, who))
      }
    }
    Owner | Visitor -> next(publishable(conn, who))
  }
}

pub fn handle(req: Request, ctx: Context) -> Response {
  use <- wisp.log_request(req)
  use <- wisp.rescue_crashes
  use req <- wisp.handle_head(req)
  use <- moved(req)
  use <- wisp.serve_static(req, under: "/assets", from: ctx.assets)
  use <- wisp.serve_static(req, under: "/", from: ctx.static)
  use <- arrivals(req, ctx)
  case wisp.path_segments(req) {
    ["unsubscribe", token] -> unsubscribe_link(req, token, ctx)
    ["oauth", ..rest] ->
      case ctx.atproto {
        option.Some(auth) -> {
          use conn <- sqlight.with_connection(ctx.db_path)
          atproto.oauth_routes(req, rest, conn, auth)
        }
        option.None -> wisp.not_found()
      }
    ["api", "open-candidates"] -> open_candidates(req, ctx)
    ["api", "sf-contracts"] -> sf_contracts_route(req, ctx)
    ["api", ..rest] if ctx.readonly && req.method != http.Get ->
      public_write(req, rest, ctx)
    ["health"] -> health_now(ctx)
    ["build"] -> {
      use conn <- sqlight.with_connection(ctx.db_path)
      build.wall_page(req, conn, ctx.atproto)
    }
    ["build", slug] -> {
      use conn <- sqlight.with_connection(ctx.db_path)
      build.project_page(req, conn, ctx.atproto, slug)
    }
    ["build", slug, action] if req.method == http.Post ->
      case ctx.atproto {
        option.Some(auth) -> {
          use conn <- sqlight.with_connection(ctx.db_path)
          let pds = ctx.pds(auth)
          case action {
            "join" -> build.join(req, conn, auth, pds, slug)
            "leave" -> build.leave(req, conn, auth, pds, slug)
            "links" -> build.add_link(req, conn, auth, pds, slug)
            "updates" -> build.add_update(req, conn, auth, pds, slug)
            _ -> wisp.not_found()
          }
        }
        option.None -> wisp.not_found()
      }
    ["notices", id] -> {
      use conn <- sqlight.with_connection(ctx.db_path)
      finder_http.notice_page(req, conn, ctx.model, ctx.graph, id)
    }
    ["find"] -> {
      use conn <- sqlight.with_connection(ctx.db_path)
      finder_http.find_page(req, conn, ctx.model)
    }
    ["trades", code] -> {
      use conn <- sqlight.with_connection(ctx.db_path)
      finder_http.trade_page(req, conn, code)
    }
    ["docs"] -> docs.index_response(finder_http.site(req))
    ["docs", "tests"] -> index(ctx)
    ["docs", slug] -> docs.page_response(finder_http.site(req), slug)
    ["company", uei] -> {
      use conn <- sqlight.with_connection(ctx.db_path)
      graph_http.company_page(conn, ctx.model, ctx.graph, uei)
    }
    ["vectors", file] -> {
      use conn <- sqlight.with_connection(ctx.db_path)
      published.respond(req, conn, ctx.graph, file)
    }
    ["robots.txt"] | ["sitemap.xml"] | ["sitemaps", _] -> {
      use conn <- sqlight.with_connection(ctx.db_path)
      finder_http.seo(req, wisp.path_segments(req), conn)
      |> result.lazy_unwrap(wisp.not_found)
    }
    ["xrpc", method] -> {
      use conn <- sqlight.with_connection(ctx.db_path)
      finder_http.handle(req, method, conn, ctx.model, ctx.graph)
    }
    [] if req.method == http.Get -> home(req, ctx)
    ["alert", "preview"] -> alert_preview(ctx)
    ["api", "stats", ..rest] -> stats_api.handle(req, rest)
    ["api", "alternatives", ..rest] -> open_alternatives(req, rest, ctx)
    ["api", ..rest] -> api(req, rest, ctx)
    _ -> index(ctx)
  }
}

/// An address of the old site (find.vindor.io) answers with where the same
/// thing lives now, so links people saved and search engines hold still work.
///
/// The same for addresses of the old Rails portal (`vindor/web/portal_moved`).
fn moved(req: Request, next: fn() -> Response) -> Response {
  case req.method, finder_http.moved(req) {
    http.Get, option.Some(to) -> redirect(to)
    _, _ ->
      case portal_moved.answer(req.method, wisp.path_segments(req)) {
        option.Some(portal_moved.MovedTo(to)) -> redirect(to)
        option.Some(portal_moved.Gone) ->
          wisp.response(410) |> wisp.string_body("Gone")
        option.None -> next()
      }
  }
}

fn redirect(to: String) -> Response {
  wisp.response(301)
  |> wisp.set_header("location", to)
  |> wisp.string_body("Moved to " <> to)
}

/// Links we post carry `?from=reddit` and the like. Count the arrival on a
/// page, and remember the first source a visitor came from until they sign
/// in (`vindor/finder/sources`). Counting is best effort: a failed count
/// never fails the page.
fn arrivals(req: Request, ctx: Context, next: fn() -> Response) -> Response {
  let response = next()
  let page = case wisp.path_segments(req) {
    []
    | ["find"]
    | ["notices", _]
    | ["trades", _]
    | ["build"]
    | ["build", _]
    | ["docs"]
    | ["docs", _] -> True
    _ -> False
  }
  let tagged =
    list.key_find(wisp.get_query(req), "from") |> result.try(sources.clean)
  case tagged, req.method, page && response.status == 200 {
    Ok(source), http.Get, True -> {
      let _ = {
        use conn <- sqlight.with_connection(ctx.db_path)
        sources.record_landing(conn, source, clock.today())
      }
      case wisp.get_cookie(req, sources.cookie, wisp.PlainText) {
        Ok(_) -> response
        Error(_) ->
          // A reply that sets a cookie is one visitor's, not a cache's.
          response
          |> wisp.set_header("cache-control", "private, max-age=0")
          |> wisp.set_cookie(
            req,
            sources.cookie,
            source,
            wisp.PlainText,
            sources.cookie_age,
          )
      }
    }
    _, _, _ -> response
  }
}

/// A write on the public copy. Matching a sent profile gets through for
/// anyone; the member writes (profile, going, follow, team) only when
/// sign-in is set up, to handlers that then ask who is signed in. All must
/// come from this site's own pages.
fn public_write(req: Request, path: List(String), ctx: Context) -> Response {
  let members = case req.method, path {
    http.Put, ["profile"]
    | http.Post, ["me", "profile"]
    | http.Delete, ["profile"]
    -> True
    http.Post, ["company"] -> True
    http.Post, ["notices", _, "going"] | http.Delete, ["notices", _, "going"] ->
      True
    http.Post, ["going", _, _, "interest"]
    | http.Delete, ["going", _, _, "interest"]
    -> True
    http.Post, ["notices", _, "teams"] -> True
    http.Put, ["teams", _, _] | http.Delete, ["teams", _, _] -> True
    http.Post, ["teams", _, _, "membership"]
    | http.Delete, ["teams", _, _, "membership"]
    -> True
    http.Post, ["alternatives", _, "follow"]
    | http.Delete, ["alternatives", _, "follow"]
    | http.Post, ["alternatives", _, "team"]
    | http.Delete, ["alternatives", _, "team"]
    -> True
    _, _ -> False
  }
  // Matching a profile the page sends needs no account and stores nothing.
  let anyone = case req.method, path {
    http.Post, ["matches"] -> True
    http.Post, ["look"] | http.Post, ["look", "companies"] -> True
    _, _ -> False
  }
  case anyone || { members && option.is_some(ctx.atproto) }, same_origin(req) {
    True, True -> api(req, path, ctx)
    True, False -> {
      drain(req)
      error(403, "that request came from another site")
    }
    False, _ -> {
      drain(req)
      error(403, "read-only: this copy of Vindor takes no changes")
    }
  }
}

/// A browser names the page a write came from in `Origin`. When it does,
/// that page must be on the host this request was sent to. The session
/// cookie is SameSite=Lax as well; this is the second lock.
pub fn same_origin(req: Request) -> Bool {
  case request.get_header(req, "origin") {
    Error(Nil) -> True
    Ok(origin) -> {
      let authority = case string.split_once(origin, "://") {
        Ok(#(_, rest)) -> rest
        Error(Nil) -> origin
      }
      let hosts =
        ["host", "x-forwarded-host"]
        |> list.filter_map(request.get_header(req, _))
      list.contains([req.host, ..hosts], authority)
    }
  }
}

fn unsubscribe_link(req: Request, token: String, ctx: Context) -> Response {
  case req.method {
    http.Get | http.Post -> {
      drain(req)
      let local = {
        use conn <- sqlight.with_connection(ctx.db_path)
        unsubscribe.unsubscribe_local(conn, token)
      }
      let outcome = case local {
        Ok(True) -> unsubscribe.Unsubscribed
        // Not copied over yet: the portal's database, while it exists.
        Ok(False) | Error(_) -> unsubscribe.unsubscribe(ctx.outreach, token)
      }
      let #(status, page) = unsubscribe.page(outcome)
      wisp.html_response(page, status)
    }
    _ -> wisp.method_not_allowed([http.Get, http.Post])
  }
}

/// Read and drop a body the handler does not use. Left unread, it stays on
/// a kept-alive connection and the proxy in front (Railway's) sees the next
/// request on it fail: a 502.
fn drain(req: Request) -> Nil {
  let _ = wisp.read_body_bits(req)
  Nil
}

fn api(req: Request, path: List(String), ctx: Context) -> Response {
  use conn <- sqlight.with_connection(ctx.db_path)
  let who = viewer(req, conn, ctx)
  // Matching and the partner search choose among the members; keep that
  // pool current before either runs.
  case path {
    ["matches"] | ["search"] | ["pursuits", ..] -> members.sync(conn, ctx.model)
    _ -> Nil
  }
  case req.method, path {
    http.Get, ["status"] -> status(conn, ctx)
    http.Get, ["profile"] -> get_profile(conn, who)
    http.Put, ["profile"] -> put_profile(req, conn, who)
    http.Delete, ["profile"] ->
      case ctx.atproto {
        option.Some(auth) ->
          atproto.unpublish_profile(req, conn, auth, ctx.pds(auth).delete)
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Get, ["matches"] -> matches(req, conn, ctx, who)
    http.Post, ["matches"] -> post_matches(req, conn, ctx, who)
    http.Get, ["search"] -> search(req, conn, ctx)
    http.Get, ["monitor"] -> monitor(req, conn, ctx)
    http.Post, ["jev", "ping"] -> ping(conn, ctx)
    http.Post, ["alert", "send"] -> send_alert(conn, ctx)
    http.Get, ["me"] -> atproto.me(req, conn, ctx.atproto, who != Visitor)
    http.Post, ["me", "profile"] ->
      case ctx.atproto {
        option.Some(auth) -> {
          use profile <- to_publish(req, conn, who)
          atproto.publish_profile(req, conn, auth, ctx.pds(auth).put, profile)
        }
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Post, ["look"] -> look(req, conn, ctx)
    http.Post, ["look", "companies"] -> look_companies(req, conn, ctx)
    http.Get, ["company"] ->
      case ctx.atproto {
        option.Some(auth) -> company.get(req, conn, auth, ctx.pds(auth))
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Post, ["company"] ->
      case ctx.atproto {
        option.Some(auth) ->
          company.post(req, conn, auth, ctx.pds(auth), fill_profile(conn, who))
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Get, ["going"] -> going.list(req, conn, ctx.atproto)
    http.Post, ["notices", id, "going"] ->
      case ctx.atproto {
        option.Some(auth) -> going.post(req, conn, auth, ctx.pds(auth), id)
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Delete, ["notices", id, "going"] ->
      case ctx.atproto {
        option.Some(auth) -> going.withdraw(req, conn, auth, ctx.pds(auth), id)
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Post, ["going", did, rkey, "interest"] ->
      case ctx.atproto {
        option.Some(auth) ->
          interest.add(req, conn, auth, ctx.pds(auth), did, rkey)
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Delete, ["going", did, rkey, "interest"] ->
      case ctx.atproto {
        option.Some(auth) ->
          interest.withdraw(req, conn, auth, ctx.pds(auth), did, rkey)
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Get, ["notices", id, "teams"] ->
      team.for_notice(req, conn, ctx.atproto, id)
    http.Get, ["me", "teams"] -> team.mine(req, conn, ctx.atproto)
    http.Post, ["notices", id, "teams"] ->
      case ctx.atproto {
        option.Some(auth) -> team.form(req, conn, auth, ctx.pds(auth), id)
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Put, ["teams", did, rkey] ->
      case ctx.atproto {
        option.Some(auth) ->
          team.change(req, conn, auth, ctx.pds(auth), did, rkey)
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Delete, ["teams", did, rkey] ->
      case ctx.atproto {
        option.Some(auth) ->
          team.delete_team(req, conn, auth, ctx.pds(auth), did, rkey)
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Post, ["teams", did, rkey, "membership"] ->
      case ctx.atproto {
        option.Some(auth) ->
          team.accept(req, conn, auth, ctx.pds(auth), did, rkey)
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Delete, ["teams", did, rkey, "membership"] ->
      case ctx.atproto {
        option.Some(auth) ->
          team.leave(req, conn, auth, ctx.pds(auth), did, rkey)
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Post, ["alternatives", id, "follow" as intent]
    | http.Post, ["alternatives", id, "team" as intent]
    ->
      case ctx.atproto {
        option.Some(auth) ->
          follow.add(req, conn, auth, ctx.pds(auth), ctx.graph, id, intent)
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Delete, ["alternatives", id, "follow" as intent]
    | http.Delete, ["alternatives", id, "team" as intent]
    ->
      case ctx.atproto {
        option.Some(auth) ->
          follow.withdraw(req, conn, auth, ctx.pds(auth), ctx.graph, id, intent)
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Get, ["notifications"] ->
      case ctx.atproto {
        option.Some(auth) -> notifications.list(req, conn, auth)
        option.None -> error(404, "sign-in is off on this copy")
      }
    http.Get, ["records"] -> atproto.records(req, conn)
    http.Get, ["members"] -> atproto.members(conn)
    http.Get, ["pursuits"] -> pursuits(conn)
    http.Get, ["pursuits", id] -> pursuit_detail(conn, id)
    http.Post, ["pursuits", id] -> track(conn, id, ctx)
    http.Put, ["pursuits", id] -> change_pursuit(req, conn, id)
    http.Post, ["pursuits", id, "notes"] -> add_note(req, conn, id)
    http.Delete, ["pursuits", id] -> untrack(conn, id)
    http.Get, ["pursuits", id, "guide"] -> guide_at(req, conn, id)
    http.Post, ["pursuits", id, "guide"] -> ask_guide(conn, id, ctx)
    http.Post, ["pursuits", id, "checklist"] -> tick(req, conn, id)
    http.Post, ["jev", "cache", "clear"] -> clear_cache(conn)
    http.Post, ["fake", mode] ->
      case health.set_fake_mode(conn, mode) {
        Ok(mode) ->
          ok(
            json.object([
              #("ok", json.bool(True)),
              #("message", json.string("Fake feature is now " <> mode)),
            ]),
          )
        Error(Nil) ->
          error(400, "mode is one of " <> string.join(health.fake_modes, ", "))
      }
    _, _ -> error(404, "no such endpoint")
  }
}

/// The open-alternatives feed, public: no sign-in to read it. Following an
/// entry or offering to team up on it is a member's write, so it goes the
/// way of every other `api` write.
fn open_alternatives(
  req: Request,
  path: List(String),
  ctx: Context,
) -> Response {
  case req.method, path {
    http.Get, [] -> {
      use conn <- sqlight.with_connection(ctx.db_path)
      alternatives.listing(conn, ctx.graph, clock.today())
      |> alternatives_api.listing_to_json
      |> ok
    }
    // Before `[id]`: news for the member, none for a visitor.
    http.Get, ["news"] ->
      case ctx.atproto {
        option.None -> error(404, "sign-in is off on this copy")
        option.Some(auth) -> {
          use conn <- sqlight.with_connection(ctx.db_path)
          let items = case atproto.current(req, conn, auth) {
            option.Some(session) -> news.for_member(conn, session.did, 50)
            option.None -> []
          }
          ok(
            alternatives_api.news_list_to_json(alternatives_api.NewsList(items:)),
          )
        }
      }
    http.Get, [id] -> {
      use conn <- sqlight.with_connection(ctx.db_path)
      let viewer =
        option.then(ctx.atproto, atproto.current(req, conn, _))
        |> option.map(fn(session) { session.did })
      case alternatives.one(conn, ctx.graph, id, clock.today(), viewer) {
        Ok(shown) -> ok(alternatives_api.shown_to_json(shown))
        Error(Nil) -> error(404, "no such alternative")
      }
    }
    http.Post, [_, "follow"]
    | http.Delete, [_, "follow"]
    | http.Post, [_, "team"]
    | http.Delete, [_, "team"]
    -> api(req, ["alternatives", ..path], ctx)
    _, [] | _, [_] -> {
      drain(req)
      wisp.method_not_allowed([http.Get])
    }
    _, _ -> error(404, "no such endpoint")
  }
}

/// The open candidates, public: no sign-in, and a page on any site may read
/// them. `signal` is one of `candidates.kind_code`'s codes; `entry` is an
/// alternatives-feed entry id, narrowing to awards held by its named
/// vendor's UEIs (an unknown id gives an empty list); `limit` is 1 to 200,
/// 50 unless asked.
fn open_candidates(req: Request, ctx: Context) -> Response {
  case req.method {
    http.Get -> {
      let query = wisp.get_query(req)
      let given = fn(key) {
        case list.key_find(query, key) |> result.map(string.trim) {
          Ok("") | Error(Nil) -> option.None
          Ok(value) -> option.Some(value)
        }
      }
      let number = fn(key, default) {
        given(key)
        |> option.to_result(Nil)
        |> result.try(int.parse)
        |> result.unwrap(default)
      }
      let signal = case given("signal") {
        option.None -> Ok(option.None)
        option.Some(code) ->
          core_candidates.from_code(code) |> result.map(option.Some)
      }
      case signal {
        Error(Nil) ->
          error(
            400,
            "signal is one of custom, one_way_in, long_hold, rebid_soon",
          )
        Ok(signal) -> {
          use conn <- sqlight.with_connection(ctx.db_path)
          candidates.listing(
            conn,
            agency: given("agency"),
            entry: given("entry"),
            signal:,
            limit: number("limit", candidates.default_limit),
            offset: number("offset", 0),
          )
          |> open_candidates_api.listing_to_json
          |> ok
        }
      }
    }
    http.Options ->
      wisp.response(204)
      |> wisp.set_header("access-control-allow-methods", "GET, OPTIONS")
      |> wisp.set_header("access-control-max-age", "86400")
    _ -> {
      drain(req)
      wisp.method_not_allowed([http.Get])
    }
  }
  |> wisp.set_header("access-control-allow-origin", "*")
}

/// GET /api/sf-contracts: live San Francisco city software contracts
/// (`vindor/sf_contracts`). `department` and `signal` narrow the list;
/// `signal` must be one of the codes `vindor_core/sf_contracts` gives out.
/// `limit` is 1 to 200, 50 unless asked; `offset` is 0 or more.
fn sf_contracts_route(req: Request, ctx: Context) -> Response {
  case req.method {
    http.Get -> {
      let query = wisp.get_query(req)
      let given = fn(key) {
        case list.key_find(query, key) |> result.map(string.trim) {
          Ok("") | Error(Nil) -> option.None
          Ok(value) -> option.Some(value)
        }
      }
      let number = fn(key, default) {
        given(key)
        |> option.to_result(Nil)
        |> result.try(int.parse)
        |> result.unwrap(default)
      }
      let signal = case given("signal") {
        option.None -> Ok(option.None)
        option.Some(code) ->
          case list.contains(sf_signal_codes, code) {
            True -> Ok(option.Some(code))
            False -> Error(Nil)
          }
      }
      case signal {
        Error(Nil) ->
          error(400, "signal is one of " <> string.join(sf_signal_codes, ", "))
        Ok(signal) -> {
          use conn <- sqlight.with_connection(ctx.db_path)
          sf_contracts.listing(
            conn,
            clock.today(),
            given("department"),
            signal,
            int.clamp(number("limit", 50), 1, 200),
            int.max(number("offset", 0), 0),
          )
          |> result.map(sf_contracts_api.listing_to_json)
          |> result.map(ok)
          |> result.unwrap(error(500, "could not read sf contracts"))
        }
      }
    }
    http.Options ->
      wisp.response(204)
      |> wisp.set_header("access-control-allow-methods", "GET, OPTIONS")
      |> wisp.set_header("access-control-max-age", "86400")
    _ -> {
      drain(req)
      wisp.method_not_allowed([http.Get])
    }
  }
  |> wisp.set_header("access-control-allow-origin", "*")
}

/// The signal codes `vindor_core/sf_contracts` gives out, in the order a
/// bad request lists them.
const sf_signal_codes = ["sole-source", "rebid-soon", "several-departments"]

/// GET /: the overview page (`vindor/web/landing`). Someone signed in has
/// seen it already and goes straight to their matches.
fn home(req: Request, ctx: Context) -> Response {
  use conn <- sqlight.with_connection(ctx.db_path)
  let signed_in = case ctx.atproto {
    option.Some(auth) -> option.is_some(atproto.current(req, conn, auth))
    option.None -> False
  }
  case signed_in {
    True ->
      wisp.response(303)
      |> wisp.set_header("location", "/matches")
      |> wisp.string_body("See /matches")
    False ->
      landing.load(
        conn,
        signin: option.is_some(ctx.atproto),
        site: finder_http.site(req),
        today: clock.today(),
      )
      |> landing.page
      |> wisp.html_response(200)
  }
}

fn index(ctx: Context) -> Response {
  case simplifile.read(ctx.static <> "/index.html") {
    Ok(html) if ctx.readonly ->
      wisp.html_response(html |> mark_readonly |> mark_light, 200)
    Ok(html) -> wisp.html_response(mark_light(html), 200)
    Error(_) ->
      wisp.html_response(
        "<p>The client isn't built yet: run <code>make client</code>.</p>",
        503,
      )
  }
}

/// `<html data-readonly>`: the client reads it before its first render, so
/// no write button ever shows.
pub fn mark_readonly(html: String) -> String {
  string.replace(html, "<html lang=\"en\">", "<html lang=\"en\" data-readonly>")
}

/// `<html data-ui-theme="light">`: the page is always light, whatever the
/// system asks for, from the first paint.
pub fn mark_light(html: String) -> String {
  string.replace(
    html,
    "<html lang=\"en\"",
    "<html lang=\"en\" data-ui-theme=\"light\"",
  )
}

fn status(conn: sqlight.Connection, ctx: Context) -> Response {
  json.object([
    #(
      "jev",
      json.string(case ctx.jev_key() {
        option.Some(_) -> "live"
        option.None -> "off"
      }),
    ),
    #("jev_model", json.string(jev.model)),
    #("recipe", json.string(vectors.recipe)),
    #("contracts", json.int(db.open_contracts(conn, clock.today()))),
    #("partners", json.int(db.count(conn, "partners"))),
    #("vectors", json.int(db.count(conn, "vectors"))),
    #("cached_answers", json.int(db.count(conn, "jev_cache"))),
    #("readonly", json.bool(ctx.readonly)),
    #("graph", graph.status_json(graph.status(ctx.graph))),
  ])
  |> ok
}

/// A profile for the browser. `own` is false while it is still the sample.
fn profile_json(p: db.Profile, own: Bool) -> json.Json {
  json.object(list.append(db.partner_fields(p), [#("own", json.bool(own))]))
}

fn get_profile(conn: sqlight.Connection, who: Viewer) -> Response {
  case profile_of(conn, who) {
    Ok(#(p, own)) -> ok(profile_json(p, own))
    Error(Nil) -> error(404, "no profile yet")
  }
}

fn put_profile(
  req: Request,
  conn: sqlight.Connection,
  who: Viewer,
) -> Response {
  use <- bool.lazy_guard(who == Visitor, fn() {
    drain(req)
    error(401, "Sign in to save a profile of your own.")
  })
  use body <- wisp.require_json(req)
  case decode.run(body, db.partner_decoder()) {
    Error(_) -> error(400, "a profile needs at least name and capabilities")
    Ok(p) -> {
      let p = clean_profile(p)
      let saved = case who {
        Member(did:, ..) -> {
          let p = db.Partner(..p, did:)
          db.save_member_profile(conn, did, p, clock.now())
          |> result.replace(p)
        }
        Owner | Visitor -> {
          let p = db.Partner(..p, did: db.local_did)
          db.save_profile(conn, p) |> result.replace(p)
        }
      }
      case saved {
        Ok(p) -> ok(profile_json(p, True))
        Error(e) -> error(500, e.message)
      }
    }
  }
}

/// A saved company fills the viewer's working profile where it is empty:
/// its legal name and NAICS codes, so Matches uses them at once. The
/// sample is never filled in: a profile of their own is started instead.
/// Nothing is published.
fn fill_profile(
  conn: sqlight.Connection,
  who: Viewer,
) -> fn(company_api.Company) -> Nil {
  fn(c: company_api.Company) {
    let start =
      db.Partner(
        did: db.local_did,
        name: "",
        capabilities: "",
        naics: [],
        certifications: [],
        states: [],
        first_contract: False,
      )
    let own = case profile_of(conn, who) {
      Ok(#(p, True)) -> p
      _ -> start
    }
    let filled =
      db.Partner(
        ..own,
        name: case string.trim(own.name) {
          "" -> string.slice(c.legal_name, 0, 200)
          _ -> own.name
        },
        naics: case own.naics {
          [] -> list.take(c.naics, 20)
          _ -> own.naics
        },
      )
    let _ = case who {
      Member(did:, ..) -> db.save_member_profile(conn, did, filled, clock.now())
      Owner -> db.save_profile(conn, db.Partner(..filled, did: db.local_did))
      Visitor -> Ok(Nil)
    }
    Nil
  }
}

/// A profile as sent, trimmed and bounded. Anyone can send one.
fn clean_profile(p: db.Partner) -> db.Partner {
  db.Partner(
    ..p,
    name: string.slice(string.trim(p.name), 0, 200),
    capabilities: string.slice(p.capabilities, 0, 4000),
    naics: clean(p.naics, string.trim),
    certifications: clean(p.certifications, string.lowercase),
    states: clean(p.states, string.uppercase),
  )
}

/// Trimmed, non-empty, and bounded: at most 20 items of 60 characters.
/// Anyone signed in can send a profile, so its size is ours to cap.
fn clean(items: List(String), f: fn(String) -> String) -> List(String) {
  items
  |> list.map(string.trim)
  |> list.map(f)
  |> list.filter(fn(s) { s != "" })
  |> list.map(string.slice(_, 0, 60))
  |> list.take(20)
}

fn matches(
  req: Request,
  conn: sqlight.Connection,
  ctx: Context,
  who: Viewer,
) -> Response {
  case profile_of(conn, who) {
    Error(Nil) -> error(409, "set a profile first")
    Ok(#(profile, own)) ->
      run_matches(req, conn, ctx, profile, own, ctx.jev_key())
  }
}

/// How a description someone is typing fits the closest notices. No Jev, no
/// log, nothing kept: it answers every pause in their typing.
fn look(req: Request, conn: sqlight.Connection, ctx: Context) -> Response {
  use body <- wisp.require_json(req)
  case decode.run(body, look_api.ask_decoder()) {
    Error(_) -> error(400, "send what the business does as `capabilities`")
    Ok(#(text, naics)) ->
      look.at(conn, ctx.model, text, naics, clock.today())
      |> look_api.look_to_json
      |> ok
  }
}

/// Companies on public record for the work a description names.
fn look_companies(
  req: Request,
  conn: sqlight.Connection,
  ctx: Context,
) -> Response {
  use body <- wisp.require_json(req)
  case decode.run(body, look_api.ask_decoder()) {
    Error(_) -> error(400, "send what the business does as `capabilities`")
    Ok(#(text, _)) ->
      look.companies(conn, ctx.model, ctx.graph, text)
      |> look_api.companies_to_json
      |> ok
  }
}

/// Matches for a profile the page holds and sends in the body. Nothing
/// about the sender is stored: the profile is matched and forgotten.
fn post_matches(
  req: Request,
  conn: sqlight.Connection,
  ctx: Context,
  who: Viewer,
) -> Response {
  use body <- wisp.require_json(req)
  case decode.run(body, db.partner_decoder()) {
    Error(_) -> error(400, "a profile needs at least name and capabilities")
    Ok(p) -> {
      let did = case who {
        Member(did:, ..) -> did
        Owner -> db.local_did
        Visitor -> ""
      }
      let profile = db.Partner(..clean_profile(p), did:)
      run_matches(req, conn, ctx, profile, True, ctx.jev_key())
    }
  }
}

/// Run the matcher for a profile and answer with what it found. `limit`
/// comes from the query: 12 unless asked, and 1 to 40.
fn run_matches(
  req: Request,
  conn: sqlight.Connection,
  ctx: Context,
  profile: db.Profile,
  own: Bool,
  key: Option(String),
) -> Response {
  let limit =
    list.key_find(wisp.get_query(req), "limit")
    |> result.try(int.parse)
    |> result.unwrap(12)
    |> int.clamp(1, 40)
  let started = timestamp.system_time()
  let found =
    matcher.run(
      conn,
      profile,
      ctx.model,
      matcher.Options(
        db_path: ctx.db_path,
        key:,
        limit:,
        only: option.None,
        today: clock.today(),
      ),
    )
  json.object([
    #("profile", profile_json(profile, own)),
    #("took_ms", json.int(since_ms(started))),
    #("matches", json.array(found, matcher.to_json)),
    #("tracked", json.array(pursuit.ids(conn), json.string)),
  ])
  |> ok
}

fn search(req: Request, conn: sqlight.Connection, ctx: Context) -> Response {
  let query = wisp.get_query(req)
  let q = list.key_find(query, "q") |> result.unwrap("") |> string.trim
  let kind = case list.key_find(query, "kind") {
    Ok("partner") -> "partner"
    _ -> "contract"
  }
  let started = timestamp.system_time()
  case vectors.encode(ctx.model, q) {
    Error(Nil) -> {
      log_search(conn, q, kind, 0, Error(Nil))
      json.object([
        #("query", json.string(q)),
        #("kind", json.string(kind)),
        #("took_ms", json.int(0)),
        #("results", json.preprocessed_array([])),
      ])
      |> ok
    }
    Ok(vector) -> {
      let hits = case kind {
        "partner" -> vectors.nearest(vector, db.vectors_of(conn, kind), 20)
        _ ->
          vectors.nearest_blobs(
            vector,
            db.contract_blobs(conn, clock.today()),
            20,
          )
      }
      let results = case kind {
        "partner" -> {
          let partners = db.partners(conn)
          list.filter_map(hits, fn(hit) {
            list.find(partners, fn(p) { p.did == hit.0 })
            |> result.map(fn(p) {
              #(
                p.name,
                hit.1,
                hit_json(
                  p.did,
                  p.name,
                  p.capabilities,
                  string.join(p.certifications, ", ")
                    <> " · "
                    <> string.join(p.states, ", "),
                  "",
                  hit.1,
                ),
              )
            })
          })
        }
        _ -> {
          let contracts =
            db.contracts_by_ids(conn, list.map(hits, fn(hit) { hit.0 }))
          list.filter_map(hits, fn(hit) {
            list.find(contracts, fn(c) { c.id == hit.0 })
            |> result.map(fn(c) {
              #(
                c.title,
                hit.1,
                hit_json(
                  c.id,
                  c.title,
                  string.slice(c.description, 0, 220),
                  c.agency <> " · NAICS " <> c.naics <> " · due " <> c.deadline,
                  c.link,
                  hit.1,
                ),
              )
            })
          })
        }
      }
      let ms = since_ms(started)
      log_search(
        conn,
        q,
        kind,
        ms,
        list.first(results) |> result.map(fn(top) { #(top.0, top.1) }),
      )
      json.object([
        #("query", json.string(q)),
        #("kind", json.string(kind)),
        #("took_ms", json.int(ms)),
        #("tracked", json.array(pursuit.ids(conn), json.string)),
        #(
          "results",
          json.preprocessed_array(list.map(results, fn(row) { row.2 })),
        ),
      ])
      |> ok
    }
  }
}

/// One `search` event: what was asked, and the best hit with its score.
fn log_search(
  conn: sqlight.Connection,
  q: String,
  kind: String,
  ms: Int,
  top: Result(#(String, Float), Nil),
) -> Nil {
  db.log_event(
    conn,
    kind: "search",
    ok: True,
    ms:,
    cached: False,
    tokens: 0,
    summary: "“"
      <> string.slice(q, 0, 60)
      <> "” in "
      <> kind
      <> "s → "
      <> case top {
      Ok(#(title, score)) ->
        string.slice(title, 0, 48)
        <> " ("
        <> float.to_string(float.to_precision(score, 2))
        <> ")"
      Error(Nil) -> "nothing: no word in the query is in the model"
    },
    detail: json.object([
      #("query", json.string(q)),
      #("kind", json.string(kind)),
    ]),
  )
}

fn health_now(ctx: Context) -> Response {
  use conn <- sqlight.with_connection(ctx.db_path)
  let checks = health.run(conn, ctx.model, option.is_some(ctx.jev_key()))
  let status = case health.overall(checks) {
    "down" -> 503
    _ -> 200
  }
  health.fresh_json(checks) |> json.to_string |> wisp.json_response(status)
}

fn monitor(req: Request, conn: sqlight.Connection, ctx: Context) -> Response {
  let after =
    list.key_find(wisp.get_query(req), "after")
    |> result.try(int.parse)
    |> result.unwrap(0)
  monitor.document(conn, ctx.db_path, option.is_some(ctx.jev_key()), after)
  |> ok
}

fn ping(conn: sqlight.Connection, ctx: Context) -> Response {
  let outcome = case ctx.jev_key() {
    option.None -> {
      jev.log_failure(conn, "Ping", jev.NoKey)
      Error(jev.NoKey)
    }
    option.Some(key) -> jev.ping(conn, key)
  }
  case outcome {
    Ok(reply) ->
      json.object([
        #("ok", json.bool(True)),
        #("message", json.string("Jev answered (" <> reply.model <> ")")),
      ])
    Error(e) ->
      json.object([
        #("ok", json.bool(False)),
        #("message", json.string(jev.describe_error(e))),
      ])
  }
  |> ok
}

fn clear_cache(conn: sqlight.Connection) -> Response {
  let cleared = db.clear_jev_cache(conn)
  json.object([
    #("ok", json.bool(True)),
    #(
      "message",
      json.string("Forgot " <> int.to_string(cleared) <> " cached answers"),
    ),
  ])
  |> ok
}

fn hit_json(
  id: String,
  title: String,
  text: String,
  meta: String,
  link: String,
  score: Float,
) -> json.Json {
  json.object([
    #("id", json.string(id)),
    #("title", json.string(title)),
    #("text", json.string(text)),
    #("meta", json.string(meta)),
    #("link", json.string(link)),
    #("score", json.float(score)),
  ])
}

fn since_ms(started: timestamp.Timestamp) -> Int {
  timestamp.difference(started, timestamp.system_time())
  |> duration.to_milliseconds
}

/// The email the alert would send right now. Sends nothing.
/// On the public copy the rules decide it: anyone can open this address, and
/// it is the owner's email, not a visitor's answer worth paying for.
fn alert_preview(ctx: Context) -> Response {
  let key = case ctx.readonly {
    True -> option.None
    False -> ctx.jev_key()
  }
  use conn <- sqlight.with_connection(ctx.db_path)
  alert.preview(
    conn,
    ctx.model,
    key,
    ctx.db_path,
    mailer.config(),
    clock.today(),
  )
  |> wisp.html_response(200)
}

/// Run the alert now: a real email when Resend is set up, else a dry run.
fn send_alert(conn: sqlight.Connection, ctx: Context) -> Response {
  let outcome =
    alert.run(
      conn,
      ctx.model,
      ctx.jev_key(),
      ctx.db_path,
      mailer.config(),
      clock.now(),
      clock.today(),
    )
  json.object([
    #(
      "ok",
      json.bool(case outcome {
        alert.NotSent(_) -> False
        _ -> True
      }),
    ),
    #("message", json.string(alert.describe(outcome))),
  ])
  |> ok
}

// --- pursuits ------------------------------------------------------------------

fn pursuits(conn: sqlight.Connection) -> Response {
  let today = clock.today()
  json.object([
    #("today", json.string(today)),
    #("pursuits", json.array(pursuit.all(conn), pursuit.to_json(_, today))),
  ])
  |> ok
}

fn pursuit_detail(conn: sqlight.Connection, id: String) -> Response {
  case pursuit.get(conn, id) {
    Ok(found) -> ok(pursuit.detail_json(conn, found, clock.today()))
    Error(Nil) -> error(404, pursuit.describe(pursuit.NotTracked))
  }
}

fn refused(refusal: pursuit.Refusal) -> Response {
  error(
    case refusal {
      pursuit.NoSuchNotice | pursuit.NotTracked -> 404
      pursuit.NotAllowed(..) -> 409
      pursuit.Invalid(_) -> 400
    },
    pursuit.describe(refusal),
  )
}

/// Start tracking a notice. A new pursuit gets its first reading here: the
/// same judgement the Matches tab shows, saved with the model's name. With
/// no profile yet there is nothing to read the notice against, so none is
/// saved.
fn track(conn: sqlight.Connection, id: String, ctx: Context) -> Response {
  let now = clock.now()
  case pursuit.track(conn, id, now) {
    Error(refusal) -> refused(refusal)
    Ok(#(tracked, new)) -> {
      case new, db.profile(conn) {
        True, Ok(profile) -> {
          let read =
            matcher.judge(
              conn,
              profile,
              tracked.contract,
              ctx.model,
              matcher.Options(
                db_path: ctx.db_path,
                key: ctx.jev_key(),
                limit: 1,
                only: option.None,
                today: clock.today(),
              ),
            )
          let _ = pursuit.save_reading(conn, id, pursuit.reading_of(read, now))
          Nil
        }
        _, _ -> Nil
      }
      ok(pursuit.detail_json(conn, tracked, clock.today()))
    }
  }
}

/// A body with `stage` moves the pursuit; any other body saves the facts.
fn change_pursuit(
  req: Request,
  conn: sqlight.Connection,
  id: String,
) -> Response {
  use body <- wisp.require_json(req)
  let now = clock.now()
  let stage = decode.run(body, decode.at(["stage"], decode.string))
  let facts =
    decode.run(body, {
      use role <- decode.field("role", decode.string)
      use partner <- decode.field("partner", decode.string)
      use partner_secured <- decode.field("partner_secured", decode.bool)
      use held_before <- decode.field("held_before", decode.string)
      decode.success(pursuit.Facts(
        role:,
        partner:,
        partner_secured:,
        held_before:,
      ))
    })
  let changed = case stage, facts {
    Ok(stage), _ ->
      case pursuit.parse(stage) {
        Ok(to) -> pursuit.move(conn, id, to, now)
        Error(Nil) ->
          Error(pursuit.Invalid("There is no stage " <> stage <> "."))
      }
    _, Ok(facts) -> pursuit.set_facts(conn, id, facts, now)
    _, _ ->
      Error(pursuit.Invalid(
        "Send a stage, or role, partner, partner_secured and held_before.",
      ))
  }
  case changed {
    Ok(found) -> ok(pursuit.detail_json(conn, found, clock.today()))
    Error(refusal) -> refused(refusal)
  }
}

fn add_note(req: Request, conn: sqlight.Connection, id: String) -> Response {
  use body <- wisp.require_json(req)
  let text =
    decode.run(body, decode.at(["text"], decode.string)) |> result.unwrap("")
  case pursuit.note(conn, id, text, clock.now()), pursuit.get(conn, id) {
    Ok(Nil), Ok(found) -> ok(pursuit.detail_json(conn, found, clock.today()))
    Error(refusal), _ -> refused(refusal)
    _, Error(Nil) -> refused(pursuit.NotTracked)
  }
}

/// The guide as it stood right after event `at` of the pursuit's history.
fn guide_at(req: Request, conn: sqlight.Connection, id: String) -> Response {
  case list.key_find(wisp.get_query(req), "at") |> result.try(int.parse) {
    Ok(n) ->
      case pursuit.guide_at(conn, id, n) {
        Ok(guide) -> ok(pursuit_api.guide_to_json(guide))
        Error(refusal) -> refused(refusal)
      }
    Error(Nil) -> error(400, "Say which event: ?at= and its number.")
  }
}

/// Read the notice for the checklist: Jev when there is a key, the phrase
/// rules when there is not. Only the owner's click asks; nothing else does.
fn ask_guide(conn: sqlight.Connection, id: String, ctx: Context) -> Response {
  case
    pursuit.ask(conn, id, ctx.jev_key(), clock.now()),
    pursuit.get(conn, id)
  {
    Ok(Nil), Ok(found) -> ok(pursuit.detail_json(conn, found, clock.today()))
    Error(refusal), _ -> refused(refusal)
    _, Error(Nil) -> refused(pursuit.NotTracked)
  }
}

fn tick(req: Request, conn: sqlight.Connection, id: String) -> Response {
  use body <- wisp.require_json(req)
  let ticked =
    decode.run(body, {
      use item <- decode.field("item", decode.string)
      use done <- decode.field("done", decode.bool)
      decode.success(#(item, done))
    })
  case ticked {
    Error(_) -> error(400, "Send the item and whether it is done.")
    Ok(#(item, done)) ->
      case
        pursuit.tick(conn, id, item, done, clock.now()),
        pursuit.get(conn, id)
      {
        Ok(Nil), Ok(found) ->
          ok(pursuit.detail_json(conn, found, clock.today()))
        Error(refusal), _ -> refused(refusal)
        _, Error(Nil) -> refused(pursuit.NotTracked)
      }
  }
}

fn untrack(conn: sqlight.Connection, id: String) -> Response {
  case pursuit.untrack(conn, id) {
    Ok(Nil) -> ok(json.object([#("id", json.string(id))]))
    Error(refusal) -> refused(refusal)
  }
}

fn ok(body: json.Json) -> Response {
  wisp.json_response(json.to_string(body), 200)
}

fn error(status: Int, message: String) -> Response {
  json.object([#("error", json.string(message))])
  |> json.to_string
  |> wisp.json_response(status)
}
