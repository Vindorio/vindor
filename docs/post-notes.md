# Post notes: a fact sheet (not the post)

Written 2026-12-12. Each fact has its source after it. "Unverified" means no file or commit
says it. "Seen in a session" means it was observed on 2026-12-12 and is written nowhere else.
Repos: `vindor` = `~/github/vindor/vindor`, `rookery` = `~/github/_gleam/rookery`,
`old repo` = `~/github/vindor/atproto` (vindor-atproto).

## 1. What Vindor is

Vindor is a free finder for first-time government contractors: it shows the contracts a
newcomer has a real shot at, and gives them a way to team up for the rest (`docs/roadmap.md`,
"Where this is going" 1). Members own their records: what a business posts is a public record
in its own repository on rookery, the AT Protocol account server Vindor runs, and Vindor is one
reader of it (`docs/roadmap.md`, 2). Around that sits an open search over the contract graph:
who wins what, who subs it out, who mentors whom, with the vectors published so anyone can
rebuild it (`docs/roadmap.md`, 3). The reason for its own network: "A small government
contractor has no such account and should not need one" (`rookery docs/prd/pds.md`, "Why").

## 2. The arc, in dates

- 2026-11-14: the old repo starts as "Gleam + Redpanda Kappa pipeline on atproto", and switches
  to Kafka the same day (old repo `59fe683`, `cd89382`).
- 2026-11-27: the old repo has company and graph searches, a company page and published vectors
  (old repo `034282e`).
- 2026-12-08: this repo starts as a smaller second try, with the app built on ui_system and a
  read-only hosted copy (`f6187bd`, `702b1ff`, `ff66cdb`; `docs/roadmap.md`, "The move").
- 2026-12-11: the owner's handwritten notes, emailed that day, say the Gleam app "should allow
  access to atproto network. So atproto is just a client for the protocol"
  (`docs/prd/atproto.md`, "Why"; PRD commit `57b1478`).
- 2026-12-11: the old repo's uncommitted work is saved first (`d5adbcc`, named in
  `docs/prd/atproto.md`, decision 2; after the old repo's history clean-up the same work is
  `5457960` on its `semantic-search` branch).
- 2026-12-11: the protocol client moves in: OAuth sign-in, writes to a member's server,
  Jetstream into an event log (`74c6b99`), then "Sign in with Bluesky" in the top bar
  (`e0633b6`).
- 2026-12-11: the repo is renamed from vindor-gleam-jev ("vgj") to Vindor (`aca01f2`), gets
  Apache-2.0 (`22f3b87`), and the rest of the old repo moves in three stages the same day:
  members (`957cf33` to `592915e`), the finder (`aae7eb8` to `c61cc29`), the contract graph
  (`79772aa` to `9d75870`).
- 2026-12-11: the old repo's README says it is history (old repo `549da03`).
- 2026-12-12: the owner decides members live on Vindor's own account server, rookery, not on
  Bluesky accounts (`60a2ea7`; `rookery docs/prd/pds.md`, "Decisions").
- 2026-12-12: rookery goes from a project set-up to signed repositories, accounts, record
  streams and an OAuth provider in one day (rookery `6f3fc1b` to `b65cf11`, 21 commits).
- 2026-12-12: Vindor switches to rookery on local `main` (merge `70aca00`).

## 3. Decisions, and the reason for each

- **`did:plc` identities.** "Portable, so a business can leave and keep its identity"
  (`rookery docs/prd/pds.md`, "Decisions").
- **Vindor accounts only; "Sign in with Bluesky" goes.** A small government contractor has no
  Bluesky account and should not need one (`rookery docs/prd/pds.md`, "Why" and "Decisions";
  `docs/prd/own-network.md`).
- **Email and password.** Decided by the owner 2026-12-12 (`rookery docs/prd/pds.md`). The
  reason is not written in any file: unverified.
- **A standalone PDS first, then switch Vindor.** Decided by the owner 2026-12-12
  (`rookery docs/prd/pds.md`). The reason is not written in any file: unverified.
- **SQLite as the document store.** The notes drew a "NoSQL db"; it became a `records` table,
  one row per record, keyed by its `at://` URI, the record kept as JSON, "not a new service"
  (`docs/prd/atproto.md`, "The shape" and decision 3). The roadmap's wider rule: one server and
  SQLite files on one disk, no Kafka, no Postgres (`docs/roadmap.md`, "Little infrastructure").
- **An event log you can replay.** `atproto_events` is append-only; `records` is folded from it
  and can be thrown away and rebuilt (`docs/prd/atproto.md`; `docs/roadmap.md`, "Open and
  rebuildable"). Background reading named in the PRD: Dan Abramov, "A Social Filesystem".
- **Server-rendered pages.** The public pages are plain HTML with no script, so a search
  engine can crawl them and they work without JavaScript (`docs/prd/finder-and-graph.md`, C1
  "Done when" and step 3; `docs/prd/members.md`, step 5). The owner's answer that
  server-rendered is fine for the open data site is not written in a file: unverified.
- **waggle** (agent runs as BEAM processes, with an event log and replay) is planned for the
  model tiers, Jev's per-pursuit guidance and a daily check-in; its log is a SQLite table. Not
  for the Jetstream reader or the records fold (`docs/roadmap.md`, "Built on our own
  libraries").
- **scream** (polite fetching and HTML parsing) is planned for anything scraped rather than
  published; not for published CSV and JSON (`docs/roadmap.md`, same section). Neither package
  is a dependency yet (`6f707c6`).
- **One writer in rookery.** Every write goes through one process with the only writing SQLite
  connection, instead of leaning on SQLite's busy timeout (`rookery docs/prd/pds.md`, epic 3,
  "One writer").
- **One byte per vector dimension.** 246 MB instead of 983 MB, because ranking 5,000
  candidates does not need more precision (`docs/prd/finder-and-graph.md`, "Decided" 5).

## 4. What rookery does today

- **Signed repositories:** DAG-CBOR, CIDs, the Merkle search tree, signed commits, CAR export,
  all in one SQLite file (`rookery docs/prd/pds.md`, epic 1).
- **Accounts:** `did:plc` identities, handles, email and password (PBKDF2-SHA256, 600,000
  iterations), sessions, email check and password reset (`rookery docs/prd/pds.md`, epic 2).
- **Records and streams:** record writes and reads, sync endpoints, the standard firehose
  (`subscribeRepos`) and a Jetstream-shaped JSON stream that Vindor's own decoder parses
  unchanged (`rookery docs/prd/pds.md`, epic 3).
- **OAuth provider:** PAR, PKCE, DPoP-bound tokens, rotating refresh tokens, a plain HTML
  sign-in and consent page, scope checks on every write, rate limits (`rookery
  docs/prd/pds.md`, epic 4).
- **Tests:** 38 after epic 1, 117 after epic 3, 155 after epic 4 (`rookery docs/prd/pds.md`;
  `rookery README.md`). 156 after the sign-in fix (`2831bf9`; seen in a session, the README
  still says 155).
- **Outside check 1:** `atproto_repo` 0.1.0, a library by a different author, verifies every
  repository rookery builds after 1,000 random batches of writes and deletes, and matches
  rookery's DAG-CBOR bytes for 300 random values (`rookery docs/prd/pds.md`, epic 1 "Result").
- **Outside check 2:** Vindor's own `oauth.gleam`, `dpop.gleam` and `repo.gleam`, copied
  unchanged, sign in to rookery, write a profile and read it back (`rookery docs/prd/pds.md`,
  epic 4 "Result").
- **End to end:** `make browser-check` signs up a new account on rookery's page in a headless
  browser, publishes a profile and sees it come back through the stream; 26 steps
  (`docs/prd/own-network.md`, "Result").
- **Not checked yet:** a tool outside Erlang, such as Bluesky's `goat` (`rookery
  docs/prd/pds.md`, epic 1).

## 5. Bugs worth a story

- **Nobody could sign in from a real browser.** Rookery's sign-in page sent
  `Referrer-Policy: no-referrer`, so the browser posted its forms with `Origin: null`, and
  rookery's same-origin check refused them as "sent from another site". Rookery's own tests
  posted without an `Origin`, so they passed. The headless browser check in Vindor found it.
  The fix sends `same-origin` (rookery `2831bf9`; `docs/prd/own-network.md`, "Found on the
  way").
- **A record replaced inside one batch was left in the store.** The random test (1,000
  batches, checked by `atproto_repo` every hundredth) caught a record written and then replaced
  in the same batch staying in the store as stale blocks (rookery `289d03c`; the fix's comment
  in `src/rookery/repo.gleam`).
- **Past-due notices stayed listed.** A notice counted as open while a flag said so, and only
  the daily ingest cleared it, so a copy three days old listed 2,244 of 6,531 notices past
  their deadline. "Open" now has one definition: listed, and the deadline has not passed
  (`a076afe`; `docs/prd/finder-and-graph.md`, end of C1).
- Also found by looking at real pages: "small business" was wrong for large firms (56,684 of
  112,355 companies counted as small; now 53,322) (`docs/prd/finder-and-graph.md`, C1).

## 6. Numbers

- **The contract graph:** 858,609 awards, 998,193 subawards, 112,355 companies, 3,005 offices,
  1,944 mentor agreements, 960,074 description vectors (`docs/prd/finder-and-graph.md`, C2
  steps 2 and 3).
- **Its file:** 897 MB with vectors, 381 MB packed; no dollar columns (`docs/roadmap.md`;
  `docs/prd/finder-and-graph.md`, "Decided" 6).
- **Search accuracy:** plain-word searches find 98% of the exact closest 10; a pasted
  description finds 95%; a search takes 0.1 to 0.4 s (`docs/prd/finder-and-graph.md`, C2
  step 3).
- **One byte against four:** 97% of the top 10 is the same (`docs/prd/finder-and-graph.md`,
  C2 step 4).
- **Tests in Vindor:** server 257 and client 3 pass on the merged `main`, and
  `make browser-check` passes 26 of 26 (seen in a session on `70aca00`; the files give earlier
  counts).
- **Railway bill before:** about $41 a month, measured 2026-12-11 (`docs/roadmap.md`, "What
  it costs to run").
- **Memory against storage:** memory is 85% of the bill, at $10 a GB a month, so 100 MB held
  all month is $1; CPU is $20 a vCPU a month (`docs/roadmap.md`); a volume is $0.15 a GB a
  month (`docs/prd/own-network.md`, step 5).
- **Railway bill after:** about $27 after removing staging and Umami, about $17 once the old
  finder retires (`docs/roadmap.md`), about $6 after the cutover (`docs/prd/cutover.md`,
  phase 5). These are estimates, not bills.

## 7. Open questions

- **Govcon "knots", in the style of Tangled.** No file in either repo mentions knots:
  unverified, the owner's idea only.
- **What members would pay for.** No file discusses it. The one related open item: Jev is
  billed per match, and whether members on the public site get Jev is undecided
  (`docs/prd/members.md`, "Decisions to make").
- **The open data platform.** Epic `T379`, added 2026-12-12, after rookery; its scope is not
  written yet and its first step is the PRD. The parts that exist or are planned: the open
  stream, the published vectors, the Stats data (`docs/roadmap.md`, "Later").

## 8. What is not done yet

- Rookery is not hosted. Railway refused to create its service on 2026-12-12 because the
  workspace's trial had expired (seen in a session).
- vindor.io returned 502 on 2026-12-12 from 11:44 UTC: the Rails portal stopped after Railway
  restarted its Postgres (seen in a session; not fixed).
- Vindor's `main` is not pushed or deployed; the hosted copy runs the 2026-12-09 build
  (`docs/prd/finder-and-graph.md`, C1 note).
- The contract graph file is not shipped, and it has no place to download from yet
  (`docs/prd/cutover.md`, phase 3).
- No real `did:plc` identity in the public PLC directory yet, and no real email sending; emails
  go to a folder (`rookery docs/prd/pds.md`, "Rules" and epic 2).
- The vindor.io cutover is planned, not started, apart from the old-link routes; the terms and
  privacy pages are still needed (`docs/prd/cutover.md`).
- Going public is on hold (`docs/roadmap.md`, stage A).
- Rookery does not do moving an account away, images and files (blobs), lexicon checks on
  write, or being crawled by an outside relay (`rookery docs/prd/pds.md`, "Not in this
  work").
- Only one model tier has an eval so far (`docs/roadmap.md`, "Now").
- The old finder is still running, and the old repo is not archived (`docs/roadmap.md`,
  stage C2).
