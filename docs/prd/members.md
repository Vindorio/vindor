# Members sign in on Vindor and find each other

Status: all five steps are built and tested here (2026-12-11). Turning it on for the public site
(three variables and a deploy) waits for the owner, and so does the first sign-in with a real
account · Epic: `T371` · Roadmap:
`docs/roadmap.md`

> **2026-12-22 (`T478`):** on the public copy a profile lives in the visitor's browser
> (localStorage), not in `member_profiles`. The page sends it with `POST /api/matches`, which
> matches it and stores nothing, and with `POST /api/me/profile` to publish it. Saved profiles
> sync to an account later, once accounts move to Google Cloud. The owner's own copy still
> saves to the server, because alerts, Monitor and leads read that profile.

> **2026-12-12:** the owner decided members live on Vindor's own account server, rookery
> (`T374` to `T378`), with Vindor accounts only. Sign-in with accounts from other servers, and
> the Jetstream reader, are replaced in `T378`. What is described below is what runs until then.
>
> **2026-12-12, later:** `T378` is built on branch `t378-own-network` (`docs/prd/own-network.md`,
> "Result"). Members sign up and sign in on rookery's page; the reader's health check now counts
> answered pings on a quiet stream (step 5 below), and `make backfill` asks rookery.

This is stage B of the move from vindor-atproto. About a week.

## Why

Stage A gave this repo the protocol client: sign in, write a profile record, read records back
from Jetstream. But the app around it is still built for one person:

- The `profile` table has one row. Every account that signs in sees and edits the same profile.
- The public copy is read-only, and sign-in is off when read-only is on.
- Records from the network are stored in `records`, and nothing reads them. The checks in
  `vindor_core/atproto/teaming.gleam` are written but not called, and the client never asks for
  `/api/records`.
- Account and identity events (an account deactivated, a handle changed) are logged and then
  ignored.
- Nothing ever runs the replay that rebuilds `records` from the log.
- The members of the old site wrote their records before this repo was listening. Those events
  are only in the old Kafka topic `at.record.v1`.

The old repo had all of this working on Postgres. This stage brings it over on SQLite.

## Done when

1. Two different accounts sign in on the public site, and each sees and edits its own profile.
2. A profile published from one account shows up for the other as a partner, within a minute.
3. A member says "I'm going for this" on a notice, and the notice's public page lists them.
4. A member who deactivates their account, or deletes a record with any other AT Protocol tool,
   is gone from Vindor without anyone at Vindor doing anything.
5. `make replay` empties every table built from the network and rebuilds it from the log, and a
   test shows the result is the same.
6. The members of the old site are listed, without signing in again.

## Steps

1. **A profile per member, and sign-in on the public site.** `profile` is keyed by DID. A
   visitor who is not signed in gets the sample profile and cannot save. "Read-only" changes its
   meaning on the public copy: a write needs a signed-in member and touches only that member's
   rows. The host sets `VINDOR_SECRET_KEY` and `VINDOR_OAUTH_URL`.
   *Built 2026-12-11:* table `member_profiles`, `router.Viewer` (owner, member, visitor),
   `config.signin`, `vindor-server/test/members_test.gleam`. A member's only writes are saving and
   publishing their own profile, and only from this site's own pages. Pursuits stay the
   owner's: a member cannot track a notice yet.
2. **Read the records.** Fold `records` into typed tables: members, looking-for posts,
   interests, teams, memberships. Each collection goes through its check from `teaming.gleam`;
   a record that fails stays in `records` and out of the tables. Account events hide a member;
   identity events change the handle shown. Add `make replay` and its test. From the old repo:
   `views/teaming_board.gleam` and the teaming parts of `store.gleam`.
   *Built 2026-12-11:* `vindor/atproto/board.gleam` and its `net_*` tables, filled by
   `log.fold` after each change to `records`; `board.members` and `board.posts` leave out
   accounts that are not active; `make replay`; `GET /api/members`;
   `vindor-server/test/board_test.gleam`. A handle seen at sign-in is kept apart from the log
   (`signin_handles`) and survives a replay. When the tables or a check change, raise
   `board.version` and the next start replays the log by itself.
3. **"I'm going for this", and partners who are real.** A looking-for post is written to the
   member's repository from a notice. Partner matching and the partner search read the members
   table; the 12 made-up partners stay only as the sample for a fresh local copy. From the old
   repo: `match.gleam`, `api/search.gleam`, and the `lookingFor` writes in `api/account.gleam`.
   *Built 2026-12-11:* `vindor/matching/members.gleam` keeps the `partners` table in line with the
   board (each active member with a valid profile, with a vector); the made-up 12 are used
   only while there is no member, never beside real ones. `vindor/atproto/going.gleam`:
   `POST` and `DELETE /api/notices/:id/going` write and delete the member's `lookingFor`
   record (one per notice; a second post replaces the first), `GET /api/going` lists them.
   The match card shows who is going and has the button (`vindor-web/src/going.gleam`). A write
   made here shows at once (`log.wrote`), without waiting for Jetstream; it is not logged, so
   a replay drops it until Jetstream has delivered it. Seen in a browser signed in as a
   made-up member (`make browser-check`, 2026-12-11): post, change, take down, save a
   profile, publish it, sign out, at desktop and phone widths. That run found and fixed three
   things: the top bar hid Pursuits, Monitor and Stats behind the sign-in box and overlapped
   on a phone; Publish could not be tested, because it wrote straight to the member's server
   instead of through the stand-in the posts use (it now goes through `Pds.put`, with a
   test); and an error showed as raw JSON instead of its sentence. Not yet seen: the real
   round trip (Bluesky's sign-in page, a real repository, Jetstream), which needs a real
   account.
4. **Bring the old members over.** Export the old `at.record.v1` topic to a file and append it
   to `atproto_events` (the unique index makes a second import harmless). Then a backfill
   command asks each known account's own server for its current `io.vindor.teaming.*` records,
   so anything the log missed is caught and anything since deleted is dropped.
   *Built 2026-12-11:* `make backfill` (`vindor/atproto/backfill.gleam`) asks a relay which
   accounts have records of our types (`com.atproto.sync.listReposByCollection`), then each
   account's own server for them (`com.atproto.repo.listRecords`), and appends what is new,
   changed or gone to the log. It needs no list of accounts and no access to the old site.
   `make import-log FILE=…` (`vindor/atproto/old_log.gleam`) appends a file of older events,
   bare or in the old finder's envelope. Each logged event now says how it came (`via`:
   jetstream, import or backfill), and only Jetstream's own events move the reader's cursor.
   *Found the same day:* both public relays list no account with any `io.vindor.teaming.*`
   record. The old site left no member records on the network, so there is nobody to bring
   over, and the old `at.record.v1` topic need not be exported for this. Run `make backfill`
   on the public copy after it goes live, and again whenever the reader has been down.
5. **A public page per notice, and a reader that says when it is unwell.** The notice page
   lists the members going for it and is readable without JavaScript. A health check fails when
   the Jetstream reader is down or has been silent too long, and a watchdog restarts a reader
   that is connected but receiving nothing. Bring over the model2vec golden test, which pins
   the vectors to the reference implementation.
   *Built 2026-12-11:* `GET /notices/:id` (`vindor/notice_page.gleam`), plain HTML with every
   value escaped, linked from the match card. The reader writes down when it last heard the
   network (`jetstream_heard`); `/health` has a `jetstream` check that fails after 120 seconds
   of silence, and a watchdog in `jetstream_live.gleam` ends a connection that is open but
   silent so the supervisor reconnects. `vindor-server/test/model2vec_test.gleam` with its fixture
   and the script that makes it. Checked live: the reader connected, the check read "heard
   from Jetstream 9 s ago", and the watchdog left the healthy connection alone.

## Decisions to make before step 1

- **Jev on the public site.** Every match asks Jev, and Jev is billed. Until this is decided,
  members on the public copy get the rules stand-in, and Jev stays local.
  *Decided 2026-12-25: Jev decides on the public site too, for everyone, up to a daily limit
  (`VINDOR_JEV_DAILY`). Past the limit the rules decide until the next day.*
- **Hiding a member.** Whether Vindor keeps its own short list of accounts it will not show.
  The old repo had none.

## Not in this stage

- Notifications. The `listNotifications` lexicon was written in the old repo and never built.
- The company link and entities (`docs/prd/open-stream-and-company-link.md`,
  `docs/prd/entities.md`).
- Anything about prices. Not now, not later.
