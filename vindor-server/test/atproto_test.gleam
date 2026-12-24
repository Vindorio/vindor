//// The atproto client: what we write, how we sign, and the event log that
//// `records` is folded from. No test opens a socket or calls a PDS.

import gleam/bit_array
import gleam/dynamic/decode
import gleam/http
import gleam/http/request
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import simplifile
import sqlight
import vindor/atproto/account
import vindor/atproto/dpop
import vindor/atproto/identity
import vindor/atproto/log
import vindor/atproto/oauth
import vindor/atproto/repo
import vindor/atproto/vault
import vindor/db
import vindor_core/atproto/jetstream
import vindor_core/atproto/teaming
import wisp/simulate

const did = "did:plc:abc123"

fn commit(op: String, time_us: Int, rkey: String, record: String) -> String {
  "{\"did\":\""
  <> did
  <> "\",\"time_us\":"
  <> string.inspect(time_us)
  <> ",\"kind\":\"commit\",\"commit\":{\"rev\":\"3l\",\"operation\":\""
  <> op
  <> "\",\"collection\":\"io.vindor.teaming.profile\",\"rkey\":\""
  <> rkey
  <> "\",\"cid\":\"bafyrei"
  <> string.inspect(time_us)
  <> "\""
  <> case record {
    "" -> ""
    _ -> ",\"record\":" <> record
  }
  <> "}}"
}

fn profile(name: String) -> String {
  "{\"$type\":\"io.vindor.teaming.profile\",\"name\":\""
  <> name
  <> "\",\"note\":null,\"firstContract\":true,\"createdAt\":\"2026-12-11T12:00:00Z\"}"
}

fn fresh_db() -> sqlight.Connection {
  let assert Ok(conn) = sqlight.open(":memory:")
  let assert Ok(Nil) = db.migrate(conn)
  conn
}

fn append(conn: sqlight.Connection, raw: String) -> Bool {
  let assert Ok(event) = jetstream.parse(raw)
  let assert Ok(added) = log.append(conn, event, raw)
  added
}

// --- the event log and the records folded from it -------------------------------

pub fn a_commit_lands_in_the_log_and_in_records_test() {
  let conn = fresh_db()
  assert append(conn, commit("create", 1000, "self", profile("Acme")))
  let uri = "at://" <> did <> "/io.vindor.teaming.profile/self"
  let assert Ok(stored) = log.record(conn, uri)
  assert stored.did == did
  assert stored.cid == "bafyrei1000"
  // The record is kept as it came, null included, and still reads as a
  // valid profile.
  assert string.contains(stored.json, "\"note\":null")
  let assert Ok(data) = json.parse(stored.json, decode.dynamic)
  let assert Ok(p) = teaming.profile(data)
  assert p.name == "Acme"
  assert log.count_events(conn) == 1
  assert log.cursor(conn) == Some(1000)
  assert log.known_dids(conn) == [did]
}

pub fn the_same_event_twice_is_kept_once_test() {
  let conn = fresh_db()
  let raw = commit("create", 1000, "self", profile("Acme"))
  assert append(conn, raw)
  assert !append(conn, raw)
  assert log.count_events(conn) == 1
}

pub fn an_update_replaces_and_an_older_one_does_not_test() {
  let conn = fresh_db()
  let uri = "at://" <> did <> "/io.vindor.teaming.profile/self"
  assert append(conn, commit("create", 1000, "self", profile("Acme")))
  assert append(conn, commit("update", 3000, "self", profile("Acme Two")))
  // Arrives late, but is older than what we have.
  assert append(conn, commit("update", 2000, "self", profile("Stale")))
  let assert Ok(stored) = log.record(conn, uri)
  assert string.contains(stored.json, "Acme Two")
  assert stored.time_us == 3000
}

pub fn a_delete_removes_the_record_but_not_the_history_test() {
  let conn = fresh_db()
  let uri = "at://" <> did <> "/io.vindor.teaming.profile/self"
  assert append(conn, commit("create", 1000, "self", profile("Acme")))
  assert append(conn, commit("delete", 2000, "self", ""))
  assert log.record(conn, uri) == Error(Nil)
  assert log.count_events(conn) == 2
}

pub fn replay_rebuilds_records_from_the_log_test() {
  let conn = fresh_db()
  assert append(conn, commit("create", 1000, "self", profile("Acme")))
  assert append(conn, commit("create", 1001, "other", profile("Beta")))
  assert append(conn, commit("delete", 1002, "other", ""))
  let before = log.records(conn, teaming.nsid_profile)
  let assert Ok(Nil) = sqlight.exec("delete from records", conn)
  assert log.records(conn, teaming.nsid_profile) == []
  assert log.replay(conn) == Ok(3)
  assert log.records(conn, teaming.nsid_profile) == before
  assert list.length(before) == 1
}

/// What we write to a member's repo must pass our own validate-on-read
/// decoders, or it would never show up when it comes back.
pub fn the_profile_we_write_is_one_we_accept_test() {
  let record =
    repo.profile_record(
      name: "Peak Clean Co",
      capabilities: Some("Commercial cleaning"),
      naics: ["561720", "1", "12345678"],
      states: ["co", "Colorado"],
      certifications: ["small", "sdvosb"],
      first_contract: True,
      now: "2026-12-11T12:00:00Z",
    )
  let assert Ok(data) = json.parse(json.to_string(record), decode.dynamic)
  let assert Ok(p) = teaming.profile(data)
  assert p.name == "Peak Clean Co"
  // Codes the lexicon can't hold are dropped, not sent.
  assert p.naics == ["561720"]
  assert p.states == ["CO"]
  assert p.certifications == ["small", "sdvosb"]
  assert p.first_contract == Some(True)
}

// --- signing in ---------------------------------------------------------------------

pub fn handles_are_normalized_or_rejected_test() {
  assert identity.normalize_handle(" @Alice.Bsky.Social ")
    == Ok("alice.bsky.social")
  assert identity.normalize_handle("alice") == Error(Nil)
  assert identity.normalize_handle("alice@example.com") == Error(Nil)
  assert identity.normalize_handle("evil.example/path") == Error(Nil)
  assert identity.normalize_handle(".example.com") == Error(Nil)
}

pub fn a_dpop_proof_is_a_three_part_jwt_bound_to_the_request_test() {
  let key = dpop.generate()
  let proof =
    dpop.proof(
      key,
      method: "POST",
      url: "https://pds.example/xrpc/com.atproto.repo.createRecord?x=1#frag",
      nonce: Some("nonce-1"),
      access_token: Some("token"),
      now: 1_800_000_000,
    )
  let assert [header, payload, signature] = string.split(proof, ".")
  let field = fn(part, name) {
    let assert Ok(bytes) = bit_array.base64_url_decode(part)
    let assert Ok(text) = bit_array.to_string(bytes)
    json.parse(text, decode.at([name], decode.string))
  }
  assert field(header, "typ") == Ok("dpop+jwt")
  assert field(header, "alg") == Ok("ES256")
  assert field(payload, "htm") == Ok("POST")
  // The query and fragment are not part of what is signed for.
  assert field(payload, "htu")
    == Ok("https://pds.example/xrpc/com.atproto.repo.createRecord")
  assert field(payload, "nonce") == Ok("nonce-1")
  let assert Ok(_) = field(payload, "ath")
  // ES256 signatures are exactly R || S, 32 bytes each.
  let assert Ok(raw) = bit_array.base64_url_decode(signature)
  assert bit_array.byte_size(raw) == 64
  // A stored key decodes back to the same key.
  let #(private, x, y) = dpop.encode(key)
  assert dpop.decode(private, x, y) == Ok(key)
}

pub fn the_local_client_redirects_to_the_loopback_ip_test() {
  let local = oauth.config(None, 3000, "atproto")
  assert local.redirect_uri == "http://127.0.0.1:3000/oauth/callback"
  assert string.starts_with(local.client_id, "http://localhost?")
  let hosted = oauth.config(Some("https://vindor.io/"), 3000, "atproto")
  assert hosted.client_id == "https://vindor.io/oauth/client-metadata.json"
  assert hosted.redirect_uri == "https://vindor.io/oauth/callback"
  // We ask only to write our own record types.
  assert string.contains(
    oauth.default_scope(),
    "repo:io.vindor.teaming.profile",
  )
  // and the bid records, which the reader doesn't follow, each by its full
  // name: an account server drops a prefix like io.vindor.bid.*.
  assert string.contains(oauth.default_scope(), "repo:io.vindor.bid.company")
  assert string.contains(oauth.default_scope(), "repo:io.vindor.bid.package")
  assert !string.contains(oauth.default_scope(), "*")
  assert !string.contains(oauth.default_scope(), "transition:generic")
}

pub fn stored_tokens_only_open_with_the_same_secret_test() {
  let keys = vault.from_secret("one secret")
  let sealed = vault.seal(keys, "an access token")
  assert !string.contains(sealed, "an access token")
  assert vault.open(keys, sealed) == Ok("an access token")
  // Sealing twice gives different text: nothing leaks by comparing rows.
  assert vault.seal(keys, "an access token") != sealed
  assert vault.open(vault.from_secret("another secret"), sealed) == Error(Nil)
  assert vault.open(keys, "an access token") == Error(Nil)
  assert vault.open(keys, sealed <> "A") == Error(Nil)
}

/// Sign-in fetches addresses a visitor chose. None may point inward.
pub fn sign_in_refuses_addresses_on_private_networks_test() {
  list.each(
    [
      "127.0.0.1", "localhost", "10.0.0.8", "192.168.1.1", "172.16.4.4",
      "169.254.169.254", "100.64.0.1", "0.0.0.0", "::1", "[::1]",
      "::ffff:127.0.0.1", "fd00::1", "fe80::1", "",
    ],
    fn(host) {
      assert !identity.public_host(host)
    },
  )
  assert identity.public_host("8.8.8.8")
  let assert Ok(plain) = request.to("http://8.8.8.8/")
  assert !identity.allowed(plain)
  let assert Ok(secure) = request.to("https://8.8.8.8/")
  assert identity.allowed(secure)
}

/// The account server and PLC directory this copy is configured with are
/// let through as they are, even on http://localhost; nothing else is.
pub fn sign_in_allows_exactly_the_configured_rookery_test() {
  let trusted = ["http://localhost:2583", "http://localhost:2583/plc"]
  let allows = fn(url) {
    let assert Ok(req) = request.to(url)
    identity.allowed_with(req, trusted)
  }
  assert allows("http://localhost:2583/xrpc/com.atproto.repo.putRecord")
  assert allows("http://localhost:2583/plc/did:plc:abc123")
  assert allows("http://LOCALHOST:2583/oauth/token")
  // Another port, another scheme, another host: refused.
  assert !allows("http://localhost:2584/oauth/token")
  assert !allows("https://localhost:2583/oauth/token")
  assert !allows("http://127.0.0.1:2583/oauth/token")
  assert !allows("http://localhost/oauth/token")
  assert !allows("http://8.8.8.8/")
  // Public https is still fine.
  assert allows("https://8.8.8.8/")
  // A hosted rookery is trusted by its origin, default port included.
  let assert Ok(hosted) = request.to("https://pds.vindor.io:443/xrpc/x")
  assert identity.allowed_with(hosted, ["https://pds.vindor.io"])
  assert identity.same_origin("https://a.example/x", "https://a.example:443")
  assert !identity.same_origin("http://a.example", "https://a.example")
}

fn did_document(pds: String) -> String {
  json.to_string(
    json.object([
      #("id", json.string(did)),
      #("alsoKnownAs", json.array(["at://acme.vindor.test"], json.string)),
      #(
        "service",
        json.preprocessed_array([
          json.object([
            #("id", json.string("#atproto_pds")),
            #("type", json.string("AtprotoPersonalDataServer")),
            #("serviceEndpoint", json.string(pds)),
          ]),
        ]),
      ),
    ]),
  )
}

/// `did:plc` documents come from the configured directory, and a document
/// may name an http account server only when it is the configured one.
pub fn identity_documents_come_from_the_configured_directory_test() {
  assert identity.document_url(did, "http://localhost:2583/plc/")
    == Ok("http://localhost:2583/plc/" <> did)
  assert identity.document_url(did, "https://plc.directory")
    == Ok("https://plc.directory/" <> did)
  assert identity.document_url("did:web:acme.example", "https://plc.directory")
    == Ok("https://acme.example/.well-known/did.json")
  let local = "http://localhost:2583"
  assert identity.read_document(did, did_document(local <> "/"), local)
    == Ok(identity.Identity(did:, handle: "acme.vindor.test", pds: local))
  let assert Error(_) =
    identity.read_document(did, did_document("http://evil.test"), local)
  assert identity.read_document(did, did_document("https://pds.example"), local)
    == Ok(identity.Identity(
      did:,
      handle: "acme.vindor.test",
      pds: "https://pds.example",
    ))
}

/// Vindor accounts only: after the token exchange, the account's identity
/// document must name the configured account server, or the sign-in is
/// refused with words a person can act on.
pub fn a_sign_in_from_another_server_is_refused_test() {
  let rookery = "http://localhost:2583"
  let ours = identity.Identity(did:, handle: "acme.vindor.test", pds: rookery)
  assert oauth.lives_on(ours, sub: did, pds: rookery <> "/") == Ok(ours)
  // An account on any other server, Bluesky's included.
  let elsewhere =
    identity.Identity(
      did:,
      handle: "acme.bsky.social",
      pds: "https://morel.us-east.host.bsky.network",
    )
  assert oauth.lives_on(elsewhere, sub: did, pds: rookery)
    == Error(oauth.not_ours)
  assert string.contains(oauth.not_ours, "isn't a Vindor account")
  assert !string.contains(string.lowercase(oauth.not_ours), "bluesky")
  // A document for some other account than the one vouched for.
  let assert Error(message) =
    oauth.lives_on(ours, sub: "did:plc:someone-else", pds: rookery)
  assert message == "The sign-in was for a different account."
}

/// Sign-in starts at the configured server, with no handle. A server this
/// copy is not configured with is never asked: the visitor goes back where
/// they were with a plain message.
pub fn a_sign_in_starts_only_at_the_configured_server_test() {
  let path = "build/signin-start.db"
  list.each(["", "-wal", "-shm"], fn(suffix) {
    let _ = simplifile.delete(path <> suffix)
  })
  let assert Ok(conn) = db.open(path)
  let assert Ok(Nil) = db.migrate(conn)
  let auth =
    account.Auth(
      ..account.auth(None, 3000, "a secret only the tests know"),
      pds: "http://localhost:9",
    )
  let response =
    simulate.request(http.Get, "/oauth/login?return_to=/pursuits")
    |> account.oauth_routes(["login"], conn, auth)
  let _ = sqlight.close(conn)
  assert response.status == 303
  let assert Ok(location) = list.key_find(response.headers, "location")
  assert string.starts_with(location, "/pursuits?signin_error=")
  assert string.contains(location, "sign-in%20server")
}

/// A sign-in that names no page to return to goes back to Matches, not the
/// overview at `/`.
pub fn a_sign_in_with_no_return_path_goes_back_to_matches_test() {
  let path = "build/signin-default.db"
  list.each(["", "-wal", "-shm"], fn(suffix) {
    let _ = simplifile.delete(path <> suffix)
  })
  let assert Ok(conn) = db.open(path)
  let assert Ok(Nil) = db.migrate(conn)
  let auth =
    account.Auth(
      ..account.auth(None, 3000, "a secret only the tests know"),
      pds: "http://localhost:9",
    )
  let response =
    simulate.request(http.Get, "/oauth/login")
    |> account.oauth_routes(["login"], conn, auth)
  let _ = sqlight.close(conn)
  let assert Ok(location) = list.key_find(response.headers, "location")
  assert string.starts_with(location, "/matches?signin_error=")
}

/// After sign-in we only ever send the browser back to a path on this site.
pub fn sign_in_returns_only_to_local_paths_test() {
  assert account.local_path("/pursuits") == Ok("/pursuits")
  assert account.local_path("//evil.example") == Error(Nil)
  assert account.local_path("https://evil.example") == Error(Nil)
  assert account.local_path("/\\evil.example") == Error(Nil)
}
