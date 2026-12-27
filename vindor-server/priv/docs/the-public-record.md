title: The public record
description: Who did the work and where an award went, traced to public sources — some of it live today, some of it still planned.
status: mixed
---
Vindor's whole approach rests on a public record rather than a private claim: who did what, and
who won what, should be checkable against a public source, not taken on trust. Part of that
record exists today. Part of it is still a plan.

## Who won what

Vindor already builds a graph of who won what from public government data, with no money in
it and no claim beyond what the source states:

- **Award notices**, from SAM.gov's public Contract Opportunities file: who won a given
  notice, when, and under which award number. No dollar amount, no street address.
- **A notice's page** (`/notices/<id>`) already lists who has won work like it before, by name
  and date, pulled straight from SAM.gov's award notices.
- **The notice vectors are published**: anyone can download the notice vectors Vindor's search
  uses and check the work, or rebuild it from the public sources themselves (the award-description
  vectors come with the contract graph). See [Data and vectors](/docs/data-and-vectors).

> **Being built.** The contract graph is built and its queries exist, but it is not loaded on
> vindor.io yet, so those queries answer "not loaded" there.

- **Prime awards and subawards**, from USAspending's public data, joined with SBA's public
  mentor-protégé list. A company's prime contracts, who it subcontracts to, who mentors it, and
  who it's mentored by, all keyed by Unique Entity ID (UEI), never by name, so two companies
  that happen to share a spelling of their name don't get merged into one record by accident.
  This is the [contract graph](/docs/data-and-vectors); when it isn't loaded, the queries that
  read it answer with a plain "not loaded" error rather than silently fake data.

None of this traces money. It traces who won what and who subcontracted to whom — connections
that are already public, just not joined up anywhere else.

## Planned: who did the work, and where the money went

The part that doesn't exist yet is the one specific to Vindor's own role: once builders answer
a sources-sought notice in the open (see [Build in the open](/docs/build-in-the-open)) and a
contract follows from that work (see [Credit and pay](/docs/credit-and-pay)), the plan is for
that whole chain to be public too — who built it, and which dollar went to whom for doing so.

> **Planned.** No contract has gone through this loop yet, so there's nothing to show here.
> When one does, the intent is that the chain from notice to builder to payment is as traceable
> as the award data above already is, with the same rule: public by default, and no number
> invented to fill a gap.

## Why UEIs, not names

Every public source Vindor joins — SAM.gov, USAspending, SBA's mentor list — uses the Unique
Entity ID the government already assigns to a company, not its name. Names collide: two
unrelated businesses can register under similar or identical names, and the same business can
be spelled three different ways across three different filings. Joining by UEI means a
company's record on Vindor is the same company's record, not a name that happens to match.
This rule carries through everywhere Vindor connects public data, and it's one of the site's
[standing principles](/docs/principles).

## What this isn't

This isn't a prediction of who will win a notice, and it isn't a verdict on whether a company
did good work. It's a trace back to sources that were already public before Vindor read them —
SAM.gov's own notices and award postings, USAspending's own award and subaward reports, SBA's
own mentor-protégé list. Vindor adds the joining and the search; it doesn't add facts that
weren't already on the record somewhere.
