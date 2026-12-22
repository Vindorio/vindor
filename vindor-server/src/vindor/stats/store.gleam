//// The Stats database: its own SQLite file, so `make reset` (which forgets
//// contracts and Jev's answers) leaves a slow data pull alone.

import gleam/dynamic/decode
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/config
import vindor/db

const schema = "
create table if not exists meta (
  key text primary key,
  value text not null
);

-- One TxDOT letting: a controlling CCSJ on the day it was let.
create table if not exists txdot_letting (
  ccsj text not null,
  let_date text not null,
  county text not null,
  district text not null,
  project_type text not null,
  project_class text not null,
  estimate real not null,
  bids integer not null,
  primary key (ccsj, let_date)
);

-- One bid in a letting. `vendors` is a JSON array: a joint bid has two names.
-- `item_sum` is quantity times unit price over the bid's item rows, to compare
-- with TxDOT's own `total`.
create table if not exists txdot_bid (
  ccsj text not null,
  let_date text not null,
  rank integer not null,
  vendors text not null,
  total real not null,
  item_rows integer not null,
  item_sum real not null,
  primary key (ccsj, let_date, rank)
);

-- One pay item of a letting, with the engineer's unit estimate.
create table if not exists txdot_line (
  ccsj text not null,
  let_date text not null,
  seq integer not null,
  code text not null,
  description text not null,
  unit text not null,
  est_price real not null,
  primary key (ccsj, let_date, seq)
) without rowid;

-- One bidder's quantity and unit price for one pay item. The quantity is the
-- bidder's own: an alternate the bidder did not take has quantity 0.
create table if not exists txdot_item (
  ccsj text not null,
  let_date text not null,
  rank integer not null,
  seq integer not null,
  quantity real not null,
  price real not null,
  primary key (ccsj, let_date, rank, seq)
) without rowid;

-- One bid scored against the estimate: `overall` is the bid over the estimate
-- on the items both priced, `unbalance` is how unevenly the items are priced.
create table if not exists txdot_score (
  ccsj text not null,
  let_date text not null,
  rank integer not null,
  items integer not null,
  scored integer not null,
  overall real not null,
  unbalance real not null,
  primary key (ccsj, let_date, rank)
) without rowid;

-- Counts taken while reading a month of item rows: first digits, ratio bins,
-- rows dropped and why.
create table if not exists txdot_tally (
  month text not null,
  kind text not null,
  key text not null,
  n integer not null,
  primary key (month, kind, key)
) without rowid;

-- Answers from a public API, by request, so a second pull costs nothing.
create table if not exists http_cache (
  key text primary key,
  body text not null,
  fetched_at text not null
);

-- One federal contract award in the cohort the pages study.
create table if not exists fed_award (
  id text primary key,
  piid text not null,
  recipient text not null,
  recipient_uei text not null,
  parent_uei text not null,
  agency text not null,
  sub_agency text not null,
  date_signed text not null,
  total_obligation real not null,
  pricing_code text not null,
  pricing text not null,
  competed_code text not null,
  competed text not null,
  procedures text not null,
  -- Offers received, or null when the award does not say.
  offers integer,
  subawards integer not null,
  fetched_at text not null
);

-- One action on an award: the base award (modification 0) and each change.
create table if not exists fed_action (
  award_id text not null,
  seq integer not null,
  modification text not null,
  action_date text not null,
  action_type text not null,
  action_type_description text not null,
  obligation real not null,
  primary key (award_id, seq)
) without rowid;

-- One report of a subcontract under a prime award. The same subaward is
-- often reported more than once, so these are reports, not subawards.
create table if not exists fed_subaward (
  prime_award text not null,
  prime_piid text not null,
  prime_name text not null,
  prime_uei text not null,
  sub_id text not null,
  sub_name text not null,
  sub_uei text not null,
  sub_date text not null,
  amount real not null,
  sub_agency text not null
);

-- The ceiling of each award (base and all options): `current` from the
-- award's detail, `at_award` from the base action in the transaction file.
create table if not exists fed_ceiling (
  award_id text primary key,
  current real not null,
  at_award real
);

-- What USAspending has on record for a company: its registered name,
-- parent and address. Evidence for whether two UEIs are one company.
create table if not exists fed_recipient (
  uei text primary key,
  recipient_id text not null,
  name text not null,
  level text not null,
  parent_uei text not null,
  parent_name text not null,
  address text not null,
  city text not null,
  state text not null,
  zip text not null,
  alternate_names text not null,
  fetched_at text not null
) without rowid;

-- Names filed under more than one UEI: one row per group, as of the last
-- pull. The id is the group's UEIs, sorted and joined with a hyphen.
create table if not exists name_match (
  id text primary key,
  name text not null
) without rowid;

-- What a person decided about a group of matching names: 'same' or
-- 'different'. Only a person writes here.
create table if not exists verdict (
  id text primary key,
  answer text not null,
  at text not null
) without rowid;

-- What a model read in a group's name: the probability that the name is
-- distinctive. It is one reason behind a suggestion and changes no number.
-- (`suggestion` held answers to an older question and is no longer read.)
drop table if exists suggestion;
create table if not exists name_reading (
  id text primary key,
  distinctive real not null,
  model text not null,
  at text not null
) without rowid;

-- What a model read in a pay item's description: when in the job its work
-- is mostly done. Asked twice, the options the second time in reverse order.
-- A label; it is never a number on a page.
create table if not exists item_timing (
  description text not null,
  unit text not null,
  label text not null,
  confidence real not null,
  reversed_label text not null,
  reversed_confidence real not null,
  model text not null,
  at text not null,
  primary key (description, unit)
) without rowid;

-- A person's answer to the same question, for a sample of the items: how
-- often the model agrees with a person. Only a person writes here.
create table if not exists item_timing_check (
  description text not null,
  unit text not null,
  answer text not null,
  at text not null,
  primary key (description, unit)
) without rowid;

-- What each data pull sent to each host: the only evidence of a request
-- limit where the source publishes none.
create table if not exists pull_log (
  at text not null,
  host text not null,
  requests integer not null,
  refused integer not null,
  seconds integer not null,
  primary key (at, host)
) without rowid;

-- How many of a vendor's unit prices start with each digit. Built again
-- from txdot_item after every pull; joint bids are left out.
create table if not exists txdot_vendor_digit (
  vendor text not null,
  digit integer not null,
  n integer not null,
  primary key (vendor, digit)
) without rowid;

-- Things found in the data that need a person: shown on /stats/review.
create table if not exists review (
  id text primary key,
  problem text not null,
  title text not null,
  reason text not null,
  source text not null,
  count integer not null
);
"

/// Where the file lives: `VINDOR_STATS_DB`, or `stats.db` beside the server.
pub fn path() -> String {
  config.get("VINDOR_STATS_DB") |> result.unwrap("stats.db")
}

pub fn migrate(conn: Connection) -> Result(Nil, sqlight.Error) {
  sqlight.exec(schema, conn)
}

/// Open the Stats database, creating its tables on first use.
pub fn with(run: fn(Connection) -> a) -> Result(a, String) {
  case db.open(path()) {
    Error(e) -> Error("can't open " <> path() <> ": " <> e.message)
    Ok(conn) -> {
      let outcome = case migrate(conn) {
        Ok(Nil) -> Ok(run(conn))
        Error(e) -> Error("can't create the stats tables: " <> e.message)
      }
      let _ = sqlight.close(conn)
      outcome
    }
  }
}

pub fn meta(conn: Connection, key: String) -> Option(String) {
  sqlight.query(
    "select value from meta where key = ?",
    on: conn,
    with: [sqlight.text(key)],
    expecting: decode.at([0], decode.string),
  )
  |> result.replace_error(Nil)
  |> result.try(list.first)
  |> option.from_result
}

pub fn set_meta(conn: Connection, key: String, value: String) -> Nil {
  let _ =
    sqlight.query(
      "insert into meta (key, value) values (?, ?)
       on conflict (key) do update set value = excluded.value",
      on: conn,
      with: [sqlight.text(key), sqlight.text(value)],
      expecting: decode.success(Nil),
    )
  Nil
}

/// A stored answer for this request, if there is one.
pub fn cached(conn: Connection, key: String) -> Result(#(String, String), Nil) {
  sqlight.query(
    "select body, fetched_at from http_cache where key = ?",
    on: conn,
    with: [sqlight.text(key)],
    expecting: {
      use body <- decode.field(0, decode.string)
      use fetched_at <- decode.field(1, decode.string)
      decode.success(#(body, fetched_at))
    },
  )
  |> result.replace_error(Nil)
  |> result.try(list.first)
}

pub fn cache(conn: Connection, key: String, body: String, at: String) -> Nil {
  let _ =
    sqlight.query(
      "insert into http_cache (key, body, fetched_at) values (?, ?, ?)
       on conflict (key) do update
       set body = excluded.body, fetched_at = excluded.fetched_at",
      on: conn,
      with: [sqlight.text(key), sqlight.text(body), sqlight.text(at)],
      expecting: decode.success(Nil),
    )
  Nil
}

/// A person's answer about one group of matching names.
pub type Verdict {
  Verdict(id: String, answer: String, at: String)
}

pub fn verdicts(conn: Connection) -> List(Verdict) {
  sqlight.query(
    "select id, answer, at from verdict order by id",
    on: conn,
    with: [],
    expecting: {
      use id <- decode.field(0, decode.string)
      use answer <- decode.field(1, decode.string)
      use at <- decode.field(2, decode.string)
      decode.success(Verdict(id:, answer:, at:))
    },
  )
  |> result.unwrap([])
}

/// Save an answer, or with "" take it back. `Error` when the id is not a
/// group of matching names from the last pull.
pub fn set_verdict(
  conn: Connection,
  id: String,
  answer: String,
  at: String,
) -> Result(Nil, Nil) {
  let known =
    sqlight.query(
      "select 1 from name_match where id = ?",
      on: conn,
      with: [sqlight.text(id)],
      expecting: decode.success(Nil),
    )
  case known, answer {
    Ok([_, ..]), "" ->
      sqlight.query(
        "delete from verdict where id = ?",
        on: conn,
        with: [sqlight.text(id)],
        expecting: decode.success(Nil),
      )
      |> result.replace(Nil)
      |> result.replace_error(Nil)
    Ok([_, ..]), "same" | Ok([_, ..]), "different" ->
      sqlight.query(
        "insert into verdict (id, answer, at) values (?, ?, ?)
         on conflict (id) do update
         set answer = excluded.answer, at = excluded.at",
        on: conn,
        with: [sqlight.text(id), sqlight.text(answer), sqlight.text(at)],
        expecting: decode.success(Nil),
      )
      |> result.replace(Nil)
      |> result.replace_error(Nil)
    _, _ -> Error(Nil)
  }
}

/// Replace the groups of matching names with those of this pull.
pub fn replace_matches(
  conn: Connection,
  groups: List(#(String, String)),
) -> Nil {
  let _ =
    sqlight.query(
      "delete from name_match",
      on: conn,
      with: [],
      expecting: decode.success(Nil),
    )
  list.each(groups, fn(group) {
    sqlight.query(
      "insert or replace into name_match (id, name) values (?, ?)",
      on: conn,
      with: [sqlight.text(group.0), sqlight.text(group.1)],
      expecting: decode.success(Nil),
    )
  })
}

/// How many groups of matching names no person has answered yet.
pub fn undecided(conn: Connection) -> Int {
  sqlight.query(
    "select count(*) from name_match m
     where not exists (select 1 from verdict v where v.id = m.id)",
    on: conn,
    with: [],
    expecting: decode.at([0], decode.int),
  )
  |> result.unwrap([])
  |> list.first
  |> result.unwrap(0)
}

/// A model's reading of each group's name: #(id, probability that the name
/// is distinctive, model).
pub fn readings(conn: Connection) -> List(#(String, Float, String)) {
  sqlight.query(
    "select id, distinctive, model from name_reading order by id",
    on: conn,
    with: [],
    expecting: {
      use id <- decode.field(0, decode.string)
      use distinctive <- decode.field(1, decode.float)
      use model <- decode.field(2, decode.string)
      decode.success(#(id, distinctive, model))
    },
  )
  |> result.unwrap([])
}

pub fn set_reading(
  conn: Connection,
  id: String,
  distinctive: Float,
  model: String,
  at: String,
) -> Nil {
  let _ =
    sqlight.query(
      "insert into name_reading (id, distinctive, model, at) values (?, ?, ?, ?)
       on conflict (id) do update
       set distinctive = excluded.distinctive, model = excluded.model,
           at = excluded.at",
      on: conn,
      with: [
        sqlight.text(id),
        sqlight.float(distinctive),
        sqlight.text(model),
        sqlight.text(at),
      ],
      expecting: decode.success(Nil),
    )
  Nil
}

/// A model's reading of when one pay item's work is mostly done: its answer
/// to the question, and to the same question with the options reversed.
pub type ItemTiming {
  ItemTiming(
    description: String,
    unit: String,
    label: String,
    confidence: Float,
    reversed_label: String,
    reversed_confidence: Float,
    model: String,
    at: String,
  )
}

pub fn set_timing(conn: Connection, t: ItemTiming) -> Nil {
  let _ =
    sqlight.query(
      "insert into item_timing (description, unit, label, confidence,
         reversed_label, reversed_confidence, model, at)
       values (?, ?, ?, ?, ?, ?, ?, ?)
       on conflict (description, unit) do update
       set label = excluded.label, confidence = excluded.confidence,
           reversed_label = excluded.reversed_label,
           reversed_confidence = excluded.reversed_confidence,
           model = excluded.model, at = excluded.at",
      on: conn,
      with: [
        sqlight.text(t.description),
        sqlight.text(t.unit),
        sqlight.text(t.label),
        sqlight.float(t.confidence),
        sqlight.text(t.reversed_label),
        sqlight.float(t.reversed_confidence),
        sqlight.text(t.model),
        sqlight.text(t.at),
      ],
      expecting: decode.success(Nil),
    )
  Nil
}

pub fn timings(conn: Connection) -> List(ItemTiming) {
  sqlight.query(
    "select description, unit, label, confidence, reversed_label,
            reversed_confidence, model, at
     from item_timing order by description, unit",
    on: conn,
    with: [],
    expecting: {
      use description <- decode.field(0, decode.string)
      use unit <- decode.field(1, decode.string)
      use label <- decode.field(2, decode.string)
      use confidence <- decode.field(3, decode.float)
      use reversed_label <- decode.field(4, decode.string)
      use reversed_confidence <- decode.field(5, decode.float)
      use model <- decode.field(6, decode.string)
      use at <- decode.field(7, decode.string)
      decode.success(ItemTiming(
        description:,
        unit:,
        label:,
        confidence:,
        reversed_label:,
        reversed_confidence:,
        model:,
        at:,
      ))
    },
  )
  |> result.unwrap([])
}

/// Save a person's answer about when one item's work is done.
pub fn set_timing_check(
  conn: Connection,
  description: String,
  unit: String,
  answer: String,
  at: String,
) -> Nil {
  let _ =
    sqlight.query(
      "insert into item_timing_check (description, unit, answer, at)
       values (?, ?, ?, ?)
       on conflict (description, unit) do update
       set answer = excluded.answer, at = excluded.at",
      on: conn,
      with: [
        sqlight.text(description),
        sqlight.text(unit),
        sqlight.text(answer),
        sqlight.text(at),
      ],
      expecting: decode.success(Nil),
    )
  Nil
}

/// A person's answers: #(description, unit, answer).
pub fn timing_checks(conn: Connection) -> List(#(String, String, String)) {
  sqlight.query(
    "select description, unit, answer from item_timing_check
     order by description, unit",
    on: conn,
    with: [],
    expecting: {
      use description <- decode.field(0, decode.string)
      use unit <- decode.field(1, decode.string)
      use answer <- decode.field(2, decode.string)
      decode.success(#(description, unit, answer))
    },
  )
  |> result.unwrap([])
}

/// Record what one data pull sent to each host.
pub fn log_pull(
  conn: Connection,
  at: String,
  sent: List(#(String, Int, Int, Int)),
) -> Nil {
  list.each(sent, fn(row) {
    let #(host, requests, refused, seconds) = row
    sqlight.query(
      "insert or replace into pull_log (at, host, requests, refused, seconds)
       values (?, ?, ?, ?, ?)",
      on: conn,
      with: [
        sqlight.text(at),
        sqlight.text(host),
        sqlight.int(requests),
        sqlight.int(refused),
        sqlight.int(seconds),
      ],
      expecting: decode.success(Nil),
    )
  })
}

/// The pulls on record for one host.
pub type Pulls {
  Pulls(
    /// The pull that sent the most requests: when, how many, how many were
    /// refused, and how long it took.
    at: String,
    requests: Int,
    refused: Int,
    seconds: Int,
    /// Over every pull on record.
    pulls: Int,
    refused_ever: Int,
  )
}

pub fn pulls(conn: Connection, host: String) -> Result(Pulls, Nil) {
  sqlight.query(
    "select l.at, l.requests, l.refused, l.seconds, t.pulls, t.refused_ever
     from pull_log l,
          (select count(*) as pulls, sum(refused) as refused_ever
           from pull_log where host = ?1) t
     where l.host = ?1
     order by l.requests desc, l.at desc limit 1",
    on: conn,
    with: [sqlight.text(host)],
    expecting: {
      use at <- decode.field(0, decode.string)
      use requests <- decode.field(1, decode.int)
      use refused <- decode.field(2, decode.int)
      use seconds <- decode.field(3, decode.int)
      use pulls <- decode.field(4, decode.int)
      use refused_ever <- decode.field(5, decode.int)
      decode.success(Pulls(
        at:,
        requests:,
        refused:,
        seconds:,
        pulls:,
        refused_ever:,
      ))
    },
  )
  |> result.replace_error(Nil)
  |> result.try(list.first)
}

/// Insert many rows with few statements. Each row is one value per column.
pub fn insert_many(
  conn: Connection,
  table: String,
  columns: List(String),
  rows: List(List(sqlight.Value)),
) -> Result(Nil, String) {
  let group =
    "(" <> string.join(list.repeat("?", list.length(columns)), ",") <> ")"
  list.sized_chunk(rows, 400)
  |> list.try_each(fn(chunk) {
    sqlight.query(
      "insert into "
        <> table
        <> " ("
        <> string.join(columns, ",")
        <> ") values "
        <> string.join(list.repeat(group, list.length(chunk)), ","),
      on: conn,
      with: list.flatten(chunk),
      expecting: decode.success(Nil),
    )
    |> result.replace(Nil)
    |> result.map_error(fn(e) { "writing " <> table <> ": " <> e.message })
  })
}

// --- review items found in the data --------------------------------------------

pub type Finding {
  Finding(
    id: String,
    problem: String,
    title: String,
    reason: String,
    source: String,
    count: Int,
  )
}

/// Replace every finding from one source with a fresh list.
pub fn replace_findings(
  conn: Connection,
  source: String,
  findings: List(Finding),
) -> Nil {
  let _ =
    sqlight.query(
      "delete from review where source = ?",
      on: conn,
      with: [sqlight.text(source)],
      expecting: decode.success(Nil),
    )
  list.each(findings, fn(f) {
    sqlight.query(
      "insert or replace into review (id, problem, title, reason, source, count)
       values (?, ?, ?, ?, ?, ?)",
      on: conn,
      with: [
        sqlight.text(f.id),
        sqlight.text(f.problem),
        sqlight.text(f.title),
        sqlight.text(f.reason),
        sqlight.text(f.source),
        sqlight.int(f.count),
      ],
      expecting: decode.success(Nil),
    )
  })
}

pub fn findings(conn: Connection) -> List(Finding) {
  sqlight.query(
    "select id, problem, title, reason, source, count from review order by id",
    on: conn,
    with: [],
    expecting: {
      use id <- decode.field(0, decode.string)
      use problem <- decode.field(1, decode.string)
      use title <- decode.field(2, decode.string)
      use reason <- decode.field(3, decode.string)
      use source <- decode.field(4, decode.string)
      use count <- decode.field(5, decode.int)
      decode.success(Finding(id:, problem:, title:, reason:, source:, count:))
    },
  )
  |> result.unwrap([])
}
