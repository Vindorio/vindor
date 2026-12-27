title: Run your own copy
description: How to get Vindor running on your own computer, with or without accounts, and what it sends anywhere else.
status: live
---
Vindor is open source under the Apache-2.0 licence, and running your own copy needs nothing
Vindor's owner has to grant you. The code is public at
[github.com/Vindorio/vindor](https://github.com/Vindorio/vindor).

## The basics

You need [mise](https://mise.jdx.dev), which installs the pinned Gleam and Erlang versions the
repository asks for.

```sh
make key    # optional: save a Jev key that's on your clipboard
make        # builds what's missing, then serves at http://127.0.0.1:3000
```

The first run fetches the embedding model (about 30 MB) and builds the page; later runs are
faster. Without a Jev key, matches, the daily alert and the pursuit checklist (hidden for now)
are all answered by a simple set of rules instead — nothing fails, it just reasons more plainly
(cards say "Rules, not Jev").

## With accounts: rookery

Signing in, publishing a profile, and posting "I'm going for this" need an AT Protocol account
server. Vindor's own is rookery, a separate Gleam project. With a checkout of it at
`~/github/_gleam/rookery` (or set `ROOKERY_DIR` to wherever it is):

```sh
make dev    # rookery at :2583, Vindor at :3000, together; Ctrl-C stops both
```

Open Vindor at `127.0.0.1`, not `localhost` — a sign-in comes back to whichever address you
opened the app at. "Create account" opens rookery's own page, where you make an account with an
email and a password; rookery writes that email to a file in its own data folder and sends
nothing anywhere. Without rookery running, `make run` on its own still works — sign-in and
publishing just aren't available.

## The main `make` targets

| Command | What it does |
|---|---|
| `make` / `make run` | Build what's missing, then serve on port 3000 |
| `make dev` | Rookery and Vindor together, Vindor reading rookery's stream |
| `make test` | Server tests and client tests |
| `make client` | Rebuild the page into the server's static folder |
| `make key` | Save a Jev key from the clipboard to `.env`, after checking it works |
| `make eval` | Score the rules, and Jev, against a hand-labelled golden set |
| `make data` | Rebuild the sample contract list from SAM.gov's public file, then reset |
| `make reset` | Delete the database: profile, vectors, Jev's cached answers, the event log |
| `make pull` | Download today's SAM.gov file and list every open notice |
| `make ingest` | Bring the database in line with that list: new, changed, closed |
| `make alert` | Email new notices worth a look (a dry run without a mail key) |
| `make daily` | `pull`, `ingest`, `alert` together — what a daily timer runs |
| `make stats-data` | Fetch the public data behind the Stats pages |
| `make replay` | Rebuild atproto records and the teaming board from the event log |
| `make backfill` | Ask rookery what members' records are now, and log what changed |
| `make browser-check` | A full browser walk through the app, real clicks, no mocks |

## What leaves your computer

On a plain `make run`, with no Jev key and no mail key set, nothing leaves your computer except
when you explicitly ask it to: `make pull` talks only to `sam.gov`, and `make stats-data` talks
only to `data.texas.gov` and USAspending's own endpoints, both sending only the queries needed
and nothing about you. Fonts and the page itself are served from your own machine.

With a Jev key set, each match, alert item or pursuit question sends your profile and the
relevant notice or partner profiles to `api.typesafe.ai` — the smallest request that answers the
question, never more. With a mail key set, the daily alert's email goes to `api.resend.com`, and
only then. Nothing is sent to either unless you've set the key that would make it possible.

## Read-only, in brief

The copy that runs at vindor.io is the same code, started with a handful of settings that make
it safe to expose publicly: `VINDOR_READONLY=1` turns off everything that writes except a
signed-in member publishing their own profile (sign-in is off there today, so nothing is
written), `TYPESAFE_API_KEY` can be set as a host secret (never checked into the repository;
Jev is not answering on vindor.io today), and `VINDOR_JEV_DAILY` caps how many questions Jev
answers in a day before the rules take over until the next one. None of that is needed for your
own copy — those three only matter once you're running a copy other people can reach.
