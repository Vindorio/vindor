-- The contract graph: who won what, who subbed to whom, who mentors whom.
--
-- scripts/build-graph.py builds this file from USAspending's award and
-- subaward files and SBA's mentor list. The server only reads it
-- (vindor-server/src/vindor/graph.gleam). No column holds a dollar amount.
--
-- Each company's name is stored once (companies), each buying office once
-- (offices), each distinct description once (texts). An empty string means
-- "not given"; indexes skip those.

create table meta (key text primary key, value text not null) without rowid;

create table companies (
  uei text primary key,
  name text not null,
  dba text not null default '',
  parent_uei text not null default '',
  parent_name text not null default '',
  state text not null default '',
  -- 1 a small business on its newest award that says, 0 not, null not said
  small integer,
  -- how many prime awards it won, subawards it gave, subawards it got
  awards integer not null default 0,
  subs_out integer not null default 0,
  subs_in integer not null default 0
) without rowid;

-- A buying office, by its activity address code.
create table offices (
  code text primary key,
  name text not null default '',
  sub_agency text not null default '',
  agency text not null default ''
) without rowid;

-- A description, once. kind: 1 some award's description, 2 some subaward's,
-- 3 both, 0 only a subaward's note of what its prime award buys.
create table texts (
  id integer primary key,
  text text not null,
  kind integer not null default 0
);

-- Searched by word stem, a column per kind, so a search for what primes
-- win never spends its candidates on subaward descriptions.
create view texts_by_kind as
  select id,
         case when kind & 1 then text end as award,
         case when kind & 2 then text end as sub
  from texts;
create virtual table texts_fts using fts5(
  award, sub, content = 'texts_by_kind', content_rowid = 'id',
  tokenize = 'porter unicode61');

-- A prime contract, as of its latest action. `key` is USAspending's own key
-- for the award; the short `id` is what the other tables and the indexes
-- carry, and it changes whenever the file is rebuilt.
create table awards (
  id integer primary key,
  key text not null unique,
  piid text not null,
  parent_piid text not null default '',
  last_action_date text not null,
  start_date text not null default '',
  current_end_date text not null default '',
  potential_end_date text not null default '',
  office_code text not null default '',
  recipient_uei text not null default '',
  -- only when the file gives no UEI
  recipient_name text,
  naics text not null default '',
  psc text not null default '',
  text_id integer,
  solicitation_id text not null default '',
  set_aside text not null default '',
  offers integer,
  extent_competed text not null default '',
  small integer,
  award_type text not null default '',
  idv_type text not null default ''
);

-- A prime award that has subawards, as the subaward files describe it. It
-- is also in `awards` (same key) when the award files hold it.
create table sub_awards (
  id integer primary key,
  key text not null unique,
  prime_uei text not null default '',
  -- only when the file gives no UEI
  prime_name text,
  piid text not null default '',
  parent_piid text not null default '',
  -- the prime award's industry, not the subs'
  naics text not null default '',
  office_code text not null default '',
  -- what the prime award buys
  text_id integer,
  potential_end_date text not null default ''
);

-- One subaward report: under a prime award, the prime paid a sub.
create table sub_edges (
  id integer primary key,
  -- USAspending's own id for the report
  ref text not null,
  award integer not null references sub_awards (id),
  sub_uei text not null default '',
  -- only when the file gives no UEI
  sub_name text,
  action_date text not null default '',
  sub_state text not null default '',
  sub_small integer not null default 0,
  -- what the sub did, in the prime's words
  text_id integer
);

-- SBA's active mentor-protégé agreements, from its newest list. The list's
-- date is in meta ('mentors_snapshot').
create table mentor_agreements (
  id text primary key,
  approved text not null default '',
  naics text not null default '',
  mentor_uei text not null,
  mentor text not null,
  mentor_state text not null default '',
  protege_uei text not null,
  protege text not null,
  protege_state text not null default '',
  certs text not null default ''
) without rowid;

-- The meaning of a description: one signed byte a dimension, unit length
-- times 127. Filled by `make graph-vectors`; meta 'vectors_recipe' says
-- which model made them.
create table vectors (text_id integer primary key, vec blob not null);

-- Each award description's closest others (cosine 0.80 or more, at most
-- 50, one way round), and each description with itself at 1.0 as the mark
-- that it was compared. Filled by `make graph-neighbours`; read by the
-- open candidates' shared-need signal (vindor/candidates.gleam).
create table text_neighbours (
  text_id integer not null,
  neighbour_id integer not null,
  cos real not null,
  primary key (text_id, neighbour_id)
) without rowid;
