title: FAQ
description: Answers to the questions people ask most about Vindor.
status: mixed
---
These are the questions people ask most, starting with the ones answered on the homepage.

### How is this different from a SAM.gov saved search?

A saved search sends you every notice that contains the right words. Vindor reads each one
against your specific business and tells you whether to bid, team up or pass, and who to team
up with.

### Does it show notices before the RFP?

Yes. Sources sought notices and pre-solicitations sit next to solicitations on Vindor, so you
can read and respond to an agency's problem while it is still describing it in public, before a
request for proposal exists.

### Who is Vindor for?

Businesses of one to twenty people, including ones that have never won a federal contract
before. Vindor does the reading so you can spend your time on the bids actually worth writing.
See [Who it's for](/docs/who-its-for) for other kinds of readers, including developers,
agencies and researchers.

### Where does the data come from?

SAM.gov's public contract file and USAspending's award data, both published by the federal
government. Vindor pulls a new file every morning at 06:15 New York time, and a notice drops
out the same day its deadline passes. The vectors behind search are
[published](/docs/data-and-vectors) too, so anyone can rebuild the same search.

### Is my account ID my UEI?

> **Being built.** No, once accounts exist. Your UEI is SAM.gov's ID for your business. Your
> account ID belongs to your account on the AT Protocol network and never changes, even if you
> change your handle or move servers. Vindor saves your UEI inside your account as a record.
> Accounts are not open on vindor.io yet.

### Can I take my records somewhere else?

> **Being built.** Yes, once there is a record to take. Records live in your own account, not
> in Vindor's database, so any AT Protocol app can read them and you can move your account to
> another server and keep everything. There is nothing to move yet, because company accounts
> are not live on vindor.io.

### Is it open source?

Yes, under Apache-2.0. The code is on [GitHub](https://github.com/Vindorio/vindor), and these
docs say how to [run it on your own computer](/docs/run-your-own-copy).

### What does it cost to look?

Nothing. Matches, Search and the first-timer finder are open to anyone, no account needed.

## More questions

### Is Vindor free?

Looking is free for everyone, with no account, on vindor.io. [No prices](/docs/principles)
appear anywhere on the site: a match card tells you whether to bid, never what the job pays.

### What is Jev?

Jev is a hosted model Vindor asks five narrow questions about your profile, a notice and
candidate partners, to decide fit, eligibility, capacity, route and partner. Without a Jev key,
the same five questions are answered by simple rules instead, and the card says so.

### Why does it say "team up" so often?

Because most open notices are not a clean fit for one small business alone, and Vindor would
rather point you at a real partner than tell you to bid something you cannot fully deliver.
[Reading a match](/docs/reading-a-match) explains how the route is decided and where it tends
to be wrong.

### Is my data sold?

No. Vindor reads public government data and the business description you type in; it does not
sell anything about you. Once accounts exist, your records live in your own account, not in a
database Vindor can resell from.

### Who runs Vindor?

Vindor is one open source project, Apache-2.0, built in the open on
[GitHub](https://github.com/Vindorio/vindor). Anyone can read the code, run their own copy, or
contribute to it.

### How do I report a problem?

Open an issue at [github.com/Vindorio/vindor/issues/new](https://github.com/Vindorio/vindor/issues/new).
