//// The contract graph file: `scripts/build-graph.py` builds it from the
//// files in test/fixtures/graph, and `vindor/graph` reads it. See
//// docs/prd/finder-and-graph.md, stage C2.

import gleam/dynamic/decode
import gleam/http
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import simplifile
import sqlight
import vindor/atproto/going
import vindor/db
import vindor/embed/vectors
import vindor/graph
import vindor/web/router
import wisp
import wisp/simulate

@external(erlang, "vindor_refresh_ffi", "run_script")
fn run_script(script: String) -> Result(String, #(Int, String))

/// Build a graph from the fixtures into `build/graph-<name>.db`.
pub fn build(name: String) -> String {
  let out = "build/graph-" <> name <> ".db"
  let script = "build/graph-" <> name <> ".sh"
  let _ = simplifile.delete(out)
  let assert Ok(Nil) =
    simplifile.write(
      script,
      "exec python3 -I ../scripts/build-graph.py --data test/fixtures/graph --out "
        <> out
        <> "\n",
    )
  let assert Ok(_) = run_script(script)
  out
}

fn strings(conn: sqlight.Connection, sql: String) -> List(String) {
  let assert Ok(rows) =
    sqlight.query(sql, on: conn, with: [], expecting: {
      use value <- decode.field(0, decode.string)
      decode.success(value)
    })
  rows
}

pub fn the_builder_loads_awards_subawards_and_mentors_test() {
  let path = build("load")
  let assert Some(status) = graph.status(path)
  assert status.awards == 3
  assert status.sub_edges == 3
  assert status.companies == 4
  assert status.offices == 4
  assert status.texts == 5
  assert status.vectors == 0
  assert status.mentor_agreements == 2
  assert status.mentors_snapshot == "2026-10-27"
  assert #(status.awards_from, status.awards_to) == #("2026-01", "2026-01")
  assert string.starts_with(status.built_at, "20")

  let assert Ok(Nil) =
    graph.with(path, fn(conn) {
      // An award has many transactions; the newest says how it stands, and
      // the description is the award's own, with its spaces tidied.
      assert strings(
          conn,
          "select a.piid || '|' || a.last_action_date || '|' || a.current_end_date
            || '|' || a.potential_end_date || '|' || t.text
           from awards a join texts t on t.id = a.text_id
           where a.key = 'CONT_AWD_A1'",
        )
        == [
          "W91ABC25C0001|2026-02-01|2027-09-30|2028-02-28|JANITORIAL SERVICES FOR FORT HOOD BARRACKS",
        ]
      // A company's name is stored once, as its newest award gives it. So
      // is its size: Acme was small in 2025 and not on its 2026 award.
      assert strings(
          conn,
          "select uei || '|' || name || '|' || dba || '|' || state || '|'
            || coalesce(small, 'null') || '|' || awards || '|' || subs_out
            || '|' || subs_in || '|' || parent_name
           from companies order by uei",
        )
        == [
          "AAAAAAAAAAA1|ACME CLEANING SERVICES LLC|ACME|TX|0|1|0|1|",
          "BBBBBBBBBBB2|BIGPRIME INC||VA|0|1|2|0|MEGA HOLDINGS CORP",
          "CCCCCCCCCCC3|SMALLSUB LLC|SMALLSUB CABLING|TX|1|0|0|2|",
          "DDDDDDDDDDD4|OTHERPRIME CO||OK|null|0|1|0|",
        ]
      // A winner with no UEI keeps its name on the award, and a
      // description of one word is no evidence.
      assert strings(
          conn,
          "select recipient_name || '|' || coalesce(text_id, 'none')
           from awards where recipient_uei = ''",
        )
        == ["MISCELLANEOUS FOREIGN AWARDEES|none"]
      // The same report twice is one subaward; a row with no id is none.
      assert strings(conn, "select ref from sub_edges order by id")
        == ["sam-report:R1", "sam-report:R2", "CONT_AWD_K9/S-9"]
      // Each prime award with subawards is one row, whether or not the
      // award files hold it too.
      assert strings(
          conn,
          "select w.key || '|' || w.prime_uei || '|' || w.naics || '|' || t.text
             || '|' || (select count(*) from sub_edges s where s.award = w.id)
             || '|' || (select count(*) from awards a where a.key = w.key)
           from sub_awards w join texts t on t.id = w.text_id order by w.key",
        )
        == [
          "CONT_AWD_B2|BBBBBBBBBBB2|541512|ENTERPRISE HELP DESK AND NETWORK SUPPORT|2|1",
          "CONT_AWD_K9|DDDDDDDDDDD4|561210|BASE OPERATIONS SUPPORT SERVICES|1|0",
        ]
      assert strings(
          conn,
          "select name || ', ' || sub_agency || ', ' || agency from offices
           where code = 'FA3002'",
        )
        == [
          "FA3002 338 ESS CC, Department of the Air Force, Department of Defense",
        ]
      // Descriptions are searched by word stem, a column per kind.
      assert strings(
          conn,
          "select t.text from texts_fts f join texts t on t.id = f.rowid
           where texts_fts match 'sub: cabl*'",
        )
        == ["NETWORK CABLING INSTALL"]
      assert strings(
          conn,
          "select t.text from texts_fts f join texts t on t.id = f.rowid
           where texts_fts match 'award: cabl*'",
        )
        == []
      assert strings(
          conn,
          "select mentor || ' > ' || protege || ' ' || approved || ' ' || certs
           from mentor_agreements order by protege",
        )
        == [
          "Bigprime Inc > Acme Cleaning Services LLC 2025-12-09 WOSB",
          "Bigprime Inc > Smallsub LLC 2025-08-31 8(a), HUBZone",
        ]
      Nil
    })
}

pub fn the_graph_holds_no_money_and_no_private_details_test() {
  let path = build("clean")
  let assert Ok(Nil) =
    graph.with(path, fn(conn) {
      let columns =
        strings(
          conn,
          "select lower(m.name || '.' || p.name) from sqlite_master m,
             pragma_table_info(m.name) p
           where m.type = 'table' and m.name <> 'meta'
             and m.name not like 'texts_fts%'",
        )
      assert list.length(columns) > 60
      list.each(
        ["amount", "value", "obligat", "dollar", "price", "phone", "address"],
        fn(word) {
          assert !list.any(columns, string.contains(_, word))
        },
      )
      Nil
    })
  // The fixtures do have amounts, a phone number and a street address;
  // none of it is anywhere in the file.
  let assert Ok(bytes) = simplifile.read_bits(path)
  let text = string.inspect(bytes)
  let assert Ok(awards) =
    simplifile.read("test/fixtures/graph/awards-2026-01.csv")
  assert string.contains(awards, "650000.00")
  list.each(["650000", "120000", "5000000", "555-0100", "Home St"], fn(secret) {
    assert !contains_bytes(bytes, secret)
  })
  assert text != ""
}

@external(erlang, "binary", "match")
fn binary_match(subject: BitArray, pattern: BitArray) -> decode.Dynamic

fn contains_bytes(subject: BitArray, pattern: String) -> Bool {
  string.inspect(binary_match(subject, <<pattern:utf8>>)) != "Nomatch"
}

pub fn a_missing_graph_is_not_an_error_test() {
  assert graph.status("build/no-such-graph.db") == None
  assert graph.with("build/no-such-graph.db", fn(_) { 1 }) == Error(Nil)
}

pub fn the_status_says_what_the_graph_holds_test() {
  let path = build("status")
  let db_path = "build/graph-status-app.db"
  list.each(["", "-wal", "-shm"], fn(suffix) {
    simplifile.delete(db_path <> suffix)
  })
  let assert Ok(conn) = db.open(db_path)
  let assert Ok(Nil) = db.migrate(conn)
  let _ = sqlight.close(conn)
  let assert Ok(priv) = wisp.priv_directory("vindor_server")
  let assert Ok(model) = vectors.load(priv)
  let ctx = fn(graph_path) {
    router.Context(
      db_path:,
      static: priv <> "/static",
      assets: priv <> "/assets",
      model:,
      jev_key: fn() { None },
      readonly: True,
      outreach: None,
      atproto: None,
      pds: going.pds,
      graph: graph_path,
    )
  }
  let status = fn(graph_path) {
    router.handle(simulate.request(http.Get, "/api/status"), ctx(graph_path))
    |> simulate.read_body
  }
  assert string.contains(status("build/no-such-graph.db"), "\"graph\":null")
  let loaded = status(path)
  assert string.contains(loaded, "\"graph\":{\"built_at\":\"20")
  assert string.contains(loaded, "\"awards\":3,\"subawards\":3,\"companies\":4")
  assert string.contains(loaded, "\"mentors_snapshot\":\"2026-10-27\"")
}

/// `scripts/filter-awards.py` cuts a month of raw transactions down before
/// it is kept. The award's size decides which rows stay, and is not kept.
pub fn the_award_cut_keeps_the_bigger_awards_and_no_dollar_column_test() {
  let raw = "build/graph-raw-awards.csv"
  let cut = "build/graph-cut-awards.csv"
  let assert Ok(fixture) =
    simplifile.read("test/fixtures/graph/awards-2026-01.csv")
  let assert Ok(#(_, rows)) = string.split_once(fixture, "\n")
  // The same awards again under other keys, too small to keep.
  let small =
    rows
    |> string.replace("CONT_AWD_", "CONT_TINY_")
    |> string.replace("400000.00", "4000.00")
    |> string.replace("900000.00", "9000.00")
    |> string.replace("650000.00", "6500.00")
    |> string.replace("5000000.00", "5000.00")
  let assert Ok(Nil) = simplifile.write(raw, fixture <> small)
  let script = "build/graph-cut.sh"
  let assert Ok(Nil) =
    simplifile.write(
      script,
      "exec python3 -I ../scripts/filter-awards.py "
        <> raw
        <> " "
        <> cut
        <> "\n",
    )
  let assert Ok(_) = run_script(script)
  let assert Ok(kept) = simplifile.read(cut)
  let assert Ok(#(kept_header, kept_rows)) = string.split_once(kept, "\n")
  assert string.contains(kept_header, "contract_award_unique_key")
  assert string.contains(
    kept_header,
    "prime_award_base_transaction_description",
  )
  list.each(["dollars", "value_of_award", "amount"], fn(word) {
    assert !string.contains(kept_header, word)
  })
  // Kept: the janitorial award (both transactions) and the help desk one.
  // Dropped: the award with no size given, and every small one.
  assert string.contains(kept_rows, "CONT_AWD_A1")
  assert string.contains(kept_rows, "CONT_AWD_B2")
  assert !string.contains(kept_rows, "CONT_AWD_C3")
  assert !string.contains(kept_rows, "CONT_TINY_")
  list.each(["400000", "650000", "5000000"], fn(size) {
    assert !string.contains(kept_rows, size)
  })
}

/// The hosted copy fetches a finished graph (`scripts/pull-graph.sh`).
fn pull(name: String, from: String, sha: String, out: String) {
  pull_with(name, from, sha, out, "")
}

/// The same on a disk with no room to spare.
fn pull_on_a_full_disk(name: String, from: String, sha: String, out: String) {
  pull_with(name, from, sha, out, "export VINDOR_GRAPH_FREE_BYTES=0\n")
}

fn pull_with(
  name: String,
  from: String,
  sha: String,
  out: String,
  more: String,
) {
  let script = "build/graph-pull-" <> name <> ".sh"
  let assert Ok(Nil) =
    simplifile.write(
      script,
      more
        <> "export VINDOR_GRAPH_URL=\"file://$PWD/"
        <> from
        <> "\"\nexport VINDOR_GRAPH_SHA256="
        <> sha
        <> "\nexport VINDOR_GRAPH_DB="
        <> out
        <> "\nexec bash ../scripts/pull-graph.sh\n",
    )
  graph.pull(script)
}

pub fn a_host_fetches_a_packed_graph_and_keeps_it_on_a_bad_download_test() {
  let built = build("pull")
  let out = "build/graph-pulled.db"
  list.each(["", ".sha256", ".part", ".download"], fn(suffix) {
    simplifile.delete(out <> suffix)
  })
  let packed = "build/graph-pull-src.db.gz"
  let pack = "build/graph-pack.sh"
  let assert Ok(Nil) =
    simplifile.write(
      pack,
      "gzip -c "
        <> built
        <> " > "
        <> packed
        <> "\nsha256sum "
        <> packed
        <> " | cut -d' ' -f1\n",
    )
  let assert Ok(sha) = run_script(pack)
  let sha = string.trim(sha)
  assert string.length(sha) == 64

  // The right sha: unpacked and in place.
  let assert Ok(said) = pull("good", packed, sha, out)
  assert string.contains(said, "in place")
  let assert Some(status) = graph.status(out)
  assert status.awards == 3
  // The same again: nothing to do.
  let assert Ok(said) = pull("again", packed, sha, out)
  assert string.contains(said, "already have")

  // A download that does not match is refused, and the graph stays.
  let wrong = string.repeat("0", 64)
  let assert Error(why) = pull("wrong", packed, wrong, out)
  assert string.contains(why, "keeping what is here")
  let assert Some(_) = graph.status(out)
  assert simplifile.is_file(out <> ".download") == Ok(False)

  // So is a file that is not a database, however well its sha matches.
  let junk = "build/graph-pull-junk.txt"
  let assert Ok(Nil) = simplifile.write(junk, "not a database, just words\n")
  let assert Ok(Nil) =
    simplifile.write(pack, "sha256sum " <> junk <> " | cut -d' ' -f1\n")
  let assert Ok(junk_sha) = run_script(pack)
  let assert Error(why) = pull("junk", junk, string.trim(junk_sha), out)
  assert string.contains(why, "not a SQLite file")
  let assert Some(status) = graph.status(out)
  assert status.awards == 3
  // Nothing but the graph and its sha is left on the disk.
  list.each([".part", ".pipe", ".sum", ".download"], fn(suffix) {
    assert simplifile.is_file(out <> suffix) == Ok(False)
  })
}

/// A 2 GB volume cannot hold two 0.9 GB graphs. There the old one goes
/// first, so a new graph needs no more disk than the old one used.
pub fn a_host_with_no_room_for_two_graphs_replaces_the_old_one_test() {
  let built = build("pull-small")
  let out = "build/graph-pulled-small.db"
  list.each(["", ".sha256", ".part", ".pipe", ".sum"], fn(suffix) {
    simplifile.delete(out <> suffix)
  })
  let packed = "build/graph-pull-small-src.db.gz"
  let pack = "build/graph-pack-small.sh"
  let sha_of = fn(script) {
    let assert Ok(Nil) = simplifile.write(pack, script)
    let assert Ok(sha) = run_script(pack)
    string.trim(sha)
  }
  let sha =
    sha_of(
      "gzip -c "
      <> built
      <> " > "
      <> packed
      <> "\nsha256sum "
      <> packed
      <> " | cut -d' ' -f1\n",
    )

  // Nothing here yet: no room is needed beyond the graph itself.
  let assert Ok(said) = pull_on_a_full_disk("small-first", packed, sha, out)
  assert string.contains(said, "in place")
  assert !string.contains(said, "removing")

  // The same graph again is not fetched again, so nothing is removed.
  let assert Ok(said) = pull_on_a_full_disk("small-again", packed, sha, out)
  assert string.contains(said, "already have")
  let assert Some(_) = graph.status(out)

  // A new graph: the old one is removed, then the new one is in place.
  let repacked = "build/graph-pull-small-src2.db.gz"
  let sha2 =
    sha_of(
      "gzip -9 -c "
      <> built
      <> " > "
      <> repacked
      <> "\nsha256sum "
      <> repacked
      <> " | cut -d' ' -f1\n",
    )
  let assert Ok(said) = pull_on_a_full_disk("small-new", repacked, sha2, out)
  assert string.contains(said, "removing the one here first")
  assert string.contains(said, "in place")
  let assert Some(status) = graph.status(out)
  assert status.awards == 3

  // The cost of no room: a bad download leaves no graph, and says so.
  let wrong = string.repeat("0", 64)
  let assert Error(why) = pull_on_a_full_disk("small-wrong", packed, wrong, out)
  assert string.contains(why, "there is no graph until a later start")
  assert graph.status(out) == None
  list.each([".part", ".pipe", ".sum", ".sha256"], fn(suffix) {
    assert simplifile.is_file(out <> suffix) == Ok(False)
  })
}
