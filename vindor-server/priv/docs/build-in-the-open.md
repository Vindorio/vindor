title: Build in the open
description: An agency posts a problem, builders answer it in public, and the record of who built it stays with them.
status: planned
---
Government software usually starts with a request for proposals: a stack of paperwork, read
by a handful of firms that know how to answer it, months before any code exists. Vindor wants
a shorter path. An agency posts a sources-sought notice — "here's our problem" — and builders
start answering it the same day, in the open, with working software instead of a proposal.

None of this is built yet. This page describes the loop as it is meant to work, so builders and
agencies can see where it is going.

## The loop

1. **An agency posts a sources-sought notice.** This already happens today, on SAM.gov, and
   Vindor's finder already surfaces these notices to small businesses (see
   [Finding contracts](/docs/finding-contracts)). Nothing new is needed here.
2. **Builders gather on the notice's page.** Anyone will be able to say "I'm building an
   answer to this," the same way a company will be able to say "I'm going for this" on a
   notice once sign-in is on.
3. **They build in public repositories.** Issues, pull requests, commit history: the ordinary
   way open source gets built, pointed at a government problem instead of a side project.
4. **They post links and updates as records in their own accounts.** Not into a Vindor
   database — into their own AT Protocol repository, the same place a profile or a teaming
   post lives (see [Records and lexicons](/docs/records-and-lexicons)). A follow record and two
   record types of its own carry this:
   - "I'm building this" — an `io.vindor.alternatives.follow` record with `intent: "build"`. Deleting it means leaving.
   - `io.vindor.build.link` — a URL with a kind (`repo`, `issue`, `demo`, `doc`) and an
     optional title.
   - `io.vindor.build.update` — a short status note, up to 300 characters.
5. **The agency sees working software before the RFP exists.** Instead of reading a promise
   about what a vendor could build, it reads a demo of what builders already have.

> **Planned.** The record types above exist as lexicons today (`io.vindor.alternatives.follow`,
> `io.vindor.build.link`, `.update`), but Vindor does not yet serve the `/build` pages that would read them.
> Nothing writes or reads these records on vindor.io right now.

## Where the list of problems comes from

The seed list is not Vindor's own research. It reuses [We Could've Built That
(WCBT)](https://wecouldhavebuiltthat.github.io/), a public list of government software
projects that failed, each with sourced facts about what went wrong. WCBT says "developers
pick one and build it"; Vindor's planned `/build` wall adds the part WCBT doesn't have:
accounts, so a builder can claim a project, post links to their work, and post updates as it
progresses. Every project page on Vindor would link back to its WCBT entry and copy none of
WCBT's claims — the facts about what failed stay on WCBT, and Vindor only adds who is now
building the replacement.

WCBT itself doesn't read any of this back yet. If it ever wants to show "N people are building
this" on its own pages, that is separate work, on WCBT's side, not Vindor's.

## How credit works

Credit is not a leaderboard Vindor keeps. It's the fact that the follow, link and update records
above live in *your* AT Protocol repository, not Vindor's database. Anyone, including a hiring
manager or a contracting officer, can look at your account and see exactly what you built, when,
and on which project — without asking Vindor for permission and without Vindor being able to
quietly remove the record. If you ever move your account to a different server, those records
move with you.

This is the same idea that runs through the rest of Vindor's design: the record of your work is
yours, not the platform's. See [What Vindor is for](/docs/what-is-vindor) for the fuller version
of that argument, and [Credit and pay](/docs/credit-and-pay) for how the money side is meant to
work once a build turns into an actual contract.

## What this doesn't cover

- **Getting the contract.** Building a working demo is not the same as being the entity that
  signs a federal contract and gets paid for it. That's [Credit and pay](/docs/credit-and-pay).
- **Proposing a new failed project.** WCBT's own process — a pull request or an issue on its
  repository — is still how a project gets added to the list. Vindor doesn't duplicate that.
- **Notifications.** Nothing here emails a builder when a project they joined gets a new
  update. That depends on work Vindor hasn't built yet.
