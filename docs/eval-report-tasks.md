# Eval report: routes and notice questions

Written by `make eval`. The rules are in [`prd/model-evals.md`](prd/model-evals.md); the name match (E1, E4) is in [`eval-report.md`](eval-report.md). Tiers are chosen on E1; these two say whether a contender that clears E1 also does the app's other tasks.

## E2: prime, team or pass

56 business × notice pairs in `vindor-server/priv/eval/golden.jsonl`: 10 prime, 21 team, 25 pass.

| Contender | Pairs | Routes right | Accuracy | Rank order | Agrees with rules | Tokens | Dollars | Mean ms |
|---|---|---|---|---|---|---|---|---|
| gemma4-e2b | 56 | 30/56 | 53.6% | 49/70 | 27/56 | 36434 | $0.0000 | 1051.3 |
| jev | 56 | 44/56 | 78.6% | 69/70 | 38/56 | 107429 | $0.0045 | 157.1 |
| qwen3.5-4b | 56 | 30/56 | 53.6% | 32/70 | 28/56 | 36593 | $0.0000 | 4061.8 |
| rules | 56 | 39/56 | 69.6% | 61/70 | 56/56 | 0 | $0.0000 | 6.9 |

Rank order counts, within each business, the pairs of notices with different labels that the contender ranks the better label higher. The rules and Jev rank by fit, eligibility and capacity; a model on this computer answers one word, so its rank is the route alone and two notices with the same route tie, which counts as wrong.

### Right answers by label

- **gemma4-e2b:** prime 8/10, team 5/21, pass 17/25
- **jev:** prime 0/10, team 20/21, pass 24/25
- **qwen3.5-4b:** prime 8/10, team 0/21, pass 22/25
- **rules:** prime 6/10, team 13/21, pass 20/25

No contender reaches 95.0%.

## E3: what a notice says

57 yes-or-no labels in `vindor-server/priv/eval/notices.jsonl`.

| Contender | Labels | Right | Wrong | Unsettled | Accuracy | Brier | Tokens | Dollars | Mean ms |
|---|---|---|---|---|---|---|---|---|---|
| gemma4-e2b | 57 | 34 | 23 | 0 | 59.6% | 0.394 | 25516 | $0.0000 | 1316.4 |
| jev | 57 | 53 | 1 | 3 | 93.0% | 0.025 | 29526 | $0.0012 | 94.1 |
| qwen3.5-4b | 57 | 45 | 9 | 3 | 78.9% | 0.165 | 26085 | $0.0000 | 4665.4 |

Right means 70% or more for a yes and 30% or less for a no; unsettled is anything between. Jev answers every question about a notice in one request, so its tokens are shared among that notice's labels. The rules ask no notice questions.

### Right answers by question

- **gemma4-e2b:** software 8/15, onsite 6/8, sole_source 8/11, clearance 6/7, past_performance 3/8, capability_statement 3/8
- **jev:** software 15/15, onsite 7/8, sole_source 11/11, clearance 7/7, past_performance 6/8, capability_statement 7/8
- **qwen3.5-4b:** software 10/15, onsite 7/8, sole_source 10/11, clearance 7/7, past_performance 5/8, capability_statement 6/8

No contender reaches 95.0%.
