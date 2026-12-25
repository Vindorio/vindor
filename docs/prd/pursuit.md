# Vindor rebuilt in Gleam: the pursuit workspace

Status: epic 1 built 2026-12-07 (T337). Epic 2 built 2026-12-22 (T338), in review; Jev
itself not yet asked (see "Checked against an eval"). Epics 3 to 5 are planned, not started, except
one piece of epic 4: in-app news for members who follow an open-alternatives entry (2026-12-22, on a
branch).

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

## Epic 2: Jev guides each stage (built 2026-12-22)

### Narrow questions about the notice text

Seven statements, each true or false about the notice, asked as Jev `noul` questions
(`vindor_core/pursuit_guide`, `requirements`):

| Id | The notice… | On the checklist |
|---|---|---|
| `site_visit` | requires or offers a site visit, walkthrough or pre-bid conference | Go to the site visit or pre-bid conference |
| `bonding` | requires a bid, performance or payment bond | Line up a surety for the bonds it asks for |
| `past_performance` | asks for past-performance references or examples of similar work | Gather past-performance references |
| `questions_due` | sets a date by which questions must be sent | Send your questions before the questions date |
| `license` | requires a license, registration or certification beyond SAM | Check you hold the license or certification it names |
| `clearance` | requires a facility or personnel security clearance | Confirm the security clearance it needs |
| `key_personnel` | asks for resumes or qualifications of key personnel | Pick key personnel and gather their resumes |

None of them is about price. Jev's probability decides the list: 0.7 or more is on it,
0.3 to 0.7 is on it as "check the notice", below 0.3 is left off.

### Rules when Jev is off

A phrase list per question (`rules_answers`) reads the notice text. Until someone asks, the
rules read the notice each time the guide is shown, and nothing is written: tracking a notice
adds no answer to the log and spends nothing. Asking without a key, or when Jev's call
fails, writes the rules' answers to the log. A rules answer says "rules" and why (the phrase
it found, and that Jev was off or what failed), and never replaces Jev's.

### Code turns answers into the next step

`guide(stage, …)` gives the checklist and one next step. No model decides the step:

- Tracking: read the notice and decide whether to pursue; past the deadline, pass on it.
- Pursuing: say whether you bid as prime or sub, then the first item not ticked, then
  "move it to Bid ready".
- Bid ready: submit before the deadline, then move it to Submitted.
- Submitted: wait for the award, then record Won or Lost.
- Won, Lost, Passed: nothing left.

### Each pursuit is a waggle run

`pursuit_events` is the run's log (`waggle.new_log` over the table; two columns added,
`event_id` and `body`). Its events: stage moves, facts, notes, readings, Jev's (or the
rules') answers, and the owner's ticks on the checklist. The answers and ticks come from
folding the log with `apply` (`waggle.fold`), and the guide as it was after event n is
`waggle.state_at`. The history on the page lists the same rows in order; an event's `id` is
now its place n in the log, the number `?at=` takes. The `pursuits` row stays as a
projection of the stage and facts, for the list and the alert.

The server reads and folds the log on each request rather than keeping a process per
pursuit: each request opens its own SQLite connection, and nothing runs between requests
yet. A long-lived run (a `waggle/hive`) comes when Jev's questions leave the request, with
epic 4's daily timer.

### Asking Jev

"Ask Jev" on the pursuit page asks the seven questions in one request about the notice's
title, agency and text. Only the owner's click asks; tracking a notice does not. A repeat of
the same request is read from the cache and costs nothing.

### Checked against an eval

`priv/eval/requirements.jsonl`: 23 labels on 9 real notices, each saying whether the notice
asks for one requirement and why. Claude labelled them as a draft for the owner to check;
some are traps for the rules (a software license that is bought, a driver's license at the
gate, a questions date worded without the usual phrase). `make eval-guide` scores the rules
every time and prints what asking Jev would cost; it asks Jev only with `JEV=1` and a key.

On 2026-12-22 the rules scored 18 right and 5 wrong of 23, each miss one of the traps:
"license" matches any license, and phrases miss a questions date or key personnel worded
some other way. Jev has not been asked yet: the 9 notices are about 9,000 tokens, under a
tenth of a cent.

### The page

The pursuit page has a panel, "What the notice asks for": the next step, then the checklist.
Each item says "Likely asked for" or "Check the notice", with Jev's probability or the
phrase the rules found, and a box to tick. "Ask Jev about the notice" asks; once Jev has
answered it reads "Ask Jev again". The answers and ticks show in the history.

### Endpoints

- `GET /api/pursuits/<id>` carries `guide`: the next step and the checklist.
- `GET /api/pursuits/<id>/guide?at=<n>`: the guide as it was after event n.
- `POST /api/pursuits/<id>/guide`: ask (Jev with a key, the rules without).
- `POST /api/pursuits/<id>/checklist` with `{"item": "...", "done": true}`: tick or untick.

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
  amended, with what changed; reminders by stage. **Timer and stage-aware reminders built
  2026-12-25** (`T340`): the owner's alert runs in the server's own daily refresh when
  `VINDOR_DAILY_ALERT=1` (never on a read-only copy), and each reminder now names the
  pursuit's stage and its next step. The amendment email still waits on notice history
  (`docs/prd/notice-qa.md`, `T487`). A wider set of notifications — watch any notice or
  company, an in-app inbox, email to members — is proposed, not built, in
  `docs/prd/notifications.md`.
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
