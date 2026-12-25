# Rookery works for any AT Protocol app

**Status:** scoped, waiting on the owner's answers below (written 2026-12-22, updated 2026-12-25
for rookery 0.3's lexicon checker) · **Epic:** tsk `T482` (backlog, thread `rookery`; one epic per
milestone once approved) · **Repo:** `/home/gudetimes/github/_gleam/rookery` · **Builds on:**
`rookery/docs/prd/pds.md` (`T374` to `T377`, built), `docs/prd/own-network.md` (`T378`) and
`rookery/docs/prd/bid-records.md` (`T483`, released as rookery 0.3.0) · **Yardstick:** Tangled
(tangled.org), the git forge that runs on AT Protocol

This file belongs at `/home/gudetimes/github/_gleam/rookery/docs/prd/atproto.md`. It was written in
the Vindor repository because the kanban card that produced it ran in a Vindor worktree, and Vindor
already has a different `docs/prd/atproto.md` (Vindor's own protocol client, `T369`), so here it is
named `rookery-atproto.md`. Copy it over with the first milestone's commit.

## Open questions for the owner

1. **The premise.** The card called rookery "a git forge". It is not: rookery is the account server
   (PDS) that a forge like Tangled writes *to*. This PRD reads the owner's words ("rookery implements
   as much of atproto as it needs to function very well, like Tangled uses atproto for git") as:
   *a rookery account must work in Tangled, and in any other atproto app, as well as a Bluesky
   account does.* Rookery hosts no git. Is that the intent? If you wanted a forge, that is a new
   product on top of rookery and needs its own PRD and repo.
2. **Being crawled.** `pds.md` says rookery "does not ask any outside relay to crawl it" and lists
   "being crawled by an outside relay" as out of scope. Tangled's index only sees accounts a relay
   reaches, so without this nothing else in the PRD shows up anywhere. Proposal: build it (M4), off
   by default, turned on per deployment with `ROOKERY_CRAWLERS` (a list of relay hosts to call
   `requestCrawl` on). Yes?
3. **The public PLC directory.** `pds.md`: "the first real identity in the public PLC directory is
   permanent." Tangled resolves `did:plc` through plc.directory, so a rookery account is invisible
   to it until rookery registers there. Proposal: the stand-in stays for tests and local runs; the
   real directory is used only on the owner's yes, and M5 is tested against a self-hosted Tangled
   stack that is pointed at the stand-in. When do you want the first real identity?
4. **Blobs.** Tangled needs them: avatars, images in comments, strings (gists) up to 1 MB. Proposal:
   files on disk under the data directory, 5 MB per blob (the reference server's default), 100 MB
   per account to start, SQLite holds only the index. Storage is about $0.15 per GB-month on
   Railway's volumes; at 100 accounts filling their cap that is $1.50 a month. Agreed?
5. **Logins for other apps.** Tangled's web app is a server, so it presents itself as a
   confidential OAuth client (`private_key_jwt`); rookery refuses those today
   (`src/rookery/oauth/client.gleam`). M1 adds them. App passwords stay out: tangled-cli and `goat`
   sign in with the account password through `createSession` instead. Agreed on both?
6. **Where the acceptance run happens.** Tangled's own site needs questions 2 and 3 answered yes
   first. Proposal: M5 passes on a self-hosted stack (knot, bobbin, hydrant, slingshot) on this
   computer; the public run is a step after that, on your yes.
7. **Vindor's other lexicons.** `T483` bundled the `io.vindor.bid.*` lexicons in rookery
   (`priv/lexicons/`). Proposal: M2 bundles `io.vindor.teaming.*` and `io.vindor.alternatives.follow`
   there too, so those records answer `valid` instead of `unknown`. Yes?
8. **The child cards.** The five follow-up kanban cards were written for a forge ("define Rookery's
   lexicons for repo, issue, PR, star"). They need rewriting to the milestones in this PRD and
   re-pointing at the rookery repository (mapping at the end).

## Goals and non-goals

A member of Vindor's network gets an account on rookery and nowhere else (`pds.md`, decisions).
That account is only as good as what the rest of the network can do with it. Today a rookery
account can sign in to Vindor and write Vindor's records. It cannot sign in to Tangled, cannot
hold a Tangled profile with an avatar, cannot prove itself to a knot, and no index outside rookery
knows it exists. Tangled is the right yardstick because it uses the protocol thoroughly: records in
the user's repository, service auth between servers, its own indexer fed by a relay, lexicons it
publishes under its own domain.

### Goals

- A rookery account works in Tangled: sign in, profile with an avatar, stars and follows, SSH
  keys, repository declarations, strings with a blob, and the knot accepts the account's
  service-auth tokens.
- Any atproto app gets what it expects from a PDS: resolution of outside identities, blobs, sync
  reads with proofs, a firehose a relay can crawl, lexicon publication.
- Rookery stays small: Gleam on Erlang, one SQLite file plus a blob directory, Erlang `crypto`,
  no other native code.

### Non-goals (out of scope)

- Hosting git, issues or pull requests. That is a knot and an appview; not rookery.
- Being an appview or a relay for anyone else. Rookery serves its own accounts' repositories.
- Signing in to rookery with an account from another server (decided 2026-12-12, `T378`).
- App passwords, email 2FA, `account:` and `identity:` OAuth scopes, the app-session management
  page (still "Later" in `pds.md`).
- Labels and moderation services, `chat.bsky.*`, Bluesky's `app.bsky.*` endpoints.
- Business entities with a DID each (`T306`).
- Prices, rates or subcontracting limits anywhere (Vindor's rule).

## Architecture

```
 person ──email+password──▶ rookery ◀──OAuth (public or confidential, DPoP)── Vindor, Tangled web, any app
                               │  ◀──createSession (password)── tangled-cli, goat
                               │
                               ├─ accounts, sessions, OAuth store, rate limits ─── one SQLite file
                               ├─ repositories: MST + blocks + commits ────────── same file, one writer
                               ├─ blobs: index in SQLite, bytes on disk ────────── ROOKERY_BLOB_DIR  (M3)
                               ├─ identity: did:plc (own) ─▶ PLC directory or stand-in
                               │            did:web, DNS handles (others) ─▶ HTTPS, DNS  (M1)
                               ├─ service auth: signs JWTs with the account's signing key  (M1)
                               ├─ proxy: atproto-proxy ─▶ resolve DID doc ─▶ forward with service auth  (M1)
                               ├─ lexicons: checks writes against bundled io.vindor.* (built, T483);
                               │            publishes them as schema records  (M2)
                               └─ streams: subscribeRepos (relay-grade) and /subscribe (Jetstream shape)  (M4)
                                       │
                relay / hydrant ◀──────┘ requestCrawl ──▶ bobbin (Tangled index), Vindor's reader
```

Everything new lives in rookery's I/O modules (`src/rookery/`), next to the pure ones such as the
lexicon checker (`src/rookery/lexicon.gleam`). No new runtime dependency beyond what rookery's
`gleam.toml` already lists (`wisp`, `mist`, `sqlight`, `gleam_crypto`, `gleam_httpc`, `simplifile`,
`gleam_json`). The one-writer process stays; blobs are written
to disk by the request handler and only the index row goes through the writer.

### What Tangled asks of a user's PDS

Read from `tangled.org/docs` (reference/records, reference/identifiers, api/knot,
self-hosting/indexer) and the tangled-cli source on 2026-12-22; rookery's column checked against
its code on 2026-12-25 (rookery 0.3.1).

| Tangled does | It calls on the PDS | Rookery today |
|---|---|---|
| Signs a user in on the web | OAuth: PAR, PKCE, DPoP, confidential client, `transition:generic` or `repo:org.tangled.*` scopes | public clients and `repo:` scopes only; `private_key_jwt` advertised in metadata but refused |
| Signs a user in from the CLI | `com.atproto.server.createSession` | yes, with the account password |
| Resolves `alice.example.com` | `resolveHandle`; DNS `_atproto` TXT or `/.well-known/atproto-did` | rookery handles only |
| Writes profile, star, follow, vouch, subscription, `key.sshKey`, `repo.declaration`, `graph.attestation`, `org.member*`, `snippet.string` | `createRecord`, `putRecord`, `deleteRecord`, `listRecords`, `getRecord` | yes; unknown NSIDs written with `validationStatus: "unknown"` (`T483`) |
| Stores an avatar, images in comments, a 1 MB string | `uploadBlob`; readers call `sync.getBlob`, `sync.listBlobs` | no blobs |
| Proves to a knot who is calling (`createRepo`, `mintLink`, HTTPS push bound to `org.tangled.git.receivePack`) | `com.atproto.server.getServiceAuth` with `aud` = knot or repo DID, `lxm` = the method, short `exp` | not built |
| Forwards a browser call to a knot through the PDS | `atproto-proxy: did:web:<knot>#tangled_knot` header | not built |
| Indexes everyone (bobbin, fed by hydrant and slingshot) | a relay crawls the PDS: `subscribeRepos` with `#commit`, `#sync`, `#identity`, `#account`; `requestCrawl`; `listRepos`, `getRepo`, `getRepoStatus`, `getLatestCommit`, `getBlocks`, `sync.getRecord` | `#commit` without deletion proofs, `#identity`, `#account`, `listRepos`, `getRepo`, `getLatestCommit`; no `#sync`, `requestCrawl`, `getRepoStatus`, `getBlocks`, `sync.getRecord` |
| Resolves `org.tangled.*` schemas | lexicon resolution: `_lexicon.<domain>` DNS TXT → `com.atproto.lexicon.schema` records | `io.vindor.bid.*` bundled and checked; nothing published; nothing resolved |

Tangled's record types (all `org.tangled.*`): in the **user's PDS** `actor.profile` (rkey `self`),
`feed.star`, `feed.subscription`, `graph.follow` and `graph.vouch` (rkey = subject DID),
`graph.attestation`, `key.sshKey`, `snippet.string`, `repo.declaration` (rkey = repo slug),
`org.member`, `org.memberAcceptance`. In the **repository's own `did:plc` account on the knot**
(not rookery's concern): `repo.manifest`, `git.refs`, `track.ticket`, `review.patch`,
`feed.comment`, `feed.reaction`, `graph.collaborator`, `label.definition`. Rookery stores the
first group unchecked and passes it through unchanged; it defines none of them.

### Where rookery stands (0.3.1, 2026-12-25)

Built: signed repositories (MST, DAG-CBOR, CAR, TIDs, commit v3, k256 signatures); `did:plc` with
a stand-in directory and a `did:web` service DID for the server itself; accounts with email and
password, email confirmation, password reset; the `com.atproto.repo.*` write and read set with
`applyWrites` up to 200 ops; `subscribeRepos` with `#commit`, `#identity`, `#account` and
`FutureCursor`; a Jetstream-shaped `/subscribe`; OAuth for public clients with PAR, PKCE, DPoP,
`repo:` scopes, `/oauth/revoke`; rate limits; a lexicon checker with the six `io.vindor.bid.*`
lexicons bundled, strongRef checks and `io.vindor.bid.checkBid` (`T483`). About 11,900 lines of
Gleam, 172 tests, `atproto_repo` (Hex) as an independent verifier of the repository format.

## Decisions

### 1. Host the PDS; apps write to it (the Tangled model, from the other side)

**Decision:** rookery *is* the PDS for Vindor's members. Apps (Vindor, Tangled, any other) write
to it the way Tangled writes to a Bluesky user's PDS. Rookery does not write to other PDSes.

**Why:** the owner decided on 2026-12-12 that members live on Vindor's own network, with rookery
accounts only (`pds.md`, `own-network.md`). The "Tangled model" is already how Vindor itself works
against rookery: the app keeps a cache, the person's repository is the source of truth. A rookery
that wrote to other people's PDSes would be an appview, which is Vindor's job. So the question for
rookery is not "host or write elsewhere" but "be a PDS that a demanding app like Tangled can use",
which is what the milestones below add.

### 2. Lexicon namespace: `io.vindor.*`; rookery defines none of its own

**Decision:** Vindor's records use the authority `vindor.io` (NSIDs `io.vindor.*`), as they already
do. Rookery has no NSID of its own: it is a generic PDS and stores every other namespace
(`org.tangled.*`, `app.bsky.*`, …) unchecked. Record types: the five `io.vindor.teaming.*` records,
`io.vindor.alternatives.follow`, and the six `io.vindor.bid.*` records (list below). Checking
follows the reference PDS, as built in `T483`: a known NSID is checked and answers `valid` or 400
`InvalidRecord`; an unknown one is written as `unknown` unless the caller sends `validate: true`.

**Why:** an NSID authority must be a domain its owner controls, because resolution goes through
`_lexicon.<authority>` DNS TXT records; `vindor.io` is owned and already used by every record
Vindor writes, so changing it would orphan existing records. A `rookery.*` namespace would need
its own domain and would hold nothing: the PDS-level methods rookery serves are all
`com.atproto.*`. Storing unknown namespaces unchecked is what lets Tangled (and any future app)
work without rookery knowing its schemas.

### 3. DID methods: accounts are `did:plc`; resolve `did:plc` and `did:web`

**Decision:** every account rookery creates is `did:plc`. Rookery's own service identity is
`did:web:<hostname>` (built). For other parties, rookery resolves both blessed methods: `did:plc`
through the configured directory and `did:web` through `/.well-known/did.json` (new in M1). No
other method.

**Why:** `did:plc` survives a change of host: its rotation keys let a business move its account
and keep its identity (`pds.md`: "portable, so a business can leave and keep its identity").
`did:web` ties the identity to one hostname forever, which is right for servers and wrong for
members. Resolving `did:web` is required because Tangled's knots, and the `aud` of every
service-auth token rookery mints for them, are `did:web`. The atproto spec blesses only these two
methods, so nothing else is worth supporting.

### 4. Login: atproto OAuth for apps, the account password for people; no app passwords

**Decision:** apps sign people in with atproto OAuth (PAR, PKCE, DPoP, scopes), as built, plus
confidential clients (`private_key_jwt`) in M1. People sign in on rookery's own pages with email
and password. Command-line tools use `createSession` with the account password. Server-to-server
calls use service-auth JWTs (`getServiceAuth`, M1). No app passwords.

**Why:** OAuth is where the protocol is going and the only path that limits what an app may do
(scopes) and binds tokens to the app's key (DPoP); app passwords are the older mechanism, grant
nearly the whole account and are not scoped. Tangled's web app uses OAuth as a confidential
client, so that is the one addition it needs. tangled-cli and `goat` already work over
`createSession`. App passwords would add a second credential store and a management page for no
client that needs them today; they come back only if one does (question 5).

### 5. Firehose or Jetstream: serve both, consume neither

**Decision:** rookery serves `com.atproto.sync.subscribeRepos` (the firehose: CBOR frames, signed
commits, MST proofs) for relays, made relay-grade in M4, and keeps serving the Jetstream-shaped
`/subscribe` (JSON, filtered by collection and DID) that Vindor's reader uses. Rookery reads no
stream itself. Vindor's ingest stays on rookery's `/subscribe`.

**Why:** a relay crawls a PDS through `subscribeRepos` and nothing else; Jetstream is a JSON view
that a relay operator derives from the firehose, not something a PDS is crawled by. So for Tangled
to see rookery accounts, the firehose must carry what a relay checks (`#sync`, `prevData`,
deletion proofs). Vindor, on the other hand, trusts its own server and only wants its own
collections as JSON, so the Jetstream shape saves it a CBOR and MST verifier; that reader is built
and tested (`own-network.md`). Rookery has no reason to consume a stream: it is the source.

## Lexicons

Rookery publishes Vindor's schemas (M2) and defines none of its own. Field names are the ones in
Vindor's encoders and decoders (`vindor-core/src/vindor_core/atproto/teaming.gleam`) and in
rookery's bundled files (`priv/lexicons/io/vindor/bid/`). Required fields in **bold**. Every
record also has **`createdAt`** (datetime).

| NSID | Key | Fields | State |
|---|---|---|---|
| `io.vindor.teaming.profile` | `self` | **`name`** (≤64 graphemes), `capabilities`, `naics` (6-digit codes), `certifications`, `states`, `uei` (12 chars), `cage` (5 chars), `firstContract` (bool), `links` (≤10 URIs) | written by Vindor; bundled in M2 |
| `io.vindor.teaming.lookingFor` | TID | **`offering`** (role), **`seeking`** (role), **`summary`**, `notice` {**`noticeId`**, `solicitationNumber`}, `naics`, `states`, `expiresAt` | written by Vindor; bundled in M2 |
| `io.vindor.teaming.interest` | TID | **`subject`** (at-uri of a `lookingFor`), **`offering`** (role), `note` (≤1000 graphemes) | written by Vindor; bundled in M2 |
| `io.vindor.teaming.team` | TID | **`name`**, **`members`** [{**`did`**, **`role`**}], **`status`**, `notice` {as above}, `leadRole` | written by Vindor; bundled in M2 |
| `io.vindor.teaming.membership` | TID | **`team`** (at-uri) | written by Vindor; bundled in M2 |
| `io.vindor.alternatives.follow` | TID | **`subject`** (https URL of a vendor or notice page), **`intent`** | written by Vindor; bundled in M2 |
| `io.vindor.bid.company` | `self` | legal name, UEI, CAGE code, NAICS codes, website | bundled and checked (`T483`) |
| `io.vindor.bid.pastPerformance` | TID | agency, contract number, title, start and end dates, scope, role (`prime` or `sub`), reference's name and title | bundled and checked (`T483`) |
| `io.vindor.bid.keyPerson` | TID | name, role, clearance, years of experience, summary | bundled and checked (`T483`) |
| `io.vindor.bid.certification` | TID | kind (`8a`, `wosb`, `edwosb`, `hubzone`, `sdvosb`, `iso9001`, other), issuer, number, valid from, valid until, document link | bundled and checked (`T483`) |
| `io.vindor.bid.solicitation` | TID | notice ID, title, agency, due date, requirements (past performance count and recency, key roles, certification kinds) | bundled and checked (`T483`) |
| `io.vindor.bid.package` | TID | strongRefs to the solicitation and the company; lists of strongRefs to past performance, key people, certifications | bundled and checked, refs checked (`T483`) |

No lexicon has a price, rate, cost, fee or contract-value field; `T483`'s test fails on one.

Publishing (M2): each lexicon is written as a `com.atproto.lexicon.schema` record whose rkey is
the NSID, in an account whose DID the `_lexicon.teaming.vindor.io`, `_lexicon.bid.vindor.io` and
`_lexicon.alternatives.vindor.io` TXT records name (the Lexicon spec looks up the NSID without
its last segment, reversed, so each group needs its own TXT record).

## Libraries

Rookery is Gleam on Erlang, so indigo (Go), atrium (Rust) and `@atproto/*` (TypeScript) are out as
dependencies; they serve as references and test tools.

| Piece | Choice |
|---|---|
| Identity and auth (M1): did:web, DNS handles, service-auth JWTs, `private_key_jwt`, proxying | own Gleam code; Erlang `crypto` for ES256/ES256K and SHA-256; `gleam_httpc` (already used for the PLC directory) for outbound HTTPS |
| DNS lookups (handles, `_lexicon`) | Erlang `inet_res` through a small FFI, the one new Erlang call |
| Lexicons (M2) | rookery's own checker, `src/rookery/lexicon.gleam` (`T483`); `gleam_json` to read schema files |
| Record writes, blobs, sync reads (M3) | own code over `sqlight`, as the repository code already is; blobs on disk with `simplifile` |
| Event stream (M4) | own DAG-CBOR and CAR encoders (built); `mist` websockets (built) |
| Verifying the repository format | `atproto_repo` 0.1.0 (Hex), already a test dependency |
| Outside checks in tests and M5 | `goat` (indigo's CLI) for `repo export`, `verify`, `resolve`, `firehose`, `lex`; the indigo relay or Tangled's hydrant as the crawler; Tangled's knot, bobbin, slingshot built from `tangled.org/@tangled.org/core` |
| Reference behaviour | the atproto specs (`atproto.com/specs/*`) and the reference PDS (`bluesky-social/atproto`, `packages/pds`), read, not linked |

## Milestones

Each is one epic once the owner approves (today they are steps on `T482`). Order: M1 and M4 can
run in parallel; M2 and M3 after M1; M5 last. Rough size: M1 and M3 about a week each, M2 two to
three days (smaller since `T483` built the checker), M4 three to four days, M5 a week including the
review. One agent per step. Every milestone also has to pass: `gleam test` green with 0 warnings
in rookery, and Vindor's `make test` and `make browser-check` green against it.

### M1. Identity and auth

Rookery resolves anyone, proves who its users are, and lets server-side apps sign them in.

- Resolve `did:web` (fetch `/.well-known/did.json`) and DNS handles (`_atproto` TXT, then
  `/.well-known/atproto-did`) for identities that are not rookery's; cache with a TTL.
- `com.atproto.server.getServiceAuth`: a JWT signed with the caller's signing key, `iss` = caller
  DID, `aud` required, `lxm` optional, `exp` at most 60 s ahead by default and never more than the
  reference cap. Refuse `lxm` values the session's scopes do not cover.
- Confidential OAuth clients: `token_endpoint_auth_method: private_key_jwt`, `jwks` or `jwks_uri`
  from client metadata, assertion checked on PAR and token calls, longer refresh lifetime for them.
- Scopes: `transition:generic`, `rpc:<lxm>?aud=<did>` and `rpc:*?aud=`, `include:` permission sets
  parsed; `account:` and `identity:` still refused with a clear error.
- Service proxying: `atproto-proxy: did:web:host#service_id` resolved, the request forwarded with a
  service-auth token minted for the session's account, response passed back.
- `com.atproto.identity.updateHandle` and `getRecommendedDidCredentials`.

Acceptance:
1. A test resolves a `did:web` served by the test's own HTTP server and a DNS handle served by a
   stubbed resolver; wrong answers are refused with the spec's error names.
2. A test mints a service-auth token with `getServiceAuth` and a second "knot" test server verifies
   it against the signing key in the account's DID document; an expired token and a wrong `lxm`
   are refused.
3. A confidential client in the test suite signs in end to end with `private_key_jwt`; a public
   client is unchanged; a wrong assertion gets `invalid_client`.
4. A request with `atproto-proxy` reaches the test "knot" with a valid service-auth header.
5. `goat` signs in to a local rookery with an account password and runs `goat repo export`.

### M2. Lexicons

Vindor's schemas are public and all of Vindor's records are checked.

- Bundle `io.vindor.teaming.*` and `io.vindor.alternatives.follow` in `priv/lexicons/` (if the
  owner agrees, question 7), written from the field list above; extend the checker only if a field
  needs a type it does not cover yet.
- A script publishes every bundled lexicon as a `com.atproto.lexicon.schema` record in a
  `vindor.io` account; the `_lexicon.*` TXT records are documented for the owner to add.
- `_lexicon.<authority>` DNS TXT resolution of outside lexicons, cached, for reading only: rookery
  does not check writes against resolved lexicons in this milestone (unknown stays `unknown`).

Acceptance:
1. A malformed `io.vindor.teaming.profile` (no `name`) is refused with `InvalidRecord`; a
   well-formed one answers `validationStatus: "valid"`.
2. A well-formed `org.tangled.feed.star` written without `validate` is stored and answers
   `validationStatus: "unknown"`.
3. `goat lex resolve io.vindor.teaming.profile` (or an equivalent test with a stubbed DNS answer)
   returns the published schema from a local rookery.
4. Every record Vindor's `vindor-server/test/api_test.gleam` writes still succeeds.

### M3. Record writes complete: blobs, sync reads, migration

- `com.atproto.repo.uploadBlob` (size cap, MIME sniffing, CID with `raw` codec), `sync.getBlob`,
  `sync.listBlobs`; blob references counted so unreferenced blobs can be swept.
- `sync.getBlocks`, `sync.getRecord` (CAR with the MST proof path), `sync.getRepoStatus`,
  `sync.getRepo?since=`.
- Migration in and out: `server.createAccount` with an existing DID, `repo.importRepo`,
  `server.activateAccount`, `deactivateAccount`, `checkAccountStatus`, `identity.signPlcOperation`
  and `submitPlcOperation`, `server.deleteAccount`.

Acceptance:
1. A 1 MB blob round-trips through `uploadBlob` → a `snippet.string`-shaped record → `getBlob`;
   a 6 MB upload is refused with `BlobTooLarge`.
2. `goat repo export` of a rookery account followed by `goat account migrate` into a second local
   rookery leaves `goat repo verify` green on both and the DID document pointing at the second.
3. `sync.getRecord` output verifies with `atproto_repo` as a valid inclusion proof.

### M4. Event stream a relay can ingest

- `#sync` frames on account creation and after any non-contiguous change; `prevData` on every
  `#commit`; deletion proof blocks included so the relay can invert the MST diff.
- `com.atproto.sync.requestCrawl` called on each host in `ROOKERY_CRAWLERS` at start and when the
  list changes (off when unset, question 2).
- Sequence numbers durable across restarts; `cursor` backfill from the outbox; `ConsumerTooSlow`.
- `/subscribe` (Jetstream shape) unchanged for Vindor's reader.

Acceptance:
1. The indigo relay (or Tangled's hydrant) run locally crawls a local rookery after `requestCrawl`,
   replays 200 commits including deletes and rewrites, and reports zero inversion errors.
2. `goat firehose` against rookery shows `#sync`, `#commit` with `prevData`, `#identity`, `#account`.
3. With `ROOKERY_CRAWLERS` unset, rookery makes no outbound `requestCrawl` (a test asserts it).
4. Vindor's `make backfill` and the reader still work on `/subscribe`.

### M5. Integration and review

- A self-hosted Tangled stack (knot, bobbin, hydrant, slingshot) on this computer, pointed at the
  stand-in PLC, with a rookery account.
- The security review (`agent-skills:security-auditor` or the owner) of M1 to M4, appended to this
  PRD under "Review".

Acceptance:
1. The rookery account signs in to the local Tangled web app with OAuth, sets a profile with an
   avatar, adds an SSH key, creates a repository (the knot accepts rookery's service-auth token),
   pushes a commit over SSH, stars a repository, and bobbin shows all of it.
2. `goat repo verify` is green for the account after the run.
3. The review finds no open high-severity item; its findings and fixes are listed in this file.
4. Then, on the owner's yes only: first real PLC identity, `requestCrawl` to a public relay, the
   same run against tangled.org.

## The child cards, mapped

| Card | Written as | Becomes |
|---|---|---|
| t_29e82648 identity/auth | "Rookery logs in to users' PDSes with OAuth" | M1 |
| t_d37773b5 lexicons | "define Rookery lexicons for repo, issue, PR, star" | M2 (bundle and publish `io.vindor.*`; store `org.tangled.*` unchecked) |
| t_2dd1e736 record writes | "write records in users' repos with an XRPC client" | M3 (rookery is the repo; blobs, sync reads, migration) |
| t_e33d1d94 ingest | "consume firehose or Jetstream into an index" | M4 (rookery *serves* a crawlable firehose) |
| t_1621f606 verify | end-to-end and security review | M5 |

## Sources

- AT Protocol specs: `atproto.com/specs/sync`, `/lexicon`, `/oauth`, `/xrpc`, `/did`, `/handle`,
  `/repository` (read 2026-12-22).
- Tangled docs: `tangled.org/docs/reference/records/`, `/reference/identifiers/`, `/api/knot/`,
  `/self-hosting/indexer/`, `/why-atproto/`; tangled-cli `AGENTS.md` (service auth: `aud` =
  `did:web:<knot>`, `exp` +600 s; repo creation in two steps; CLI login via `createSession`).
- Rookery: `docs/prd/pds.md`, `docs/prd/bid-records.md`, `README.md`, `src/rookery/` (read
  2026-12-22, rechecked 2026-12-25 at v0.3.1).
- Vindor: `vindor-core/src/vindor_core/atproto/teaming.gleam` for the record fields.
