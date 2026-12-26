# Outcome: Stats that point at held-back govcon software

Status: draft, in progress (started 2026-12-25). Expected to split into several outcome
statements.

## The owner's draft (verbatim)

- **User:** experiences issue understanding Stats because they don't mean anything in terms of
  which specific govcon software has been held back.
- **Situation:** it occurs to everyone on the site because it has nothing to do with the overall
  purpose, which is finding failed government software projects and attempting to build them as
  open source software.
- **Current behavior:** there are very odd and extremely high-level measurements that are not
  good to literally anyone.
- **Desired outcome:** shows the likelihood that we should mandate FOSS for the software, which
  isn't a real thing yet but things like re-use and public operability are examples of things
  that can be considered.
- **Constraints:** number of people interested in project, number of software projects the
  government is currenlty awarding contracts for in some timeline and how many of them have been
  completed in a timely manner.
- **Non-goals:** this is not attempting to make high-level, broad measurements of a system based
  on the data, but on small, even micro parts that could become available based on what we see
  in the subaward and award level data and how much the verbage in those awards and what the
  contracts accomplished changed (tracking progress over time by looking at the language and
  specs of the contracts to measure stalling and figure out why.)

## Solution leakage

| Field | Leaked solution | Why it is a leak |
|---|---|---|
| User | "understanding **Stats**" | Names the existing page. The problem is not knowing which projects are held back, wherever that shows up. |
| Situation | "attempting to build them as open source software" | Mission, so fine as context, but it presumes a rebuild is the fix for every stalled project. |
| Desired outcome | "**shows** the **likelihood**" | Leaks a display and a probability score (a model choice). |
| Desired outcome | "we should **mandate FOSS**" | Leaks a policy remedy. The outcome is knowing *which* projects are candidates, and why. |
| Desired outcome | "re-use and public operability" | Metric choices. Fine as examples to test, not as the definition yet. |
| Constraints | interest count, award count, on-time completion | Inputs and metrics, not limits. They pick the measurement before the evidence. |
| Non-goals | "by looking at the language and specs of the contracts" | Leaks a method (text change over time → stall detection). It is a hypothesis, and it doesn't belong in non-goals. |
| Non-goals | "subaward and award level data" | Data-source choice. Mostly earned (it is the graph Vindor has); write it as a constraint. |

Not leaks: "occurs to everyone on the site", "odd, high-level measurements". The current
behavior still needs one concrete example of a stat that helps nobody.

Real constraints the draft is missing:
- No prices: no dollar, rate or subcontracting-limit fields (`docs/roadmap.md`). "Timely
  completion" has to come from dates and modifications, never obligated amounts.
- Data: the graph has awards, subawards, companies, offices and mentor agreements, and no
  dollar columns (`docs/post-notes.md` §6).
- Never name a vendor the source doesn't name.

## Rewritten without leakage (draft, not agreed)

- **User:** a visitor looking for government software work that stalled and could be rebuilt
  in the open.
- **Situation:** any time they look at Vindor's aggregate numbers.
- **Current behavior:** the numbers describe the whole dataset; none points to a specific
  stalled project. (Add one example.)
- **Desired outcome:** a visitor can name specific government software efforts that stalled,
  and see the evidence for why each one might suit an open rebuild.
- **Constraints:** award and subaward data only; no dollar or price fields; no vendor named
  unless the source names it.
- **Non-goals:** whole-system or agency-wide scores; recommending a policy (a FOSS mandate) as
  the output.

Hypotheses to test (moved out of the outcome):
- Contract language and spec drift across modifications signals stalling.
- Re-use and public operability are useful signals that a project suits an open rebuild.
- Member interest in a project matters.

## The owner's second statement (2026-12-25, verbatim)

"I want people to be able to find long-term contracts that have been privately done by
government contractors that people aren't happy with. Like, how did code for america work?
They went and rebuilt software and it was good to do that in a lot of cases. This is the most
important question to answer now."

Leak check: "privately done" and "long-term" are observable facts (incumbent, dates). "People
aren't happy" is a judgement no award field holds; it has to come from a named source (CIO
rating, GAO, IG) in that source's words, or from a person. "Rebuilt" is the mission, not the
output of this outcome.

## Child outcome statements (draft, from the design in `docs/prd/held-back-software.md`)

1. A visitor can find a specific federal software effort that has run longer than planned,
   and see the dates that show it.
2. A visitor can see whether anyone with standing (the agency's CIO, GAO, an inspector
   general, a court) has recorded a problem with it, in that source's words.
3. A visitor can see how the work has been bought over time: who held it, whether it was
   competed, whether it went back to the same company, and who did the work under them.
4. A visitor can see when the next chance to change who builds it comes up.
5. A visitor can see how many others want to work on it, kept apart from the evidence.

What this is built on: `/stats/open-source` (Build in the open, `docs/prd/open-candidates.md`)
already covers 3 and 4 for live awards. 1 and 2 are new. The old Stats pages are cut.
