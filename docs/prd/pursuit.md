# Vindor rebuilt in Gleam: the pursuit workspace

Status: epic 1 built 2026-12-07 (T337). Epics 2 to 5 are planned, not started, except one piece of
epic 4: in-app news for members who follow an open-alternatives entry (2026-12-22, on a branch).

## Why

Finding a notice is the start. The product is seeing it through: tracking it, deciding
whether to pursue, lining up a prime or a partner, putting the bid together, and learning
from the result, with Jev's reading at each step. In the owner's words: "seeing a plan
through to fruition with Jev's help/guidance along the way".

This repo is where that is built. It already had notice ingest, vector search on this
computer, the daily alert and five Jev questions, all for one user. It saved no decision:
Jev's answer was worked out again on every page load, and the only tracking was a star.

## What was found before starting (2026-12-07)

- The Rails app (`vindor/portal`) has about 6,800 lines of Ruby in its makegov pipeline:
  13 jobs that call the Tango API. Its hard limit is the Tango quota, 250 requests a day,
  shared by production and staging. It ran out on 2026-08-08.
- Rails has no vector search and no model verdict. Its vectors live in the separate finder
  app (pgvector on Railway). Its matching is a fixed weighted score.
- The Rails repo's `AGENTS.md` bans a board or pursuit pipeline "permanently". This repo
  builds one on the owner's instruction of 2026-12-07. The ban stays in that repo.

## Decisions (owner, 2026-12-07)

1. "Held a prime" means both things: you were the prime on this work before, and you have
   a prime (or partner) lined up now. A pursuit records both.
2. A pursuit ends at the award result: won or lost. Passed (no bid) is the other way out.
3. The rebuild grows this repo. No new repo.
4. Order: pursuits, then Jev's guidance, then the makegov pipeline, then notifications,
   then accounts.

## The epics (thread `vindor-rebuild`)

| # | Epic | Task | Done when you can | Needs from the owner |
|---|---|---|---|---|
| 1 | Pursuits: track a notice to its result | T337 | Track a notice, move it through stages, see its history | Nothing |
| 2 | Jev guides each pursuit stage | T338 | See Jev's reading, the reasons and the next step at each stage | Nothing |
| 3 | makegov pipeline in Gleam | T339 | Get notices from Tango; see who holds the work now and whether you held it | A Tango key and a daily cap |
| 4 | Notifications follow your pursuits | T340 | Get an email when a tracked notice changes or a deadline nears, on a daily timer | A Resend key for real sends |
| 5 | A paid user can sign in | T341 | Sign in, on a hosted copy, and pay | Hosting and price |

Each epic gets its own short plan before it starts.

## Epic 1: what a pursuit is

One notice you decided to follow, with a stage, three facts, and a history.

### Stages

| From | May go to |
|---|---|
| Tracking | Pursuing, Passed |
| Pursuing | Bid ready, Tracking, Passed |
| Bid ready | Submitted, Pursuing, Passed |
| Submitted | Won, Lost, Bid ready |
| Won | Submitted |
| Lost | Submitted |
| Passed | Tracking |

- Forward one step, or back one step to fix a mistake.
- Passed is open while a bid can still go in. A passed notice can be picked up again.
- A result can be taken back to Submitted.
- The table is `moves` in `vindor-server/src/vindor/pursuit.gleam`. The server refuses any other
  move and says which moves are open. No model is asked what stage comes next.

### Facts (filled in by hand until epic 3 reads them from data)

- Your role: prime or subcontractor.
- Your prime or teaming partner: a name, and whether they are secured.
- Whether you held this work before, as the prime.

### The saved reading

When tracking starts, the judgement the Matches tab shows is stored with the pursuit:
route, fit, eligibility, capacity, the partner picked, and who gave it. Jev's answer
carries the model's versioned name. When Jev is off or its call fails, the rules answer
and the stored row says so, with the reason. A rules answer is never stored as Jev's.

The reading is kept as it was. It moves no stage. Its purpose is epic 2 and later: set
what was said at the start beside what happened at the end.

### History

Every stage move, change of facts, note and reading, with its time, newest first.

### Stars

Stars became pursuits. Each star turned into a pursuit at Tracking and kept its reminder
flags; the `stars` table is gone. The alert's 7-day and 2-day reminders now cover open
pursuits (Tracking, Pursuing, Bid ready).

### Tables

`pursuits`, `pursuit_events`, `evaluations`. Each has an `owner` column holding the
constant `local`, so epic 5 can add accounts without rebuilding them.

## Epics 2 to 5, in short

- **2, Jev guides each stage.** Today one question asks Jev the whole decision ("What
  should the business do about this notice?"). The name-matching work of 2026-12-07 showed
  that asking a model the decision gives coin flips. Jev will answer narrow questions about
  the notice text (for example: does it require a site visit, bonding, past-performance
  references), and code will turn the answers into the next step and a checklist. Checked
  against `make eval`. Each pursuit is a waggle run (decided 2026-12-11): stage changes,
  Jev's answers and your decisions are its events, kept in a SQLite table, and the history
  is read back from the run.
- **3, makegov pipeline.** A Gleam Tango client (key in a header, the quota read from the
  response headers, paging, retries), the opportunity feed with an upsert path (today's
  ingest assumes a complete file and closes whatever is missing), the incumbent brief, and
  your past prime contracts by UEI. Kept under a daily request cap the owner sets.
- **4, Notifications.** A daily timer inside the server; an email when a tracked notice is
  amended, with what changed; reminders by stage.
- **5, Paid user.** Sign-in, a user on every row, hosting, Stripe.
  The alert side of this is sketched in the daily alert's own plan.

## Decisions that wait

1. The Tango key: share production's 250 requests a day with a local cap, or a separate
   key. Asked when epic 3 starts.
2. Where the hosted copy runs, and whether vectors stay in SQLite or move to Postgres.
   Asked when epic 5 starts.
3. Price and plan.

## Not in epic 1

- No guidance beyond the first reading. No checklist.
- No data fills the facts: the incumbent and your past prime work come with epic 3.
- No email about a tracked notice changing.
- No result analytics: there is one user and no finished pursuit yet to count.
