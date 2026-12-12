# Retrieval eval, 2026-11-27

> **Carried over from vindor-atproto on 2026-12-11.** This is the run behind the choice of
> blink-8M at 256 dimensions for the vector search. The eval harness itself is still in that
> repo (`eval/`). Arm names and commit ids refer to it.

Run 2026-11-27T12:11:59Z at commit `034282e`. Test split only (dev is for tuning). Cutoff and holdout for company tasks: 2025-04-01 / 2025-06-01.

**No arm chosen yet**: none passes every gate and the comparison with the best.

Weighted tasks not yet scorable: T. W below is renormalised over F, V, C, S, N; the decision is provisional until they land.

Paid model rule: No paid arm was run (VOYAGE_API_KEY not set); the rule never had to be applied.

## Scores

nDCG@10 (MRR for L), test split, with 95% bootstrap intervals. W is the weighted score.

| Arm | W | C | F | G2 | L | N | S | V | $/mo @1M | p95 ms | Gates |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `rrf-bm25-blink` | 0.371 | 0.036 (0.02–0.05) | 0.807 (0.72–0.88) | 0.385 (0.34–0.43) | 0.875 (0.80–0.94) | 0.599 (0.56–0.64) | 0.010 (0.00–0.02) | 0.174 (0.15–0.20) | 5.43 | 46.4 | fail: servable, L |
| `potion-32M-256` | 0.357 | 0.038 (0.02–0.05) | 0.788 (0.70–0.86) | 0.375 (0.33–0.42) | 0.831 (0.75–0.91) | 0.575 (0.54–0.61) | 0.010 (0.00–0.02) | 0.151 (0.13–0.18) | 6.40 | 46.6 | fail: L |
| `blink-8M-256` | 0.354 | 0.036 (0.02–0.05) | 0.782 (0.69–0.87) | 0.382 (0.34–0.43) | 0.839 (0.76–0.91) | 0.574 (0.54–0.61) | 0.005 (0.00–0.01) | 0.150 (0.12–0.18) | 5.43 | 44.0 | fail: L |
| `bm25` | 0.352 | 0.032 (0.02–0.05) | 0.763 (0.67–0.84) | 0.365 (0.32–0.41) | 0.902 (0.84–0.96) | 0.606 (0.57–0.64) | 0.008 (0.00–0.02) | 0.166 (0.14–0.19) | 0.00 | — | fail: servable |
| `blink-8M-256-mean` |  | 0.017 (0.01–0.03) |  | 0.171 (0.13–0.21) |  |  | 0.012 (0.00–0.02) |  | 5.43 | 45.8 | pass |
| `blink-8M-256-noagency` |  |  | 0.788 (0.70–0.87) |  | 0.835 (0.75–0.91) | 0.574 (0.54–0.61) |  | 0.149 (0.13–0.17) | 5.43 | 47.1 | fail: L |
| `fts` |  |  | 0.462 (0.36–0.56) |  |  |  |  | 0.068 (0.05–0.09) | 0.00 | 1477.2 | fail: latency |
| `naics-recency` |  | 0.044 (0.03–0.06) |  | 0.105 (0.08–0.13) |  |  | 0.001 (0.00–0.00) |  | 0.00 | — | pass |
| `popularity` |  | 0.029 (0.02–0.04) |  | 0.033 (0.02–0.05) |  |  | 0.001 (0.00–0.00) |  | 0.00 | — | pass |
| `potion-32M-512` |  |  | 0.791 (0.71–0.86) |  | 0.834 (0.75–0.91) | 0.580 (0.54–0.62) |  | 0.156 (0.13–0.18) | 11.52 | 57.3 | fail: L |

## Against the best and for small firms

- `rrf-bm25-blink`: not significantly below the best
- `potion-32M-256`: significantly below `rrf-bm25-blink` on N
- `blink-8M-256`: significantly below `rrf-bm25-blink` on N, V, S
- `bm25`: not significantly below the best

## Company tasks: baselines, exposure

Beats = higher mean and p ≤ 0.05. Exposure Gini near 1 means the same few companies are shown to everyone.

| Arm | Task | nDCG@10 | Recall@100 | Gini | Distinct in top 10 | Beats popularity | Beats NAICS+recency |
|---|---|---|---|---|---|---|---|
| `rrf-bm25-blink` | C | 0.036 | 0.366 | 0.917 | 712 | False | False |
| `rrf-bm25-blink` | G2 | 0.385 | 0.806 | 0.932 | 600 | True | True |
| `rrf-bm25-blink` | S | 0.010 | 0.071 | 0.932 | 3479 | True | True |
| `potion-32M-256` | C | 0.038 | 0.393 | 0.908 | 765 | False | False |
| `potion-32M-256` | G2 | 0.375 | 0.796 | 0.924 | 652 | True | True |
| `potion-32M-256` | S | 0.010 | 0.072 | 0.937 | 3328 | True | True |
| `blink-8M-256` | C | 0.036 | 0.374 | 0.906 | 760 | False | False |
| `blink-8M-256` | G2 | 0.382 | 0.806 | 0.923 | 634 | True | True |
| `blink-8M-256` | S | 0.005 | 0.071 | 0.936 | 3357 | False | False |
| `bm25` | C | 0.032 | 0.341 | 0.906 | 770 | False | False |
| `bm25` | G2 | 0.365 | 0.763 | 0.924 | 651 | True | True |
| `bm25` | S | 0.008 | 0.064 | 0.922 | 3761 | True | True |
| `blink-8M-256-mean` | C | 0.017 | 0.233 | 0.653 | 1766 | False | False |
| `blink-8M-256-mean` | G2 | 0.171 | 0.556 | 0.774 | 1438 | True | True |
| `blink-8M-256-mean` | S | 0.012 | 0.071 | 0.934 | 3412 | True | True |
| `naics-recency` | C | 0.044 | 0.445 | 0.958 | 388 | True | — |
| `naics-recency` | G2 | 0.105 | 0.832 | 0.963 | 337 | True | — |
| `naics-recency` | S | 0.001 | 0.041 | 1.000 | 10 | False | — |
| `popularity` | C | 0.029 | 0.389 | 0.996 | 10 | — | False |
| `popularity` | G2 | 0.033 | 0.365 | 0.996 | 10 | — | False |
| `popularity` | S | 0.001 | 0.041 | 1.000 | 10 | — | False |

## Tasks

- **C** (600 queries, 759 judgements, corpus `prime`): A sub's first subaward before the cutoff finds the primes it first worked for after the holdout date. Bucketed by the sub's activity before the cutoff; C-small is the small subs alone.
- **F** (80 queries, 2664 judgements, corpus `notice`): 80 searches a first-timer might type, in their own words; about 20 are software and IT. Graded 0-3 by a judge over the pooled top 10 of every arm (judge.py).
- **G2** (600 queries, 600 judgements, corpus `prime`): A subaward reported after the holdout date, by its description alone, finds the prime that issued it, among primes known before the cutoff.
- **L** (159 queries, 422 judgements, corpus `notice`): An award notice's text finds the solicitation it announces (same Sol#, shared by at most 5 notices); only award notices with 300+ characters of text that aren't contract modifications, since a bare parts title or an option exercise can't pick one buy out of dozens. A smoke test: MRR must be 0.9 or more.
- **N** (600 queries, 947215 judgements, corpus `notice_plain`): A notice's closest other notices share its NAICS code (2) or group (1).
- **S** (497 queries, 2235 judgements, corpus `sub`): A prime's five most recent subaward descriptions before the cutoff find the subs it first used after the holdout date.
- **V** (600 queries, 279738 judgements, corpus `notice_plain`): A Census NAICS index phrase finds notices under that code (2) or its 4-digit group (1). Notices are embedded without their Industry: line, so the code's title can't give it away.

## What this can't tell you

- Whether better rankings win contracts: only the dogfood labels touch that.
- What isn't reported: first-tier subs only, small firms exempt, DoD 90 days late. A missing link isn't a missing relationship.
- F's grades come from one judge over a pool; the owner's hand check (judge.py sample/kappa) is what makes them trustworthy.
- Latency is the laptop's, over every eval notice (more than are ever open), so it errs slow; Railway may differ.
- Cost is RAM for vectors and model at 1M rows and $10/GB-month; index and text overhead are not counted.

![accuracy against cost](pareto.png)

