# Vindor runs on its own network

Status: planned (written 2026-12-12). Starts when rookery's sign-in for apps (`T377`) is merged
· Epic: `T378` · Rookery's plan: `~/github/_gleam/rookery/docs/prd/pds.md` · Roadmap:
`docs/roadmap.md`

## Why

The owner decided on 2026-12-12 that members live on Vindor's own account server, rookery, with
Vindor accounts only. Today Vindor has no accounts of its own: a business signs in with an
account from another server (usually Bluesky's) and its records come back through Bluesky's
Jetstream. After this epic, a business creates its account on rookery, signs in there, and
Vindor reads everyone's records from rookery's own stream.

| Question | Owner's decision |
|---|---|
| Who can be a member | Vindor accounts only; "Sign in with Bluesky" goes |
| Identity | Portable `did:plc` |
| Sign-in | Email and password, on rookery's own page |

## What changes in Vindor

Everything is already keyed on the account's DID, every write goes through `going.Pds`, and the
reader already parses Jetstream-shaped events, so the change is mostly where things point.

| Today | After |
|---|---|
| Top bar asks for a handle (`client/src/client.gleam`) | "Sign in" and "Create account" buttons, no handle box |
| `account.gleam` `/oauth/login?handle=` resolves the handle to its server | Sign-in starts at rookery directly (`VINDOR_PDS_URL`); "Create account" asks rookery's page to open on sign-up |
| Any atproto server is accepted | After the token exchange, the account's DID document must name `VINDOR_PDS_URL` as its server; anything else is refused |
| DID documents from `https://plc.directory` (`identity.gleam`) | From `VINDOR_PLC_URL` (rookery's stand-in locally, the public directory in production) |
| `identity.allowed` refuses anything that is not public https | Also allows exactly the configured rookery and PLC origins, so local development over `http://localhost` works |
| Reader on `jetstream2.us-east.bsky.network` (`jetstream.gleam`) | Reader on `VINDOR_STREAM_URL` (rookery's `/subscribe`) |
| The silence check fails after 120 s with no event | Counts the connection as alive while pings arrive: a small network is quiet |
| `make backfill` asks Bluesky's relay (`VINDOR_RELAY`) | Asks rookery (`listReposByCollection`) |
| Six places say "Bluesky" | Say "Vindor account" |

New settings: `VINDOR_PDS_URL`, `VINDOR_PLC_URL`, `VINDOR_STREAM_URL`. Locally they default to a
rookery on `http://localhost:2583`.

## Steps

1. Settings, and the allowance for the configured rookery and PLC origins.
2. Sign-in and sign-up start at rookery; sessions from other servers are refused; the wording.
3. The reader and `make backfill` follow rookery; the silence check counts pings.
4. `make dev` starts rookery and Vindor together; `make browser-check` signs up a new account on
   rookery's page, publishes a profile and sees it come back through the stream.
5. Hosting, each step on the owner's yes (not done by the builder): a Railway service for rookery
   (about $2.70 a month plus its volume at $0.15 a GB a month), its addresses, the first real
   identity in the public PLC directory, and email through Resend.

Nothing moves over: no member exists yet (both public relays list zero accounts holding Vindor
records).

## Done when

`make browser-check` passes with a real sign-up, a published profile and its read-back, all
against a local rookery; Vindor's server tests pass; a search of the client and server finds no
"Bluesky" in the sign-in path.
