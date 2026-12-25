# The local model server (E1)

Tier 2 of `docs/prd/model-evals.md`: a model on this computer, free per call. Built as
`vindor/matching/local_model` (T366).

## What serves it

[Ollama](https://ollama.com), already running as a system service on this machine
(`systemctl status ollama`), serves both models behind an unauthenticated,
OpenAI-style chat completions endpoint on `http://127.0.0.1:11434`. Nothing in this repo
starts or stops Ollama; `make model-server-pull` and `make model-server-health` assume it is
already up.

- `make model-server-pull` — pulls `gemma4:e2b` and `qwen3.5:4b` into Ollama. Safe to run
  again; Ollama skips layers it already has.
- `make model-server-health` — checks the server answers and both models are loaded, then
  sends each one a smoke-test prompt and prints what it said back. Exits non-zero if either
  step fails.

Override `LOCAL_MODEL_ENDPOINT` or `LOCAL_MODELS` on either target to point at a different
server or model set; both default to `http://127.0.0.1:11434/v1/chat/completions` and
`gemma4:e2b,qwen3.5:4b`, the same defaults `vindor/matching/eval` and
`vindor/matching/eval/names` read from `VINDOR_LOCAL_ENDPOINT` and `VINDOR_LOCAL_MODELS`.

## The interface

`vindor/matching/local_model` is what new code — a tier engine wrapping tier 2, or anything
else that wants one question answered by a model on this computer — calls:

- `chat_body(model, max_tokens, system, user)` — one OpenAI-style chat request, temperature 0,
  thinking off (`reasoning_effort: "none"`; without it, both models spend every token thinking
  before any answer).
- `ask(app, url, model, max_tokens, system, user)` — sends it (or reads the cached answer by
  request hash, so a rerun costs nothing) and returns an `Answer`: the reply's text, the
  probability read out of it when the text is a plain number (`Error(Nil)` otherwise — some
  prompts, like the route eval's one-word reply, are never a number), and the prompt tokens
  billed. The score is what a tier engine checks against the E4 threshold.
- `health(url, want)` — `Ok(Nil)` once the server answers and every name in `want` is loaded;
  `Error` says what is missing or unreachable. Call this before anything asks the server a
  question.

`vindor/matching/local_tier` wraps `ask` as one tier of the tier engine
(`vindor/matching/tier_engine`): `yes_no(app, url, model, tier, system, user)` returns the
`fn() -> Answer` a `decide` race takes, scoring how sure the model is either way
(`max(p, 1 - p)`) and naming which way ("yes" or "no"); a failed call scores 0 and never clears.
Give a race one local tier, not both: racing them makes Ollama swap models on every question.
`make eval-local` runs E1 through the engine this way; results are in
[`eval-report-local.md`](eval-report-local.md).

`vindor/matching/eval` and `vindor/matching/eval/names` predate this module and keep their own
copies of the same request shape, pinned by their tests; they are not routed through it.

## Memory and latency, observed on this machine (GTX 1650, 4 GB VRAM)

Only one model fits in 4 GB VRAM at a time (`gemma4:e2b` is about 4.6 GB on disk, `qwen3.5:4b`
about 3.3 GB), so Ollama swaps the resident model out when a request names the other one.
Measured 2026-12-25, `curl` against `/v1/chat/completions`, a 16-token reply:

| | cold (server just started, or swapping from the other model) | warm (same model, back to back) |
|---|---|---|
| `gemma4:e2b` | about 26–30 s | about 270–310 ms |
| `qwen3.5:4b` | about 16–19 s | about 670–710 ms |

`docs/eval-report.md`'s E1 run (200 pairs, one answer per pair, mostly warm after the first)
saw mean latencies of 1,026 ms (`gemma4:e2b`) and 1,149 ms (`qwen3.5:4b`) — between the two
numbers above, since a run that alternates models pays the swap cost more than once.

Ollama's own process stayed at 3.5–5.7 GB resident memory (peak 11.3 GB) with both models
pulled, one resident at a time; GPU memory used during a request was about 2.9 GB of the 4 GB
card. A workload that calls both models in the same batch (as `make eval`/`make eval-names`
already can) should expect the swap cost on every alternation, not just the first call.
