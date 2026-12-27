title: Records and lexicons
description: What each io.vindor.* record type is, who writes it, and where each one stands — live, being built, or only planned.
status: mixed
---
Every Vindor record type is a lexicon: a schema with an ID like `io.vindor.teaming.profile`,
published in the open under `lexicons/io/vindor/` in Vindor's own repository. That naming is
deliberate, not cosmetic.

## Why records live in your own account

Vindor runs on the AT Protocol, the same network Bluesky is built on.
[Its ethos](https://atproto.com/articles/atproto-ethos) is generic hosting, apps that own their own schemas, and
data that stays open no matter which app wrote it. In practice, for Vindor, that means:

- **Hosting is generic.** Your account lives on rookery, Vindor's AT Protocol account server,
  but rookery is just a place your account's data is kept — it isn't Vindor's database.
- **The schema is Vindor's, the data is yours.** An `io.vindor.teaming.profile` record is
  defined by Vindor (hence the `io.vindor.*` namespace: ownership is baked into the ID), but
  it's written in *your* repository. Nothing about owning the schema means Vindor owns the
  record.
- **It stays open.** Anyone can read a public record you've written, and if you ever move your
  account to a different server, the record moves with it. Vindor loses nothing by someone
  leaving, because Vindor never held the record to begin with.

## Teaming: `io.vindor.teaming.*`

> **Being built.** The code that writes and reads them is merged, but sign-in is off on
> vindor.io, so nobody can write one there yet. The public queries that read them back work and
> answer with empty lists for now.

- **`profile`** — your company's capabilities, NAICS codes, certifications, states you can
  perform in, your UEI if registered, and whether you've won a federal contract before. One
  per account, written when you publish your profile.
- **`lookingFor`** — "I can be X, I'm looking for Y": a public teaming post, optionally tied to
  one SAM.gov notice. This is what powers "I'm going for this" on a notice page.
- **`interest`** — "I'm in": raising a hand on someone else's `lookingFor` post, with the role
  you'd take and an optional note. Written and read the same way as `lookingFor`: the page
  shows who has raised a hand on each post, and the button to raise or withdraw your own.
- **`team`** — a team, declared by its lead, naming who's on it and whether it's forming,
  submitted, won, lost or disbanded.
- **`membership`** — the other half of joining a team: your own record saying you accept your
  place on it. A team's member list isn't real until the member's own `membership` record
  confirms it — the lead can't just claim you. The page shows each listed member as "invited"
  until their own `membership` record lands, then "confirmed"; the lead can move the team
  through its statuses, and a listed member can accept their place or leave.

## Open alternatives: `io.vindor.alternatives.follow`

> **Being built.** The code is merged, but the open-alternatives pages are hidden in the app
> for now, and following needs sign-in, which is off on vindor.io.

One record, `follow`, with an `intent` of `follow`, `team`, or `build` (the build wall below
uses the same record for "I'm building this" rather than a record of its own).

## Building in the open: `io.vindor.build.*`

> **Planned.** The lexicons are defined; no server code reads or writes them yet, and there's
> no `/build` page on vindor.io. See [Build in the open](/docs/build-in-the-open).

- "I'm building this" — an `alternatives.follow` record with `intent: "build"`. Deleting it means leaving.
- **`link`** — a URL you're posting about your build: a repo, an issue, a demo or a doc.
- **`update`** — a short status note, up to 300 characters.

All of these point at the same thing, the URL of the project's page on We Could've Built That,
the same convention `alternatives.follow` uses.

## Bidding: `io.vindor.bid.*`

These lexicons — company, past performance, key people, certifications, requirements, and bid
package — are **not in this repository**. They're bundled in rookery, Vindor's account server,
a separate project. If you're building something that reads or writes bid records, look there,
not here.

## Government data: `io.vindor.gov.*`

This namespace holds *queries*, not record types a person writes — the contract-graph searches
described on [Public queries](/docs/public-queries). There's no `io.vindor.gov` record a member
publishes to their own account.

## Finding the actual fields

This page describes each record in plain words. The exact fields, types and limits are in the
JSON itself, under `lexicons/io/vindor/` in the repository — that file is the source of truth,
not this page.
