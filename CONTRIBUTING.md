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
