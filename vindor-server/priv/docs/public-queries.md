title: Public queries
description: Every XRPC query Vindor answers today, its parameters, an example curl, and what comes back.
status: mixed
---
Vindor answers a handful of AT Protocol XRPC queries over plain HTTP, GET only, with
`access-control-allow-origin: *` — any site may read them from the browser, with no key and no
sign-in. An error is always the same small shape:

```json
{"error": "SomeErrorCode", "message": "A plain sentence about what went wrong."}
```

## The first-timer finder

`GET /xrpc/io.vindor.breakin.findNotices` answers "which open notices does a company with no
federal track record have a real shot at, and why."

| Parameter | What it is |
|---|---|
| `q` | What the company does, in plain words (`office cleaning`). Required unless `naics` is given |
| `naics` | NAICS codes to include, matched on the 4-digit industry group. Repeat the key for more than one |
| `state` | Two-letter state. Notices performed there rank higher; others still come back |
| `certifications` | The searcher's certifications (`small`, `8a`, `wosb`, `edwosb`, `sdvosb`, `vosb`, `hubzone`, `indian`, `sdb`), compared against each notice's set-aside. Repeat the key |
| `limit` | 1 to 100, default 25 |

```sh
curl 'https://vindor.io/xrpc/io.vindor.breakin.findNotices?q=office+cleaning&state=TX&limit=5'
```

The answer has the search words used, the industries they were taken to mean, and a list of
notices, each with a score, reasons (what the notice says, never a prediction of who wins),
cautions, the certifications a partner would need, days left, and how many members have posted
"I'm going for this" on it.

## Teaming

Two queries answer from what members have published to their own AT Protocol accounts.

`GET /xrpc/io.vindor.teaming.searchPartners` finds people and companies worth teaming with.

| Parameter | What it is |
|---|---|
| `notice` | SAM.gov Notice ID. Fills in NAICS, set-aside and state when those aren't given |
| `naics`, `states` | Narrow the search |
| `seeking` | The role you want filled: `prime`, `sub`, `partner`, `mentor` or `protege` |
| `certifications` | Your certifications, checked against set-aside eligibility |
| `q` | Free text, matched against summaries and capabilities |
| `limit` | 1 to 100, default 25 |

```sh
curl 'https://vindor.io/xrpc/io.vindor.teaming.searchPartners?notice=01236ae49fa24e1091767a1523c5363b&seeking=sub'
```

Each result in `members` carries why it matched (`"posted on this notice"`, `"same NAICS
561720"`, `"works in TX"`). The answer also has a `primes` array, which stays empty until public
subaward data is joined in — a later stage of this same work. There are no members on
vindor.io yet, so both `searchPartners` and `getNotice` answer with empty lists there.

`GET /xrpc/io.vindor.teaming.getNotice?notice=<id>` returns one notice and the `at://`
addresses of the posts and teams on it. `notice` is required.

```sh
curl 'https://vindor.io/xrpc/io.vindor.teaming.getNotice?notice=01236ae49fa24e1091767a1523c5363b'
```

## The contract graph

> **Being built.** These six are served, but the graph is not loaded on vindor.io today, so
> each answers 503 GraphNotLoaded there.

Six queries search awards, subawards and mentor-protégé agreements joined from public data (see
[Data and vectors](/docs/data-and-vectors) and [The public record](/docs/the-public-record)).
The four searches (`searchCompanies`, `findRecompetes`, `findOffices`, `findMentors`) take
`limit` (1 to 50, default 20); `suggestNaics` takes only `q`, and `getCompany` takes only
`uei`. They all answer any site.

| Query | What it answers |
|---|---|
| `GET /xrpc/io.vindor.gov.searchCompanies?q=…&role=…` | `role=prime`: primes that subcontract work like this out. `winner`: companies that win it as primes. `sub`: companies hired as subs. `notice=<id>` can replace `q` |
| `GET /xrpc/io.vindor.gov.findRecompetes?q=…` | Prime contracts like this ending 6 to 18 months out: the incumbent, its most-used subs, the office, and open notices that may be the follow-on |
| `GET /xrpc/io.vindor.gov.findOffices?q=…` | Offices that buy the most work like this, and how open they are: share set aside, share won by small firms, share won by firms new to the office, median offers received, open notices now |
| `GET /xrpc/io.vindor.gov.findMentors?q=…` | SBA-approved mentors whose own contracts read like this, with their protégés |
| `GET /xrpc/io.vindor.gov.suggestNaics?q=…` | Industry codes that fit, each with how many close open notices and awards are filed under it |
| `GET /xrpc/io.vindor.gov.getCompany?uei=…` | One company: its links (who it subs to and for, mentors, protégés, its parent, buying offices), its newest prime contracts, the open notices closest to its work, and companies like it |

```sh
curl 'https://vindor.io/xrpc/io.vindor.gov.getCompany?uei=ABC123XYZ789'
```

**When these answer 503.** The contract graph is a separate file Vindor loads at startup, and
it doesn't have to be loaded for the rest of the site to work. When it isn't loaded, every
query in this section answers `503` with `{"error": "GraphNotLoaded", ...}` instead of
pretending to have an empty answer. Check whether the graph is loaded before relying on these
in a script that runs unattended.

## What none of these promise

None of these queries predicts who will win a notice, and none states a price, an award amount
or any other dollar figure — that's a standing rule across all of Vindor, not just these
queries. A reason describes what a notice's text says or what public award data shows, nothing
more.
