# Reactive documentation engine: PRD and architecture

Status: draft for the owner's review (written 2026-12-25) · Source: kanban card t_635a01ae,
building on the survey in `docs/research/reactive-doc-engine-prior-art.md` (t_d54e4da0) ·
Working name: **rde** · No tsk epic yet (see "Assumptions / open questions", Q1 and Q2)

A tutorial page that runs its own code, keeps what the reader did, and changes its
explanations to fit what the reader has shown they know. This PRD is the contract the
prototype tasks build against: section 6 gives the typed interfaces, so the kernel and the
learner model can be built at the same time by two workers.

The original card was cut off after "Core Objectives: • Persi…". The three objectives below
are rebuilt from the card's title and summary; every guess is listed in the last section.

- **O1. Persistent execution state.** The reader's code, inputs and answers survive a reload,
  and the running program always matches what the page shows. No stale state, ever.
- **O2. Reactive prose and snippets.** Change an input or a snippet and every snippet and
  sentence that depends on it updates, or says plainly that it is out of date.
- **O3. Concept mastery and adaptive explanations.** The engine keeps an estimate of what the
  reader knows, per concept, from their answers, and picks the explanation (or the
  prerequisite review) that fits.

---

## 1. Goals and non-goals

### Goals

1. An author writes one plain-text file (Markdown with a few directives) and gets a page with
   runnable Python cells, inputs, checks, conditional prose and explanation variants.
2. The page's evaluation order is the page's reading order. A cell can only use names from
   cells above it. Editing anything marks exactly the things below it that depend on it.
3. Nothing the reader sees is stale without saying so. A cell or sentence whose inputs
   changed shows a "stale" mark until it runs again.
4. A reload brings back the reader's edits, inputs, answers and mastery, and rebuilds the
   Python state by re-running cells in page order. Same inputs, same outputs.
5. Mastery is a calibrated number per concept (Bayesian Knowledge Tracing), computed from a
   log of evidence events. The log is the truth; the numbers are derived from it.
6. The pure parts (format, graph, learner model, engine logic) are testable without a browser
   or Python.

### Non-goals (for every version until decided otherwise)

- Arbitrary code in prose. Inline expressions only read a value; computing belongs in a cell.
- Classic Jupyter semantics: a shared namespace, run-in-any-order, "restart and run all".
- Unordered cells (Observable style). The page order is the order.
- Forgetting curves, fitted BKT parameters, PFA or Elo: not before there are about 200
  readers' logs to fit them on (survey, "Revisit when there are >~200 readers").
- A full knowledge space (ALEKS). The concept graph plus thresholds is enough.
- Prices of any kind (Vindor rule; nothing here needs one).

### Prototype (this PRD's milestones) vs later versions

| Area | Prototype (M1–M4) | Later |
|---|---|---|
| Languages in cells | Python only, through Pyodide | Other kernels speaking the same Jupyter-shaped messages |
| Where code runs | In the reader's browser, in a Web Worker | Optional server kernel (sandboxed container) for native packages or heavy docs |
| Readers | One reader per browser, anonymous id, data stays on the device | Accounts and sync (AT Protocol on rookery is the obvious fit, Q8) |
| Authors | Trusted (we write the docs) | Untrusted authors: separate origin for the worker, stricter CSP |
| Authoring | Text editor plus `rde check` | Live preview, a concept-graph view |
| Learner model | BKT, default parameters, prerequisite propagation | Fit PFA from logs; Elo for item difficulty once many readers |
| Checks | Multiple choice, Python assertions | Predict-the-output, free-text answers judged by Jev (Q10) |
| Snapshots | None: rebuild by replay | Per-cell pickled snapshots, only if replay of a real doc passes a few seconds |

---

## 2. Document format

One UTF-8 file per document, `<id>.md`. Three layers, each a known convention:

1. **TOML front matter** between `+++` lines (the Hugo convention). It declares the document
   and its concept graph. TOML, not YAML, because `tom` parses it in pure Gleam on both
   targets.
2. **CommonMark** for prose, rendered with `mork`.
3. **Directives**, in two forms:
   - **Colon fences** (the MyST convention): a line `:::name attrs` opens a block; a line with
     the same number of colons and nothing else closes it. A block that contains other
     blocks uses more colons than its children (`::::explain` around `:::variant`).
   - **Code fences** whose info string is `python cell attrs` (a runnable cell) or
     `python check attrs` (a graded check). Any other info string is plain, static code.
4. **Inline references** `{{ ref }}` or `{{ ref | format }}` in prose. `\{{` is a literal.
5. **Heading attributes**: `## Title {#id requires=a,b teaches=c}`. A heading with attributes
   starts a **section**, which runs to the next heading of the same or higher level.

Attributes are space-separated: `key=value`, `key="value with spaces"`, a comma list
`key=a,b`, or a bare flag `key`. Ids are `[a-z0-9-]+`, unique in the document. Every block
with saved state (cell, input, check, explain) must have an id; the parser refuses one
without.

### Directives and attributes

| Block | Syntax | Attributes | Meaning |
|---|---|---|---|
| Concept | `[[concept]]` in front matter | `id`, `name`, `requires = [..]`, `bkt = { prior, learn, guess, slip }` (each optional) | A node of the concept graph. `requires` edges must form no cycle |
| Thresholds | `[thresholds]` in front matter | `ready = 0.6`, `mastered = 0.95` | Optional override of the defaults (section 5) |
| Section | heading with `{#id ...}` | `requires=`, `teaches=` | Concepts the section assumes and the ones it teaches |
| Cell | ```` ```python cell ```` | `id`, `provides=`, `uses=`, `redefines=`, `teaches=`, `hidden`, `exercise`, `nocopy`, `timeout=` (ms, default 5000) | A runnable snippet. Declares the names it exports and imports |
| Input | `:::input` | `id` (also the name it provides), `kind=slider\|number\|text\|choose`, `min`, `max`, `step`, `default`, `options=` | A control in the page that provides a name. Body is its label. A slider or number whose `min`, `max`, `step` and `default` are all whole numbers provides an `int`, otherwise a `float`; `choose` provides the chosen option's text |
| Check, choice | `:::check kind=choice` | `id`, `concept=` (one or more), `guess=` | Body: the prompt, then `- [ ]` / `- [x]` options (exactly one `[x]`) |
| Check, code | ```` ```python check ```` | `id`, `concept=`, `uses=`, `timeout=` | Assertions run against the reader's state. Passing is a correct answer |
| Hint | `:::hint` | `for=<check id>` | Collapsed help for a check. Opening it is evidence |
| Explain | `::::explain` | `id`, `concept=`, `show=always\|remediation` | One explanation of a concept, in variants. `show=remediation` blocks appear only when the policy pulls them in |
| Variant | `:::variant` (inside explain) | `level=intro\|standard\|advanced` | One version of the explanation. An explain with no variants is a single `standard` variant |
| When | `:::when <condition>` | the condition is the rest of the line | Prose shown only while the condition holds |
| Else | `:::else` | none | Must directly follow a `when` block (blank lines allowed) |

Cell flags: `hidden` runs the cell but does not show it (for derived values the prose quotes);
`exercise` makes the source editable by the reader, and it never runs by itself; `nocopy`
passes inputs without copying them (for large objects, section 3); `redefines=x` allows the
cell to provide a name already provided above (without it, that is a problem the page
reports).

### Inline references and conditions

One small grammar, shared by `{{ }}` and `:::when`, parsed by `rde/expr`:

```
ref        := name                      -- a value from the nearest provider above
            | mastery(concept)          -- 0.0..1.0, the effective estimate
            | status(concept)           -- unknown | not_ready | ready | mastered
            | answered(check)           -- bool
            | correct(check)            -- bool; no value while unanswered
format     := round(N) | percent        -- default: the value as Python's repr would show it
condition  := ref op literal | ref | not condition | condition and condition
            | condition or condition | ( condition )
op         := == | != | < | <= | > | >=
literal    := number | "string" | true | false | unknown | not_ready | ready | mastered
```

Statuses order `not_ready < ready < mastered`; `unknown` compares equal only to itself, and
any ordering comparison with it is false. A reference with no value (cell never ran,
question unanswered) makes its comparison false; `not` of that is true.

Only simple values reach prose and conditions: ints, floats, strings, booleans and `None`.
Any other Python value shows as its `repr` (cut at 200 characters) and cannot be compared.

### Sample document

This one file uses every feature in the tables above. M1 copies it to
`rde_core/test/fixtures/py-lists.md` and the parser's golden test reads it.

````markdown
+++
title = "Building lists in Python"
id = "py-lists"
language = "python"

[[concept]]
id = "variables"
name = "Variables"
bkt = { prior = 0.5 }

[[concept]]
id = "lists"
name = "Lists"
requires = ["variables"]

[[concept]]
id = "loops"
name = "For loops"
requires = ["variables"]

[[concept]]
id = "comprehension"
name = "List comprehensions"
requires = ["lists", "loops"]

[thresholds]
ready = 0.6
mastered = 0.95
+++

# Building lists in Python

:::check id=warmup kind=choice concept=variables guess=0.33
After `x = 3` and then `x = x + 1`, what is `x`?

- [ ] 3
- [x] 4
- [ ] `x + 1`
:::

:::hint for=warmup
A name points at the newest value given to it.
:::

:::when answered(warmup) and not correct(warmup)
No problem: the next box goes over how names and values work.
:::

::::explain id=explain-variables concept=variables show=remediation
:::variant level=intro
A variable is a label stuck on a value. `x = x + 1` reads the value under the
label, adds one, and moves the label to the new value.
:::
::::

## Lists and loops {#lists-and-loops requires=variables teaches=lists,loops}

A list holds values in order.

```python cell id=make-nums provides=nums teaches=lists
nums = [1, 2, 3, 4, 5]
nums
```

:::input id=n kind=slider min=1 max=10 step=1 default=3
How many squares?
:::

```python cell id=loop-squares uses=n provides=squares teaches=loops
squares = []
for i in range(1, n + 1):
    squares.append(i * i)
squares
```

```python cell id=sum-squares uses=squares provides=total hidden nocopy timeout=2000
total = sum(squares)
```

The first {{ n }} squares add up to {{ total }}.

Plain code like this is shown but never run:

```python
for i in range(3):
    print(i)
```

::::explain id=explain-loops concept=loops show=remediation
:::variant level=intro
A `for` loop runs its body once for each item, with the loop name
set to that item.
:::
::::

## Comprehensions {#comprehensions requires=lists,loops teaches=comprehension}

::::explain id=explain-comp concept=comprehension
:::variant level=intro
A comprehension is the loop above folded into one line: "the square of i, for
each i from 1 to n", written `[i * i for i in range(1, n + 1)]`.
:::
:::variant level=standard
`[expr for name in items]` builds a new list from `expr`, evaluated once per
item. It replaces the empty-list, loop, append pattern.
:::
:::variant level=advanced
Add a filter with `if`: `[i * i for i in range(1, n + 1) if i % 2 == 0]`.
Use a generator expression `(...)` when you only iterate once.
:::
::::

Now you: rewrite the loop as one comprehension.

```python cell id=comp-exercise uses=n provides=squares redefines=squares exercise teaches=comprehension
squares = ...
```

```python check id=comp-check concept=comprehension,lists uses=squares,n
assert isinstance(squares, list), "squares should be a list"
assert squares == [i * i for i in range(1, n + 1)], "squares should hold the first n squares"
```

:::hint for=comp-check
Start with `[` and end with `]`; put `i * i` first, then the `for` part.
:::

We are now {{ mastery(comprehension) | percent }} sure you have comprehensions
(loops: {{ mastery(loops) | round(2) }}).

:::when status(comprehension) >= ready
Try it with a filter: only the even squares.
:::
:::else
Open the hint, or read the explanation above again, then press Check.
:::
````

`sum-squares` only reads `squares`, so it skips the copy (`nocopy`) and gets a 2-second limit.
How the sample exercises the engine: `total` (hidden) reads `squares` from `loop-squares`,
the nearest provider above it, while `comp-check` reads the reader's `squares` from
`comp-exercise` (the `redefines`). Moving the slider re-runs `loop-squares` and `sum-squares`
and rewrites the sentence; it marks `comp-exercise` and `comp-check` stale but does not run
them. A wrong `warmup` answer drops `variables` from its prior of 0.5 to 0.30 (`not_ready`; the check's
`guess=0.33` is used in the update), so the `lists-and-loops`
section opens with `explain-variables` inline.

---

## 3. Execution model

### Choice: Python, in Pyodide, in a Web Worker, one per open document

- **Language: Python 3** (Pyodide's CPython build). Largest teaching audience, and `ast` is
  in the standard library, so the kernel can check each cell's declarations itself.
- **Out of the page's thread, in a dedicated Web Worker.** A runaway loop cannot freeze the
  page, and terminating the worker is a hard stop that always works.
- **Sandbox: the browser.** The reader's code runs in WebAssembly, in a worker, with no DOM,
  in the reader's own tab: it can do nothing the reader could not do from devtools. The
  worker's script is served with `Content-Security-Policy: connect-src 'self'`, so cells can
  fetch data files shipped with the document and nothing else. This differs from the
  survey's "one container per reader": a server sandbox costs money per reader and the
  prototype has trusted authors, so it moves to "later" (untrusted authors, native packages).
- **No server.** The prototype is static files: the page, the documents, and a self-hosted,
  version-pinned Pyodide distribution (no third-party CDN, so no reader traffic leaves our
  origin). Hosting it costs nothing beyond what is already paid for (Q7).

### The persistent context: outputs per cell, not one shared namespace

The kernel keeps `outputs: dict[cell_id, dict[name, object]]`. To run a cell it builds a
fresh globals dict from **exactly** the cell's declared inputs:

```python
g = {"__builtins__": builtins, "__name__": "__rde__"}
for name, provider in inputs:            # resolved by the graph, page order
    value = outputs[provider][name]
    g[name] = value if nocopy else copy.deepcopy(value)
random.seed(seed)                        # seed = hash(doc_id, cell_id): same run, same numbers
result = await pyodide.code.eval_code_async(code, globals=g)  # last expression is the result
outputs[cell_id] = {n: g[n] for n in provides}   # a missing name fails the run
```

Why per-cell globals:

- **Redefinition is free.** Two cells can both provide `squares`; each reader gets the one
  the graph resolved. No module reloads (Pluto) and no section scopes.
- **Undeclared names cannot leak.** A cell that uses a name it did not declare fails with a
  `NameError` the first time, not later in some other order.
- **Mutation cannot leak.** `squares.append(...)` in a later cell changes its copy, so
  re-running it twice gives the same output. `deepcopy` failing on an object is reported as
  "add `nocopy` to this cell"; `nocopy` cells are marked in the page as "may change its
  inputs".
- Imports are cell-local unless listed in `provides`.

### Dependency graph: declared, checked, ordered by the page

- Declarations are **required**: `provides=` and `uses=` on every cell and code check
  (builtins excluded). The core builds the graph from the file alone, with no Python, so
  `rde check` and every core test run on Erlang.
- The kernel **verifies** each declaration with `ast` when the document loads
  (`Analyze` request): every `provides` name must be bound at the top level, and every free
  name read must be in `uses`, bound earlier in the cell, or a builtin. A mismatch disables
  the cell with the reason shown in the page (Pluto's "disabled with a reason"); the rest of
  the page keeps working.
- **Resolution:** a used name resolves to the nearest provider above the user in page order.
  Inputs provide names too. A name with no provider above is a problem (`Undefined`); a
  second provider without `redefines=` is a problem (`Redefined`). So the graph is a DAG
  whose every edge points up the page, and page order is always a valid run order.
- Graph nodes: cells, inputs, code checks (all may provide or use names), and prose and
  `when` blocks that reference names (they only use).

### Node states and run rules

```
NeverRun ─run─▶ Running ─ok──▶ Fresh ─input or upstream changed─▶ Stale ─run─▶ Running
                        └fail─▶ Errored(msg)      dependents of an Errored node: Blocked(by)
Disabled(problem): never runs (parse, graph or analysis problem)
```

1. **Invalidation.** Changing an input value, editing an exercise cell, or resetting a cell
   marks that node and all its transitive dependents `Stale`. Old values and outputs stay
   on screen, dimmed, with a "stale" mark.
2. **What runs on its own:** after any change, stale nodes that are **visible** (on screen),
   are not `exercise` cells and are not checks run, each after its stale upstream. Prose
   that quotes a stale name counts as visible and pulls its providers. Off-screen stale nodes
   run when they scroll into view. This is the survey's "lazy with visible staleness", plus
   eager re-runs for what the reader is looking at, so a slider feels live.
3. **What runs only when asked:** exercise cells (Run button or Ctrl-Enter) and code checks
   (Check button). A check runs its stale upstream first.
4. **One at a time.** The worker runs one request at a time. The engine sends a plan (stale
   upstream in page order, then the targets); if a node fails, its dependents in the plan
   become `Blocked` and the rest of the plan continues.
5. **Late replies are dropped.** Each request carries a `msg_id`; if the node was edited or
   invalidated after the request went out, its reply is ignored and the node stays `Stale`.
6. **Timeouts.** Each run has a limit (`timeout=`, default 5 s). When the page is
   cross-origin isolated (COOP/COEP headers), the engine first writes SIGINT to Pyodide's
   interrupt buffer and waits 1 s. Otherwise, or if that fails, it terminates the worker and
   starts a new one. A restart loses all outputs: every node goes `Stale`, and rule 2 rebuilds
   what is visible. The timed-out cell shows `Errored("stopped after 5 s")`.
7. **Reload and reconnect.** Python state is never saved. On load, every node starts
   `NeverRun`, the saved inputs and edits are applied, and rule 2 rebuilds what is on screen
   by running the plan in page order. Because order is page order and seeds are fixed, this
   gives the same outputs as before (O1).
8. **Linear fallback.** A cell the analysis cannot see through (it calls `exec`, `eval`,
   `globals()` or `open(..., "w")`) is flagged `opaque`; changing anything above an opaque
   cell marks everything below it stale. That is the survey's linear re-run, used only where
   the graph cannot be trusted.

Output model, from Jupyter: per run, any number of `stream` (stdout/stderr) and
`display_data` messages, then an `execute_result` (the last expression), as MIME bundles
(`text/plain`, `text/html`, `image/png`, `image/svg+xml`). HTML from cell output is shown in
a sandboxed iframe, never inserted into the page.

---

## 4. Reactivity model

### What counts as user state

| State | Where it lives | Who writes it | Saved? |
|---|---|---|---|
| Input values | `Store.inputs` | the reader, through controls | yes |
| Exercise cell sources | `Store.edits` | the reader | yes |
| Python values (simple values and reprs) | `Store.values`, keyed by (provider, name) | the kernel, after each run | no, rebuilt |
| Cell outputs (stream, display, result, error) | `Store.outputs` | the kernel | no, rebuilt |
| Node states | `Store.states` | the engine | no, rebuilt |
| Answers (choice index, pass/fail, attempts) | `Store.answers` | the reader, the kernel for code checks | yes |
| Opened hints | `Store.hints` | the reader | yes |
| Pinned explanation variants | `Store.pins` | the policy, or the reader | yes |
| Mastery | `Store.mastery` | the learner model, from the evidence log | no, replayed from the log |
| Visibility | `Store.visible` | the page (IntersectionObserver) | no |

### Subscriptions

Every block's subscriptions are known when the document is parsed, so nothing is discovered
at run time:

- A cell or code check subscribes to `ValueKey(provider, name)` for each used name, through
  the graph.
- A prose block subscribes to the keys of its `{{ }}` references.
- A `when` block subscribes to the keys in its condition.
- An explain block subscribes to `MasteryKey` for its concept and its direct prerequisites.
- A section heading subscribes to `MasteryKey` for its `requires`.

`engine.subscriptions(engine, block_id) -> List(Key)` returns them; the engine uses them to
decide what a visible block needs run (rule 2 above), and tests use them to prove that a
change reaches exactly the right blocks.

### Re-rendering: functional core, thin shell

All state changes go through one pure function in `rde_core`:

```
engine.step(engine, event, now_ms) -> #(engine, List(Effect))
```

The page (Lustre, MVU) holds the `Engine` as its model. A Lustre message wraps an engine
`Event`; `update` calls `step` and turns each `Effect` into a Lustre effect (post to the
worker, write IndexedDB, start a timer). `view` is a pure function of the engine, so
re-rendering is Lustre's normal diff of the whole view; documents are tutorial-sized, so no
finer-grained memoising is planned for the prototype.

Two rules keep the page calm while someone reads:

- **Explanation variants are pinned.** The policy picks a variant when the explain block
  first becomes visible and pins it. New evidence never swaps text under the reader's eyes;
  if the policy would now pick a different level, a small "There is a version of this for
  where you are now" link appears. The reader can switch variants with tabs at any time; a
  reader's pick wins until the next graded answer on that concept.
- **Stale values stay visible**, dimmed, until the re-run lands. They never disappear.

---

## 5. Learner model

### Concept graph

Concepts come from the front matter. `requires` edges must be acyclic (a cycle is a document
problem that `rde check` reports and the page shows; the involved concepts keep only their
own BKT estimate). Cells, sections and checks tag concepts with `teaches=` / `concept=`; a
tag naming no declared concept is a problem.

### Estimator: Bayesian Knowledge Tracing per concept

Per concept, `p` = P(the reader knows it). Defaults, overridable per concept in the front
matter (`bkt = {...}`):

| Parameter | Meaning | Default |
|---|---|---|
| `prior` | P(L0), known before the document | 0.3 |
| `learn` | P(T), learned at each opportunity | 0.2 |
| `guess` | P(G), right without knowing | 0.2 (a choice check may set `guess=`, e.g. 1/options) |
| `slip` | P(S), wrong despite knowing | 0.1 |

Update after a graded observation:

```
correct:   p' = p(1-S) / (p(1-S) + (1-p)G)
incorrect: p' = pS / (pS + (1-p)(1-G))
then:      p  = p' + (1 - p')T
```

Reference numbers (defaults), which the tests pin:

| Start | Observation | Result |
|---|---|---|
| 0.3 | correct | 0.726829 |
| 0.726829 | correct | 0.938334 |
| 0.938334 | correct | 0.988485 |
| 0.3 | incorrect | 0.240678 |
| 0.5 | incorrect | 0.288889 |
| 0.5 | correct | 0.854545 |
| 0.726829 | incorrect | 0.399665 |

### Status: two thresholds, and "unknown"

One right answer from the default prior reaches 0.73; reaching 0.95 takes three in a row.
A single threshold of 0.95 would gate almost every reader out of every section, so there are
two, and a fourth state for "no evidence yet":

| Status | Rule |
|---|---|
| `unknown` | no graded evidence for this concept (and none propagated to it) |
| `not_ready` | estimate < `ready` (0.6) |
| `ready` | `ready` ≤ estimate < `mastered` |
| `mastered` | estimate ≥ `mastered` (0.95) |

Authors who want a concept to reach `mastered` put two or three checks on it.

### Evidence events

Every event is appended to the log with a sequence number and a time. Only `answered`
changes BKT; the others are kept so PFA or Elo can be fitted later without changing the data.

| Event | Fields | Effect on BKT |
|---|---|---|
| `answered` | check, concepts, correct, attempt number, guess override | First attempt per check only: one BKT update per concept (with attribution, below). Later attempts are logged, not counted (the Cognitive Tutor first-attempt rule, so retrying cannot farm mastery) |
| `hint_opened` | check, concepts | If opened before the first attempt, that first attempt counts as incorrect whatever its outcome |
| `cell_ran` | cell, teaches, outcome (ok, error, timeout), edited or not | none |
| `variant_shown` | explain block, concept, level, chosen by (policy, reader) | none |
| `section_reached` | heading id | none |

A code check whose upstream is `Errored`, `Blocked` or `Disabled` does not run and records
nothing: the reader never got a fair try.

### Propagation and attribution

- **Mastery flows down to prerequisites.** The effective estimate of a concept is
  `max(own p, mastered)` if any concept that requires it (transitively) is `mastered`;
  otherwise its own `p`. This is computed when read, never written back, so the log stays
  the only truth.
- **Failure is blamed on a weak prerequisite first.** On an incorrect first attempt at a check
  tagged with concept C: if any direct prerequisite of C has status `not_ready`, the
  incorrect update goes to the weakest such prerequisite **instead of** C; otherwise it goes
  to C. Prerequisites with status `unknown` are not blamed (there is no evidence against
  them). A correct answer updates every tagged concept.
- A check tagged with several concepts applies the rules above to each tag.

### Policy: which explanation, and when to back up

For an explain block about concept C, with direct prerequisites P:

| Prerequisites | C's status | What the page shows |
|---|---|---|
| any `not_ready` | any | First, the explain block(s) for the weakest `not_ready` prerequisite (its `intro` variant, marked "A quick review"), then C's `intro` variant |
| none `not_ready` | `unknown` | `standard` (the author's default path for a first read) |
| none `not_ready` | `not_ready` | `intro` |
| none `not_ready` | `ready` | `standard` |
| none `not_ready` | `mastered` | `advanced`, collapsed under "You've shown you know this. Show anyway" |

If the chosen level has no variant, the nearest one is used (`intro` → `standard` →
`advanced`, or the reverse).

**Section gate (the outer fringe, from Knowledge Space Theory).** A section whose `requires`
includes a `not_ready` concept opens with "Before this section" and the remediation explain
blocks for those concepts, weakest first. `unknown` prerequisites do not gate: the reader
just reads on. Sections are never hidden; the gate adds review, it does not lock content.

---

## 6. Module boundaries and interfaces

### Packages

```
rde_core   (Gleam, targets Erlang and JavaScript; pure: no I/O, no FFI)
  rde/doc            document types                       ← contract
  rde/doc/parse      file text → Document
  rde/expr           {{ refs }} and when-conditions: parse, evaluate
  rde/graph          dependency DAG: build, invalidate, plan
  rde/kernel         kernel messages + JSON codecs        ← contract
  rde/learner        concept graph, BKT, evidence, policy
  rde/evidence       evidence event types + JSON codecs   ← contract
  rde/store          Store, Key, lookups
  rde/engine         step(Engine, Event) → #(Engine, List(Effect))
  rde/save           saved progress types + JSON codecs
rde_web    (Gleam → JavaScript, Lustre)
  rde_web            Lustre app: model = Engine; effects → FFI
  rde_web/render     view(Engine) → Element(Msg)
  rde_web/kernel     FFI: start, post, interrupt, terminate the worker
  rde_web/persist    FFI: IndexedDB read/write, export/import
  priv/kernel/worker.mjs   loads Pyodide, speaks rde/kernel JSON
  priv/kernel/kernel.py    outputs store, execute, analyze (section 3)
rde_cli    (Gleam, Erlang)   `rde check <file>`: parse + graph + concept problems
```

The same three-package split Vindor uses: the pure package builds for both targets, so the
CLI and any later server replay the same parser, graph and learner code as the page.

```
                     ┌──────────── rde_web (browser) ─────────────┐
 doc.md ──fetch──▶   │  Lustre update ──Event──▶ engine.step ─────┼──Effect──┐
                     │      ▲                     (rde_core)      │          │
                     │      │ view(Engine)                         │          ▼
                     │  render ◀── Store ◀── graph, learner, expr  │   kernel FFI ──postMessage──▶ Worker
                     │                                             │   persist FFI ──▶ IndexedDB   (Pyodide,
                     └─────────────────────────────────────────────┘                                kernel.py)
```

### Contract modules (land first, in one small PR, before the parallel work)

```gleam
//// rde/doc: the parsed document. Ids are wrapped so they cannot be mixed up.
pub type BlockId { BlockId(String) }
pub type ConceptId { ConceptId(String) }
pub type Name { Name(String) }

pub type Document {
  Document(
    id: String,
    title: String,
    version: String,               // "sha256:<hex>" of the file text
    concepts: List(Concept),
    thresholds: Thresholds,
    blocks: List(Block),           // page order; nested blocks inside their parent
  )
}

pub type Concept {
  Concept(id: ConceptId, name: String, requires: List(ConceptId), bkt: BktParams)
}
pub type BktParams { BktParams(prior: Float, learn: Float, guess: Float, slip: Float) }
pub type Thresholds { Thresholds(ready: Float, mastered: Float) }

pub type Block {
  Heading(id: BlockId, line: Int, level: Int, text: String, section: Option(Section))
  Prose(id: BlockId, line: Int, markdown: String, refs: List(InlineRef))
  StaticCode(id: BlockId, line: Int, info: String, source: String)
  CellBlock(id: BlockId, line: Int, cell: Cell)
  InputBlock(id: BlockId, line: Int, input: Input)
  CheckBlock(id: BlockId, line: Int, check: Check)
  Hint(id: BlockId, line: Int, target: BlockId, body: List(Block))
  Explain(id: BlockId, line: Int, concept: ConceptId, show: Show, variants: List(Variant))
  When(id: BlockId, line: Int, condition: Condition, then: List(Block), otherwise: List(Block))
}

pub type Section { Section(requires: List(ConceptId), teaches: List(ConceptId)) }

/// Prose markdown has each {{ }} replaced by the placeholder "\u{E000}<index>\u{E001}";
/// the renderer swaps placeholders in mork's AST for live values.
pub type InlineRef { InlineRef(ref: Ref, format: Format) }

pub type Cell {
  Cell(
    source: String,
    provides: List(Name),
    uses: List(Name),
    redefines: List(Name),
    teaches: List(ConceptId),
    hidden: Bool,
    exercise: Bool,
    nocopy: Bool,
    timeout_ms: Int,
  )
}

pub type Input { Input(name: Name, label: String, kind: InputKind) }
pub type InputKind {
  Slider(min: Float, max: Float, step: Float, default: Float)
  NumberBox(default: Float)
  TextBox(default: String)
  Choose(options: List(String), default: Int)
}

pub type Check {
  ChoiceCheck(concepts: List(ConceptId), prompt: String, options: List(String), correct: Int, guess: Option(Float))
  CodeCheck(concepts: List(ConceptId), source: String, uses: List(Name), timeout_ms: Int)
}

pub type Show { Always OnlyAsRemediation }
pub type Level { Intro Standard Advanced }
pub type Variant { Variant(level: Level, body: List(Block)) }

pub type Scalar { SInt(Int) SFloat(Float) SText(String) SBool(Bool) SNone }

/// Learner status, here so rde/doc, rde/expr and rde/learner share it without an import cycle.
pub type MasteryStatus { Unknown NotReady Ready Mastered }

/// Inline references and when-conditions (grammar in section 2). Parsed by rde/expr.
pub type Ref {
  NameRef(Name)
  MasteryRef(ConceptId)
  StatusRef(ConceptId)
  AnsweredRef(BlockId)
  CorrectRef(BlockId)
}
pub type Format { AsRepr Round(Int) Percent }
pub type Op { Eq Ne Lt Le Gt Ge }
pub type Literal { LNumber(Float) LText(String) LBool(Bool) LStatus(MasteryStatus) }
pub type Condition {
  Compare(Ref, Op, Literal)
  Truthy(Ref)
  Not(Condition)
  And(Condition, Condition)
  Or(Condition, Condition)
}
```

```gleam
//// rde/kernel: messages between the engine and the Python worker. Jupyter-shaped
//// on the wire: {"header": {"msg_id", "msg_type"}, "parent_header": {"msg_id"}, "content": {...}}.
pub type Request {
  /// Check each cell's declarations once, when the document loads.
  Analyze(msg_id: String, cells: List(#(BlockId, String)))
  /// Run a cell or a code check. `inputs` is the graph's resolution: name → provider.
  Execute(
    msg_id: String,
    node: BlockId,
    kind: ExecKind,
    code: String,
    inputs: List(#(Name, BlockId)),
    provides: List(Name),
    copy_inputs: Bool,
    seed: Int,
  )
  /// An input's value becomes outputs[node][name] in the kernel.
  SetValue(msg_id: String, node: BlockId, name: Name, value: Scalar)
  /// Drop stored outputs (cells removed or reset).
  Forget(msg_id: String, nodes: List(BlockId))
}
pub type ExecKind { RunCell RunCheck }

pub type Message {
  KernelReady(python_version: String, pyodide_version: String)
  AnalyzeReply(parent: String, results: List(#(BlockId, Analysis)))
  Stream(parent: String, stream: StreamName, text: String)
  Display(parent: String, data: MimeBundle)
  ExecuteResult(parent: String, data: MimeBundle)
  ExecuteReply(parent: String, status: RunStatus, values: List(#(Name, Value)), duration_ms: Int)
}
pub type Analysis { Analysis(bound: List(Name), free: List(Name), opaque: Bool) }
pub type StreamName { Stdout Stderr }
pub type MimeBundle { MimeBundle(items: List(#(String, String))) }   // mime type → data
pub type RunStatus { Succeeded  Failed(ename: String, evalue: String, traceback: List(String)) }
pub type Value { Simple(Scalar) Opaque(type_name: String, repr: String) }

pub fn encode_request(request: Request) -> json.Json
pub fn message_decoder() -> decode.Decoder(Message)
pub fn request_decoder() -> decode.Decoder(Request)    // for the Node test harness
pub fn encode_message(message: Message) -> json.Json
```

Timeouts are not a kernel message: the engine starts a timer per request and, on expiry,
emits `Interrupt` or `RestartKernel` (section 3, rule 6).

```gleam
//// rde/evidence: the append-only log the learner model is computed from.
pub type Evidence {
  Evidence(seq: Int, at_ms: Int, doc_id: String, doc_version: String, event: EvidenceEvent)
}
pub type EvidenceEvent {
  Answered(check: BlockId, concepts: List(ConceptId), correct: Bool, attempt: Int, guess: Option(Float))
  HintOpened(check: BlockId, concepts: List(ConceptId))
  CellRan(cell: BlockId, teaches: List(ConceptId), outcome: RunOutcome, edited: Bool)
  VariantShown(block: BlockId, concept: ConceptId, level: doc.Level, chosen_by: Chooser)
  SectionReached(heading: BlockId)
}
pub type RunOutcome { RanOk RanError RanTimeout }
pub type Chooser { ByPolicy ByReader }

pub fn encode(evidence: Evidence) -> json.Json
pub fn decoder() -> decode.Decoder(Evidence)
```

### Worker A: runtime (kernel) — `rde/kernel` codecs, `rde_web/kernel`, `priv/kernel/*`

```gleam
//// rde_web/kernel: the page's handle on the Python worker (JavaScript FFI).
pub opaque type Kernel

/// Start a worker; `on_message` receives every decoded worker message.
pub fn start(on_message: fn(kernel.Message) -> Nil, on_crash: fn(String) -> Nil) -> Kernel
pub fn post(kernel: Kernel, request: kernel.Request) -> Nil
/// True when the page is cross-origin isolated, so `interrupt` can work.
pub fn can_interrupt(kernel: Kernel) -> Bool
pub fn interrupt(kernel: Kernel) -> Nil          // writes SIGINT (2) to the interrupt buffer
pub fn terminate(kernel: Kernel) -> Nil
```

`kernel.py` behaviour, which the Node harness tests directly (section 8):

- `Execute`: builds globals from `inputs` (section 3), deep-copies unless `copy_inputs` is
  false, seeds `random`, runs with `eval_code_async`, captures stdout and stderr as `Stream`
  messages, sends the last expression as `ExecuteResult`, stores `provides` in `outputs`,
  replies `ExecuteReply` with each provided name as `Simple` (int, float, str, bool, None)
  or `Opaque(type name, repr cut at 200 chars)`. A missing provided name is
  `Failed("NameError", "cell did not define 'x'")`. For `RunCheck`, any exception is
  `Failed` and nothing is stored.
- `Analyze`: for each cell, the names bound at the top level, the free names read, and
  `opaque` when it calls `exec`, `eval`, `globals`, `locals`, `vars` or `open` for writing.
- `SetValue`, `Forget`: update `outputs`.

### Worker B: learner model — `rde/learner`

```gleam
//// rde/learner: what the reader knows, per concept, from the evidence log.
pub opaque type ConceptGraph
pub type Problem { UnknownConcept(ConceptId) ConceptCycle(List(ConceptId)) }

pub fn concept_graph(concepts: List(doc.Concept), thresholds: doc.Thresholds)
  -> #(ConceptGraph, List(Problem))
pub fn prerequisites(graph: ConceptGraph, concept: ConceptId) -> List(ConceptId)   // direct

pub opaque type Mastery    // per concept: p, has_evidence, successes, failures;
                           // per check: first attempt seen, hint opened before it

pub fn empty(graph: ConceptGraph) -> Mastery
pub fn observe(mastery: Mastery, graph: ConceptGraph, evidence: evidence.Evidence) -> Mastery
pub fn replay(graph: ConceptGraph, log: List(evidence.Evidence)) -> Mastery   // fold of observe, by seq

pub fn raw(mastery: Mastery, concept: ConceptId) -> Option(Float)   // None: no evidence
pub fn estimate(mastery: Mastery, graph: ConceptGraph, concept: ConceptId) -> Float  // with propagation
pub fn status(mastery: Mastery, graph: ConceptGraph, concept: ConceptId) -> doc.MasteryStatus
pub fn counts(mastery: Mastery, concept: ConceptId) -> #(Int, Int)  // successes, failures (for PFA later)

pub type Choice { Choice(review: List(ConceptId), level: doc.Level, collapsed: Bool) }
pub fn choose(mastery: Mastery, graph: ConceptGraph, concept: ConceptId) -> Choice
pub fn section_gate(mastery: Mastery, graph: ConceptGraph, requires: List(ConceptId))
  -> List(ConceptId)   // not_ready concepts, weakest first; [] means ready

/// Pure BKT step, exposed for tests.
pub fn bkt_update(p: Float, params: doc.BktParams, correct: Bool) -> Float
```

### The rest of the core — `rde/doc/parse`, `rde/expr`, `rde/graph`, `rde/store`, `rde/engine`

```gleam
//// rde/doc/parse
pub type ParseError { ParseError(line: Int, message: String) }
pub fn parse(text: String) -> Result(doc.Document, List(ParseError))

//// rde/expr
// The expression types (Ref, Format, Condition, ...) live in rde/doc; this module
// parses and evaluates them.
pub type Resolved { Known(kernel.Value) KnownStatus(doc.MasteryStatus) Missing }
pub fn parse_ref(text: String) -> Result(doc.InlineRef, String)
pub fn parse_condition(text: String) -> Result(doc.Condition, String)
pub fn refs(condition: doc.Condition) -> List(doc.Ref)
pub fn evaluate(condition: doc.Condition, lookup: fn(doc.Ref) -> Resolved) -> Bool
pub fn format(resolved: Resolved, format: doc.Format) -> String

//// rde/graph
pub opaque type Graph
pub type Problem {
  Undefined(name: Name)
  Redefined(name: Name, first: BlockId)
  Mismatch(declared: List(Name), found: List(Name), which: String)   // from Analyze
  DuplicateId(BlockId)
}
pub type NodeState {
  NeverRun
  Running(msg_id: String)
  Fresh
  Stale
  Errored(message: String)
  Blocked(by: BlockId)
  Disabled(problem: Problem)
}
pub fn build(document: doc.Document) -> Graph
pub fn problems(graph: Graph) -> List(#(BlockId, Problem))
pub fn with_analysis(graph: Graph, results: List(#(BlockId, kernel.Analysis))) -> Graph
pub fn inputs_of(graph: Graph, node: BlockId) -> List(#(Name, BlockId))   // resolved providers
pub fn provider_at(graph: Graph, at: BlockId, name: Name) -> Option(BlockId)
pub fn dependents(graph: Graph, node: BlockId) -> List(BlockId)           // transitive, page order
pub fn invalidate(graph: Graph, states: Dict(BlockId, NodeState), changed: BlockId)
  -> Dict(BlockId, NodeState)
pub fn plan(graph: Graph, states: Dict(BlockId, NodeState), targets: List(BlockId))
  -> List(BlockId)   // stale or never-run upstream, then targets, page order, no disabled nodes

//// rde/store
pub type Answer { ChoiceAnswer(index: Int, correct: Bool, attempts: Int) CodeAnswer(passed: Bool, attempts: Int) }
pub type Pin { Pin(level: doc.Level, by: evidence.Chooser) }
pub type Output { Out(kernel.StreamName, String) Shown(kernel.MimeBundle) Returned(kernel.MimeBundle) Raised(kernel.RunStatus) }
pub type Store {
  Store(
    states: Dict(BlockId, graph.NodeState),
    values: Dict(#(BlockId, Name), kernel.Value),
    outputs: Dict(BlockId, List(Output)),
    inputs: Dict(BlockId, Scalar),
    edits: Dict(BlockId, String),
    answers: Dict(BlockId, Answer),
    hints: Set(BlockId),
    pins: Dict(BlockId, Pin),
    mastery: learner.Mastery,
    visible: Set(BlockId),
  )
}
pub type Key {
  ValueKey(provider: BlockId, name: Name)
  StateKey(BlockId)
  AnswerKey(BlockId)
  MasteryKey(ConceptId)
}

//// rde/engine
pub opaque type Engine     // document, graph, concept graph, store, pending requests, next seq
pub type Event {
  Loaded(saved: Option(save.Progress), log: List(evidence.Evidence))
  BlockVisible(BlockId)
  BlockHidden(BlockId)
  RunClicked(BlockId)                 // exercise cell or code check
  SourceEdited(BlockId, String)       // exercise cells only
  CellReset(BlockId)
  InputChanged(BlockId, Scalar)
  ChoiceAnswered(BlockId, Int)
  HintOpened(BlockId)
  VariantPicked(BlockId, doc.Level)
  FromKernel(kernel.Message)
  KernelCrashed(String)
  TimedOut(msg_id: String)
}
pub type Effect {
  ToKernel(kernel.Request)
  StartTimer(msg_id: String, ms: Int)
  Interrupt
  RestartKernel                       // terminate, start, then the engine re-sends Analyze and SetValue
  AppendEvidence(evidence.Evidence)
  SaveProgress(save.Progress)
}
pub fn new(document: doc.Document) -> Engine
pub fn step(engine: Engine, event: Event, now_ms: Int) -> #(Engine, List(Effect))
pub fn document(engine: Engine) -> doc.Document
pub fn store(engine: Engine) -> Store
pub fn graph(engine: Engine) -> graph.Graph
pub fn concepts(engine: Engine) -> learner.ConceptGraph
pub fn subscriptions(engine: Engine, block: BlockId) -> List(Key)
pub fn lookup(engine: Engine, at: BlockId) -> fn(doc.Ref) -> expr.Resolved
pub fn choice_for(engine: Engine, explain: BlockId) -> learner.Choice   // pinned or policy
```

### Renderer — `rde_web/render`

```gleam
pub type Msg { EngineEvent(engine.Event) Copy(BlockId) ToggleOutput(BlockId) }
pub fn view(engine: engine.Engine) -> Element(Msg)
pub fn block(engine: engine.Engine, id: BlockId) -> Element(Msg)
```

One view function per block kind, each reading only `engine.store`, `engine.lookup` and
`engine.choice_for`. Visibility comes from an IntersectionObserver in a small FFI that
dispatches `BlockVisible` / `BlockHidden`. Prose: `mork` parses the markdown, and the
renderer maps mork's AST to Lustre elements, swapping placeholders for formatted refs. Cell
HTML outputs go in a sandboxed iframe. Exercise cells use a plain `<textarea>` in the
prototype (a code editor is later).

### Who builds what in parallel

1. **Contract PR (half a day, one worker):** `rde/doc`, `rde/kernel` (types + codecs),
   `rde/evidence`, empty-bodied `rde/learner` and `rde/engine` signatures with `todo`,
   the sample document as a fixture. Merged before the split.
2. **Worker A (runtime):** `kernel.py`, `worker.mjs`, `rde_web/kernel` FFI, the Node
   harness. Depends only on `rde/kernel`.
3. **Worker B (learner model):** `rde/learner` against `rde/doc` and `rde/evidence`. Pure
   Gleam, tests on both targets.
4. Parser, `expr` and `graph` can go to either worker, or a third, at the same time: they
   depend only on `rde/doc`.

---

## 7. Persistence

### What is saved and what is rebuilt

| Saved (IndexedDB) | Rebuilt on load |
|---|---|
| Input values, exercise sources (with the hash of the author's original), answers, opened hints, pinned variants, last position (block id), the evidence log | Python values and outputs (by replay, section 3 rule 7), node states, mastery (by `learner.replay`) |

### Where

Browser IndexedDB, database `rde`, version 1:

| Object store | Key | Value |
|---|---|---|
| `meta` | `"reader"` | `{"reader": "r_<random 16 hex>", "created_at": "<ISO time>"}` |
| `progress` | `[reader, doc_id]` | one `Progress` record (below) |
| `evidence` | `[reader, doc_id, seq]` | one `Evidence` record |

Progress is written after every change that alters saved state, debounced by 500 ms;
evidence is written as each event happens. Nothing leaves the device in the prototype.

### Format

JSON, with a `schema` number so later versions can migrate. The codecs live in `rde/save`
and `rde/evidence`, so the CLI and a later server read the same records.

```json
{"schema": 1, "reader": "r_3f9c0a1b2c3d4e5f", "doc": "py-lists",
 "doc_version": "sha256:9b1e…", "position": "comp-exercise",
 "inputs": {"n": {"int": 5}},
 "edits": {"comp-exercise": {"source": "squares = [i * i for i in range(1, n + 1)]",
                              "base": "sha256:41c2…"}},
 "answers": {"warmup": {"choice": 1, "correct": true, "attempts": 1},
             "comp-check": {"passed": true, "attempts": 2}},
 "hints": ["comp-check"],
 "pins": {"explain-comp": {"level": "standard", "by": "policy"}},
 "saved_at": "2026-12-25T15:04:05Z"}
```

```json
{"seq": 4, "at": "2026-12-25T15:03:51Z", "doc": "py-lists", "doc_version": "sha256:9b1e…",
 "kind": "answered", "check": "comp-check", "concepts": ["comprehension", "lists"],
 "correct": false, "attempt": 1}
```

**Export and import.** "Download my progress" writes JSON Lines: a header line
`{"rde": 1, "reader": …, "doc": …}`, the progress line, then one line per evidence event.
Import merges by `(reader, doc, seq)` and keeps the newer progress record.

**When the document changes.** `doc_version` changes with the file. Ids are the stable
link: inputs, answers, pins and events for ids that still exist are kept. An exercise whose
author source changed (`base` differs) shows "The original of this cell changed: keep yours
or take the new one". Events for removed checks stay in the log; events naming a concept the
document no longer declares are skipped by `replay`. Pins whose explain block lost the pinned
level are dropped.

---

## 8. Milestones and test plan

Each milestone becomes a tsk epic (or a step on one epic) when the owner approves this PRD.

| | Milestone | What works at the end | Size |
|---|---|---|---|
| M1 | **Contract and pure core** | `rde_core` with the contract PR, parser, `expr`, `graph`, `learner`, `save`; the sample document parses, builds its graph and replays a scripted evidence log on both targets. `rde check py-lists.md` prints no problems | about 3 days (contract half a day, then two workers) |
| M2 | **Kernel** (starts after the contract PR, alongside M1) | `kernel.py` + `worker.mjs` + `rde_web/kernel`; the Node harness runs every cell of the sample document through Pyodide, checks declarations with `Analyze`, and recovers from an infinite loop | about 3 days |
| M3 | **Engine and page** | `rde/engine` and the Lustre page: the sample document in a browser with live slider, stale marks, exercise and checks, hints, variants and remediation, mastery in prose, reload restoring everything, export and import | about 4–5 days |
| M4 | **Authoring and a second document** | `rde check` reports every problem with a line number; an authoring guide (`docs/authoring.md` in the new repo); a second real document written only from the guide; a browser check for both documents | about 2–3 days |

### Test plan

**Core unit tests** (gleeunit, both targets, names as sentences per the repo convention):

- Parser: the sample document parses to an expected `Document` (golden test); each
  malformed case gives the right line number (missing id, unclosed fence, two `[x]`, `else`
  without `when`, unknown attribute, bad TOML).
- `expr`: every grammar form parses; `unknown` comparisons are false; a missing value makes
  `Compare` false and `Not(Compare)` true; formats `round(2)` and `percent`.
- Graph: a name resolves to the nearest provider above; `total` reads `loop-squares` and
  `comp-check` reads `comp-exercise` in the sample; `Undefined` and `Redefined` are reported
  and only the offending block is disabled; every edge points up the page (checked over
  generated documents); `invalidate` marks exactly the transitive dependents; `plan` returns
  stale upstream in page order and skips disabled nodes; dependents of an errored node become
  `Blocked`; an `opaque` cell makes everything below it stale.
- Learner: `bkt_update` reproduces the reference table to 1e-6; only the first attempt per
  check counts; a hint before the first attempt makes it count as incorrect; failure blamed
  on the weakest `not_ready` prerequisite, never on an `unknown` one; mastered concepts lift
  their prerequisites on read but not in `raw`; `status` boundaries at exactly 0.6 and 0.95;
  `choose` matches every row of the policy table, including the nearest-level fallback;
  `replay(log)` equals folding `observe`; a concept cycle is reported and does not crash.
- Engine (scripted events in, effects out): `InputChanged` on `n` yields `ToKernel` for
  `SetValue`, `loop-squares` and `sum-squares` only when visible, and marks `comp-exercise`
  and `comp-check` stale without running them; a late reply is dropped; `TimedOut` yields
  `Interrupt` or `RestartKernel`, then every node goes stale and visible ones are re-planned;
  `ChoiceAnswered` appends exactly one `Answered` evidence and a `SaveProgress`; pinned
  variants do not change after new evidence.
- Save and evidence codecs: round-trip every record; a schema-1 record decodes after a
  document version change.

**Kernel tests** (Node, `node --test`, Pyodide in Node, under the CPU cap):

- Each sample cell returns the expected values; per-cell globals hide undeclared names
  (`NameError`); a mutating cell run twice gives the same output (deepcopy); a fixed seed
  gives the same `random` output on two runs; `Analyze` returns the right bound and free
  names and flags `exec`; a missing provided name fails; stdout arrives as `Stream`; a
  `while True: pass` cell is stopped by `terminate` and a new worker serves the next request.

**Browser check** (headless chromium, like Vindor's `make browser-check`, desktop and phone
width), on the sample document:

1. The page shows prose before Python is ready; cells say "Starting Python…".
2. Moving the slider to 5 changes the sentence to "The first 5 squares add up to 55".
3. `comp-exercise` and `comp-check` show "stale" after the slider moves.
4. A wrong `warmup` answer shows the `when` note and `explain-variables` at the top of
   "Lists and loops".
5. Running the exercise unchanged and pressing Check shows the assertion message; the
   correct comprehension passes, and the mastery sentence changes.
6. Reload: slider at 5, the exercise text, answers, hints and the pinned variant are all
   back, and the sentence shows 55 again after the replay.
7. Export, clear site data, import: the same state returns.

**Acceptance:** every feature in section 2's table appears in the sample document, and a
test in the lists above exercises it. M1 adds a table to the new repo's README mapping each
feature to its sample line and its test.

---

## Assumptions / open questions for the user

Each line is a guess this PRD made so work could go on. The ones marked **blocks** must be
answered before the milestone named.

1. **Q1. Where does it live? (blocks M1)** Assumed: a new repo next to rookery,
   `~/github/_gleam/reactive-docs`, Apache-2.0 like Vindor, not inside the Vindor packages
   (Vindor's `vindor-core` is for contract-finding rules). This PRD sits in Vindor's
   `docs/prd/` only because the research did. Say if it should be a directory in this repo
   instead.
2. **Q2. Is this a Vindor feature or a separate project? (blocks the tsk epics)** Assumed
   separate, so its epics go on the desk or a new project, not "Vindor upkeep". Vindor could
   use it later for member guides (how set-asides work, how to read a notice), but nothing
   here assumes that.
3. **Q3. The objectives.** O1–O3 are rebuilt from the card's title after it was cut off at
   "Persi…". If the original list had more (collaboration, multiple languages, authoring by
   non-programmers, LLM-written explanations), they are not in this PRD.
4. **Q4. Audience.** Assumed: programming tutorials in Python, read on a laptop in a desktop
   browser (phones get a readable page; typing code on a phone is not designed for).
5. **Q5. Stack.** Chosen: Gleam (pinned like Vindor, through `mise`), Lustre for the page,
   `tom` for front matter, `mork` for Markdown, Pyodide for Python. Rejected: TypeScript and
   React (a second toolchain for the owner to keep), Python on a server (costs money per
   reader). Not verified yet: that `mork` 1.12.3 builds for the JavaScript target; if it does
   not, M1 falls back to `commonmark` 0.1.8 (both targets, but last released 2024).
6. **Q6. Pyodide's first load.** Pyodide is a download of several megabytes; the page renders
   prose at once and cells wait. Assumed acceptable for a tutorial. If not, the later
   server kernel is the answer.
7. **Q7. Hosting.** Static files only. Not decided where: a path on vindor.io, GitHub Pages,
   or the Fly app that already runs. No paid resource is proposed. The SIGINT interrupt needs
   COOP/COEP headers; without them, timeouts terminate the worker instead (works, just
   slower to recover).
8. **Q8. Readers and accounts.** Assumed: anonymous, one browser, data never leaves the
   device. Sync between devices (likely AT Protocol records on rookery, the way Vindor's
   members work) is a later version and needs its own PRD.
9. **Q9. Authors are trusted.** The prototype runs only documents we write. Untrusted
   documents need the worker on a separate origin and a review of what a hostile cell could
   do in the reader's browser.
10. **Q10. No AI-written explanations or AI grading in the prototype.** Every variant is
    written by the author. Free-text answers judged by Jev (TypeSafe) are a natural later
    check type, with its cost per answer stated first.
11. **Q11. Learner model choices that are judgement calls.** Defaults 0.3 / 0.2 / 0.2 / 0.1
    (from the survey), thresholds 0.6 and 0.95, first-attempt-only counting, a hint before
    the first attempt counting as wrong, blaming only `not_ready` prerequisites (never
    `unknown` ones) and blaming them *instead of* the concept. All are constants in one
    place in `rde/learner`, so changing any is a one-line change plus its test.
12. **Q12. Declarations are required.** Authors must write `provides=` and `uses=` on every
    cell. This is more typing than Marimo's inference, but it keeps the core free of Python
    and is how a second language would plug in. If authoring feels heavy in M4, a later
    `rde fill` can write them from `Analyze`.
13. **Q13. One reader at a time per document per browser tab.** Two tabs on the same
    document each run their own kernel and both write progress; the later write wins.
    Assumed fine for a prototype.
