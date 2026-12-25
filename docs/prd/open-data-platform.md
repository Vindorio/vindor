# Vindor is an open data platform

Status: draft 2026-12-22, for the owner's review; "Later: the data hub" (D4 to D6) added the
same day. Epic `T379`; the epics under "Work" and "Later" are created when the owner approves. Related: the open stream (`docs/prd/open-stream-and-company-link.md`,
`T170`), the published vectors (`docs/vectors.md`), procurement stats (`docs/prd/stats.md`),
open alternatives (`docs/prd/open-alternatives.md`), contracts the public could build in the
open (`docs/prd/open-candidates.md`), entities (`docs/prd/entities.md`).

## What it is

Every table Vindor shows a number from can be downloaded whole, rebuilt from public sources with
the scripts in this repo, and followed as it changes. One page, `/data`, lists them all and says
for each: what it is, where it came from, when it was built, how it is keyed, how to download
it, how to make the same one yourself, and what you may do with it.

Vindor's worth is the network and the judgement on it, not the data it holds. So the data is
given away, all of it, in the plainest form that works: lines of JSON over HTTP, a recipe on
the first line, no key, no sign-in.

**SAM.gov is the least of it.** Anyone can download SAM.gov's notices; SAM.gov publishes the
file. What no one else publishes is what Vindor makes from the rest:

| Data | Why it is worth publishing | Where it is today |
|---|---|---|
| The contract graph: who wins what, who subs to whom, who mentors whom, keyed by UEI, no money | Joins USAspending awards and subawards with SBA's mentor list; 858,609 awards, 998,193 subawards, 112,355 companies | `graph.db`, read by the six `io.vindor.gov.*` queries and `/company/<uei>`; the vectors at `/vectors/` |
| Judgements by a person: which UEIs are one company, with the evidence; which members are their company, verified | No public source states either. Vindor's answers are checked by a person and kept with their reasons | `verdict` in `stats.db` (Stats, supply chain); the company link is `T170` part 2 |
| Derived readings: first-timer signals on each notice, recompetes, how open each office is, contracts the public could build in the open | Rules in code over public data; the reasons are printed, never a bare score | `notice_facts`, `award_notices`, `open_candidates` in `vindor.db`; `GET /api/open-candidates` |
| Bid tabulations, read and checked: TxDOT lettings, bids, items; USAspending actions on one cohort, with every fact's provenance | The Stats pages' rule: a value is `Verified(value, source_url)` or `Deferred(reason)`. See "Decision needed" below for the prices in it | `stats.db` |
| History: every version of a notice as it was observed, and the award notice that followed it | SAM.gov shows the newest version only. Today Vindor keeps the newest too (`contracts`, "newest version of each"), so this is **lost every day until the platform keeps it** | nowhere yet |
| What members publish: profiles, "going for this", teams, follows | Already open: each is a record in the member's own AT Protocol repository, described by `lexicons/io/vindor/` | rookery and the relays; `records` and `net_*` are Vindor's fold of them |

State and local bids (`T342`) join this table when they arrive.

## Who it is for

- **People who build on it:** civic coders, We Could've Built That, researchers, reporters,
  and anyone writing their own tool over government contracting. They get the tables, not a
  query form.
- **Members and the companies on Vindor's pages:** anyone named on a page can download the
  rows behind the number and check it.
- **Vindor itself.** The public copy and every `make` on a laptop read the same files. A
  second Vindor, or a fork, rebuilds the whole site from `/data` and the scripts.

The outcome the owner could tell a friend: "anything you see on Vindor, you can download,
rebuild and follow."

## The rules

1. **If a page shows it, `/data` serves it.** Every number, list and reason on a public page
   comes from a dataset listed on `/data`. A new table on a page without a catalog entry is
   not done. (This is the Stats pages' rule, applied to the whole site.)
2. **Every dataset carries its recipe.** The first line of every download says what it is, the
   sources and their dates, the rule version that built it, the row count, when it was built,
   and where the how-to is: the pattern `/vectors/` already uses (`docs/vectors.md`).
3. **Rebuildable, and checked.** For each dataset the repo has the script that makes it from
   the public sources, and a check that a rebuilt dataset agrees with the published one on the
   keys it shares (`make graph-check` is the model).
4. **Nothing is thrown away.** Every record fetched from a government source is kept as it was
   fetched, append-only, before any view is built from it. Views can be dropped and rebuilt.
5. **IDs, not names.** Keys are UEI, PIID, award key, notice id, md5 of a text, exactly as the
   site joins on them. Names are columns, never keys.
6. **Public data only, and nothing private.** The phone and street-address columns dropped at
   ingest stay dropped. Member data is published by the members, on the network; Vindor's
   catalog points at the lexicons and the relay, and does not re-serve a copy.
7. **No money.** No price, rate, amount or dollar-total column in any dataset the platform
   publishes (`CLAUDE.md`, `docs/roadmap.md` "No pricing"). The one place prices exist today is
   `stats.db`; what happens to it is the decision below.
8. **A model's answer is labelled** as a suggestion or a model reading, in the data as on the
   page (`docs/prd/stats.md`). A person's verdict is labelled as a person's, with its evidence.
9. **Little infrastructure.** Paged JSON from the one server, as `/vectors/` does today. A
   whole-file snapshot or a mirror is offered only once its bandwidth has a price written in
   this document.

## The catalog: `/data`

A page, drawn by the server so a search engine can read it, and the same thing as JSON.

- **`/data`**: every dataset, grouped as in the table above, one line each: name, what it is,
  rows, built when, licence, a Download link and a Rebuild link.
- **`/data/<dataset>`**: one dataset. What it is, in plain words. Columns, each with its
  meaning and type. Key. Sources, each with its link and the date the data was fetched. The
  rule version. How to download (the `curl` loop from `docs/vectors.md`). How to rebuild
  (the `make` targets and scripts). What is not in it (money, addresses). Known problems
  (the Stats review page's "Left out" items that touch it). How to report an error.
- **`/data/catalog.json`**: the same, machine-readable, in two shapes served from one
  definition: schema.org `Dataset` as JSON-LD (what Google Dataset Search reads), and a
  DCAT-US `data.json` (what data.gov and the civic open-data portals expect). The build step
  starts by reading both specs as they stand and writing the fields used into this document.
- The catalog is **defined once in `vindor_core`** (`vindor_core/api/catalog.gleam`): the
  list of datasets, their columns, sources and licences, with its decoder. The server reads it
  to draw the pages; `api_test` fetches `/data/catalog.json` through the router and decodes it;
  a core test checks that every dataset named in the catalog has a download route and every
  download route a catalog entry (rule 1, as a test).
- `/data` goes in `robots.txt` and `sitemap.xml`; the dataset pages too.
- **Licence.** Government source data is public domain in the United States. For what Vindor
  makes (the graph's joins, the verdicts, the signals, the vectors), proposal: **CC0 1.0**,
  with attribution asked for, not required, so a rebuild or a fork owes nothing. The code stays
  Apache-2.0. The owner decides; the catalog prints whatever is chosen on every dataset.

## Downloads

Every dataset is paged JSON lines at `/data/<dataset>.jsonl`, the way `/vectors/<kind>.jsonl`
works today: a recipe line first, one row a line, a `Link: <…>; rel="next"` header until the
last page, `access-control-allow-origin: *`, GET only.

- **One publisher, not one per table.** The paging, the recipe line and the headers move into
  one module (`vindor/data/published.gleam`); `/vectors/` becomes two datasets served by it
  and keeps its addresses.
- **The datasets at launch**, from tables that exist today and hold no money:
  - graph: `companies`, `offices`, `awards`, `subawards`, `sub_edges`, `mentor_agreements`,
    `texts` (the descriptions, keyed by md5), and the two vector sets;
  - finder: `notices` (open notices with their facts and first-timer signals),
    `award_notices` (who won, no amounts);
  - open candidates: `open_candidates`, the same rows `GET /api/open-candidates` serves;
  - judgements: `name_verdicts` (the groups of matching names, a person's answer, the evidence
    the card showed, when), `name_suggestions` (the rule or the model reading that suggested it,
    labelled).
- **`scripts/fetch-dataset.sh <dataset>`** walks the pages into one file, and
  **`make data-check DATASET=…`** rebuilds the dataset locally and reports how many keys agree
  (rule 3). The vectors' check is already `make graph-check`.
- **Limits**, as on the stream: requests per address, pages per minute, and a count of pages
  served and bytes sent on `/api/status`. The recipe line carries a build id; a page fetched
  from a newer build than the first tells the downloader to start again, as `docs/vectors.md`
  says today.
- **Whole-file snapshots** (`make data-pack`, a `.jsonl.gz` and sha256 per dataset, like
  `make graph-pack`) are built on the owner's computer. Where they are served is open: the
  server's bandwidth has a price per GB that is not written down yet, and the repo is not
  public (`T370` on hold), so GitHub Releases do not help a stranger. Until a place is chosen,
  the paged downloads are the way, and the catalog says so.

## History: the government event log

The one dataset that cannot be rebuilt later is the one Vindor does not keep: what a notice
said on each day it was seen. This part stops the loss and is the base the open stream
(`T170`) was written to sit on, which this repo does not have yet.

- A table `gov_events` in `vindor.db`: one row per record as fetched, append-only, never
  trimmed. `kind` (`notice`, `award_notice`, later `subaward`, `award`, `mentor`), `source`,
  `id`, `observed_at`, `time_us`, `payload` (the source record as the ingest read it, with the
  dropped columns dropped). The envelope in `docs/prd/open-stream-and-company-link.md`, as a
  row.
- The daily pull and ingest write to it first; `contracts`, `notice_facts` and
  `award_notices` are folds from it, as `records` is a fold from `atproto_events`
  (`docs/prd/atproto.md`), and `make replay` rebuilds them.
- Datasets: `notice_versions` (every version of every notice seen, in order) and
  `notice_changes` (field by field: deadline moved, set-aside changed, description edited,
  closed, awarded to). A notice's page gains "What changed" from the same rows.
- Measured before it ships: rows and bytes a day from one week of pulls, against the 2 GB
  volume (`docs/roadmap.md`, "What it costs to run"). If the whole file does not fit for a
  year, the payload is stored as a diff against the previous version and the measurement is
  written here.

## Decision needed from the owner: prices

The owner mentioned price comparison when this epic was added (2026-12-12). The standing rule
says no price, rate or subcontracting-limit features, public or private, and no dollar column
in any table (`CLAUDE.md`; `docs/roadmap.md`, "Decisions that hold"; the finder, graph,
entities, alternatives and candidates PRDs each restate it). `stats.db` is the one exception
that already exists: the TxDOT pages read unit prices and bid totals from the Texas Open Data
Portal and the USAspending pages read obligations, because those pages are statistics about
public bid data and print the source beside every number.

Nothing priced is built until the owner picks one of these. The fuller brief, with a fourth option (defer), the risks and effort of each, and the questions to answer, is `docs/prd/open-data-pricing-decision.md`.

| | What it means | What it changes |
|---|---|---|
| **A. Hold the rule (proposed)** | No dataset on `/data` has a price column. The Stats pages keep working as they do; their tables are listed on `/data` as **source cards only** (what they are, where TxDOT and USAspending publish them, how `make stats-data` reads them), not as downloads. No comparison feature of any kind | Nothing. The rule stands as written |
| **B. Publish the bid tabs as read** | The TxDOT and USAspending tables in `stats.db` become downloads too, with their prices, as the Stats pages already show them. Still no feature that compares prices or puts one beside another | The rule gains one sentence: public bid tabulations republished as read, with the source on every row, are not a pricing feature |
| **C. Price comparison** | A dataset or page that sets prices for like items or like work beside each other | The rule is rewritten in `CLAUDE.md`, the roadmap, five PRDs and the `vindor-no-pricing` note, and this document gets a new section. Not proposed |

The proposal is A. It is the only option that leaves every rule in the repo true as written,
and nothing in "Who it is for" needs a price.

## Work

Each epic is a few days; each step is one agent sitting and one commit. Ids are assigned when
the owner approves. Order: D1, then D2 and D3 in either order. `T170` (the stream) follows D3.

| Id | Epic | Steps |
|---|---|---|
| D1 | `/data`: the catalog | a. The catalog in `vindor_core/api/catalog.gleam`: datasets, columns, sources, licence, decoder; the rule-1 test; `api_test` case for `/data/catalog.json`. b. `/data` and `/data/<dataset>` pages, in the sidebar, in robots and the sitemap, browser-check step at both widths. c. `catalog.json` as schema.org JSON-LD and DCAT-US, each checked once by hand against its validator; the fields used written into this document. d. README "Data" and "The contract graph" point at `/data`; `docs/vectors.md` becomes the first dataset page's how-to |
| D2 | Every table downloadable | a. One publisher module with the recipe line, paging, CORS and limits; `/vectors/` moves onto it with no change of address or bytes. b. The graph datasets. c. The finder, candidates and judgement datasets. d. `scripts/fetch-dataset.sh` and `make data-check`; a test that a dataset fetched through the router round-trips. e. Counters on `/api/status`; `make data-pack`; the bandwidth price written here before any snapshot is served |
| D3 | Nothing is thrown away | a. `gov_events`, written by the pull and ingest before any fold; `make replay` rebuilds `contracts`, `notice_facts` and `award_notices` from it. b. A week's measurement of rows and bytes a day, written here, and the retention decision. c. `notice_versions` and `notice_changes` datasets; "What changed" on a notice's page. d. The stream PRD (`T170`) re-read against the table and its cursor |

## Later: the data hub (D4 to D6)

Added 2026-12-22 from the owner's note on the Hermes board (card `t_356155a8`): "Vindor becomes
a data hub where people can set up API keys, interact with an MCP and is a knowledge base. The
data we generate and collect all goes towards improving our own model that actually completes
filling out bids for you and helping your team."

D1 to D3 make the data downloadable. D4 to D6 make it usable by people and agents who do not
want the whole file. They come after D2, and none of them changes rule 2: **the downloads stay
open, with no key and no sign-in.** A key buys a higher limit and a name on the requests, never
access to data that is otherwise closed.

- **D4. API keys.** A signed-in member (the AT Protocol account they already have) makes and
  revokes keys on their account page. A key is a random token, stored hashed, shown once. It
  raises the per-address limits of "Downloads" to per-key limits, and `/api/status` counts
  requests per key. Anonymous use keeps working at the lower limits. No billing, no tiers: a
  key that costs money is a pricing decision and waits for one written here.
- **D5. An MCP server over the same data.** One endpoint (`/mcp`, streamable HTTP) whose tools
  are the reads the site already has: search notices, read a notice with its facts and
  first-timer signals, the six `io.vindor.gov.*` graph queries, open candidates, the catalog,
  and "who does this kind of work" from the vectors. Read only. Each tool's answer is the
  same JSON shape as its endpoint, defined once in `vindor_core/api/` with its decoder, and
  `api_test` calls each tool through the router. Works without a key at the anonymous limits;
  a key from D4 raises them. Member actions (going for this, teams) stay on the member's own
  AT Protocol repository and are not MCP tools in this work.
- **D6. A knowledge base.** What a reader or an agent needs to use the data well, in one place:
  the dataset pages from D1, the rules each signal follows (why a notice is a fit, what a
  recompete is, how open an office is), the glossary (set-aside, NAICS, PSC, IDV, sources
  sought), and the how-tos. Written as pages under `/data` and served to D5 as a `search_docs`
  tool over the same vectors the site uses. No chat box on the site in this work.

| Id | Epic | Steps |
|---|---|---|
| D4 | API keys | a. Keys on the account page: make, list, revoke; hashed in `vindor.db`; per-key limits and counts on `/api/status`. b. The catalog and dataset pages say what a key changes and what it does not |
| D5 | MCP | a. The MCP protocol version and the Gleam options read and written here first (spec as it stands; no library is assumed). b. `/mcp` with the read tools above, an `api_test` case per tool. c. A how-to on `/data` with one client configured by hand and checked |
| D6 | Knowledge base | a. The glossary and the signal rules as pages under `/data`, each linked from where the site uses the term. b. `search_docs` on the MCP server over those pages |

Open questions for D4 to D6, and the model the owner named:

- **"Our own model that fills out bids."** Not a milestone yet; the owner decides what it is
  before anything is planned. To answer first: which parts of a bid (capability statement,
  past performance, representations and certifications, the technical volume; **never the price
  volume**, which is the no-pricing rule, option A above); whose data trains it (public data
  under the licence below, Vindor's own verdicts, or members' records, which need each
  member's yes, since their repositories are theirs); and whether "our own model" means a
  model trained here or Jev plus a hosted model with Vindor's data as context. A trained model
  is a paid resource and gets its monthly cost written here before it is proposed.
- **Does the licence allow it?** If the data is CC0, anyone can train the same model on it.
  That is the point of rule 2, and it should be said out loud: the model is not a moat.
- **Keys or no keys for MCP.** Proposed: the same as downloads, anonymous at the lower limits.

## Done when

- A stranger with `curl` and this repo can, from `/data` alone, download every dataset the
  site reads, rebuild each one, and see the keys agree.
- Every number on a public page can be traced to a dataset on `/data`, and the rule-1 test
  fails when one cannot.
- A notice that changed its deadline last week shows the change, and the row it came from is
  in `notice_changes`.
- Google Dataset Search lists at least one Vindor dataset, checked by hand after the pages have
  been crawled.
- Nothing new is paid for, and the server's memory a day after the first release is within
  what the roadmap's cost table shows.

## Not in this work

- Prices, in any form, until the owner's decision above; and nothing under option C in any case
  without the rule rewritten first.
- The open stream itself (`T170`), the change feed, watches and trends (roadmap, "Later").
  They sit on D3.
- State and local bids (`T342`) and a DID per business (`T306`); the catalog gains them when
  they land.
- A query endpoint over the data (SQL, SPARQL, a Datasette). The tables are the product;
  queries are the reader's.
- Re-serving member records. They are already public on the network.
- A mirror or CDN for snapshots, until its price is in this document.

## Open questions

- **Licence for what Vindor makes.** CC0 is proposed; ODC-BY if attribution should be a
  condition. Owner's call; it prints on every dataset.
- **The build id in the recipe line.** Proposal: the sha256 of the source files' manifest for
  the graph, the refresh's timestamp for the daily tables. It only has to tell two builds apart.
- **Where snapshots live** when the repo is private and bandwidth is metered. Candidates with
  prices come in D2e.
- **Should `/company/<uei>` stop being `noindex`** once its rows are a public dataset anyway?
  Raised in the stream PRD too; one answer for both.
