# Vindor runs on its own network

Status: steps 1 to 4 built and tested on branch `t378-own-network` (2026-12-12); step 5,
hosting, waits for the owner · Epic: `T378` · Rookery's plan: `~/github/_gleam/rookery/docs/prd/pds.md` · Roadmap:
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

## Result (2026-12-12)

Steps 1 to 4 are built, on branch `t378-own-network`, not merged:

- **Settings.** `VINDOR_PDS_URL`, `VINDOR_PLC_URL` and `VINDOR_STREAM_URL` in
  `server/src/vindor/config.gleam`, defaulting to a rookery on `http://localhost:2583`.
  `identity.allowed` lets through public https and exactly those two origins.
- **Sign-in.** "Sign in" and "Create account" call `/oauth/login`, which starts at rookery with
  `oauth.begin_at` (PAR, PKCE and DPoP unchanged; "Create account" adds `prompt=create`). After
  the token exchange the account's DID document must name `VINDOR_PDS_URL`, or the sign-in is
  refused: "That account isn't a Vindor account: it lives on another server." The handle box is
  gone, and so is the notice page's "Post on Bluesky" button (the link to copy stays).
- **Reader and backfill.** The reader follows `VINDOR_STREAM_URL`. Rookery sends nothing
  between events, so the reader pings every 30 seconds and counts the connection heard when
  anything came back since the last ping. stratus 3.0 answers pongs without passing them on,
  so "came back" is the socket's count of bytes received. `make backfill` asks rookery's
  `listReposByCollection` and reads records there; `VINDOR_RELAY` still overrides where the
  accounts are asked.
- **`make dev`** starts rookery (`ROOKERY_DIR`, accounts in `server/build/rookery`) and Vindor
  (on `127.0.0.1:3000`, reading rookery's stream); Ctrl-C stops both.
- **`make browser-check`** starts a fresh rookery on a temporary folder, signs up a new account
  on rookery's page at 1280 px, publishes a profile, waits for it to come back through the
  stream and finds it in the partner search; at 390 px it signs in to the same account with its
  email and password and does it again. 26 steps.

What rookery should change, found on the way (rookery was not edited):

- Its authorize page sends `Referrer-Policy: no-referrer`. With that policy a browser sends
  `Origin: null` on the page's form posts, and rookery refuses them as "sent from another site":
  sign-up and sign-in fail in a real browser. Rookery's own tests post without an `Origin`. The
  browser check sets the page's policy to same-origin before each post until rookery accepts
  `Origin: null` (or sends `same-origin`).
- `prompt=create` is ignored: "Create account" opens the page with both forms. Vindor sends it
  already.
- It sends no keep-alive on its stream; Vindor pings instead.

Before production (step 5): production sets `VINDOR_PDS_URL`, `VINDOR_PLC_URL`
(`https://plc.directory`) and `VINDOR_STREAM_URL`. Without them a hosted copy looks for a rookery
on its own `localhost`: sign-in fails with a plain message and the reader keeps reconnecting.

## Done when

`make browser-check` passes with a real sign-up, a published profile and its read-back, all
against a local rookery; Vindor's server tests pass; a search of the client and server finds no
"Bluesky" in the sign-in path.
