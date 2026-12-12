//// The atproto client: what we write, how we sign, and the event log that
//// `records` is folded from. No test opens a socket or calls a PDS.

import gleam/bit_array
import gleam/dynamic/decode
import gleam/http/request
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import sqlight
import vindor/atproto/account
import vindor/atproto/dpop
import vindor/atproto/identity
import vindor/atproto/jetstream
import vindor/atproto/log
import vindor/atproto/oauth
import vindor/atproto/repo
import vindor/atproto/teaming
import vindor/atproto/vault
import vindor/db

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

pub fn subscribe_url_rewinds_cursor_test() {
  let url =
    jetstream.subscribe_url(
      host: "jetstream.example",
      collections: ["io.vindor.teaming.*"],
      cursor: Some(10_000_000),
    )
  assert url
    == "wss://jetstream.example/subscribe?wantedCollections=io.vindor.teaming.*&cursor=5000000"
}

// --- what we write ----------------------------------------------------------------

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

/// After sign-in we only ever send the browser back to a path on this site.
pub fn sign_in_returns_only_to_local_paths_test() {
  assert account.local_path("/pursuits") == Ok("/pursuits")
  assert account.local_path("//evil.example") == Error(Nil)
  assert account.local_path("https://evil.example") == Error(Nil)
  assert account.local_path("/\\evil.example") == Error(Nil)
}
