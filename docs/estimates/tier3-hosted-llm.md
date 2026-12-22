# Tier 3, a hosted LLM: cost and quality estimate

Date: 2026-12-22. Task: `T366` (PRD `docs/prd/model-evals.md`, step 7). Eval readings:
`docs/eval-report.md`, E1 and E4, 200 name pairs.

## Verdict: no-go on building tier 3 now

Tier 3 cannot fix the E4 result, whatever model it is. The E4 table already assumes every
handed-on pair comes back right (a perfect tier 3), and still no threshold reaches 95% while
handing on 20% or less. The pairs that cap accuracy are the ones Jev *keeps* and gets wrong, and
a later tier never sees those.

| Threshold | Handed on | Kept wrong | Ceiling with a perfect tier 3 |
|---|---|---|---|
| 0.70 | 12% | 28/176 | 86.0% |
| 0.75 | 16% | 24/168 | 88.0% |
| 0.80 | 25% | 20/150 | 90.0% |
| 0.90 | 45% | 12/110 | 94.0% |
| 0.95 | 79% | 6/42 | 97.0% |

The only threshold that clears 95% hands on 79% of pairs, four times the limit. At that point
the "second tier" is the main tier, and the eval question becomes "replace Jev with a hosted
LLM on name pairs", which is a different PRD decision, not tier 3.

What would change the answer: a better tier 1 (a new Jev question, or Jev plus the `normalise`
baseline) that lifts kept-right above 95% at a threshold handing on 20% or less. Re-run E4 after
that; if it then falls just short, a tier 3 eval is worth its (small) cost, see "If it goes ahead".

If a tier 3 is built anyway for the review-queue prose (PRD tier 3's other job, "the written
reason"), the model is **Claude Haiku 5.5** (`claude-haiku-5-5`): the cheapest contender by
20x, and the only one whose full 200-pair eval stays under the harness's $0.05 spend ceiling.

## Numbers

### Accuracy at the E4 threshold: not measured

No hosted model has been run. The PRD rule stands: "A billed run of a new kind gets a token and
dollar estimate first." The estimate is below; the run needs approval and a key (see "What the
run needs"). The bar a tier 3 would have to clear on the handed-on set is in the table above:
every handed pair right still lands under 95% at any threshold up to 0.90.

What the handed-on set looks like (E1 by kind, Jev): `rename` 27/60, `spelling` 35/40,
`near` 48/50, `parent_child` 29/30, `random` 20/20. The pairs Jev is unsure of are mostly
`rename` (one company's old and new name), the kind every contender did worst on
(Qwen 12/60, Gemma 42/60). A tier 3 eval is a `rename` eval.

### How often tier 3 would be reached

Reach rate = Jev's hand-on rate at the chosen threshold. The local tier 2 models make the final
answer *worse* than handing straight on (E4 with gemma4-e2b at 0.80: 82.0%; with qwen3.5-4b:
76.5%; with no second tier: 90.0%), so a built tier 2 would pass everything through and tier 3
would see the full hand-on share.

| Threshold | Share of pairs reaching tier 3 |
|---|---|
| 0.60 | 3% |
| 0.70 | 12% |
| 0.75 | 16% |
| 0.80 | 25% |
| 0.85 | 32% |
| 0.90 | 45% |
| 0.95 | 79% |

### Tokens and cost per request

Request shape: the harness's `local_system` prompt plus one pair (about 97–101 tokens per pair
measured on the local models: 19,321 and 20,278 tokens over 200 pairs), reply a number 0–100
(about 5 output tokens). Estimate per request: **110 input + 5 output tokens**; use 150 for a
margin.

Prices: Anthropic first-party list, per million tokens, from the `claude-api` skill (cached
2026-11-03; check the live pricing page before approving a run). Batch API is half these.

| Model | $/MTok in / out | $ per request | $ per 200-pair eval run |
|---|---|---|---|
| Claude Haiku 5.5 `claude-haiku-5-5` | 0.10 / 0.50 | $0.0000135 | **$0.003** |
| Claude Sonnet 5.5 `claude-sonnet-5-5` | 2.00 / 10.00 | $0.00027 | $0.054 (over the $0.05 ceiling; needs `VINDOR_EVAL_SPEND=1`) |
| Claude Opus 5.5 `claude-opus-5-5` | 4.00 / 20.00 | $0.00054 | $0.108 (same) |

For comparison, Jev on the same 200 pairs: 66,930 tokens, $0.0028 (335 tokens a pair). A Haiku
5.5 run costs about the same as a Jev run.

### Projected monthly cost

Volume is an assumption; the repo does not record pairs per month. Cost = pairs × reach rate ×
$/request, at the 0.80 threshold (25% reach) and the 0.95 threshold (79% reach).

| Pairs a month | Haiku 5.5 @0.80 | Haiku 5.5 @0.95 | Sonnet 5.5 @0.80 | Opus 5.5 @0.80 |
|---|---|---|---|---|
| 10,000 | $0.03 | $0.11 | $0.68 | $1.35 |
| 100,000 | $0.34 | $1.07 | $6.75 | $13.50 |
| 1,000,000 | $3.38 | $10.67 | $67.50 | $135.00 |

The eval-time cache (`db.cached`, keyed by SHA-256 of URL + body) makes every rerun free, so
these are live-traffic figures only.

### Latency p50 / p95: not measured

No calls were made. The harness records `ms` per reading in
`vindor-server/priv/eval/results/names-<slug>.jsonl`; for the local models the means were
575 ms (gemma4-e2b) and 1,149 ms (qwen3.5-4b). For a hosted model, compute p50/p95 from the
`ms` column after the approved run:

```sh
jq -s 'map(.ms) | sort | {p50: .[length/2|floor], p95: .[length*0.95|floor]}' \
  vindor-server/priv/eval/results/names-claude-haiku-5-5.jsonl
```

## Method, and how to reproduce

Everything above comes from two files plus arithmetic:

1. `docs/eval-report.md`, written by `make eval` (E1 accuracy, tokens, ms, dollars per
   contender; E4 hand-on and kept-right per threshold). Regenerate with
   `ERL_FLAGS="+S 4:4" systemd-run --user --scope -q -p CPUQuota=400% -- nice -n 19 prlimit --core=1:1 -- make eval`.
   With no key set it reads the saved results and makes no calls.
2. Prices from the `claude-api` skill's pricing table.
3. Ceiling with a perfect tier 3 = (kept right + all handed) / 200, which is E4's "final
   accuracy" column: it already assumes every handed pair is right.
4. $/request = 110 × in-price + 5 × out-price, per million tokens.

### What the run needs (if approved)

The harness as it stands cannot call a hosted model; these are the gaps, each a small
follow-up code task, none done here (the card forbids production code changes):

1. A credential. There is none on this machine: `.env` holds only `typesafe_api_key`, and no
   Anthropic, OpenAI or OpenRouter key is set in the environment. Sign in with
   `ant auth login` (Console account) or set `ANTHROPIC_API_KEY`.
2. An auth header. `post` in `vindor-server/src/vindor/matching/eval/names.gleam` sends none
   (`VINDOR_LOCAL_ENDPOINT` is an unauthenticated Ollama URL).
3. The request shape. `local_body` sends an OpenAI-style chat completion with `temperature 0.0`
   and `reasoning_effort "none"`. The Anthropic Messages API rejects a non-default
   `temperature` on Haiku 5.5 (400) and has thinking on by default; the body needs
   `thinking: {type: "disabled"}` (allowed at effort `high` or below) and `max_tokens` about 8,
   or the output-token estimate above is wrong by 10–100x.
4. A price for the contender: `local_contender` hardcodes `0.0`; the report's dollar column
   needs the per-MTok rates above so the $0.05 ceiling applies.

Approval line for the run: **one 200-pair Haiku 5.5 eval, about 23,000 tokens, about $0.003
at list price**, run once; reruns hit the cache.

## Decision

- **Build tier 3 now: no.** It cannot move E4 past the bar; the bar is lost in tier 1.
- **Next eval work:** improve the first tier (the Jev question, or Jev plus `normalise`), re-run
  E4, then decide on tier 3 with the real handed-on set.
- **Model if it goes ahead:** Claude Haiku 5.5. Sonnet 5.5 only if Haiku fails the `rename`
  kind on the live eval; Opus 5.5 is not worth 40x the price for a yes/no on two names.
