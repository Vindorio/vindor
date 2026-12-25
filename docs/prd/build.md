# Build: the open version of government software that failed

Status: built 2026-12-25 on branch `build-wall` (`T491`), not pushed. Slop-coded on purpose:
plain server pages, HTML forms, no Lustre. Related: open alternatives (`open-alternatives.md`),
the open-candidates list (`open-candidates.md`), and We Could've Built That (WCBT,
https://wecouldhavebuiltthat.github.io/, repo `~/github/we-couldve-built-that`), which lists the
failures with sources and says "developers pick one and build it" but has no accounts by design.

## What it is

`/build` is a wall of WCBT's published failures, one page each at `/build/<slug>`. A member
signed in with their rookery account can say they're building the open version, post links
(repo, issue, demo, doc) and post short updates. Everyone else reads.

Everything a member posts is a record in their own repository, with the WCBT page's URL as the
subject, the same convention `io.vindor.alternatives.follow` uses:

| Record | Fields | One per |
|---|---|---|
| `io.vindor.alternatives.follow` (`intent: "build"`) | `subject`, `intent`, `createdAt` | member and project (the app keeps it to one; Leave deletes them) |
| `io.vindor.build.link` | `subject`, `url` (https), `title?` (≤100), `kind` (`repo`/`issue`/`demo`/`doc`, open set), `createdAt` | post |
| `io.vindor.build.update` | `subject`, `text` (1–300 graphemes), `createdAt` | post |

Lexicons: `lexicons/io/vindor/build/`. Decoders (validate on read, never fix up):
`vindor_core/atproto/build`. Rookery checks only `io.vindor.bid.*` on write; these pass as
unknown collections, so a record from any app that fails its decoder is simply not shown.

The wall itself is WCBT's six entries hardcoded in `vindor_core/atproto/build.wall`: slug,
title, agency and one status sentence, in WCBT's words. No cost figures are copied. A record whose
subject is not one of those six pages is refused by the decoder.

## How it moves

- Write: the form post goes to `/build/<slug>/{join,leave,links,updates}`; the server writes
  the record to the member's PDS as the member (`vindor/atproto/repo`), saves the session, and
  folds the record into the local log so the page shows it at once. "Join" is a follow with
  `intent: "build"` (`vindor/atproto/follow`), not a separate record.
- Read: the stream reader subscribes to `io.vindor.build.*` and `io.vindor.alternatives.follow`
  (added to `vindor_core/atproto/jetstream.collections`), and `vindor/atproto/board` projects
  valid records into `net_follows` (where `intent = 'build'`), `net_build_links`,
  `net_build_updates`. Board version 3 replays the log once on first start.
- Sign-in scope now names the new collections. A member who signed in before this change must
  sign in again to write them (the same caveat the follow record had).

## What is not in this slice

- Proposing a failure that is not on WCBT yet (would need moderation; WCBT's own issue flow
  covers it for now).
- News to builders when someone joins or posts on their project (`notifications.md`).
- WCBT reading the join counts back onto its own pages (it is static; a JSON feed from Vindor
  would do it).
- A `make browser-check` step for the wall.
- Anything about money. No prices.
