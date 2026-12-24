# Eval report: name match

Written by `make eval-names`. The rules are in [`prd/model-evals.md`](prd/model-evals.md).

200 pairs in `vindor-server/priv/eval/names.jsonl`. All 3 labels that Jev disputed were checked by hand.

## E1: are two names the same entity?

| Contender | Pairs | Accuracy | Brier | Unsettled | Calibrated | Tokens | Dollars | Mean ms | Clears the bar |
|---|---|---|---|---|---|---|---|---|---|
| blink-8m-cosine | 200 | 65.0% | 0.214 | 55 | no | 0 | $0.0000 | 0.1 | no |
| gemma4-e2b | 200 | 75.0% | 0.201 | 4 | no | 19321 | $0.0000 | 1026.3 | no |
| jev | 200 | 79.5% | 0.147 | 24 | no | 66930 | $0.0028 | 0.0 | no |
| normalise | 200 | 63.0% | 0.236 | 76 | no | 0 | $0.0000 | 0.0 | no |
| qwen3.5-4b | 200 | 74.0% | 0.244 | 0 | no | 20278 | $0.0000 | 1149.2 | no |

A same-UEI pair is the same entity by definition. A two-UEI pair is labelled different, and a person checks the ones Jev reads as the same; a wrong label that Jev agrees with is not caught. A contender says "same" at 50% or more. Unsettled counts answers between 30% and 70%. Calibrated means every 20-point bin with 5 or more pairs has its mean stated probability within 10.0% of the share that really were the same.

### Right answers by kind of pair

- **blink-8m-cosine:** near 12/50, parent_child 18/30, random 20/20, rename 40/60, spelling 40/40
- **gemma4-e2b:** near 30/50, parent_child 18/30, random 20/20, rename 42/60, spelling 40/40
- **jev:** near 48/50, parent_child 29/30, random 20/20, rename 27/60, spelling 35/40
- **normalise:** near 18/50, parent_child 24/30, random 20/20, rename 24/60, spelling 40/40
- **qwen3.5-4b:** near 50/50, parent_child 30/30, random 20/20, rename 12/60, spelling 36/40

### Reliability

**blink-8m-cosine**

| Stated | Pairs | Mean stated | Observed same |
|---|---|---|---|
| 0.0% to 20.0% | 43 | 9.3% | 25.6% |
| 20.0% to 40.0% | 22 | 28.7% | 31.8% |
| 40.0% to 60.0% | 26 | 51.9% | 38.5% |
| 60.0% to 80.0% | 49 | 71.2% | 42.9% |
| 80.0% to 100.0% | 60 | 94.1% | 85.0% |

**gemma4-e2b**

| Stated | Pairs | Mean stated | Observed same |
|---|---|---|---|
| 0.0% to 20.0% | 81 | 3.1% | 22.2% |
| 20.0% to 40.0% | 5 | 24.0% | 0.0% |
| 40.0% to 60.0% | 4 | 55.0% | 25.0% |
| 60.0% to 80.0% | 3 | 75.0% | 0.0% |
| 80.0% to 100.0% | 107 | 90.5% | 75.7% |

**jev**

| Stated | Pairs | Mean stated | Observed same |
|---|---|---|---|
| 0.0% to 20.0% | 101 | 7.6% | 18.8% |
| 20.0% to 40.0% | 29 | 29.2% | 55.2% |
| 40.0% to 60.0% | 6 | 45.8% | 50.0% |
| 60.0% to 80.0% | 17 | 71.9% | 88.2% |
| 80.0% to 100.0% | 47 | 91.1% | 100.0% |

**normalise**

| Stated | Pairs | Mean stated | Observed same |
|---|---|---|---|
| 0.0% to 20.0% | 60 | 0.7% | 35.0% |
| 20.0% to 40.0% | 20 | 26.7% | 65.0% |
| 40.0% to 60.0% | 56 | 48.9% | 19.6% |
| 60.0% to 80.0% | 15 | 67.5% | 46.7% |
| 80.0% to 100.0% | 49 | 98.0% | 98.0% |

**qwen3.5-4b**

| Stated | Pairs | Mean stated | Observed same |
|---|---|---|---|
| 0.0% to 20.0% | 152 | 1.4% | 34.2% |
| 20.0% to 40.0% | 0 | - | - |
| 40.0% to 60.0% | 0 | - | - |
| 60.0% to 80.0% | 0 | - | - |
| 80.0% to 100.0% | 48 | 99.8% | 100.0% |

### Tier 1

No contender clears the bar (95.0% accuracy, calibrated). Nothing changes in the app.

## E4: the escalation threshold

The first tier keeps a pair when its confidence reaches the threshold and hands on the rest. The limits: final accuracy of 95.0% or more, and 20.0% or less handed on.

**First tier: jev, no second tier (every handed pair assumed right)**

| Threshold | Handed on | Kept right | Final accuracy |
|---|---|---|---|
| 0.60 | 3.0% | 157/194 | 81.5% |
| 0.65 | 8.0% | 153/184 | 84.5% |
| 0.70 | 12.0% | 148/176 | 86.0% |
| 0.75 | 16.0% | 144/168 | 88.0% |
| 0.80 | 25.0% | 130/150 | 90.0% |
| 0.85 | 32.0% | 120/136 | 92.0% |
| 0.90 | 45.0% | 98/110 | 94.0% |
| 0.95 | 79.0% | 36/42 | 97.0% |

No threshold reaches 95.0% while handing on 20.0% or less.

**First tier: jev, second tier: blink-8m-cosine**

| Threshold | Handed on | Kept right | Final accuracy |
|---|---|---|---|
| 0.60 | 3.0% | 157/194 | 80.0% |
| 0.65 | 8.0% | 153/184 | 82.5% |
| 0.70 | 12.0% | 148/176 | 83.0% |
| 0.75 | 16.0% | 144/168 | 82.5% |
| 0.80 | 25.0% | 130/150 | 80.0% |
| 0.85 | 32.0% | 120/136 | 79.0% |
| 0.90 | 45.0% | 98/110 | 72.0% |
| 0.95 | 79.0% | 36/42 | 66.0% |

No threshold reaches 95.0% while handing on 20.0% or less.

**First tier: jev, second tier: gemma4-e2b**

| Threshold | Handed on | Kept right | Final accuracy |
|---|---|---|---|
| 0.60 | 3.0% | 157/194 | 80.0% |
| 0.65 | 8.0% | 153/184 | 82.0% |
| 0.70 | 12.0% | 148/176 | 83.0% |
| 0.75 | 16.0% | 144/168 | 83.0% |
| 0.80 | 25.0% | 130/150 | 82.0% |
| 0.85 | 32.0% | 120/136 | 81.5% |
| 0.90 | 45.0% | 98/110 | 76.5% |
| 0.95 | 79.0% | 36/42 | 75.0% |

No threshold reaches 95.0% while handing on 20.0% or less.

**First tier: jev, second tier: normalise**

| Threshold | Handed on | Kept right | Final accuracy |
|---|---|---|---|
| 0.60 | 3.0% | 157/194 | 79.0% |
| 0.65 | 8.0% | 153/184 | 79.5% |
| 0.70 | 12.0% | 148/176 | 79.0% |
| 0.75 | 16.0% | 144/168 | 78.5% |
| 0.80 | 25.0% | 130/150 | 76.0% |
| 0.85 | 32.0% | 120/136 | 74.5% |
| 0.90 | 45.0% | 98/110 | 70.0% |
| 0.95 | 79.0% | 36/42 | 63.0% |

No threshold reaches 95.0% while handing on 20.0% or less.

**First tier: jev, second tier: qwen3.5-4b**

| Threshold | Handed on | Kept right | Final accuracy |
|---|---|---|---|
| 0.60 | 3.0% | 157/194 | 80.0% |
| 0.65 | 8.0% | 153/184 | 79.5% |
| 0.70 | 12.0% | 148/176 | 78.0% |
| 0.75 | 16.0% | 144/168 | 78.5% |
| 0.80 | 25.0% | 130/150 | 76.5% |
| 0.85 | 32.0% | 120/136 | 75.0% |
| 0.90 | 45.0% | 98/110 | 74.5% |
| 0.95 | 79.0% | 36/42 | 74.0% |

No threshold reaches 95.0% while handing on 20.0% or less.
