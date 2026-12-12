# The finder and the contract graph run on Vindor

Status: C1 built 2026-12-11 (all 5 steps, on local `main`, not deployed); C2 not started · Epics: `T372` (C1, the finder), then `T373`
(C2, the graph and retiring the old repo), after `T371` · Roadmap: `docs/roadmap.md`

This is stage C of the move from vindor-atproto, the last one. Two to three weeks.

## Why

The old repo is still what runs at find.vindor.io: a finder for first-time contractors, public
pages for notices and trades, and a search over who wins what, who subs it out and who mentors
whom. It needs Kafka, Postgres and four services. This repo needs one server and a disk. Once
these two epics are done, everything the old site did is done here, and the old one is turned
off.

## What moves, and where from

| What | In the old repo | Epic |
|---|---|---|
| First-timer scoring: which notices a newcomer can reach, and why | `breakin.gleam`, `signals.gleam`, `api/finder.gleam`, `setaside.gleam`, without any price field | C1 |
| Plain words to NAICS codes | `reference.gleam`, `gov.suggestNaics` | C1 |
| Award notices, next to the open ones | `ingest/sam_opportunities.gleam` | C1 |
| Public pages for a notice and for a trade; sitemaps and robots | `api/pages.gleam`, `api/seo.gleam` | C1 |
| Drafts to share a notice; where visitors and sign-ups came from | `picks.gleam`, `stats.gleam` | C1 |
| Queries other apps can call | lexicons `io.vindor.breakin.findNotices`, `io.vindor.teaming.searchPartners`, `getNotice` | C1 |
| Awards, subawards and mentor agreements | `scripts/fetch-*.sh`, `ingest/usaspending*.gleam`, `ingest/sba_mentors.gleam`, `views/awards.gleam`, `views/who_subs.gleam`, `views/mentors.gleam` | C2 |
| Company search and the graph queries | `companies.gleam`, `api/gov.gleam`, lexicons `io.vindor.gov.*` | C2 |
| The company page | `api/pages.gleam` | C2 |
| Evidence vectors, and the published `/vectors` with its recipe | `semantic.gleam`, `embed.gleam`, `api/vectors.gleam` | C2 |

Already here, so not moved: the SAM.gov daily pull, model2vec and WordPiece, the vector search
over notices, health checks and the Monitor.

## What does not move

- **Prices.** `price.gleam` and every price field on a notice, award or profile. Vindor has no
  price, rate or subcontracting-limit features.
- **Kafka and Postgres plumbing:** the consumer, envelopes, offsets, the sampler, the views'
  SQL. The event log and SQLite tables take their place.
- **The paid embedding arm** (`voyage.gleam`), the ArcadeDB trial, the Grafana and compose
  files.
- **The eval harness** stays in the old repo as history; its last report is
  `docs/history/embedding-eval-2026-11.md`. New evals follow `docs/prd/model-evals.md`.

## C1: the first-timer finder runs here (`T372`)

Done when the finder, a notice page and a trade page on this app give a first-timer the same
answers the old site does, and a search engine can crawl them.

1. First-timer scoring and signals, without prices; plain words to NAICS codes.
   **Built 2026-12-11.** `GET /xrpc/io.vindor.breakin.findNotices?q=…` answers from SQLite in
   about a tenth of a second over 4,300 open notices. How it is put together:
   - `vindor/finder/breakin` scores, `signals` reads the wording, `setaside` the codes: the old
     modules, with every price part taken out. That includes the "lowest price" wording and the
     "similar awards are small" reason, not only the price fields.
   - `notice_facts` keeps what a contract row lacks: posted date, solicitation number, city,
     product code, and the wording found in the notice's whole text. The daily file now carries
     those (`scripts/refresh-contracts.py`); the text past the 2,000 characters we keep is read
     for wording and not stored.
   - Words are matched by stem with SQLite's FTS5 (`notice_titles`, `naics_index`), where the
     old site used Postgres text search. The Census NAICS index is `server/priv/reference/`.
   - Meaning uses the vectors the matcher already has. A second set, made from the old site's
     text (the industry's name in place of its code), scored within 0.01 of them on seven
     searches, so it was not kept.
   - Not compared with the old site side by side: `find.vindor.io` does not resolve.
2. Award notices in the daily ingest. **Built 2026-12-11.** `make pull` writes
   `data/awards.jsonl` and the ingest adds them to `award_notices`: 12,261 from the file of
   2026-12-04. Who won, when, where and the award number; the amount is never read. An award
   that names "multiple" winners or has no real date is left out. Rows are kept after SAM.gov
   stops listing them. `awards.similar` (same industry, the notice's own office first) is what
   the notice page will show; `awards.for_solicitation` is there for a pursuit's result.
3. Public notice and trade pages, sitemaps and robots. **Built 2026-12-11.**
   - `/find` is the finder as a plain page: a form, then results. The app's top bar links to
     it. The old site's home page was this; here `/` is the app.
   - `/notices/<id>` grew from stage B's page: facts, why a first-timer has a shot, who is
     going for it, who has won work like it, what you need to bid. Addresses changed from the
     old `/notice/<id>` and `/trade/<code>` to `/notices/…` and `/trades/…`; C2's last step
     redirects the old ones.
   - "Who has won work like this" replaces the old page's price section. It names the winner
     and the date, and drops the street address SAM.gov prints after the name.
   - `/robots.txt` and the sitemaps list 1,403 notices and 70 industries on the 2026-12-04
     file. Pages answer in about 15 ms on this computer.
4. Share drafts, and counts of where visitors and sign-ups came from. **Built 2026-12-11.**
   - `vindor/finder/picks`: the Bluesky post and Reddit reply for a notice, `make picks` and
     `make numbers`. The old drafts said "what similar work sold for"; these say "who has won
     work like it".
   - The notice page's share row is two plain links. The old page copied the link with a
     script; these pages have none, so the link sits in a box to copy.
   - `vindor/finder/sources`: `landings` and `signups` tables, the `vindor_from` cookie and
     `make sources`. A reply that sets the cookie is marked private so no cache keeps it.
5. The `breakin.findNotices`, `teaming.searchPartners` and `teaming.getNotice` queries, callable
   from another origin. **Built 2026-12-11.**
   - `vindor/finder/partners`: members' posts and profiles, scored with reasons. The old
     query also listed companies from subaward data (`primes`); that list is empty until C2,
     and when it comes back its reasons count subawards and name no dollar totals.
   - `lexicons/io/vindor/breakin/findNotices.json` came over without `prices` and
     `priceSummary`.
   - Every `/xrpc/` answer, errors included, sends `access-control-allow-origin: *`.

**C1 is built, not deployed.** vindor.io still runs the 2026-12-09 build. Deploying is a
production step for the owner to approve: a push of `main`, then the daily job writes
`awards.jsonl` on its next run. No new variables are needed; `VINDOR_PUBLIC_URL` should be set
so sitemaps and shared links say `https://vindor.io`.

## C2: the contract graph runs here, and the old repo retires (`T373`)

Done when a company's page here shows its awards, its subs and its mentors, the graph queries
answer, the vectors are published, and find.vindor.io points at this app.

1. **Decide the storage** (see the open question). Nothing else in C2 starts first.
2. Awards, subawards and mentor agreements: the fetch scripts and an ingest into SQLite.
3. Company and graph searches (the `gov.*` queries) and the company page.
4. Evidence vectors and the published `/vectors`, with the how-to for rebuilding them.
5. Retire the old site: find.vindor.io answers from this app, with the old addresses
   redirected; the old Kafka log is exported and kept (done in stage B); the four old services
   are turned off on the owner's word; the old repo gets a banner that points here.

## Open question: how SQLite holds the graph

The raw awards and subawards are 3.8 GB on disk, and each company's evidence is a vector. The
notices database today is 25 MB. To settle in step 1 of C2, by measuring:

- **Where it lives.** A file of its own beside `stats.db`, so the notices database stays small
  and the graph can be rebuilt alone.
- **How much of it.** Every row, or only the columns the pages and queries read, or rows already
  summed per prime, sub, industry and year.
- **How the vectors are searched.** A plain scan is fine for the 6,500 notice vectors. The
  count of company vectors, and the time a scan of them takes on the host, decide whether that
  is still enough.
- **Whether the host's disk and memory hold it.** If not, the graph is built elsewhere and the
  finished file is shipped.

## Libraries

Nothing in this stage scrapes: SAM.gov, USAspending and the SBA publish files, and the fetch
scripts read those. If a page ever has to be read instead of a file, it goes through scream
(`docs/roadmap.md`, "Built on our own libraries").

## Not in this stage

- The open stream, the company link and entities. They start after this
  (`docs/prd/open-stream-and-company-link.md`, `docs/prd/entities.md`).
- The change feed, watches and trends (`docs/roadmap.md`, "Later").
