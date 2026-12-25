# rde_core

The execution-and-reactivity half of the reactive documentation engine (PRD:
`docs/prd/reactive-doc-engine.md`, kanban card `t_8c6042ff`). A second worker builds the
real learner model in parallel; `rde/learner_stub` here is a mock standing in for it.

Pure Gleam, no I/O, no FFI — builds for Erlang and JavaScript, like Vindor's own
`vindor_core`. Run its tests with:

```
cd rde_core && mise exec -- gleam test                     # Erlang
cd rde_core && mise exec -- gleam test --target javascript  # JavaScript
```

## NOTES: deviations from the PRD

The PRD's section 6 interfaces are the full design for a later, browser-hosted engine
(Python in Pyodide, a Lustre page, a real BKT learner model, visibility-driven lazy
re-runs, timeouts, worker crashes, IndexedDB). This card scoped a prototype runtime and
reactivity engine that is testable headless, in `gleam test`, with no browser and no
Python. Concretely:

1. **Where this lives (PRD Q1, open).** The PRD assumes a new repo,
   `~/github/_gleam/reactive-docs`. No such repo exists yet and this card's worktree is
   inside the Vindor repo, so `rde_core` lives here, as a sibling of `vindor-core`, not
   inside it (Vindor's own package is for contract-finding rules only). Moving it to its
   own repo later is a `git subtree`/copy away; nothing here imports anything from
   Vindor.
2. **Cell language: not Python.** PRD section 3 picks Python via Pyodide, run in a Web
   Worker — a browser-only concern the PRD calls "Worker A" and assigns separately. This
   card asked for "a runtime that executes code cells in one persistent context" with
   dependency tracking, testable without a browser. `rde/exec` is a small
   self-contained expression language instead (assignment, `+ - *`, list literals,
   `range`, list comprehensions, `sum`) — enough to run the sample document below, not a
   Python interpreter. Swapping it for a real Pyodide-backed executor later should not
   touch `rde/graph`, `rde/store` or `rde/engine`: they only depend on `doc.Cell` and
   `exec.Value`.
3. **Document format: a trimmed grammar, hand-parsed.** The PRD's format is TOML front
   matter (via `tom`) + CommonMark (via `mork`) + MyST colon fences. Neither `tom` nor
   `mork` is vendored here, and pulling them in was out of this card's scope, so
   `rde/doc/parse` hand-parses a line-oriented subset: `+++`-fenced front matter with
   `id`, `title`, `[[concept]]` (`id`/`name`/`requires`) and `[[input]]` (`id` only — no
   slider/choose UI kinds, which are `rde_web`'s concern); prose paragraphs with
   `{{ name }}` / `{{ mastery(concept) }}`; ` ```cell id=… provides=… uses=… hidden` `
   fences; `:::variant id=… concept=… level=…` fences. No sections, inputs' UI kinds,
   checks, hints, headings, `when`/`else`, or `redefines=` (a second provider of a name
   is always a `Redefined` problem, never an allowed override).
4. **Learner model: a constant stub.** `rde/learner_stub.mastery` and `.status` always
   return `0.5` / `Ready`, matching the card's "stub or mock only" instruction. No
   evidence log, no BKT update, no propagation or attribution — a different worker owns
   `rde/learner` for real.
5. **Reactivity: eager, not lazy-with-visible-staleness.** The PRD's rule 2 (section 3)
   runs only what is on screen, lazily. There is no page here, so `rde/engine` runs every
   `Stale`/`NeverRun` node to a fixpoint on every event instead. For the tutorial-sized
   documents this prototype targets that is the same observable result.
6. **No timeouts, no worker crashes, no visibility tracking, no checks/hints/pins.**
   All PRD concerns for a running kernel process and a reading page; out of scope for a
   headless, pure-Gleam core.
7. **Persistence: inputs and edits only.** PRD section 7 already says Python values,
   outputs and node states are never saved, only rebuilt by replay; `rde/save` persists
   exactly what the PRD says is saved for this card's scope — input values and
   exercise-cell edits — as JSON with a `schema` number, matching the PRD's format.
   Answers, hints, pins and the evidence log belong to the learner model's save data,
   out of scope here.

## Feature → sample line → test

The sample document (`test/fixtures/squares.md`, embedded for the parser's tests as
`test/fixtures.gleam` since this package has no file I/O):

```markdown
+++
id = "squares"
...
[[input]]
id = "n"
+++

A list holds values in order.

```cell id=make-nums provides=nums
nums = [1, 2, 3, 4, 5]
```

```cell id=loop-squares uses=n provides=squares
squares = [i * i for i in range(1, n + 1)]
```

```cell id=sum-squares uses=squares provides=total hidden
total = sum(squares)
```

The first {{ n }} squares add up to {{ total }}.

We are {{ mastery(loops) }} sure you have loops.

:::variant id=explain-loops concept=loops level=intro
A `for` loop runs its body once for each item.
:::
```

| Feature | Sample line | Test |
|---|---|---|
| Front matter: id, title, concepts, `requires` | `+++ ... +++` | `parse_test.the_sample_document_parses_test`, `a_concepts_requires_edge_parses_test` |
| Declared external input | `[[input]] id = "n"` | `parse_test.the_sample_document_parses_test`; `engine_test.setting_an_input_runs_every_stale_dependent_in_order_test` |
| Cell: `provides=`/`uses=`, declarations required | `loop-squares` | `parse_test.every_cell_in_the_sample_parses_with_its_declarations_test` |
| `hidden` cell flag | `sum-squares` | `parse_test.a_hidden_cell_is_marked_hidden_test` |
| Prose `{{ name }}` interpolation | "The first {{ n }} squares…" | `parse_test.prose_interpolations_are_found_test`; `engine_test.prose_re_renders_with_the_new_total_test` |
| Prose `{{ mastery(concept) }}` interpolation, via the learner stub | "We are {{ mastery(loops) }}…" | `engine_test.a_mastery_reference_renders_through_the_learner_stub_test` |
| A name resolves to the nearest provider above it | `total` reads `squares` from `loop-squares` | `graph_test.a_cell_resolves_its_used_name_to_the_nearest_provider_above_it_test` |
| `Undefined` / `Redefined` graph problems | — | `graph_test.an_undefined_name_is_a_problem_test`, `a_second_provider_without_redefines_is_a_problem_test` |
| Invalidation marks exactly the transitive dependents `Stale` | moving `n` | `graph_test.changing_an_input_invalidates_every_transitive_dependent_test` |
| `plan`: stale upstream then targets, page order, skips disabled | — | `graph_test.plan_returns_stale_upstream_then_targets_in_page_order_test`, `a_disabled_node_never_appears_in_a_plan_test` |
| Persistent context: one run, fresh per-cell globals from declared inputs only | `loop-squares`/`sum-squares` | `engine_test.setting_an_input_runs_every_stale_dependent_in_order_test` |
| Re-execution order: changing an input re-runs its dependents, in order, with the new value | moving the slider from 3 to 5 | `engine_test.moving_the_input_again_re_runs_its_dependents_with_the_new_value_test` |
| Editing a cell invalidates and re-runs its dependents | editing `loop-squares` | `engine_test.editing_a_cell_invalidates_and_re_runs_its_dependents_test` |
| Reactive re-render: prose updates when the state it depends on changes | the sentence after moving `n` | `engine_test.prose_re_renders_with_the_new_total_test` |
| Save/restore: inputs and edits round-trip through JSON | — | `save_test.progress_round_trips_through_json_test`, `a_fresh_reload_starts_from_saved_inputs_and_edits_only_test` |

## Public API (PRD section 6, as built here)

```
rde/doc            BlockId, ConceptId, Name, Document, Concept, Block, Cell, Ref, Level,
                    MasteryStatus
rde/doc/parse      parse(text) -> Result(Document, List(ParseError))
rde/exec           Value, ExecResult, run(cell, inputs) -> ExecResult
rde/graph          Graph, Problem, NodeState, build, problems, order, inputs_of,
                    provider_at, dependents, ancestors, invalidate, plan
rde/store          Store, empty, state_of, value_of, source_of
rde/engine         Engine, Event, Effect, new, step, document, graph, store, render
rde/save           Progress, to_json, decoder, encode, decode_string
rde/learner_stub   Mastery, empty, mastery, status, status_to_string   -- mock only
```
