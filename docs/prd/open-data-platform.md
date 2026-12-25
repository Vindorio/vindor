# Vindor is an open data platform

Status: draft for the owner's review. First written 2026-12-22, rewritten 2026-12-25 against
the inventory. Epic `T379`. Nothing here is approved; the epics under "Milestones" are created
only when the owner approves them and picks what goes on deck.

Built on, not repeated here:

- **What exists, source by source:** `docs/prd/open-data-platform-inventory.md` (the
  "inventory"). Section numbers below (§2, §4) point into it.
- **The pricing question:** `docs/prd/open-data-pricing-decision.md` (the "pricing brief").
- **Work this reuses:** the open stream and company link (`docs/prd/open-stream-and-company-link.md`,
  `T170`), the published vectors (`docs/vectors.md`), procurement stats (`docs/prd/stats.md`,
  `T319`, `T333`, `T335`).
- **Work that waits on this:** amendment history on a notice (`docs/prd/notice-qa.md`, `T487`)
  and the "notice was amended" email (`T340`) both need the notice history in milestone M3.

## 1. Problem and vision

### The problem

Vindor already reads more public contracting data than it shows, and almost none of it can be
taken away. The inventory's gap table (§4) counts it: the contract graph's seven tables, the
notices' facts and first-timer signals, award notices, open candidates and a person's name
verdicts are all collected and none is downloadable. Only the two vector files are
(`docs/vectors.md`). Worse, one dataset is lost every day: Vindor keeps only the newest version
of each notice, so what a notice said last week is gone.

That leaves three people without what they need:

- a civic coder or reporter who wants the joined graph (who wins, who subs to whom, who mentors
  whom) has to rerun five years of USAspending pulls;
- a company named on a Vindor page cannot download the rows behind the number and check them;
- a second Vindor, or a fork, cannot rebuild the site without the owner's computer.

### The vision

**Anything you see on Vindor, you can download, rebuild and follow.** That is the sentence the
owner could tell a friend.

Vindor's worth is the network and the judgement on it, not the rows it holds. So the rows are
given away in the plainest form that works: lines of JSON over HTTP, a recipe on the first line,
no key, no sign-in. One page, `/data`, lists every dataset and says for each what it is, where it
came from, when it was built, how fresh it should be, how to download it, how to rebuild it, and
what you may do with it.

### Who uses it

| Who | What they take | What they need from us |
|---|---|---|
| Civic coders, We Could've Built That, researchers, reporters | Whole tables: the graph, notice history, open candidates | Stable keys, a recipe, a rebuild check, a licence that lets them publish |
| Companies on Vindor's pages, and members | The rows behind one company's page | A download that matches the page, and a way to report an error |
| Agents and tools (later, M4) | Small reads, not whole files | An MCP server over the same rows, with higher limits for a key |
| Vindor itself | Every table the site reads | The public copy and every `make` on a laptop read the same files |

## 2. Data in scope, ranked by interest

Ranked by what no one else publishes. **SAM.gov is last**: anyone can download SAM.gov's notices,
because SAM.gov publishes the file. The interesting part is what Vindor makes from the rest.
Each row cites the inventory section that describes the source.

| Rank | Data | Why it is interesting | Source (inventory) | State |
|---|---|---|---|---|
| 1 | **The contract graph**: companies, offices, awards, subawards, sub edges, mentor agreements, description texts, keyed by UEI, no money | Joins USAspending awards (858,609) and subawards (998,193) with SBA's mentor list. Nobody publishes the join | §2 USAspending prime awards, subawards, SBA mentor-protégé | In `graph.db`; only the vectors are downloadable |
| 2 | **Notice history**: every version of a notice as observed, and what changed between them | SAM.gov shows the newest version only. Cannot be rebuilt later: lost every day until it is kept | §4 "Every version of a notice" | Not kept anywhere |
| 3 | **Judgements by a person**: which UEIs are one company, with the evidence and when; later, which members are their company | No public source states either. Each answer is a person's, kept with its reasons | §2 "Vindor's own derived data" (`name_verdicts`); company link in `T170` part 2 | In `stats.db`; not exported |
| 4 | **Derived readings**: first-timer signals per notice, recompetes, how open an office is, contracts the public could build in the open | Rules in code over public data, reasons printed, never a bare score | §2 "Vindor's own derived data" (`notice_facts`, `open_candidates`) | In `vindor.db`; `open_candidates` is a live API only |
| 5 | **Open alternatives**: vendors with a cited record of failure, with follow and team-up counts | Cited, edited in public, joined to live contracts from the graph | §2 "Open-alternatives feed" | Live at `/api/alternatives`; the feed's licence is not recorded |
| 6 | **The search vectors** for notices and descriptions | Lets anyone rebuild "find by meaning" without running the model | §1 `docs/vectors.md` | **Shipped** |
| 7 | **Bid tabulations behind the Stats pages**: TxDOT lettings and items, the USAspending cohort | Checked, every value with its source. Holds prices, so its fate is the pricing question (§9) | §2 TxDOT, §3 pricing data | Pages only; no export |
| 8 | **What members publish**: profiles, "going for this", teams, follows | Already open on the network, in each member's own repository | §2 AT Protocol member records | Public; Vindor does not re-serve it |
| 9 | **Reference data**: the Census NAICS index, the `blink-8M` model | Public already; listed so a rebuild knows the exact copy | §2 NAICS index, Model2Vec | Source cards only |
| 10 | **SAM.gov notices and award notices** | Everyone has them. Published here only as the base the facts and history hang on | §2 SAM.gov | Pages and notice vectors |

**Out of scope as datasets**: referral-source tags and sign-in sessions (§2, "not rebuildable by
design"), NYC bid tabulations (§2, not pulled, nothing shown from them), and anything private.

## 3. How the existing work fits

| Existing work | Reused as it is | New in this work |
|---|---|---|
| **Published vectors** (`docs/vectors.md`) | The whole download pattern: paged JSON lines, recipe on line one, `Link: rel="next"`, the `curl` loop, "start again if the build changed". `make graph-check` as the model for every rebuild check | One publisher module serves every dataset this way; `/vectors/` moves onto it without changing an address or a byte. `docs/vectors.md` becomes the first dataset page |
| **Procurement stats** (`docs/prd/stats.md`) | The rule that a value is `Verified(value, source_url)` or `Deferred(reason)`, applied site-wide as rule 1. The review page's "Left out" items become each dataset's "known problems". `pull_log` as the model for download counters. The model-reading labels | The name verdicts and suggestions become datasets. The Stats sources get catalog entries; whether their rows are downloads waits on the pricing decision (§9) |
| **Open stream and company link** (`T170`) | The event envelope (`kind`, `source`, `id`, `observed_at`, `time_us`, `payload`) becomes the row shape of `gov_events`. The stream itself, its cursor, filters and limits stay as `T170` specifies. The company link stays in `T170` part 2 | The stream PRD assumes "Vindor already keeps every government record it fetches as an event in a log". **This repo does not**: it was written for the old Kafka log. M3 builds that log here, as a SQLite table, so `T170` has something to stream |
| **Open candidates, alternatives** (`T472`–`T476`, `T464`–`T470`) | Their JSON shapes in `vindor_core/api/` and their `api_test` cases | Paged downloads of the same rows; a catalog entry each |
| **The daily refresh** (`vindor/ops/refresh.gleam`) | Its steps and schedule (06:15 New York) | Each step records when its dataset was built, which the catalog and the `refresh` health check read for freshness |

## 4. The rules

1. **If a page shows it, `/data` serves it** (or names its source card). A table on a page with no
   catalog entry is not done. A core test checks every download route has a catalog entry and
   every catalog entry a route.
2. **Every download carries its recipe**: what it is, sources and their dates, rule version, row
   count, build id, built when, licence, and where the how-to is. The `/vectors/` pattern.
3. **Rebuildable, and checked.** For each dataset the repo has the script that makes it from
   public sources, and a check that a rebuild agrees with the published copy on the keys they
   share.
4. **Nothing fetched is thrown away.** Every government record is kept as fetched, append-only,
   before any view is built from it. Views can be dropped and rebuilt.
5. **IDs, not names.** Keys are UEI, PIID, award key, notice id, md5 of a text. Names are columns.
6. **Public data only, nothing private.** The phone and street-address columns dropped at ingest
   stay dropped. Member records are published by the members; the catalog points at the lexicons
   and the relay and does not re-serve a copy.
7. **No money.** No price, rate, amount or dollar-total column in any published dataset
   (`CLAUDE.md`; roadmap, "No pricing"). This holds unless the owner decides otherwise (§9).
8. **A model's answer is labelled** as a suggestion or a model reading, in the data as on the
   page. A person's verdict is labelled as a person's, with its evidence.
9. **Little infrastructure.** Paged JSON from the one server. Nothing new is paid for unless its
   monthly price is written in this document first.

## 5. Publishing surfaces

### Docs: the catalog at `/data`

- **`/data`**: every dataset, grouped by the ranking in §2, one line each: name, rows, built
  when, freshness (on time or late), licence, Download, Rebuild. Drawn by the server so search
  engines read it.
- **`/data/<dataset>`**: what it is in plain words; columns with meaning and type; key; sources
  with links and fetch dates; rule version; how to download (the `curl` loop); how to rebuild
  (the `make` targets); what is not in it (money, addresses); known problems; how to report an
  error.
- **`/data/catalog.json`**: the same, machine-readable, as schema.org `Dataset` JSON-LD (read by
  Google Dataset Search) and DCAT-US `data.json` (read by data.gov and civic portals). The build
  step reads both specs as they stand first and writes the fields used here.
- **Defined once** in `vindor_core/api/catalog.gleam` with its decoder; `api_test` fetches
  `/data/catalog.json` through the router and decodes it.
- `/data` and each dataset page go in `robots.txt` and `sitemap.xml`.

### Bulk downloads

- `/data/<dataset>.jsonl`: paged JSON lines exactly as `/vectors/` works, GET only,
  `access-control-allow-origin: *`.
- `scripts/fetch-dataset.sh <dataset>` walks the pages into one file; `make data-check
  DATASET=…` rebuilds locally and reports how many keys agree.
- **Whole-file snapshots** (`make data-pack`: `.jsonl.gz` and a sha256 per dataset, like
  `make graph-pack`) are built on the owner's computer. **Where they are served is open** (§9):
  egress has a price per GB that is not written down, and the repo is private, so GitHub
  Releases do not reach a stranger. Until then the paged downloads are the way, and the catalog
  says so.

### API

- No new query API. The JSON endpoints the page already reads (`/api/open-candidates`,
  `/api/alternatives`, the six `io.vindor.gov.*` queries) are listed in the catalog with their
  shapes from `vindor_core/api/`.
- **Later (M4):** an MCP server at `/mcp` whose tools are those same reads, read-only, same JSON
  shapes; and API keys that raise limits. **A key never unlocks data**: every download stays open
  without one.

### Stream

- The live stream is `T170` part 1 (`io.vindor.gov.subscribeEvents`), unchanged in design. It
  reads `gov_events` from M3 instead of the Kafka log it was written for. Its 30-day replay
  window is a query on `time_us`.
- The catalog lists the stream as a surface once `T170` ships. Full history stays a download,
  not a replay.

### Limits and counters

Requests per address and pages per minute, as the stream specifies. Pages served and bytes sent
per dataset are counters on `/status`. The recipe's build id lets a downloader see that the data
was rebuilt mid-walk and start again.

## 6. Licensing and terms

- **Government source data** (USAspending, SBA, SAM.gov, Census, TxDOT) is public domain in the
  United States. Each dataset page says so and links the source.
- **What Vindor makes** (the graph's joins, the verdicts, the signals, the vectors, the notice
  history): proposal **CC0 1.0**, attribution asked for, not required, so a rebuild or a fork owes
  nothing. ODC-BY if the owner wants attribution required. The owner decides (§9); the catalog
  prints the choice on every dataset.
- **Code** stays Apache-2.0.
- **Not relicensed by Vindor:** member records (each member's own repository), the `blink-8M`
  model (MIT, not re-hosted), and the open-alternatives feed, whose licence is **not recorded in
  the repo** (inventory §4). That feed gets no download until its licence is named.
- **Terms on `/data`**, one short page: data is as read from the source, no warranty; model
  readings are labelled and are not facts; obligations are not prices; the limits above; how to
  report an error or ask for a correction, and how fast a correction appears (the next build).

## 7. Freshness targets

Each dataset has a target, printed on its page. The catalog marks a dataset **late** when its
build is older than twice the target, and the `refresh` health check fails on a late daily
dataset.

| Dataset | Built by | Target |
|---|---|---|
| Notices with facts and signals, award notices, notice vectors | Daily refresh, steps 1 and 2 | Within 24 hours of SAM.gov's file |
| Notice history (`notice_versions`, `notice_changes`) | Daily refresh, written before the fold | Within 24 hours; never rewritten |
| Open candidates | Daily refresh, step 6 | Within 24 hours of the graph it reads |
| Name verdicts and suggestions | A person's answer | Live: a new verdict is in the next page served |
| Contract graph tables, evidence vectors | `make graph` on the owner's computer, by hand | Proposal: monthly. Today it is rebuilt when the owner runs it; the recipe states the newest month read |
| Source cards (Stats sources, NAICS, model) | n/a | Checked when a source changes; each card shows the date it was last read |

## 8. Non-goals

- **Prices**, in any form, unless the owner approves (§9). Nothing under the pricing brief's
  option C is built without the rule rewritten first.
- **The stream itself** and the company link (`T170`); the change feed, watches and trends
  (roadmap, "Later"). They sit on M3.
- **A query endpoint** (SQL, SPARQL, Datasette). The tables are the product; queries are the
  reader's.
- **Re-serving member records.** They are already public on the network.
- **A mirror, CDN or paid bucket**, until its monthly price is written here.
- **Billing for keys or tiers.** A key that costs money is a pricing decision.
- **Training a model.** The "model that fills out bids" from the owner's data-hub note is an open
  question (§9), not a milestone.
- **New sources.** State and local bids (`T342`) were dropped 2026-12-22; NYC bid tabs stay
  unpulled. The catalog takes new sources when other epics add them.

## 9. Open questions for the owner

1. **Pricing.** The owner mentioned price comparison on 2026-12-12; the standing rule is no
   prices. The options (A keep the rule, B publish public amounts as read, C price comparison,
   D defer), their risks, effort and six questions are in
   **`docs/prd/open-data-pricing-decision.md`**. **No pricing feature, and no dollar column in
   any dataset, is in scope unless the owner approves it.** The milestones below assume option A:
   the Stats tables get source cards, not downloads. One answer changes M3 directly: the brief's
   question 6, whether the unpublished `gov_events` log keeps the amount fields. Until the owner
   says yes, ingest keeps dropping them, as it does now.
2. **Licence** for what Vindor makes: CC0 (proposed) or ODC-BY.
3. **The private repo.** Rule 3 says "rebuild with the scripts in this repo", but the repo is
   private (`T370`, going public on hold since 2026-12-11). Until it is public, a stranger can
   download but not rebuild. Options: wait for `T370`; publish the fetch and build scripts on
   their own; or ship M1 and M2 saying plainly that the rebuild is for the owner only for now.
4. **Where snapshots live**, and the egress price per GB on Railway, written before any is served.
5. **Graph freshness**: is a monthly rebuild by hand the target, or should the graph move into the
   daily refresh (a bigger job: the USAspending pulls are about 1.8 GB a month unzipped)?
6. **The open-alternatives feed's licence**, before it is listed as a download.
7. **Should `/company/<uei>` stop being `noindex`** once its rows are a public dataset? The
   stream PRD asks the same; one answer for both.
8. **"Our own model that fills out bids"** (owner's note, Hermes card `t_356155a8`). Which parts
   of a bid (never the price volume), whose data (public data, Vindor's verdicts, or members'
   records with each member's yes), and trained here or Jev plus a hosted model. If the data is
   CC0, anyone can train the same model: the model is not a moat. Not planned until answered.

## 10. Milestones

Five milestones, each one tsk epic of a few days to two weeks, each step one agent sitting and one
commit. Ids are assigned when the owner approves. Order:

```
M1 ──► M2 ──► M4 ──► M5
  └──► M3 ──► (T170 stream, T487 history view, T340 amendment email)
```

M3 can start any time; it does not need M1. It is the most urgent, because every day without it
loses notice versions. M4 and M5 come from the owner's data-hub note and can be held without
hurting M1 to M3.

**Ids in the earlier draft**, still used by the inventory and the pricing brief: D1 is M1 steps 1
and 3 to 5; D2 is M1 step 2 and all of M2 (the brief's "D2c" is M2 step 3, where option B's
`stats.db` downloads would go); D3 is M3; D4 and D5 are M4; D6 is M5.

### M1. The catalog at `/data` (about 1 week)

Done when `/data` lists every dataset in §2 with its source, freshness and licence, and the
vectors are served by the shared publisher.

1. `vindor_core/api/catalog.gleam`: datasets, columns, sources, licence, freshness target,
   decoder; the rule-1 test; an `api_test` case for `/data/catalog.json`.
2. One publisher module (`vindor/data/published.gleam`): recipe line, paging, CORS, limits,
   counters on `/status`. `/vectors/` moves onto it with no change of address or bytes.
3. `/data` and `/data/<dataset>` pages, in the sidebar, robots and sitemap; source cards for the
   Stats sources, NAICS and the model; a browser-check step at both widths.
4. `catalog.json` as schema.org JSON-LD and DCAT-US, each checked once by hand against its
   validator; the fields used written into this document.
5. The terms page; README "Data" points at `/data`; `docs/vectors.md` becomes the first dataset
   page's how-to.

### M2. Every table downloadable (about 1 to 2 weeks; after M1)

Done when a stranger with `curl` can download every dataset the site reads, and `make data-check`
reports key agreement for each.

1. The graph datasets: `companies`, `offices`, `awards`, `subawards`, `sub_edges`,
   `mentor_agreements`, `texts`. Measure the server's memory for a day after (roadmap rule).
2. The daily datasets: `notices` (with facts and first-timer signals), `award_notices`,
   `open_candidates`.
3. The judgement datasets: `name_verdicts` (the person's answer, the evidence, when) and
   `name_suggestions` (rule or model reading, labelled).
4. `scripts/fetch-dataset.sh` and `make data-check DATASET=…`; a test that a dataset fetched
   through the router round-trips through its decoder.
5. Freshness: each refresh step records its build time; the catalog shows late datasets; the
   `refresh` health check fails on a late daily one.
6. `make data-pack`; the egress price per GB written here before any snapshot is served.

### M3. Nothing is thrown away: the government event log (about 1 week; any time)

Done when a notice that moved its deadline last week shows the change on its page, and the row it
came from is in `notice_changes`.

1. `gov_events` in `vindor.db`: one row per record as fetched, append-only, the `T170` envelope as
   columns. The pull and ingest write to it before any fold.
2. `contracts`, `notice_facts` and `award_notices` become folds from it; `make replay` rebuilds
   them; a test that replay gives the same tables.
3. A week's measurement of rows and bytes a day, written here, against the 2 GB volume; if a year
   does not fit, payloads are stored as a diff against the previous version.
4. `notice_versions` and `notice_changes` datasets; "What changed" on a notice's page (the view
   `T487` asks for).
5. Re-read `docs/prd/open-stream-and-company-link.md` against the table and its `time_us` cursor;
   update that PRD so `T170` builds on `gov_events`, not Kafka.

### M4. Keys and an MCP server (about 1 to 2 weeks; after M2)

Done when an agent can read notices, the graph and open candidates through `/mcp` without a key,
and a member's key raises its limits.

1. API keys on the account page: make, list, revoke; a random token, stored hashed, shown once;
   per-key limits and counts on `/status`. Anonymous use keeps working at the lower limits.
2. Read the MCP spec and the Gleam options as they stand; write the protocol version and the
   choice here. No library is assumed.
3. `/mcp` (streamable HTTP) with read tools: search notices, read a notice with its facts, the six
   `io.vindor.gov.*` queries, open candidates, the catalog, "who does this kind of work". Each
   tool's answer is its endpoint's shape from `vindor_core/api/`; an `api_test` case per tool.
4. A how-to on `/data` with one client configured by hand and checked.

### M5. The knowledge base (a few days; after M1, and M4 for step 3)

Done when every term the site uses links to a page that explains it, and an agent can search
those pages through `/mcp`.

1. The glossary (set-aside, NAICS, PSC, IDV, sources sought, recompete) as pages under `/data`,
   linked from where the site uses each term.
2. The signal rules as pages: why a notice is a fit, what a recompete is, how open an office is,
   how a name verdict is made.
3. `search_docs` on the MCP server over those pages, with the vectors the site already uses.

## 11. Risks

| Risk | What could happen | How this plan handles it |
|---|---|---|
| **Disk** | `gov_events` grows past the 2 GB volume | M3 step 3 measures a week before anything ships and switches to diffs if a year does not fit |
| **Memory and egress cost** | Serving the graph tables raises the server's memory or bandwidth bill | Measure memory a day after M2 step 1 (roadmap rule); counters on `/status`; no snapshot served until its price is written here |
| **A wrong judgement, published** | A name verdict says two companies are one when they are not, and a download spreads it | Every verdict carries the person, the evidence and the date, can be undone with one click, and the next build drops it; the terms page says how to report it |
| **Misreading** | Someone treats a model reading as fact, or an obligation as a price | Rule 8 labels in the data; each dataset page lists what it cannot say; no amounts under option A |
| **Rebuild not possible for strangers** | The repo is private, so rule 3 is a promise only the owner can keep | Open question 3; the catalog says plainly who can rebuild until it is answered |
| **Breaking downstream users** | A column is renamed and someone's script breaks | The rule version in the recipe changes with any column change; the dataset page keeps a short change list |
| **Licence of external feeds** | The open-alternatives feed is republished under terms we do not know | No download until its licence is named (open question 6) |
| **Scope** | Five epics compete with members and the finder for one owner's attention | M1 to M3 stand alone; M4 and M5 can wait without loss. Only M3 loses data by waiting |

## 12. Success metrics

Checked by hand or by a test, each with where to read it.

- **Coverage:** the rule-1 test passes, so every table a public page reads has a catalog entry
  (core test). Target: 100% at the end of M2.
- **Rebuildable:** `make data-check` reports key agreement for every dataset. Target: 100% of keys
  for the rule-built tables; for the vectors, the 97% top-10 agreement `make graph-check` measured
  on 2026-12-11, or better.
- **Fresh:** no daily dataset late on more than one day in a month (`refresh` health check).
- **Kept:** from M3 on, zero days on which a notice version was fetched and not written to
  `gov_events` (a test, and a daily count on `/status`).
- **Found and used:** at least one Vindor dataset listed in Google Dataset Search (checked by hand
  after the pages are crawled); pages served and bytes sent per dataset each month on `/status`;
  within three months of M2, at least one outside use the owner can point to (a We Could've Built
  That page, a story, a fork).
- **Cheap:** no new monthly charge, and the server's memory a day after each release within the
  roadmap's cost table.
