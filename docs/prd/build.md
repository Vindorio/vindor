# Build

Status: planned, not built. Epic `T491`. Related: We Could've Built That (WCBT,
https://wecouldhavebuiltthat.github.io/, repo `~/github/we-couldve-built-that`) and open
alternatives (`docs/prd/open-alternatives.md`, `T470`), whose `io.vindor.alternatives.follow`
record set the pattern this reuses.

## What it is

WCBT lists failed government software projects with sourced facts and says "developers pick one
and build it" — but has no accounts. This adds the collaboration half **inside Vindor**: a page
per failed project where a signed-in rookery account can say "I'm building this", post links
(repo, issue, demo), and post short status updates. Plain server-rendered HTML, the shape of
`/`, `/find`, `/notices/:id` — no Lustre.

## The three records

Each is a record in the member's own repo, namespace `io.vindor.build.*`, read back off
rookery's stream like every other Vindor record:

- `io.vindor.build.join` — one per member per project; leaving deletes the record (like unfollow).
- `io.vindor.build.link` — `url`, optional `title`, `kind` (`repo`, `issue`, `demo`, `doc`).
- `io.vindor.build.update` — short status text, 300 graphemes.

`subject` on every record is the WCBT entry URL
(`https://wecouldhavebuiltthat.github.io/projects/<slug>/`), the same convention
`alternatives.follow` already uses.

## Pages

- `GET /build` — the wall: all WCBT projects with counts (builders, links, updates), and the
  most recent updates across projects.
- `GET /build/:slug` — one project: the WCBT summary and link out, builders, links, updates.
  Signed in: Join/Leave, add a link, post an update. Signed out: a link to sign in.

## The seed wall

The projects are the entries WCBT already publishes, copied into core as a small hardcoded list
(slug, title, agency, one-line what-broke, WCBT URL) — no new claims, no cost figures.

## Scope caveat

Adding `build.collections` to the sign-in scope widens what Vindor asks rookery for, the same
way `alternatives.follow` did: a member signed in before this ships has to sign in again before
they can join, link, or post an update.

## What this does not do

- No "propose a failure" flow — WCBT's own pull-request process is still how a project gets
  added to the wall.
- No email to builders when a project they follow gets news; that waits on the notifications
  work (`docs/prd/notifications.md`, `T340`) the same way open alternatives' did.
- WCBT itself does not read join/link/update counts back. If it ever wants to show "N people
  building this", that is a separate piece of work on the WCBT side.
- No prices, rates or subcontracting-limit fields (standing rule).

## Where it lives

All in Vindor: `vindor-core` for the record types, decoders and the seed wall; `vindor-server`
for the projection tables and the `/build` pages; `vindor-web` for one sidebar link. No changes
needed in WCBT or rookery.
