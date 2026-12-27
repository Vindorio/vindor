//// Members on the public copy: each signed-in account has its own profile,
//// a visitor has the sample and cannot write, and a member's writes stop at
//// their own profile. See docs/prd/members.md, step 1.

import gleam/dynamic/decode
import gleam/http
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import simplifile
import sqlight
import stand_in
import vindor/atproto/account
import vindor/atproto/board
import vindor/atproto/log
import vindor/atproto/repo
import vindor/config
import vindor/db
import vindor/embed/vectors
import vindor/matching/matcher
import vindor/matching/members
import vindor/ops/ingest
import vindor/web/router
import vindor_core/atproto/jetstream
import vindor_core/contract.{type Contract, Contract}
import wisp
import wisp/simulate

// --- setting up ----------------------------------------------------------------

/// A fresh database for one test, seeded, with sign-in on.
fn context(name: String, readonly: Bool) -> router.Context {
  let path = "build/members-" <> name <> ".db"
  list.each(["", "-wal", "-shm"], fn(suffix) {
    simplifile.delete(path <> suffix)
  })
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = db.open(path)
  let assert Ok(Nil) = db.migrate(conn)
  let assert Ok(_) = db.seed(conn, priv)
  let _ = sqlight.close(conn)
  router.Context(
    db_path: path,
    static: priv <> "/static",
    assets: priv <> "/assets",
    model:,
    jev_key: fn() { None },
    readonly:,
    outreach: None,
    atproto: Some(account.auth(None, 3000, "a secret only the tests know")),
    pds: fn(_) { stand_in.pds() },
    graph: "build/no-graph.db",
  )
}

/// Sign an account in the way a finished OAuth round trip would: a stored
/// session, and its id for the cookie.
fn sign_in(ctx: router.Context, did: String, handle: String) -> String {
  let assert Some(auth) = ctx.atproto
  let id = "session-" <> handle
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) = stand_in.sign_in(conn, auth, id, did, handle)
  let _ = sqlight.close(conn)
  id
}

fn as_member(req: wisp.Request, session: String) -> wisp.Request {
  simulate.cookie(req, "vindor_session", session, wisp.Signed)
}

fn a_profile(name: String) -> json.Json {
  json.object([
    #("name", json.string(name)),
    #("capabilities", json.string("Network cabling and wireless surveys")),
    #("naics", json.array(["238210"], json.string)),
    #("certifications", json.array(["WOSB"], json.string)),
    #("states", json.array(["tx"], json.string)),
    #("first_contract", json.bool(True)),
  ])
}

fn save(ctx: router.Context, session: String, name: String) -> wisp.Response {
  simulate.request(http.Put, "/api/profile")
  |> simulate.json_body(a_profile(name))
  |> as_member(session)
  |> router.handle(ctx)
}

/// The name and the `own` flag of the profile a request is answered with.
fn profile_seen(res: wisp.Response) -> #(String, Bool) {
  let decoder = {
    use name <- decode.field("name", decode.string)
    use own <- decode.field("own", decode.bool)
    decode.success(#(name, own))
  }
  let assert Ok(seen) = json.parse(simulate.read_body(res), decoder)
  seen
}

fn get_profile(ctx: router.Context, session: String) -> #(String, Bool) {
  simulate.request(http.Get, "/api/profile")
  |> as_member(session)
  |> router.handle(ctx)
  |> profile_seen
}

fn sample_name(ctx: router.Context) -> String {
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(sample) = db.profile(conn)
  let _ = sqlight.close(conn)
  sample.name
}

// --- the public copy -------------------------------------------------------------

pub fn a_visitor_sees_the_sample_and_cannot_save_test() {
  let ctx = context("visitor", True)
  let res = router.handle(simulate.request(http.Get, "/api/profile"), ctx)
  assert profile_seen(res) == #(sample_name(ctx), False)

  let res =
    simulate.request(http.Put, "/api/profile")
    |> simulate.json_body(a_profile("Someone Else LLC"))
    |> router.handle(ctx)
  assert res.status == 401
  assert sample_name(ctx) != "Someone Else LLC"

  let me =
    simulate.read_body(router.handle(simulate.request(http.Get, "/api/me"), ctx))
  assert string.contains(me, "\"signed_in\":false")
  assert string.contains(me, "\"signin\":true")
  assert string.contains(me, "\"can_edit\":false")
}

pub fn each_member_has_their_own_profile_test() {
  let ctx = context("two-members", True)
  let sample = sample_name(ctx)
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  let bob = sign_in(ctx, "did:plc:bob", "bob.example")

  // Before saving, a member is shown the sample, marked as not theirs.
  assert get_profile(ctx, alice) == #(sample, False)

  let res = save(ctx, alice, "Alice Cabling LLC")
  assert res.status == 200
  assert profile_seen(res) == #("Alice Cabling LLC", True)
  assert get_profile(ctx, alice) == #("Alice Cabling LLC", True)

  // Bob still has the sample, then his own. Neither touches the other's.
  assert get_profile(ctx, bob) == #(sample, False)
  assert save(ctx, bob, "Bob Wireless Inc").status == 200
  assert get_profile(ctx, bob) == #("Bob Wireless Inc", True)
  assert get_profile(ctx, alice) == #("Alice Cabling LLC", True)

  // The sample is what it was, for the next visitor.
  assert sample_name(ctx) == sample

  // The saved row carries the member's DID, whatever the request said.
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(saved) = db.member_profile(conn, "did:plc:alice")
  let _ = sqlight.close(conn)
  assert saved.did == "did:plc:alice"
  assert saved.states == ["TX"]
  assert saved.certifications == ["wosb"]

  let me =
    simulate.request(http.Get, "/api/me")
    |> as_member(alice)
    |> router.handle(ctx)
    |> simulate.read_body
  assert string.contains(me, "\"handle\":\"alice.example\"")
  assert string.contains(me, "\"can_edit\":true")
}

pub fn matches_are_for_the_members_own_profile_test() {
  let ctx = context("matches", True)
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  assert save(ctx, alice, "Alice Cabling LLC").status == 200
  let body =
    simulate.request(http.Get, "/api/matches?limit=1")
    |> as_member(alice)
    |> router.handle(ctx)
    |> simulate.read_body
  assert string.contains(body, "\"name\":\"Alice Cabling LLC\"")
  // A visitor's matches are still for the sample.
  let body =
    simulate.read_body(router.handle(
      simulate.request(http.Get, "/api/matches?limit=1"),
      ctx,
    ))
  assert string.contains(body, "\"name\":\"" <> sample_name(ctx) <> "\"")
}

/// A notice in the database that no ingest has closed yet.
fn a_listed_notice(id: String, deadline: String) -> Contract {
  Contract(
    id:,
    title: "Structured cabling and fiber for building " <> id,
    agency: "GENERAL SERVICES ADMINISTRATION",
    office: "PBS",
    kind: "Solicitation",
    naics: "238210",
    set_aside: "SBA",
    set_aside_label: "Total Small Business Set-Aside",
    state: "VA",
    deadline:,
    link: "https://sam.gov/" <> id,
    description: "Install structured cabling and fiber optic lines.",
  )
}

/// Matches, Search and the count leave out a notice whose deadline has
/// passed, though no ingest has marked it closed.
pub fn a_notice_past_its_deadline_is_not_matched_or_found_test() {
  let ctx = context("past-due", False)
  let assert Ok(conn) = db.open(ctx.db_path)
  // Listed in 1999: both were open then, and this ingest takes the sample out.
  ingest.apply(
    conn,
    [
      a_listed_notice("closed-in-2000", "2000-01-01"),
      a_listed_notice("open-until-2099", "2099-01-01"),
    ],
    "1999-12-01T06:00:00Z",
  )
  let _ = db.embed_missing(conn, ctx.model)
  let assert Ok(profile) = db.profile(conn)
  let shortlist = fn(today) {
    let #(found, pool) =
      matcher.candidates(
        conn,
        profile,
        ctx.model,
        matcher.Options(
          db_path: ctx.db_path,
          key: None,
          limit: 40,
          only: None,
          today:,
        ),
      )
    #(
      list.map(found, fn(c) { c.contract.id }) |> list.sort(string.compare),
      pool,
    )
  }
  assert shortlist("1999-12-15") == #(["closed-in-2000", "open-until-2099"], 2)
  assert shortlist("2000-01-01") == #(["closed-in-2000", "open-until-2099"], 2)
  assert shortlist("2000-01-02") == #(["open-until-2099"], 1)
  let _ = sqlight.close(conn)

  // Through the site, on today's date.
  let get = fn(path) {
    simulate.read_body(router.handle(simulate.request(http.Get, path), ctx))
  }
  assert string.contains(get("/api/status"), "\"contracts\":1,")
  let matches = get("/api/matches?limit=40")
  assert string.contains(matches, "open-until-2099")
  assert !string.contains(matches, "closed-in-2000")
  let found = get("/api/search?q=fiber%20cabling&kind=contract")
  assert string.contains(found, "open-until-2099")
  assert !string.contains(found, "closed-in-2000")
}

pub fn a_member_can_write_nothing_else_test() {
  let ctx = context("member-writes", True)
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  let refused = fn(method, path) {
    let res =
      simulate.request(method, path) |> as_member(alice) |> router.handle(ctx)
    res.status == 403 && string.contains(simulate.read_body(res), "read-only")
  }
  assert refused(http.Post, "/api/pursuits/abc")
  assert refused(http.Put, "/api/pursuits/abc")
  assert refused(http.Delete, "/api/pursuits/abc")
  assert refused(http.Post, "/api/jev/ping")
  assert refused(http.Post, "/api/jev/cache/clear")
  assert refused(http.Post, "/api/alert/send")
  assert refused(http.Post, "/api/fake/failing")
  assert refused(http.Post, "/api/stats/verdict/x/same")
}

pub fn a_write_from_another_site_is_refused_test() {
  let ctx = context("origin", True)
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  let from = fn(origin) {
    simulate.request(http.Put, "/api/profile")
    |> simulate.json_body(a_profile("Alice Cabling LLC"))
    |> simulate.header("host", "vindor.example")
    |> simulate.header("origin", origin)
    |> as_member(alice)
    |> router.handle(ctx)
  }
  assert from("https://elsewhere.example").status == 403
  assert get_profile(ctx, alice).1 == False
  assert from("https://vindor.example").status == 200
  assert get_profile(ctx, alice) == #("Alice Cabling LLC", True)
}

pub fn the_sample_is_never_published_test() {
  let ctx = context("publish", True)
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  let res =
    simulate.request(http.Post, "/api/me/profile")
    |> simulate.json_body(json.object([]))
    |> as_member(alice)
    |> router.handle(ctx)
  assert res.status == 400
  assert string.contains(simulate.read_body(res), "sample profile")

  // Signed out, the same request is refused before that.
  let res =
    simulate.request(http.Post, "/api/me/profile")
    |> simulate.json_body(json.object([]))
    |> router.handle(ctx)
  assert res.status == 401
}

pub fn a_member_publishes_their_own_profile_test() {
  let ctx = context("published", True)
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  assert save(ctx, alice, "Alice Cabling LLC").status == 200
  let res =
    simulate.request(http.Post, "/api/me/profile")
    |> simulate.json_body(json.object([]))
    |> as_member(alice)
    |> router.handle(ctx)
  assert res.status == 200
  // It is one record in her own repository, under a fixed key.
  assert string.contains(
    simulate.read_body(res),
    "\"uri\":\"at://did:plc:alice/io.vindor.teaming.profile/self\"",
  )
  // And she is a member at once, before Jetstream brings the record back.
  let members =
    simulate.request(http.Get, "/api/members")
    |> router.handle(ctx)
    |> simulate.read_body
  assert string.contains(members, "Alice Cabling LLC")
}

pub fn a_member_publishes_the_profile_their_browser_sends_test() {
  let ctx = context("published-from-body", True)
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  // Nothing saved on the server: the profile comes in the body, and its
  // name is cleaned like a saved one.
  let res =
    simulate.request(http.Post, "/api/me/profile")
    |> simulate.json_body(a_profile("  Alice Browser Cabling LLC  "))
    |> as_member(alice)
    |> router.handle(ctx)
  assert res.status == 200
  let members =
    simulate.request(http.Get, "/api/members")
    |> router.handle(ctx)
    |> simulate.read_body
  assert string.contains(members, "\"Alice Browser Cabling LLC\"")

  // Signed out, a profile in the body is refused all the same.
  let res =
    simulate.request(http.Post, "/api/me/profile")
    |> simulate.json_body(a_profile("Mallory Cabling LLC"))
    |> router.handle(ctx)
  assert res.status == 401
}

pub fn a_profile_is_capped_in_size_test() {
  let ctx = context("caps", True)
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  let res =
    simulate.request(http.Put, "/api/profile")
    |> simulate.json_body(
      json.object([
        #("name", json.string(string.repeat("n", 500))),
        #("capabilities", json.string(string.repeat("c", 9000))),
        #("naics", json.array(list.repeat("541512", 50), json.string)),
        #("certifications", json.array([], json.string)),
        #("states", json.array([string.repeat("x", 200)], json.string)),
      ]),
    )
    |> as_member(alice)
    |> router.handle(ctx)
  assert res.status == 200
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(saved) = db.member_profile(conn, "did:plc:alice")
  let _ = sqlight.close(conn)
  assert string.length(saved.name) == 200
  assert string.length(saved.capabilities) == 4000
  assert list.length(saved.naics) == 20
  assert list.map(saved.states, string.length) == [60]
}

// --- a copy on your own computer ------------------------------------------------

pub fn the_owner_needs_no_sign_in_test() {
  let ctx = context("owner", False)
  let res = router.handle(simulate.request(http.Get, "/api/profile"), ctx)
  // Until it is edited, the owner's profile is the sample too.
  assert profile_seen(res).1 == False

  let res =
    simulate.request(http.Put, "/api/profile")
    |> simulate.json_body(a_profile("My Own Firm"))
    |> router.handle(ctx)
  assert profile_seen(res) == #("My Own Firm", True)
  assert sample_name(ctx) == "My Own Firm"

  // Signed in or not, this copy has one profile: the owner's.
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  assert get_profile(ctx, alice) == #("My Own Firm", True)

  let me =
    simulate.read_body(router.handle(simulate.request(http.Get, "/api/me"), ctx))
  assert string.contains(me, "\"can_edit\":true")
}

// --- when sign-in is on -----------------------------------------------------------

pub fn sign_in_is_on_where_it_can_work_test() {
  let env = fn(pairs: List(#(String, String))) -> config.Env {
    fn(name) { list.key_find(pairs, name) }
  }
  // Your own computer: always.
  assert config.signin(env([]))
  // The public copy on a host: only once it knows its own address.
  assert !config.signin(env([#("VINDOR_READONLY", "1"), #("PORT", "8080")]))
  assert config.signin(
    env([
      #("VINDOR_READONLY", "1"),
      #("PORT", "8080"),
      #("VINDOR_OAUTH_URL", "https://vindor.example"),
    ]),
  )
  // The public copy tried out on this computer.
  assert config.signin(env([#("VINDOR_READONLY", "1")]))
  // The old variable names still count.
  assert !config.signin(env([#("VGJ_READONLY", "1"), #("PORT", "8080")]))
}

// --- members are the partners ---------------------------------------------------

/// A profile record arriving from the network, as Jetstream sends it.
fn profile_event(did: String, time_us: Int, name: String, about: String) {
  json.to_string(
    json.object([
      #("did", json.string(did)),
      #("time_us", json.int(time_us)),
      #("kind", json.string("commit")),
      #(
        "commit",
        json.object([
          #("operation", json.string("create")),
          #("collection", json.string("io.vindor.teaming.profile")),
          #("rkey", json.string("self")),
          #("cid", json.string("bafy" <> string.inspect(time_us))),
          #(
            "record",
            json.object([
              #("name", json.string(name)),
              #("capabilities", json.string(about)),
              #("naics", json.array(["238210"], json.string)),
              #("states", json.array(["TX"], json.string)),
              #("createdAt", json.string("2026-12-11T12:00:00Z")),
            ]),
          ),
        ]),
      ),
    ]),
  )
}

fn account_event(did: String, time_us: Int, active: Bool) -> String {
  json.to_string(
    json.object([
      #("did", json.string(did)),
      #("time_us", json.int(time_us)),
      #("kind", json.string("account")),
      #("account", json.object([#("active", json.bool(active))])),
    ]),
  )
}

fn arrive(conn: sqlight.Connection, raw: String) -> Nil {
  let assert Ok(event) = jetstream.parse(raw)
  let assert Ok(_) = log.append(conn, event, raw)
  Nil
}

pub fn the_partner_pool_is_the_members_once_there_are_any_test() {
  let ctx = context("pool", True)
  let assert Ok(conn) = db.open(ctx.db_path)
  let sample = list.length(db.partners(conn))
  assert sample > 1

  // Nothing has changed: the made-up sample stays.
  members.sync(conn, ctx.model)
  assert list.length(db.partners(conn)) == sample

  arrive(
    conn,
    profile_event(
      "did:plc:alice",
      100,
      "Alice Cabling LLC",
      "Structured cabling and fiber for federal buildings",
    ),
  )
  members.sync(conn, ctx.model)
  let assert [alice] = db.partners(conn)
  assert alice.did == "did:plc:alice"
  assert alice.name == "Alice Cabling LLC"
  // She can be found: she has a vector.
  assert list.any(db.vectors_of(conn, "partner"), fn(v) {
    v.0 == "did:plc:alice"
  })

  // A changed profile replaces her row.
  arrive(
    conn,
    profile_event(
      "did:plc:alice",
      200,
      "Alice Cabling & Fiber",
      "Structured cabling and fiber for federal buildings",
    ),
  )
  members.sync(conn, ctx.model)
  let assert [alice] = db.partners(conn)
  assert alice.name == "Alice Cabling & Fiber"

  // The partner search finds her, and no made-up business with her.
  let body =
    simulate.read_body(router.handle(
      simulate.request(http.Get, "/api/search?q=fiber%20cabling&kind=partner"),
      ctx,
    ))
  assert string.contains(body, "Alice Cabling & Fiber")
  assert !string.contains(body, sample_name(ctx))

  // Her account is deactivated: she leaves the pool, and with no member
  // left the sample is back.
  arrive(conn, account_event("did:plc:alice", 300, False))
  members.sync(conn, ctx.model)
  assert list.length(db.partners(conn)) == sample
  assert !list.any(db.vectors_of(conn, "partner"), fn(v) {
    v.0 == "did:plc:alice"
  })
  let _ = sqlight.close(conn)
}

// --- "I'm going for this" ---------------------------------------------------------

/// A notice this copy knows about.
fn a_notice(ctx: router.Context) -> String {
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert [contract, ..] = db.every_contract(conn)
  let _ = sqlight.close(conn)
  contract.id
}

fn go(ctx: router.Context, session: String, notice: String, body: json.Json) {
  let res =
    router.handle(
      simulate.request(http.Post, "/api/notices/" <> notice <> "/going")
        |> simulate.json_body(body)
        |> as_member(session),
      ctx,
    )
  // The sample notice's own deadline, which the write path copies in as
  // this post's expiresAt, is a fixture date that goes stale with time.
  // Push it out so these tests aren't coupled to the real calendar.
  case res.status {
    200 -> {
      let assert Ok(conn) = db.open(ctx.db_path)
      let assert Ok(_) =
        sqlight.query(
          "update net_looking_for set expires_at = '2099-01-01T00:00:00Z'
           where notice_id = ?",
          on: conn,
          with: [sqlight.text(notice)],
          expecting: decode.success(Nil),
        )
      let _ = sqlight.close(conn)
      Nil
    }
    _ -> Nil
  }
  res
}

fn a_post(offering: String, summary: String) -> json.Json {
  json.object([
    #("offering", json.string(offering)),
    #("summary", json.string(summary)),
  ])
}

/// What GET /api/going shows this caller: each post's notice, offering,
/// summary and whether it is theirs.
fn going_seen(
  ctx: router.Context,
  session: option.Option(String),
) -> List(#(String, String, String, Bool)) {
  let req = simulate.request(http.Get, "/api/going")
  let req = case session {
    Some(id) -> as_member(req, id)
    None -> req
  }
  let res = router.handle(req, ctx)
  assert res.status == 200
  let post = {
    use notice <- decode.field("notice_id", decode.string)
    use offering <- decode.field("offering", decode.string)
    use summary <- decode.field("summary", decode.string)
    use mine <- decode.field("mine", decode.bool)
    decode.success(#(notice, offering, summary, mine))
  }
  let assert Ok(posts) =
    json.parse(simulate.read_body(res), decode.at(["posts"], decode.list(post)))
  posts
}

pub fn a_member_goes_for_a_notice_and_everyone_sees_it_test() {
  let ctx = context("going", True)
  let notice = a_notice(ctx)
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  let bob = sign_in(ctx, "did:plc:bob", "bob.example")

  let res = go(ctx, alice, notice, a_post("sub", "Fiber crew, bonded"))
  assert res.status == 200
  assert string.contains(
    simulate.read_body(res),
    "at://did:plc:alice/io.vindor.teaming.lookingFor/",
  )
  // Shown at once, without waiting for Jetstream. Hers to her, not to Bob
  // or a visitor.
  assert going_seen(ctx, Some(alice))
    == [#(notice, "sub", "Fiber crew, bonded", True)]
  assert going_seen(ctx, Some(bob))
    == [#(notice, "sub", "Fiber crew, bonded", False)]
  assert going_seen(ctx, None)
    == [#(notice, "sub", "Fiber crew, bonded", False)]

  // The record is one the lexicon check accepts, on this notice, and it
  // says what she is looking for.
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert [post] =
    board.posts(conn, Some(notice), Some("2030-01-01T00:00:00Z"))
  assert post.post.seeking == "prime"
  assert post.handle == None
  let _ = sqlight.close(conn)
}

pub fn a_second_post_on_a_notice_replaces_the_first_test() {
  let ctx = context("going-again", True)
  let notice = a_notice(ctx)
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  assert go(ctx, alice, notice, a_post("sub", "Fiber crew")).status == 200
  assert go(ctx, alice, notice, a_post("prime", "Leading this one")).status
    == 200
  assert going_seen(ctx, Some(alice))
    == [#(notice, "prime", "Leading this one", True)]
}

pub fn a_member_takes_their_post_down_test() {
  let ctx = context("going-back", True)
  let notice = a_notice(ctx)
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  let bob = sign_in(ctx, "did:plc:bob", "bob.example")
  assert go(ctx, alice, notice, a_post("sub", "Fiber crew")).status == 200
  assert go(ctx, bob, notice, a_post("prime", "Network design")).status == 200

  let res =
    router.handle(
      simulate.request(http.Delete, "/api/notices/" <> notice <> "/going")
        |> as_member(alice),
      ctx,
    )
  assert res.status == 200
  assert string.contains(simulate.read_body(res), "\"removed\":1")
  // Only hers is gone.
  assert going_seen(ctx, Some(alice))
    == [#(notice, "prime", "Network design", False)]
}

pub fn a_post_is_refused_when_it_cannot_be_right_test() {
  let ctx = context("going-refused", True)
  let notice = a_notice(ctx)
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  // Not signed in.
  let res =
    router.handle(
      simulate.request(http.Post, "/api/notices/" <> notice <> "/going")
        |> simulate.json_body(a_post("sub", "Fiber crew")),
      ctx,
    )
  assert res.status == 401
  // Nothing to say, a role that is not one, a notice that is not here.
  assert go(ctx, alice, notice, a_post("sub", "   ")).status == 400
  assert go(ctx, alice, notice, a_post("boss", "Fiber crew")).status == 400
  assert go(ctx, alice, "no-such-notice", a_post("sub", "Fiber crew")).status
    == 404
  // From another site.
  let res =
    router.handle(
      simulate.request(http.Post, "/api/notices/" <> notice <> "/going")
        |> simulate.json_body(a_post("sub", "Fiber crew"))
        |> simulate.header("origin", "https://elsewhere.example")
        |> as_member(alice),
      ctx,
    )
  assert res.status == 403
  assert going_seen(ctx, None) == []
}

pub fn jetstream_and_a_local_write_agree_test() {
  let ctx = context("going-jetstream", True)
  let assert Ok(conn) = db.open(ctx.db_path)
  let record =
    repo.looking_for_record(
      offering: "sub",
      summary: "Fiber crew, bonded",
      notice_id: "NOTICE1",
      naics: ["238210"],
      states: ["tx"],
      expires_at: Some("2026-12-31T23:59:59Z"),
      now: "2026-12-11T12:00:00Z",
    )
  let wrote = fn(record) {
    let assert Ok(Nil) =
      log.wrote(
        conn,
        did: "did:plc:alice",
        collection: "io.vindor.teaming.lookingFor",
        rkey: "3kpost",
        cid: "bafylocal",
        record:,
      )
    Nil
  }
  let event = fn(time_us: Int, op: String, summary: String) {
    json.to_string(
      json.object([
        #("did", json.string("did:plc:alice")),
        #("time_us", json.int(time_us)),
        #("kind", json.string("commit")),
        #(
          "commit",
          json.object(
            list.append(
              [
                #("operation", json.string(op)),
                #("collection", json.string("io.vindor.teaming.lookingFor")),
                #("rkey", json.string("3kpost")),
              ],
              case op {
                "delete" -> []
                _ -> [
                  #("cid", json.string("bafynet")),
                  #(
                    "record",
                    repo.looking_for_record(
                      offering: "sub",
                      summary:,
                      notice_id: "NOTICE1",
                      naics: [],
                      states: [],
                      expires_at: None,
                      now: "2026-12-11T12:00:00Z",
                    ),
                  ),
                ]
              },
            ),
          ),
        ),
      ]),
    )
  }
  let summaries = fn() {
    list.map(
      board.posts(conn, Some("NOTICE1"), Some("2026-12-11T12:00:00Z")),
      fn(p) { p.post.summary },
    )
  }

  wrote(record)
  assert summaries() == ["Fiber crew, bonded"]
  // The same write, arriving from the network, wins: it is the logged one.
  arrive(conn, event(1000, "create", "Fiber crew, bonded"))
  assert summaries() == ["Fiber crew, bonded"]
  // A local change shows at once, even though its row has a network time.
  wrote(repo.looking_for_record(
    offering: "sub",
    summary: "Fiber crew of six",
    notice_id: "NOTICE1",
    naics: [],
    states: [],
    expires_at: None,
    now: "2026-12-11T12:05:00Z",
  ))
  assert summaries() == ["Fiber crew of six"]
  // It took no place on the network's clock: a delete made elsewhere, with
  // any later network time, still removes it.
  arrive(conn, event(1001, "delete", ""))
  assert summaries() == []
  let _ = sqlight.close(conn)
}

// --- the notice's public page -----------------------------------------------------

pub fn a_notice_has_a_page_anyone_can_read_test() {
  let ctx = context("notice-page", True)
  let notice = a_notice(ctx)
  let alice = sign_in(ctx, "did:plc:alice", "alice.example")
  assert go(
      ctx,
      alice,
      notice,
      a_post("sub", "Fiber crew <script>alert(1)</script> & bonded"),
    ).status
    == 200

  let res =
    router.handle(simulate.request(http.Get, "/notices/" <> notice), ctx)
  assert res.status == 200
  let page = simulate.read_body(res)
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert [contract] = db.contracts_by_ids(conn, [notice])
  let _ = sqlight.close(conn)
  assert string.contains(page, wisp.escape_html(contract.title))
  assert string.contains(page, "1 member has said so")
  assert string.contains(page, "as a sub, looking for a prime")
  // A record is text someone else wrote: shown, never run.
  assert string.contains(
    page,
    "Fiber crew &lt;script&gt;alert(1)&lt;/script&gt; &amp; bonded",
  )
  assert !string.contains(page, "<script")
}

pub fn a_notice_nobody_is_going_for_says_so_test() {
  let ctx = context("notice-page-empty", True)
  let res =
    router.handle(simulate.request(http.Get, "/notices/" <> a_notice(ctx)), ctx)
  assert res.status == 200
  assert string.contains(
    simulate.read_body(res),
    "No member has said they are going for this yet.",
  )
}

pub fn an_unknown_notice_is_not_found_test() {
  let ctx = context("notice-page-missing", True)
  let res =
    router.handle(simulate.request(http.Get, "/notices/no-such-notice"), ctx)
  assert res.status == 404
  assert string.contains(simulate.read_body(res), "No such notice")
}
