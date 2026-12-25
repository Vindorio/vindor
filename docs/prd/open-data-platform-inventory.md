# Open data platform: inventory of existing work and data sources

Status: factual inventory, written 2026-12-25, for epic `T379` ("Vindor is an open data
platform"). This is not a PRD and proposes nothing; it gathers facts the PRD (already drafted
at `docs/prd/open-data-platform.md`) and its scope will be built from.

## 1. The three source docs

### `docs/prd/open-stream-and-company-link.md` — the open stream and the company link

- **Status:** planned, not started (written 2026-11-29, carried over from vindor-atproto on
  2026-12-11). Epic `atproto-74w`.
- **Part 1, the stream:** a public WebSocket, `GET /xrpc/io.vindor.gov.subscribeEvents`
  (lexicon `lexicons/io/vindor/gov/subscribeEvents.json`), streaming the four government-event
  topics (`gov.opportunity.v1`, `gov.subaward.v1`, `gov.award.v1`, `gov.mentor.v1`) as JSON, with
  a `time_us` cursor, 30-day replay window, and `wantedKinds`/`wantedUeis` filters. No sign-in.
  Depends on subawards being loaded into Railway (`atproto-z9y.10`) and on a rate limiter
  (`atproto-z9y.9`).
- **Part 2, the company link:** a two-sided verification — the member's own `uei` field
  (`lexicons/io/vindor/teaming/profile.json`, `profiles.uei` column) plus a new
  `io.vindor.company.verification` record written by a trusted verifier into their own repo.
  Checked by a SAM.gov domain match (needs `VINDOR_SAM_KEY`) or by hand. Turns a `claimed` `is`
  edge in `graph_edges` (`src/vindor/db.gleam`) into `confirmed`.
- **Format/channel:** the stream is JSON-framed WebSocket (DAG-CBOR spec framing is a later,
  undecided milestone); the verification record is an AT Protocol record, read back through
  `com.atproto.repo.createRecord` and shown on `/company/<uei>` and in `io.vindor.gov.getCompany`.
- **Code paths:** none yet — milestones 1–6 are all unbuilt. Named future locations:
  `src/vindor.gleam` (mist upgrade in front of `wisp_mist.handler`), `src/vindor_brod_ffi.erl`
  (new offset-by-time Kafka call), `src/vindor/ops/health.gleam` (connection counters),
  `src/vindor/store.gleam` / `src/vindor/teaming.gleam` (new `company_verifications` table and
  decoder), `src/vindor/jetstream.gleam` (add `io.vindor.company.*` to `collections`).
- **Rule enforced:** no price, rate or dollar-total field; the track record is awards, agencies
  and years counted, never dollars.

### `docs/vectors.md` — the published search vectors

- **Status:** shipped. This is the one dataset in the "open data platform" family that is
  already live and downloadable.
- **What it publishes:** two JSON-lines downloads — `/vectors/notice.jsonl` (open notices'
  search vectors, keyed by SAM.gov notice id) and `/vectors/evidence.jsonl` (the contract
  graph's award/subaward description vectors, keyed by md5 of the description, stored as
  signed-byte vectors to save space: 256 MB instead of 983 MB).
- **Format/channel:** paged JSON lines over plain HTTP, a recipe line first
  (`{"recipe":"blink-8M/256/1/i8", ...}`), `Link: <...>; rel="next"` header for paging — the
  exact pattern `docs/prd/open-data-platform.md` proposes generalizing to every dataset.
- **No money:** explicitly no company name, award number or dollar amount in either file — a
  line is a key and a vector only.
- **Code paths:** vector generation at embed time is `vindor-server/src/vindor/embed/wordpiece.gleam`
  and `vindor-server/src/vindor/embed/model2vec.gleam`; description-vector quantization is
  `quantize` in `vindor-server/src/vindor_graph_ffi.erl`; the router entry is
  `["vectors", file] -> ...` in `vindor-server/src/vindor/web/router.gleam:245`; notice text
  construction (`contract_text`) is in `vindor-server/src/vindor/db.gleam`; description text
  cleanup is in `scripts/build-graph.py`.
- **Checked by:** `make graph-check` (embeds a search's closest 50 descriptions afresh at full
  precision and compares orders against the byte-quantized ranking; measured 97% top-10
  agreement on 2026-12-11 over 689,436 award descriptions and 274,105 subaward descriptions).

### `docs/prd/stats.md` — procurement stats

- **Status:** in progress (epic `T319`, thread `vgj-stats`, written 2026-12-05; a follow-on
  epic `T333` settles the review queue; Jev-based "model readings" work is dated through
  2026-12-22, `T335`).
- **What it publishes:** six statistics pages (`/stats/winners-curse`, `/stats/bid-rigging`,
  `/stats/cost-overrun`, `/stats/contract-risk`, `/stats/unbalanced-bidding`,
  `/stats/supply-chain`) plus `/stats`, `/stats/sources` and `/stats/review`. These are
  **computed figures and charts**, not raw-table downloads — there is no dataset export route
  for `stats.db` today (`/api/stats/...` in `vindor-server/src/vindor/stats/api.gleam:35-81`
  serves `index`, `problem`, `letting`, `sources`, `review`, `verdict` — all read-and-render,
  no `.jsonl` export).
- **Format/channel:** server-rendered pages + `/api/stats/*` JSON for the same data, each value
  tagged `Verified(value, source_url)` or `Deferred(reason, ...)` in the catalog model.
- **Status per source:** TxDOT bid tabs and USAspending are live/open/no-key; NYC bid tabs
  (`9k82-ys7w`) are read but only cover 2016–2021 and have no page because they lack quantities
  (no bid total can be computed) — the data exists but nothing is shown from it.
- **Code paths:** `vindor-server/src/vindor/stats/ingest.gleam` (the `make stats-data` /
  daily-refresh pull, calling `txdot.pull_bids`, `items.pull`, and federal/supply pulls in
  order); `vindor-server/src/vindor/stats/txdot.gleam:31` (Socrata endpoint
  `https://data.texas.gov/resource/de7b-7dna.json`); `vindor-server/src/vindor/stats/federal.gleam:27`
  (`https://api.usaspending.gov/api/v2`); `vindor-server/src/vindor/stats/supply.gleam` (the
  subcontract-report join and UEI-only company matching); `vindor-server/src/vindor/stats/items.gleam`
  (TxDOT pay-item unit prices, Benford digits, unbalance index).

## 2. Every ingested or collectable data source

Ranked with the non-SAM.gov sources first and in the most detail, per the owner's note that
SAM.gov is the least interesting part of this.

### USAspending prime-award transactions

- **Contains:** federal prime-contract awards: agency, recipient UEI, NAICS, PIID, dates,
  action type — no dollar column is kept.
- **Freshness:** pulled by month, on demand (`scripts/fetch-awards.sh FROM TO`), not on the
  daily job; re-run resumes (skips months already on disk). Feeds `make graph`, run by hand
  when the graph is rebuilt.
- **Volume:** one month is ~200 MB zipped / ~1.8 GB unzipped; the kept cut is ~9% of rows and
  ~35 of ~300 columns. Built graph holds 858,609 awards (`docs/vectors.md`).
- **Public exposure today:** not downloadable as such — folded into `graph.db`
  (`vindor-server/graph.db`), queried through the six `io.vindor.gov.*` endpoints and
  `/company/<uei>`; description vectors only are published at `/vectors/evidence.jsonl`.
- **Licence/limits:** public domain, no key (`scripts/fetch-awards.sh:1-12`).
- **Code paths:** `scripts/fetch-awards.sh`, `scripts/filter-awards.py`, `scripts/build-graph.py`
  (joins into `graph.db`), `vindor-server/src/vindor/stats/federal.gleam:27` (the same API, used
  separately by Stats for the cost-overrun/contract-risk cohort).

### USAspending contract subawards

- **Contains:** prime-to-subcontractor relationships and subcontract descriptions, by UEI.
- **Freshness:** pulled by month on demand (`scripts/fetch-subawards.sh FROM TO`), resumable.
  Also read live via the USAspending API for the Stats supply-chain page
  (`vindor-server/src/vindor/stats/supply.gleam`) on `make stats-data` / daily refresh.
- **Volume:** ~4 MB zipped / ~25–30 MB CSV / ~15–25K rows per month; built graph holds 998,193
  subawards (`docs/vectors.md`); the Stats supply-chain cohort reads subaward dates FY2021–FY2025
  under NAICS 237310 prime contracts (`docs/prd/stats.md`).
- **Public exposure today:** the graph-side copy is queried via `io.vindor.gov.*` and
  `/company/<uei>`; its description vectors are in `/vectors/evidence.jsonl`. The Stats-side
  copy (`stats.db`) has no export route.
- **Licence/limits:** public domain, no key; bulk downloads filter by date and agency only, so
  every agency comes back in each file (`scripts/fetch-subawards.sh:1-12`).
- **Code paths:** `scripts/fetch-subawards.sh`, `scripts/build-graph.py`;
  `vindor-server/src/vindor/stats/supply.gleam` (UEI-only company matching; names that merely
  look alike go to a person's review queue, never auto-joined).

### SBA mentor-protégé agreements

- **Contains:** active SBA mentor–protégé pairings (by company).
- **Freshness:** SBA republishes the file every few weeks; `scripts/fetch-mentors.sh` always
  grabs the current one and names it by the date embedded in SBA's filename.
- **Volume:** one spreadsheet (`.xlsx`); row count not stated in the repo.
- **Public exposure today:** folded into `graph.db` as `mentor_agreements`, read through
  `io.vindor.gov.mentor.v1`-shaped queries; not separately downloadable.
- **Licence/limits:** public, no key. The sheet also carries phone numbers and street addresses;
  the build never loads them (`scripts/fetch-mentors.sh:9-10`, enforced in
  `scripts/build-graph.py`).
- **Code paths:** `scripts/fetch-mentors.sh` (scrapes the current `.xlsx` link off
  `legacy.sba.gov`, since `www.sba.gov` 404s it), `scripts/build-graph.py`.

### TxDOT bid tabulations (Socrata)

- **Contains:** Texas DOT lettings, each bidder's bid total and item-level unit prices against
  the engineer's estimate.
- **Freshness:** pulled on `make stats-data`, which the daily server refresh also calls
  (`vindor-server/src/vindor/stats/ingest.gleam:1-5`); re-running replaces bids and only
  re-fetches item prices for letting months that changed at the source.
- **Volume:** not stated as a total row count in the docs; the unbalanced-bidding table keeps
  only low bids with 20+ compared items (`docs/prd/stats.md`); 111 bids were found to have
  time-priced (`$/D`) rows that previously skewed the unbalance index.
- **Public exposure today:** rendered on `/stats/winners-curse`, `/stats/bid-rigging`,
  `/stats/unbalanced-bidding`; **raw rows are not downloadable** — no `.jsonl` export exists.
- **Licence/limits:** live, open, no key (`docs/prd/stats.md`, "Sources, as checked on
  2026-12-05"). Pull volume (requests, 429 refusals) is itself logged in `pull_log` since the
  source publishes no stated rate limit.
- **Code paths:** `vindor-server/src/vindor/stats/txdot.gleam:31` (endpoint
  `https://data.texas.gov/resource/de7b-7dna.json`, dataset id `de7b-7dna`);
  `vindor-server/src/vindor/stats/items.gleam` (item-level prices, Benford digits, unbalance
  index); `vindor-server/src/vindor/stats/ingest.gleam` (pull order and progress lines).

### NYC bid tabulations (Socrata, `9k82-ys7w`)

- **Contains:** New York City bid tabulations with unit prices, no quantities.
- **Freshness/volume:** covers 2016–2021 only; not actively used for a page.
- **Public exposure today:** none — explicitly not shown ("No NYC panel", `docs/prd/stats.md`:
  "the NYC bid tabulations hold unit prices without quantities, so bids cannot be totalled").
- **Licence/limits:** live, open, no key, same as TxDOT's Socrata-hosted source.
- **Code paths:** referenced only in `docs/prd/stats.md`; no `.gleam` module pulls it today — it
  is a known-available, unused source, not an ingested one.

### AT Protocol / Jetstream member records

- **Contains:** everything a Vindor member publishes themselves — profile (`uei`, handle),
  teaming posts ("going for this", teams, follows), company-verification records (once built).
  Public records on the open network, not Vindor's own data.
- **Freshness:** `make backfill` asks a relay for accounts and each account's own server for
  records, appending what's new/changed/gone to the event log; this is also how Jetstream feeds
  live updates.
- **Volume:** not a bulk dataset; scales with member count.
- **Public exposure today:** already public on the network itself; Vindor's own fold of it is
  exposed via `GET /records` and `GET /members`
  (`vindor-server/src/vindor/web/router.gleam:475-476`, `vindor/atproto.records`,
  `vindor/atproto.members`).
- **Licence/limits:** public by the member's own choice to publish; Vindor explicitly does not
  re-serve a private copy — `docs/prd/open-data-platform.md` rule 6 says the catalog should
  point at the lexicons and the relay, not re-publish.
- **Code paths:** `vindor-server/src/vindor/atproto/backfill.gleam`,
  `vindor-server/src/vindor/jetstream.gleam`, `lexicons/io/vindor/`.

### Open-alternatives feed (`VINDOR_ALTERNATIVES_URL`)

- **Contains:** an external, pre-built list of "open alternatives" entries, each with the live
  federal contracts its company holds (read from the contract graph at serve time), how many
  members follow it, and who has offered to team up on it; no award amount is read
  (`vindor-server/src/vindor/alternatives.gleam:1-5`).
- **Freshness:** fetched once a day by the server's own scheduled refresh, step 4 of 6, right
  after `stats`; skipped (not failed) while `VINDOR_ALTERNATIVES_URL` is unset
  (`vindor-server/src/vindor/ops/refresh.gleam:9-14` header, `fetch_alternatives` at
  `vindor-server/src/vindor/ops/refresh.gleam:212-224`). On fetch, the whole feed replaces what
  was stored before (`alternatives.gleam` `store`); on failure, the previously stored feed stays.
- **Volume:** one JSON feed, however many entries the external source publishes; not bulk-sized
  like the USAspending pulls.
- **Public exposure today:** already public — `GET /api/alternatives` serves the listing (no
  sign-in required), `GET /api/alternatives/<id>` serves one entry, and
  `GET /api/alternatives/news` serves what's new on the entries a signed-in member follows, built
  from the feed just stored (`vindor-server/src/vindor/web/router.gleam:34-38,261,503-539`,
  `vindor-server/src/vindor/alternatives/news.gleam`). Following/teaming-up are
  sign-in-required POST/DELETE actions on the same router lines.
- **Licence/limits:** whatever the operator sets `VINDOR_ALTERNATIVES_URL` to — the feed's
  licence is external and not named in the repo; nothing in the code records one.
- **Code paths:** `vindor-server/src/vindor/alternatives.gleam` (store/listing/one),
  `vindor-server/src/vindor/alternatives/news.gleam` (follower news),
  `vindor-server/src/vindor/ops/refresh.gleam:9,212` (daily fetch step),
  `vindor-server/src/vindor/web/router.gleam:34-38,261,503-539` (routes),
  `vindor_core/api/alternatives.gleam` (the wire shape and decoder).

### SAM.gov notices and award notices

- **Contains:** open contract opportunity notices and the award notices that follow them (who
  won, when, under what award number — no dollar amount:
  `vindor-server/src/vindor/finder/schema.gleam:23-27`).
- **Freshness:** daily (root `make daily` = `pull ingest alert`, `Makefile:117-118` (`pull`),
  `Makefile:197-198` (`ingest`), `Makefile:205` (`daily`)); the server's own scheduled run does
  the same `ingest` step itself, in process, as part of the six-step daily refresh
  (`vindor-server/src/vindor/ops/refresh.gleam`). `pull` downloads ~200 MB of every open notice;
  `ingest` loads `data/notices.jsonl` and `data/awards.jsonl` into `vindor.db`.
- **Public exposure today:** notice search/detail pages, `/vectors/notice.jsonl` (vectors only,
  no text or award data); award notices are kept internally (`award_notices` table) with no
  export route yet.
- **Licence/limits:** public, no key (per the README and `docs/prd/open-data-platform.md`'s own
  framing — this is the one source everyone already has).
- **Code paths:** `scripts/pull-notices.sh`, `scripts/refresh-contracts.py`,
  `vindor-server/src/vindor/ops/ingest.gleam`, `vindor-server/src/vindor/finder/schema.gleam`.
- Per the owner: the least interesting source here, kept brief as instructed.

### Model2Vec `blink-8M` embedding model

- **Contains:** a pretrained word-piece-to-vector table (MIT licence), used to build every
  search/graph vector; no neural network runs at query time (`docs/vectors.md`).
- **Freshness:** fetched once and pinned to a revision with a sha256 per file
  (`scripts/fetch-model.sh`); re-fetched only if the pin changes.
- **Public exposure:** the model itself is already public on Hugging Face
  (`minishlab/blink-8M`); Vindor doesn't re-host it, it downloads and verifies it.
- **Licence:** MIT.
- **Code paths:** `scripts/fetch-model.sh`; consumed by
  `vindor-server/src/vindor/embed/wordpiece.gleam` and
  `vindor-server/src/vindor/embed/model2vec.gleam`.

### Census Bureau NAICS 2022 index (reference data, not refreshed)

- **Contains:** ~20,000 plain-language phrases mapped to NAICS industry codes, and each code's
  official title — used so "what do you do?" becomes a NAICS code without the searcher knowing
  what NAICS is.
- **Freshness:** loaded once, when the local tables are empty, from spreadsheets converted
  ahead of time at `priv/reference/`; not refetched on a schedule.
- **Public exposure:** none as a dataset — used only internally by search.
- **Licence/limits:** US Census Bureau public data, converted from
  `https://www.census.gov/naics/` spreadsheets, no key.
- **Code paths:** `vindor-server/src/vindor/finder/naics.gleam:1-20` (`ensure`, `load`),
  `priv/reference/`.

### Vindor's own derived/internal judgement data (not externally sourced, but collected)

- **`notice_facts`**, posting/solicitation/location/text-signal facts per notice
  (`vindor-server/src/vindor/finder/schema.gleam`).
- **`open_candidates`**: rule-based + Jev-assisted "contracts the public could build in the
  open" signals, served at `GET /api/open-candidates` only (no bulk export).
- **`name_verdicts`/`name_match`**: a person's answer on whether two UEIs are one company, kept
  with its evidence (`vindor-server/src/vindor/stats/review_pages.gleam`, `names.suggestion`).
- **Referral source tracking** (`?from=` tag): which posted links bring visitors/members —
  explicitly "no address, no browser, no page: nothing that follows a visitor"
  (`vindor-server/src/vindor/finder/sources.gleam:1-9`); not rebuildable from the event log by
  design, same as sign-in sessions.

## 3. Pricing-related data — flagged separately

The standing rule (`CLAUDE.md`, `docs/roadmap.md` "No pricing") is: no price, rate, or
subcontracting-limit field or feature, anywhere. One exception already exists, named and
bounded in `docs/prd/open-data-platform.md`'s "Decision needed from the owner: prices" section:

- **Where prices are stored:** `vindor-server/stats.db`, specifically TxDOT bid totals and
  unit prices (`vindor-server/src/vindor/stats/items.gleam:35-108`: `price`, `est_price`,
  `bid_item_unit_price_amount`, and `sum(bid_item_quantity*bid_item_unit_price_amount)`), and
  USAspending obligation and ceiling amounts for the cost-overrun/contract-risk cohort
  (`vindor-server/src/vindor/stats/federal.gleam`, `review_pages.gleam`).
- **Where prices are shown:** the Stats pages only — `/stats/winners-curse`,
  `/stats/bid-rigging`, `/stats/cost-overrun`, `/stats/contract-risk`,
  `/stats/unbalanced-bidding` — each printing the source beside every number, framed as
  statistics about public bid data (winner's-curse gap, obligation growth, Benford digit
  counts, unbalance index), never as a price comparison or lookup.
- **Everywhere else, prices are actively excluded**, by explicit code comment or design note:
  - `scripts/fetch-awards.sh:11`: "~9% of rows, ~35 of ~300 columns, none of them a dollar
    amount."
  - `scripts/fetch-subawards.sh:12`: "the build reads no dollar column from them."
  - `scripts/fetch-mentors.sh:9-10`: phone/address columns present in the source but never
    loaded.
  - `vindor-server/src/vindor/finder/schema.gleam:23-24`: `award_notices` has "No amount:
    Vindor keeps no prices."
  - `docs/vectors.md:50`: "No amount of money is in the graph at all."
  - `docs/prd/open-stream-and-company-link.md` "Rules": "No money... The track-record line
    counts awards, agencies and years," not dollars.
- **Open decision (not yet made):** `docs/prd/open-data-platform.md` lays out three options for
  whether/how the Stats prices get published as a downloadable dataset: (A) hold the rule,
  Stats stays a source card only, no price download — the document's own proposal; (B) publish
  the bid tabs as read, with their prices, still with no comparison feature; (C) build price
  comparison, which would require rewriting the rule in `CLAUDE.md`, the roadmap, five PRDs and
  `vindor-no-pricing`. **Not decided** as of this inventory.

## 4. Gaps — data Vindor collects but does not publish

| Data collected | Where it lives | What's missing to publish it |
|---|---|---|
| USAspending prime awards, subawards, mentor agreements (the contract graph's raw tables: `companies`, `offices`, `awards`, `subawards`, `sub_edges`, `mentor_agreements`, `texts`) | `graph.db` | No `.jsonl` export; only derived vectors are published at `/vectors/evidence.jsonl`. `docs/prd/open-data-platform.md` names these as launch datasets for the new `/data/<dataset>.jsonl` publisher (not built). |
| Open notices with their facts and first-timer signals (`notices`) | `vindor.db` (`notice_facts`, `notice_titles`) | No export; planned as a launch dataset. |
| Award notices (`award_notices`) — who won, no amounts | `vindor.db` | No export; planned as a launch dataset. |
| Open candidates (contracts the public could build in the open) | `vindor.db` (`open_candidates`) | Served at `GET /api/open-candidates` as a live API response, but not as a paged/recipe-lined dataset download; `docs/prd/open-data-platform.md` names it as a launch dataset. |
| Name-matching judgements (`name_verdicts`, `name_suggestions`) — which UEIs are one company, with evidence and whether a rule or a model suggested it | `stats.db` | Not exported at all yet; no page renders it as a download either. |
| TxDOT and USAspending bid/obligation tables behind the Stats pages | `stats.db` | Rendered as charts/stats only; no raw-row export (blocked on the owner's pricing decision — see §3). |
| NYC bid tabulations (`9k82-ys7w`) | Not even pulled into the repo currently; known as available, unused | Would need a pull job and a reason to show it (no quantities, so no bid-total page is possible as things stand). |
| Open-alternatives feed raw body (`alternatives_feed`) | `vindor.db` | Already exposed live at `/api/alternatives` and `/api/alternatives/news`, so not a gap in the "collects but doesn't publish" sense — listed here only because it is an external, daily-refreshed source with no stated licence in the repo; worth resolving before any dataset catalog names it. |
| Every version of a notice as observed over time (notice history / "what changed") | Nowhere — `docs/prd/open-data-platform.md` states this is "lost every day" since only the newest version of each notice is kept | Needs the `gov_events` append-only log (`T379` milestone D3), not built. |
| The government-event stream itself (live follow of opportunity/subaward/award/mentor events) | Not built | Full scope of `docs/prd/open-stream-and-company-link.md`, milestones 1–3; unstarted. |
| The company-verification link (member ↔ confirmed company) | Not built | Full scope of `docs/prd/open-stream-and-company-link.md`, milestones 4–6; unstarted. |
| A dataset catalog page (`/data`) describing everything above in one place, machine-readable | Not built | `docs/prd/open-data-platform.md` milestone D1; `vindor_core/api/catalog.gleam` does not exist yet. |

## Sources used for this inventory

- `docs/prd/open-stream-and-company-link.md`, `docs/vectors.md`, `docs/prd/stats.md` (read in
  full).
- `docs/prd/open-data-platform.md` (already drafted for `T379`; used here only as a factual
  cross-reference for what is/isn't built, not rewritten).
- Root `Makefile` (ingestion job targets and cadence: `pull`, `ingest`, `backfill`, `graph`,
  `graph-vectors`, `stats-data`, `daily`).
- `vindor-server/src/vindor/ops/refresh.gleam` (the server's own scheduled daily run: pull,
  ingest, stats, alternatives, news, candidates).
- `scripts/fetch-awards.sh`, `scripts/fetch-subawards.sh`, `scripts/fetch-mentors.sh`,
  `scripts/fetch-model.sh`, `scripts/pull-notices.sh`, `scripts/build-graph.py`.
- `vindor-server/src/vindor/web/router.gleam` (every registered public route).
- `vindor-server/src/vindor/stats/{ingest,txdot,federal,items,supply,api,review_pages}.gleam`.
- `vindor-server/src/vindor/finder/{schema,naics}.gleam`, `vindor-server/src/vindor/finder/sources.gleam`.
- `vindor-server/src/vindor/alternatives/news.gleam`, `vindor-core/src/vindor_core/api/{alternatives,open_candidates,stats}.gleam`.
