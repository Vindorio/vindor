# The open government-data stream and the company link

> **Carried over from vindor-atproto on 2026-12-11.** Still planned, not started. It was written
> for that repo's Kafka topics and Postgres views; here the same design sits on the SQLite event
> log (`docs/prd/finder-and-graph.md`), and it starts after that work. Ids like `atproto-74w` are
> from the old repo's task tracker.

**Status:** planned (written 2026-11-29) · **Epic:** `atproto-74w` (`.1`–`.6`) · **Roadmap:** `docs/roadmap.md`

## Why

Vindor already keeps every government record it fetches as an event in a log that is never
deleted, and rebuilds its pages from that log. Two things are missing before that is useful to
anyone else on the AT Protocol network:

- **Only Vindor can read the log.** The vectors are published (`/vectors/<kind>.jsonl`) and member
  posts are public records, but the government events themselves, the thing every view is built
  from, can't be followed from outside. Anyone who wants "tell me when a new subaward names this
  company" has to run the whole pipeline.
- **A member's tie to a company is only a claim.** The profile has a `uei` field
  (`lexicons/io/vindor/teaming/profile.json`, column `profiles.uei`). It becomes an `is` edge in
  `graph_edges` at confidence `claimed`, and `/company/<uei>` lists "Vindor members who say they
  are this company". Nothing checks the claim, so anyone can put themselves on any company's
  page, and where members are listed a member with fourteen awards looks the same as a member
  with none.

**Who it is for first: established firms.** They have a record in the award data, and they have
people who would follow a stream of it. The finder stays aimed at first-timers; this work gives
the companies those first-timers want to reach a reason to be here.

This is the first step toward Vindor as a way to watch government contracting: a change feed,
saved watches and trends come later and are built on the stream (see `docs/roadmap.md`).

## Part 1: the open stream

Anyone can open a WebSocket and receive the government-data events as they are appended, or
replay recent ones from a cursor.

- **Endpoint:** `GET /xrpc/io.vindor.gov.subscribeEvents`, described by a lexicon of type
  `subscription` in `lexicons/io/vindor/gov/subscribeEvents.json`. No sign-in.
- **What flows:** the events of four topics, unchanged: `gov.opportunity.v1`, `gov.subaward.v1`,
  `gov.award.v1`, `gov.mentor.v1`. Each is one envelope (`src/vindor/envelope.gleam`):

  ```json
  {"kind": "subaward", "source": "usaspending", "id": "…", "observed_at": "2026-11-29T23:37:02Z",
   "time_us": 1764459422123456, "payload": { … the source record … }}
  ```

  Member records (`at.record.v1`) are left out because Jetstream already carries them. The unused
  `gov.entity.v1` is left out too.
- **Frames: JSON text first.** The AT Protocol event-stream spec frames each message as two binary
  DAG-CBOR objects. Jetstream sends plain JSON instead, and that is what a person can follow with
  ten lines of script, so the stream starts that way. The repo has no CBOR code; spec framing is
  milestone 3, built only if someone needs it. The how-to page says plainly which one is served.
- **Cursor:** one integer, `time_us`, the time the event was appended in microseconds, as in
  Jetstream. On connect the server finds each partition's offset for that time and merges the
  twelve partitions in time order. Delivery is **at least once**: after a reconnect a follower may
  see a few events again, and the envelope's `id` makes that harmless (the newest version of an
  `id` wins, exactly as in Vindor's own views). This needs no new table.
- **Parameters:**
  - `cursor`: resume from this time. Without it the stream starts at "now".
  - `wantedKinds`: any of `opportunity`, `subaward`, `award`, `mentor`. Default: all four.
  - `wantedUeis`: up to 100 UEIs; only events naming one of them are sent. Uses the fields the
    views already decode (`src/vindor/views/who_subs.gleam`, `awards.gleam`, `mentors.gleam`):
    prime and sub and their parents, award recipient and its parent, mentor and protégé.
- **Limits:**
  - Replay reaches back 30 days (`VINDOR_STREAM_REPLAY_DAYS`). An older cursor gets an "outdated
    cursor" message and starts at the edge of the window.
  - Replay is throttled, and connections are capped per address and in total. A follower that
    can't keep up is disconnected and resumes from its cursor.
  - Full history is not served here. It stays what it is today: a rebuild from the public sources
    with the scripts in this repo.

**How it is built**

- The WebSocket handler sits in front of `wisp_mist.handler` in `src/vindor.gleam`
  (`mist.websocket`), because wisp handlers can't upgrade a connection.
- Each connection is its own process. It reads with `log.fetch` (`src/vindor/log.gleam`) and
  sleeps when it has caught up. It never touches Postgres.
- One new Kafka call: the offset for a time, next to `latest_offset` in
  `src/vindor_brod_ffi.erl`.
- Open connections and events sent are counters in `src/vindor/ops/health.gleam`, so they show on
  `/status` and in Grafana. Connects and disconnects are logged with the address's request id,
  never the query string.

## Part 2: the company link

> **Next (2026-12-03):** the link will point at the business's entity, a DID per business:
> see `docs/prd/entities.md`. The checks here (domain match, verification records) are
> in the `uei_did` library.

A member says which company they are; someone trusted confirms it; from then on the member
carries that company's record wherever they appear.

- **Two sides, like teaming.** The member's side already exists: the `uei` in their own
  `io.vindor.teaming.profile`. The other side is a new record, `io.vindor.company.verification`,
  written into the **verifier's own repo**:

  | Field | Meaning |
  |---|---|
  | `subject` | the member's DID |
  | `handle` | the member's handle when it was checked |
  | `uei` | the company |
  | `method` | `domain` or `manual` |
  | `evidence` | a short public note, such as "handle acme.com matches SAM.gov" |
  | `createdAt` | when |

  It is modelled on Bluesky's own `app.bsky.graph.verification`. Only both sides together count
  as verified. If the member changes their UEI or their handle, the pair no longer matches and
  the mark goes away until it is checked again.
- **Who can verify.** Anyone can write the record; each app decides whose records it trusts.
  Vindor trusts the DIDs listed in `VINDOR_VERIFIERS` (by default Vindor's own account). Another
  site can trust a different list and read the same records.
- **How a claim is checked.** A member's handle can be a web domain they control, and the network
  proves that. When that domain is the company's web address in SAM.gov's public entity record,
  the claim is good. A verifier signed in on the site sees the evidence beside the claim and a
  **Verify** button. The record is written through the write path sign-in already uses
  (`src/vindor/api/account.gleam`, `com.atproto.repo.createRecord`), so no new secret is stored.
  Anything the domain check can't settle is checked by hand and recorded as `manual`.
- **Where it shows.**
  - Beside a member wherever members are listed (the contract page, `searchPartners`, `/for-you`):
    a verified mark, the company's name, and one track-record line built from
    `companies.profile` (`src/vindor/companies.gleam`), such as "14 awards since 2022 at 3
    agencies". It links to `/company/<uei>`.
  - On `/company/<uei>` and in `io.vindor.gov.getCompany`: the company's verified members and
    their open teaming posts.
- **Unverified claims** show only beside the member, worded "says they are …". They come off the
  company's page, so nobody can attach themselves to another company's record. **This changes
  what the page does today:** it lists every claim (`src/vindor/api/pages.gleam`, the "Vindor
  members who say they are this company" group).
- **In the graph**, a verified pair turns the `is` edge in `graph_edges` from `claimed` to
  `confirmed` (`src/vindor/db.gleam`).

**How it is built**

- `io.vindor.company.*` is added to `jetstream.collections` (`src/vindor/jetstream.gleam`), so
  verification records arrive in `at.record.v1` like every other member record.
- A new table `company_verifications`, filled by the `teaming` view (`src/vindor/store.gleam`,
  decoders in `src/vindor/teaming.gleam`). A delete of the record removes the row.
- The SAM.gov lookup is one request per claim, cached. It needs a free SAM.gov public API key
  (`VINDOR_SAM_KEY`). Without the key the site still works: claims stay "says they are" until
  checked by hand.

## Rules

- **No money.** No price, rate or dollar-total field is added anywhere. The track-record line
  counts awards, agencies and years.
- **Nothing private is published.** The stream carries only public government records, with the
  phone and address columns already dropped at ingest.
- **The stream never slows the site:** its own processes, throttled replay, connection caps.
- **Logs** keep the rules in `docs/prd/observability.md`: no tokens, cookies, session ids or query
  strings. DIDs, handles and UEIs are public and may be logged.
- **Evidence is public.** A verification record is readable by anyone, so `evidence` holds only
  what could be printed on the page.

## Milestones

| # | Task | What |
|---|---|---|
| 1 | `atproto-74w.1` | Stream: lexicon, JSON endpoint, live tail and replay from a cursor, `wantedKinds`, limits |
| 2 | `atproto-74w.2` | Stream: `wantedUeis`, `/status` counters, how-to page `docs/stream.md`, an example follower script |
| 3 | `atproto-74w.3` | Stream: spec framing (DAG-CBOR). Decide after 1 and 2 |
| 4 | `atproto-74w.4` | Link: show a member's claimed company and its track-record line |
| 5 | `atproto-74w.5` | Link: the verification record, the Jetstream collection, the table, trusted verifiers, the Verify action |
| 6 | `atproto-74w.6` | Link: the SAM.gov web-address lookup for the domain check. In Vindor the business's own site is read with scream, and the check itself is `uei_did.check` (2026-12-11) |

Order: 1 then 2 then 3; 4 then 5 then 6. The two parts don't depend on each other.

**Depends on work elsewhere**

- `atproto-z9y.10` (load subawards into Railway): until then the public stream carries only
  opportunities.
- `atproto-1aa.1` (SAM.gov registration and API key): milestone 6 needs the key.
- `atproto-z9y.9` (rate limiting): the stream's caps should share its limiter if that lands first.

## Done when

- A stranger can follow the stream with the example script, stop it, and resume from the cursor
  without missing an event.
- `/status` shows who is connected and how much has been sent, and a slow follower can't hold up
  a page.
- A member with a company domain as their handle can be verified in one click, and their posts
  then show the company's record.
- A second site could show the same verified marks using only public records and its own list of
  trusted verifiers.

## Not in this work

- The change feed page, saved watches and alerts, trends, and "current as of" labels. Next PRD:
  `atproto-dto`. Decided already: watches are private and stored on Vindor.
- Serving full history over the stream, or publishing bulk snapshots of the topics.
- Verifying automatically with no person involved.
- A labeler. Verification records do the job with far less machinery.

## Open questions

- **A key for SAM.gov.** The README says government data needs no API keys. The lookup is one
  request per claim and optional, so the proposal is to allow it and say so in the README.
- **Is the field there?** SAM.gov's public entity record is believed to hold the company's web
  address (`entityURL`). Milestone 6 starts by confirming it in a live response. If it isn't
  there, verification is by hand until another public source is found.
- **Should a verified company's page be indexed?** `/company/<uei>` is `noindex` today.
- **Parents and subsidiaries.** Proposal: a verification covers exactly the UEI it names, and
  says nothing about the parent.
- **Members whose handle is not their domain** (most `bsky.social` handles). Proposal: the page
  tells them how to set a domain handle; until then they are checked by hand.
