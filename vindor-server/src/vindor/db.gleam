//// The one SQLite file (`vindor.db`): contracts, partners, your
//// profile, the search vectors, Jev's cached answers, and the event log the
//// Monitor tab reads. Seeded from `priv/seed/` on first start; delete the
//// file to start over.

import gleam/dynamic/decode
import gleam/json.{type Json}
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import simplifile
import sqlight.{type Connection}
import vindor/atproto/board as atproto_board
import vindor/atproto/log as atproto_log
import vindor/atproto/sessions as atproto_sessions
import vindor/embed/model2vec.{type Model}
import vindor/embed/vectors
import vindor/finder/schema as finder_schema
import vindor/matching/tier_engine
import vindor/web/unsubscribe
import vindor_core/contract.{type Contract, Contract}

pub type Partner {
  Partner(
    did: String,
    name: String,
    capabilities: String,
    naics: List(String),
    certifications: List(String),
    states: List(String),
    first_contract: Bool,
  )
}

/// You: the business the matches are for. Same shape as a partner.
pub type Profile =
  Partner

const schema = "
create table if not exists contracts (
  id text primary key, title text not null, agency text not null,
  office text not null, kind text not null, naics text not null,
  set_aside text not null, set_aside_label text not null, state text not null,
  deadline text not null, link text not null, description text not null);
create table if not exists partners (did text primary key, json text not null);
create table if not exists profile (id integer primary key check (id = 1), json text not null);
create table if not exists member_profiles (
  did text primary key, json text not null, updated_at text not null);
create table if not exists vectors (
  kind text not null, id text not null, recipe text not null, vec blob not null,
  primary key (kind, id));
create table if not exists jev_cache (
  key text primary key, response text not null, created_at text not null default (datetime('now')));
-- How many questions Jev was asked each day (UTC), for the daily limit. Kept
-- apart from `events`, which drops its oldest rows on a busy day.
create table if not exists jev_days (
  day text primary key, questions integer not null);
create table if not exists health (
  id integer primary key autoincrement,
  at text not null default (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  name text not null, status text not null, ms integer not null, detail text not null);
create table if not exists settings (key text primary key, value text not null);
-- What the alert keeps: route is not pass, rank at least this, the best
-- this many, out of the closest `alert_pool` new notices. Real defaults, so
-- a missing setting can never silence the alert.
insert or ignore into settings (key, value) values
  ('alert_min_rank', '0.45'), ('alert_max_items', '10'), ('alert_pool', '40');
create table if not exists alerts (
  id integer primary key autoincrement,
  at text not null default (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  recipient text not null, subject text not null,
  items integer not null, reminders integer not null,
  provider_id text not null, status text not null, detail text not null);
-- A notice goes in here only after the mail provider accepted the email it
-- was in, so nothing is emailed twice and a failed send is tried again.
create table if not exists alert_items (
  contract_id text primary key, alert_id integer not null);
-- A notice you follow, from tracking to its award result (`vindor/pursuit`).
-- `owner` is 'local' until there are accounts.
create table if not exists pursuits (
  owner text not null, contract_id text not null, stage text not null,
  role text not null default '', partner text not null default '',
  partner_secured integer not null default 0,
  held_before text not null default '',
  reminded_7 integer not null default 0,
  reminded_2 integer not null default 0,
  created_at text not null, updated_at text not null,
  primary key (owner, contract_id)) without rowid;
-- The history of a pursuit: every stage move, change of facts, note,
-- reading, answer about the notice and ticked item, in the order they
-- happened. It is the pursuit's waggle log (vindor/pursuit). `event_id` is
-- waggle's id ('' on rows from before), `body` the event's JSON.
create table if not exists pursuit_events (
  id integer primary key autoincrement,
  owner text not null, contract_id text not null, at text not null,
  kind text not null, from_stage text not null, to_stage text not null,
  text text not null, event_id text not null default '',
  body text not null default '');
create index if not exists pursuit_events_of
  on pursuit_events (owner, contract_id, id);
-- What the matcher said about a tracked notice at a moment in time, kept so
-- the award result can be set beside it. `source` is 'jev' or 'rules'.
create table if not exists evaluations (
  id integer primary key autoincrement,
  owner text not null, contract_id text not null, at text not null,
  source text not null, detail text not null,
  route text not null, route_probability real not null,
  fit integer not null, fit_label text not null,
  capacity integer not null, capacity_label text not null,
  eligible real not null, partner text not null, rank real not null,
  rules_route text not null);
create index if not exists evaluations_of
  on evaluations (owner, contract_id, id);
create table if not exists events (
  id integer primary key autoincrement,
  at text not null default (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  kind text not null, ok integer not null, ms integer not null,
  cached integer not null, tokens integer not null,
  summary text not null, detail text not null);
-- The open-alternatives feed as the daily refresh last fetched it
-- (`vindor/alternatives`): one row, replaced whole.
create table if not exists alternatives_feed (
  fetched_at text not null, body text not null);
-- News for the members who follow an open-alternatives entry
-- (`vindor/alternatives/news`). A watch is when Vindor started looking on a
-- member's behalf; each happening seen since has a row in follow_news,
-- baseline 1 when it was already there at the watch (never shown).
create table if not exists follow_watch (
  did text not null, subject text not null, since text not null,
  primary key (did, subject));
create table if not exists follow_news (
  did text not null, subject text not null, key text not null,
  found_at text not null, baseline integer not null, body text not null,
  primary key (did, subject, key));
create index if not exists follow_news_found on follow_news (did, found_at);
-- Live federal software awards the public could build in the open, built
-- from the contract graph by the daily refresh (`vindor/candidates`) and
-- replaced whole. One 0/1 column a signal, so filters and counts are SQL;
-- `signals` is the JSON the page shows. No amounts.
create table if not exists open_candidates (
  piid text not null, office_code text not null, office_name text not null,
  agency text not null, text text not null, uei text not null,
  company text not null, naics text not null, psc text not null,
  end_date text not null, signal_count integer not null,
  custom integer not null, one_way_in integer not null,
  long_hold integer not null, rebid_soon integer not null,
  shared_need integer not null default 0,
  cited integer not null default 0, cited_entry text not null default '',
  not_competed integer not null, one_offer integer not null,
  signals text not null);
create index if not exists open_candidates_rank
  on open_candidates (signal_count desc, end_date);
create index if not exists open_candidates_agency
  on open_candidates (agency, signal_count desc, end_date);
-- Jev's reading of what an open candidate is mainly for
-- (`vindor/candidates/reading`): one of its option keys, and how sure it is.
-- Its own table, so the daily rebuild of open_candidates keeps it.
create table if not exists candidate_readings (
  piid text not null, office_code text not null,
  mainly_for text not null, confidence real not null,
  primary key (piid, office_code));
-- For each open candidate with the shared-need signal, up to ten of the
-- other offices that buy similar work, closest first (rank 0 the closest).
-- Rebuilt with open_candidates.
create table if not exists candidate_buyers (
  piid text not null, office_code text not null, buyer_code text not null,
  buyer_name text not null, buyer_agency text not null, rank integer not null,
  primary key (piid, office_code, buyer_code));
-- San Francisco city supplier contracts (`vindor/sf_contracts`), pulled from
-- DataSF and replaced whole. No amount, price, rate or value is read or
-- stored: only the fields that say who holds the contract and why it is
-- worth watching.
create table if not exists sf_contracts (
  contract_no text not null, title text not null, term_start text not null,
  term_end text not null, contract_type text not null, authority text not null,
  department_code text not null, department text not null,
  prime_contractor text not null, supplier text not null,
  lbe_status text not null, constituent text not null, scope text not null,
  sole_source integer not null, software integer not null);
create index if not exists sf_contracts_no on sf_contracts (contract_no);
create index if not exists sf_contracts_prime on sf_contracts (prime_contractor);
"

pub fn open(path: String) -> Result(Connection, sqlight.Error) {
  use conn <- result.try(sqlight.open(path))
  use _ <- result.try(sqlight.exec("pragma journal_mode = wal;", conn))
  use _ <- result.try(sqlight.exec("pragma busy_timeout = 5000;", conn))
  Ok(conn)
}

/// Stars came before pursuits. Each star becomes a pursuit at Tracking that
/// keeps its reminder flags, and the old table goes.
const stars_to_pursuits = "
begin immediate;
insert or ignore into pursuits
  (owner, contract_id, stage, reminded_7, reminded_2, created_at, updated_at)
  select 'local', contract_id, 'tracking', reminded_7, reminded_2, at, at
  from stars;
insert into pursuit_events
  (owner, contract_id, at, kind, from_stage, to_stage, text)
  select 'local', contract_id, at, 'stage', '', 'tracking',
    'Starred before pursuits existed.'
  from stars;
drop table stars;
commit;
"

pub fn migrate(conn: Connection) -> Result(Nil, sqlight.Error) {
  use _ <- result.try(sqlight.exec(schema, conn))
  // The atproto event log, the records folded from it, and sign-ins.
  use _ <- result.try(atproto_log.migrate(conn))
  use _ <- result.try(sqlight.exec(atproto_sessions.schema, conn))
  use _ <- result.try(sqlight.exec(atproto_board.schema, conn))
  // The finder's facts about notices, its word indexes and the NAICS tables.
  use _ <- result.try(sqlight.exec(finder_schema.sql, conn))
  // Unsubscribe tokens copied from the old portal, and the do-not-email list.
  use _ <- result.try(sqlight.exec(unsubscribe.schema, conn))
  // The model-tier engine's runs (`vindor/matching/tier_engine`, T366).
  use _ <- result.try(sqlight.exec(tier_engine.schema, conn))
  // The board is built from the log. When its tables or checks have
  // changed since this database last saw them, build it again.
  use _ <- result.try(
    case setting(conn, "board_version", "") == atproto_board.version {
      True -> Ok(Nil)
      False -> {
        use _ <- result.map(atproto_log.replay(conn))
        set_setting(conn, "board_version", atproto_board.version)
      }
    },
  )
  use _ <- result.try(
    case
      scalar(
        conn,
        "select count(*) from sqlite_master where name = 'stars'",
        [],
      )
    {
      0 -> Ok(Nil)
      _ -> sqlight.exec(stars_to_pursuits, conn)
    },
  )
  // Where a partner came from: 'seed' (the made-up sample) or 'network' (a
  // member's own record, `vindor/matching/members`).
  use _ <- result.try(
    case
      scalar(
        conn,
        "select count(*) from pragma_table_info('partners') where name = 'source'",
        [],
      )
    {
      0 ->
        sqlight.exec(
          "alter table partners add column source text not null default 'seed'",
          conn,
        )
      _ -> Ok(Nil)
    },
  )
  // Columns added after the first version. `alter table` has no
  // "if not exists", so look before adding.
  let have =
    sqlight.query(
      "select name from pragma_table_info('contracts')",
      on: conn,
      with: [],
      expecting: decode.at([0], decode.string),
    )
    |> result.unwrap([])
  [
    // When this notice was first seen by the daily ingest ('' for the seed).
    #("first_seen", "text not null default ''"),
    // 0 once the deadline has passed or SAM.gov no longer lists it.
    #("active", "integer not null default 1"),
    // What the text looked like when it was embedded.
    #("hash", "text not null default ''"),
  ]
  |> list.filter(fn(column) { !list.contains(have, column.0) })
  |> list.try_each(fn(column) {
    sqlight.exec(
      "alter table contracts add column " <> column.0 <> " " <> column.1,
      conn,
    )
  })
  |> result.try(fn(_) { migrate_open_candidates(conn) })
  |> result.try(fn(_) { migrate_pursuit_events(conn) })
}

/// A pursuit's history became its waggle log (T338).
fn migrate_pursuit_events(conn: Connection) -> Result(Nil, sqlight.Error) {
  let have =
    sqlight.query(
      "select name from pragma_table_info('pursuit_events')",
      on: conn,
      with: [],
      expecting: decode.at([0], decode.string),
    )
    |> result.unwrap([])
  [
    #("event_id", "text not null default ''"),
    #("body", "text not null default ''"),
  ]
  |> list.filter(fn(column) { !list.contains(have, column.0) })
  |> list.try_each(fn(column) {
    sqlight.exec(
      "alter table pursuit_events add column " <> column.0 <> " " <> column.1,
      conn,
    )
  })
}

/// The cited-record and shared-need signals, added after the first version.
fn migrate_open_candidates(conn: Connection) -> Result(Nil, sqlight.Error) {
  let have =
    sqlight.query(
      "select name from pragma_table_info('open_candidates')",
      on: conn,
      with: [],
      expecting: decode.at([0], decode.string),
    )
    |> result.unwrap([])
  [
    #("cited", "integer not null default 0"),
    #("cited_entry", "text not null default ''"),
    #("shared_need", "integer not null default 0"),
  ]
  |> list.filter(fn(column) { !list.contains(have, column.0) })
  |> list.try_each(fn(column) {
    sqlight.exec(
      "alter table open_candidates add column " <> column.0 <> " " <> column.1,
      conn,
    )
  })
}

// --- seed -------------------------------------------------------------------

/// Load `priv/seed/*.jsonl` if the tables are empty. Returns how many rows
/// were added.
pub fn seed(conn: Connection, priv: String) -> Result(#(Int, Int), String) {
  use contracts <- result.try(read_jsonl(
    priv <> "/seed/contracts.jsonl",
    contract_decoder(),
  ))
  use partners <- result.try(read_jsonl(
    priv <> "/seed/partners.jsonl",
    partner_decoder(),
  ))
  let added_contracts = case count(conn, "contracts") {
    0 -> {
      list.each(contracts, insert_contract(conn, _))
      list.length(contracts)
    }
    _ -> 0
  }
  let added_partners = case count(conn, "partners") {
    0 -> {
      list.each(partners, insert_partner(conn, _))
      list.length(partners)
    }
    _ -> 0
  }
  // The first seed profile is "you" until you edit it.
  case count(conn, "profile"), partners {
    0, [first, ..] -> {
      let _ = save_profile(conn, first)
      Nil
    }
    _, _ -> Nil
  }
  Ok(#(added_contracts, added_partners))
}

fn read_jsonl(
  path: String,
  decoder: decode.Decoder(a),
) -> Result(List(a), String) {
  use text <- result.try(
    simplifile.read(path) |> result.replace_error("cannot read " <> path),
  )
  text
  |> string.split("\n")
  |> list.filter(fn(line) { string.trim(line) != "" })
  |> list.try_map(fn(line) {
    json.parse(line, decoder)
    |> result.replace_error("bad line in " <> path <> ": " <> line)
  })
}

pub fn count(conn: Connection, table: String) -> Int {
  sqlight.query(
    "select count(*) from " <> table,
    on: conn,
    with: [],
    expecting: decode.at([0], decode.int),
  )
  |> result.try(fn(rows) { list.first(rows) |> result.replace_error(empty()) })
  |> result.unwrap(0)
}

fn empty() -> sqlight.Error {
  sqlight.SqlightError(sqlight.GenericError, "no rows", -1)
}

fn insert_contract(conn: Connection, c: Contract) -> Nil {
  let _ =
    sqlight.query(
      "insert or replace into contracts
         (id, title, agency, office, kind, naics, set_aside, set_aside_label,
          state, deadline, link, description)
       values (?,?,?,?,?,?,?,?,?,?,?,?)",
      on: conn,
      with: [
        sqlight.text(c.id),
        sqlight.text(c.title),
        sqlight.text(c.agency),
        sqlight.text(c.office),
        sqlight.text(c.kind),
        sqlight.text(c.naics),
        sqlight.text(c.set_aside),
        sqlight.text(c.set_aside_label),
        sqlight.text(c.state),
        sqlight.text(c.deadline),
        sqlight.text(c.link),
        sqlight.text(c.description),
      ],
      expecting: decode.success(Nil),
    )
  Nil
}

fn insert_partner(conn: Connection, p: Partner) -> Nil {
  let _ =
    sqlight.query(
      "insert or replace into partners (did, json) values (?, ?)",
      on: conn,
      with: [
        sqlight.text(p.did),
        sqlight.text(partner_to_json(p) |> json.to_string),
      ],
      expecting: decode.success(Nil),
    )
  Nil
}

// --- reads ------------------------------------------------------------------

/// A notice that can still be answered: SAM.gov lists it and its deadline
/// has not passed. For a query that names `contracts` as `c`; the `?` is
/// today's date (YYYY-MM-DD).
///
/// `active` alone is not enough. Only the ingest clears it, so between two
/// ingests, and on a copy that never ingests, a notice stays `active` after
/// its deadline.
pub const is_open = "c.active = 1 and c.deadline >= ?"

/// The partners to match and search over: the members on the network, or,
/// while there are none, the made-up sample a fresh copy starts with. Real
/// businesses and made-up ones are never mixed.
pub fn partners(conn: Connection) -> List(Partner) {
  sqlight.query(
    "select json from partners
     where source = 'network'
        or not exists (select 1 from partners where source = 'network')
     order by did",
    on: conn,
    with: [],
    expecting: decode.at([0], decode.string),
  )
  |> result.unwrap([])
  |> list.filter_map(fn(text) { json.parse(text, partner_decoder()) })
}

/// The members already in the pool: each DID with its stored JSON.
pub fn network_partners(conn: Connection) -> List(#(String, String)) {
  sqlight.query(
    "select did, json from partners where source = 'network'",
    on: conn,
    with: [],
    expecting: {
      use did <- decode.field(0, decode.string)
      use text <- decode.field(1, decode.string)
      decode.success(#(did, text))
    },
  )
  |> result.unwrap([])
}

/// Add a member to the pool, or replace them. The old vector is dropped,
/// so `embed_missing` makes one for the new text.
pub fn put_network_partner(conn: Connection, p: Partner) -> Nil {
  let _ =
    sqlight.query(
      "insert into partners (did, json, source) values (?, ?, 'network')
       on conflict (did) do update set
         json = excluded.json, source = 'network'",
      on: conn,
      with: [
        sqlight.text(p.did),
        sqlight.text(partner_to_json(p) |> json.to_string),
      ],
      expecting: decode.success(Nil),
    )
  drop_partner_vector(conn, p.did)
}

/// Take a member out of the pool: their record is gone or hidden.
pub fn drop_network_partner(conn: Connection, did: String) -> Nil {
  let _ =
    sqlight.query(
      "delete from partners where did = ? and source = 'network'",
      on: conn,
      with: [sqlight.text(did)],
      expecting: decode.success(Nil),
    )
  drop_partner_vector(conn, did)
}

/// Take the made-up sample out, vectors and all, and say how many went. The
/// public copy does this: a visitor must never be told to team up with a
/// business that does not exist.
pub fn drop_sample_partners(conn: Connection) -> Int {
  let sample =
    sqlight.query(
      "delete from partners where source = 'seed' returning did",
      on: conn,
      with: [],
      expecting: decode.at([0], decode.string),
    )
    |> result.unwrap([])
  list.each(sample, drop_partner_vector(conn, _))
  list.length(sample)
}

fn drop_partner_vector(conn: Connection, did: String) -> Nil {
  let _ =
    sqlight.query(
      "delete from vectors where kind = 'partner' and id = ?",
      on: conn,
      with: [sqlight.text(did)],
      expecting: decode.success(Nil),
    )
  Nil
}

pub fn profile(conn: Connection) -> Result(Profile, Nil) {
  sqlight.query(
    "select json from profile where id = 1",
    on: conn,
    with: [],
    expecting: decode.at([0], decode.string),
  )
  |> result.replace_error(Nil)
  |> result.try(list.first)
  |> result.try(fn(text) {
    json.parse(text, partner_decoder()) |> result.replace_error(Nil)
  })
}

pub fn save_profile(
  conn: Connection,
  p: Profile,
) -> Result(Nil, sqlight.Error) {
  sqlight.query(
    "insert into profile (id, json) values (1, ?)
     on conflict (id) do update set json = excluded.json",
    on: conn,
    with: [sqlight.text(partner_to_json(p) |> json.to_string)],
    expecting: decode.success(Nil),
  )
  |> result.replace(Nil)
}

/// The `did` on the profile once the owner of this copy has edited it. Until
/// then the profile is the first seed business, and still carries its DID.
pub const local_did = "did:local:you"

/// A member's own profile, by the DID they signed in with. On a copy that
/// people sign in to, each member has a row; `profile` stays the sample
/// everyone else sees.
pub fn member_profile(conn: Connection, did: String) -> Result(Profile, Nil) {
  sqlight.query(
    "select json from member_profiles where did = ?",
    on: conn,
    with: [sqlight.text(did)],
    expecting: decode.at([0], decode.string),
  )
  |> result.replace_error(Nil)
  |> result.try(list.first)
  |> result.try(fn(text) {
    json.parse(text, partner_decoder()) |> result.replace_error(Nil)
  })
}

pub fn save_member_profile(
  conn: Connection,
  did: String,
  p: Profile,
  now: String,
) -> Result(Nil, sqlight.Error) {
  sqlight.query(
    "insert into member_profiles (did, json, updated_at) values (?, ?, ?)
     on conflict (did) do update set
       json = excluded.json, updated_at = excluded.updated_at",
    on: conn,
    with: [
      sqlight.text(did),
      sqlight.text(partner_to_json(Partner(..p, did:)) |> json.to_string),
      sqlight.text(now),
    ],
    expecting: decode.success(Nil),
  )
  |> result.replace(Nil)
}

// --- vectors ----------------------------------------------------------------

/// Embed every contract and partner that has no vector for this recipe yet.
pub fn embed_missing(conn: Connection, model: Model) -> Int {
  // Let SQLite find the rows with no current vector: with thousands of
  // notices, comparing lists in Gleam is far too slow.
  let missing_contracts =
    sqlight.query(
      "select c.* from contracts c
       left join vectors v
         on v.kind = 'contract' and v.id = c.id and v.recipe = ?
       where v.id is null and c.active = 1",
      on: conn,
      with: [sqlight.text(vectors.recipe)],
      expecting: contract_row(),
    )
    |> result.unwrap([])
    |> list.map(fn(c) { #("contract", c.id, contract_text(c)) })
  let have_partners =
    sqlight.query(
      "select id from vectors where kind = 'partner' and recipe = ?",
      on: conn,
      with: [sqlight.text(vectors.recipe)],
      expecting: decode.at([0], decode.string),
    )
    |> result.unwrap([])
  let missing_partners =
    partners(conn)
    |> list.filter(fn(p) { !list.contains(have_partners, p.did) })
    |> list.map(fn(p) { #("partner", p.did, partner_text(p)) })
  // Embed first, then write in one short transaction: the write lock is
  // held for a moment, not for the minute a first ingest takes to embed.
  let rows =
    list.append(missing_contracts, missing_partners)
    |> list.map(fn(row) {
      let #(kind, id, text) = row
      #(kind, id, vectors.to_blob(vectors.encode_or_zero(model, text)))
    })
  use <- transaction(conn)
  list.each(rows, fn(row) {
    let _ =
      sqlight.query(
        "insert or replace into vectors values (?, ?, ?, ?)",
        on: conn,
        with: [
          sqlight.text(row.0),
          sqlight.text(row.1),
          sqlight.text(vectors.recipe),
          sqlight.blob(row.2),
        ],
        expecting: decode.success(Nil),
      )
    Nil
  })
  list.length(rows)
}

/// `kind` is "contract" or "partner".
pub fn vectors_of(
  conn: Connection,
  kind: String,
) -> List(#(String, List(Float))) {
  sqlight.query(
    "select id, vec from vectors where kind = ? and recipe = ?",
    on: conn,
    with: [sqlight.text(kind), sqlight.text(vectors.recipe)],
    expecting: {
      use id <- decode.field(0, decode.string)
      use vec <- decode.field(1, decode.bit_array)
      decode.success(#(id, vectors.from_blob(vec)))
    },
  )
  |> result.unwrap([])
}

/// What is embedded for a contract: what the work is, who buys it, the
/// industry code, then the opening of the description.
pub fn contract_text(c: Contract) -> String {
  [c.title, c.agency, "NAICS " <> c.naics, string.slice(c.description, 0, 2000)]
  |> string.join(". ")
}

pub fn partner_text(p: Partner) -> String {
  [p.name, p.capabilities, "NAICS " <> string.join(p.naics, " ")]
  |> string.join(". ")
}

/// What is embedded for the business the matches are for: the work and its
/// codes. Not its name, which says nothing about the work and would count as
/// much as any other word.
pub fn profile_text(p: Partner) -> String {
  [p.capabilities, "NAICS " <> string.join(p.naics, " ")]
  |> string.join(". ")
}

// --- Jev cache ----------------------------------------------------------------

pub fn cached(conn: Connection, key: String) -> Result(String, Nil) {
  sqlight.query(
    "select response from jev_cache where key = ?",
    on: conn,
    with: [sqlight.text(key)],
    expecting: decode.at([0], decode.string),
  )
  |> result.replace_error(Nil)
  |> result.try(list.first)
}

pub fn cache(conn: Connection, key: String, response: String) -> Nil {
  let _ =
    sqlight.query(
      "insert or replace into jev_cache (key, response) values (?, ?)",
      on: conn,
      with: [sqlight.text(key), sqlight.text(response)],
      expecting: decode.success(Nil),
    )
  Nil
}

// --- JSON -------------------------------------------------------------------

fn contract_row() -> decode.Decoder(Contract) {
  use id <- decode.field(0, decode.string)
  use title <- decode.field(1, decode.string)
  use agency <- decode.field(2, decode.string)
  use office <- decode.field(3, decode.string)
  use kind <- decode.field(4, decode.string)
  use naics <- decode.field(5, decode.string)
  use set_aside <- decode.field(6, decode.string)
  use set_aside_label <- decode.field(7, decode.string)
  use state <- decode.field(8, decode.string)
  use deadline <- decode.field(9, decode.string)
  use link <- decode.field(10, decode.string)
  use description <- decode.field(11, decode.string)
  decode.success(Contract(
    id:,
    title:,
    agency:,
    office:,
    kind:,
    naics:,
    set_aside:,
    set_aside_label:,
    state:,
    deadline:,
    link:,
    description:,
  ))
}

fn contract_decoder() -> decode.Decoder(Contract) {
  use id <- decode.field("id", decode.string)
  use title <- decode.field("title", decode.string)
  use agency <- decode.field("agency", decode.string)
  use office <- decode.field("office", decode.string)
  use kind <- decode.field("type", decode.string)
  use naics <- decode.field("naics", decode.string)
  use set_aside <- decode.field("set_aside", decode.string)
  use set_aside_label <- decode.field("set_aside_label", decode.string)
  use state <- decode.field("state", decode.string)
  use deadline <- decode.field("deadline", decode.string)
  use link <- decode.field("link", decode.string)
  use description <- decode.field("description", decode.string)
  decode.success(Contract(
    id:,
    title:,
    agency:,
    office:,
    kind:,
    naics:,
    set_aside:,
    set_aside_label:,
    state:,
    deadline:,
    link:,
    description:,
  ))
}

pub fn partner_decoder() -> decode.Decoder(Partner) {
  use did <- decode.optional_field("did", "did:local:you", decode.string)
  use name <- decode.field("name", decode.string)
  use capabilities <- decode.field("capabilities", decode.string)
  use naics <- decode.optional_field("naics", [], decode.list(decode.string))
  use certifications <- decode.optional_field(
    "certifications",
    [],
    decode.list(decode.string),
  )
  use states <- decode.optional_field("states", [], decode.list(decode.string))
  use first_contract <- decode.optional_field(
    "first_contract",
    False,
    decode.bool,
  )
  decode.success(Partner(
    did:,
    name:,
    capabilities:,
    naics:,
    certifications:,
    states:,
    first_contract:,
  ))
}

pub fn partner_to_json(p: Partner) -> Json {
  json.object(partner_fields(p))
}

/// The fields of a partner, for a caller that adds its own beside them.
pub fn partner_fields(p: Partner) -> List(#(String, Json)) {
  [
    #("did", json.string(p.did)),
    #("name", json.string(p.name)),
    #("capabilities", json.string(p.capabilities)),
    #("naics", json.array(p.naics, json.string)),
    #("certifications", json.array(p.certifications, json.string)),
    #("states", json.array(p.states, json.string)),
    #("first_contract", json.bool(p.first_contract)),
  ]
}

/// A contract for the browser: everything but the full description.
pub fn contract_to_json(c: Contract) -> Json {
  json.object([
    #("id", json.string(c.id)),
    #("title", json.string(c.title)),
    #("agency", json.string(c.agency)),
    #("office", json.string(c.office)),
    #("type", json.string(c.kind)),
    #("naics", json.string(c.naics)),
    #("set_aside", json.string(c.set_aside)),
    #("set_aside_label", json.string(c.set_aside_label)),
    #("state", json.string(c.state)),
    #("deadline", json.string(c.deadline)),
    #("link", json.string(c.link)),
    #("excerpt", json.string(string.slice(c.description, 0, 280))),
  ])
}

// --- events -------------------------------------------------------------------

/// Something the server did, for the Monitor tab. `kind` is `jev`, `search`,
/// `embed`, `matches` or `boot`. `cached` and `tokens` only mean something
/// for `jev`; `detail` is a JSON object, different per kind.
pub type Event {
  Event(
    id: Int,
    at: String,
    kind: String,
    ok: Bool,
    ms: Int,
    cached: Bool,
    tokens: Int,
    summary: String,
    detail: String,
  )
}

/// How many events to keep. Older ones are dropped as new ones arrive.
pub const events_kept = 5000

pub fn log_event(
  conn: Connection,
  kind kind: String,
  ok ok: Bool,
  ms ms: Int,
  cached cached: Bool,
  tokens tokens: Int,
  summary summary: String,
  detail detail: Json,
) -> Nil {
  let _ =
    sqlight.query(
      "insert into events (kind, ok, ms, cached, tokens, summary, detail)
       values (?, ?, ?, ?, ?, ?, ?)",
      on: conn,
      with: [
        sqlight.text(kind),
        sqlight.bool(ok),
        sqlight.int(ms),
        sqlight.bool(cached),
        sqlight.int(tokens),
        sqlight.text(summary),
        sqlight.text(json.to_string(detail)),
      ],
      expecting: decode.success(Nil),
    )
  let _ =
    sqlight.query(
      "delete from events where id <= (select max(id) from events) - ?",
      on: conn,
      with: [sqlight.int(events_kept)],
      expecting: decode.success(Nil),
    )
  Nil
}

fn event_row() -> decode.Decoder(Event) {
  use id <- decode.field(0, decode.int)
  use at <- decode.field(1, decode.string)
  use kind <- decode.field(2, decode.string)
  use ok <- decode.field(3, sqlight.decode_bool())
  use ms <- decode.field(4, decode.int)
  use cached <- decode.field(5, sqlight.decode_bool())
  use tokens <- decode.field(6, decode.int)
  use summary <- decode.field(7, decode.string)
  use detail <- decode.field(8, decode.string)
  decode.success(Event(
    id:,
    at:,
    kind:,
    ok:,
    ms:,
    cached:,
    tokens:,
    summary:,
    detail:,
  ))
}

const event_columns = "id, at, kind, ok, ms, cached, tokens, summary, detail"

/// Events newer than `after`, newest first, at most `limit`.
pub fn events_after(conn: Connection, after: Int, limit: Int) -> List(Event) {
  sqlight.query("select " <> event_columns <> " from events where id > ?
     order by id desc limit ?", on: conn, with: [
    sqlight.int(after),
    sqlight.int(limit),
  ], expecting: event_row())
  |> result.unwrap([])
}

/// Every kept event of one kind, newest first.
pub fn events_of(conn: Connection, kind: String) -> List(Event) {
  sqlight.query("select " <> event_columns <> " from events where kind = ?
     order by id desc", on: conn, with: [sqlight.text(kind)], expecting: event_row())
  |> result.unwrap([])
}

/// Count one question sent to Jev today. An answer from the cache is free and
/// is not counted.
pub fn count_jev_question(conn: Connection) -> Nil {
  let _ =
    sqlight.exec(
      "insert into jev_days (day, questions) values (date('now'), 1)
       on conflict (day) do update set questions = questions + 1",
      conn,
    )
  Nil
}

/// How many questions Jev was asked today (UTC). An error when the count
/// cannot be read, so a limit can stop instead of guessing 0.
pub fn jev_questions_today(conn: Connection) -> Result(Int, sqlight.Error) {
  sqlight.query(
    "select coalesce(sum(questions), 0) from jev_days where day = date('now')",
    on: conn,
    with: [],
    expecting: decode.at([0], decode.int),
  )
  |> result.map(fn(rows) { list.first(rows) |> result.unwrap(0) })
}

/// Forget Jev's cached answers. Returns how many there were.
pub fn clear_jev_cache(conn: Connection) -> Int {
  let n = count(conn, "jev_cache")
  let _ = sqlight.exec("delete from jev_cache", conn)
  n
}

/// One whole number from a query, 0 if it fails or is null.
pub fn scalar(conn: Connection, sql: String, with: List(sqlight.Value)) -> Int {
  sqlight.query(
    sql,
    on: conn,
    with:,
    expecting: decode.at([0], decode.optional(decode.int)),
  )
  |> result.replace_error(Nil)
  |> result.try(list.first)
  |> result.map(option.unwrap(_, 0))
  |> result.unwrap(0)
}

// --- health checks and settings -----------------------------------------------

/// One result of one health check. `status` is `ok`, `slow`, `fail` or `off`.
pub type Check {
  Check(name: String, status: String, ms: Int, detail: String, at: String)
}

/// How many health rows to keep (all checks together).
pub const health_kept = 2000

pub fn record_check(conn: Connection, check: Check) -> Nil {
  let _ =
    sqlight.query(
      "insert into health (name, status, ms, detail) values (?, ?, ?, ?)",
      on: conn,
      with: [
        sqlight.text(check.name),
        sqlight.text(check.status),
        sqlight.int(check.ms),
        sqlight.text(check.detail),
      ],
      expecting: decode.success(Nil),
    )
  let _ =
    sqlight.query(
      "delete from health where id <= (select max(id) from health) - ?",
      on: conn,
      with: [sqlight.int(health_kept)],
      expecting: decode.success(Nil),
    )
  Nil
}

/// The newest `limit` results of one check, newest first.
pub fn check_history(
  conn: Connection,
  name: String,
  limit: Int,
) -> List(Check) {
  sqlight.query(
    "select name, status, ms, detail, at from health where name = ?
     order by id desc limit ?",
    on: conn,
    with: [sqlight.text(name), sqlight.int(limit)],
    expecting: {
      use name <- decode.field(0, decode.string)
      use status <- decode.field(1, decode.string)
      use ms <- decode.field(2, decode.int)
      use detail <- decode.field(3, decode.string)
      use at <- decode.field(4, decode.string)
      decode.success(Check(name:, status:, ms:, detail:, at:))
    },
  )
  |> result.unwrap([])
}

pub fn setting(conn: Connection, key: String, default: String) -> String {
  sqlight.query(
    "select value from settings where key = ?",
    on: conn,
    with: [sqlight.text(key)],
    expecting: decode.at([0], decode.string),
  )
  |> result.replace_error(Nil)
  |> result.try(list.first)
  |> result.unwrap(default)
}

pub fn set_setting(conn: Connection, key: String, value: String) -> Nil {
  let _ =
    sqlight.query(
      "insert into settings (key, value) values (?, ?)
       on conflict (key) do update set value = excluded.value",
      on: conn,
      with: [sqlight.text(key), sqlight.text(value)],
      expecting: decode.success(Nil),
    )
  Nil
}

// --- the daily ingest ---------------------------------------------------------

/// Run `work` inside one transaction: thousands of small writes are slow
/// one commit at a time.
pub fn transaction(conn: Connection, work: fn() -> a) -> a {
  let _ = sqlight.exec("begin immediate", conn)
  let value = work()
  let _ = sqlight.exec("commit", conn)
  value
}

/// Contracts from a JSON-lines file, as the seed and
/// `scripts/refresh-contracts.py --all` write them.
pub fn read_contracts(path: String) -> Result(List(Contract), String) {
  read_jsonl(path, contract_decoder())
}

/// Every contract the ingest knows: id -> #(hash, active, deadline).
pub fn known_contracts(
  conn: Connection,
) -> List(#(String, #(String, Bool, String))) {
  sqlight.query(
    "select id, hash, active, deadline from contracts",
    on: conn,
    with: [],
    expecting: {
      use id <- decode.field(0, decode.string)
      use hash <- decode.field(1, decode.string)
      use active <- decode.field(2, sqlight.decode_bool())
      use deadline <- decode.field(3, decode.string)
      decode.success(#(id, #(hash, active, deadline)))
    },
  )
  |> result.unwrap([])
}

/// Add a notice, or replace its text. A new one gets `first_seen`; a changed
/// one keeps its date and loses its vector, so it is embedded again.
pub fn put_contract(
  conn: Connection,
  c: Contract,
  hash: String,
  first_seen: String,
) -> Nil {
  let _ =
    sqlight.query(
      "insert into contracts
         (id, title, agency, office, kind, naics, set_aside, set_aside_label,
          state, deadline, link, description, first_seen, active, hash)
       values (?,?,?,?,?,?,?,?,?,?,?,?,?,1,?)
       on conflict (id) do update set
         title = excluded.title, agency = excluded.agency,
         office = excluded.office, kind = excluded.kind,
         naics = excluded.naics, set_aside = excluded.set_aside,
         set_aside_label = excluded.set_aside_label, state = excluded.state,
         deadline = excluded.deadline, link = excluded.link,
         description = excluded.description, active = 1, hash = excluded.hash",
      on: conn,
      with: [
        sqlight.text(c.id),
        sqlight.text(c.title),
        sqlight.text(c.agency),
        sqlight.text(c.office),
        sqlight.text(c.kind),
        sqlight.text(c.naics),
        sqlight.text(c.set_aside),
        sqlight.text(c.set_aside_label),
        sqlight.text(c.state),
        sqlight.text(c.deadline),
        sqlight.text(c.link),
        sqlight.text(c.description),
        sqlight.text(first_seen),
        sqlight.text(hash),
      ],
      expecting: decode.success(Nil),
    )
  let _ =
    sqlight.query(
      "delete from vectors where kind = 'contract' and id = ?",
      on: conn,
      with: [sqlight.text(c.id)],
      expecting: decode.success(Nil),
    )
  Nil
}

pub fn set_active(conn: Connection, id: String, active: Bool) -> Nil {
  let _ =
    sqlight.query(
      "update contracts set active = ? where id = ?",
      on: conn,
      with: [sqlight.bool(active), sqlight.text(id)],
      expecting: decode.success(Nil),
    )
  Nil
}

/// #(id, naics) of every open notice: enough to rank them without loading
/// their text.
pub fn contract_index(
  conn: Connection,
  today: String,
) -> List(#(String, String)) {
  sqlight.query(
    "select c.id, c.naics from contracts c where " <> is_open,
    on: conn,
    with: [sqlight.text(today)],
    expecting: {
      use id <- decode.field(0, decode.string)
      use naics <- decode.field(1, decode.string)
      decode.success(#(id, naics))
    },
  )
  |> result.unwrap([])
}

/// These contracts, in no particular order. Open or not.
pub fn contracts_by_ids(conn: Connection, ids: List(String)) -> List(Contract) {
  case ids {
    [] -> []
    _ ->
      sqlight.query(
        "select * from contracts where id in ("
          <> string.join(list.map(ids, fn(_) { "?" }), ",")
          <> ")",
        on: conn,
        with: list.map(ids, sqlight.text),
        expecting: contract_row(),
      )
      |> result.unwrap([])
  }
}

/// Every contract, open or not (the eval's golden set names seed notices
/// whose deadlines pass).
pub fn every_contract(conn: Connection) -> List(Contract) {
  sqlight.query(
    "select * from contracts order by deadline",
    on: conn,
    with: [],
    expecting: contract_row(),
  )
  |> result.unwrap([])
}

/// The stored vectors of every open contract, still as blobs, for
/// `vectors.scores`.
pub fn contract_blobs(
  conn: Connection,
  today: String,
) -> List(#(String, BitArray)) {
  sqlight.query(
    "select v.id, v.vec from vectors v
     join contracts c on c.id = v.id
     where v.kind = 'contract' and v.recipe = ?1 and c.active = 1
       and c.deadline >= ?2",
    on: conn,
    with: [sqlight.text(vectors.recipe), sqlight.text(today)],
    expecting: {
      use id <- decode.field(0, decode.string)
      use vec <- decode.field(1, decode.bit_array)
      decode.success(#(id, vec))
    },
  )
  |> result.unwrap([])
}

/// The stored vectors of these contracts.
pub fn contract_blobs_by_ids(
  conn: Connection,
  ids: List(String),
) -> List(#(String, BitArray)) {
  sqlight.query(
    "select id, vec from vectors
     where kind = 'contract' and recipe = ?1
       and id in (select value from json_each(?2))",
    on: conn,
    with: [
      sqlight.text(vectors.recipe),
      sqlight.text(json.array(ids, json.string) |> json.to_string),
    ],
    expecting: {
      use id <- decode.field(0, decode.string)
      use vec <- decode.field(1, decode.bit_array)
      decode.success(#(id, vec))
    },
  )
  |> result.unwrap([])
}

/// Up to `most` open contracts, the same ones until the open list changes.
/// Ids are random, so their order is as good as a shuffle.
pub fn contract_sample(
  conn: Connection,
  today: String,
  most: Int,
) -> List(Contract) {
  sqlight.query(
    "select * from contracts c where " <> is_open <> " order by c.id limit ?",
    on: conn,
    with: [sqlight.text(today), sqlight.int(most)],
    expecting: contract_row(),
  )
  |> result.unwrap([])
}

pub fn open_contracts(conn: Connection, today: String) -> Int {
  scalar(conn, "select count(*) from contracts c where " <> is_open, [
    sqlight.text(today),
  ])
}

/// Open contracts and partners with no vector in the current recipe.
pub fn missing_vectors(conn: Connection) -> Int {
  scalar(
    conn,
    "select
       (select count(*) from contracts c
        left join vectors v
          on v.kind = 'contract' and v.id = c.id and v.recipe = ?1
        where c.active = 1 and v.id is null)
       + (select count(*) from partners p
          left join vectors v
            on v.kind = 'partner' and v.id = p.did and v.recipe = ?1
          where v.id is null)",
    [sqlight.text(vectors.recipe)],
  )
}
