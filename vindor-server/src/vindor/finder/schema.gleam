//// The finder's own tables. In a module with no imports so `vindor/db` can
//// create them without a cycle.

pub const sql = "
-- What the finder and the public pages know about a notice beyond the
-- contract row: when it was posted, its solicitation number, where the work
-- is, and the wording found in its full text (`vindor_core/finder/signals`).
create table if not exists notice_facts (
  id text primary key,
  posted text not null default '', solicitation text not null default '',
  city text not null default '', psc text not null default '',
  text_length integer not null, past_performance integer not null,
  simplified integer not null, site_visit integer not null,
  brand_name integer not null, sole_source integer not null) without rowid;
-- Titles of open notices, searched by word stem.
create virtual table if not exists notice_titles
  using fts5(id unindexed, title, tokenize = 'porter unicode61');
-- The Census Bureau's NAICS 2022 index: plain phrases and the industry code
-- each describes, and the official title of each code.
create virtual table if not exists naics_index
  using fts5(code unindexed, phrase, tokenize = 'porter unicode61');
-- Award notices from SAM.gov: who won, when, and under which award number.
-- No amount: Vindor keeps no prices. Rows are added daily and never removed,
-- since SAM.gov's file only lists an award for a while.
create table if not exists award_notices (
  id text primary key, title text not null, solicitation text not null,
  agency text not null, office text not null, naics text not null,
  state text not null, awardee text not null, award_date text not null,
  award_number text not null, link text not null, first_seen text not null
) without rowid;
create index if not exists award_notices_naics
  on award_notices (naics, award_date);
create index if not exists award_notices_solicitation
  on award_notices (solicitation);
create table if not exists naics_titles (
  code text primary key, title text not null) without rowid;
-- Which posts bring members (`vindor/finder/sources`): a count per day and
-- source tag, and the source each member first signed in from. Nothing
-- about a visitor is kept.
create table if not exists landings (
  day text not null, source text not null, hits integer not null,
  primary key (day, source)) without rowid;
create table if not exists signups (
  did text primary key, source text not null, signed_up_at text not null
) without rowid;
"
