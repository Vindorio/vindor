# Review queue: what goes to Jev

The review queue (`/stats/review`, `vindor_core/stats/catalog.gleam`) gives every open item one
of four outcomes: in the app, handled by a rule, left out, or yours. This file records which
items a model is asked about, what it is asked, and how its answers are shown. The full sorting
of all 30 items, with costs and the owner's decisions, is in the owner's private research notes;
the rules the code follows are restated here and in `docs/prd/stats.md`.

## Hard rules

These hold for every question in this file.

- **Two places only.** Questions go to TypeSafe's hosted Jev, with the key in `.env`
  (`TYPESAFE_API_KEY`) and `VINDOR_JEV_ENDPOINT` left unset, or to a model on this computer,
  when `VINDOR_JEV_ENDPOINT` names `localhost`, `127.0.0.1`, `::1` or a `*.localhost` host.
  Any other endpoint is refused before anything is sent (`suggest.target`, `suggest.local`).
  The old name `VGJ_JEV_ENDPOINT` is still read through `config.get`; the same rule applies.
  The TypeSafe key is never sent to a local model.
- **Tests run with the keys unset.** `TYPESAFE_API_KEY` and `VINDOR_JEV_ENDPOINT` are unset in
  every test, so no test calls Jev. Tests pass a stub `ask` function instead.
- **A billed run needs the owner's yes**, the first time for each kind of question.
  The dry run (`make stats-timing`) asks nothing and prints the count and the cost.
- **A model's answer is never a computed number.** It appears only as a suggestion beside a
  person's answer, or as a labelled Model reading (section "Display rules" below).
- **Jev is asked only what code cannot settle**: a narrow judgement about text we already
  hold. Arithmetic, exact matches, dates and counting stay in code.
- **Not ours to decide.** The SAM.gov key, sending contact details to EDGAR, and pulling the
  award archive are the owner's decisions. Nothing in this file depends on them or changes them.

## Early/late work: Jev question

Review item `method-front-loading` (problem `unbalanced-bidding`) asks whether a low bid puts
more of its price on early work than the engineer's estimate does. The bid tabs say how much
each item costs but not when its work is done. That one missing piece, when in the job an
item's work happens, is a judgement about the item's description, and it is the only part of
this item that goes to Jev. Everything else is computed.

State on main at the time of writing (2026-12-25): the call path (`vindor/stats/timing.gleam`),
the hand check (`vindor/stats/timing_check.gleam`), the tables (`item_timing`,
`item_timing_check` in `stats.db`) and the reading on `/stats/unbalanced-bidding`
(`screens.timing_readings`) exist. The billed run has not been made: `item_timing` is empty.
The last subsection lists what this spec adds to the code.

### 1. Selection: which items are asked

**Rule-decided rows are never asked.** The queue settled these item rows by rule (outcome
`Handled` in `ledger.gleam`), and the selection excludes them:

| Review id | Rule | How the selection excludes it |
|---|---|---|
| `txdot-items-duplicate` | Rows sharing (ccsj, let_date, rank, seq) are one row | Dropped at ingest (`items.digest`); never in `txdot_item` |
| `txdot-items-time` | Rows priced per day price time, not work | `l.unit != '$/D'` |
| `txdot-items-unpriced` | Rows with no quantity or no price (mostly alternates not taken) | `i.quantity > 0 and i.price > 0` |

Bid-level findings (`txdot-item-sum`, `txdot-rank-order`, `txdot-joint-bids`) do not change
an item's description, so they do not change which items are asked. The low bid is found by
stated total, not by rank, so `txdot-rank-order` cannot pick the wrong low bid.
`txdot-items-no-estimate` rows are asked: they still carry bid dollars.

**What is left to judgement, and so eligible.** One question per distinct
(`txdot_line.description`, `txdot_line.unit`) pair. The answer applies to every row with that
pair, in every letting. The exact filter (`timing.priced`):

```sql
select l.description, l.unit, sum(i.quantity * i.price) as dollars
from txdot_item i
join txdot_line l using (ccsj, let_date, seq)
where l.unit != '$/D' and i.quantity > 0 and i.price > 0
group by l.description, l.unit
order by dollars desc, l.description, l.unit
```

**How many.** The fewest pairs, largest first, whose dollars reach `VINDOR_TIMING_SHARE`
(default 0.9) of all the dollars this filter sums (`timing.covering`). The long tail of tiny
items is not asked; the reading prints the share of dollars its labels cover.

**Already answered.** A pair whose exact request is in Jev's answer cache in `vindor.db`
(`jev.answered_before`) is not billed again. The dry run counts these separately.

**No rule decides an item's timing.** `MOBILIZATION` / `LS` is found by a rule for the
mobilization figure, but that rule says which item it is, not when its work happens, so it is
asked like any other item. It is also a free check: a model that does not call it early is
visibly wrong.

### 2. The question, verbatim

The question is asked as a pick-one (`jev.Choice`). These strings are printed beside every
Model reading exactly as sent; change them only together with the page and a new hand check.

Question (`timing.instructions`):

> This is one pay item from a Texas Department of Transportation highway construction bid,
> with its unit of payment. When in the job is this item's work mostly done?

Options (`timing.options()`), in this order:

| Id | Description sent |
|---|---|
| `early` | At the start of the job, before most other work. Examples: mobilization; clearing and grubbing. |
| `late` | At the end of the job, after most other work. Examples: pavement markings (striping); seeding and final signs. |
| `throughout` | During the main body of the job, or spread across it. Examples: concrete paving; barricades and traffic handling paid by the month. |
| `unclear` | The description does not say enough to tell. Examples: a lump-sum item named only by a code; MISC WORK. |

**State sent** (`timing.state`), and nothing else:

```json
{ "item": "<txdot_line.description>", "unit": "<txdot_line.unit>" }
```

Both are public text from TxDOT's bid tabs. No dollar figure, letting, bidder or date is sent.

**Asked twice in one request** (`timing.questions`): `when` with the options in the order
above, and `when_reversed` with the same options in reverse order. TypeSafe warns that the
first option is favoured; an answer that changes with the order is not used.

**Why four options, not three.** The card asked for early | late | unclear. Much of a
highway job's money (paving, structures, traffic handling by the month) is neither early nor
late. Without `throughout` those items would be forced into early or late, or into
`unclear`, which would make the early-work share mean something else. So the model picks from
four, and the reading's denominator is early + late + throughout.

### 3. The answer schema

**What Jev returns** per question (`jev.ChoiceAnswer`): `choice` (one option id),
`confidence` (0 to 1), `probabilities` (per option). Jev gives no text. A reply whose choice
is not an option, or whose confidence is outside 0 to 1, is not an answer: the run stops and
stores nothing for that item (`timing.run`).

**What is stored** (`item_timing`, one row per pair):

| Column | Type | Meaning |
|---|---|---|
| `description`, `unit` | text, key | The pair asked about |
| `label`, `confidence` | text, real | Answer to `when` |
| `reversed_label`, `reversed_confidence` | text, real | Answer to `when_reversed` |
| `model` | text | Jev's versioned model id from the reply (not `jev-latest`) |
| `at` | text | When it was asked |

**The reading for one item** (computed from the row, never stored), the schema the page and
any item table use. Add as `timing.reading(t: ItemTiming) -> ItemReading`:

| Field | Values | Rule |
|---|---|---|
| `label` | `early` \| `late` \| `throughout` \| `unclear` | The model's label when `timing.label(t)` is `Ok`; otherwise `unclear` |
| `confidence` | 0..1 | `min(confidence, reversed_confidence)` |
| `used` | bool | `timing.label(t)` is `Ok` and the label is not `unclear`; only these enter a share |
| `reason` | short text | Built by code from the row, below |

`reason`, in this order of rules (percentages rounded with `timing.percent`):

| Case | Reason text |
|---|---|
| Labels differ | `Changed when the options were reversed: {label} {c1}, then {reversed_label} {c2}.` |
| Either confidence under 0.7 | `Under the 0.7 cutoff: {label} {c1}, reversed {c2}.` |
| Both `unclear`, both 0.7 or more | `The model read the description as too thin to tell ({c1}, {c2}).` |
| Otherwise | `{Label} both ways ({c1}, {c2}).` |

Example: `Early both ways (93%, 88%).`

### 4. Display rules (settled)

- **Two forms only.** A model answer appears as a **suggestion** beside a person's answer,
  or as a **Model reading**: its own section with the "Model reading" badge, the model id, the
  question and its four options printed verbatim (section 2), and the checks below.
- **The hand check never shows a suggestion.** `make stats-timing-check` shows the person the
  item and the question, never the model's answer, so the agreement rate is not anchored.
  Early/late therefore appears only as a Model reading.
- **Under 0.7 is "unclear / needs a person".** Wherever one item's reading is shown, an item
  whose `used` is false is shown as `unclear / needs a person` with its `reason`, never as
  early, late or throughout. That covers under the cutoff, flipped, and the model's own
  `unclear`. Use one function for this text (`timing.shown`), so no view writes its own.
- **Every reading carries an agreement rate** from the hand-checked sample (section 6):
  "A person checked N items by hand: A agree (P%)", and one line per label
  ("early: a of n"). Below 30 checked items the reading shows its question and checks, and
  in place of the figures: "Waiting for the hand check: N of 30 checked (make
  stats-timing-check)."
- **Never a computed number, never in a computed total.** A model label is never added
  into a figure, table, total or count outside the Model reading section; see section 5.

### 5. How the front-loading figure keeps the two apart

Two kinds of value appear on `/stats/unbalanced-bidding`:

- **Computed**: from the bid tabs and code alone. Mobilization share of the low bid and of
  the estimate (`items.mobilization`), the unbalance index, the price ratios.
- **Reading values**: anything that depends on a model label. The early-work share of the low
  bid, of the other bids and of the estimate; the low bid's share over the estimate's; the
  share of dollars the labels cover.

Rules for the page:

1. Reading values live only in `doc.Page.readings` (`doc.Reading.figures` and `.checks`).
   No other field of `doc.Page`, no letting table, no review count and no API field outside
   `readings` holds one. Test: build `screens.unbalanced(conn)` with `item_timing` empty and
   again with the timing fixture loaded; everything except `readings` must be equal.
2. The computed mobilization figure stays in the page's own sections, with no badge. The
   reading is a separate panel after them, titled
   "When the work is done: early-work share (model reading)".
3. Inside the panel, in this order: the badge and the sentence "These figures use labels
   {model} gave each item. Every dollar figure is computed from the bid tabs; the model only
   sorted the items."; "The question, as asked" with the options; "How far to trust it"
   (cutoff and how many fell short, how many flipped, share of dollars covered, agreement
   rate); then the figures.
4. The figures (built today in `screens.timing_readings`):
   - Ranges, "Early work as a share of the labelled dollars": bands for the engineer's
     estimate, the low bid and the other bids. Share = dollars on `early` items ÷ dollars on
     `early` + `late` + `throughout` items, per letting, `used` labels only. The estimate
     prices the low bid's quantities at `txdot_line.est_price`.
   - Columns, "The low bid's early-work share against the estimate's": lettings counted in
     bins under 0.5, 0.5–0.8, 0.8–1.25, 1.25–2, 2 and over.
   Code computes every share from bid dollars. The model only sorts items into the four
   options; it never sees a dollar figure.
5. Every note under a reading figure says it rests on a model's labels ("It is a reading,
   not proof").
6. No combined score. The mobilization ratio and the early-work ratio are never averaged,
   ranked together or folded into one front-loading number.

### 6. The hand-checked sample

- **Size: 50 items** (`timing_check.size`), within the 30–60 aim. The reading shows figures
  once at least 30 are checked (section 4).
- **Drawn from** the items with a `used` label (early, late or throughout, both orders
  agreeing, both 0.7 or more): the agreement rate is about the labels the figures use.
- **Stratified by label, with a fixed seed.** Seed: the string `T335-timing-1`, printed by
  `make stats-timing-check` and stored as a constant. Order key for an item:
  SHA-256 of `"{seed}|{description}|{unit}"`, hex, ascending. Draw:
  1. For each label in `early`, `late`, `throughout`: take the first `min(10, n)` items of
     that label in key order.
  2. Fill up to 50 with the remaining used items in key order.
  The draw is made over all used items, then items already answered are skipped, so the
  sample does not change as a person works through it, or between runs. A new draw needs a
  new seed (`T335-timing-2`), and the page says which seed its rate came from.
- **The sheet** is `make stats-timing-check` (terminal, nothing sent anywhere). It prints the
  question and the four options once, then for each item: `{description}   (paid by {unit})`
  and asks `e / l / t / u, s skips, q stops`. The answer goes to `item_timing_check`
  (`description`, `unit`, `answer`, `at`). Only a person writes that table.
- **Agreement** (`timing.agreement`): over checked items that have a used label, the person's
  answer equals the label. Printed as count and percent, overall and per label.
- **Time**: about 5 minutes for 50 items.

### 7. What this spec adds to the code on main

The call path, tables, cutoff, reversed order, covering share, cost limit and the reading
panel already match this spec. To build:

1. `timing.reading` and `timing.shown`: the per-item schema and the "unclear / needs a person"
   text (section 3, 4). Unit tests for each reason row.
2. Seeded, stratified sample in `timing_check.sample` (section 6). Test: the same 50 with
   and without some already answered; at least `min(10, n)` per label. Today the sample and
   `timing.agreement` take every item where `timing.label` is `Ok`, which includes a confident
   `unclear`; both should take `used` items only, the same set the shares use.
3. The 30-item floor before the reading's figures show, and agreement per label (section 4).
4. The separation test in section 5, rule 1.
5. Optional: an item table in the reading panel, "Items the model could not place": the 20
   largest by dollars with `used` false, each shown with `timing.shown` and its reason.

None of these calls Jev. The billed run (`make stats-timing-go`, refused above
`VINDOR_TIMING_MAX_USD`, default $0.25) waits for the owner's yes.
