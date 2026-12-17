# Vindor on the AT Protocol network

Status: M1 has one step left, the sign-in round trip with a real account (written 2026-12-11,
updated 2026-12-11) · Epic: `T369` · What comes after: `docs/roadmap.md`

> **2026-12-12:** the owner decided members live on Vindor's own account server, rookery
> (`T374` to `T378`), with Vindor accounts only. Sign-in with accounts from other servers, and
> the Jetstream reader, are replaced in `T378`. What is described below is what runs until then.
>
> **2026-12-12, later:** `T378` is built on branch `t378-own-network` (`docs/prd/own-network.md`,
> "Result"): sign-in and sign-up start at rookery and accounts from other servers are refused,
> the reader follows rookery's stream (`VINDOR_STREAM_URL`) and `make backfill` asks rookery.
> The sign-in round trip with a real account is done against a local rookery by
> `make browser-check`.

## Why

From the owner's handwritten notes (emailed 2026-12-11):

> vindor-gleam-jev contains UI, jev functionality and should allow access to atproto network.
> So atproto is just a client for the protocol. They get data for free.

(vindor-gleam-jev was this repo's name until 2026-12-11.)

The earlier repo, vindor-atproto, already speaks the protocol: OAuth sign-in, DID
resolution, a Jetstream reader and writes to a member's PDS. But it is tied to Kafka, Postgres and
the finder pages. New work happens here. This PRD moves the protocol client into this repo. The rest follows in
two more stages (`docs/prd/members.md`, `docs/prd/finder-and-graph.md`).

Background reading: Dan Abramov, "A Social Filesystem" (overreacted.io/a-social-filesystem). A
person's repo is the source of truth. An app's database is a cache of the slice of everyone's
repos it cares about, rebuilt from the Jetstream, and it can be thrown away and backfilled.

## The shape (from the notes)

```
[atproto network] ⇅ [NoSQL db]
[view] → [event log] ⇅ [NoSQL db]
         [event log] ⇅ [Jev + LLMs]        "daily check-in?"
```

How each box maps to this repo:

| Box | Here |
|---|---|
| atproto | `vindor-server/src/vindor/atproto/`: identity, OAuth + DPoP, sessions, PDS writes, Jetstream reader |
| NoSQL db | SQLite used as a document store: table `records`, one row per record, keyed by its `at://` URI, the record kept as JSON (decided 2026-12-11) |
| event log | table `atproto_events`: every Jetstream commit, append-only, never trimmed. `records` is folded from it and can be rebuilt by replaying it |
| view | the Lustre client |
| Jev + LLMs | a later milestone: a reader over the event log that asks Jev about what is new (the "daily check-in") |

## The BEAM processes

The notes ask "what are the processes?". After M1:

1. The Mist HTTP server (already there).
2. The daily refresh at 06:15 New York (already there, `vindor/ops/refresh.gleam`).
3. The Jetstream reader (new). It runs under a supervisor that restarts it with backoff, resumes
   from its saved cursor, and writes socket → `atproto_events` → `records`. It starts only with
   `VINDOR_JETSTREAM=1`, so tests and the hosted site open no socket.

Later, a fourth: the event-log reader that hands new events to Jev.

## Decisions (owner, 2026-12-11)

1. The protocol client moves first (this PRD). Changed the same day: the whole of
   vindor-atproto moves, in three stages. A: finish this, rename the repo to Vindor, open-source
   it (`T370`). B: members (`T371`, `docs/prd/members.md`). C: the finder and the contract graph
   (`T372`, `T373`, `docs/prd/finder-and-graph.md`). Kafka and Postgres do not come: SQLite and
   the event log take their place. Nothing about prices comes either.
2. The old repo's uncommitted work was committed as is first (`d5adbcc` on `semantic-search`).
3. The NoSQL db is SQLite as a document store, not a new service.
4. The `io.vindor.teaming.*` record lexicons came over in M1. The `gov` and `breakin` query
   lexicons come in stage C, with the SQLite tables that will answer them.

## M1: sign in, write a record, see it come back (T369)

- Port from the old repo, Postgres → SQLite:
  - `auth/identity.gleam` → `vindor/atproto/identity.gleam` (handle → DID → PDS)
  - `auth/oauth.gleam`, `dpop.gleam`, `vault.gleam`, `sessions.gleam` → `vindor/atproto/`
  - the `putRecord` / `createRecord` calls in `api/account.gleam` → `vindor/atproto/repo.gleam`
  - `jetstream.gleam` + `ingest/jetstream_live.gleam` → `vindor_core/atproto/jetstream.gleam`
  - `worker.gleam` → `vindor/atproto/worker.gleam`
  - `vindor_auth_ffi.erl` → `vindor_atproto_ffi.erl`
  - the lexicon decoders in `teaming.gleam`, checked on read
- New: `vindor/atproto/log.gleam` appends events, folds them into `records`, and replays.
- Routes: `/oauth/client-metadata.json`, `/oauth/login`, `/oauth/callback`, `/oauth/logout`,
  `/api/me`. OAuth sits outside `/api`, so read-only mode does not block the callback.
- Client: "Sign in with Bluesky" and the signed-in handle in the header.
- Done when: signed in locally, a `io.vindor.teaming.profile` record written through Vindor comes
  back through Jetstream into `atproto_events` and `records`, and replay rebuilds `records`.

## Later (not on the board yet)

- **Jev reads the event log.** A daily check-in over new records and government events. Built
  as one waggle run per member (decided 2026-12-11): new rows in `atproto_events` are appended
  to the run, Jev is asked in a process of its own, and the run's log is a SQLite table.
- **Businesses own their identity and the files for the contracts they want.** The notes ask
  whether connections are only for contact and awareness, or whether a business can take its
  identity with it. `docs/prd/entities.md` (`T306`, a `did:plc` per business that the business can claim) is
  the starting point, with `docs/prd/open-stream-and-company-link.md` (`T170`). Both PRDs were
  carried over from the old repo and wait until stage C is done.
- **Public data only.** Collection stops at what is publicly available. Data that is scraped
  rather than published is fetched with scream (it names itself, waits between requests and
  reads robots.txt) and goes through an LLM (and maybe Jev) before it is stored.
- **The best, cheapest model for each step, chosen by our own evals.** Already `T366` and
  `docs/prd/model-evals.md`.
