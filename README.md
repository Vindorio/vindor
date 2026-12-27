# Vindor

Vindor helps a small business find the government contracts it can win and the partners to win
them with. It is written in Gleam and is open source under the Apache-2.0 licence. Where it is
going is in [docs/roadmap.md](docs/roadmap.md).

New here to help? Start with [CONTRIBUTING.md](CONTRIBUTING.md).

It does six things, and has a Monitor screen to watch the first three:

1. **Matches.** You describe a business. [Jev](https://docs.typesafe.ai) decides which open
   federal contracts it should go after, and for each one whether to bid as prime, team up or
   pass, and which partner to bring.
2. **Search.** A plain box over a vector search that runs on this computer.
3. **The daily alert.** An email of the new SAM.gov notices worth a look, and a reminder
   before each notice you track closes. See [The daily alert](#the-daily-alert).
4. **Pursuits.** Track a notice and follow it to its award result: a stage, your part in
   it, the reading saved when you started, and a history. See [Pursuits](#pursuits) and
   `docs/prd/pursuit.md`.
5. **Stats.** Six questions about government contracting, answered from open public data,
   with every source checked. See [Stats](#stats) and `docs/prd/stats.md`.
6. **Your own account.** Create a Vindor account (an AT Protocol account on Vindor's own
   account server, rookery) and publish your business profile as a record in your own
   repository. See
   [The AT Protocol](#the-at-protocol) and `docs/prd/atproto.md`.

The server is Gleam on Erlang (wisp, mist, SQLite). The page is a
[Lustre](https://hexdocs.pm/lustre/) app compiled to JavaScript, built from ui_system, a
Gleam + Lustre component library by the same author, copied into `vindor-web/vendor/ui_system` (a
path dependency in `vindor-web/gleam.toml`, so the repo builds on its own): square corners, light
or dark following the system.

## Run it

```sh
make key    # optional: save the Jev key that's on your clipboard (see below)
make        # http://127.0.0.1:3000
```

`make` fetches the embedding model (30 MB) and builds the page the first time. It needs
[mise](https://mise.jdx.dev) for the pinned Gleam and Erlang.

### With accounts: rookery

Members' accounts live on rookery, Vindor's own account server, a Gleam project of its own.
With a checkout of it in `~/github/_gleam/rookery` (or `ROOKERY_DIR`):

```sh
make dev    # rookery on http://localhost:2583, Vindor on http://127.0.0.1:3000
```

`make dev` starts both, with Vindor reading rookery's stream, and Ctrl-C stops both. Rookery
keeps its accounts in `vindor-server/build/rookery` (`ROOKERY_DATA`). Open Vindor at `127.0.0.1`, not
`localhost`: a sign-in comes back to that address. "Create account" in the top bar opens
rookery's page, where you make an account with an email and a password; rookery writes its
email to files in its data folder and sends nothing. Vindor's settings default to this rookery
(see [The AT Protocol](#the-at-protocol)), so `make run` on its own expects one there too.

| Command | What it does |
|---|---|
| `make` or `make run` | Build what's missing, then serve on port 3000 |
| `make dev` | Rookery and Vindor together, with Vindor reading rookery's stream; Ctrl-C stops both |
| `make test` | Server tests and client tests |
| `make client` | Rebuild the page into `vindor-server/priv/static` |
| `make ui-css` | Copy ui_system's stylesheet to `vindor-server/priv/assets/ui_system.css` (committed); run it after updating ui_system |
| `make vendor-ui` | Copy ui_system's source to `vindor-web/vendor/ui_system` (committed); run it after updating ui_system |
| `make key` | Save the Jev key on the clipboard to `.env`, after checking it works |
| `make eval` | Score the rules, and Jev, against the golden set |
| `make eval-cases` | Update the test cases shown at `/docs/tests` from the last eval |
| `make data` | Rebuild the contract list from SAM.gov's public file, then reset |
| `make reset` | Delete the database: profile, vectors, Jev's cached answers and the event log |
| `make pull` | Download today's SAM.gov file (about 240 MB) and list every open notice |
| `make ingest` | Load that list: new, changed and closed notices |
| `make alert` | Email the new notices worth a look (a dry run without a Resend key) |
| `make daily` | `pull`, `ingest`, `alert`: what a daily timer runs. The server can also run the alert itself, in its own daily refresh, with `VINDOR_DAILY_ALERT=1` (never on a read-only copy) |
| `make leads` | The lead board as a dry run: what asking Jev would cost. Sends nothing |
| `make leads-go` | Ask Jev and print the board: about 780 requests, about $0.05 |
| `make stats-data` | Fetch the open data behind the Stats pages into `vindor-server/stats.db` |
| `make replay` | Rebuild the atproto records and the teaming board from the event log |
| `make backfill` | Ask rookery what members' records are now, and log what is new, changed or gone. Public data; nobody signs in |
| `make import-log FILE=…` | Append a file of older Jetstream events to the event log |
| `make stats-suggest` | Ask Jev whether each matching name is distinctive: 9 questions, about $0.0001. One reason behind each card's suggestion |

### The Jev key

1. Sign in at <https://console.typesafe.ai/keys> and create a key.
2. Copy it.
3. Run `make key`. It reads the clipboard, asks typesafe.ai whether the key works, and
   writes `.env` (ignored by git, readable only by you). The key is never printed.

`make run` and `make eval` read `.env`. An exported `TYPESAFE_API_KEY` works too, and so does
a hand-written `.env` that spells the name in lower case.

Settings: `VINDOR_PORT` (3000), `VINDOR_DB` (`vindor.db` in `vindor-server/`). For hosting, see
[The public site](#the-public-site). `VINDOR_JEV_ENDPOINT` sends Jev's
questions to another server that speaks the same API, such as a local
[uzu](https://github.com/trymirai/uzu) model; its answers are cached apart from Jev's.

## How a match is decided

1. **Vector search narrows the field.** Your profile is embedded and compared with every
   contract. The closest 12 go on (a matching NAICS code gets a small boost).
2. **Vector search picks partners.** For each of those contracts, the 4 partners closest to
   the notice are candidates.
3. **Jev answers five questions** about your profile, the notice and those partners, in one
   request per contract (`vindor-server/src/vindor/matching/matcher.gleam`):

   | Question | Type | Answer |
   |---|---|---|
   | `fit` | score, 4 levels | How well the work matches what you do |
   | `eligible` | noul | Probability you may bid as prime under the set-aside |
   | `capacity` | score, 3 levels | Whether you could deliver it alone |
   | `route` | choice | `prime`, `team` or `pass` |
   | `partner` | choice | Which candidate partner fills the gap, or `none` |

4. **Code ranks.** `rank = 0.5 × fit + 0.3 × eligible + 0.2 × capacity`, and a `pass` is
   multiplied by 0.4. The weights are in `matcher.rank`; change them there.

Jev returns numbers, not prose. So a card shows the rubric level Jev thinks most likely ("The
business does most of the work in the notice…"), not a written reason.

### The numbers on a card

Every card Jev decided shows everything Jev returned ("Hide the numbers" turns it off):

- **Each question as a row of bars**, one per possible answer, with the probability Jev gave
  it: prime / team / pass, each fit level, yes / no for the set-aside, each capacity level,
  and each of the four candidate partners plus "no partner needed".
- **Jev's confidence** for the question, as Jev reports it.
- **Close call**, when the two most likely answers are within 20 points of each other.
- **The average level** of a score. Jev's score is the probability-weighted average of the
  levels; the level marked "most likely" is the one with the highest probability. They can
  differ: half "level 1" and a third "level 3" averages to about 2.
- **The rank, worked out**: weight × value = points for the three parts, the sum, and the
  × 0.4 when the route is pass.
- **What vector search found**: the similarity, the NAICS boost, and where the contract came
  among the 103 before Jev read it.
- **What it cost**: the model version and the input tokens read for that card.

Every answer is cached in SQLite by the SHA-256 of the request, so the same profile and notice
are only paid for once. A run of 12 contracts is about 15,000 input tokens.

### The yardstick

- **On the page:** every card Jev decided also says what the rules would have done ("the
  rules agree" or "the rules would say pass"), and the line above the cards counts the
  agreements.
- **`make eval`:** `vindor-server/priv/eval/golden.jsonl` has 14 profile × contract pairs with the
  route a person would pick and why. The eval prints each pair, how many routes the rules and
  Jev get right, and whether the ranking puts prime above team above pass for each business.
  The rules get 11 of 14 routes and 6 of 8 rank pairs. Change the weights in `matcher.rank`
  and run it again to see whether the order improves.
- **The labels are drafts.** Claude wrote them from the notice text, and also wrote the
  rules, so the two lean the same way. Correct the file where you disagree; it is one JSON
  object per line.

### Without a key

With no `TYPESAFE_API_KEY`, the same five answers come from simple rules (NAICS overlap, a
set-aside table, "first federal contract"). Those cards say **Rules, not Jev**, and the header
shows "Jev off: rules". The same happens for a single card if a call to Jev fails.

## Vector search

- **Model:** [Model2Vec](https://github.com/MinishLab/model2vec) `blink-8M`, cut to 256
  dimensions. It is a tokenizer and one table of vectors, so embedding is a lookup and an
  average, done in Gleam (`wordpiece.gleam`, `model2vec.gleam`, first written for the earlier vindor-atproto repo).
- **Storage:** the `vectors` table in the same SQLite file, one little-endian f32 blob per row,
  tagged with the recipe `blink-8M/256/1`.
- **Search:** a cosine scan over every row, done on the stored blobs in Erlang
  (`vindor_embed_ffi.erl`). About 100 ms for 6,500 notices. Past tens of thousands it needs an
  index.

`GET /api/search?q=…&kind=contract|partner` returns the 20 nearest.

## Monitor

The third screen. It asks the server for news every 2 seconds while it is open.

- **Health.** Five checks run every 5 seconds: the database (write a row, read it back), the
  embedding model (embed a sentence, count the dimensions), the vector table (every contract
  and partner has a vector), Jev (judged by its last call, so checking costs no tokens) and
  the **fake feature**. Each row shows the last 40 results as bars: short is OK, medium is
  slow (over 300 ms), tall is failing.
- **The fake feature** is a pretend dependency, there so you can see what a health check does
  when something goes wrong. The buttons on its row make it `healthy`, `slow`, `flaky` or
  `failing`; the headline, the bars and the feed follow within 5 seconds.
- **Jev.** Calls split into live, cached and failed; the cache hit rate; input tokens paid
  for and their cost at $0.042 per million; the median and 95th-percentile time of live
  calls; one column per live call; and the last match run (how many prime, team and pass,
  and how often Jev and the rules chose the same route).
- **Vector database.** Vectors by kind, the recipe, the file size, search count and times,
  and problems: rows with no vector, vectors that are all zeros, vectors on an old recipe.
- **Live feed.** Every Jev call, search, match run, embedding run, server start and change
  of health, newest first.
- **Buttons.** Ping Jev (one real, uncached question, about 280 tokens), Run matches, Run a
  sample search, Clear Jev cache (so the next run makes live calls again).

Everything shown comes from the `events` and `health` tables in the same SQLite file; they
keep the newest 5,000 events and 2,000 check results.

| Endpoint | What it does |
|---|---|
| `GET /health` | Runs every check now. 200, or 503 when one is failing |
| `GET /api/monitor?after=N` | The numbers above, and events newer than id `N` |
| `POST /api/jev/ping` | One uncached question to Jev |
| `POST /api/jev/cache/clear` | Forget Jev's cached answers |
| `POST /api/fake/<mode>` | Set the fake feature: `healthy`, `slow`, `flaky`, `failing` |

## The daily alert

`make daily` does three things, and each can be run alone:

1. **`make pull`** downloads SAM.gov's public Contract Opportunities file (no key) and writes
   every open notice to `data/notices.jsonl`: 6,498 on 2026-12-04. A download under 50 MB is
   thrown away and yesterday's list kept. It also writes the file's award notices to
   `data/awards.jsonl`: who won, when, and under which award number, without the amount
   (12,261 in the same file).
2. **`make ingest`** brings the database in line with that list. A notice not seen before gets
   a `first_seen` time. One whose text changed is embedded again. One past its deadline, or
   gone from the list, is closed. If more than a fifth go missing at once, none are closed:
   that is a bad download, not a busy day. The first ingest took 51 seconds, a repeat half a
   second. It also records the finder's facts about each notice (posted date, city, wording)
   and adds the award notices it has not seen; those are kept after SAM.gov stops listing
   them.
3. **`make alert`** takes the open notices first seen since the last alert and never emailed,
   keeps the 40 closest to your profile by vector search, and has Jev judge those with the
   same five questions as the Matches tab. It emails the ones that are not a pass and rank
   0.45 or higher, the best 10. Nothing to say means no email.

A notice is recorded as sent only after Resend accepts the email, so nothing is emailed twice
and a failed send is tried again on the next run. The three numbers (40, 0.45, 10) are rows in
the `settings` table: `alert_pool`, `alert_min_rank`, `alert_max_items`.

**Reminders.** Each match card and search result has a Track button. A tracked notice whose
bid has not gone in (Tracking, Pursuing or Bid ready) is listed in the email when it is 7
days away or less, and again at 2 days, once each.

**Mail.** Put these in `.env` by hand (either case works):

| Variable | What it is |
|---|---|
| `RESEND_API_KEY` | A [Resend](https://resend.com) key. Without it the alert is a dry run |
| `VINDOR_ALERT_TO` | Who gets the alert. Without it the alert is a dry run |
| `RESEND_FROM` | The sender. Default `Vindor <onboarding@resend.dev>`, Resend's test sender, which only delivers to the address the Resend account was opened with |
| `VINDOR_PUBLIC_URL` | Where the app lives, for the link in the email. Default `http://127.0.0.1:3000` |

A dry run sends nothing and records nothing as sent: it writes the email to
`data/last-alert.html` and `data/last-alert.txt`.

**See it.** `/alert/preview` shows the email that would go out now, and sends nothing. The
Monitor tab has a Daily alert panel (what is waiting, how mail is set up, the last five runs,
a button to run it now) and two more health checks: `notices` and `alert` fail when the last
run went wrong or was more than 26 hours ago, and are off until each has run once.

| Endpoint | What it does |
|---|---|
| `GET /alert/preview` | The email as it would go out now. Sends nothing |
| `POST /api/alert/send` | Run the alert now |

Running it daily on a server for other people, and sign-up, are not built yet.

## The lead board

`make leads` answers a different question from Matches: of the open notices, which could a small
firm reach, and who should it contact about each one. It is a command, not a page yet.

1. Vector search shortlists the 400 notices closest to your profile (`VINDOR_LEADS_POOL`).
2. Jev answers the five match questions for each, and seven more about the notice alone: how much
   labour the work needs, and whether it is software work, asks for past performance, needs a
   clearance, is tied to a site, invites a capability statement, or is going to one named firm.
   The business is not in that second request, so its answers are cached once for every profile.
3. Code does the rest (`vindor-server/src/vindor/matching/leads.gleam`):
   - **Reach** adds the answers up with weights written there. A notice going to one named firm
     is multiplied by 0.4.
   - **Score** is half the match rank and half the reach.
   - **Stage** is read from the notice type, and decides who to contact: the contracting officer
     for a sources sought or presolicitation notice, likely bidders for an open solicitation you
     would not bid alone, the named firm for a sole-source notice.

`make leads` prints what a run would send and cost and sends nothing. It checks its own estimate
against what Jev billed for requests already in the cache. `make leads-go` asks, prints the best
20 (`VINDOR_LEADS_TOP`) and writes every lead to `data/leads.jsonl`. A run estimated above
`VINDOR_LEADS_MAX_USD` (0.25) is refused.

**A board for another firm.** `VINDOR_LEADS_PROFILE=path/to/profile.json make leads` uses that
profile in place of the saved one; `vindor-server/priv/profile.example.json` shows the shape, and a
relative path is read from `vindor-server/`. A live run then writes `data/leads-<firm>.jsonl` and
`data/leads-<firm>.md`. The `.md` file is one page: the best five leads (`VINDOR_LEADS_PAGE`) that
were read, are not a pass and are not past their deadline, each with why it is there, what the
notice says is in the way, who to contact and the link. Your own run writes `data/leads.md` the
same way. A second firm costs about as much as the first unless its shortlist overlaps: only
the seven notice questions are shared between profiles.

Read the board with two limits in mind:

- A notice's text is stored cut to 2,000 characters, and requirements often sit in attachments
  this never reads. An answer between 30% and 70% is printed with a `?`: the text does not say.
- The reach weights suit a software firm and are a first guess. No one has judged a board by
  hand yet. `make eval` scores the yes-or-no questions against 17 draft labels in
  `vindor-server/priv/eval/notices.jsonl`; it has not been run on them.

## Pursuits

A pursuit is one notice you decided to follow. **Track** on a match card or a search result
starts one; `/pursuits` lists them by stage and `/pursuits/<id>` is the workspace for one.

- **Stages.** Tracking → Pursuing → Bid ready → Submitted → Won or Lost. Passed (no bid) is
  open from any stage before the bid goes in. Each stage can step back once, a result can
  be taken back to Submitted, and a passed notice can be picked up again. The moves are a
  table in code (`moves` in `vindor-server/src/vindor/pursuit.gleam`); the server refuses any other.
- **Your part.** Three facts you fill in: your role (prime or subcontractor), your prime or
  teaming partner and whether they are secured, and whether you held this work before.
- **The reading.** When tracking starts, the judgement the Matches tab shows is saved with
  the pursuit: Jev's, with the model's versioned name, or the rules', with the reason Jev
  was not asked. It is kept as it was, so the award result can be set beside it later. It
  moves no stage.
- **What the notice asks for.** A checklist and the next step for the stage. Seven narrow
  questions about the notice (site visit, bonds, past performance, a questions date, a
  license, a clearance, key personnel), each answered "likely asked for", "check the
  notice" or left off. Until you press **Ask Jev about the notice** the phrase rules read it
  and nothing is written or spent; asking sends one request to Jev (the rules answer when
  there is no key). Tick items off as you go. The rules and Jev's questions are in
  `vindor-core/src/vindor_core/pursuit_guide.gleam`.
- **History.** Every stage move, change of facts, note, reading, answer and tick, with its
  time. It is the pursuit's waggle log: the checklist is folded from it, and
  `?at=<n>` shows the guide as it stood after event n.
- **Stop tracking** removes a pursuit only while it is still at Tracking. After that,
  Passed is the way out and the history stays.

| Endpoint | What it does |
|---|---|
| `GET /api/pursuits` | Every pursuit with its stage and days left |
| `GET /api/pursuits/<id>` | One pursuit: facts, history, readings, the checklist and next step |
| `POST /api/pursuits/<id>` | Start tracking; saves the first reading |
| `PUT /api/pursuits/<id>` | `{"stage": …}` to move it, or the four facts |
| `POST /api/pursuits/<id>/notes` | `{"text": …}` adds a note |
| `DELETE /api/pursuits/<id>` | Stop tracking (only at Tracking) |
| `GET /api/pursuits/<id>/guide?at=<n>` | The checklist and next step as they were after event n |
| `POST /api/pursuits/<id>/guide` | Ask about the notice: Jev with a key, the rules without |
| `POST /api/pursuits/<id>/checklist` | `{"item": …, "done": true}` ticks an item, `false` unticks it |

Tracking with a Jev key asks Jev once about that notice (about 2,000 input tokens; 2,067 on
2026-12-07). Without a key the rules answer and nothing leaves this computer.

## Stats

`/stats` has one page per question. Run `make stats-data` once to fill them: about eleven
minutes the first time (29 requests to TxDOT, about 1,900 to USAspending). Later runs fetch only the TxDOT letting months that changed, and
reuse the stored USAspending answers (`VINDOR_STATS_FRESH=1 make stats-data` asks again).

**The rule.** A page shows a number only when it is computed from fetched data by a formula
the page prints. Anything else (a threshold, a verdict, a fact about a source that was not
read at the source) is listed on `/stats/review` with how it ended up:

| Outcome | Meaning |
|---|---|
| In the app | It became a number, figure or table; the item links to it |
| Handled by a rule | Found in the data; a stated rule decides what the pages do with it |
| Left out | Shown nowhere as a number, with two reasons and what would change that |
| Yours to decide | The evidence is on the page; the verdict is a person's |

| Page | State | What it shows |
|---|---|---|
| Winner's curse | Live, TxDOT | Bids per letting, money left on the table, low bid against the engineer's estimate |
| Bid rigging screens | Live, TxDOT | Spread of bids and relative distance with each letting's position among the others; first digits against Benford's law, overall and vendor by vendor; the papers read |
| Unbalanced bidding | Live, TxDOT | Unit price against the engineer's unit estimate, an unbalance index per bid, mobilization as a share of the bid and of the estimate |
| Cost overrun | Live, USAspending | Growth in obligations after the base award, and growth in the ceiling since award, per award and by type of action |
| Contract risk | Live, USAspending | Offers received, extent competed, pricing type, against growth and terminations |
| Supply chain | Live, USAspending | Prime to subcontractor links from subaward reports; spellings joined by UEI; look-alike names listed, not joined |

- **A letting page** (`/stats/lettings/<ccsj>/<date>`, linked from the tables) shows every
  bidder and the low bid item by item.
- **Each item found in the data** has its own page (`/stats/review/<id>`): the rule and the
  rows it touched. A problem page lists its own items under "What to know about these
  numbers", and a letting page shows the flags that apply to it.
- **Rows priced per day** (unit `$/D`, 136 of them) are described as a number of days, so
  they are left out of every price ratio, the first-digit count and the unbalance index.
  TxDOT's stated total leaves them out too: that explains 111 of the 122 bids whose item
  rows do not add up to the total.
- **`/stats/sources`** lists 17 sources with what was confirmed, what was wrong in the list
  this started from, and a link for each fact. A fact is one of three things: **read** at
  the source (with the link), **observed** by this app's own data pull, or **left out** with
  the reason.
- **Request limits** are observed, not guessed: neither TxDOT nor USAspending publishes a
  number, so every `make stats-data` records how many requests it sent to each host, how
  long they took and how many were refused, and the sources page reports the largest pull
  on record (2026-12-06: 1,892 requests to USAspending in 516 seconds, none refused).
- **Every chart** has a "Show the values" table under it, and shows a value at once on hover
  or keyboard focus.
- **The federal pages** study one cohort: the 451 definitive contracts for highway, street
  and bridge construction (NAICS 237310) signed in fiscal year 2021, each with its detail and
  every action on it (1,806 actions), from the USAspending API (no key). "Growth" is growth
  in obligations after the base award; it is never called cost overrun.
- **Ceiling growth** compares each award's ceiling now (base and all options) with the
  ceiling its base action set. The ceiling at award is only in USAspending's transaction
  file, so `make stats-data` asks for one small file (three columns, about 50 KB zipped),
  waits about half a minute for it, and opens it in memory.
- **Vendors are named** in the Benford table, each with 1,000 or more unit prices, beside
  the gap chance alone would give that many prices. A gap is not evidence of wrongdoing.
- **References** on a page list each paper a method rests on, and the page that was read.
- **The supply chain page** reads the 1,667 subcontract reports filed under highway
  construction prime contracts with a subaward date in fiscal years 2021 to 2025. The same
  subaward is often reported several times, so reports are grouped into 864 subawards and
  never added up; a subaward whose reports disagree on the amount is counted but left out of
  the dollars: the tile says what they would add, between each one's lowest and highest
  report. Companies are joined only by UEI.
- **Names that match** under different UEIs are yours to answer. Each group has a card on
  the supply chain page with what USAspending has on record for each UEI (registered name,
  parent company, address) and what the records share. **Same company** joins the UEIs in
  every number on the page, **Different companies** leaves them apart, **Undo** takes the
  answer back. The answer is kept in `vindor-server/stats.db`. The Review count in the menu is the
  number of groups still waiting, so it reaches zero.
- **Companies that share a parent on record** are listed as families (7 on 2026-12-06). The
  source states the parent, so the table is a fact; a parent and its subsidiary are still
  counted apart. USAspending has a profile for 384 of the 560 companies in the reports; a
  card says so when one of its UEIs has none.
- **Each card carries a suggestion** and the reasons for it. Rules read from the records
  come first: a UEI with no profile means "Unsure"; one parent company on record means
  "Likely the same company"; names that state different kinds of company (Inc. and LLC)
  mean "Likely different companies". Where the rules are silent, **`make stats-suggest`**
  asks Jev one thing: is this company name distinctive, one that two unrelated businesses
  would be unlikely to both choose? At 70% or more, with the same legal form, the card
  says "Likely the same company"; otherwise "Unsure". Jev is not asked whether the
  records are one company: the records alone do not settle that. A suggestion is a guess
  and changes no number. The table is `suggestion` in
  `vindor-server/src/vindor/stats/names.gleam`. The
  questions go to two places only: TypeSafe's Jev when `VINDOR_JEV_ENDPOINT` is unset, or a
  model on this computer when it is set to one. Any other endpoint is refused, and with no
  key and no endpoint it asks nothing.
- **The other data** is TxDOT's bid tabulations on the Texas Open Data Portal (dataset
  `de7b-7dna`, no key): 18,888 bids in 4,139 lettings and 806,694 item prices on 2026-12-06.
  It lives in `vindor-server/stats.db` (about 55 MB), a separate file, so `make reset` leaves it
  alone. Set `VINDOR_STATS_DB` to put it elsewhere.

| Endpoint | What it does |
|---|---|
| `GET /api/stats/index` | The six pages, each with one headline number |
| `GET /api/stats/problem/<slug>` | One page: tiles, figures, tables, definitions, sources |
| `GET /api/stats/letting?ccsj=…&let=…` | One letting |
| `GET /api/stats/sources` | Every source and what was checked |
| `GET /api/stats/review` | Every item that could not simply be stated, with its outcome |
| `GET /api/stats/review/<id>` | One item found in the data: the rule and the rows it touched |
| `POST /api/stats/verdict/<id>/<answer>` | Your answer about one group of matching names: `same`, `different`, or `none` to undo |

## Data

- `vindor-server/priv/seed/contracts.jsonl`: 103 real open notices from SAM.gov's public Contract
  Opportunities file, sampled across 9 NAICS codes, newest version of each. Deadlines start
  2026-12-08, so the set goes stale. `make data` rebuilds it with
  `scripts/refresh-contracts.py`: it uses a copy of the file in a checkout of the earlier
  vindor-atproto repo when `VINDOR_LEGACY_REPO` points at one, or downloads it (about 200 MB),
  and keeps notices due at least 4 days out.
  A notice is open while SAM.gov lists it and its deadline has not passed. The sample's
  deadlines are real, so it thins out with time (the last closes in 2031): when Matches says
  "No open notices", `make data` fetches a new sample and `make pull` today's full list.
- `vindor-server/priv/seed/partners.jsonl`: 12 made-up businesses,
  for a copy on your own computer. The public site leaves them out.
  The first one, Ridgeline IT Solutions, is your profile until you edit it.

## Describing your business

The pop-up behind "Write it with live feedback" (`vindor-web/src/describe.gleam`) checks the text
each time you pause (`POST /api/look`). It asks Jev nothing, logs nothing and stores nothing.

- **The bar** counts the words you typed that the 12 closest notices use, and rarer words count for
  more (`vindor_core/describe.gleam`). It is not similarity: "a passionate leader in innovative
  solutions" is similar to every notice, so similarity would reward it. Fewer than three matching
  words never count in full.
- **Your map** draws those same 12 notices. Closer to the middle is more similar; a line joins a
  notice to the two here most like it.
- **Companies** (`POST /api/look/companies`) come from the contract graph, and need it loaded.

The search reads what you do and your NAICS codes, not your business's name.

## The public site

The public copy runs on Railway from the `Dockerfile`, read-only. The image sets most of
it; the service adds a volume at `/data`.

Every `VINDOR_*` variable was called `VGJ_*` before the repo was renamed. The old names are
still read, and win while they are set, so a host that set them keeps its settings. Remove them
once the new ones are set.

| Setting | What it does |
|---|---|
| `PORT` | Set by the host. With it the server listens on `0.0.0.0` (`VINDOR_HOST` overrides) |
| `VINDOR_READONLY=1` | Every `/api` request other than GET answers 403, the page hides every button that writes. Matches ask Jev when `TYPESAFE_API_KEY` is set, up to `VINDOR_JEV_DAILY` questions a day. The one exception, when sign-in is on: a signed-in member may save and publish their own profile |
| `TYPESAFE_API_KEY` | The Jev key. Without it the rules decide every match. Set it as a secret on the host, never in a file here |
| `VINDOR_JEV_DAILY` | The most questions Jev is asked in a day (UTC), 5,000 on the public copy unless set; one new business asks 12, and an answer from the cache is free. After that the rules decide until the next day. `0` turns Jev off. A copy on your own computer has no limit unless you set one |
| `VINDOR_DAILY_REFRESH=1` | At 06:15 New York time the server runs `scripts/pull-notices.sh`, the ingest and the Stats pull, each in its own process. A failure shows on the `refresh` health check and in the feed; it never stops the server. On an empty volume the first run starts at boot. `VINDOR_REFRESH_ON_BOOT=1` runs it at every boot |
| `VINDOR_OUTREACH_DATABASE_URL` | The outreach sender's Postgres. `/unsubscribe/<token>` (GET, or POST for one-click) looks the token up as the old portal did and adds the address to `email_suppressions`. This only works with Vindor's own outreach database, which is not part of this repo; anyone else leaves it unset, and the page says to try again later |
| `VINDOR_DB`, `VINDOR_STATS_DB`, `VINDOR_NOTICES`, `VINDOR_SCRIPTS` | Where the data and scripts are; the image points them at `/data` and `/app/scripts` |
| `VINDOR_PUBLIC_URL` | Where the app lives, for links in email, canonical links and the sitemaps |

```sh
docker build -t vindor-site .
docker run -p 8080:8080 -e PORT=8080 -e VINDOR_READONLY=1 -v vindor-data:/data vindor-site
```

## What leaves this computer

Calls to `api.typesafe.ai`: your profile, one notice and four partner profiles per call. On the
public site that is the profile a visitor typed in; the event log leaves out its name.
`make stats-suggest` also calls it, once for each group of matching names: the registered
company name from USAspending (a public record) and nothing else. And,
only when `RESEND_API_KEY` and `VINDOR_ALERT_TO` are both set, the alert email to
`api.resend.com`. `make pull` downloads from `sam.gov` and sends nothing. `make stats-data`
downloads from `data.texas.gov`, `api.usaspending.gov` and `files.usaspending.gov` and sends only the queries. The Stats pages themselves make no
outside calls, and the fonts are served from this computer. The server listens on 127.0.0.1
only, unless the host sets `PORT` (see [The public site](#the-public-site)).

## Layout

Three Gleam packages, laid out like the Gleam compiler's `compiler-core`:

| Package | Builds for | Holds |
|---|---|---|
| `vindor-core/` (`vindor_core`) | Erlang and JavaScript | The rules and the wire format: what needs no database, network, files or FFI |
| `vindor-server/` (`vindor_server`) | Erlang | Everything that does I/O: SQLite, HTTP, Jev, email, the network |
| `vindor-web/` (`vindor_web`) | JavaScript | The page: Lustre screens on ui_system |

Server and web both depend on core by path. **Where new code goes:**

- A JSON shape the page reads: one type and its decoder in `vindor_core/api/`, and a call
  through the router in `vindor-server/test/api_test.gleam` that reads it back.
- A rule that only computes (scoring, parsing, math): `vindor-core`. If it needs FFI or I/O,
  it belongs in the server; core stays pure so it builds for both targets.
- Anything else on the server: the folder for its job, below.

`make test` runs core's tests on both targets, then the server's and the web's.

```
vindor-core/src/vindor_core/
  api/                 the wire format the page reads: stats, matches (status, profile,
                       matches, search), monitor, pursuit, going; wire.number
  finder/              set-asides, wording signals, search words, break-in scoring, notice
  stats/               catalog (sources and facts), doc (a Stats page as the server
                       builds it), math, papers
  atproto/             teaming records and Jetstream parsing
  contract.gleam       a contract notice, as stored
  clock.gleam          now in UTC, today's date here, days to a deadline

vindor-server/src/
  vindor_server.gleam  start: load model, open db, seed, embed, serve
  vindor/db.gleam      SQLite: schema, seed, reads, Jev cache, events, health results
  vindor/config.gleam  port, interface, read-only and refresh settings from the environment
  vindor/pursuit.gleam pursuits: the stage table, facts, the saved reading, and the
                       waggle log behind the history and the checklist
  vindor/web/          router (/api/*, the page everywhere else), unsubscribe
                       (/unsubscribe/<token>), portal_moved (the old portal's addresses)
  vindor/matching/     jev (the Jev client), matcher (the questions, the rules stand-in,
                       the ranking), leads (make leads), members (members as partners),
                       eval, eval/names and eval/requirements (make eval,
                       make eval-names, make eval-guide)
  vindor/embed/        model2vec, wordpiece and vectors: search on this computer
  vindor/alerts/       alert (make alert), mailer (Resend, or a file on a dry run),
                       unsubscribe_import (make import-unsubscribes)
  vindor/ops/          ingest (make ingest), refresh (the daily refresh and its 06:15
                       New York schedule), health (the checks and their loop), monitor
                       (the Monitor tab's numbers, from the event log)
  vindor/finder.gleam, finder/
                       the first-timer finder: store, schema, naics, awards, partners,
                       pages and http, seo, picks (make picks), sources (make sources)
  vindor/stats/        Stats: store (stats.db), txdot, items and federal (the pulls),
                       screens, federal_pages, supply and pages (the documents), api
  vindor/graph.gleam, graph/
                       the contract graph: open graph.db read-only; search, companies,
                       http and page (io.vindor.gov.*, /company/<uei>), embed (make
                       graph-vectors), neighbours (make graph-neighbours), check (make
                       graph-check), published (/vectors/)
  vindor/atproto/      AT Protocol: identity, OAuth + DPoP, sessions, PDS writes, the
                       stream reader, the event log, and the teaming board
vindor-server/dev/     gleam dev: the dev server the browser check runs against
vindor-server/priv/    eval/ (the hand-labelled sets), graph/ (the graph's tables),
                       assets/ (ui_system.css from make ui-css, app.css, each screen's
                       css/, fonts/), static/ (the built page)

vindor-web/src/
  vindor_web.gleam     the Lustre app: Matches, Search and Monitor
  route.gleam          URLs to screens and back
  pursuit/             the Pursuits list and the workspace for one pursuit
  stats/               the Stats screens: one renderer for every page
  ui/                  shared view pieces (on ui_system), number formatting and the charts
vindor-web/vendor/ui_system/
                       a copy of ui_system (make vendor-ui)

lexicons/io/vindor/    gov/ (the graph queries), teaming/ (the records Vindor reads and
                       writes on the network)
scripts/               fetch-model.sh, set-key.sh, refresh-contracts.py (make data),
                       pull-notices.sh (make pull), fetch-awards.sh, fetch-subawards.sh,
                       fetch-mentors.sh, filter-awards.py and build-graph.py (make graph),
                       pull-graph.sh (a host fetches graph.db), browser.py and
                       browser-check.py (make browser-check), dev.sh (make dev)
docs/                  roadmap.md, vectors.md, prd/ (one plan per feature)
Dockerfile             the public site's image: build stage, then slim Erlang
```

## Testing in a browser

```
make browser-check
```

It needs `chromium` and `chromedriver` on the path, and nothing else: the driver
(`scripts/browser.py`) speaks WebDriver over plain HTTP with Python's standard library. The
browser runs headless with a throwaway profile, so it never touches your own.

The check starts a fresh rookery of its own on a free port and a temporary data folder (from
`ROOKERY_DIR`, by default `~/github/_gleam/rookery`), and a dev server pointed at it (`cd vindor-server
&& gleam dev`, in `vindor-server/dev/`), which differs from `make run` in three ways, all of them only
there:

- its database is a fresh sample under `vindor-server/build/browser/`, never `vindor.db`;
- a made-up member's own server is a stand-in that stores nothing and says yes; a real account,
  made on that rookery, writes to rookery;
- `/dev/sign-in?as=<handle>` signs in a made-up member, in place of a password.

The reader runs, on that rookery's stream. When the check is done it stops the browser, the dev
server and rookery, and deletes rookery's folder.

`vindor-server/dev/` is compiled by `gleam dev` and `gleam test` only. It is not in
`gleam export erlang-shipment`, so the hosted copy has no `/dev/sign-in`.

Then it walks 22 steps at 1280 px and 19 at 390 px (a phone), 41 in all: search through the
finder's form, a notice page, a company page, an industry page, every tab of the app, sign in
(and `/` now sends you to `/matches`), post "I'm going for this", take it down, save a profile
and publish it, sign out, and the overview page at `/` signed out (its heading, its buttons,
today's count and one notice in full, on a phone with no sideways scroll). Then a real
account: at 1280 px it creates a new one on rookery's page (an email, a handle and a password
made up for the run, never printed) and allows Vindor; at 390 px it signs in to the same account
with its email and password. Each time it publishes a profile to rookery, waits for the record
to come back through rookery's stream (`/api/records` shows it with the stream's time), and
finds the member in the partner search. A step fails when
words that should be there are not, when the page logs an error, when it scrolls sideways,
when the top bar hides a tab or draws two things on top of each other, or when the finder's
button is hard to read (contrast under 4.5 to 1, light or dark). It prints one line a step,
saves a picture of each in `vindor-server/build/browser/shots/`, and stops the server and the browser
when it is done.

```
make browser-check ARGS="--only 390"                    # one width
VINDOR_READONLY=0 make browser-check                    # your own copy: also tracks a pursuit
scripts/browser-check.py --url http://127.0.0.1:3111    # a dev server you started yourself
scripts/browser.py shot http://127.0.0.1:3000/find find.png   # one picture of any page
```

What it cannot check: the hosted rookery, and the public PLC directory. Locally rookery keeps
identities in a stand-in directory of its own. The check no longer visits `/stats` via the homepage,
as that link has been removed from the landing page.

One step works around rookery: its sign-in page sends `Referrer-Policy: no-referrer`, so a
browser posts its forms with `Origin: null`, and rookery refuses that. The check sets the page's
policy to same-origin before each post. Until rookery accepts it, signing up in an ordinary
browser fails the same way (`docs/prd/own-network.md`).

## Not done

- The Monitor's charts show a value on hover through the browser's own tooltip, which is
  slow to appear. The feed lists the same numbers.
- The golden set is 14 draft labels. That is enough to see a gap, not to tune weights on.
- On the public copy each signed-in member has a profile of their own, and that is all a
  member can change there: pursuits, the alert and Jev stay with a copy on your own computer.
  The rest of the members work is in `docs/prd/members.md`.
- A pursuit's facts are typed in by hand. The checklist's labels
  (`priv/eval/requirements.jsonl`, `make eval-guide`) are a draft, and Jev has not been
  scored on them yet. The makegov pipeline and notifications for tracked notices are the
  next epics in `docs/prd/pursuit.md`.
- No real alert email has been sent yet: it needs a Resend key in `.env`.
- The server runs the alert in its own daily refresh when `VINDOR_DAILY_ALERT=1` (never on a
  read-only copy); `make daily` still works by hand. Reminders for tracked pursuits now name
  the pursuit's stage and its next step, not just a day count. Email when a tracked notice is
  amended still waits on notice history (`docs/prd/notice-qa.md`); a wider set of
  notifications (watch any notice or company, an in-app inbox, email to members) is proposed,
  not built, in `docs/prd/notifications.md`.

## The AT Protocol

Members' accounts live on Vindor's own account server,
rookery (`VINDOR_PDS_URL`, a Gleam project of its own): an AT Protocol personal
data server, with a portable `did:plc` identity for each account. "Sign in" and "Create
account" in the top bar open rookery's own page, where you sign in, or make an account, with
your email and a password. Vindor is an OAuth client: your password never comes here, and the
tokens it gets stay on the server, encrypted. Only Vindor accounts sign in: after the token
exchange, the account's identity document must name `VINDOR_PDS_URL` as its server, and an
account from any other server is refused with a plain message. "Publish profile" then writes your profile to your own repository as an
`io.vindor.teaming.profile` record. It is public, and it is yours: delete it with any
AT Protocol tool and it is gone from Vindor too.

Records come back through rookery's stream (`VINDOR_STREAM_URL`), which sends the same
messages as Bluesky's [Jetstream](https://github.com/bluesky-social/jetstream). The reader
keeps every event it receives in an append-only table (`atproto_events`) and folds them into
`records`, one row per record, keyed by its `at://` address. Anyone can write a record of
Vindor's types, so each is checked before it counts: the ones that pass go into the teaming
board (the `net_*` tables: members, "looking for" posts, interests, teams). An account that
is deactivated or taken down is hidden, and shown again if it comes back.

`make replay` throws away `records` and the board and builds them again from the log. The
log itself is never changed.

The reader only sees what happens while it runs. `make backfill` fills the gaps: rookery (or
`VINDOR_RELAY`, when set) says which accounts have records of Vindor's types, and rookery lists
them. An account whose identity document names another server is left alone. What is new, changed or
gone is appended to the log, marked as a backfill. A server that does not answer changes
nothing. `VINDOR_BACKFILL_DIDS` names a file of extra accounts to ask, one DID a line.

Once there is a member, matching and the partner search choose among the members. The 12
made-up businesses a fresh copy starts with are used only while there is none.

Each notice has a plain page at `/notices/<id>` that lists the members going for it. It
needs no script and no sign-in. The page is described under "The first-timer finder".

While the reader runs it writes down when it last heard the stream. Vindor's network is quiet
for hours, so every 30 seconds the reader pings, and an answer counts as hearing it. `/health`
has a `jetstream` check that fails after 120 seconds with neither an event nor an answer, and
the reader ends a connection that is open but silent, then connects again from where the log
stops.

A signed-in member can say "I'm going for this" on a notice. That is a public
`io.vindor.teaming.lookingFor` record in their own repository, shown on the notice's card to
everyone. Vindor shows a record it has just written at once, and logs it when the stream sends
it back.

| Setting | What it does |
|---|---|
| `VINDOR_PDS_URL` | Rookery, where members' accounts live and sign in. Default `http://localhost:2583` |
| `VINDOR_PLC_URL` | Where `did:plc` identity documents are read: `https://plc.directory` in production. Default `http://localhost:2583/plc`, rookery's stand-in |
| `VINDOR_STREAM_URL` | Rookery's stream, for the reader. Default `ws://localhost:2583/subscribe` |
| `VINDOR_JETSTREAM=1` | Run the stream reader. Off by default |
| `VINDOR_SECRET_KEY` | Signs the session cookie and encrypts stored tokens. Without it a random key is used and every sign-in ends when the server restarts |
| `VINDOR_OAUTH_URL` | The server's public `https://` address, for OAuth. Without it the localhost development client is used: open `http://127.0.0.1:3000`, not `localhost` |

| Endpoint | What it does |
|---|---|
| `GET /oauth/login` | Start a sign-in on rookery's page; `?prompt=create` asks it for its sign-up form |
| `POST /oauth/logout` | Sign out |
| `GET /api/me` | Who is signed in |
| `POST /api/me/profile` | Publish your profile to your repository |
| `GET /api/records?collection=…` | The records the reader has folded, valid or not |
| `GET /api/members` | Members: active accounts with a valid profile |
| `GET /api/going` | "I'm going for this" posts on notices, newest first |
| `POST /api/notices/:id/going` | Post on a notice as the signed-in member: `{"offering": "prime"\|"sub"\|"partner", "summary": "…"}`. A second post replaces the first |
| `DELETE /api/notices/:id/going` | Take your post down: the record is deleted from your repository |

### The first-timer finder

`GET /xrpc/io.vindor.breakin.findNotices` answers "which open notices does a company with no
federal track record have a real shot at, and why". It needs no sign-in.

| Parameter | What it is |
|---|---|
| `q` | What the company does, in plain words ("office cleaning"). Required unless `naics` is given |
| `naics` | NAICS codes to include, matched on the 4-digit industry group. Repeat the key for more than one |
| `state` | Two-letter state. Notices performed there rank higher |
| `certifications` | The searcher's certifications (`small`, `8a`, `wosb`, `edwosb`, `sdvosb`, `vosb`, `hubzone`, `indian`, `sdb`), compared with each notice's set-aside. Repeat the key |
| `limit` | 1 to 100, default 25 |

The answer lists the search words used, the industries they were taken to mean, and the
notices, each with a score, reasons, cautions, the certifications a partner would need, the
days left, and how many members have said they are going for it. Reasons state what the
notice says; none predicts who will win, and none is about what an award is worth.

Two more public queries answer from what members have published. The record types and these
queries are described in `lexicons/io/vindor/`.

| Query | What it answers |
|---|---|
| `GET /xrpc/io.vindor.teaming.searchPartners` | Members worth teaming with, best first, each with reasons ("posted on this notice", "same NAICS 561720", "works in TX"). Parameters: `notice`, `naics`, `states`, `seeking` (the role you want filled), `certifications`, `q`, `limit`. A `notice` fills in the industry and state. `primes` is in the answer and stays empty until public subaward data is in (stage C2) |
| `GET /xrpc/io.vindor.teaming.getNotice?notice=<id>` | One notice, and the at:// addresses of the posts and teams on it |

All three queries send `access-control-allow-origin: *`, so a page on any site may read them.
They take GET only. An error is `{"error": …, "message": …}`.

The same search is a plain page at **`/find`**: a form, no script, no sign-in. These pages
hang off it, all drawn by the server so a search engine can read them:

| Page | What is on it |
|---|---|
| `/find` | The form, and industries with at least five open notices to browse. `/find?q=…` adds the results |
| `/notices/<id>` | One notice: when it closes, who can bid, why a first-timer has a shot and what to watch, the members going for it, who has won work like it (names and dates from SAM.gov's award notices, no amounts, no street addresses), and what you need to bid |
| `/trades/<naics>` | One industry's open notices that are reserved for small business and not promised to one company |
| `/company/<uei>` | One company from the contract graph (see "The contract graph"). Not in the sitemaps, and marked `noindex` |
| `/vectors/notice.jsonl`, `/vectors/evidence.jsonl` | The vectors searched over, to download and check ([docs/vectors.md](docs/vectors.md)) |

The old site's addresses answer 301 with the new ones, query kept: `/notice/<id>` to
`/notices/<id>`, `/trade/<code>` to `/trades/<code>`, `/for-you` and `/join` to `/`, and the
front page of a host named `find.…` to `/find`.

`/robots.txt`, `/sitemap.xml`, `/sitemaps/notices-1.xml` and `/sitemaps/trades.xml` tell search
engines what to read: only open notices reserved for small business, and industries with at
least five of them. A closed notice keeps its page and says `noindex`. Links in these files
start with `VINDOR_PUBLIC_URL`; without it they start with the address the request came to.

**Passing a notice on.** Each notice page has its link to copy. To get drafts of posts for the
best notices in one trade, without opening pages:

```sh
make picks TRADE=janitorial            # also STATE=TX COUNT=3 CERT=small
make numbers TRADES="janitorial,hvac"  # open / reserved for small business / no track record asked
make sources                           # which posted links brought visitors and members
```

`make picks` prints a Bluesky post and a Reddit reply for each notice and posts nothing. It
only picks notices that are open for offers, reserved for small business, name the trade in
their title and have 14 to 120 days left. The links it writes end in `?from=bluesky` or
`?from=reddit`. When someone arrives on a link like that, the site adds one to that day's
count for the source and sets a cookie (`vindor_from`, 30 days) holding only the source word.
If they sign in, the word is saved once with their account. Nothing else about a visitor is
kept: no address, no browser, no page.

**On your own computer** there is one profile, yours, and signing in only adds the Publish
button. **On the public copy** (`VINDOR_READONLY=1`) sign-in is on once `VINDOR_OAUTH_URL` is
set. A visitor sees the sample business and can change nothing. A signed-in member sees the
sample until they save a profile of their own; after that their matches are for it, and it is
the only thing they can write. The sample is never published to anyone's repository.

## The contract graph

Who won what, who subbed to whom, who mentors whom: awards and subawards from USAspending and
SBA's list of mentor-protégé agreements, in a SQLite file of its own, `vindor-server/graph.db`
(`VINDOR_GRAPH_DB`). Vindor runs without it: `/api/status` says `"graph": null`, the queries
below answer 503 `GraphNotLoaded`, and every other page works as before.

```
scripts/fetch-awards.sh 2021-10 2026-10      # a month at a time; resumes where it stopped
scripts/fetch-subawards.sh 2021-10 2026-10
scripts/fetch-mentors.sh
make graph                                   # data/ -> vindor-server/graph.db
make graph-vectors                           # a vector for each description
make graph-neighbours                        # which live software descriptions are close
```

`make graph DATA=/somewhere/else` reads the files from another folder. With five years of
files (3.6 GB of CSV) the two steps take about five minutes and the file is 897 MB:
858,609 awards, 998,193 subawards, 112,355 companies, 1,944 mentor agreements, 960,074
vectors. A running server reads the new file on its next request.

**No money is in it.** `scripts/filter-awards.py` uses an award's size once, to decide whether
the row is kept (the download is too big to keep whole), and writes no dollar column. The build
reads none from the subaward files, and no phone number or street address from SBA's sheet.
The tables are in `vindor-server/priv/graph/schema.sql`. Reasons count things and date them ("236
subawards reported", "21% of them went to small businesses", "Last subaward 2026-10-05").

### Searching it

Every search works the same way (`vindor-server/src/vindor/graph/search.gleam`). The words become a
vector. The closest award and subaward descriptions are the evidence. A company's score is the
mean of its three closest pieces, so one lucky match doesn't outrank a steady record, and each
result carries its evidence. Companies are keyed by UEI, never by name.

| Query | What it answers |
|---|---|
| `GET /xrpc/io.vindor.gov.searchCompanies?q=…&role=…` | `role=prime`: primes that subcontract out work like this. `winner`: companies that win it as primes. `sub`: companies hired as subs for it. `notice=<id>` searches by what a notice is for, in place of `q` |
| `GET /xrpc/io.vindor.gov.findRecompetes?q=…` | Prime contracts like this that end 6 to 18 months from now: the incumbent, its most-used subs, the office, and open notices that may be the follow-on |
| `GET /xrpc/io.vindor.gov.findOffices?q=…` | Offices with the most awards like this, and how open they are: the share set aside, won by small firms and won by firms new to the office, the median number of offers, the notices open now. Shares are of awards |
| `GET /xrpc/io.vindor.gov.findMentors?q=…` | SBA-approved mentors whose own contracts read like this, with their protégés |
| `GET /xrpc/io.vindor.gov.suggestNaics?q=…` | The industry codes that fit, each with how many close open notices and awards are filed under it |
| `GET /xrpc/io.vindor.gov.getCompany?uei=…` | One company: its links (who it subs to and for, its mentor or protégés, its parent, the offices that buy from it), its newest prime contracts, the open notices closest to its work, and companies like it |

They take `limit` (1 to 50, default 20), answer any site, and are described in
`lexicons/io/vindor/gov/`. With a graph loaded, three things elsewhere fill in:
`searchPartners` returns `primes`, a notice's page gains "Who does this kind of work", and
**`/company/<uei>`** is a company's page (plain HTML, not offered to search engines).

**What a search does not look at.** The graph holds 960,074 descriptions, too many to compare
one by one each time. A search gathers candidates (descriptions that share a word with it, and
descriptions filed under the industries its words mean), then ranks those by meaning. Checked
against comparing every description, on the old repo's eval questions: 80 plain-word searches
found 98% of the exact closest 10 and 96% of the closest 50; 60 subaward descriptions used as
searches found 95% and 90%. A search takes 0.1 to 0.4 seconds. To run the check yourself:
`make graph-check ROLE=award QUERIES=file`, one search a line.

**The vectors are published.** `/vectors/evidence.jsonl` is every description's vector, keyed
by the md5 of the description, and `/vectors/notice.jsonl` is every open notice's. The first
line of each is the recipe that made them. [docs/vectors.md](docs/vectors.md) says how to
download them and how to make the same ones from the public files and the open model.

**The short way to host it:** `make graph-publish` packs the graph, puts it on this repo's GitHub
releases and prints the `fly secrets set` command to run.

**A host too small to build it fetches it.** `make graph-pack` writes `data/graph.db.gz`
(381 MB) and prints its sha256. Put the file at any address the host can reach and set `VINDOR_GRAPH_URL`
and `VINDOR_GRAPH_SHA256`: the server runs `scripts/pull-graph.sh` when it starts, and the file
in use is replaced only by a download that matches. The fetch needs no more disk than the
graph itself (0.9 GB): nothing packed is kept, and on a disk without room for two graphs the
old one is removed before the new one is fetched.

## Licence

Apache-2.0. See `LICENSE` and `NOTICE`. The embedding model, the fonts and the component
library have their own licences, listed in `NOTICE`.
