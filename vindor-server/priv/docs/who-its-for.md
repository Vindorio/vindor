title: Who it's for
description: Who Vindor is built for, and where each kind of reader should start.
status: live
---
Vindor is built for more than one kind of reader. This page says, briefly, what each one gets
out of it and where to go next.

## Small businesses and first-timers

If you run a small business and want to know whether the federal government buys what you sell,
start at [Quick start](/docs/quick-start). If your business has never won a federal contract,
[/find](/find) and its docs page, [Finding contracts](/docs/finding-contracts), are written
specifically for you: it looks for notices a newcomer has a real shot at, not just notices that
mention the right words.

## Developers who want to build government software in the open

Vindor's own code is open source, and the idea behind it goes further than finding contracts:
agencies post problems in public, and anyone can build a working answer before the paperwork
catches up. [Build in the open](/docs/build-in-the-open) and [Credit and pay](/docs/credit-and-pay)
describe how that is meant to work. [Run your own copy](/docs/run-your-own-copy) gets you a
local copy of Vindor itself running.

## Agencies

If you post sources sought notices or solicitations, [For agencies](/docs/for-agencies) explains
how Vindor reads your notices and how to read what gets built in response. [The public record](/docs/the-public-record)
shows how work and money are meant to be traced back to public data.

## Journalists, researchers and the public

Vindor's data comes from SAM.gov and USAspending, both public. [Data and vectors](/docs/data-and-vectors)
says exactly what is pulled, how often, and how to rebuild the search yourself from the same
public files. [The public record](/docs/the-public-record) is about tracing awards and, once it
exists, where contract money actually goes.

## Apps built on the protocol

Vindor's members' records, once they exist, are AT Protocol records in each business's own
account, not locked inside Vindor's database. [Records and lexicons](/docs/records-and-lexicons)
describes the record types, and [Public queries](/docs/public-queries) lists the `io.vindor.*`
XRPC queries any site can call, with CORS on, to answer questions from the same public data.

## People running their own copy

Vindor is one server and SQLite, meant to run on a single computer or a small host.
[Run your own copy](/docs/run-your-own-copy) covers the setup, the Jev key, rookery, and exactly
what leaves your computer when you run it.
