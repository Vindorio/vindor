# Contributing to Vindor

Your first change can be small. Aim to get Vindor running and fix one thing in an evening.

## Get it running

You need Git, Make and [mise](https://mise.jdx.dev), which installs the pinned Gleam and Erlang.

```sh
git clone https://github.com/Vindorio/vindor
cd vindor
mise install
make          # http://127.0.0.1:3000
```

The first run downloads a 30 MB embedding model and builds the page. You don't need a Jev key:
without one, simple rules answer in its place. Accounts need
[Rookery](https://github.com/Vindorio/rookery); see the README, "With accounts: rookery".

**Stuck before it runs?** That is a bug in this page. Open an issue with the step you were on and
what you expected.

## Pick something

- Search for `TODO` on the site, or for `todo_note` in `vindor-web/src/help.gleam`.
- Open <http://127.0.0.1:3000/docs/tests> and disagree with an expected answer.
- Fix words on the page that confused you.

## Make the change

1. Work on a branch.
2. Run `make test`. A build with a warning is not done.
3. Format what you touched: `mise exec -- gleam format src test` in that package.
4. Open a pull request that says what was wrong and what you changed.

Where things live: the README, "Layout". The conventions: `CLAUDE.md`.

## Improve the matches

The test cases are in `vindor-server/priv/eval/golden.jsonl`, one JSON object a line: a business, a
notice, the route you expect (`prime`, `team` or `pass`) and why.

1. Add a case, or correct one. Say why in plain words.
2. Change a question or a weight in `vindor-server/src/vindor/matching/matcher.gleam`.
3. Run `make eval` with your own Jev key, then `make eval-cases` to update the page.
4. In the pull request, give the score before and after.

Please don't:

- **Change an expected answer to make the score go up.** Bad: "Jev said team, so I made it team."
  *Why: the test then only shows that Jev agrees with itself.* Good: "Changed to team: the notice
  needs a Montana licence this business doesn't have."
- **Add prices, rates or contract amounts.** *Why: Vindor leaves them out on purpose; see
  `docs/roadmap.md`.*
- **Put a real company's private details in a test case.** *Why: this repository is public.*

## Adding a record type

**0. Reuse first.** Before writing a new `io.vindor.*` lexicon, check `app.bsky.*`,
`com.atproto.*` and `community.lexicon.*`. Use an existing record only if its subject type fits
(a DID, an at-uri, or a URL), its fields carry everything Vindor needs to query on, and showing
it in a Bluesky client wouldn't mislead anyone. Otherwise define our own and reuse our own defs.
Record the decision as one line in `vindor-server/priv/docs/records-and-lexicons.md`.

**1. The record.** Lexicon JSON under `lexicons/io/vindor/<area>/<name>.json` (`literal:self` for
one-per-account, `tid` otherwise); an nsid const + type + decoder in
`vindor_core/atproto/<area>.gleam`; add it to `collections` (backfill), `scope_collections`
(sign-in) and the jetstream wildcard; a decoder test on both targets (good record accepted, bad
one refused).

**2. The states.** A table in the module header naming every state the record can put an account
in (no record, deleted, fails its check, account inactive, etc). Fold it in `board.gleam`: a
`net_<name>` table, a branch in `check`/`upsert`/`remove`, an entry in `tables`, bump
`board.version`. Every reader filters with `active_only`. A `board_test` case per state.

**3. The actions.** One module shaped like `going.gleam`/`follow.gleam`: `signed_in` → validate →
`pds.create`/`pds.put` → `sessions.save` → `log.wrote` → answer with fresh state. Withdraw is
`pds.delete` + `log.removed`. Idempotent; one-per-X enforced with `put`. Errors: 401 sign in,
403 re-consent for scope, 502 on the member's server refusing. Route added to `router.gleam`
**and** its `public_write` allow-list.

**4. The read.** A GET endpoint with its JSON shape + decoder in `vindor_core/api/<name>.gleam`;
rows carry `mine`/`my_state` for the signed-in viewer; an `api_test` case through the router with
`stand_in.pds()`.

**5. The page and the docs.** A UI piece showing every state from step 2 and a button for every
action from step 3 (read-only when signed out). Update the status line in
`vindor-server/priv/docs/records-and-lexicons.md`.

### Step-0 verdicts for today's record types

| Schema | Verdict | Why |
|---|---|---|
| `teaming.profile` | keep | `app.bsky.actor.profile` has only name/bio/avatar — no NAICS, UEI, certs, states. (Its overlap with rookery's `bid.company` is real but out of scope for now.) |
| `teaming.lookingFor` | keep | A `feed.post` would lose role, notice ref and expiry — the fields everything queries on. |
| `teaming.interest` | keep | A `feed.like` loses role/note and shows wrong in Bluesky clients; `calendar.rsvp` is for events. Address by at-uri, not strongRef (`going.post` edits in place; a pinned cid would orphan on edit). |
| `teaming.team` | keep | `graph.list`+`listitem` has no status/notice/roles and reads as a Bluesky curation list. The status lifecycle is the point. |
| `teaming.membership` | keep | Two-sided consent is how atproto works (you can only write your own repo). At-uri, not strongRef. |
| `alternatives.follow` | keep | `app.bsky.graph.follow`'s subject must be a DID; a WCBT page isn't an account, and reusing it would pollute the member's Bluesky follows. |
| `build.join` | **folded into `alternatives.follow`** | Identical shape (a WCBT URL + `createdAt`). Became `follow` with `intent: "build"`. |
| `build.link` | keep | `bookmarks.bookmark` holds one subject; a link needs two URIs plus a kind. |
| `build.update` | keep | `feed.post` would need the `repo:app.bsky.feed.post` scope and mean scanning every post a member makes. Revisit only if rookery ever federates with Bluesky's relay. |
