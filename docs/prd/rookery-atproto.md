# Rookery works for any AT Protocol app

**Status:** scoped, waiting on the owner's answers below (written 2026-12-22) · **Epic:** tsk `T482`
(backlog, thread `rookery`; one epic per milestone once approved) · **Repo:**
`/home/gudetimes/github/_gleam/rookery` · **Builds on:** `rookery/docs/prd/pds.md` (`T374` to `T377`,
built) and `docs/prd/own-network.md` (`T378`) · **Yardstick:** Tangled (tangled.org), the git forge
that runs on AT Protocol

This file belongs at `rookery/docs/prd/atproto.md`. It was written in the Vindor repository because
the kanban card that produced it ran here. Copy it over with the first milestone's commit.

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
5. **Confidential OAuth clients.** Tangled's web app is a server, so it will present itself as a
   confidential client (`private_key_jwt`). Rookery refuses those today. M1 adds them. Agreed?
6. **Where the acceptance run happens.** Tangled's own site needs questions 2 and 3 answered yes
   first. Proposal: M5 passes on a self-hosted stack (knot, bobbin, hydrant, slingshot) on this
   computer; the public run is a step after that, on your yes.
7. **The child cards.** The five follow-up kanban cards were written for a forge ("define Rookery's
   lexicons for repo, issue, PR, star"). They need rewriting to the milestones in this PRD and
   re-pointing at the rookery repository.

## Why

A member of Vindor's network gets an account on rookery and nowhere else (`pds.md`, decisions).
That account is only as good as what the rest of the network can do with it. Today a rookery
account can sign in to Vindor and write Vindor's records. It cannot sign in to Tangled, cannot
hold a Tangled profile with an avatar, cannot push code with an SSH key stored in its repository,
and no index outside rookery knows it exists. Tangled is the right yardstick because it uses the
protocol thoroughly: records in the user's repository, service auth between servers, its own
indexer fed by a relay, lexicons it publishes under its own domain.

## Goals

- A rookery account works in Tangled: sign in, profile, stars and follows, SSH keys, repository
  declarations, strings with a blob, and the knot accepts the account's service-auth tokens.
- Any atproto app gets what it expects from a PDS: resolution of outside identities, blobs, sync
  reads with proofs, a firehose a relay can crawl, lexicon publication and checking.
- Rookery stays small: Gleam on Erlang, one SQLite file plus a blob directory, Erlang `crypto`,
  no other native code.

## Non-goals

- Hosting git, issues or pull requests. That is a knot and an appview; not rookery.
- Being an appview or relay for anyone else. Rookery serves its own accounts' repositories.
- Chat, labelling, moderation services, Bluesky's `app.bsky.*` endpoints.
- Business entities with a DID each (`T306`).
- Prices or rates anywhere (Vindor's rule).

## What Tangled asks of a user's PDS

Read from `tangled.org/docs` (reference/records, reference/identifiers, api/knot,
self-hosting/indexer) and the tangled-cli source on 2026-12-22.

| Tangled does | It calls on the PDS | Rookery today |
|---|---|---|
| Signs a user in on the web | OAuth: PAR, PKCE, DPoP, confidential client, `transition:generic` or `repo:org.tangled.*` scopes | public clients and `repo:` scopes only |
| Signs a user in from the CLI | `com.atproto.server.createSession` with an app password | sessions yes; app passwords no |
| Resolves `alice.example.com` | `resolveHandle`; DNS `_atproto` TXT or `/.well-known/atproto-did` | rookery handles only |
| Writes profile, star, follow, vouch, subscription, `key.sshKey`, `repo.declaration`, `graph.attestation`, `org.member*`, `snippet.string` | `createRecord`, `putRecord`, `deleteRecord`, `listRecords`, `getRecord` | yes, unvalidated |
| Stores an avatar, images in comments, a 1 MB string | `uploadBlob`; readers call `sync.getBlob`, `sync.listBlobs` | no blobs |
| Proves to a knot who is calling (`createRepo`, `mintLink`, HTTPS push bound to `org.tangled.git.receivePack`) | `com.atproto.server.getServiceAuth` with `aud` = knot or repo DID, `lxm` = the method, short `exp` | not built |
| Forwards a browser call to a knot through the PDS | `atproto-proxy: did:web:<knot>#tangled_knot` header | not built |
| Indexes everyone (bobbin, fed by hydrant and slingshot) | a relay crawls the PDS: `subscribeRepos` with `#commit`, `#sync`, `#identity`, `#account`; `requestCrawl`; `listRepos`, `getRepo`, `getRepoStatus`, `getLatestCommit`, `getBlocks`, `sync.getRecord` for backfill and checks | `#commit` without deletion proofs, `#identity`, `#account`, `listRepos`, `getRepo`, `getLatestCommit`; no `#sync`, `requestCrawl`, `getRepoStatus`, `getBlocks`, `sync.getRecord` |
| Resolves `org.tangled.*` schemas | lexicon resolution: `_lexicon.<domain>` DNS TXT → `com.atproto.lexicon.schema` records | not published for `io.vindor.*`; not resolved |

Tangled's record types (all `org.tangled.*`): in the **user's PDS** `actor.profile` (rkey `self`),
`feed.star`, `feed.subscription`, `graph.follow` and `graph.vouch` (rkey = subject DID),
`graph.attestation`, `key.sshKey`, `snippet.string`, `repo.declaration` (rkey = repo slug),
`org.member`, `org.memberAcceptance`. In the **repository's own `did:plc` account on the knot**
(not rookery's concern): `repo.manifest`, `git.refs`, `track.ticket`, `review.patch`,
`feed.comment`, `feed.reaction`, `graph.collaborator`, `label.definition`. Rookery stores the
first group as opaque records and must pass them through unchanged; it defines none of them.

## Where rookery stands

Built (`pds.md`, epics 1 to 4): signed repositories (MST, DAG-CBOR, CAR, TIDs, commit v3, k256
signatures); `did:plc` with a stand-in directory; accounts with email and password, email
confirmation, password reset; the `com.atproto.repo.*` write and read set with `applyWrites` up
to 200 ops; `subscribeRepos` with `#commit`, `#identity`, `#account` and `FutureCursor`; a
Jetstream-shaped `/subscribe`; OAuth for public clients with PAR, PKCE, DPoP, `repo:` scopes,
`/oauth/revoke`; rate limits. 10,357 lines of Gleam, 155 tests, `atproto_repo` (Hex) as an
independent verifier of the repository format.

Missing, grouped by milestone: see the table above and the milestones below.

## Decisions

The card asked for six. Four are already made in `pds.md`; two are new here.

| Question | Decision | Where |
|---|---|---|
| Own PDS or write to users' PDSes | Rookery **is** the PDS. Apps (Vindor, Tangled) write to it | `pds.md` |
| DID methods | Accounts are `did:plc`. Rookery **resolves** `did:plc` and `did:web` for others (knots are `did:web`) | `pds.md`; `did:web` resolution is new (M1) |
| Lexicon namespace | `io.vindor.*` for Vindor's records, published as `com.atproto.lexicon.schema` records in a `vindor.io` account; `org.tangled.*` and every other NSID stored as opaque records. Rookery defines no NSID of its own | new (M2) |
| Login | OAuth for apps, email and password for people, as built. Add confidential clients and service auth. **No app passwords**: tangled-cli's `createSession` path works with the account password; app passwords come only if a real client needs them | `pds.md`; additions in M1 |
| Firehose or Jetstream | Rookery **serves** both; it consumes neither. A relay crawls `subscribeRepos`; Vindor keeps reading `/subscribe` | `pds.md`; relay-grade firehose is M4 |
| Out of scope | the Non-goals list | here |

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
                               ├─ lexicons: publishes io.vindor.* schemas; fetches others to check writes  (M2)
                               └─ streams: subscribeRepos (relay-grade) and /subscribe (Jetstream shape)  (M4)
                                       │
                relay / hydrant ◀──────┘ requestCrawl ──▶ bobbin (Tangled index), Vindor's reader
```

Everything new lives in `vindor-server`-style I/O modules inside rookery (`src/rookery/`): no
new runtime dependency beyond what Gleam's stdlib, `gleam_http`/`mist`, `sqlight` and Erlang
`crypto` give. The one-writer process stays; blobs are written to disk by the request handler
and only the index row goes through the writer.

## Lexicons

Rookery publishes Vindor's schemas and defines none of its own.

| NSID | Fields (from `vindor-core/src/vindor_core/api` and the records Vindor writes) | Published by |
|---|---|---|
| `io.vindor.teaming.profile` | business name, what it does, NAICS codes, set-asides, places, `createdAt` | M2 |
| `io.vindor.teaming.lookingFor` | the need: NAICS, place, text, `createdAt` | M2 |
| `io.vindor.teaming.interest` | subject (at-uri of a `lookingFor`), text, `createdAt` | M2 |
| `io.vindor.teaming.team` | name, notice reference, members (DIDs), `createdAt` | M2 |
| `io.vindor.teaming.membership` | team (at-uri), role, `createdAt` | M2 |
| `io.vindor.alternatives.follow` | subject (vendor or notice), `createdAt` | M2 |

Exact field lists come from the encoders in `vindor-core` at M2 time; the PRD does not repeat
them. Each is written as a `com.atproto.lexicon.schema` record whose rkey is the NSID, in an
account whose DID the `_lexicon.vindor.io` TXT record names. Checking on write: `validate` defaults
to true for NSIDs rookery can resolve, `validationStatus` is `valid` or `unknown` in the reply,
and an unknown NSID is stored unchecked, as the reference server does.

## Libraries

Rookery is Gleam, so indigo (Go), atrium (Rust) and `@atproto/*` (TS) are out as dependencies.

| Piece | Choice |
|---|---|
| Everything on the server | own code in Gleam, as the 10k lines already are; Erlang `crypto` for k256, SHA-256, HMAC; `sqlight` |
| DNS lookups (handles, `_lexicon`) | Erlang `inet_res` through a small FFI, the one new Erlang call |
| Verifying the repository format | `atproto_repo` 0.1.0 (Hex), already a test dependency |
| Outside checks in tests and M5 | `goat` (indigo's CLI) for `repo export`, `verify`, `resolve`; the indigo relay or Tangled's hydrant as the crawler; Tangled's knot, bobbin, slingshot built from `tangled.org/@tangled.org/core` |
| Reference behaviour | the atproto specs (`atproto.com/specs/*`), the reference PDS (`bluesky-social/atproto`, `packages/pds`) read, not linked |

## Milestones

Each is one epic once the owner approves (today they are steps on `T482`). Order: M1 and M4 can
run in parallel; M2 and M3 after M1; M5 last. Rough size: M1 and M3 about a week each, M2 and M4
three to four days each, M5 a week including the review. One agent per step.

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
- `com.atproto.identity.updateHandle` and `getRecommendedDidCredentials` (a user can change the
  handle; the PLC op goes to the stand-in or the real directory).

Acceptance:
1. A test resolves a `did:web` served by the test's own HTTP server and a DNS handle served by a
   stubbed resolver; wrong answers are refused with the spec's error names.
2. A test mints a service-auth token with `getServiceAuth` and a second "knot" test server verifies
   it against the signing key in the account's DID document (via `atproto_repo` or own code).
3. A confidential client in the test suite signs in end to end with `private_key_jwt`; a public
   client is unchanged; a wrong assertion gets `invalid_client`.
4. `goat` signs in to a local rookery with an account password and runs `goat repo export`.
5. 0 warnings; all existing tests pass.

### M2. Lexicons

Vindor's schemas are public and rookery checks writes against what it can resolve.

- A `lexicons/` directory in rookery's examples or in `vindor-core` (owner's call) holds the
  `io.vindor.*` JSON schemas; a script publishes them as `com.atproto.lexicon.schema` records.
- `_lexicon.<authority>` DNS TXT resolution, then `getRecord` of the schema, cached.
- Validation on write: record shape against the resolved lexicon (required fields, types, string
  formats `datetime`, `did`, `at-uri`, `nsid`, lengths). `validationStatus` in the reply.

Acceptance:
1. `goat lex resolve io.vindor.teaming.profile` (or an equivalent test) returns the published schema
   from a local rookery with a stubbed DNS answer.
2. A write of a malformed `io.vindor.teaming.profile` is refused with `InvalidRecord`; a well-formed
   `org.tangled.feed.star` is stored with `validationStatus: unknown`.
3. Vindor's `vindor-server/test/api_test.gleam` still passes against rookery's stream.

### M3. Repositories complete

Blobs, sync reads with proofs, and an account can move.

- `com.atproto.repo.uploadBlob` (size cap, MIME sniffing, CID `raw` multihash), `sync.getBlob`,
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

### M4. Event stream a relay can crawl

- `#sync` frames on account creation and after any non-contiguous change; `prevData` on every
  `#commit`; deletion proof blocks included so the relay can invert the MST diff.
- `com.atproto.sync.requestCrawl` called on each host in `ROOKERY_CRAWLERS` at start and when the
  list changes; `getHostStatus`-style self-description for `describeServer`.
- Sequence numbers durable across restarts; `cursor` backfill from the outbox; `ConsumerTooSlow`.
- `/subscribe` (Jetstream shape) unchanged for Vindor's reader.

Acceptance:
1. The indigo relay (or Tangled's hydrant) run locally crawls a local rookery after `requestCrawl`,
   replays 200 commits including deletes and rewrites, and reports zero inversion errors.
2. `goat firehose` against rookery shows `#sync`, `#commit` with `prevData`, `#identity`, `#account`.
3. Vindor's `make backfill` and the reader still work on `/subscribe`.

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
| t_d37773b5 lexicons | "define Rookery lexicons for repo, issue, PR, star" | M2 (publish `io.vindor.*`; store `org.tangled.*` opaque) |
| t_2dd1e736 record writes | "write records in users' repos with an XRPC client" | M3 (rookery is the repo; blobs and sync reads) |
| t_e33d1d94 ingest | "consume firehose or Jetstream into an index" | M4 (rookery *serves* a crawlable firehose) |
| t_1621f606 verify | end-to-end and security review | M5 |

## Not in this work

- A forge, appview or relay of rookery's own.
- App passwords, email 2FA, `account:` and `identity:` OAuth scopes, the app-session management
  page (still "Later" in `pds.md`).
- Labels and moderation, `chat.bsky`, `app.bsky` endpoints.
- Business entities (`T306`).
- Prices, rates or subcontracting limits.

## Sources

- AT Protocol specs: `atproto.com/specs/sync`, `/lexicon`, `/oauth`, `/xrpc`, `/did`, `/handle`,
  `/repository` (read 2026-12-22).
- Tangled docs: `tangled.org/docs/reference/records/`, `/reference/identifiers/`, `/api/knot/`,
  `/self-hosting/indexer/`, `/why-atproto/`; tangled-cli `AGENTS.md` (service auth: `aud` =
  `did:web:<knot>`, `exp` +600 s; repo creation in two steps; CLI login via `createSession`).
- Rookery: `docs/prd/pds.md`, `README.md`, `src/rookery/` (read 2026-12-22).
