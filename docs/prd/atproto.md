# vgj on the AT Protocol network

Status: M1 in progress (written 2026-12-11) · Epic: tsk `T369` (thread `vindor-rebuild`)

## Why

From the owner's handwritten notes (emailed 2026-12-11):

> vindor-gleam-jev contains UI, jev functionality and should allow access to atproto network.
> So atproto is just a client for the protocol. They get data for free.

The older repo, `~/github/vindor/atproto`, already speaks the protocol: OAuth sign-in, DID
resolution, a Jetstream reader and writes to a member's PDS. But it is tied to Kafka, Postgres and
the finder pages. New work happens here. This PRD moves the protocol client into vgj and leaves
the rest behind as history.

Background reading: Dan Abramov, "A Social Filesystem" (overreacted.io/a-social-filesystem). A
person's repo is the source of truth. An app's database is a cache of the slice of everyone's
repos it cares about, rebuilt from the Jetstream, and it can be thrown away and backfilled.

## The shape (from the notes)

```
[atproto network] ⇅ [NoSQL db]
[view] → [event log] ⇅ [NoSQL db]
         [event log] ⇅ [Jev + LLMs]        "daily check-in?"
```

How each box maps to vgj:

| Box | In vgj |
|---|---|
| atproto | `server/src/vindor/atproto/`: identity, OAuth + DPoP, sessions, PDS writes, Jetstream reader |
| NoSQL db | SQLite used as a document store: table `records`, one row per record, keyed by its `at://` URI, the record kept as JSON (decided 2026-12-11) |
| event log | table `atproto_events`: every Jetstream commit, append-only, never trimmed. `records` is folded from it and can be rebuilt by replaying it |
| view | the Lustre client |
| Jev + LLMs | a later milestone: a reader over the event log that asks Jev about what is new (the "daily check-in") |

## The BEAM processes

The notes ask "what are the processes?". After M1:

1. The Mist HTTP server (already there).
2. The daily refresh at 06:15 New York (already there, `vindor/refresh.gleam`).
3. The Jetstream reader (new). It runs under a supervisor that restarts it with backoff, resumes
   from its saved cursor, and writes socket → `atproto_events` → `records`. It starts only with
   `VINDOR_JETSTREAM=1`, so tests and the hosted site open no socket.

Later, a fourth: the event-log reader that hands new events to Jev.

## Decisions (owner, 2026-12-11)

1. Move the protocol client only. Kafka, Postgres, the finder pages, gov ingest and the old
   semantic search stay in the old repo. vgj has its own ingest, model2vec and search.
2. The old repo's uncommitted work was committed as is first (`d5adbcc` on `semantic-search`).
3. The NoSQL db is SQLite as a document store, not a new service.
4. Only the `io.vindor.teaming.*` record lexicons come over. The `gov` and `breakin` query
   lexicons stay behind with the Postgres views that answered them.

## M1: sign in, write a record, see it come back (T369)

- Port from the old repo, `vindor` → `vgj`, Postgres → SQLite:
  - `auth/identity.gleam` → `vindor/atproto/identity.gleam` (handle → DID → PDS)
  - `auth/oauth.gleam`, `dpop.gleam`, `vault.gleam`, `sessions.gleam` → `vindor/atproto/`
  - the `putRecord` / `createRecord` calls in `api/account.gleam` → `vindor/atproto/repo.gleam`
  - `jetstream.gleam` + `ingest/jetstream_live.gleam` → `vindor/atproto/jetstream.gleam`
  - `worker.gleam` → `vindor/atproto/worker.gleam`
  - `vindor_auth_ffi.erl` → `vindor_atproto_ffi.erl`
  - the lexicon decoders in `teaming.gleam`, checked on read
- New: `vindor/atproto/log.gleam` appends events, folds them into `records`, and replays.
- Routes: `/oauth/client-metadata.json`, `/oauth/login`, `/oauth/callback`, `/oauth/logout`,
  `/api/me`. OAuth sits outside `/api`, so read-only mode does not block the callback.
- Client: "Sign in with Bluesky" and the signed-in handle in the header.
- Done when: signed in locally, a `io.vindor.teaming.profile` record written through vgj comes
  back through Jetstream into `atproto_events` and `records`, and replay rebuilds `records`.

## Later (not on the board yet)

- **Jev reads the event log.** A daily check-in over new records and government events.
- **Businesses own their identity and the files for the contracts they want.** The notes ask
  whether connections are only for contact and awareness, or whether a business can take its
  identity with it. The old repo's `docs/prd/entities.md` (tsk `T306`, a `did:plc` per business
  that the business can claim) is the starting point. `T306` and `T170` (the open government-data
  stream) live in the old project; moving them here is the owner's call.
- **Public data only.** Collection stops at what is publicly available. Data that is scraped
  rather than published goes through an LLM (and maybe Jev) before it is stored.
- **The best, cheapest model for each step, chosen by our own evals.** Already `T366` and
  `docs/prd/model-evals.md`.
