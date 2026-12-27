title: Records and lexicons
description: What each io.vindor.* record type is, who writes it, and where each one stands.
status: live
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

## How a record type gets here

Every record type follows the same five steps, written down in
[CONTRIBUTING.md, "Adding a record type"](https://github.com/Vindorio/vindor/blob/main/CONTRIBUTING.md):
the lexicon and its decoder; the states it can put an account in, folded into the board; the
actions that write it; the query that reads it back; the page that shows every state and offers
every action. A type is not "live" until all five exist, with a test on each.

Step zero, before any of that, is to reuse: check `app.bsky.*`, `com.atproto.*` and
`community.lexicon.*` first. An existing record is used only if its subject type fits, its
fields carry everything Vindor needs to query on, and showing it in a Bluesky client would not
mislead anyone. For today's types the verdicts were:

| Record | Verdict | Why |
|---|---|---|
| `teaming.profile` | keep | `app.bsky.actor.profile` has only name, bio and avatar: no NAICS, UEI, certifications or states |
| `teaming.lookingFor` | keep | a `feed.post` would lose role, notice reference and expiry, the fields everything queries on |
| `teaming.interest` | keep | a `feed.like` loses role and note, and would show wrongly in Bluesky clients |
| `teaming.team` | keep | `graph.list` plus `listitem` has no status, notice or roles, and reads as a Bluesky curation list |
| `teaming.membership` | keep | two-sided consent is how the protocol works: you can only write your own repository |
| `alternatives.follow` | keep | `app.bsky.graph.follow` needs a DID as subject; a page is not an account, and it would pollute a member's Bluesky follows |
| `build.join` | **folded into `alternatives.follow`** | same shape (a URL and a date); it is now a follow with `intent: "build"` |
| `build.link` | keep | `bookmarks.bookmark` holds one subject; a link needs two URIs and a kind |
| `build.update` | keep | a `feed.post` would need the `app.bsky.feed.post` scope and mean reading every post a member makes |

## Teaming: `io.vindor.teaming.*`

> **Built end to end.** Writing, reading and the page all work and are tested; the one thing
> left is sign-in, which is off on vindor.io, so nobody can write one there yet.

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
- **Notifications** are a query, not a record type: interest raised on your own `lookingFor`
  posts, a team that lists you with no `membership` of your own yet, and a `membership`
  confirming your place on a team you lead, read straight off the board tables above. There
  is nothing of its own to write or store.

## Open alternatives: `io.vindor.alternatives.follow`

> **Built end to end.** Writing, reading and the page all work and are tested; the one thing
> left is sign-in, which is off on vindor.io, so nobody can write one there yet.

One record, `follow`, with an `intent` of `follow`, `team`, or `build`. The build intent
below uses the same record rather than a separate type.

## Building in the open: `io.vindor.build.*`

> **Built end to end.** Writing, reading and the page all work and are tested; the one thing
> left is sign-in, which is off on vindor.io, so nobody can write one there yet.

- "I'm building this" — an `alternatives.follow` record with `intent: "build"`. Deleting it means leaving. This replaced `build.join`, which had the same shape.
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
