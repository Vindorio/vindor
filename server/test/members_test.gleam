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
import vindor/atproto/account
import vindor/atproto/dpop
import vindor/atproto/jetstream
import vindor/atproto/log
import vindor/atproto/oauth
import vindor/atproto/sessions
import vindor/config
import vindor/db
import vindor/members
import vindor/router
import vindor/vectors
import wisp
import wisp/simulate

// --- setting up ----------------------------------------------------------------

/// A fresh database for one test, seeded, with sign-in on.
fn context(name: String, readonly: Bool) -> router.Context {
  let path = "build/members-" <> name <> ".db"
  list.each(["", "-wal", "-shm"], fn(suffix) {
    simplifile.delete(path <> suffix)
  })
  let assert Ok(priv) = wisp.priv_directory("server")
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
  )
}

/// Sign an account in the way a finished OAuth round trip would: a stored
/// session, and its id for the cookie.
fn sign_in(ctx: router.Context, did: String, handle: String) -> String {
  let assert Some(auth) = ctx.atproto
  let id = "session-" <> handle
  let assert Ok(conn) = db.open(ctx.db_path)
  let assert Ok(Nil) =
    sessions.save(
      conn,
      auth.vault,
      oauth.Session(
        id:,
        did:,
        handle:,
        pds: "https://pds.example",
        issuer: "https://pds.example",
        token_endpoint: "https://pds.example/oauth/token",
        access_token: "not a real token",
        refresh_token: None,
        key: dpop.generate(),
        auth_nonce: None,
        pds_nonce: None,
        expires_at: 4_000_000_000,
      ),
    )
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
  assert refused(http.Delete, "/api/profile")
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
