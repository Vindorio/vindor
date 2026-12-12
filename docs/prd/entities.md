# Entities: a DID for every business

> **Carried over from vindor-atproto on 2026-12-11.** Still planned, not started. It was written
> for that repo's Kafka topics and Postgres views; here the same design sits on the SQLite event
> log (`docs/prd/finder-and-graph.md`), and it starts after that work. Ids like `atproto-74w` are
> from the old repo's task tracker.

**Status:** planned (written 2026-12-03) · **Epic:** tsk `T306` (thread `vindor-atproto`, after
`T170`) · **Roadmap:** `docs/roadmap.md`

## Why

The company link (`docs/prd/open-stream-and-company-link.md`, part 2) ties a *person* to a UEI.
That only covers people who are already on the network. Few businesses use a domain handle on
Bluesky, and the small contractors Vindor is for mostly aren't on Bluesky at all.

But the businesses exist whether or not anyone has signed up. They have a SAM.gov record and an
award history, or none. Vindor's network should be made of them.

So Vindor keeps **entities**. An entity is a stand-in for a real business. It says "this
business exists, and here is its record", not "someone is here". **Accounts are for people,
entities are for businesses.** People keep signing in with their own atproto accounts and point
at entities. A business can claim its entity later, and only then does it speak for itself.

Each entity is an atproto repo with its own `did:plc`, on a small PDS that Vindor builds for this.
Using a standard DID and repo means anyone can resolve an entity, read it and build on it with
ordinary atproto tools, while the network stays Vindor's own and not part of Bluesky.

## The design

**An entity.**
- One `did:plc` per business, keyed by its UEI.
- **Created on demand, never in bulk.** An entity is made the first time a member claims that
  UEI, a record points at it, or a page needs it: `vindor entity ensure <uei>`. It is idempotent,
  recorded in a table `entities (uei, did, state, created_at)` with state `unclaimed` or
  `claimed`.
- The entity's repo is **its own voice**. While unclaimed it holds one record,
  `io.vindor.entity.profile` (key `literal:self`): legal name, UEI, CAGE, web address, NAICS
  codes, state, and `claimed: false`. After a claim the business writes its own records there.

**The registry: what public data says about entities.**
- One Vindor account on the same PDS (proposed handle `registry.vindor.io`) holds records whose
  `subject` is an entity's DID:
  - `io.vindor.registry.entity` `{subject, uei}`: the authoritative UEI ↔ DID index.
  - `io.vindor.registry.award` `{subject, role, awardKey, piid, agency, office, naics, date,
    counterparty}`. `role` is prime, sub, mentor or protégé, and `counterparty` is the other
    entity's DID when there is one. **No amounts.**
  - `io.vindor.registry.summary` `{subject, awards, agencies, firstYear, lastYear}`. Zero awards
    is a real answer: "no federal award yet" is what a first-timer looks like.
- Filled when an entity is created (its history so far), then kept current by a consumer of the
  existing Kafka topics. It reuses the folds in `src/vindor/views/` (`who_subs`, `awards`,
  `mentors`).
- A claim never touches the registry, because its records point at the DID, and the DID doesn't
  change.

**Looking an entity up.**
- `GET /xrpc/io.vindor.entity.resolveUei?uei=<UEI>` returns the DID, read from the registry.
- Proposed handle for each entity: `<uei, lowercased>.e.vindor.io`, so standard handle resolution
  also works. The domain is an open question.

**The entity PDS (Gleam).**
- Much smaller than a full PDS: every record is written by the server, and there are no logins.
- It does:
  - PLC genesis operations;
  - a signed repo (DAG-CBOR, CIDs, TIDs, the MST, commit signatures);
  - `com.atproto.repo.getRecord`, `listRecords` and `describeRepo`;
  - `com.atproto.sync.getRepo` (CAR) and `com.atproto.sync.subscribeRepos`.
- Its records are signed by the PDS's key, so a record means "Vindor states this, from public
  data". Signing can reuse the P-256 / ES256 code in `src/vindor_auth_ffi.erl`.
- It does not ask Bluesky's relay to crawl it. Vindor's own consumer reads `subscribeRepos`.
- **Evaluate before writing.** Look at the Hex package `atproto_repo` (DAG-CBOR, CIDs, CAR, MST
  walks, commit signatures; it may only verify, not build) and mokkenstorm's `gleam-atproto`
  packages on tangled. Write only what's missing, as standalone libraries like `scream` and
  `uei_did`.

**Members point at entities.**
- `io.vindor.teaming.profile` gets a `company` field (an entity DID) next to `uei`. Teams and
  memberships reference entity DIDs. `uei` stays for older records.
- `/company/<uei>` and `io.vindor.gov.getCompany` show the entity, whether it is claimed, and its
  registry history.

**Claiming.**
1. The business proves it controls the record. The automatic check is `uei_did.check`:
   the claimant's handle is the domain of the business's SAM.gov web address. Anything else is checked by hand.
2. A PLC operation adds the business's own rotation key above Vindor's, so the business has the
   final say over the DID.
3. The business moves the entity to its own PDS with standard account migration. The DID
   stays the same, so every record that points at it still works.
4. Vindor stops writing to that repo. The registry keeps describing the entity from public data.
5. The business can then confirm its people with a roster record in its own repo. A member's
   claim plus the business's roster is the two-sided link, the same handshake as teaming.

## Rules

- **No money.** No price, rate, amount or dollar-total field in any entity or registry record.
  Counts, agencies and years only.
- **Public data only.** Only what SAM.gov and USAspending publish, with phone and address
  columns dropped as they already are at ingest.
- **An unclaimed entity never speaks for the business.** It holds the seed profile and nothing
  else, and says it is unclaimed wherever it is shown.
- **Logs** follow `docs/prd/observability.md`. DIDs, handles and UEIs are public and may be
  logged. The PDS signing key and the rotation keys never are.

## Milestones

| # | What |
|---|---|
| 1 | Spike: create one entity for a real UEI, serve its profile record, resolve it from outside |
| 2 | Entity PDS: signed repo, read endpoints, `getRepo`, `subscribeRepos` |
| 3 | `entity ensure`, the registry repo with backfill and consumer, `resolveUei` |
| 4 | Members point at entity DIDs; pages and `getCompany` show entities |
| 5 | Claim and migration with `uei_did`, plus the manual path |
| 6 | Rosters: the business's side of the link |

## Done when

- Any UEI Vindor has seen turns into a DID with one call, and reading that DID shows the
  business and its award history, or that it has none.
- Members, teams and memberships point at entities, not bare UEI strings.
- A business that proves its domain can take its entity to its own PDS without breaking a
  single record that points at it.
- A second app could rebuild the same network from the PDS's public repos alone.

## Not in this work

- Creating entities for every business in SAM.gov up front.
- Logins on the entity PDS. A claimed business moves its entity to a PDS that has them.
- Anything on Bluesky: no `app.bsky` records, and no posts as a business.
- Parent and subsidiary links between entities (the graph already has `parent-of`).

## Decided

- **The PDS gets its own repo** (2026-12-03): a publishable Gleam PDS, like `scream` and
  `uei_did`. vindor-atproto depends on it and runs it. Name not chosen yet.

## Open questions

- **PLC limits.** How many DIDs can be created through the PLC directory per hour or day?
  Measure in the spike.
- **Handle domain.** `e.vindor.io` or another domain?
- **Bluesky's relay.** Should the PDS ever be crawled by the wider network?
- **Order with T170.** Do the company link's milestones 4–6 come first, or move onto entities?
- **ArcadeDB.** Does this wait on the ArcadeDB decision, as the link does?
- **Little infrastructure.** The PDS is a second service on the server, against the roadmap's
  "Kafka and one database". Is it worth it?
