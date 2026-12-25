//// What hosting the app needs: where it listens, the read-only public mode,
//// unsubscribe links and the daily refresh's schedule.

import envoy
import exception
import gleam/dynamic/decode
import gleam/http
import gleam/list
import gleam/option
import gleam/string
import gleam/time/calendar.{Date}
import gleam/time/duration
import gleam/time/timestamp
import pog
import sqlight
import vindor/atproto/going
import vindor/config
import vindor/db
import vindor/embed/vectors
import vindor/ops/refresh
import vindor/web/router
import vindor/web/unsubscribe
import wisp
import wisp/simulate

fn env(pairs: List(#(String, String))) -> config.Env {
  fn(name) { list.key_find(pairs, name) }
}

// --- where it listens ---------------------------------------------------------

pub fn port_prefers_the_hosts_port_test() {
  assert config.port(env([#("PORT", "8080"), #("VINDOR_PORT", "4000")])) == 8080
  assert config.port(env([#("VINDOR_PORT", "4000")])) == 4000
  assert config.port(env([])) == 3000
  assert config.port(env([#("PORT", "eighty")])) == 3000
}

pub fn a_host_port_means_every_interface_test() {
  assert config.host(env([#("PORT", "8080")])) == "0.0.0.0"
  assert config.host(env([])) == "127.0.0.1"
  assert config.host(env([#("VINDOR_PORT", "4000")])) == "127.0.0.1"
  assert config.host(env([#("VINDOR_HOST", "::"), #("PORT", "8080")])) == "::"
}

/// Every VINDOR_X was VGJ_X before the repo was renamed. A host that still
/// sets the old name must behave the same: above all, a public copy stays
/// read-only and keeps its database, whatever defaults the image sets under
/// the new names.
pub fn the_old_variable_names_still_work_test() {
  assert config.readonly(env([#("VGJ_READONLY", "1")]))
  assert config.daily_refresh(env([#("VGJ_DAILY_REFRESH", "1")]))
  assert config.port(env([#("VGJ_PORT", "4000")])) == 4000
  // The old name wins while it is set: the host chose it, and the new name
  // may only be the image's default.
  assert config.readonly(
    env([#("VINDOR_READONLY", "0"), #("VGJ_READONLY", "1")]),
  )
  assert config.lookup(
      env([#("VINDOR_DB", "/data/app.db"), #("VGJ_DB", "/data/old.db")]),
      "VINDOR_DB",
    )
    == Ok("/data/old.db")
  assert config.lookup(env([#("VINDOR_DB", "/data/app.db")]), "VINDOR_DB")
    == Ok("/data/app.db")
  // Only our own variables have an old name.
  assert config.lookup(env([#("VGJ_PORT", "1")]), "PORT") == Error(Nil)
}

pub fn readonly_is_a_flag_test() {
  assert config.readonly(env([#("VINDOR_READONLY", "1")]))
  assert config.readonly(env([#("VINDOR_READONLY", "true")]))
  assert !config.readonly(env([#("VINDOR_READONLY", "0")]))
  assert !config.readonly(env([]))
  assert config.daily_refresh(env([#("VINDOR_DAILY_REFRESH", "1")]))
  assert !config.daily_refresh(env([]))
}

pub fn the_daily_alert_is_off_unless_asked_and_never_on_a_read_only_copy_test() {
  assert !config.daily_alert(env([]))
  assert config.daily_alert(env([#("VINDOR_DAILY_ALERT", "1")]))
  assert !config.daily_alert(
    env([#("VINDOR_DAILY_ALERT", "1"), #("VINDOR_READONLY", "1")]),
  )
}

/// Vindor's own network: a rookery on this computer unless told otherwise.
pub fn the_network_defaults_to_a_local_rookery_test() {
  assert config.pds_url(env([])) == "http://localhost:2583"
  assert config.plc_url(env([])) == "http://localhost:2583/plc"
  assert config.stream_url(env([])) == "ws://localhost:2583/subscribe"
  let hosted =
    env([
      #("VINDOR_PDS_URL", "https://pds.vindor.io/"),
      #("VINDOR_PLC_URL", " https://plc.directory "),
      #("VINDOR_STREAM_URL", "wss://pds.vindor.io/subscribe"),
    ])
  assert config.pds_url(hosted) == "https://pds.vindor.io"
  assert config.plc_url(hosted) == "https://plc.directory"
  assert config.stream_url(hosted) == "wss://pds.vindor.io/subscribe"
  // An empty value is no value.
  assert config.pds_url(env([#("VINDOR_PDS_URL", "")]))
    == "http://localhost:2583"
}

// --- read-only mode -----------------------------------------------------------

const test_db = "build/hosting-test.db"

fn context(readonly: Bool) -> router.Context {
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = db.open(test_db)
  let assert Ok(Nil) = db.migrate(conn)
  let assert Ok(_) = db.seed(conn, priv)
  let _ = sqlight.close(conn)
  router.Context(
    db_path: test_db,
    static: priv <> "/static",
    assets: priv <> "/assets",
    model:,
    jev_key: fn() { option.None },
    readonly:,
    outreach: option.None,
    atproto: option.None,
    pds: going.pds,
    graph: "build/no-graph.db",
  )
}

pub fn readonly_refuses_every_write_test() {
  let ctx = context(True)
  let refused = fn(method, path) {
    let res = router.handle(simulate.request(method, path), ctx)
    res.status == 403 && string.contains(simulate.read_body(res), "read-only")
  }
  assert refused(http.Put, "/api/profile")
  assert refused(http.Post, "/api/pursuits/abc")
  assert refused(http.Put, "/api/pursuits/abc")
  assert refused(http.Delete, "/api/pursuits/abc")
  assert refused(http.Post, "/api/pursuits/abc/notes")
  assert refused(http.Post, "/api/jev/ping")
  assert refused(http.Post, "/api/jev/cache/clear")
  assert refused(http.Post, "/api/alert/send")
  assert refused(http.Post, "/api/fake/failing")
  assert refused(http.Post, "/api/stats/verdict/x/same")
}

pub fn readonly_still_reads_test() {
  let ctx = context(True)
  let res = router.handle(simulate.request(http.Get, "/api/status"), ctx)
  assert res.status == 200
  assert string.contains(simulate.read_body(res), "\"readonly\":true")
  let res = router.handle(simulate.request(http.Get, "/api/profile"), ctx)
  assert res.status == 200
  let res = router.handle(simulate.request(http.Get, "/api/pursuits"), ctx)
  assert res.status == 200
}

pub fn writes_work_when_not_readonly_test() {
  let ctx = context(False)
  let res =
    router.handle(simulate.request(http.Post, "/api/jev/cache/clear"), ctx)
  assert res.status == 200
}

pub fn the_page_tells_the_client_it_is_readonly_test() {
  let html = "<!doctype html>\n<html lang=\"en\"><head></head></html>"
  assert router.mark_readonly(html)
    == "<!doctype html>\n<html lang=\"en\" data-readonly><head></head></html>"
}

pub fn the_page_is_always_light_test() {
  let html = "<!doctype html>\n<html lang=\"en\"><head></head></html>"
  assert router.mark_light(html)
    == "<!doctype html>\n<html lang=\"en\" data-ui-theme=\"light\"><head></head></html>"
  // On the read-only copy too, where the page is marked first.
  assert router.mark_light(router.mark_readonly(html))
    == "<!doctype html>\n<html lang=\"en\" data-ui-theme=\"light\" data-readonly><head></head></html>"
}

// --- unsubscribe --------------------------------------------------------------

pub fn unsubscribe_tokens_are_url_safe_base64_test() {
  assert unsubscribe.valid_token("Zx3_kQ-9aB0cD1eF2gH3iJ4kL5mN6oP7qR8sT9uV0wX")
  assert !unsubscribe.valid_token("short")
  assert !unsubscribe.valid_token("has spaces in it but is long enough")
  assert !unsubscribe.valid_token("quote'or1=1--quote'or1=1--")
}

pub fn unsubscribe_without_a_database_says_try_again_test() {
  assert unsubscribe.unsubscribe(option.None, "Zx3_kQ-9aB0cD1eF2gH3iJ4kL5m")
    == unsubscribe.Unavailable
  let ctx = context(True)
  let res =
    router.handle(
      simulate.request(http.Get, "/unsubscribe/Zx3_kQ-9aB0cD1eF2gH3iJ4kL5m"),
      ctx,
    )
  assert res.status == 503
  assert string.contains(simulate.read_body(res), "try the link again")
  // Only GET and POST.
  let res =
    router.handle(simulate.request(http.Put, "/unsubscribe/whatever"), ctx)
  assert res.status == 405
}

pub fn unsubscribe_pages_test() {
  let #(status, page) = unsubscribe.page(unsubscribe.Unsubscribed)
  assert status == 200
  assert string.contains(page, "You're unsubscribed.")
  let #(status, page) = unsubscribe.page(unsubscribe.Unknown)
  assert status == 200
  assert string.contains(page, "Nothing was changed.")
  assert !string.contains(page, "You're unsubscribed")
  let #(status, _) = unsubscribe.page(unsubscribe.Unavailable)
  assert status == 503
}

/// Against a real Postgres holding the outreach tables, when
/// VINDOR_TEST_OUTREACH_URL names one (a throwaway container, never the real
/// database). The token `test-token-contact-0000000001` must belong to an
/// outreach contact whose address is not yet suppressed.
pub fn unsubscribe_writes_one_suppression_test() {
  case envoy.get("VINDOR_TEST_OUTREACH_URL") {
    Error(Nil) -> Nil
    Ok(url) -> {
      let assert Ok(conn) = unsubscribe.connect(url)
      // The pool starts in its own process; give it a moment.
      wait_for(conn, 50)
      let token = "test-token-contact-0000000001"
      let before = suppressions(conn)
      assert unsubscribe.unsubscribe(option.Some(conn), token)
        == unsubscribe.Unsubscribed
      assert suppressions(conn) == before + 1
      // A second click changes nothing and still says unsubscribed.
      assert unsubscribe.unsubscribe(option.Some(conn), token)
        == unsubscribe.Unsubscribed
      assert suppressions(conn) == before + 1
      assert unsubscribe.unsubscribe(
          option.Some(conn),
          "no-such-token-00000000000000",
        )
        == unsubscribe.Unknown
      assert suppressions(conn) == before + 1
    }
  }
}

fn suppressions(conn: pog.Connection) -> Int {
  let assert Ok(pog.Returned(_, [n])) =
    pog.query("select count(*)::int from email_suppressions")
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(conn)
  n
}

fn wait_for(conn: pog.Connection, tries: Int) -> Nil {
  let ready =
    exception.rescue(fn() { pog.query("select 1") |> pog.execute(conn) })
  case ready, tries {
    Ok(Ok(_)), _ -> Nil
    _, 0 -> Nil
    _, _ -> {
      sleep(100)
      wait_for(conn, tries - 1)
    }
  }
}

@external(erlang, "timer", "sleep")
fn sleep(ms: Int) -> Nil

// --- the daily refresh --------------------------------------------------------

fn at(text: String) -> timestamp.Timestamp {
  let assert Ok(t) = timestamp.parse_rfc3339(text)
  t
}

fn next(text: String) -> String {
  refresh.next_run(at(text)) |> timestamp.to_rfc3339(calendar.utc_offset)
}

pub fn refresh_runs_at_quarter_past_six_in_new_york_test() {
  // Winter: New York is UTC-5, so 06:15 there is 11:15 UTC.
  assert next("2026-12-08T09:00:00Z") == "2026-12-08T11:15:00Z"
  // Just after: tomorrow.
  assert next("2026-12-08T11:15:00Z") == "2026-12-09T11:15:00Z"
  assert next("2026-12-08T23:30:00Z") == "2026-12-09T11:15:00Z"
  // Summer: UTC-4, 10:15 UTC.
  assert next("2026-07-04T00:00:00Z") == "2026-07-04T10:15:00Z"
  // New Year's Eve rolls over the year.
  assert next("2026-12-31T12:00:00Z") == "2027-01-01T11:15:00Z"
}

pub fn refresh_follows_daylight_saving_test() {
  // 2026: daylight time from Sunday 8 March to Sunday 1 November.
  assert next("2026-03-07T12:00:00Z") == "2026-03-08T10:15:00Z"
  assert next("2026-03-06T12:00:00Z") == "2026-03-07T11:15:00Z"
  assert next("2026-10-31T12:00:00Z") == "2026-11-01T11:15:00Z"
  assert next("2026-10-30T12:00:00Z") == "2026-10-31T10:15:00Z"
  assert refresh.new_york_offset(Date(2027, calendar.March, 14))
    == duration.hours(-4)
  assert refresh.new_york_offset(Date(2027, calendar.March, 13))
    == duration.hours(-5)
}

pub fn refresh_waits_until_the_next_run_test() {
  assert refresh.wait_ms(at("2026-12-08T11:14:00Z")) == 60_000
}

pub fn a_crashing_step_is_a_failed_step_test() {
  let step = refresh.step("boom", fn() { panic as "no network" })
  assert !step.ok
  assert string.contains(step.summary, "crashed")
  let step = refresh.step("fine", fn() { Ok("done") })
  assert step.ok && step.summary == "done"
  let step = refresh.step("no", fn() { Error("bad file") })
  assert !step.ok && step.summary == "bad file"
}

pub fn refresh_summary_names_each_step_test() {
  assert refresh.describe([
      refresh.Step("pull", True, 10, "wrote 6123 notices"),
      refresh.Step("ingest", False, 0, "skipped"),
    ])
    == "pull ok (wrote 6123 notices); ingest failed (skipped)"
}

// --- the cutover: Vindor's own unsubscribe tokens, old portal addresses -------

pub fn imported_tokens_unsubscribe_without_the_portal_test() {
  let ctx = context(False)
  let token = "Zx3_kQ-9aB0cD1eF2gH3iJ4kL5mN6oP7qR8sT9uV0wX"
  let other = "Ab3_kQ-9aB0cD1eF2gH3iJ4kL5mN6oP7qR8sT9uV0wY"
  let assert Ok(conn) = db.open(test_db)
  // The test database lasts between runs: start these two tables empty.
  let assert Ok(Nil) =
    sqlight.exec(
      "delete from unsubscribe_tokens; delete from email_suppressions;",
      conn,
    )
  let assert Ok(#(2, 1)) =
    unsubscribe.import_rows(
      conn,
      tokens: [
        #(token, " Person@Example.COM ", "cold_outreach"),
        #(other, "other@example.com", "warm"),
        #("not a token", "x@example.com", "warm"),
      ],
      suppressions: [
        #("already@example.com", "bounced", "resend", "2026-12-01T00:00:00Z"),
        #("", "unsubscribed", "", "2026-12-01T00:00:00Z"),
      ],
    )
  // Running it again adds nothing twice.
  let assert Ok(_) =
    unsubscribe.import_rows(
      conn,
      tokens: [#(token, "person@example.com", "cold_outreach")],
      suppressions: [
        #("already@example.com", "bounced", "resend", "2026-12-01T00:00:00Z"),
      ],
    )
  let assert Ok([2]) =
    sqlight.query(
      "select count(*) from unsubscribe_tokens",
      on: conn,
      with: [],
      expecting: decode.at([0], decode.int),
    )
  assert unsubscribe.suppressed(conn, "ALREADY@example.com")
  assert !unsubscribe.suppressed(conn, "person@example.com")
  // No address is stored, only hashes.
  let assert Ok(stored) =
    sqlight.query(
      "select count(*) from unsubscribe_tokens where email_hash like '%@%'",
      on: conn,
      with: [],
      expecting: decode.at([0], decode.int),
    )
  assert stored == [0]
  // The link works with no portal database at all (`outreach: None`).
  let res =
    router.handle(simulate.request(http.Get, "/unsubscribe/" <> token), ctx)
  assert res.status == 200
  assert string.contains(simulate.read_body(res), "You're unsubscribed.")
  assert unsubscribe.suppressed(conn, "person@example.com")
  // One-click POST too, and a second click is still fine.
  let res =
    router.handle(simulate.request(http.Post, "/unsubscribe/" <> token), ctx)
  assert res.status == 200
  let _ = sqlight.close(conn)
}

pub fn old_portal_addresses_move_test() {
  let ctx = context(False)
  let go = fn(method, path) {
    let res = router.handle(simulate.request(method, path), ctx)
    #(res.status, list.key_find(res.headers, "location"))
  }
  assert go(http.Get, "/dashboard") == #(301, Ok("/matches"))
  assert go(http.Get, "/contracts/123") == #(301, Ok("/find"))
  assert go(http.Get, "/contracts/123/pursuit") == #(301, Ok("/find"))
  assert go(http.Get, "/reset-password?token=secret") == #(301, Ok("/matches"))
  assert go(http.Get, "/invite/abc") == #(301, Ok("/matches"))
  assert go(http.Get, "/organization/members") == #(301, Ok("/matches"))
  // What the portal sold itself with goes to the overview.
  assert go(http.Get, "/about") == #(301, Ok("/"))
  assert go(http.Get, "/pricing") == #(301, Ok("/"))
  assert go(http.Get, "/signup") == #(301, Ok("/"))
  assert go(http.Post, "/webhooks/stripe") == #(410, Error(Nil))
  assert go(http.Post, "/webhooks/tango") == #(410, Error(Nil))
  assert go(http.Post, "/checkout/sessions") == #(410, Error(Nil))
  // Not moved: the app's own pages and the cold-mail tracking links.
  assert go(http.Get, "/find").0 == 200
  // (The front page itself needs the built client, which tests don't have.)
  assert go(http.Get, "/?src=b12-ABCDEF123456").1 == Error(Nil)
  // The welcome card a first sign-in lands on, and the company form after it.
  assert go(http.Get, "/welcome").1 == Error(Nil)
  assert go(http.Get, "/welcome/company").1 == Error(Nil)
}
