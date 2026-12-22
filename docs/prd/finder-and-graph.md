# The finder and the contract graph run on Vindor

Status: C1 built 2026-12-11 (all 5 steps, on local `main`, not deployed); C2: steps 1 to 4 of 5 done, and the code half of step 5 · Epics: `T372` (C1, the finder), then `T373`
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
   - `vindor_core/finder/breakin` scores, `signals` reads the wording, `setaside` the codes: the old
     modules, with every price part taken out. That includes the "lowest price" wording and the
     "similar awards are small" reason, not only the price fields.
   - `notice_facts` keeps what a contract row lacks: posted date, solicitation number, city,
     product code, and the wording found in the notice's whole text. The daily file now carries
     those (`scripts/refresh-contracts.py`); the text past the 2,000 characters we keep is read
     for wording and not stored.
   - Words are matched by stem with SQLite's FTS5 (`notice_titles`, `naics_index`), where the
     old site used Postgres text search. The Census NAICS index is `vindor-server/priv/reference/`.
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

**C1 is built, not deployed.** The hosted copy (Railway service `vindor-site`) still runs the
2026-12-09 build. Deploying is a production step for the owner to approve: a push of `main`,
then the daily job writes `awards.jsonl` on its next run. No new variables are needed;
`VINDOR_PUBLIC_URL` should be set so sitemaps and shared links carry the site's public address.

**The hosted copy has no address of its own yet** (checked 2026-12-11). `vindor-site` answers
only at `vindor-site-production.up.railway.app`. `vindor.io` and `www.vindor.io` are the Rails
portal (service `vindor`). `find.vindor.io` is set on the old `finder` service and has no DNS
record, so it reaches nothing. Which address this app takes is the owner's call; step 5
assumes `find.vindor.io`.

**Seen in a browser** (`make browser-check`, 2026-12-11): the finder's form, a notice page
with "Who does this kind of work", a company page and an industry page, at 1280 px and at
390 px, with no page error. Looking at the real pages found five things, all fixed:

- "Small business" was wrong for large firms: a company counted as small if any award in
  five years said so (56,684 of 112,355 companies). It is now what its newest award that
  says anything says (53,322).
- A company's "Newest prime contracts" were ordered by one date and showed another, and
  repeated one description for every task order. Now one line a description, dated and
  ordered by its newest action.
- A company's "Open contracts closest to its work" compared notices with the middle of the
  company's work, which is a little like everything (a physicians contract on a janitor's
  page). The middle now only shortlists 40; each is scored against the company's own
  descriptions, by the mean of the three closest, and has to be very close (0.55).
- The finder's pink button had pink words on it (1.9 to 1). They are dark ink now (5.3 to 1).
- A notice title with no spaces made every card on a phone wider than the screen.

Also found, and fixed the same day: the app's Matches, Search and counts called a notice open
while `active = 1`, and only the ingest clears that, so a copy that had not ingested lately
listed notices past their deadline (2,244 of 6,531 on a copy three days old). "Open" now has
one definition, the finder's (`db.is_open`: listed, and the deadline has not passed), and
the matcher, the search and the counts take today's date like the finder does.

## C2: the contract graph runs here, and the old repo retires (`T373`)

Done when a company's page here shows its awards, its subs and its mentors, the graph queries
answer, the vectors are published, and find.vindor.io points at this app.

1. **Decide the storage.** Nothing else in C2 starts first. **Done 2026-12-11**: see "Decided"
   below.
2. Awards, subawards and mentor agreements: the fetch scripts and an ingest into SQLite.
   **Built 2026-12-11**: the three fetch scripts and `filter-awards.py` (which no longer
   writes a dollar column), `scripts/build-graph.py` behind `make graph`, the tables in
   `vindor-server/priv/graph/`, `vindor/graph` to read the file, the graph's counts in `/api/status`,
   and `scripts/pull-graph.sh` for a host to fetch a finished file. Built from the files on
   the owner's computer: 653 MB in 143 s (858,609 awards, 998,193 subawards under 83,513
   prime awards, 112,355 companies, 3,005 offices, 987,901 descriptions, 1,944 mentor
   agreements). Nothing reads it yet; that is step 3.
3. Company and graph searches (the `gov.*` queries) and the company page.
   **Built 2026-12-11**: `vindor/graph/search` (evidence, candidates, scores),
   `vindor/graph/companies` (primes, winners, subs, recompetes, offices, mentors, industry
   codes, a company's links), the six `io.vindor.gov.*` queries with their lexicons, the page
   at `/company/<uei>`, "Who does this kind of work" on a notice's page, and `primes` in
   `searchPartners`. No answer holds an amount: shares are of awards and subawards, and a
   recompete's subs are the ones reported most often. The descriptions' vectors (step 4's
   first half) were built here too, since nothing ranks without them: `make graph-vectors`,
   960,074 vectors, a byte a dimension. A search takes 0.1 to 0.4 s on the owner's computer.
   **Checked** against comparing every description, on the old repo's eval questions
   (`make graph-check`): 80 plain-word searches found 98% of the exact closest 10 and 96% of
   the closest 50; 60 subaward descriptions used as searches found 95% and 90%. The old site
   was not reachable to compare answers side by side. Two things differ from the old repo on
   purpose: `role=sub` takes words as well as a notice, and `suggestNaics` leads with the
   codes the finder takes the words to mean, because codes counted from awards alone named
   furniture makers for "office cleaning".
4. Evidence vectors and the published `/vectors`, with the how-to for rebuilding them.
   **Built 2026-12-11.** `/vectors/notice.jsonl` and `/vectors/evidence.jsonl`: the recipe on
   the first line, then a key and a vector a line, 1,000 notices or 5,000 descriptions a page,
   the next page in a `Link` header. An evidence vector is keyed by the md5 of its
   description, so the file names no company and no award. `docs/vectors.md` is the how-to.
   **Checked** on the real graph: the documented loop fetched all 4,273 notice vectors in 5
   pages; a published evidence line matched the stored bytes and the md5 of its description;
   a page of 5,000 takes 0.26 s. **One byte against four:** of the ten descriptions the bytes
   rank closest, 97% are also in the ten that four-byte vectors pick (both question sets).
5. Retire the old site: find.vindor.io answers from this app, with the old addresses
   redirected; the old Kafka log is exported and kept (done in stage B); the four old services
   are turned off on the owner's word; the old repo gets a banner that points here.
   **Built 2026-12-11, the half that changes nothing live:** the old addresses answer 301
   with the new ones (`/notice/<id>`, `/trade/<code>`, `/for-you`, `/join`, and the front page
   of a host named `find.…`), and the old repo's README says it is history (committed there,
   not pushed). **Left, each on the owner's yes:** ship the graph file (the 2 GB volume is enough, see below),
   point find.vindor.io at `vindor-site`, turn off the four old services, archive the old repo.
   The four old services cost about $10 a month while they run (measured 2026-12-11; see
   "What it costs to run" in `docs/roadmap.md`), and served 38 requests in 30 days.

## Decided: how SQLite holds the graph

Settled 2026-12-11 by loading the files on the owner's computer into a trial SQLite file and
timing it. C2 step 1.

**What was measured** (awards and subawards from October 2021 on, 3.6 GB of CSV):

| What | Number |
|---|---|
| Award rows in the files, and awards after keeping each award's latest row | 2,571,899 and 858,609 |
| Subaward rows | 998,197 |
| Companies (distinct UEI, any role) | 112,354 |
| Prime to sub pairs | 152,682 |
| Distinct descriptions long enough to be evidence | 960,074 (80 MB of text) |
| Load time, one process | 105 s, plus 9 s for indexes |
| File size, old table shapes with no dollar columns | 835 MB, 1,309 MB with indexes |
| Word index (FTS5) over every description | built in 5 s, 55 MB, a search takes 0 to 16 ms |
| A company's awards, subs and primes by UEI | under 1 ms each |
| A plain scan of vectors in the BEAM | 19 µs a vector: 18 s for all 960,074 |
| The host (`vindor-site`) | 1 GB memory limit, 0.26 GB used; 2 GB volume |

**Decisions**

1. **A file of its own, `graph.db`** (`VINDOR_GRAPH_DB`), beside `vindor.db` and `stats.db`. The
   notices database stays 25 MB and the graph can be replaced whole.
2. **Built on the owner's computer, shipped finished.** A month of raw award transactions is
   1.8 GB before it is cut down, and the host has 1 GB of memory. The host opens the file
   read-only. The host fetches it: `make graph-pack` writes `graph.db.gz` and its sha256,
   and a server started with `VINDOR_GRAPH_URL` and `VINDOR_GRAPH_SHA256` downloads it,
   checks it and swaps it in (`scripts/pull-graph.sh`). Where the packed file is published is
   chosen when it ships (step 5); it is public data either way.
3. **Every row, trimmed columns, no money.** No dollar column is loaded, stored or shown:
   awards, subawards and reasons count and date things. Each company's name is stored once
   (`companies`), each office once (`offices`), each distinct description once (`texts`).
   Estimate: about 0.75 GB before vectors. **Real figure: 640 MB** (653 MB at step 2;
   step 3 dropped four indexes no query used and made the rest cover every row, because
   SQLite only uses an index that skips empty values when the query says so too, and one
   search took 50 s until it could use its index). The first build was 1,059 MB, because every index repeated USAspending's
   45-character award keys; awards and prime awards with subawards now have short numeric
   ids, and a prime award's details are stored once (`sub_awards`), not on each subaward.
4. **Search is "find by words and industry, then rank by meaning", not a scan.** At the
   measured 19 µs a vector, a plain scan is about 80 ms for the 4,273 notice vectors and 18 s
   here. So a search first
   gathers candidates: descriptions that match the words (FTS5), and descriptions classed in
   the industries the words mean (the NAICS index from C1), capped at 5,000. Then it ranks
   those by closeness of meaning, about 100 ms. What this gives up: a description that shares
   no word stem with the search and sits outside those industries is not found. The old
   repo's own eval pointed the same way (words and meaning fused beat meaning alone).
   **Measured in step 3:** against comparing every description, a search finds 98% of the
   exact closest 10 for plain words and 95% for a pasted description, in 0.1 to 0.4 s.
5. **Vectors are one byte a dimension** (256 bytes each, 246 MB), in `graph.db`. Four bytes a
   dimension would be 983 MB. Ranking 5,000 candidates does not need the extra precision.
   **Measured in step 4:** the top 10 is 97% the same as with four bytes.
6. **The host's disk stays at 2 GB** (the owner, 2026-12-11: a bigger volume costs money).
   `graph.db` with vectors is 897 MB (640 MB plus 256 MB of vectors) and packs to 381 MB.
   The fetch (`scripts/pull-graph.sh`) writes nothing but the graph: the download is
   unpacked and its sha256 taken as it streams by, so no packed copy is kept. With room for
   two graphs the new one is swapped in at the end; without it (this host) the old one is
   removed first, and the graph's pages say "not loaded" for the minute the download takes.
   **Measured with the real file:** 896 MB on disk at the most, for a first fetch and for a
   replacement. The price of no spare room: a download that fails leaves no graph until a
   later start fetches one. Memory is fine: SQLite reads pages as it needs them.
7. **The slice stays the one already downloaded.** The files on disk hold awards from October
   2021 on that the old fetch script kept by size. That rule only chooses which rows are
   downloaded; nothing about the size is kept.

## Libraries

Nothing in this stage scrapes: SAM.gov, USAspending and the SBA publish files, and the fetch
scripts read those. If a page ever has to be read instead of a file, it goes through scream
(`docs/roadmap.md`, "Built on our own libraries").

## Not in this stage

- The open stream, the company link and entities. They start after this
  (`docs/prd/open-stream-and-company-link.md`, `docs/prd/entities.md`).
- The change feed, watches and trends (`docs/roadmap.md`, "Later").
