# Roadmap

**Last updated:** 2026-12-27

The one page that says where Vindor is going and what is being worked on. Each piece of work has
a PRD in `docs/prd/`. Ids like `T370` are epics on the owner's task board.

## Where this is going

1. **A free finder for first-time contractors:** the contracts a newcomer has a real shot at, and
   a way to team up for the rest.
2. **Members who own their records, on Vindor's own network:** a business creates its account
   on rookery, the AT Protocol account server Vindor runs. What it posts is a public record in
   its own repository, which it can take elsewhere, and Vindor is one reader of it.
3. **Open search over the contract graph:** who wins what, who subs it out, who mentors whom,
   searched in plain words, with the vectors published so anyone can rebuild it.
4. **An open stream and a company link:** the government events published for anyone on the
   AT Protocol network to follow, and members tied to their company's record.
5. **A way to watch government contracting:** a feed of what changed, saved watches, and trends
   over time.

## The move from vindor-atproto

Vindor was first built as vindor-atproto (Gleam, Kafka, Postgres). This repo began as a smaller
second try and is now the only place new work happens. Everything worth keeping from the old repo
moves here in three stages. When stage C is done the old repo is archived.

| Stage | What | PRD | Epic | State |
|---|---|---|---|---|
| A | The protocol client: sign in, write a record, read it back | `docs/prd/atproto.md` | `T369` | Done 2026-12-22 (the real-account round trip moved to `T378`) |
| A | One repo, named Vindor, open source under Apache-2.0 | this page | `T370` | **Done, 2026-12-26** (owner): `Vindorio/vindor-gleam` (private) replaced the content of `Vindorio/vindor` (public), which is now the one repo. The 2026-12-11 hold was timing, not a reservation about the content. Stage B did not wait for it. Switched over 2026-12-27: until then both repos deployed to the same Fly app (`vindor-site`) and `vindor-gleam` was still where branches and PRs went. `vindor` now has every commit, it alone deploys (`vindor-gleam`'s Fly workflow is disabled), and local checkouts name it `origin`. Archiving `vindor-gleam` waits on the owner |
| B | Members sign in on the public site and find each other | `docs/prd/members.md` | `T371` | Done 2026-12-22. Built, all five steps (a profile per member; network records read into tables, with replay; "I'm going for this" posts, and partners who are real members; backfill from the network and import of an older log; a public page per notice, a reader health check and watchdog, the model2vec golden test). The relays list no account with Vindor records, so no old member needs bringing over. Works end to end; waits on sign-in being turned on for vindor.io |
| C1 | The first-timer finder runs here | `docs/prd/finder-and-graph.md` | `T372` | Done 2026-12-22. Built 2026-12-11 on local `main`, not deployed: first-timer scoring without prices; award notices (who won, no amounts) in the daily ingest; the `/find`, `/notices/<id>` and `/trades/<naics>` pages with robots.txt and sitemaps; post drafts and a count of which posted links bring members; the three public queries with CORS |
| C2 | The contract graph runs here, and the old repo retires | `docs/prd/finder-and-graph.md` | `T373` | Started 2026-12-11. All the code is done, on local `main`: the graph has its own file (`graph.db`, 897 MB with vectors, 381 MB packed, no dollar columns), built by `make graph` and `make graph-vectors` on the owner's computer and fetched by the host; the six `io.vindor.gov.*` queries, the company page and "who does this kind of work" on a notice read it; the vectors are published at `/vectors/` with a how-to (`docs/vectors.md`); the old site's addresses redirect. **Left, each on the owner's yes:** ship the graph file (it fits the 2 GB volume as it is; the volume does not grow), give this app an address (`vindor-site` answers only at its railway.app address; `find.vindor.io` has no DNS record), turn off the four old services, archive the old repo |

Not moving, ever: anything about prices, the Kafka and Postgres plumbing, the paid embedding
arm, the ArcadeDB trial, the Grafana setup.

What still moves lands in the three-package layout (`T404`, README "Layout"): pure rules and
anything the page reads go in `vindor-core`, the rest in `vindor-server`.

## Now

| Work | PRD | Epic | Left to do |
|---|---|---|---|
| Rookery: Vindor's own account server | `~/github/_gleam/rookery/docs/prd/pds.md` | `T374` to `T377` | Decided 2026-12-12: members live on Vindor's own network, not on accounts from Bluesky or other servers. Rookery is finished as a standalone server first. Released as rookery 0.2.0 (tagged 2026-12-23, not pushed yet) |
| Rookery works for any AT Protocol app | `docs/prd/rookery-atproto.md` (to move to `rookery/docs/prd/atproto.md`) | `T482` | Scoped 2026-12-22, updated 2026-12-25 for rookery 0.3's lexicon checker; in the backlog until the owner answers the open questions at the top of the PRD. Five milestones: identity and auth, lexicons, blobs and sync reads, a relay-crawlable firehose, a rookery account used end to end in a self-hosted Tangled stack |
| Stage A of the move | above | `T370` | `T369` is done; its last step (sign in with a Bluesky account) was replaced by `T378` |
| Procurement stats | `docs/prd/stats.md` | `T335` | `T319` and `T333` done 2026-12-22; `T335` in progress |
| Record types: a template, and every one of them finished | template in `CONTRIBUTING.md`, "Adding a record type" | `T498` | Built 2026-12-27, in review: five stacked PRs (#9, #10, #11, #14, #15) plus this docs one, merged by the owner in that order. Each `io.vindor.*` record type now has the five pieces the template names (lexicon, states on the board, write actions, read query, page), with a test per piece: `teaming.profile`, `lookingFor`, `interest`, `team`, `membership`, `alternatives.follow`, `build.link`, `build.update`. `build.join` was folded into `follow` with `intent: "build"`. Notifications (`listNotifications`) are a query over the board, not a record. Nothing is usable by real members until sign-in is turned on for vindor.io |
| The page looks like the ui_system playground | none (plan in the epic) | `T463` | Decided 2026-12-21: a left sidebar replaces the top tabs (Stats' own tabs too), always the light theme, and every screen gets the playground's page header and panels. The `/find` pages followed in `T471`, done 2026-12-22. `T463` done 2026-12-22 |
| Each model tier chosen by an eval | `docs/prd/model-evals.md` | `T366` | The name match (`docs/eval-report.md`) and, on 2026-12-22, the route and notice evals (`docs/eval-report-tasks.md`, 56 and 57 rows) have run for every local contender. None reaches 95%: Jev is best (79% of routes, 93% of notice answers) but never picks prime. The optional tier 3 contender (Claude Haiku 5.5) is built, with a cost estimate before any call (`docs/estimates/tier3-hosted-llm.md`, 2026-12-22): no-go for now, since even a perfect tier 3 leaves E4 under 95%; run if that ever changes. Gemma 4 E2B and Qwen3.5 4B on E1: done 2026-12-25, `docs/local-model-server.md` — `make model-server-pull`/`model-server-health`, and `vindor/matching/local_model` as the stable interface for a tier engine to wrap. Both wired into the tier engine as tier 2 (`vindor/matching/local_tier`) and run through it by `make eval-local` on 2026-12-25 (`docs/eval-report-local.md`): neither clears the 0.80 threshold (final accuracy 77.5% and 71.5%, the bar is 95%), so tier 2 stays empty |

## Next

| Work | PRD | Epic | Notes |
|---|---|---|---|
| Stage C2 | above | `T373` | Stage B (`T371`) and C1 (`T372`) are done |
| Vindor runs on its own network | `docs/prd/own-network.md` | `T378` | Done 2026-12-22. Steps 1 to 4 built on branch `t378-own-network` (2026-12-12), not merged: sign up and sign in on rookery, other servers refused, the reader follows rookery's stream and pings it, `make backfill` asks rookery, `make dev`, and `make browser-check` signs up a real account on a local rookery. Two rookery fixes found (`Origin: null` on its forms, `prompt=create`). Hosting rookery: a GCP free-tier e2-micro, about $3.65 a month for its public IPv4 address (the VM is free); runbook `docs/hosting/rookery-gcp.md` and `deploy/rookery/`, written 2026-12-22, on the owner's yes |
| vindor.io moves to Vindor and rookery | `docs/prd/cutover.md` | `T380` | After `T378`. The owner decided 2026-12-12: portal accounts close without email, Vindor answers old unsubscribe links, all outreach stops, the portal runs 14 more days then goes. Every production step on the owner's yes. Since 2026-12-22 vindor.io runs on Fly and deploys from GitHub Actions on `main` (`.github/workflows/fly-deploy.yml`). Runbook for rookery on a GCP e2-micro written 2026-12-22 (`docs/hosting/rookery-gcp.md`); the VM, DNS and Resend steps are the owner's. Bill afterwards about $6 a month for Vindor on Fly plus about $3.65 for rookery's IPv4 address |
| Jev guides each pursuit stage | `docs/prd/pursuit.md` | `T338` | In review (2026-12-22): seven narrow questions about the notice, a checklist and next step per stage, each pursuit a waggle log, `make eval-guide`. Rules score 18 of 23 draft labels; Jev not asked yet (about 0.04 cents for the eval) |
| Notices from Tango, and who holds the work now | `docs/prd/pursuit.md` | `T339` | Needs a Tango key |
| Notifications follow your pursuits | `docs/prd/pursuit.md` | `T340` | In-app news for followers of open alternatives (`T470`) merged into `main` via PR #5. Timer and stage-aware reminders built 2026-12-25 (review): the owner's alert runs in the server's own daily refresh when `VINDOR_DAILY_ALERT=1` (never on a read-only copy), each reminder names the pursuit's stage and its next step. Email when a tracked notice is amended waits on notice history (`docs/prd/notice-qa.md`, `T487`). Watch on any notice or company, an in-app inbox, and email to members are proposed, not built, in `docs/prd/notifications.md`, waiting on the owner's picks |

## Later

Each gets its PRD read again, or written, before work starts.

| Work | PRD | Epic | What is already decided |
|---|---|---|---|
| The open data platform | `docs/prd/open-data-platform.md` (draft, rewritten 2026-12-25 against `docs/prd/open-data-platform-inventory.md`, for the owner's review) | `T379` | Added by the owner 2026-12-12, to run after rookery. Proposed: a `/data` catalog (schema.org and DCAT-US), every table the site reads as paged JSON lines the way `/vectors/` works, freshness targets per dataset, and a government event log so notice versions stop being lost. Data ranked with the contract graph first and SAM.gov last. Five milestones, created as epics when the owner approves: M1 catalog, M2 downloads, M3 event log (any time; unblocks `T170`, `T487`, `T340`'s amendment email), M4 API keys and MCP, M5 knowledge base. Waits on the owner: prices (the PRD assumes the rule holds; options in `docs/prd/open-data-pricing-decision.md`), the licence (CC0 proposed), and whether a stranger can rebuild while the repo is private (`T370`) |
| Open alternatives: vendors with a cited record of failure, paired with open-source replacements | `docs/prd/open-alternatives.md` | `T466` → `T464` → `T467` → `T468` (WCBT); `T465` → `T469` → `T470` (Vindor) | Approved 2026-12-21; T466, T464, T467 built on branches (not pushed); T465, T469, T470 done 2026-12-22, merged into `main`; T470's alerts are now a step on `T340`; T468 waits for the owner's three picks. Entries live in the public We Could've Built That repo, edited by pull request; Vindor adds rebid dates, Follow and Team up. Tagged `#opendata`, so it feeds `T379`. No prices. The nav link and `/alternatives` route are hidden (step on `T282`) until `T468` ships real entries: the page was empty and confusing to visitors |
| Build: the open version of government software that failed; links and updates as records in the builder's own account | `docs/prd/build.md` | `T491` | Built end to end 2026-12-27 (`T498`, PR #10): `/build` and `/build/<slug>` over WCBT's six entries; "I'm building this" is an `io.vindor.alternatives.follow` record with `intent: "build"` (the `build.join` lexicon is gone); `io.vindor.build.link`/`update` in the member's repository, read back off rookery's stream; a browser-check step for the pages. Sign-in scope widened: earlier sign-ins must sign in again to write. Waits on sign-in being turned on for vindor.io. No prices |
| Contracts the public could build in the open: a ranked list of live software contracts, linked with We Could've Built That | `docs/prd/open-candidates.md` | `T472` → `T473` → `T474`; `T475`, `T476` after `T473` | Written 2026-12-22. 47,216 live software awards; ranked by plain signals (custom work, one way in, same company 8+ years, rebid in 6–18 months, shared need, cited record). Jev reads each candidate only after a 50-award hand check and the owner's yes (about $0.24). No prices, no blame. Built 2026-12-22 on branch `open-candidates` (not pushed): `T472`, `T473`, `T474`, `T476` and `T475` step a; `T475` step b (the billed Jev run) waits for the hand check and the owner's yes. Signal 5 needs `make graph-neighbours` on graph.db first. First state/local source: SF software contracts (DataSF `cqi5-hm2d`) |
| Matches keeps your profile in your browser | `docs/prd/members.md` (2026-12-22 note) | `T478` | Decided 2026-12-22: on vindor.io the profile lives in localStorage and goes with each match request; the server stores nothing about the person. Account sync waits for Google Cloud. Server and page steps built 2026-12-22 (not pushed) |
| Open government-data stream and company link | `docs/prd/open-stream-and-company-link.md` | `T170` | After stage C. The stream is built on the event log |
| Rookery 0.3: a bid is atproto records | `~/github/_gleam/rookery/docs/prd/bid-records.md` | `T483` | Built 2026-12-23 and tagged rookery 0.3.0 (not pushed yet); the post's atproto list now matches it (committed, not pushed). Decided 2026-12-23, from the post "We could've built that": company, past performance, key people, certifications, solicitation requirements and a bid package of strongRefs as `io.vindor.bid.*` lexicons bundled in rookery, checked on write, and `checkBid` names missing pieces. No price, rate, cost or technical-approach fields. Runs before `T482`, which no longer holds checking on write. Rookery 0.2.0 is the release cut first |
| Sign-up starts with your own account | `docs/prd/onboarding.md` | `T484` | Done 2026-12-24, merged into `main` (PR #2); the deploy to vindor.io has not gone out yet. Decided 2026-12-23, following Tangled and the atproto Identity guide: signed out, the main button is "Create your company's account"; a first sign-in lands on `/welcome` (handle, Account ID = the DID, "This is not your UEI"), then `/welcome/company` saves `io.vindor.bid.company/self` with the UEI checked and shows its at:// address. Rookery 0.3.1 (tagged, not pushed) groups the consent lines and asks for the six bid record types by full name. Built: M1 welcome card, M2 company step, browser check |
| vindor.io opens on an overview page | `docs/prd/landing.md` | `T485` | Built on branch `t485-landing` 2026-12-24, tests and browser check passing; not merged or deployed yet. Decided 2026-12-24: `/` is a server-rendered overview page in the style of the old portal's landing page, rewritten for Vindor now; Matches moves to `/matches`; a signed-in visitor at `/` goes to `/matches`; full width with its own top bar; the showcase is a real notice from today's file. The account buttons show only where sign-in is on (off on vindor.io today). No prices. `T496` is redesigning this page on the atproto.com structure (hero, live band, feature grid), replacing it outright |
| Docs that explain Vindor | `vindor-server/priv/docs/` | `T497` | Built 2026-12-26. Decided 2026-12-26: about 20 server-rendered pages from Markdown at `/docs/<slug>` (mork), written like a PRD: they describe Vindor as it is meant to work, and every page and differing section carries a Live, Being built or Planned tag. Replaces the app's single docs page; `/docs/tests` stays in the app. Every reader: businesses, developers, agencies and the public, apps on the protocol |
| Entities: a DID for every business | `docs/prd/entities.md` | `T306` | After the company link. The business can claim its record |
| Member Q&A and amendment diffs on a notice | `docs/prd/notice-qa.md` | `T487` | Gap analysis from a tour of `/notices/:id` against Tangled's ticket/patch shapes, 2026-12-24. Filed as a gap, not built: "Q&A with the CO" is really member-to-member discussion (SAM.gov has no CO API), plus an amendment history view that needs the notice pull-script to stop discarding every version but the latest. Waits on the owner's picks: `io.vindor.teaming.question`/`answer` lexicons, and whether the diff work happens before or after `T373` settles how notices are stored |
| Reactive documentation engine (assumed a separate project, not part of Vindor) | `docs/prd/reactive-doc-engine.md` (draft 2026-12-25, for the owner's review); survey `docs/research/reactive-doc-engine-prior-art.md` | none yet | Proposed, not decided: tutorial pages with Python cells run by Pyodide in the reader's browser, a dependency graph in page order, and a BKT learner model that picks explanation variants. Gleam core on both targets, Lustre page, data kept on the reader's device, static hosting only. Four milestones (core, kernel, page, authoring). Waits on the owner: where the repo lives, and whether it is a Vindor feature (the PRD's Q1 and Q2). A prototype of the execution/reactivity half (kanban `t_8c6042ff`, 2026-12-25) landed as `rde_core/` in this repo — pure Gleam, both targets, tests passing — as a placeholder location pending Q1; a mocked learner-model interface stands in for the module another worker is building. See `rde_core/README.md`, "NOTES", for every deviation from the PRD |
| Jev reads the event log | `docs/prd/atproto.md`, "Later" | none | A daily check-in over what is new |
| Change feed and private watches | none | none | Built on the open stream. Watches are private and stored on Vindor |
| Trends | none | none | Counts over time per prime, office, industry or set-aside |

Dropped 2026-12-22: `T312`, `T313`, `T314` (a paid daily alert; email alerts live on in `T311` and `T340`), `T341` (paid sign-in), `T342` (California bids for the owner's own contracts), `T343` (lead board), `T344` (cold outreach), `T365` (the same cutover as `T380`).

## What it costs to run

Measured on Railway, 2026-12-11. Memory is 85% of the bill: 100 MB held all month is $1
(memory $10 a GB a month, CPU $20 a vCPU a month; those rates reproduce the bill for
1 to 12 December to within 3 cents).

| What | Services | A month | Requests in 30 days | Decision (the owner, 2026-12-11) |
|---|---|---|---|---|
| Rails portal at vindor.io | `vindor`, `Postgres`, `Redis` | $13.70 | 104,618 | Keep exactly as is |
| Old finder (vindor-atproto) | `finder`, `finder-kafka`, `finder-postgres`, `finder-refresh` | $10.00 | 38 | Leave running until this app takes over; goes with the last step of `T373` |
| Staging copy of the portal | `vindor` and `Postgres` in `staging` | $9.20 | 22 | Delete |
| Umami analytics | `umami`, `Postgres-yZZr`, `Valkey` | $4.50 | 16,737 | Remove |
| This app | `vindor-site`, 2 GB volume | $2.70 | 839 | Stays; the volume does not grow |
| Outreach sender | `sam-outreach-sender` | $0.90 | no address | Stays |
| **Total** | | **about $41** | | **about $27 after the two removals, about $17 once the old finder retires** |

Rules that follow from it:

- Stay inside what is already paid for. A new paid resource is proposed with its price a
  month, in dollars, in the same sentence.
- Measure `vindor-site`'s memory for a day after anything large ships (the contract graph
  first): a file the server reads can count as memory.
- No service is put to sleep when idle: the portal's job queue polls its database and this
  app holds a Jetstream connection, so neither would sleep.

## Built on our own libraries

Four Gleam packages by the same author, all Apache-2.0. A package is added to `gleam.toml` with
the first epic that calls it, not before.

| Package | What it is | Where Vindor uses it | State |
|---|---|---|---|
| ui_system | Lustre components | The whole client (`vindor-web/vendor/ui_system`) | In use |
| waggle | Agent runs as BEAM processes: a pure `apply`, an event log, replay, `race`, `gather` | The model tiers (`T366`): tier 1, 2 and 3 are a `race` that keeps the first answer that is sure enough. A log per pursuit for Jev's guidance (`T338`, in review: `fold` and `state_at` over `pursuit_events`). A run per member for the daily check-in over the event log. `gather` for the lead board's Jev calls | In use (`T338`) |
| scream | Polite fetching, HTML and XML parsing, CSS selectors, page to Markdown | State and local bids (proven in the `sled-spike` branch; `T342` dropped 2026-12-22). The company link's domain check (`T170`). Any page that is scraped rather than published | Planned |
| uei_did | Checks that a business controls its record | The company link and entities (`T170`, `T306`) | Planned |

- **waggle's log is a SQLite table.** A waggle log is any pair of read and write functions, so
  runs keep their events in the same database as everything else. No log files.
- **waggle is not for** the Jetstream reader (a supervised socket) or the fold from
  `atproto_events` to `records` (already a fold with replay over one table).
- **scream is not for** the SAM.gov file, USAspending or data.texas.gov. Those are published
  CSV and JSON.

## Decisions that hold

- **Pages can be checked in a browser without an account** (2026-12-11).
  `make browser-check` walks the site headless, signed out and as a made-up member, at a
  desktop and a phone width (README, "Testing in a browser"). The real sign-in round trip
  still needs a real account.
- **No pricing.** Vindor is where companies meet and build a record. No price, rate or
  subcontracting-limit fields or features, public or private.
- **Public by default.** Everything a member posts is a public record in their own repository.
  The one planned exception is watches, which are private and stored on Vindor, because a watch
  list shows who a company is chasing.
- **Public data only.** Collection stops at what is published. Anything scraped rather than
  published goes through a model before it is stored.
- **Open and rebuildable.** Open models only, published vectors and recipes, public government
  data fetched by scripts in this repo. The records table can be thrown away and rebuilt from
  the event log, and the event log from the network.
- **Little infrastructure.** One server and SQLite files on one disk. The event log is a table,
  append-only. No Kafka, no Postgres. A paid service only when a measured need says so.
- **Every record is checked when it is read.** Anyone can write into Vindor's record types, so
  nothing from the network is trusted until it has passed its check.
- **IDs, not names.** The graph joins on UEI, PIID and award key.
- **A model's answer is never shown as a computed number.** It is a suggestion, or a figure
  marked as a model reading (`docs/prd/stats.md`).
