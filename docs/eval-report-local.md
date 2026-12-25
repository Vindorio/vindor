# Eval report: local models as tier 2

Written by `make eval-local` (`vindor/matching/eval/local`). The rules are in [`prd/model-evals.md`](prd/model-evals.md); E1 and the E4 sweep for every contender are in [`eval-report.md`](eval-report.md).

Run `2026-12-25T11:16:06.746040643Z`: 200 pairs from `vindor-server/priv/eval/names.jsonl`, each asked of every model as the one tier of a `tier_engine.decide` race at threshold 0.80. Every pair's answer is in the `local_tier_evals` table of the app database (`VINDOR_DB`), and every engine decision in `tier_runs`.

| Model | Answered | Accuracy | Kept right | Handed on | Final accuracy | Mean ms (real calls) | Lowest threshold that clears | Clears 0.80 |
|---|---|---|---|---|---|---|---|---|
| gemma4:e2b | 200/200 | 74.5% | 145/190 | 5.0% | 77.5% | 584 (200 calls) | none | no |
| qwen3.5:4b | 200/200 | 71.5% | 143/200 | 0.0% | 71.5% | 1924 (200 calls) | none | no |

Accuracy counts a pair with no answer as wrong. The engine keeps an answer when the model's confidence (its probability or one minus it, whichever is larger) reaches the threshold and hands on the rest. Final accuracy counts every pair handed on as right, the most a later tier could give. A model clears at final accuracy of 95.0% or more with 20.0% or less handed on. Mean ms is over real calls to the model: this run's, or when a rerun read every answer from the cache, every earlier run's in `local_tier_evals`.

No local model clears the threshold. Tier 2 stays empty; nothing changes in the app.
