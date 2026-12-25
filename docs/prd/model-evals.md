# Model tiers, chosen by eval

Status: in progress. Written 2026-12-08. E1, E4 and step 6 (E2, E3) have run for every
contender but the hosted one; no contender clears the bar yet. The optional step 7 (a hosted
tier 3) is built but not run. Both local models now run as tier 2 inside the tier engine
(`make eval-local`, 2026-12-25); neither clears its threshold.

## Why
The router sends a task to Jev or to "something else". Nothing yet says what the something
else is, or shows that 0.80 is the right confidence to escalate at. This extends `make eval`
so each choice is measured on labelled data before it goes into the app.

## What each part decides
| Part | Who decides | Why |
|---|---|---|
| Router | Rules in code | Deterministic, unit-tested, no eval |
| Engine gate and `apply` | Code | Must be pure for replay |
| Tier 1: typed yes/no, score and choice questions | Jev | Cheapest, returns a calibrated probability |
| Tier 2: items where tier 1 is unsettled | A small model on this computer | Free per call |
| Tier 3: items tier 2 can't settle, and the written reason for the review queue | A hosted LLM | The only tier that writes prose; costs the most |

The engine is a [waggle](https://hex.pm/packages/waggle) run (decided 2026-12-11): each
answer is an event, `apply` folds events into state, and the tiers are a `waggle.race` that
keeps the first answer at or above the threshold E4 picks. The run's log is a SQLite table.
waggle is added to `vindor-server/gleam.toml` when this is built, not before.

Tasks a model decides today: same-entity name match (Stats), route for a profile and a
contract (prime, team, pass), and the lead board's yes/no notice questions.

## The evals
| # | Eval | Data | Measures | Status |
|---|---|---|---|---|
| E1 | Name match: are two names the same entity? | `vindor-server/priv/eval/names.jsonl`, 200 pairs | Accuracy, calibration (Brier score, reliability table), unsettled rate, cost, latency | New |
| E2 | Route: prime, team or pass | `golden.jsonl`, grown from 14 to 56 | Routes right, agreement with rules, rank order | Run for the rules, Jev and both local models (`docs/eval-report-tasks.md`) |
| E3 | Notice questions | `notices.jsonl`, grown from 17 to 57 | Right, wrong, unsettled | Run for Jev and both local models (`docs/eval-report-tasks.md`) |
| E4 | Escalation threshold | E1's saved answers | For each threshold from 0.60 to 0.95: share escalated, final accuracy, cost per item | New, no model calls |

E1 labels come from the public data. The same UEI under different spellings is a positive
pair, and it is the same entity by definition. Different UEIs with similar names are hard
negatives, and those labels can be wrong: one company can hold two registrations. Jev picks
the ones a person checks: every two-UEI pair it reads as the same at 50% or more (3 of 100
on 2026-12-08). `scripts/check-names.py` shows each with both addresses and parents. The
cost: a wrong label that Jev agrees with is never looked at, and Jev is scored as right on
it. A first design had a person check a random 30; it showed same-UEI pairs first, where
there is nothing to decide.

## Contenders
| Contender | Kind | Cost per run of E1 (estimate) |
|---|---|---|
| Normalise and compare (lowercase, strip LLC and Inc, token overlap) | Baseline, no model | Free |
| Embedding cosine with blink-8M (`vindor/embed/model2vec`, `vindor/embed/vectors`) | Baseline, no LLM | Free |
| Jev, pinned to `jev-1.14.0` | Tier 1 | About $0.003 for 200 pairs |
| Gemma 4 E2B, 4-bit | Tier 2, local | Free, about 2.4 GB VRAM |
| Qwen3.5 4B | Tier 2, local | Free, about 3.1 GB VRAM |
| Claude Haiku 5.5 | Tier 3, hosted | Needs a key; estimated and approved before any run |

The two local models are the ones `llmfit` 1.1.22 ranked highest for this machine (GTX 1650,
4 GB VRAM, 30 GB RAM) on 2026-12-08.

## How a tier gets its model
- A contender clears the bar at 95% accuracy on E1, with stated confidence within 10 points
  of observed accuracy in every bin of the reliability table. Both numbers are proposals.
- The cheapest contender that clears it takes tier 1. If a baseline clears it, tier 1 has no
  model.
- E4 picks the threshold: the lowest one where final accuracy is 95% or more and 20% or
  fewer items escalate.
- If nothing clears the bar, the report says so and nothing changes in the app.

## Rules
- Tests never call Jev or any billed model.
- Every model answer is cached by the hash of its request, so a rerun is free.
- A billed run of a new kind gets a token and dollar estimate first.

## Steps
1. Build `names.jsonl` candidates from the USAspending rows in `vindor-server/stats.db`; check the
   labels Jev disputes.
2. One answerer interface in `vindor/matching/eval`: a contender is a function from a pair to an answer
   and a probability.
3. Run the two baselines and Jev on E1; save answers under `vindor-server/priv/eval/results/`.
4. Install a local model server, pull the two local models, run E1.
5. E4 sweep and the report: `make eval` writes `docs/eval-report.md`.
6. Grow E2 and E3 to about 50 rows each and run every contender on them. Built 2026-12-22:
   `make eval` writes `docs/eval-report-tasks.md`.
6b. Wire the local models into the tier engine and check them there. Built 2026-12-25:
   `vindor/matching/local_tier` makes a local model one tier of `tier_engine.decide`, and
   `make eval-local` runs E1's pairs through the engine with each model as tier 2, logging every
   answer, kept or handed on, and its latency to `local_tier_evals` and the engine's decisions to
   `tier_runs`. `docs/eval-report-local.md`: neither model clears the 0.80 threshold (final
   accuracy 77.5% for Gemma 4 E2B, 71.5% for Qwen3.5 4B), and no threshold in E4's sweep
   rescues either: both are sure of their wrong answers, so they keep them.
7. Optional: tier 3 with a hosted LLM, after an estimate. Built: Claude Haiku 5.5 behind
   `ANTHROPIC_API_KEY`, gated on a dollar estimate under `spend_ceiling` ($0.05, or
   `VINDOR_EVAL_SPEND=1`). Estimated 2026-12-22 in `docs/estimates/tier3-hosted-llm.md`:
   no-go until tier 1 improves, since E4's final accuracy already assumes every handed pair
   is right and still misses 95%. Not yet run — no key in any environment this has built in;
   if it goes ahead, cost is about $0.003 for the 200-pair eval.

## Done when
`docs/eval-report.md` names one contender per tier and one threshold, or says that none
cleared the bar, and `make test` passes with no key set.
