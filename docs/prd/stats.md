# Procurement stats

Status: **superseded 2026-12-25** by `docs/prd/held-back-software.md`. The six pages measured
highway-construction bidding and said nothing about which software is held back. Pages 1, 2
and 5 (TxDOT) and the review queue are deleted; the code behind 3, 4 and 6 becomes one award
page under `/stats/open-source`. `T335`'s remaining work (the billed early/late run) is
dropped. Written 2026-12-05; epics T319, T333 done 2026-12-22.

## Why
Six statistics problems in government contracting can be worked with public data, but the
sources are scattered and often described wrongly. This puts them in one place: for each
problem, the data that can feed it, checked against the source's own documentation, and live
numbers wherever the data is open and needs no key.

## The rule
Nothing is shown as a value unless it was read from the source. Anything else is listed on
`/stats/review` with how it ended up: in the app, handled by a stated rule, left out, or
waiting for a person's verdict. In the code a catalog value is either
`Verified(value, source_url)` or `Deferred(reason, also, needs)`: two reasons it is left
out, and what would change that.

## The six pages
| # | URL | Question | Live from |
|---|---|---|---|
| 1 | `/stats/winners-curse` | How much do winners leave on the table, and does it change with the number of bidders? | TxDOT bid tabs |
| 2 | `/stats/bid-rigging` | Do the bids in a letting look independent? | TxDOT bid tabs |
| 3 | `/stats/cost-overrun` | How far do obligations grow past the base award? | USAspending |
| 4 | `/stats/contract-risk` | How do pricing type and competition relate to growth and terminations? | USAspending |
| 5 | `/stats/unbalanced-bidding` | Which bids price items far from the engineer's estimate? | TxDOT bid tabs |
| 6 | `/stats/supply-chain` | Who subcontracts to whom, and which names are the same company? | USAspending subawards |

Also `/stats` (overview), `/stats/sources` (every source with its verdict) and `/stats/review`.

## Sources, as checked on 2026-12-05
- **Live, open, no key:** TxDOT bid tabulations (Socrata `de7b-7dna` on data.texas.gov);
  USAspending API (api.usaspending.gov); NYC bid tabulations (`9k82-ys7w`, 2016 to 2021 only).
- **Source card only:** WSDOT, NYSDOT, FDOT (PDF); Caltrans (HTML, top 2 to 5 bidders);
  SAM.gov Contract Awards API and entity extract (key; 10 calls a day without a role);
  DoD MSAR (PDF); CPARS (not public); OpenCorporates (paid); SEC EDGAR Exhibit 21 (needs
  contact details in the User-Agent).
- **Corrections to the list we started from:** Austin and Chicago publish awarded contracts,
  not bids. The termination field is `action_type_code` (E, F, X), not
  `reason_for_modification`: it is USAspending's name for the contract record's Reason for
  Modification. Parent UEI is not in the public SAM extract. FSRS was retired
  on 2025-03-08. The annual SAR ended after FY2023.

## Decisions
- Same app as Matches, Search and Monitor, with real URLs (2026-12-05).
- The whole app moves to a look based on vindor.io: navy, teal, warm white, Inter and
  JetBrains Mono, fonts served from this server (2026-12-05).
- Stats data lives in its own SQLite file, `vindor-server/stats.db`, so `make reset` leaves it alone.
- A TxDOT letting is (`controlling_project_id_ccsj`, `project_actual_let_date`); a bid is a
  letting plus `bid_rank_sequence_number`.
- The live cost metric is called "obligation growth", not "cost overrun".
- Ceiling growth is shown beside it (2026-12-06): the ceiling at award is the
  `base_and_all_options_value` of the action numbered modification 0, read from one
  three-column transaction file for the cohort's year; the ceiling now is the award's
  `base_and_all_options`. It is still not called overrun: a ceiling also rises when work is
  added.
- Vendors are named in the Benford table, with a floor of 1,000 unit prices and the gap
  chance alone gives printed beside each (2026-12-06).
- No cutoff is applied to any screen. A letting's position among the others is shown
  instead (2026-12-06).
- A paper is cited only with the page that was read; a book not read is said to be not read.
- Where a source publishes no request limit, the page reports what the data pulls sent
  (`pull_log`: requests, refusals with status 429, seconds, per host and run). It states
  what was seen and infers no limit (2026-12-06).
- A fact that was an open question and has since been read at its source stays on the
  review page as "In the app", so the queue shows how each item ended.
- Two UEIs are counted as one company only when a person says so (2026-12-06). The answer
  is per group of matching names, stored in `verdict`, checked against the groups of the
  last pull (`name_match`), and undone with one click. A "same" answer files the group
  under the UEI most reports use.
- Evidence for a group is the recipient profile USAspending holds for each UEI
  (`fed_recipient`): registered name, parent, address. Companies that point to one parent
  are listed as families and still counted apart.
- The suggestion on a name card is decided by a table in code (`names.suggestion`), not by
  a model (2026-12-07, T335). Rules read from the records come first: no profile, one
  parent on record, different kinds of company. A model is asked one narrow thing, whether
  the name is distinctive (`name_reading`), and that answer decides only when the rules
  are silent. Asking a model "are these one company?" was tried first and gave coin-flip
  answers: it is the decision, and the records do not settle it. A suggestion is shown as
  a guess with its reasons and never changes a number.
- The question is asked of TypeSafe's Jev, or of a model on this computer when
  `VINDOR_JEV_ENDPOINT` names one; any other endpoint is refused (2026-12-07, T335). Only the
  registered company name is sent.
- Tests run with `TYPESAFE_API_KEY` and `VINDOR_JEV_ENDPOINT` unset, so Jev is never called
  from a test (2026-12-07, T335). A real run against hosted Jev is billed: ask before the
  first one of each kind.
- The default cohort for pages 3 and 4 is definitive contracts, NAICS 237310, awarded in
  FY2021, taken whole.
- No NYC panel: the NYC bid tabulations hold unit prices without quantities, so bids cannot
  be totalled (2026-12-05).
- The unbalanced-bidding table lists only low bids with 20 or more compared items; with
  fewer, one odd price decides the index.
- Every award in the page 3 and 4 cohort but one is firm fixed price, so page 4 compares
  competition and offers received, and says pricing types cannot be compared.
- Page 6 reads subcontract reports under NAICS 237310 prime contracts, subaward dates
  FY2021 to FY2025. A subaward is (prime award, subaward number, subcontractor UEI); reports
  repeat, so they are never added up; a subaward whose reports disagree on the amount has no
  dollars. Companies are joined only by UEI; names that match after normalising go to the
  review queue.
- Every review item has one of four outcomes (2026-12-06). The Review count in the menu is
  the number that wait for a person, so it can reach zero.
- An item row whose unit is `$/D` prices time, not work. It is stored, and left out of every
  price ratio, the first-digit count and the unbalance index (2026-12-06). Before this rule
  such rows decided the index of the 111 bids that have them.
- The rules in `items.digest` carry a version in each stored month's mark, so changing a
  rule rebuilds every month on the next `make stats-data`.
- A model's answer (Jev, or a local uzu model) is never shown as a computed number
  (2026-12-07, T335). It appears in one of two ways:
  - a **suggestion** beside something a person answers, which changes no number;
  - a **model reading**: a figure with a "Model reading" badge, the question printed
    beside it, a confidence cutoff, and its agreement rate on a sample checked by hand.
- Obligation growth is split by the reason for modification recorded on each action
  (`action_type`), over the awards whose growth is defined, so the types add up to the
  whole; terminations are counted by kind (E default, F convenience, X cause) and each
  terminated award is listed (2026-12-22, T335). Code reads the recorded type: no model is
  asked, and no type is called overrun.
- A probability is put in words at the cutoffs TypeSafe suggests to start from: 0.7 and
  above reads as yes, 0.3 and below as no, anything between as unsure.
- Early or late work is the first model reading (2026-12-22, T335). A model labels each pay
  item early, late, throughout or unclear from its description, asked twice with the options
  reversed; an answer under 0.7 or one that flips is dropped. Code computes every dollar share
  from the labels: the early-work share of the low bid, the other bids and the engineer's
  estimate, per letting. The labels cover the items that make up 90% of the bid dollars
  (`VINDOR_TIMING_SHARE`). `make stats-timing` is a dry run that prints the count and cost;
  `make stats-timing-go` is billed and refused above `VINDOR_TIMING_MAX_USD` (0.25); `make
  stats-timing-check` is the hand check of up to 50 items. Until the owner approves the billed
  run, the unbalanced bidding page shows no reading.
- The early/late question is specified in `docs/review-queue-and-jev.md`, section "Early/late
  work: Jev question" (2026-12-25, T335): only rows no rule settled are asked; an item's reading
  is shown as "unclear / needs a person" unless both orders agree at 0.7 or more; the hand check
  is 50 items stratified by label with the fixed seed `T335-timing-1`, and the reading shows no
  figure until 30 are checked; no value that depends on a model label leaves the reading panel.

## Steps (on T319)
1. Routes and the new look.
2. Stats skeleton and page 1.
3. Pages 2 and 5.
4. Pages 3 and 4.
5. Page 6.
6. Review the deferred queue; optional uzu (github.com/trymirai/uzu) as a local stand-in
   for Jev. Taken over by T333.

## Steps (on T333): settle the review queue
1. Outcomes, the review page, a page per item found in the data, flags on a letting.
2. Method items: percentiles, Benford per vendor, mobilization, ceilings, citations.
3. Source items: observed request counts, the re-read facts.
4. Name pairs: evidence, corporate families, a saved verdict.
5. One interface across the Stats pages.
6. Model suggestions for the name pairs.

## Deferred
Kept on `/stats/review` as "Left out", each with two reasons and what would change it. The
standing ones: a cutoff for "suspicious", any verdict on moral hazard against adverse
selection, a structural test for common values, the population termination rate, quantity
errors and payment timing, and whether a change was planned or fairly priced (the recorded
reason for each modification is shown; what it cannot say is left out).
