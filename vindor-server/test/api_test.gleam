//// The page and the server agree on every JSON shape: each endpoint the page
//// reads is called here through the router, and its body is read with the
//// decoder the page uses, from vindor_core/api. A field renamed on either
//// side fails here instead of in the browser.

import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/http
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import simplifile
import sqlight
import stand_in
import vindor/alternatives
import vindor/alternatives/news
import vindor/atproto/account
import vindor/atproto/board
import vindor/atproto/going
import vindor/atproto/log
import vindor/atproto/repo
import vindor/candidates
import vindor/db
import vindor/embed/vectors
import vindor/graph/embed
import vindor/graph/neighbours
import vindor/matching/jev
import vindor/matching/matcher
import vindor/ops/ingest
import vindor/sf_contracts
import vindor/stats/api as stats_api
import vindor/stats/pages as stats_pages
import vindor/stats/store as stats_store
import vindor/web/router
import vindor_core/api/account as account_api
import vindor_core/api/alternatives as alternatives_api
import vindor_core/api/company as company_api
import vindor_core/api/going as going_api
import vindor_core/api/look
import vindor_core/api/matches
import vindor_core/api/monitor
import vindor_core/api/notifications as notifications_api
import vindor_core/api/open_candidates as open_candidates_api
import vindor_core/api/pursuit
import vindor_core/api/sf_contracts as sf_contracts_api
import vindor_core/api/stats
import vindor_core/api/teams as teams_api
import vindor_core/atproto/jetstream
import vindor_core/atproto/teaming
import vindor_core/candidates as core_candidates
import vindor_core/contract.{Contract}
import vindor_core/stats/catalog
import wisp
import wisp/simulate

const notice = "api-open-notice"

/// A fresh, seeded database with sign-in on and one notice open until 2099.
fn context(name: String) -> router.Context {
  let path = "build/api-" <> name <> ".db"
  list.each(["", "-wal", "-shm"], fn(suffix) {
    simplifile.delete(path <> suffix)
  })
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = db.open(path)
  let assert Ok(Nil) = db.migrate(conn)
  let assert Ok(_) = db.seed(conn, priv)
  ingest.apply(conn, [open_notice()], "2026-12-01T06:00:00Z")
  let _ = db.embed_missing(conn, model)
  let _ = sqlight.close(conn)
  router.Context(
    db_path: path,
    static: priv <> "/static",
    assets: priv <> "/assets",
    model:,
    jev_key: fn() { None },
    readonly: False,
    outreach: None,
    atproto: Some(account.auth(None, 3000, "a secret only the tests know")),
    pds: fn(_) { stand_in.pds() },
    graph: "build/no-graph.db",
  )
}

/// Call the router and read the body with the page's decoder.
/// The one notice every test here can find: open until 2099.
fn open_notice() -> contract.Contract {
  Contract(
    id: notice,
    title: "Structured cabling and fiber for a federal building",
    agency: "GENERAL SERVICES ADMINISTRATION",
    office: "PBS",
    kind: "Solicitation",
    naics: "238210",
    set_aside: "SBA",
    set_aside_label: "Total Small Business Set-Aside",
    state: "VA",
    deadline: "2099-01-01",
    link: "https://sam.gov/" <> notice,
    description: "Install structured cabling and fiber optic lines.",
  )
}

fn read(
  ctx: router.Context,
  req: wisp.Request,
  decoder: decode.Decoder(a),
) -> a {
  let res = router.handle(req, ctx)
  assert res.status == 200
  let assert Ok(value) = json.parse(simulate.read_body(res), decoder)
  value
}

fn get(path: String) -> wisp.Request {
  simulate.request(http.Get, path)
}

pub fn status_reads_back_test() {
  let ctx = context("status")
  let status = read(ctx, get("/api/status"), matches.status_decoder())
  assert status.contracts > 0
}

pub fn profile_reads_back_test() {
  let ctx = context("profile")
  let _ = read(ctx, get("/api/profile"), matches.profile_decoder())
  let body =
    json.object([
      #("name", json.string("Cabling Co")),
      #("capabilities", json.string("Network cabling and wireless surveys")),
      #("naics", json.array(["238210"], json.string)),
      #("certifications", json.array(["WOSB"], json.string)),
      #("states", json.array(["va"], json.string)),
      #("first_contract", json.bool(True)),
    ])
  let saved =
    read(
      ctx,
      simulate.request(http.Put, "/api/profile") |> simulate.json_body(body),
      matches.profile_decoder(),
    )
  assert saved.name == "Cabling Co"
}

/// The body the page sends is the one the server reads: every field of a
/// saved profile comes back, after the server's tidying (certifications in
/// lower case, states in upper case). A key renamed on either side would
/// otherwise save an empty list, and certifications decide who may bid.
pub fn a_saved_profile_keeps_every_field_test() {
  let ctx = context("profile-fields")
  let sent =
    matches.Profile(
      name: "Cabling Co",
      capabilities: "Network cabling and wireless surveys",
      naics: ["238210", "541512"],
      certifications: ["WOSB", "8a"],
      states: ["va", "md"],
      first_contract: True,
      own: False,
    )
  let expected =
    matches.Profile(
      ..sent,
      certifications: ["wosb", "8a"],
      states: ["VA", "MD"],
      own: True,
    )
  let saved =
    read(
      ctx,
      simulate.request(http.Put, "/api/profile")
        |> simulate.json_body(matches.profile_body(sent)),
      matches.profile_decoder(),
    )
  assert saved == expected
  assert read(ctx, get("/api/profile"), matches.profile_decoder()) == expected
}

pub fn matches_read_back_test() {
  let ctx = context("matches")
  let found = read(ctx, get("/api/matches?limit=12"), matches.matches_decoder())
  assert found.matches != []
}

/// A profile the page keeps in the browser is matched as its own, and the
/// server keeps none of it: the stored profile is unchanged and no member
/// profile is written.
pub fn a_posted_profile_is_matched_and_not_stored_test() {
  let ctx = context("posted-matches")
  let before = read(ctx, get("/api/profile"), matches.profile_decoder())
  let sent =
    matches.Profile(
      name: "Example Co",
      capabilities: "Network monitoring software for federal data centers",
      naics: ["541511"],
      certifications: [],
      states: [],
      first_contract: True,
      own: False,
    )
  let post = fn() {
    simulate.request(http.Post, "/api/matches?limit=5")
    |> simulate.json_body(matches.profile_body(sent))
  }
  let _ = read(ctx, post(), matches.matches_decoder())
  // `Matches` leaves the profile out; it is read under its own key.
  let profile =
    read(ctx, post(), decode.at(["profile"], matches.profile_decoder()))
  assert profile.name == "Example Co"
  assert profile.own
  assert read(ctx, get("/api/profile"), matches.profile_decoder()) == before
  let assert Ok(conn) = sqlight.open(ctx.db_path)
  let assert Ok([0]) =
    sqlight.query(
      "select count(*) from member_profiles",
      on: conn,
      with: [],
      expecting: decode.at([0], decode.int),
    )
  let _ = sqlight.close(conn)
}

/// vindor.io is read-only and may run without sign-in. A visitor's page
/// still gets matches for the profile it sends, and still cannot save one.
pub fn the_public_copy_matches_a_sent_profile_without_sign_in_test() {
  let ctx =
    router.Context(..context("posted-public"), readonly: True, atproto: None)
  let sent =
    matches.Profile(
      name: "Example Co",
      capabilities: "Network monitoring software for federal data centers",
      naics: ["541511"],
      certifications: [],
      states: [],
      first_contract: True,
      own: True,
    )
  let found =
    read(
      ctx,
      simulate.request(http.Post, "/api/matches?limit=5")
        |> simulate.json_body(matches.profile_body(sent)),
      matches.matches_decoder(),
    )
  assert found.matches != []
  let put =
    router.handle(
      simulate.request(http.Put, "/api/profile")
        |> simulate.json_body(matches.profile_body(sent)),
      ctx,
    )
  assert put.status == 403
}

pub fn a_posted_profile_without_capabilities_is_refused_test() {
  let ctx = context("posted-matches-bad")
  let body = json.object([#("name", json.string("Example Co"))])
  let res =
    router.handle(
      simulate.request(http.Post, "/api/matches")
        |> simulate.json_body(body),
      ctx,
    )
  assert res.status == 400
}

/// A signed-in member can delete their published profile; a following GET
/// returns empty.
pub fn a_member_can_delete_their_profile_test() {
  let ctx = context("profile-delete")
  let pds =
    going.Pds(..stand_in.pds(), delete: fn(session, collection, rkey) {
      assert #(collection, rkey) == #("io.vindor.teaming.profile", "self")
      Ok(session)
    })
  let ctx = router.Context(..ctx, pds: fn(_) { pds })
  let assert Some(auth) = ctx.atproto
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    stand_in.sign_in(
      conn,
      auth,
      "session-profile-delete",
      "did:plc:deleter",
      "deleter.example",
    )
  let _ = sqlight.close(conn)
  let req_delete =
    simulate.request(http.Delete, "/api/profile")
    |> simulate.cookie("vindor_session", "session-profile-delete", wisp.Signed)
  let res = router.handle(req_delete, ctx)
  assert res.status == 200
  let body = simulate.read_body(res)
  assert body == "{}"
}

/// A card Jev judged, with a partner, as the page reads it. Tests run with
/// no Jev key, so the matches endpoint only ever sends rule-based cards; this
/// one is built by hand and goes through the same encoder. It checks the
/// parts a rules card leaves empty: the five questions and their rows, the
/// route's confidence, and the partner.
pub fn a_jev_match_with_a_partner_reads_back_whole_test() {
  let acme =
    db.Partner(
      did: "did:plc:acme",
      name: "Acme Cabling",
      capabilities: "Fiber splicing and testing",
      naics: ["238210"],
      certifications: ["wosb"],
      states: ["VA"],
      first_contract: False,
    )
  let level_odds = dict.from_list([#("2", 0.2), #("3", 0.7), #("4", 0.1)])
  let judged =
    matcher.Match(
      contract: open_notice(),
      similarity: 0.5,
      source: matcher.FromJev("test-model"),
      fit: jev.ScoreAnswer(3.0, 3, 0.7, level_odds),
      capacity: jev.ScoreAnswer(2.0, 2, 0.6, level_odds),
      eligible: 0.9,
      route: jev.ChoiceAnswer(
        "team",
        0.7,
        dict.from_list([#("prime", 0.2), #("team", 0.7), #("pass", 0.1)]),
      ),
      partner: Some(#(acme, 0.8)),
      rank: 0.6,
      rules_route: "prime",
      boost: 0.0,
      position: 1,
      pool: 1,
      candidates: [#("p1", acme)],
      partner_answer: Some(jev.ChoiceAnswer(
        "p1",
        0.8,
        dict.from_list([#("p1", 0.8), #("none", 0.2)]),
      )),
      tokens: 900,
    )
  let assert Ok(card) =
    json.parse(json.to_string(matcher.to_json(judged)), matches.match_decoder())

  assert #(card.source, card.source_detail) == #("jev", "test-model")
  assert #(card.route, card.route_confidence, card.rules_route)
    == #("team", 0.7, "prime")
  assert card.partner
    == Some(matches.Partner(
      name: "Acme Cabling",
      capabilities: "Fiber splicing and testing",
      certifications: ["wosb"],
      probability: 0.8,
    ))
  let questions = card.evidence.questions
  assert list.map(questions, fn(q) { q.id })
    == ["route", "fit", "eligible", "capacity", "partner"]
  let chosen = fn(id) {
    let assert Ok(q) = list.find(questions, fn(q) { q.id == id })
    list.filter_map(q.rows, fn(row) {
      case row.chosen {
        True -> Ok(row.key)
        False -> Error(Nil)
      }
    })
  }
  assert chosen("route") == ["team"]
  assert chosen("partner") == ["p1"]
  assert chosen("eligible") == ["yes"]
  assert card.evidence.tokens == 900
}

pub fn search_reads_back_for_both_kinds_test() {
  let ctx = context("search")
  let contracts =
    read(
      ctx,
      get("/api/search?kind=contract&q=fiber%20cabling"),
      matches.results_decoder(),
    )
  assert list.any(contracts.hits, fn(hit) { hit.id == notice })
  let _ =
    read(
      ctx,
      get("/api/search?kind=partner&q=fiber%20cabling"),
      matches.results_decoder(),
    )
  Nil
}

pub fn monitor_reads_back_test() {
  let ctx = context("monitor")
  let _ = read(ctx, get("/api/matches?limit=3"), matches.matches_decoder())
  let seen = read(ctx, get("/api/monitor?after=0"), monitor.monitor_decoder())
  assert seen.events != []
}

pub fn a_pursuit_reads_back_at_every_step_test() {
  let ctx = context("pursuit")
  let tracked =
    read(
      ctx,
      simulate.request(http.Post, "/api/pursuits/" <> notice)
        |> simulate.json_body(json.object([])),
      decode.at(["pursuit", "id"], decode.string),
    )
  assert tracked == notice

  let all =
    read(
      ctx,
      get("/api/pursuits"),
      decode.at(["pursuits"], decode.list(pursuit.pursuit_decoder())),
    )
  assert list.map(all, fn(p) { p.id }) == [notice]

  let detail =
    read(ctx, get("/api/pursuits/" <> notice), pursuit.detail_decoder())
  assert detail.pursuit.contract.id == notice

  let noted =
    read(
      ctx,
      simulate.request(http.Post, "/api/pursuits/" <> notice <> "/notes")
        |> simulate.json_body(
          json.object([#("text", json.string("Called the office."))]),
        ),
      pursuit.detail_decoder(),
    )
  assert list.any(noted.events, fn(e) { e.text == "Called the office." })
}

/// The two bodies the Pursuits page sends with PUT: a move to another
/// stage, and the facts (role, partner, held before). The server reads
/// both strictly, so a renamed key would be refused with a 400.
pub fn a_pursuit_moves_and_keeps_its_facts_test() {
  let ctx = context("pursuit-put")
  let _ =
    read(
      ctx,
      simulate.request(http.Post, "/api/pursuits/" <> notice)
        |> simulate.json_body(json.object([])),
      decode.at(["pursuit", "id"], decode.string),
    )
  let put = fn(body) {
    read(
      ctx,
      simulate.request(http.Put, "/api/pursuits/" <> notice)
        |> simulate.json_body(body),
      pursuit.detail_decoder(),
    )
  }

  let moved = put(pursuit.move_body("pursuing"))
  assert moved.pursuit.stage == "pursuing"

  let facts =
    pursuit.Pursuit(
      ..moved.pursuit,
      role: "sub",
      partner: "Acme Cabling",
      partner_secured: True,
      held_before: "no",
    )
  let saved = put(pursuit.facts_body(facts)).pursuit
  assert #(saved.role, saved.partner, saved.partner_secured, saved.held_before)
    == #("sub", "Acme Cabling", True, "no")
  assert saved.stage == "pursuing"
}

/// The guide: it comes with the detail, asking for it (with no Jev key the
/// rules answer) and ticking an item both return the detail, and the guide
/// at an earlier event reads back with the same decoder.
pub fn a_pursuit_guide_reads_back_test() {
  let ctx = context("pursuit-guide")
  let detail =
    read(
      ctx,
      simulate.request(http.Post, "/api/pursuits/" <> notice)
        |> simulate.json_body(json.object([])),
      pursuit.detail_decoder(),
    )
  assert detail.guide.next != ""

  let asked =
    read(
      ctx,
      simulate.request(http.Post, "/api/pursuits/" <> notice <> "/guide")
        |> simulate.json_body(json.object([])),
      pursuit.detail_decoder(),
    )
  assert asked.guide.source == "rules"
  assert list.any(asked.events, fn(e) { e.kind == "answer" })

  let ticked =
    read(
      ctx,
      simulate.request(http.Post, "/api/pursuits/" <> notice <> "/checklist")
        |> simulate.json_body(pursuit.checklist_body("bonding", True)),
      pursuit.detail_decoder(),
    )
  assert list.any(ticked.events, fn(e) { e.kind == "decision" })

  let first =
    read(
      ctx,
      get("/api/pursuits/" <> notice <> "/guide?at=1"),
      pursuit.guide_decoder(),
    )
  assert first.next == detail.guide.next
}

pub fn going_posts_read_back_test() {
  let ctx = context("going")
  let assert Some(auth) = ctx.atproto
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    stand_in.sign_in(conn, auth, "session-api", "did:plc:api", "api.example")
  let _ = sqlight.close(conn)
  let res =
    router.handle(
      simulate.request(http.Post, "/api/notices/" <> notice <> "/going")
        |> simulate.json_body(
          json.object([
            #("offering", json.string("prime")),
            #("summary", json.string("We do this work.")),
          ]),
        )
        |> simulate.cookie("vindor_session", "session-api", wisp.Signed),
      ctx,
    )
  assert res.status == 200

  let posts =
    read(
      ctx,
      get("/api/going")
        |> simulate.cookie("vindor_session", "session-api", wisp.Signed),
      going_api.posts_decoder(),
    )
  assert list.map(posts, fn(p) { #(p.notice, p.mine) }) == [#(notice, True)]
}

pub fn an_interest_is_raised_and_withdrawn_test() {
  let ctx = context("interest")
  let assert Some(auth) = ctx.atproto
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    stand_in.sign_in(
      conn,
      auth,
      "session-alice",
      "did:plc:alice",
      "alice.example",
    )
  let assert Ok(Nil) =
    stand_in.sign_in(conn, auth, "session-bob", "did:plc:bob", "bob.example")
  let _ = sqlight.close(conn)
  let as_alice = fn(req) {
    simulate.cookie(req, "vindor_session", "session-alice", wisp.Signed)
  }
  let as_bob = fn(req) {
    simulate.cookie(req, "vindor_session", "session-bob", wisp.Signed)
  }
  let going_posts = fn(req) { read(ctx, req, going_api.posts_decoder()) }

  let posted =
    router.handle(
      simulate.request(http.Post, "/api/notices/" <> notice <> "/going")
        |> simulate.json_body(
          json.object([
            #("offering", json.string("prime")),
            #("summary", json.string("Leading this bid.")),
          ]),
        )
        |> as_alice,
      ctx,
    )
  assert posted.status == 200

  let assert [post] = going_posts(get("/api/going") |> as_alice)
  let uri = post.uri
  let assert [_, _, did, _, rkey] = string.split(uri, "/")

  let raise_hand = fn(did, rkey, as_fn, extra) {
    router.handle(
      simulate.request(
        http.Post,
        "/api/going/" <> did <> "/" <> rkey <> "/interest",
      )
        |> simulate.json_body(
          json.object(list.append([#("offering", json.string("sub"))], extra)),
        )
        |> as_fn,
      ctx,
    )
  }

  // No such post.
  assert raise_hand(did, "no-such-rkey", as_bob, []).status == 404

  // Bob raises a hand on alice's post.
  let res =
    raise_hand(did, rkey, as_bob, [
      #("note", json.string("Can bring a fiber crew")),
    ])
  assert res.status == 200

  let assert [post] = going_posts(get("/api/going") |> as_alice)
  assert list.map(post.interested, fn(i) {
      #(i.did, i.offering, i.note, i.mine)
    })
    == [#("did:plc:bob", "sub", Some("Can bring a fiber crew"), False)]
  let assert [post_for_bob] = going_posts(get("/api/going") |> as_bob)
  assert list.map(post_for_bob.interested, fn(i) { i.mine }) == [True]

  // Alice can't raise a hand on her own post.
  assert raise_hand(did, rkey, as_alice, []).status == 400

  // Not signed in.
  let res =
    router.handle(
      simulate.request(
        http.Post,
        "/api/going/" <> did <> "/" <> rkey <> "/interest",
      )
        |> simulate.json_body(json.object([#("offering", json.string("sub"))])),
      ctx,
    )
  assert res.status == 401

  // Bob withdraws.
  let withdrawn =
    router.handle(
      simulate.request(
        http.Delete,
        "/api/going/" <> did <> "/" <> rkey <> "/interest",
      )
        |> as_bob,
      ctx,
    )
  assert withdrawn.status == 200
  let assert [post] = going_posts(get("/api/going") |> as_alice)
  assert post.interested == []
}

/// A valid `io.vindor.teaming.profile` record straight into the log, the
/// way `board_test` does: `board.member` must find one before a team may
/// list that did, and nothing here is testing profile publishing itself.
fn seed_profile(conn: sqlight.Connection, did: String, name: String) -> Nil {
  let raw =
    json.to_string(
      json.object([
        #("did", json.string(did)),
        #("time_us", json.int(1)),
        #("kind", json.string("commit")),
        #(
          "commit",
          json.object([
            #("rev", json.string("3l")),
            #("operation", json.string("create")),
            #("collection", json.string(teaming.nsid_profile)),
            #("rkey", json.string("self")),
            #("cid", json.string("bafyseed")),
            #(
              "record",
              json.object([
                #("$type", json.string(teaming.nsid_profile)),
                #("name", json.string(name)),
                #("createdAt", json.string("2026-12-11T12:00:00Z")),
              ]),
            ),
          ]),
        ),
      ]),
    )
  let assert Ok(event) = jetstream.parse(raw)
  let assert Ok(_) = log.append(conn, event, raw)
  Nil
}

/// Alice forms a team on a notice listing bob: bob shows invited, then
/// confirmed once he accepts; an unlisted member is refused; bob leaving
/// goes back to invited; alice moves the team through its statuses, an
/// illegal move is refused, and deleting it removes it from both sides.
pub fn forming_and_joining_a_team_moves_through_every_state_test() {
  let ctx = context("team")
  let assert Some(auth) = ctx.atproto
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    stand_in.sign_in(
      conn,
      auth,
      "session-alice",
      "did:plc:alice",
      "alice.example",
    )
  let assert Ok(Nil) =
    stand_in.sign_in(conn, auth, "session-bob", "did:plc:bob", "bob.example")
  let assert Ok(Nil) =
    stand_in.sign_in(
      conn,
      auth,
      "session-carol",
      "did:plc:carol",
      "carol.example",
    )
  seed_profile(conn, "did:plc:alice", "Alice Cabling LLC")
  seed_profile(conn, "did:plc:bob", "Bob Wireless Inc")
  seed_profile(conn, "did:plc:carol", "Carol Networks")
  let _ = sqlight.close(conn)

  let as_alice = fn(req) {
    simulate.cookie(req, "vindor_session", "session-alice", wisp.Signed)
  }
  let as_bob = fn(req) {
    simulate.cookie(req, "vindor_session", "session-bob", wisp.Signed)
  }
  let as_carol = fn(req) {
    simulate.cookie(req, "vindor_session", "session-carol", wisp.Signed)
  }
  let my_teams = fn(req) { read(ctx, req, teams_api.teams_decoder()) }

  let formed =
    router.handle(
      simulate.request(http.Post, "/api/notices/" <> notice <> "/teams")
        |> simulate.json_body(
          json.object([
            #("name", json.string("Fiber for Fort Hood")),
            #(
              "members",
              json.preprocessed_array([
                json.object([
                  #("did", json.string("did:plc:bob")),
                  #("role", json.string("sub")),
                ]),
              ]),
            ),
          ]),
        )
        |> as_alice,
      ctx,
    )
  assert formed.status == 200
  let assert Ok(uri) =
    json.parse(simulate.read_body(formed), decode.at(["uri"], decode.string))
  let assert [_, _, did, _, rkey] = string.split(uri, "/")
  let path = "/api/teams/" <> did <> "/" <> rkey

  let assert [team] = my_teams(get("/api/notices/" <> notice <> "/teams"))
  assert team.my_state == None
  assert list.map(team.members, fn(m) { #(m.did, m.state) })
    == [#("did:plc:bob", "invited")]

  let assert [team] =
    my_teams(get("/api/notices/" <> notice <> "/teams") |> as_bob)
  assert team.my_state == Some("invited")

  // Carol was never listed on the team: refused.
  let refused =
    router.handle(
      simulate.request(http.Post, path <> "/membership") |> as_carol,
      ctx,
    )
  assert refused.status == 403

  // Bob accepts: both sides show confirmed.
  let accepted =
    router.handle(
      simulate.request(http.Post, path <> "/membership") |> as_bob,
      ctx,
    )
  assert accepted.status == 200
  let assert [team] = my_teams(get("/api/me/teams") |> as_alice)
  assert #(team.my_state, list.map(team.members, fn(m) { m.state }))
    == #(Some("lead"), ["confirmed"])
  let assert [team] = my_teams(get("/api/me/teams") |> as_bob)
  assert team.my_state == Some("confirmed")

  // Bob leaves: back to invited.
  let left =
    router.handle(
      simulate.request(http.Delete, path <> "/membership") |> as_bob,
      ctx,
    )
  assert left.status == 200
  let assert [team] = my_teams(get("/api/me/teams") |> as_bob)
  assert team.my_state == Some("invited")

  // Alice moves the team along: forming → submitted → won.
  let move = fn(status) {
    router.handle(
      simulate.request(http.Put, path)
        |> simulate.json_body(json.object([#("status", json.string(status))]))
        |> as_alice,
      ctx,
    )
  }
  assert move("submitted").status == 200
  assert move("won").status == 200
  let assert [team] = my_teams(get("/api/me/teams") |> as_alice)
  assert team.status == "won"

  // Won can't go back to forming.
  assert move("forming").status == 400

  // Only the lead may change or delete it.
  let as_bob_put =
    router.handle(
      simulate.request(http.Put, path)
        |> simulate.json_body(json.object([#("status", json.string("won"))]))
        |> as_bob,
      ctx,
    )
  assert as_bob_put.status == 403

  let deleted =
    router.handle(simulate.request(http.Delete, path) |> as_alice, ctx)
  assert deleted.status == 200
  assert my_teams(get("/api/me/teams") |> as_alice) == []
  assert my_teams(get("/api/notices/" <> notice <> "/teams")) == []
}

/// Bob raises interest on alice's post: alice sees one `interest`. Alice
/// forms a team listing bob: bob sees one `teamInvite`. Bob accepts: alice
/// sees a `membershipConfirmed` beside the interest she already had. Not
/// signed in is refused with 401.
pub fn notifications_follow_interest_invites_and_confirmations_test() {
  let ctx = context("notifications")
  let assert Some(auth) = ctx.atproto
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    stand_in.sign_in(
      conn,
      auth,
      "session-alice",
      "did:plc:alice",
      "alice.example",
    )
  let assert Ok(Nil) =
    stand_in.sign_in(conn, auth, "session-bob", "did:plc:bob", "bob.example")
  seed_profile(conn, "did:plc:alice", "Alice Cabling LLC")
  seed_profile(conn, "did:plc:bob", "Bob Wireless Inc")
  let _ = sqlight.close(conn)

  let as_alice = fn(req) {
    simulate.cookie(req, "vindor_session", "session-alice", wisp.Signed)
  }
  let as_bob = fn(req) {
    simulate.cookie(req, "vindor_session", "session-bob", wisp.Signed)
  }
  let notices_for = fn(req) {
    read(ctx, req, notifications_api.notifications_decoder())
  }

  // Not signed in.
  let res = router.handle(get("/api/notifications"), ctx)
  assert res.status == 401

  // Alice posts, bob raises a hand on it.
  let posted =
    router.handle(
      simulate.request(http.Post, "/api/notices/" <> notice <> "/going")
        |> simulate.json_body(
          json.object([
            #("offering", json.string("prime")),
            #("summary", json.string("Leading this bid.")),
          ]),
        )
        |> as_alice,
      ctx,
    )
  assert posted.status == 200
  let assert [post] =
    read(ctx, get("/api/going") |> as_alice, going_api.posts_decoder())
  let post_uri = post.uri
  let assert [_, _, post_did, _, post_rkey] = string.split(post_uri, "/")

  let raised =
    router.handle(
      simulate.request(
        http.Post,
        "/api/going/" <> post_did <> "/" <> post_rkey <> "/interest",
      )
        |> simulate.json_body(json.object([#("offering", json.string("sub"))]))
        |> as_bob,
      ctx,
    )
  assert raised.status == 200

  let assert [n] = notices_for(get("/api/notifications") |> as_alice)
  assert #(n.reason, n.uri, n.author) == #("interest", post_uri, "did:plc:bob")
  assert notices_for(get("/api/notifications") |> as_bob) == []

  // Alice forms a team listing bob.
  let formed =
    router.handle(
      simulate.request(http.Post, "/api/notices/" <> notice <> "/teams")
        |> simulate.json_body(
          json.object([
            #("name", json.string("Fiber for Fort Hood")),
            #(
              "members",
              json.preprocessed_array([
                json.object([
                  #("did", json.string("did:plc:bob")),
                  #("role", json.string("sub")),
                ]),
              ]),
            ),
          ]),
        )
        |> as_alice,
      ctx,
    )
  assert formed.status == 200
  let assert Ok(team_uri) =
    json.parse(simulate.read_body(formed), decode.at(["uri"], decode.string))
  let assert [_, _, team_did, _, team_rkey] = string.split(team_uri, "/")
  let team_path = "/api/teams/" <> team_did <> "/" <> team_rkey

  let assert [n] = notices_for(get("/api/notifications") |> as_bob)
  assert #(n.reason, n.uri, n.author)
    == #("teamInvite", team_uri, "did:plc:alice")

  // Bob accepts.
  let accepted =
    router.handle(
      simulate.request(http.Post, team_path <> "/membership") |> as_bob,
      ctx,
    )
  assert accepted.status == 200

  assert notices_for(get("/api/notifications") |> as_bob) == []
  let alice_notices = notices_for(get("/api/notifications") |> as_alice)
  assert list.map(alice_notices, fn(n) { #(n.reason, n.uri, n.author) })
    == [
      #("membershipConfirmed", team_uri, "did:plc:bob"),
      #("interest", post_uri, "did:plc:bob"),
    ]
}

/// /api/me read with the page's decoder, for a visitor to the public copy
/// and for a signed-in member. Each answer is read twice, with each default
/// the page can have, so a renamed "signin" or "can_edit" can't hide behind
/// its default.
pub fn me_reads_back_for_a_visitor_and_a_member_test() {
  let ctx = router.Context(..context("me"), readonly: True)
  let read_me = fn(req) {
    let with_true = read(ctx, req, account_api.me_decoder(default: True))
    let with_false = read(ctx, req, account_api.me_decoder(default: False))
    assert with_true == with_false
    with_true
  }

  assert read_me(get("/api/me"))
    == account_api.Account(
      me: None,
      signin: True,
      can_edit: False,
      public_accounts: False,
    )

  let assert Some(auth) = ctx.atproto
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    stand_in.sign_in(conn, auth, "session-me", "did:plc:me", "me.example")
  let _ = sqlight.close(conn)
  assert read_me(
      get("/api/me")
      |> simulate.cookie("vindor_session", "session-me", wisp.Signed),
    )
    == account_api.Account(
      me: Some(account_api.Me(did: "did:plc:me", handle: "me.example")),
      signin: True,
      can_edit: True,
      public_accounts: False,
    )
}

/// With `VINDOR_PUBLIC_ACCOUNTS` on, /api/me tells the page, so the welcome
/// card can link to an outside viewer.
pub fn me_says_when_accounts_can_be_looked_up_from_outside_test() {
  let ctx = context("me-public")
  let assert Some(auth) = ctx.atproto
  let ctx =
    router.Context(
      ..ctx,
      atproto: Some(account.Auth(..auth, public_accounts: True)),
    )
  let found = read(ctx, get("/api/me"), account_api.me_decoder(default: True))
  assert found.public_accounts
}

// --- your company --------------------------------------------------------------

/// A signed-in member's context, with `pds` standing in for their server.
fn company_context(name: String, pds: going.Pds) -> router.Context {
  let ctx = router.Context(..context(name), pds: fn(_) { pds })
  let assert Some(auth) = ctx.atproto
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    stand_in.sign_in(conn, auth, "session-co", "did:plc:co", "acme.example")
  let _ = sqlight.close(conn)
  ctx
}

fn as_company_member(req: wisp.Request) -> wisp.Request {
  simulate.cookie(req, "vindor_session", "session-co", wisp.Signed)
}

fn post_company(body: json.Json) -> wisp.Request {
  simulate.request(http.Post, "/api/company")
  |> simulate.json_body(body)
  |> as_company_member
}

fn company_body(uei: String) -> json.Json {
  json.object([
    #("legal_name", json.string("  Acme Cabling LLC ")),
    #("uei", json.string(uei)),
    #("cage", json.string("1abc2")),
    #("naics", json.array(["238210", " 541512"], json.string)),
    #("website", json.string("acme.example")),
  ])
}

/// Nothing saved yet reads back as no company; saving answers with the
/// record's address, and fills the working profile's empty name and codes.
pub fn a_company_saves_and_reads_back_test() {
  let ctx = company_context("company", stand_in.pds())
  let read_company = fn(req) { read(ctx, req, company_api.answer_decoder()) }
  assert read_company(get("/api/company") |> as_company_member) == None

  let assert Some(saved) =
    read_company(post_company(company_body(" abcdefgh1234")))
  assert saved
    == company_api.Company(
      legal_name: "Acme Cabling LLC",
      uei: Some("ABCDEFGH1234"),
      cage: Some("1ABC2"),
      naics: ["238210", "541512"],
      website: Some("https://acme.example"),
      at_uri: Some("at://acme.example/io.vindor.bid.company/self"),
    )
  // The sample was not the owner's own, so a profile of theirs is started.
  let profile = read(ctx, get("/api/profile"), matches.profile_decoder())
  assert #(profile.name, profile.naics, profile.own)
    == #("Acme Cabling LLC", ["238210", "541512"], True)
}

/// A saved record is read back from the member's server, field by field.
pub fn a_saved_company_record_reads_back_from_the_members_server_test() {
  let assert Ok(value) =
    json.parse(
      "{\"$type\":\"io.vindor.bid.company\",\"legalName\":\"Acme Cabling LLC\",
        \"uei\":\"ABCDEFGH1234\",\"naics\":[\"238210\"],
        \"createdAt\":\"2026-12-23T10:00:00Z\"}",
      decode.dynamic,
    )
  let pds =
    going.Pds(..stand_in.pds(), get: fn(session, collection, rkey) {
      assert #(collection, rkey) == #("io.vindor.bid.company", "self")
      Ok(#(
        Some(repo.Stored(
          uri: "at://did:plc:co/io.vindor.bid.company/self",
          value:,
        )),
        session,
      ))
    })
  let ctx = company_context("company-get", pds)
  let found =
    read(
      ctx,
      get("/api/company") |> as_company_member,
      company_api.answer_decoder(),
    )
  assert found
    == Some(company_api.Company(
      legal_name: "Acme Cabling LLC",
      uei: Some("ABCDEFGH1234"),
      cage: None,
      naics: ["238210"],
      website: None,
      at_uri: Some("at://acme.example/io.vindor.bid.company/self"),
    ))
}

/// A bad UEI is refused in plain words before anything is written; so is a
/// company with no name, and a visitor.
pub fn a_bad_uei_is_refused_and_nothing_is_written_test() {
  let pds =
    going.Pds(..stand_in.pds(), put: fn(_, _, _, _) {
      panic as "nothing should be written"
    })
  let ctx = company_context("company-bad", pds)
  let refused = fn(req) {
    let res = router.handle(req, ctx)
    let assert Ok(message) =
      json.parse(simulate.read_body(res), decode.at(["error"], decode.string))
    #(res.status, message)
  }
  assert refused(post_company(company_body("ABCDEFGHI234")))
    == #(400, "A UEI never uses the letters I or O.")
  assert refused(post_company(company_body("ABCDEFGH123")))
    == #(400, "A UEI is 12 letters and numbers; this one has 11.")
  assert refused(post_company(json.object([#("legal_name", json.string(" "))])))
    == #(400, "Your company's legal name is needed.")
  assert router.handle(get("/api/company"), ctx).status == 401
  let visitor =
    simulate.request(http.Post, "/api/company")
    |> simulate.json_body(company_body("ABCDEFGH1234"))
  assert router.handle(visitor, ctx).status == 401
}

/// A sign-in from before the bid records were asked for is told to sign in
/// again; a record the server finds invalid comes back in its own words.
pub fn a_refused_company_write_says_what_to_do_test() {
  let refusing = fn(reason) {
    going.Pds(..stand_in.pds(), put: fn(_, _, _, _) { Error(reason) })
  }
  let status_and_message = fn(name, reason) {
    let ctx = company_context(name, refusing(reason))
    let res = router.handle(post_company(company_body("ABCDEFGH1234")), ctx)
    let assert Ok(message) =
      json.parse(simulate.read_body(res), decode.at(["error"], decode.string))
    #(res.status, message)
  }
  assert status_and_message(
      "company-scope",
      "Your account's server refused the write: ScopeMissingError missing scope",
    )
    == #(403, "Sign in again to allow company records")
  assert status_and_message(
      "company-invalid",
      "Your account's server refused the write: InvalidRecord legalName is too long",
    )
    == #(400, "legalName is too long")
}

// --- Stats --------------------------------------------------------------------

/// The Stats handler on a fresh database in memory: never the real stats.db.
fn stats_get(path: List(String), decoder: decode.Decoder(a)) -> a {
  use conn <- sqlight.with_connection(":memory:")
  let assert Ok(Nil) = stats_store.migrate(conn)
  let res = stats_api.respond(get("/api/stats"), path, conn)
  assert res.status == 200
  let assert Ok(value) = json.parse(simulate.read_body(res), decoder)
  value
}

pub fn the_stats_overview_reads_back_test() {
  let got = stats_get(["index"], stats.index_decoder())
  assert list.map(got.problems, fn(card) { card.slug })
    == list.map(stats_pages.pages, fn(page) { page.slug })
  assert list.map(got.fetched, fn(pull) { pull.0 })
    == ["TxDOT bids", "Federal awards", "Subaward reports"]
  // The overview's counts add up to the review queue the page lists.
  let queue = stats_get(["review"], stats.review_decoder())
  let settled = got.review
  assert settled.in_app + settled.handled + settled.left_out + settled.yours
    == list.length(queue)
}

pub fn the_stats_source_list_reads_back_test() {
  let got = stats_get(["sources"], stats.sources_decoder())
  assert list.map(got, fn(source) { source.id })
    == list.map(catalog.sources(), fn(source) { source.id })
}

pub fn the_stats_review_queue_reads_back_test() {
  let got = stats_get(["review"], stats.review_decoder())
  assert got != []
}

pub fn every_stats_page_reads_back_test() {
  list.each(stats_pages.pages, fn(page) {
    let got = stats_get(["problem", page.slug], stats.document_decoder())
    assert got.slug == page.slug
  })
}

// --- open alternatives ---------------------------------------------------------

/// A made-up feed: one company entry, one agency entry.
const alternatives_feed = "{ \"license\": \"CC-BY-4.0\", \"generated\": \"2026-12-21\",
  \"site\": \"https://alternatives.example.org\",
  \"entries\": [ {
    \"id\": \"example-co\", \"url\": \"https://alternatives.example.org/example-co/\",
    \"title\": \"Example Co\",
    \"company\": { \"name\": \"Example Co\", \"ueis\": [\"EXAMPLEUEI01\"], \"sources\": [\"a\"] },
    \"systems\": [ { \"product\": \"Example Payroll\", \"kind\": \"payroll\", \"buyers\": [\"Example County\"], \"sources\": [\"a\"] } ],
    \"record\": [ { \"date\": \"2022-01\", \"kind\": \"dropped\", \"text\": \"the source's words\",
                  \"vendor_named\": true, \"sources\": [\"a\"] } ],
    \"alternatives\": [ { \"name\": \"OpenPay\", \"repo\": \"https://example.org/openpay\", \"license\": \"AGPL-3.0\",
                        \"maturity\": \"partial\" } ],
    \"tags\": [\"payroll\"],
    \"sources\": [ { \"id\": \"a\", \"url\": \"https://example.org/a\", \"title\": \"A\", \"publisher\": \"Example\",
                   \"accessed\": \"2026-12-21\" } ],
    \"last_checked\": \"2026-12-21\" }, {
    \"id\": \"county-permits\", \"url\": \"https://alternatives.example.org/county-permits/\",
    \"title\": \"County permits\",
    \"systems\": [ { \"product\": \"County Permit Tracker (CPT 2)\", \"kind\": \"permits\",
                   \"buyers\": [\"Example County\"], \"sources\": [\"a\"] } ],
    \"record\": [], \"alternatives\": [], \"tags\": [], \"sources\": [],
    \"last_checked\": \"2026-12-21\" } ] }"

fn with_alternatives(name: String) -> router.Context {
  let ctx = context(name)
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) = alternatives.store(conn, alternatives_feed)
  let _ = sqlight.close(conn)
  ctx
}

pub fn an_empty_feed_lists_no_alternatives_test() {
  let ctx = context("alternatives-empty")
  let found =
    read(ctx, get("/api/alternatives"), alternatives_api.listing_decoder())
  assert found
    == alternatives_api.Listing(
      site: "",
      license: "",
      generated: "",
      entries: [],
    )
}

pub fn a_stored_feed_lists_its_entries_test() {
  let ctx = with_alternatives("alternatives-list")
  let found =
    read(ctx, get("/api/alternatives"), alternatives_api.listing_decoder())
  assert found.site == "https://alternatives.example.org"
  assert found.license == "CC-BY-4.0"
  assert list.map(found.entries, fn(shown) { shown.entry.id })
    == ["example-co", "county-permits"]
  // No graph file here: no awards, and no one following yet.
  assert list.all(found.entries, fn(shown) {
    shown.awards == [] && shown.followers == 0 && shown.teammates == []
  })
}

pub fn one_alternative_reads_back_test() {
  let ctx = with_alternatives("alternatives-one")
  let shown =
    read(
      ctx,
      get("/api/alternatives/example-co"),
      alternatives_api.shown_decoder(),
    )
  assert shown.entry.title == "Example Co"
  let assert Some(company) = shown.entry.company
  assert company.ueis == ["EXAMPLEUEI01"]
}

pub fn an_unknown_alternative_is_not_found_test() {
  let ctx = with_alternatives("alternatives-unknown")
  let res = router.handle(get("/api/alternatives/no-such-entry"), ctx)
  assert res.status == 404
  let empty = context("alternatives-unknown-empty")
  let res = router.handle(get("/api/alternatives/example-co"), empty)
  assert res.status == 404
}

pub fn a_write_to_alternatives_is_not_allowed_test() {
  let ctx = with_alternatives("alternatives-post")
  let res = router.handle(simulate.request(http.Post, "/api/alternatives"), ctx)
  assert res.status == 405
}

/// Follow an entry, follow it again, read it back signed in and signed out,
/// then stop following.
pub fn following_an_alternative_reads_back_test() {
  let ctx = with_alternatives("alternatives-follow")
  let assert Some(auth) = ctx.atproto
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    stand_in.sign_in(
      conn,
      auth,
      "session-follow",
      "did:plc:follow",
      "f.example",
    )
  let _ = sqlight.close(conn)
  let as_member = fn(req) {
    simulate.cookie(req, "vindor_session", "session-follow", wisp.Signed)
  }
  let path = "/api/alternatives/example-co"
  let follow = fn(method) {
    read(
      ctx,
      simulate.request(method, path <> "/follow") |> as_member,
      alternatives_api.shown_decoder(),
    )
  }
  let shown = fn(req) { read(ctx, req, alternatives_api.shown_decoder()) }

  let followed = follow(http.Post)
  assert #(followed.followers, followed.mine) == #(1, ["follow"])
  let seen = shown(get(path) |> as_member)
  assert #(seen.followers, seen.mine) == #(1, ["follow"])
  // Following again changes nothing.
  let again = follow(http.Post)
  assert #(again.followers, again.mine) == #(1, ["follow"])
  // Signed out: the count, but nothing is yours.
  let visitor = shown(get(path))
  assert #(visitor.followers, visitor.mine) == #(1, [])

  let left = follow(http.Delete)
  assert #(left.followers, left.mine) == #(0, [])
  let seen = shown(get(path) |> as_member)
  assert #(seen.followers, seen.mine) == #(0, [])

  let res =
    router.handle(
      simulate.request(http.Post, "/api/alternatives/no-such-entry/follow")
        |> as_member,
      ctx,
    )
  assert res.status == 404
}

/// Offer to team up on an entry: your handle is listed until you withdraw.
pub fn teaming_up_on_an_alternative_shows_your_handle_test() {
  let ctx = with_alternatives("alternatives-team")
  let assert Some(auth) = ctx.atproto
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    stand_in.sign_in(conn, auth, "session-team", "did:plc:team", "t.example")
  // Signing in for real records the handle; the stand-in does not.
  let assert Ok(Nil) =
    board.saw_handle(conn, did: "did:plc:team", handle: "t.example", time_us: 1)
  let _ = sqlight.close(conn)
  let as_member = fn(req) {
    simulate.cookie(req, "vindor_session", "session-team", wisp.Signed)
  }
  let path = "/api/alternatives/example-co"
  let team = fn(method) {
    read(
      ctx,
      simulate.request(method, path <> "/team") |> as_member,
      alternatives_api.shown_decoder(),
    )
  }

  let teamed = team(http.Post)
  assert #(teamed.teammates, teamed.mine, teamed.followers)
    == #(["t.example"], ["team"], 0)
  let visitor = read(ctx, get(path), alternatives_api.shown_decoder())
  assert #(visitor.teammates, visitor.mine) == #(["t.example"], [])

  let left = team(http.Delete)
  assert #(left.teammates, left.mine) == #([], [])
}

/// A graph holding only the awards below, built from the real schema.
fn alternatives_graph() -> String {
  let path = "build/graph-alternatives.db"
  let _ = simplifile.delete(path)
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(schema) = simplifile.read(priv <> "/graph/schema.sql")
  let assert Ok(conn) = sqlight.open(path)
  let assert Ok(Nil) = sqlight.exec(schema, conn)
  let assert Ok(Nil) =
    sqlight.exec(
      "insert into awards
         (id, key, piid, last_action_date, current_end_date,
          potential_end_date, office_code, recipient_uei, naics) values
       (1, 'k1', 'EX-ENDED', '2024-01-01', '2026-06-30', '', 'OFF1', 'EXAMPLEUEI01', '541511'),
       (2, 'k2', 'EX-FAR', '2025-01-01', '2029-12-31', '2031-12-31', '', 'EXAMPLEUEI01', ''),
       (3, 'k3', 'EX-NEAR', '2025-01-01', '2027-12-31', '', 'OFF1', 'EXAMPLEUEI01', '541511'),
       (4, 'k4', 'EX-OTHER', '2025-01-01', '2027-12-31', '', 'OFF1', 'OTHERUEI0002', '541511');
       insert into texts (id, text, kind) values
       (1, 'Operation and maintenance services to support its County Permit Tracker (CPT 2) system', 1);
       insert into awards
         (id, key, piid, last_action_date, current_end_date,
          potential_end_date, office_code, recipient_uei, naics, text_id) values
       (5, 'k5', 'EX-NAMED', '2025-01-01', '2027-11-30', '', 'OFF1', 'THIRDUEI00003', '541511', 1),
       (6, 'k6', 'EX-NAMED-ENDED', '2023-01-01', '2024-01-31', '', 'OFF1', 'THIRDUEI00003', '541511', 1);
       insert into texts_fts(texts_fts) values ('rebuild');",
      conn,
    )
  let _ = sqlight.close(conn)
  path
}

pub fn an_award_ending_in_a_year_is_in_its_rebid_window_and_one_in_three_is_not_test() {
  let graph = alternatives_graph()
  let held = alternatives.awards(graph, ["EXAMPLEUEI01"], "2026-12-22")
  // The ended award and another company's are left out; soonest end first.
  assert held
    == [
      alternatives_api.Award(
        piid: "EX-NEAR",
        office: Some("OFF1"),
        naics: Some("541511"),
        current_end: Some("2027-12-31"),
        potential_end: None,
        rebid_window: True,
      ),
      alternatives_api.Award(
        piid: "EX-FAR",
        office: None,
        naics: None,
        current_end: Some("2029-12-31"),
        potential_end: Some("2031-12-31"),
        rebid_window: False,
      ),
    ]
  assert alternatives.awards(
      "build/no-graph.db",
      ["EXAMPLEUEI01"],
      "2026-12-22",
    )
    == []
}

/// The award below names the entry's system in its own description.
fn named_award(piid: String) -> alternatives_api.Award {
  alternatives_api.Award(
    piid:,
    office: Some("OFF1"),
    naics: Some("541511"),
    current_end: Some("2027-11-30"),
    potential_end: None,
    rebid_window: True,
  )
}

pub fn an_agency_entry_lists_the_live_award_whose_description_names_its_system_test() {
  let graph = alternatives_graph()
  let found =
    alternatives.named_awards(
      graph,
      ["County Permit Tracker (CPT 2)"],
      "2026-12-22",
    )
  assert found == [named_award("EX-NAMED")]
}

pub fn an_ended_award_naming_the_system_is_left_out_test() {
  let graph = alternatives_graph()
  let found =
    alternatives.named_awards(
      graph,
      ["County Permit Tracker (CPT 2)"],
      "2026-12-22",
    )
  assert list.all(found, fn(award) { award.piid != "EX-NAMED-ENDED" })
}

pub fn a_company_entry_gets_no_awards_by_description_test() {
  let ctx = with_alternatives("alternatives-named-company")
  let shown =
    read(
      ctx,
      get("/api/alternatives/example-co"),
      alternatives_api.shown_decoder(),
    )
  assert shown.named == []
}

pub fn an_agency_entry_reads_back_its_named_awards_test() {
  let ctx = with_alternatives("alternatives-named-agency")
  let graph = alternatives_graph()
  let ctx = router.Context(..ctx, graph: graph)
  let shown =
    read(
      ctx,
      get("/api/alternatives/county-permits"),
      alternatives_api.shown_decoder(),
    )
  assert shown.named == [named_award("EX-NAMED")]
  assert shown.awards == []
}

// --- news for followers ---------------------------------------------------------

/// Sign in a stand-in member and follow example-co as them. Returns how to
/// send a request as that member.
fn follow_example_co(
  ctx: router.Context,
  name: String,
) -> fn(wisp.Request) -> wisp.Request {
  let assert Some(auth) = ctx.atproto
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    stand_in.sign_in(
      conn,
      auth,
      "session-" <> name,
      "did:plc:" <> name,
      name <> ".example",
    )
  let _ = sqlight.close(conn)
  let as_member = fn(req) {
    simulate.cookie(req, "vindor_session", "session-" <> name, wisp.Signed)
  }
  let _ =
    read(
      ctx,
      simulate.request(http.Post, "/api/alternatives/example-co/follow")
        |> as_member,
      alternatives_api.shown_decoder(),
    )
  as_member
}

fn news_of(
  ctx: router.Context,
  as_member: fn(wisp.Request) -> wisp.Request,
) -> List(alternatives_api.News) {
  read(
    ctx,
    get("/api/alternatives/news") |> as_member,
    alternatives_api.news_list_decoder(),
  ).items
}

fn refresh_news(ctx: router.Context, graph: String, today: String) -> Int {
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(added) = news.refresh(conn, graph, today)
  let _ = sqlight.close(conn)
  added
}

/// What was on the record when the member followed is not news; an event
/// added after is, once; and stopping following drops it all.
pub fn a_new_record_event_is_news_for_a_follower_once_test() {
  let ctx = with_alternatives("news-event")
  let as_member = follow_example_co(ctx, "news-event")
  assert news_of(ctx, as_member) == []
  assert refresh_news(ctx, ctx.graph, "2026-12-22") == 0

  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    alternatives.store(
      conn,
      string.replace(
        alternatives_feed,
        "\"record\": [ { \"date\": \"2022-01\"",
        "\"record\": [ { \"date\": \"2026-12\", \"kind\": \"outage\", \"text\": \"down a week\",
                  \"vendor_named\": true, \"sources\": [\"a\"] },
                { \"date\": \"2022-01\"",
      ),
    )
  let _ = sqlight.close(conn)
  assert refresh_news(ctx, ctx.graph, "2026-12-23") == 1
  let assert [item] = news_of(ctx, as_member)
  assert #(item.entry, item.title, item.found)
    == #("example-co", "Example Co", "2026-12-23")
  let assert alternatives_api.NewEvent(event) = item.what
  assert #(event.date, event.kind, event.text)
    == #("2026-12", "outage", "down a week")
  // The next refresh finds nothing new.
  assert refresh_news(ctx, ctx.graph, "2026-12-24") == 0
  assert list.length(news_of(ctx, as_member)) == 1

  let _ =
    read(
      ctx,
      simulate.request(http.Delete, "/api/alternatives/example-co/follow")
        |> as_member,
      alternatives_api.shown_decoder(),
    )
  assert refresh_news(ctx, ctx.graph, "2026-12-25") == 0
  assert news_of(ctx, as_member) == []
  let assert Ok(conn) = db.open(ctx.db_path)
  assert db.scalar(
      conn,
      "select (select count(*) from follow_watch)
         + (select count(*) from follow_news)",
      [],
    )
    == 0
  let _ = sqlight.close(conn)
}

/// An award already in its rebid window when the member started following
/// is not news; one that enters the window later is.
pub fn an_award_entering_its_rebid_window_is_news_for_a_follower_test() {
  let ctx =
    router.Context(
      ..with_alternatives("news-rebid"),
      graph: alternatives_graph(),
    )
  let as_member = follow_example_co(ctx, "news-rebid")
  // Take the baseline again as of mid-2026, when EX-NEAR (ending
  // 2027-12-31) is more than 540 days out.
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    sqlight.exec("delete from follow_watch; delete from follow_news;", conn)
  let _ = sqlight.close(conn)
  assert refresh_news(ctx, ctx.graph, "2026-06-01") == 0
  assert news_of(ctx, as_member) == []

  assert refresh_news(ctx, ctx.graph, "2026-12-22") == 1
  let assert [item] = news_of(ctx, as_member)
  assert item.key == "rebid:EX-NEAR:2027-12-31"
  let assert alternatives_api.RebidWindow(award) = item.what
  assert #(award.piid, award.current_end, award.rebid_window)
    == #("EX-NEAR", Some("2027-12-31"), True)
}

pub fn a_visitor_has_no_news_and_a_copy_without_sign_in_has_none_to_ask_test() {
  let ctx = with_alternatives("news-visitor")
  let found =
    read(
      ctx,
      get("/api/alternatives/news"),
      alternatives_api.news_list_decoder(),
    )
  assert found.items == []
  let off = router.Context(..ctx, atproto: None)
  let res = router.handle(get("/api/alternatives/news"), off)
  assert res.status == 404
}

// --- open candidates -------------------------------------------------------------

/// A graph of a few awards at two offices, as of 2026-12-22: one with all
/// four signals (its company's first award at the office, long ended,
/// started in 2014), one with two, one with one, one with none, and a live
/// award that is not software.
fn candidates_graph() -> String {
  let path = "build/graph-candidates.db"
  let _ = simplifile.delete(path)
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(schema) = simplifile.read(priv <> "/graph/schema.sql")
  let assert Ok(conn) = sqlight.open(path)
  let assert Ok(Nil) = sqlight.exec(schema, conn)
  let assert Ok(Nil) =
    sqlight.exec(
      "insert into offices (code, name, agency) values
         ('OFF1', 'Test Office One', 'Department of Testing'),
         ('OFF2', 'Test Office Two', 'Department of Examples');
       insert into companies (uei, name) values ('HOLDERUEI001', 'Holder Co');
       insert into texts (id, text, kind) values
         (1, 'Case management system
second line', 1);
       insert into awards
         (id, key, piid, last_action_date, start_date, current_end_date,
          potential_end_date, office_code, recipient_uei, naics, psc,
          extent_competed, offers, text_id) values
       (1, 'k1', 'OC-ALL4', '2026-10-01', '2022-01-01', '2027-09-30', '', 'OFF1', 'HOLDERUEI001', '541511', 'DA01', 'C', 1, 1),
       (2, 'k2', 'OC-ENDED', '2021-10-01', '2014-05-01', '2020-01-31', '', 'OFF1', 'HOLDERUEI001', '541511', 'DA01', 'A', 3, null),
       (3, 'k3', 'OC-TWO', '2025-01-01', '2024-01-01', '2028-01-31', '', 'OFF2', 'OTHERUEI0002', '541512', '7030', 'A', 1, null),
       (4, 'k4', 'OC-ONE', '2025-01-01', '2025-01-01', '2031-01-01', '', 'OFF1', 'OTHERUEI0002', '541519', 'R408', 'B', null, null),
       (5, 'k5', 'OC-NONE', '2025-01-01', '2025-01-01', '2030-12-31', '', 'OFF2', 'OTHERUEI0002', '518210', 'R499', 'A', 3, null),
       (6, 'k6', 'OC-BUILD', '2025-01-01', '2025-01-01', '2027-06-30', '', 'OFF2', 'OTHERUEI0002', '236220', 'Z1AA', 'C', 1, null);",
      conn,
    )
  let _ = sqlight.close(conn)
  path
}

fn with_candidates(name: String) -> router.Context {
  let ctx = context(name)
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(4) = candidates.build(conn, candidates_graph(), "2026-12-22")
  let _ = sqlight.close(conn)
  ctx
}

fn piids(listing: open_candidates_api.Listing) -> List(String) {
  list.map(listing.candidates, fn(c) { c.piid })
}

pub fn open_candidates_are_ranked_by_how_many_reasons_they_have_test() {
  let ctx = with_candidates("candidates-ranked")
  let found =
    read(
      ctx,
      get("/api/open-candidates?limit=5"),
      open_candidates_api.listing_decoder(),
    )
  assert piids(found) == ["OC-ALL4", "OC-TWO", "OC-ONE", "OC-NONE"]
  assert found.total == 4
  assert found.counts
    == open_candidates_api.Counts(
      live_software: 4,
      not_competed: 2,
      one_offer: 2,
      offices: 2,
      rebid_soon: 2,
      two_or_more: 2,
    )
  assert found.agencies
    == [#("Department of Examples", 2), #("Department of Testing", 2)]
  assert found.rules_version == core_candidates.rules_version
  assert #(found.data_from, found.data_to) == #("2021-10-01", "2026-10-01")
  assert found.built != ""
  let assert [first, second, ..] = found.candidates
  assert first
    == open_candidates_api.Candidate(
      piid: "OC-ALL4",
      office_code: "OFF1",
      office_name: "Test Office One",
      agency: "Department of Testing",
      text: "Case management system",
      uei: "HOLDERUEI001",
      company: "Holder Co",
      naics: "541511",
      psc: "DA01",
      end_date: "2027-09-30",
      signals: [
        #("custom", "Custom software work (NAICS 541511)"),
        #("one_way_in", "Not competed, one offer"),
        #("long_hold", "Same company at this office since 2014"),
        #("rebid_soon", "Ends 2027-09: rebid likely in 2027"),
      ],
      cited_entry: "",
      buyers: [],
    )
  assert second.signals
    == [
      #("one_way_in", "One offer"),
      #("rebid_soon", "Ends 2028-01: rebid likely in 2028"),
    ]
}

pub fn open_candidates_filter_by_signal_and_agency_test() {
  let ctx = with_candidates("candidates-filter")
  let one_way =
    read(
      ctx,
      get("/api/open-candidates?signal=one_way_in"),
      open_candidates_api.listing_decoder(),
    )
  assert piids(one_way) == ["OC-ALL4", "OC-TWO", "OC-ONE"]
  assert one_way.total == 3
  // The headline counts are over every candidate, whatever the filter.
  assert one_way.counts.live_software == 4
  let at_testing =
    read(
      ctx,
      get(
        "/api/open-candidates?agency=Department%20of%20Testing&limit=1&offset=1",
      ),
      open_candidates_api.listing_decoder(),
    )
  assert piids(at_testing) == ["OC-ONE"]
  assert at_testing.total == 2
  // The agencies for the filter are over every candidate too.
  assert at_testing.agencies
    == [#("Department of Examples", 2), #("Department of Testing", 2)]
  let rebid_at_examples =
    read(
      ctx,
      get(
        "/api/open-candidates?agency=Department%20of%20Examples&signal=rebid_soon",
      ),
      open_candidates_api.listing_decoder(),
    )
  assert piids(rebid_at_examples) == ["OC-TWO"]
  assert rebid_at_examples.total == 1
}

pub fn an_unknown_signal_is_a_bad_request_test() {
  let ctx = with_candidates("candidates-bad-signal")
  let res = router.handle(get("/api/open-candidates?signal=cheap"), ctx)
  assert res.status == 400
  let res =
    router.handle(simulate.request(http.Post, "/api/open-candidates"), ctx)
  assert res.status == 405
}

pub fn without_a_graph_the_candidates_built_before_stay_test() {
  let ctx = with_candidates("candidates-no-graph")
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Error(_) =
    candidates.build(conn, "build/no-graph.db", "2026-12-22")
  let _ = sqlight.close(conn)
  let found =
    read(
      ctx,
      get("/api/open-candidates"),
      open_candidates_api.listing_decoder(),
    )
  assert found.total == 4
  let empty =
    read(
      context("candidates-never-built"),
      get("/api/open-candidates"),
      open_candidates_api.listing_decoder(),
    )
  assert #(empty.total, empty.candidates, empty.built) == #(0, [], "")
}

/// A graph of two live software awards, one held by the alternatives
/// feed's company (`EXAMPLEUEI01`), one held by a company the feed never
/// names.
fn candidates_entry_graph() -> String {
  let path = "build/graph-candidates-entry.db"
  let _ = simplifile.delete(path)
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(schema) = simplifile.read(priv <> "/graph/schema.sql")
  let assert Ok(conn) = sqlight.open(path)
  let assert Ok(Nil) = sqlight.exec(schema, conn)
  let assert Ok(Nil) =
    sqlight.exec(
      "insert into offices (code, name, agency) values
         ('OFF1', 'Test Office One', 'Department of Testing');
       insert into awards
         (id, key, piid, last_action_date, start_date, current_end_date,
          potential_end_date, office_code, recipient_uei, naics, psc,
          extent_competed, offers, text_id) values
       (1, 'k1', 'OC-CITED', '2026-10-01', '2025-01-01', '2027-09-30', '', 'OFF1', 'EXAMPLEUEI01', '541511', 'DA01', 'A', 3, null),
       (2, 'k2', 'OC-UNCITED', '2026-10-01', '2025-01-01', '2027-09-30', '', 'OFF1', 'OTHERUEI0002', '541511', 'DA01', 'A', 3, null);",
      conn,
    )
  let _ = sqlight.close(conn)
  path
}

fn with_candidates_and_feed(name: String) -> router.Context {
  let ctx = context(name)
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) = alternatives.store(conn, alternatives_feed)
  let assert Ok(2) =
    candidates.build(conn, candidates_entry_graph(), "2026-12-22")
  let _ = sqlight.close(conn)
  ctx
}

pub fn open_candidates_narrowed_to_a_named_entry_gets_the_cited_signal_test() {
  let ctx = with_candidates_and_feed("candidates-entry")
  let found =
    read(
      ctx,
      get("/api/open-candidates?entry=example-co"),
      open_candidates_api.listing_decoder(),
    )
  assert piids(found) == ["OC-CITED"]
  assert found.total == 1
  let assert [candidate] = found.candidates
  assert candidate.cited_entry == "example-co"
  assert list.any(candidate.signals, fn(s) { s.0 == "cited" })
}

pub fn an_unknown_entry_id_lists_nothing_test() {
  let ctx = with_candidates_and_feed("candidates-entry-unknown")
  let found =
    read(
      ctx,
      get("/api/open-candidates?entry=no-such-entry"),
      open_candidates_api.listing_decoder(),
    )
  assert found.total == 0
  assert found.candidates == []
}

/// A 256-dimension unit vector along `x` and `y`: `a` of the first axis,
/// the rest on the second, stored as the graph stores one.
fn axis_vector(a: Float) -> BitArray {
  let assert Ok(b) = float.square_root(1.0 -. a *. a)
  embed.quantize([a, b, ..list.repeat(0.0, 254)])
}

/// A graph for the shared-need signal, as of 2026-12-22: one candidate
/// text at OFF1 ('Case management system', with two of signals 1 to 4), the
/// same text bought at OFF2, close texts (cosine about 0.90) bought at OFF3
/// and OFF4, a text at cosine about 0.75 at OFF5 (below the cutoff), an
/// unrelated text at OFF6, and a close text whose award has
/// ended at OFF7. Three other offices buy similar work.
fn candidates_shared_graph(name: String) -> String {
  let path = "build/graph-candidates-" <> name <> ".db"
  let _ = simplifile.delete(path)
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(schema) = simplifile.read(priv <> "/graph/schema.sql")
  let assert Ok(conn) = sqlight.open(path)
  let assert Ok(Nil) = sqlight.exec(schema, conn)
  let assert Ok(Nil) =
    sqlight.exec(
      "insert into offices (code, name, agency) values
         ('OFF1', 'Test Office One', 'Department of Testing'),
         ('OFF2', 'Test Office Two', 'Department of Testing'),
         ('OFF3', 'Test Office Three', 'Department of Testing'),
         ('OFF4', 'Test Office Four', 'Department of Testing'),
         ('OFF5', 'Test Office Five', 'Department of Testing'),
         ('OFF6', 'Test Office Six', 'Department of Testing'),
         ('OFF7', 'Test Office Seven', 'Department of Testing');
       insert into texts (id, text, kind) values
         (1, 'Case management system', 1),
         (2, 'Case management software', 1),
         (3, 'Case tracking system', 1),
         (4, 'Software maintenance', 1),
         (5, 'Office furniture', 1),
         (6, 'Case management system support', 1);
       insert into awards
         (id, key, piid, last_action_date, start_date, current_end_date,
          potential_end_date, office_code, recipient_uei, naics, psc,
          extent_competed, offers, text_id) values
       (1, 'k1', 'OC-SHARED', '2026-10-01', '2025-01-01', '2027-09-30', '', 'OFF1', 'HOLDERUEI001', '541511', 'DA01', 'A', 3, 1),
       (2, 'k2', 'OC-SAME', '2026-10-01', '2025-01-01', '2028-01-31', '', 'OFF2', 'OTHERUEI0002', '541512', 'DA01', 'A', 3, 1),
       (3, 'k3', 'OC-CLOSE-A', '2026-10-01', '2025-01-01', '2028-01-31', '', 'OFF3', 'OTHERUEI0002', '541512', 'DA01', 'A', 3, 2),
       (4, 'k4', 'OC-CLOSE-B', '2026-10-01', '2025-01-01', '2028-01-31', '', 'OFF4', 'OTHERUEI0002', '541512', 'DA01', 'A', 3, 3),
       (5, 'k5', 'OC-NEAR', '2026-10-01', '2025-01-01', '2028-01-31', '', 'OFF5', 'OTHERUEI0002', '541512', 'DA01', 'A', 3, 4),
       (6, 'k6', 'OC-FAR', '2026-10-01', '2025-01-01', '2028-01-31', '', 'OFF6', 'OTHERUEI0002', '541512', 'DA01', 'A', 3, 5),
       (7, 'k7', 'OC-ENDED', '2021-10-01', '2019-01-01', '2020-01-31', '', 'OFF7', 'OTHERUEI0002', '541512', 'DA01', 'A', 3, 6);",
      conn,
    )
  [
    #(1, axis_vector(1.0)),
    #(2, axis_vector(0.9)),
    #(3, axis_vector(0.9)),
    #(4, axis_vector(0.75)),
    #(5, axis_vector(0.0)),
    #(6, axis_vector(0.9)),
  ]
  |> list.each(fn(row) {
    let assert Ok(_) =
      sqlight.query(
        "insert into vectors values (?, ?)",
        on: conn,
        with: [sqlight.int(row.0), sqlight.blob(row.1)],
        expecting: decode.success(Nil),
      )
  })
  let _ = sqlight.close(conn)
  path
}

fn pairs(graph: String) -> List(#(Int, Int)) {
  let assert Ok(conn) = sqlight.open(graph)
  let assert Ok(found) =
    sqlight.query(
      "select text_id, neighbour_id from text_neighbours
       order by text_id, neighbour_id",
      on: conn,
      with: [],
      expecting: {
        use a <- decode.field(0, decode.int)
        use b <- decode.field(1, decode.int)
        decode.success(#(a, b))
      },
    )
  let _ = sqlight.close(conn)
  found
}

pub fn graph_neighbours_keep_each_texts_closest_and_pick_up_where_they_stopped_test() {
  let graph = candidates_shared_graph("neighbours")
  let assert Ok(conn) = sqlight.open(graph)
  // Text 6 is only on an ended award, so it is not compared.
  assert neighbours.fill(conn, "2026-12-22", 2, fn(_) { Nil }) == 5
  assert neighbours.fill(conn, "2026-12-22", 2, fn(_) { Nil }) == 0
  // Each text with itself and its two closest at 0.80 or more: 1 has 2 and
  // 3 (0.90; 4 is 0.75); 2 and 3 have each other (the same vector) and 4
  // (about 0.96) ahead of 1 (0.90); 4 has 2 and 3; 5 has none.
  assert pairs(graph)
    == [
      #(1, 1),
      #(1, 2),
      #(1, 3),
      #(2, 2),
      #(2, 3),
      #(2, 4),
      #(3, 2),
      #(3, 3),
      #(3, 4),
      #(4, 2),
      #(4, 3),
      #(4, 4),
      #(5, 5),
    ]
  // A text added later is compared on the next run and finds 5; 5, compared
  // before, does not learn of it.
  let assert Ok(Nil) =
    sqlight.exec(
      "insert into texts (id, text, kind) values (7, 'Office chairs', 1);
       insert into awards
         (id, key, piid, last_action_date, start_date, current_end_date,
          potential_end_date, office_code, recipient_uei, naics, psc,
          extent_competed, offers, text_id) values
       (8, 'k8', 'OC-LATER', '2026-11-01', '2025-01-01', '2028-01-31', '', 'OFF6', 'OTHERUEI0002', '541512', 'DA01', 'A', 3, 7)",
      conn,
    )
  let assert Ok(_) =
    sqlight.query(
      "insert into vectors values (?, ?)",
      on: conn,
      with: [sqlight.int(7), sqlight.blob(axis_vector(0.0))],
      expecting: decode.success(Nil),
    )
  assert neighbours.fill(conn, "2026-12-22", 2, fn(_) { Nil }) == 1
  let _ = sqlight.close(conn)
  let found = pairs(graph)
  assert list.contains(found, #(7, 5))
  assert list.contains(found, #(7, 7))
  assert !list.contains(found, #(5, 7))
}

pub fn open_candidates_count_the_other_offices_that_buy_similar_work_test() {
  let graph = candidates_shared_graph("shared")
  let assert Ok(graph_conn) = sqlight.open(graph)
  let assert 5 =
    neighbours.fill(
      graph_conn,
      "2026-12-22",
      core_candidates.shared_need_kept,
      fn(_) { Nil },
    )
  let _ = sqlight.close(graph_conn)
  let ctx = context("candidates-shared")
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(6) = candidates.build(conn, graph, "2026-12-22")
  let _ = sqlight.close(conn)
  let found =
    read(
      ctx,
      get("/api/open-candidates?signal=shared_need"),
      open_candidates_api.listing_decoder(),
    )
  // OC-SHARED's text is bought at OFF2 and close texts at OFF3 and OFF4:
  // three other offices. OFF5's text is below the shown cutoff, OFF6's is
  // unrelated and OFF7's award has ended. The close texts (2 and 3) are
  // also close to OFF5's, so their awards count four. OC-NEAR's text has
  // only two other buyers at 0.80, so it gets no signal.
  assert piids(found) == ["OC-SHARED", "OC-CLOSE-A", "OC-CLOSE-B", "OC-SAME"]
  assert found.total == 4
  let assert [shared, close, _, _] = found.candidates
  assert shared.signals
    == [
      #("custom", "Custom software work (NAICS 541511)"),
      #("rebid_soon", "Ends 2027-09: rebid likely in 2027"),
      #("shared_need", "3 other offices buy similar work"),
    ]
  assert list.contains(close.signals, #(
    "shared_need",
    "4 other offices buy similar work",
  ))
  // The page names them, closest first (the same text at OFF2, then the
  // close texts, by name), never the candidate's own office.
  assert shared.buyers
    == [
      #("Test Office Two", "Department of Testing"),
      #("Test Office Four", "Department of Testing"),
      #("Test Office Three", "Department of Testing"),
    ]
  assert list.length(close.buyers) == 4
  assert !list.contains(close.buyers, #(
    "Test Office Three",
    "Department of Testing",
  ))
  let all =
    read(
      ctx,
      get("/api/open-candidates"),
      open_candidates_api.listing_decoder(),
    )
  assert piids(all)
    == ["OC-SHARED", "OC-CLOSE-A", "OC-CLOSE-B", "OC-SAME", "OC-FAR", "OC-NEAR"]
  let assert Ok(near) = list.find(all.candidates, fn(c) { c.piid == "OC-NEAR" })
  assert !list.any(near.signals, fn(s) { s.0 == "shared_need" })
  assert near.buyers == []
  let assert Ok(same) = list.find(all.candidates, fn(c) { c.piid == "OC-SAME" })
  assert !list.contains(same.buyers, #(
    "Test Office Two",
    "Department of Testing",
  ))
}

pub fn a_candidate_names_at_most_ten_other_offices_closest_first_test() {
  let buyer = fn(i: Int, cos: Float) {
    let code = "OFF" <> int.to_string(i)
    candidates.Buyer(
      code:,
      name: "Office " <> int.to_string(100 + i),
      agency: "",
      cos:,
    )
  }
  let found =
    candidates.closest_buyers(
      [
        buyer(0, 1.0),
        ..list.map([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12], fn(i) {
          buyer(i, 0.8 +. int.to_float(i % 3) /. 100.0)
        })
      ],
      "OFF0",
    )
  assert list.length(found) == candidates.max_buyers
  assert !list.any(found, fn(b) { b.code == "OFF0" })
  // 0.82 first (2, 5, 8, 11 by name), then 0.81 (1, 4, 7, 10), then 0.80.
  assert list.map(found, fn(b) { b.code })
    == [
      "OFF2", "OFF5", "OFF8", "OFF11", "OFF1", "OFF4", "OFF7", "OFF10", "OFF3",
      "OFF6",
    ]
}

pub fn a_graph_without_text_neighbours_still_builds_without_the_signal_test() {
  let graph = candidates_shared_graph("no-neighbours")
  let assert Ok(graph_conn) = sqlight.open(graph)
  let assert Ok(Nil) = sqlight.exec("drop table text_neighbours", graph_conn)
  let _ = sqlight.close(graph_conn)
  let ctx = context("candidates-no-neighbours")
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(6) = candidates.build(conn, graph, "2026-12-22")
  let _ = sqlight.close(conn)
  let found =
    read(
      ctx,
      get("/api/open-candidates?signal=shared_need"),
      open_candidates_api.listing_decoder(),
    )
  assert found.total == 0
  assert found.candidates == []
}

fn sf_row(
  contract_no: String,
  title: String,
  department: String,
  prime_contractor: String,
  supplier: String,
  constituent: String,
  software: Bool,
) -> sf_contracts.Row {
  sf_contracts.Row(
    contract_no:,
    title:,
    term_start: "2024-01-01",
    term_end: "2027-01-01",
    contract_type: "",
    authority: "General",
    department_code: "DPW",
    department:,
    prime_contractor:,
    supplier:,
    lbe_status: "",
    constituent:,
    scope: "",
    sole_source: False,
    software:,
  )
}

pub fn sf_contracts_read_back_test() {
  let ctx = context("sf-contracts")
  let assert Ok(conn) = db.open(ctx.db_path)
  let rows = [
    sf_row(
      "SF-1",
      "Case management software system",
      "Public Works",
      "Acme Software Inc",
      "Acme Software Inc",
      "Prime Contractor",
      True,
    ),
    sf_row(
      "SF-1",
      "Case management software system",
      "Public Works",
      "Acme Software Inc",
      "Beta Sub LLC",
      "Subcontractor",
      True,
    ),
    sf_row(
      "SF-2",
      "Janitorial services agreement",
      "General Services",
      "Clean Co",
      "Clean Co",
      "Prime Contractor",
      False,
    ),
  ]
  let assert Ok(Nil) = sf_contracts.store(conn, rows, "2026-12-20")
  let _ = sqlight.close(conn)
  let found =
    read(
      ctx,
      get("/api/sf-contracts?limit=12"),
      sf_contracts_api.listing_decoder(),
    )
  assert found.as_of == "2026-12-20"
  assert found.total == 1
  let assert [contract] = found.contracts
  assert contract.contract_no == "SF-1"
  assert contract.team == ["Beta Sub LLC"]
  assert !list.any(found.contracts, fn(c) { c.contract_no == "SF-2" })
}

pub fn an_unknown_sf_signal_is_a_bad_request_test() {
  let ctx = context("sf-contracts-bad-signal")
  let res = router.handle(get("/api/sf-contracts?signal=cheap"), ctx)
  assert res.status == 400
}

// --- while you describe your business -------------------------------------------

fn look_at(ctx: router.Context, text: String) -> look.Look {
  read(
    ctx,
    simulate.request(http.Post, "/api/look")
      |> simulate.json_body(look.ask_body(text, ["541512"])),
    look.look_decoder(),
  )
}

/// Real words beat brochure words, the graph links only notices it shows, and
/// nothing about the text is stored or logged, on the public copy too.
pub fn a_description_is_looked_at_and_not_kept_test() {
  let ctx = router.Context(..context("look"), readonly: True)
  let assert Ok(conn) = db.open(ctx.db_path)
  let work = [
    #("Roof repair at an elementary school", "Repair commercial roofs."),
    #("Roof replacement, warehouse 4", "Replace two commercial roofs."),
    #("Network design for a health clinic", "Design network and data systems."),
    #("Data systems for a health office", "Data systems, network included."),
  ]
  list.each(["a", "b", "c", "d"], fn(copy) {
    list.index_map(work, fn(w, i) {
      let other = i % 2 == 0 && copy != "a"
      db.put_contract(
        conn,
        Contract(
          ..open_notice(),
          id: "look-" <> copy <> int.to_string(i),
          title: case other {
            True -> "Lawn mowing, area " <> copy
            False -> w.0
          },
          description: case other {
            True -> "Mow grass and trim hedges."
            False -> w.1
          },
        ),
        "h",
        "2026-12-01",
      )
    })
  })
  let _ = db.embed_missing(conn, ctx.model)
  let _ = sqlight.close(conn)
  let events = fn() {
    let assert Ok(conn) = db.open(ctx.db_path)
    let n = db.count(conn, "events") + db.count(conn, "jev_cache")
    let _ = sqlight.close(conn)
    n
  }
  let before = events()
  let brochure =
    look_at(ctx, "We are a passionate leader in innovative solutions.")
  let real =
    look_at(
      ctx,
      "We repair commercial roofs on schools, and design network and data systems for health offices.",
    )
  assert brochure.score == 0.0
  assert brochure.words == []
  assert real.score >. 0.35
  assert list.length(real.nodes) == 12
  let ids = list.map(real.nodes, fn(n) { n.id })
  assert list.all(real.nodes, fn(n) {
    list.length(n.alike) == 2
    && list.all(n.alike, fn(id) { id != n.id && list.contains(ids, id) })
  })
  assert look_at(ctx, "   ") == look.Look(score: 0.0, words: [], nodes: [])
  assert events() == before
}

/// The bar and the graph are about the notices Matches will show.
pub fn the_look_and_the_matches_find_the_same_notices_test() {
  let ctx = context("look-same")
  let text = "Network cabling and help desk support for federal offices"
  let sent =
    matches.Profile("Any Name Roofing", text, ["541512"], [], [], True, False)
  let found =
    read(
      ctx,
      simulate.request(http.Post, "/api/matches?limit=12")
        |> simulate.json_body(matches.profile_body(sent)),
      matches.matches_decoder(),
    )
  let ids = fn(l) { list.sort(l, string.compare) }
  assert ids(list.map(found.matches, fn(m) { m.contract.id }))
    == ids(list.map(look_at(ctx, text).nodes, fn(n) { n.id }))
}

pub fn without_a_graph_the_companies_are_not_loaded_test() {
  let ctx = context("look-companies")
  assert read(
      ctx,
      simulate.request(http.Post, "/api/look/companies")
        |> simulate.json_body(look.ask_body("janitorial", [])),
      look.companies_decoder(),
    )
    == look.Companies(loaded: False, primes: [], winners: [])
}
