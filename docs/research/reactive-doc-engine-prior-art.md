# Prior art for a stateful reactive documentation engine

Survey written 2026-12-22 for the design of a "Stateful Reactive Documentation
Engine": reactive documents + an intelligent tutoring system (ITS) learner model +
a notebook kernel with a persistent, top-to-bottom execution context.

Three questions drive the survey: how does each system track **state and
dependencies**, what does it do well, and what should we **borrow or avoid**.
Recommendations are at the end.

## 1. Reactive and explorable documents

### Observable (notebooks and Observable Framework)

- **Core model.** Each cell is a named expression in a JavaScript runtime. The
  runtime builds a dependency graph from the free variables a cell references;
  a cell re-runs whenever any input changes. Cells are *unordered*: position on
  the page has no effect on evaluation order.
- **State and dependencies.** Static analysis of each cell's source finds its
  references. Generators and promises are first-class: a cell that yields re-runs
  its dependents on every value, which is how `viewof` inputs drive the page.
- **Strengths.** Dependency tracking is automatic, no stale state is possible,
  inputs are ordinary values, and the runtime (`@observablehq/runtime`) is small
  and embeddable outside the notebook UI.
- **Weaknesses.** Global namespace per notebook; no cycles allowed (a cycle is an
  error); unordered cells surprise readers who expect prose order; JavaScript
  only.
- **Borrow.** The small, embeddable runtime with a graph built by static analysis.
  Reactive `Inputs` as plain values that prose can reference.
  **Avoid.** Unordered cells for a *document*: the reader follows the page, so
  the page order must also be a valid evaluation order.
- Links: https://observablehq.com/@observablehq/how-observable-runs,
  https://github.com/observablehq/runtime,
  https://observablehq.com/framework/reactivity

### Marimo (Python)

- **Core model.** A Python notebook stored as a plain `.py` file. Each cell's
  *defined* and *referenced* names are found by static analysis of the AST; the
  result is a directed acyclic graph (DAG). Running a cell runs its descendants
  (or marks them stale, in lazy mode).
- **State and dependencies.** Invariant: a global name may be defined by **one
  cell only**; redefining it in another cell is an error. No cycles. Because the
  DAG is explicit, Marimo can also run as a script or app with the same file.
- **Strengths.** Deterministic: a notebook is reproducible from its file. Stale
  cells are impossible in eager mode and are visibly flagged in lazy mode.
  UI elements (sliders, forms) are cells too, so the page is already an
  explorable document. The on-disk format is diffable and testable.
- **Weaknesses.** The one-definition rule is a real constraint for teaching
  material ("now redefine `f` to fix the bug" needs a new name). Static
  analysis misses dynamic definitions (`globals()[...]`, `exec`). Python only;
  mutation of a shared object is not tracked, only rebinding of names.
- **Borrow.** The DAG-by-static-analysis, the one-definition rule as the thing
  that *makes* the DAG honest, lazy mode with a visible stale marker, and
  plain-text storage. **Avoid.** Nothing structural; the cost is the
  redefinition constraint, which the design must consciously accept.
- Links: https://docs.marimo.io/guides/reactivity/,
  https://docs.marimo.io/guides/understanding_errors/multiple_definitions/,
  https://docs.marimo.io/guides/expensive_notebooks/

### Pluto.jl (Julia)

- **Core model.** Same idea as Marimo, three years earlier: each cell is parsed
  to find assigned and referenced symbols (via `ExpressionExplorer.jl`); a
  topological order is computed; changing one cell re-runs everything
  downstream.
- **State and dependencies.** One definition per global symbol; cycles and
  multiple definitions disable the offending cells with an explanation rather
  than guessing. Every cell runs in a workspace module, and when a function is
  redefined Pluto rebuilds the module so there are no stale method tables.
  Package environment is part of the notebook file.
- **Strengths.** The "no hidden state" guarantee is complete enough that the
  Pluto team disabled the "run all" button: it is never needed. `@bind` ties
  HTML inputs to variables with the same mechanism cells use. The explanation
  of *why* a cell is disabled is good UX for learners.
- **Weaknesses.** Re-running whole subtrees can be slow (Julia compile latency
  makes it worse). Notebook-wide module reload on redefinition is heavy. Julia
  only.
- **Borrow.** Treat multiple-definition and cycles as *disabled-with-reason*,
  not as hard errors that hide the rest of the page. Make interactive inputs
  ordinary bound variables. **Avoid.** Whole-module reload as the fix for
  redefinition if the sandbox language allows something cheaper.
- Links: https://plutojl.org/,
  https://github.com/fonsp/Pluto.jl,
  https://github.com/JuliaPluto/ExpressionExplorer.jl

### Tangle and Explorable Explanations (Bret Victor)

- **Core model.** Tangle (2011) is a tiny JS library: variables, draggable
  numbers in the prose, and derived values that update as the reader drags.
  "Explorable Explanations" is the essay that frames the goal: text where the
  reader can poke the model, not just read about it.
- **State and dependencies.** One flat model object; every drag calls an
  `update()` that recomputes all outputs. No graph; small enough that
  recomputing everything is fine.
- **Strengths.** The *prose itself* is the control surface; there is no
  separate "code cell" the reader has to understand. Sets the bar for what
  "reactive doc" should feel like to a reader.
- **Weaknesses.** No code the reader can edit; no tracking of what the reader
  understood; recompute-everything does not scale past a few variables; the
  library is unmaintained.
- **Borrow.** In-prose controls, and the principle that the reader manipulates
  the model directly. **Avoid.** Flat recompute-all once the document has
  real code.
- Links: http://worrydream.com/Tangle/,
  http://worrydream.com/ExplorableExplanations/

### Idyll

- **Core model.** A Markdown-plus-components language for explorable articles,
  compiled to React. `[var]` declarations and `[derived]` values are page-level
  reactive state; components read and write them.
- **State and dependencies.** A single reactive store per article; derived
  variables are re-evaluated when their inputs change. Dependency tracking is
  by expression references, shallow (one level), with no code cells.
- **Strengths.** Authors write prose first and sprinkle in state; the compile
  step gives a static site. Good evidence (the Idyll papers) that authors want
  Markdown, not a notebook UI, for articles.
- **Weaknesses.** Project has been largely inactive since ~2021. Derived
  variables are expressions, not programs; no execution context the reader can
  extend. No learner model.
- **Borrow.** The authoring format: Markdown with a small set of reactive
  directives, compiled rather than interpreted. **Avoid.** Depending on the
  project itself.
- Links: https://idyll-lang.org/,
  https://github.com/idyll-lang/idyll,
  paper: https://idl.cs.washington.edu/papers/idyll/

## 2. Notebooks and kernels

### Jupyter kernel protocol

- **Core model.** A front end and a kernel talk over five ZeroMQ sockets
  (shell, iopub, stdin, control, heartbeat) with JSON messages. The key
  messages are `execute_request` → `execute_reply`, with `stream`,
  `display_data` and `execute_result` broadcast on iopub. The kernel holds one
  mutable namespace for the whole session.
- **State and dependencies.** None tracked. The kernel is a REPL with a
  `execution_count`; the notebook file records outputs, not the state that
  produced them. Dependencies between cells exist only in the author's head.
- **Strengths.** Language-agnostic: dozens of kernels implement the protocol.
  Well-specified and stable (v5.x since 2015). Rich display (MIME bundles).
  `complete_request`, `inspect_request`, `is_complete_request` give an editor
  what it needs. Easy to embed as a subprocess.
- **Weaknesses.** See "stale state" below. No sandboxing: the kernel is a
  process with the user's privileges. Messages are not tied to cells, so the
  front end must do its own bookkeeping.
- **Borrow.** The MIME-bundle output model and the message *shape* (request,
  reply, broadcast side-channel), which any kernel we build should speak so
  that existing tooling works. **Avoid.** A free-form shared namespace as the
  source of truth for a document.
- Links: https://jupyter-client.readthedocs.io/en/stable/messaging.html,
  https://github.com/jupyter/jupyter_client

### Stale state in classic Jupyter

- **The problem.** Cells can run in any order; deleting a cell does not delete
  the variables it defined; re-running cell 3 after editing cell 1 does not
  re-run cell 2. The notebook file then shows outputs no fresh run can produce.
- **Evidence.** Pimentel et al. (MSR 2019) ran ~860k GitHub notebooks: about
  24% executed without error, and only ~4% reproduced their stored results.
  Head et al. (CHI 2019) and Grus's "I Don't Like Notebooks" (JupyterCon 2018)
  describe the same failure from the user side.
- **Mitigations in the ecosystem.** `nbval`, `papermill`, "restart and run all"
  discipline, dependency-tracking extensions (`nbsafety`/`ipyflow`, which add
  Marimo-style liveness analysis to IPython), and Marimo/Pluto as whole-design
  answers.
- **For us.** A tutoring document *cannot* tolerate this: if the reader's
  mental model and the kernel's state diverge, every adaptive explanation is
  built on sand. Reactivity is not a nice-to-have.
- Links: https://doi.org/10.1109/MSR.2019.00077 (Pimentel et al.),
  https://doi.org/10.1145/3290605.3300500 (Head et al.),
  https://github.com/ipyflow/ipyflow

### Marimo's dataflow model and Pluto's reactivity, as kernels

- Both are **DAG, static-analysis, one-definition** designs (details above).
  The difference worth noting for a kernel: Marimo runs cells in the same
  interpreter and tracks *names*; Pluto rebuilds a module per change and
  tracks *symbols including methods*. Marimo is cheaper per change; Pluto is
  more thorough about invalidation.
- Both expose "stale" as a state: Marimo lazily, Pluto by disabling.
- Both are single-language. A documentation engine that wants more than one
  language needs the analysis per language, or a coarser dependency unit
  (declared inputs/outputs per snippet).

## 3. Intelligent tutoring systems and learner models

### Bayesian Knowledge Tracing (BKT)

- **Core model.** Corbett & Anderson (1995). Per skill, a two-state hidden
  Markov model: the learner either knows the skill or not. Four parameters:
  prior P(L0), learn rate P(T), guess P(G), slip P(S). After each observed
  attempt the posterior P(L) is updated; "mastered" is a threshold (0.95 is the
  classic choice).
- **State and dependencies.** One probability per (learner, skill). Skills are
  independent; the model knows nothing about prerequisites.
- **Strengths.** Four interpretable numbers; trivial to implement; updates are
  closed-form; usable from the first interaction with hand-set parameters;
  decades of use in Cognitive Tutors. Easy to explain to the reader ("we're
  about 80% sure you've got this").
- **Weaknesses.** Assumes no forgetting; parameters must be fit per skill (or
  guessed); identifiability problems (several parameter sets fit the same
  data); binary knows/doesn't-know; ignores item difficulty and
  prerequisites.
- **Borrow.** As the first learner model: it is the simplest thing that gives
  a calibrated mastery estimate. **Avoid.** Fitting parameters before there
  is data; start with sensible defaults.
- Links: https://doi.org/10.1007/BF01099821 (Corbett & Anderson),
  https://github.com/CAHLR/pyBKT

### Performance Factors Analysis (PFA)

- **Core model.** Pavlik, Cen & Koedinger (2009). Logistic regression: the
  logit of P(correct) = item/skill difficulty β + γ·(prior successes) +
  ρ·(prior failures), summed over the skills an item touches.
- **State and dependencies.** Per (learner, skill): two counters, successes and
  failures. Items may map to several skills (a Q-matrix), which BKT handles
  badly.
- **Strengths.** Handles multi-skill items naturally; counts are trivial to
  store; separate credit for success vs. failure matches how practice works;
  usually fits data at least as well as BKT.
- **Weaknesses.** Needs fitted β/γ/ρ to mean anything; no explicit "mastered"
  state, only a predicted P(correct); no forgetting either.
- **Borrow.** Counting successes and failures per concept from day one, so
  PFA can be fit later without changing the data model. **Avoid.** Starting
  with PFA: its outputs are not interpretable without fitted weights.
- Link: https://pact.cs.cmu.edu/koedinger/pubs/PavlikCenKoedinger2009.pdf

### Elo-style mastery

- **Core model.** Pelánek (2016) and the Elo-based systems in his group: each
  learner and each item has a rating; P(correct) = σ(θ_learner − d_item);
  after each answer both ratings move by K·(outcome − expected), with K
  decaying as the number of attempts grows ("uncertainty" variant).
- **State and dependencies.** One number per learner per skill, one per item.
  Multivariate Elo extensions share a learner's rating across related skills.
- **Strengths.** Online, needs no fitting run, self-calibrates item difficulty
  from use, handles cold-start items and learners symmetrically. Cheap enough
  to run on every keystroke.
- **Weaknesses.** Ratings are relative, not "mastery" in an absolute sense;
  early estimates are noisy; it needs *many* learners to calibrate items
  (useless for a single-reader document).
- **Borrow.** The K-decay-with-uncertainty idea, if and when there are many
  readers. **Avoid.** As the first model: our early documents will have few
  readers and must still work.
- Link: https://www.fi.muni.cz/~xpelanek/publications/elo-kt.pdf

### Knowledge-component graphs (prerequisite graphs)

- **Core model.** A knowledge component (KC) is the smallest skill the system
  tracks (KLI framework, Koedinger, Corbett & Perfetti 2012). KCs are nodes;
  prerequisite edges say "B assumes A". Items and explanations are tagged with
  the KCs they exercise (Q-matrix).
- **State and dependencies.** The graph is authored (or mined from data); the
  learner's per-KC estimates (from BKT/PFA/Elo) sit on the nodes. Propagation
  rules decide, e.g., that failing B lowers belief in A, or that mastering B
  implies A.
- **Strengths.** The graph is what makes *adaptation* possible: which
  explanation to show, which prerequisite to back up to, what to skip. It is
  also exactly the structure the reactive document already has if code
  snippets declare what they introduce and use.
- **Weaknesses.** Authoring the graph is the expensive part; wrong edges give
  confidently wrong adaptations; granularity is a judgement call.
- **Borrow.** One graph for both purposes: a snippet's code dependencies and
  its concept dependencies are two edge types on the same node set.
- Link: https://doi.org/10.1111/j.1551-6709.2012.01245.x (KLI)

### ALEKS and Knowledge Space Theory (KST)

- **Core model.** Doignon & Falmagne (1985→). A domain is a set of problems; a
  *knowledge state* is the subset a learner can solve; the *knowledge space*
  is the family of feasible states, closed under union, generated by
  prerequisite relations. ALEKS finds a learner's state by adaptive
  questioning and teaches from the *outer fringe*: problems the learner is
  ready for now.
- **State and dependencies.** The learner is a point in a lattice of states,
  not a vector of independent probabilities. Prerequisites are built in.
- **Strengths.** The "ready to learn" (outer fringe) concept is the best
  available answer to "what should the document show next". Assessment is
  short because each answer rules out many states.
- **Weaknesses.** Knowledge spaces are combinatorially large and were built by
  expert elicitation plus millions of learner records; ALEKS is proprietary.
  Binary can/can't per problem; no partial knowledge.
- **Borrow.** The outer-fringe rule as the *selection policy* on top of the KC
  graph: show the next thing whose prerequisites are all above the mastery
  threshold. **Avoid.** Building a full knowledge space; the KC graph with a
  threshold approximates it well enough for a document.
- Links: https://www.aleks.com/about_aleks/knowledge_space_theory,
  https://doi.org/10.1016/S0020-7373(85)80031-6 (Doignon & Falmagne 1985)

## Recommendations

### Reactivity model: a DAG whose topological order equals page order

1. **Use a DAG, not linear re-execution.** Every system that solved stale
   state (Marimo, Pluto, Observable, ipyflow) did it with a dependency graph
   from static analysis. Linear re-run-from-the-top is simpler but makes the
   reader wait for the whole document on each change, and it still cannot
   *tell* the reader what became stale.
   **When linear is the right call:** a short document (a handful of cheap
   snippets, well under a second to re-run end to end), a snippet whose
   effects static analysis cannot see (file writes, network, global mutation,
   `exec`), or the recovery path after a kernel restart. In those cases re-run
   top to bottom; it is the fallback the DAG degrades to, not a second model.
2. **Add one constraint the notebooks do not have: evaluation order must be
   consistent with document order.** A snippet may depend only on snippets
   above it. This is checked at authoring time, not inferred. It keeps the
   mental model "read top to bottom" true, keeps Observable's unordered
   surprise out, and makes the graph a sub-order of a list, which is cheap.
3. **One definition per name** (Marimo/Pluto rule). When a tutorial genuinely
   needs "now redefine `f`", the author declares a new *scope* (a section
   boundary that shadows), which the engine treats as a new node.
4. **Lazy by default with visible staleness.** Reader edits a snippet →
   dependents are marked stale, not run. Running happens on demand or when a
   stale node scrolls into view. This matches Marimo's lazy mode and keeps the
   kernel cheap.
5. **Reactive state is three kinds of node on one graph:** code snippets
   (depend on names), prose fragments (depend on names *and* learner-model
   values), and inputs (Tangle/`@bind`-style, produce names). Prose that
   says "since you already know X, …" is just a node that depends on
   `mastery(X)`.

### Learner model to start with: BKT per knowledge component, on an authored KC graph

1. **Store events, not estimates.** Every observable (ran snippet, passed check,
   failed check, asked for a hint, expanded an explanation) is appended as
   `(reader, kc, outcome, time)`. BKT, PFA and Elo can all be computed from
   this log; switching models later costs nothing in data.
2. **Start with BKT with default parameters** (e.g. P(L0)=0.3, P(T)=0.2,
   P(G)=0.2, P(S)=0.1, mastery at 0.95). It is interpretable, needs no
   fitting, and gives a number the prose can condition on from the first
   reader. Expose it honestly in the UI.
3. **Propagate along prerequisite edges** with two simple rules: mastering a
   KC raises its prerequisites to at least mastered; failing a KC whose
   prerequisites are unmastered attributes the failure to the weakest
   prerequisite first.
4. **Select what to show by the outer-fringe rule** (KST): a section is
   "ready" when all its prerequisite KCs are above threshold; otherwise the
   document expands the prerequisite explanation inline.
5. **Revisit when there are >~200 readers:** fit PFA from the log, or switch
   to Elo-with-uncertainty for item difficulty. Not before.

### Kernel and sandbox: one process per reader, Jupyter-shaped messages, snippets with declared interface

1. **Speak the Jupyter message shape** (execute request/reply, MIME-bundle
   outputs, stream side-channel) even if the transport is WebSocket or an
   in-process call. It costs little and lets existing kernels be dropped in
   for languages we do not want to analyse ourselves.
2. **Dependency analysis by declaration first, static analysis second.** A
   snippet declares `provides:` and `uses:` names in its fence metadata; the
   engine checks the declaration against the code where it has an analyser
   (Python via `ast`, JavaScript via a parser) and trusts it where it does
   not. This is how one engine stays multi-language without one AST walker
   per language on day one.
3. **Persistent context per reader, rebuilt from the DAG.** The kernel holds
   one namespace per (reader, document). "Restart" is never a user action: on
   reconnect the engine replays the topological order up to the reader's
   position. Because order is page order, this is deterministic.
4. **Sandbox is a process boundary, not a language feature.** Run each
   reader's kernel in a short-lived container or jail (gVisor, Firecracker,
   or at minimum a seccomp-limited subprocess with no network and a CPU/memory
   quota), one per session, destroyed on idle. Do not try to sandbox inside
   Python or JS; the ecosystem record of in-language sandboxes is poor.
5. **Snapshot cheaply if replay gets slow.** Only if replay-from-top exceeds a
   few seconds for real documents, add per-node pickled snapshots of the
   namespace (Pluto/Marimo do without; a tutorial-sized document should too).

### What this rules out

- Classic Jupyter semantics (shared mutable namespace, run-any-order).
- Unordered cells (Observable) for a document.
- Elo or PFA as the first learner model (both need many learners or a fit).
- A full knowledge space (ALEKS): the KC graph plus a threshold is enough.
