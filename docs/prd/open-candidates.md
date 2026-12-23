# Contracts the public could build in the open

Status: draft 2026-12-22, for the owner's review. Thread `open-candidates`; epics listed under
"Work". Related: open alternatives (`docs/prd/open-alternatives.md`), procurement stats
(`docs/prd/stats.md`), the open data platform (`T379`), We Could've Built That (WCBT,
https://wecouldhavebuiltthat.github.io/).

## What it is

A Stats screen, **Build in the open**, that ranks live federal software contracts by how good a
target they are for an open-source replacement, and says why for each one in plain words. The
same list is a public JSON endpoint anyone can use.

Open alternatives starts from a company with a cited record. This starts from the contracts:
which government software is custom, locked to one vendor, held for years and coming up for
rebid soon. That is where an open project, and a small team bidding it, has the best opening.

## Who it is for

- People who want to build civic software in the open and need to know where to start.
- Small firms looking for a rebid they could bid with an open-source offer.
- Reporters and researchers: the counts and the rules are public.

## The rule

- **No prices.** No amounts, rates or values, in the data, the ranking or the page. Signals are
  counts, dates, competition codes and the text of the award.
- **A signal is a fact from public data, shown in words.** No score without its reasons.
- **No blame.** A candidate is a contract with an opening, not a failure. A contract is never
  tied to a company's cited record unless a source names that contract (open-alternatives
  attribution rule 5). When the incumbent has a WCBT entry, the page says: "This company has a
  cited record on We Could've Built That. That record does not name this contract."
- **A model reading is labelled.** Jev's answer is shown as "Model reading", with how often it
  agreed with a hand-checked sample. It never decides on its own whether a contract is listed.

## The unit

One live award (`awards` in `graph.db`, `current_end_date` after today) whose work is software:
NAICS 541511, 541512, 541519, 513210 or 518210, or a PSC starting `D` or `7`. The code list
lives once, in `vindor_core`, with the NAICS and PSC manual links next to it.

Counted on 2026-12-22 from `graph.db` (858,609 awards, actions 2021-10 to 2026-10): 47,216
live software awards at 1,430 offices. Of those, 11,821 are custom work, 19,291 had one way in,
10,259 are long holds, 19,466 end in 6 to 18 months. 18,825 have two or more of signals 1–4,
5,236 have three or more, 517 have all four.

## Signals

| # | Signal | From | Shown as |
|---|---|---|---|
| 1 | Custom work | NAICS 541511 (custom programming) or PSC for software development | "Custom software work (NAICS 541511)" |
| 2 | One way in | `extent_competed` not competed (C, B, G) or `offers` = 1 | "Not competed" / "One offer" |
| 3 | Long hold | the same UEI's first award at this office started 8 years ago or more (`start_date` reaches back before 2021) | "Same company at this office since 2016" |
| 4 | Rebid soon | ends in 6 to 18 months (`current_end_date`, else `potential_end_date`) | "Ends 2027-09: rebid likely in 2027" |
| 5 | Shared need | other offices buy work whose text is close by vector | "12 other offices buy similar work" |
| 6 | Cited record | the incumbent's UEI is in the alternatives feed, with `vendor_named` true | the sentence under "No blame" |
| 7 | Model reading | Jev: what the contract is mainly for (below) | "Model reading: custom software (0.86)" |

Rank: number of signals 1–6, ties by the soonest end date. Signal 7 filters out awards the
model reads as licences, hardware, staffing or telecom, and the page says how many it hid.
Signal 7 arrives in a later epic; until then the page lists what is built.

**Signal 5.** `make graph-neighbours` (after `make graph-vectors`) compares the vector of every
live software award's description with every other and keeps, for each, its 50 closest at
cosine 0.80 or more in `graph.db`'s `text_neighbours` table. A 5-minute sample (2026-12-22)
averaged 13 rows a text, so about 550k rows and 13 MB in all; 2.2M rows if every text hit the
cap. `make graph-neighbours-fresh` refills it so older texts learn of newer ones. The daily
build counts, for each candidate, the other offices with a live software award among those
neighbours, and the signal fires at three or more; with the cap of 50 the count is "at least".
Measured on 300 random candidates (2026-12-22): at 0.75 a pair only
shares a category ("software maintenance and support"), at 0.80 to 0.85 it is the same product
or service ("Graykey license", "Adobe Creative Cloud renewal"), above 0.90 near-duplicates.
Three other offices at 0.80 fires on about 5 to 6% of candidates (at 0.85, about 2%). Caveat:
what clears 0.80 is mostly licences, renewals and telecom, the same product at many offices,
rather than custom work; the chip will often sit on awards signal 7 later hides.
The screen names those offices: the chip opens to a list of up to 10 of them (office and
agency), closest first, then by name, never the candidate's own office. The build keeps them in
`candidate_buyers` next to `open_candidates`.

## The screen

`/stats/open-source`, in the sidebar's Stats group as "Build in the open".

- Page head: eyebrow "Stats", title "Contracts the public could build in the open", a lede
  that states the rule above in one sentence.
- Headline counts: live software contracts; % not competed; % one offer; offices buying;
  ending in 6 to 18 months. Each count links to how it was counted.
- The ranked list: office, what the award says (first line of its text), incumbent (links to
  `/company/<uei>`), end date, its signals as chips. Filters: agency, signal.
- How it was counted: the code list, the rules, the data dates, a link to the JSON.
- A link to WCBT's open alternatives list, and to an entry where signal 6 fires.

## The open data

`GET /api/open-candidates?agency=&signal=&limit=&offset=`: the same list as JSON, with each
award's signals as codes and words, the counts, the data dates and the rules' version. Public,
CORS like the other public queries, no sign-in. A case in `vindor-server/test/api_test.gleam`.
The shape is defined once in `vindor_core/api/`.

## Jev

Asked once per award, only for live software awards with at least two of signals 1–4 (18,825
today). State: the award text (short: 78 characters on average), its NAICS and PSC titles and
the office name. One question:

- choice, "What is this contract mainly for?": custom software built or maintained for this
  agency; commercial software licences or subscriptions; hosting or cloud services; IT staff,
  help desk or training; hardware or telecom; something else.

Before it runs:

1. A hand-checked sample of 50 awards with the right answer, kept in the repo.
2. A dry run that prints the request count and token estimate (`jev.estimate_tokens`) and asks
   nothing.
3. The owner's yes with the dollar figure. The dry run (`make candidates-read`, 2026-12-22):
   18,825 awards read as 18,068 distinct requests (awards with the same words are asked once),
   about 8.27 million input tokens, **about $0.35** at $0.042 a million, from the $4.99
   prepaid balance that cannot be topped up. The first guess of 300 tokens a request
   ($0.24) was low: the six option descriptions ride on every request. Answers are cached;
   asking again is free. Answers are kept in `candidate_readings`, by award, so the daily
   rebuild of the candidates does not wipe them.
4. After the run, the screen shows the sample agreement ("agreed with the hand check on 44 of
   50"). If it agrees on fewer than 40 of 50, the reading is not shown and the question is
   rewritten.

Tests never call Jev.

## Work

Each epic is 1 to 2 days; each step is one commit.

| Id | Epic | Repo | Steps |
|---|---|---|---|
| C1 (`T472`) | Candidate signals and the open data | vindor | a. Software codes and signals 1–4 in `vindor_core`, with tests on both targets. b. The server builds the candidate table from `graph.db` in the daily refresh; `GET /api/open-candidates`; `api_test` case |
| C2 (`T473`) | The Build in the open screen | vindor | a. Route, sidebar link, headline counts and the ranked list. b. Filters, "how it was counted", browser-check step at both widths |
| C3 (`T474`) | Linked with We Could've Built That | vindor + WCBT | a. Vindor: signal 6 from the alternatives feed, links to WCBT. b. WCBT (branch in `~/github/wcbt-alternatives`): the alternatives index and each entry link to the matching candidates on vindor.io |
| C4 (`T475`) | Jev reads each candidate | vindor | a. The question, the 50-award hand check, a dry run with the token estimate. b. The billed run, on the owner's yes; "Model reading" on the screen with the sample agreement |
| C5 (`T476`) | Shared needs | vindor | a. Signal 5 from the vectors: offices whose award texts are close. b. "Who else buys this" on a candidate |

Order: C1 → C2 → C3; C4 and C5 after C2.

## Not now

- Amounts of any kind.
- State and local contracts (they come with `T342`).
- Telling members when a candidate is up for rebid: that is `T340`'s notifications.
