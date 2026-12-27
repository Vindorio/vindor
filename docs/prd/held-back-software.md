# Held-back software: long-running contracts the record shows going badly

Status: draft 2026-12-25, for the owner's review. Outcome statement:
`docs/prd/outcomes/stats-held-back-software.md`. Extends `docs/prd/open-candidates.md`
(Build in the open, `/stats/open-source`). Supersedes the six pages of `docs/prd/stats.md`.

## Why
The owner, 2026-12-25: "I want people to be able to find long-term contracts that have been
privately done by government contractors that people aren't happy with. Like, how did Code
for America work? They went and rebuilt software and it was good to do that in a lot of
cases. This is the most important question to answer now."

The Stats pages measure highway-construction bidding (TxDOT bid tabs, NAICS 237310). They say
nothing about which government software is held back. Build in the open already lists 47,216
live federal software awards by custom work, one way in, same company 8+ years and rebid soon,
with no prices. It lacks the other half: **not going well**.

## The goal
A visitor can find a specific federal software effort that has run longer than planned or is
on record as troubled, see the evidence in the source's own words, and make the call
themselves. Vindor shows no score and never says "failed".

## Decisions
- **Extend Build in the open; no third list.** A new Stats page per question is what made the
  current pages read as random measurements.
- **Two new signal groups** on the list: *ran past its plan* (from dates) and *on record*
  (from outside sources).
- **Pages 3, 4 and 6 stop being pages.** Their code becomes one award page,
  `/stats/open-source/<award key>`: a timeline of end-date moves (was page 3), how it ended and
  the follow-on's competition (was page 4), who did the work under it, by UEI as the prime
  reported them (was page 6).
- **Pages 1, 2, 5 (TxDOT) and the review queue are deleted.**
- **No dollars at all, not even a growth ratio.** The rule is not moving (`docs/roadmap.md`);
  graph.db has no dollar columns; a ratio is still a price figure; and obligation growth on
  incrementally funded IT services is mostly planned funding. Time past plan is the overrun
  that matters here. `filter-awards.py` using dollars only to cut rows stays the one exception.
- **No likelihood score.** Rows sort by tier (on record, then ran past its plan, then the
  existing opening signals, then soonest end date), never by a shown sum. Every row shows its
  reasons as chips.
- **Interest (`io.vindor.alternatives.follow`, `intent: "build"`) is shown, never ranked.**
- The list gets a **live / ended** switch. Ended is where stalls show up.

## Signals, ranked (weights are experimental; the hand check below sets them)
| # | Signal | Source / field | Have it? | Wt | False positive |
|---|---|---|---|---|---|
| 1 | Agency CIO rates the investment high risk | IT Dashboard CIO rating, joined to awards by PIID only through its contracts feed | New ingest. Open data; check it still publishes | 3 | Self-reported; expect misses more than false alarms. Judges the program, not the vendor |
| 2 | Terminated for default or cause (E, X) | `action_type_code` | stats.db has it for NAICS 237310 only; `filter-awards.py` COLUMNS drops it | 3 | E is rare and often disputed. F (convenience) gets weight 1: usually budget or consolidation |
| 3 | GAO or IG report names the system | gao.gov, oversight.gov | Documents a person reads, kept as a cited WCBT entry | 3 | About governance, not this contract; or old and fixed. Attaches only if the report names the contract or system (open-alternatives rule 5) |
| 4 | Ran past its plan: latest `period_of_performance_current_end_date` later than the first-seen `period_of_performance_potential_end_date` | Transaction CSVs (both columns in COLUMNS) | No new pull if the monthly `awards-*.csv` are still on disk; `data/` here holds only `graph.db.gz` | 2 | For awards started before FY2022 "first seen" is not the original. Placeholder dates (2099). Planned bridges (FAR 52.217-8) |
| 5 | Back to the same company after a slip: next award at the same office, close text (`text_neighbours` cos ≥ 0.85), same UEI, starting within 6 months of the old end | graph.db | Have it | 2 with #4, 1 alone | Alone, it is also what success looks like |
| 6 | Extension count without option exercises (G and admin types excluded) | `action_type_code` + end-date changes | Needs #2's pull | 1 | Incremental funding inflates raw mod counts. Never use raw `modification_number` counts |
| 7 | Scope drift: transaction descriptions move away from the base text (Model2Vec) | `transaction_description` | Have it | 0, hypothesis | Mod text is mostly boilerplate; measures clerk habits. Test, don't rank |
| 8 | Sustained bid protest | GAO protest decisions | Documents | 1 | Contention over the buy, not failed delivery |

Filters, not scores: software codes (the `vindor_core` list), one way in, long hold.

Rejected: FITARA scorecards (agency-wide; the outcome excludes whole-system scores); 18F/USDS
writings and CfA case studies (background a person reads, not per-award data).

## The Code for America analogy
| What made their cases good | Seen in award data? |
|---|---|
| Long-running incumbent system | Yes: start date, award chain, same UEI |
| Bought with little competition | Yes: extent competed, offers |
| Public-facing, high-volume service | No; only a labelled model reading on the text, or a list of benefit offices a person keeps |
| Poor usability, people harmed | No. Needs outside research of the kind CfA did by watching people apply |
| State or local system | Mostly invisible; USAspending is federal. Waits on `T342` |
| The government invited them in | No, and it mattered most |

CfA often wrapped rather than replaced (GetCalFresh was a front door into the state's system).
Award data finds the system and who holds it; it cannot say people are unhappy. Signals 1–3 can.

## Default cohort
Software codes; award types C and D (delivery orders carry most federal IT work; A and B are
mostly licence buys); planned or actual length 36+ months; actions FY2022–FY2026, which
graph.db holds. FY2019–2021 would need an older pull: skip until the experiment says otherwise.

## First experiment (before any build)
1. From graph.db plus the transaction CSVs: cohort NAICS 541511/541512, types C and D, start
   on or before 2021-09-30. Flag signals 4 and 5; count both. A person reads 20 flagged and 20
   unflagged awards through `usaspending_permalink` and marks each troubled / fine / can't
   tell. It works if about 8 of 20 flagged look troubled and clearly fewer unflagged do.
   Recall check: do the contracts behind WCBT's six entries light up?
2. For flagged awards only, `POST https://api.usaspending.gov/api/v2/transactions/` with
   `{"award_id": <generated_internal_id>, "limit": 100, "sort": "action_date"}` for
   `action_type` per mod. Log in `pull_log`. If the CSVs are gone, use
   `POST /api/v2/bulk_download/awards/` as `fetch-awards.sh` does, with `prime_award_types:
   ["C","D"]`, and add `action_type_code` to COLUMNS.
3. Pull the IT Dashboard contracts feed; count PIIDs that match graph.db exactly. That number
   decides whether signal 1 is usable.

## Risks
- **Vendor attribution:** join only by UEI or PIID. Never match IT Dashboard or GAO vendor
  names to awards. A record attaches to a contract only when the source names that contract.
- **Modification data:** for older awards mod 0 falls before the window; placeholder dates;
  blank action types. The page says "first seen in FY2022".
- **Survivorship:** an effort quietly ended with no successor looks like a success; anything
  stopped before FY2022 is invisible. Say so on the page.
- **"Not happy" is a person's judgement.** The page shows dates and cited sources; only
  signals 1–3 carry dissatisfaction, in the source's words. Any model reading goes through the
  labelled path in `docs/prd/stats.md` and never ranks on its own.

## Work
| Step | What | Who |
|---|---|---|
| 0 | Delete the TxDOT pages (1, 2, 5), the review queue and name-matching | implementer |
| 1 | The first experiment, steps 1–3 above; the owner reads the 40 awards | owner + scout |
| 2 | `action_type_code` into `filter-awards.py` COLUMNS | quick-coder |
| 3 | Signals 4 and 5 in `vindor_core/candidates.gleam` and `vindor-server/src/vindor/candidates.gleam`; the live/ended switch | implementer |
| 4 | The award page from `stats/federal_pages.gleam` and `stats/supply.gleam`; remove pages 3, 4, 6 | implementer |
| 5 | IT Dashboard PIID join, if step 1.3 matches enough | implementer |
| 6 | PRD, `docs/prd/stats.md` status line, `docs/roadmap.md` | main |

## Not now
Amounts of any kind. State and local (`T342`). A score. Naming a vendor the source does not name.
