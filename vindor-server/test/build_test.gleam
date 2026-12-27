//// The build wall: the pages read, a stored update shows on them, a
//// write without a session is refused, an unknown project is not found.

import gleam/http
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
import vindor/db
import vindor/embed/vectors
import vindor/web/router
import vindor_core/atproto/build
import vindor_core/atproto/teaming
import wisp
import wisp/simulate

fn context(name: String) -> router.Context {
  let path = "build/build-" <> name <> ".db"
  list.each(["", "-wal", "-shm"], fn(suffix) {
    simplifile.delete(path <> suffix)
  })
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let assert Ok(conn) = db.open(path)
  let assert Ok(Nil) = db.migrate(conn)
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

fn body(ctx: router.Context, path: String) -> #(Int, String) {
  let res = router.handle(simulate.request(http.Get, path), ctx)
  #(res.status, simulate.read_body(res))
}

pub fn the_wall_lists_every_project_test() {
  let ctx = context("wall")
  let #(status, html) = body(ctx, "/build")
  assert status == 200
  assert list.all(build.wall, fn(p) {
    string.contains(html, "/build/" <> p.slug)
  })
  assert string.contains(html, "No updates yet")
}

pub fn a_project_page_reads_and_an_unknown_one_is_not_found_test() {
  let ctx = context("project")
  let #(status, html) = body(ctx, "/build/empowersf")
  assert status == 200
  assert string.contains(html, "EMPowerSF")
  assert string.contains(html, "Sign in to build this")
  let #(missing, _) = body(ctx, "/build/nope")
  assert missing == 404
}

pub fn a_write_without_a_session_is_refused_test() {
  let ctx = context("signed-out")
  let res =
    router.handle(
      simulate.request(http.Post, "/build/empowersf/updates")
        |> simulate.form_body([#("text", "hello")]),
      ctx,
    )
  assert res.status == 401
}

pub fn a_stored_update_and_build_follow_show_on_the_pages_test() {
  let ctx = context("stored")
  let assert Ok(subject) = build.subject_of("tenncare-connect")
  use conn <- sqlight.with_connection(ctx.db_path)
  let assert Ok(Nil) =
    log.wrote(
      conn,
      did: "did:plc:alice",
      collection: build.nsid_update,
      rkey: "3kupdate",
      cid: "bafyupdate",
      record: repo.update_record(
        subject:,
        text: "Mapped the eligibility rules to a schema.",
        now: "2026-12-25T12:00:00Z",
      ),
    )
  let assert Ok(Nil) =
    log.wrote(
      conn,
      did: "did:plc:alice",
      collection: teaming.nsid_follow,
      rkey: "3kjoin",
      cid: "bafyjoin",
      record: repo.follow_record(
        subject:,
        intent: build.follow_intent,
        now: "2026-12-25T11:00:00Z",
      ),
    )
  // A record that does not fit its lexicon leaves no row.
  let assert Ok(Nil) =
    log.wrote(
      conn,
      did: "did:plc:alice",
      collection: build.nsid_update,
      rkey: "3kbad",
      cid: "bafybad",
      record: repo.update_record(
        subject: "https://example.com/not-on-the-wall",
        text: "nope",
        now: "2026-12-25T12:00:00Z",
      ),
    )
  assert board.build_counts(conn, subject) == #(1, 0, 1)
  assert list.length(board.build_updates(conn, None, 20)) == 1
  let #(status, html) = body(ctx, "/build/tenncare-connect")
  assert status == 200
  assert string.contains(html, "Mapped the eligibility rules to a schema.")
  assert string.contains(html, "1 builder")
  let #(_, wall) = body(ctx, "/build")
  assert string.contains(wall, "Mapped the eligibility rules")
}
