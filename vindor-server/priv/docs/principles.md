title: Principles
description: The decisions Vindor holds to, and why.
status: live
---
These are the decisions that hold across Vindor, whatever else changes. Most of them exist
because the alternative looks exactly like the problem Vindor is trying to fix: a middleman
who controls something and will not show you where it goes.

## No prices

No price, rate, cost, subcontracting-limit or dollar figure anywhere, public or private. A
match card tells you whether to bid, team up or pass, never what the job is worth. This keeps
Vindor out of the one conversation (who gets paid what) that turns a useful tool into a
negotiation you have to trust someone else to referee.

## Public by default

Everything a member posts is meant to be a public record in their own account. The one planned exception is
watches (tracking a notice or a company privately), because a watch list shows who a company is
chasing and that is reasonably private. Everything else defaults to visible, because a system
nobody can check is a system you have to trust blind.

## Public data only

Vindor's data stops at what agencies and data providers have already published: SAM.gov,
USAspending, and similar public files. Anything scraped rather than published is treated with
more caution, not taken at face value.

## Open and rebuildable

Open models only, published vectors and recipes, and public government data fetched by scripts
that live in this repo. The idea is that nobody has to take Vindor's word for a result: the
search vectors behind Matches and the finder are [published](/docs/data-and-vectors), and anyone
can rebuild the same search from the same public files.

## IDs, not names

Companies are joined by UEI (SAM.gov's business ID) and contracts by PIID, never by matching
names. Names get misspelled, reused and duplicated; IDs do not.

## A model's answer is never shown as a computed number

Jev's answer is a probability, a suggestion, or a reading clearly marked as a model's judgement.
It is never dressed up as a fact or a computed total. A card that says "team up" is Vindor's
best guess, stated as a guess.

## Little infrastructure

One server and SQLite files on one disk, wherever that can hold. No Kafka, no Postgres, no
service added because it would be nice to have, only because a measured need says so. Less
infrastructure means less that can go wrong quietly, and less that a small operator cannot
afford to run.

## Easy to leave

This is the principle the others answer to. Vindor builds its own product and decides how it
works, the way any company does, but what your business puts into it should not be stuck there.
Your account, your profile and your records are meant to live on the AT Protocol network, not
locked in Vindor's own database (accounts are not open on vindor.io yet; see
[Your company account](/docs/your-company-account)), so moving to another server takes your
record with you. The code itself
is open source under Apache-2.0: anyone can read it, run their own copy, or fork it outright.
Vindor does not ask you to trust that it will stay good. It is built so that it does not have to
be the only place your business's record can live.
