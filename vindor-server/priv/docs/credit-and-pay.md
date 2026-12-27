title: Credit and pay
description: Vindor is meant to be the front door that holds the contract, while the record of who did the work and where the money went stays public.
status: planned
---
None of this is built. This page says how Vindor is meant to handle the contract and the money
once builders have working software, so the vision is written down before it's code. It does
not state a price, rate or dollar figure anywhere — that's a standing rule for this whole site,
and it applies especially here, where the temptation to invent a number is strongest.

## The front door, not a wall

Government contracting puts a wall of paperwork in front of every developer who wants to help:
certifications, past-performance write-ups, a SAM.gov registration, proposals written for
people who evaluate proposals rather than code. Most of the people who could build the answer
never clear that wall.

Vindor's role is to be the one front door instead of many walls. One entity holds the
registration and signs the contract; the certification work happens once, at that door, instead
of being repeated by every small team that wants to contribute. Builders who work on a project
under [Build in the open](/docs/build-in-the-open) don't need their own SAM.gov registration to
take part — only the entity that ultimately signs does.

## What stays public

Holding the contract is a different thing from hiding where the money goes. Every dollar that
moves because of work done through Vindor is meant to be traceable: who built the thing, and
who got paid for which part of it. That's the difference between a front door and a
middleman that quietly keeps a cut and shows nobody anything — see
[The public record](/docs/the-public-record) for how "public by default" is meant to apply to
money specifically, once there is money to show.

This is also why identity and work history live on each builder's own AT Protocol account
rather than in a Vindor database: the public record of who built what doesn't depend on Vindor
agreeing to keep showing it.

## How builders are credited

The credit trail starts with the records a builder posts in their own repository while
building in the open (an `io.vindor.alternatives.follow` with `intent: "build"`, plus
`io.vindor.build.link`, `.update` — see
[Build in the open](/docs/build-in-the-open)). When a project built this way becomes a real
contract, the plan is for that same public trail to be the basis for who gets paid for what:
the work that's visible is the work that gets credited, not a private allocation decided behind
closed doors.

## Easy to leave

A builder who stops liking how Vindor runs doesn't lose their work. Their join, link and update
records live in their own account, on the AT Protocol network, not inside Vindor. They can
stop using Vindor entirely and keep every record of what they built and
when. Nothing about contributing to a project built through Vindor requires signing away the
record of having done it.

## Open questions

These are real, unresolved questions, not a list to be answered later with marketing language.
They're here because the honest answer right now is "not known yet," and that's more
useful to a reader than silence.

- **If the software is already free, what is the contract paying for?** Likely candidates are
  hosting, security work, ongoing support and changes after the initial build — but that isn't
  decided, and it changes what "getting paid" means for a builder.
- **Security approval.** An agency needs to clear software for its own use (an authority to
  operate) before it can run it, even once the software works and is free. That approval
  process may be a bigger obstacle than the certification wall this page is trying to remove.
- **Which entity signs, and what it needs.** Whoever holds the Vindor front door needs its own
  SAM.gov registration and whatever certifications actually turn out to be required. Which
  those are, and whether Vindor itself needs to hold them, isn't settled.
- **Small-business pass-through limits.** Contracts set aside for small businesses can limit how
  much of the work's value is allowed to pass through to subcontractors. If Vindor sits between
  the contract and the builders who did the work, that limit could constrain the whole model
  directly, not just around its edges.
- **Does holding every contract make Vindor a middleman anyway?** Routing every contract and
  every dollar through one front door is still one entity in the middle, even if the record is
  public and anyone can leave. The honest answer is that being easy to leave, and being public
  about where money goes, is the mitigation — not a claim that there's no middleman at all.
