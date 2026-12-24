# Project: Vindor

Finds the government contracts a small business can win, and the partners to win them with.
Open source, Apache-2.0. Where it is going: `docs/roadmap.md`. The layout, package by package:
README, "Layout".

## Tech stack
- Gleam 1.18.1 and Erlang 29.1.2, pinned in `mise.toml`; run every tool through
  `mise exec --` (the Makefile does).
- Server: wisp and mist, SQLite through sqlight, Jev (TypeSafe) for judgement, Model2Vec
  vectors on this computer, AT Protocol accounts on rookery.
- Page: Lustre, compiled to JavaScript, on ui_system (a vendored copy in `vindor-web/vendor`).

## Three packages
- `vindor-core` (`vindor_core`): builds for **Erlang and JavaScript**. Pure rules and the wire
  format only: no database, network, files or FFI. If a module needs any of those, it belongs
  in the server.
- `vindor-server` (`vindor_server`): everything that does I/O.
- `vindor-web` (`vindor_web`): the page.
- A JSON shape the page reads is defined once, in `vindor_core/api/`, with its decoder.
  `vindor-server/test/api_test.gleam` calls the endpoint through the router and reads the body
  with that decoder. Add a case there for every new endpoint the page reads.

## Commands
- Everything: `make test` (core on both targets, then server, then web).
- One package: `cd vindor-core && mise exec -- gleam test --target erlang` (and
  `--target javascript`), `cd vindor-server && mise exec -- gleam test`,
  `cd vindor-web && mise exec -- gleam test`. gleeunit runs a package's whole suite; there
  is no single-test filter.
- Build the page: `make client`. Run: `make` (http://127.0.0.1:3000).
- In a real browser: `make browser-check` (needs `~/github/_gleam/rookery` and chromium;
  about 3 minutes; 21 steps at desktop width and 18 at phone width, 39 in all). The pursuit step
  runs only with `VINDOR_READONLY=0 make browser-check`; on the public copy it is skipped.
- Format: `mise exec -- gleam format src test` in the package you changed.

## Boundaries
- **Cap the CPU** of test runs and anything long:
  `ERL_FLAGS="+S 4:4" systemd-run --user --scope -q -p CPUQuota=400% -- nice -n 19 prlimit --core=1:1 -- <cmd>`.
  `prlimit --core=1:1` keeps an expected crash from raising a core-dump alert.
- Long test output goes through `jev tests -- <cmd>`.
- `vindor-server/build/` holds rookery's accounts and the tests' databases, not only compiled
  code. Never delete it whole; clear `build/dev` or `build/prod` if a cache goes stale.
- The data files (`*.db`, `vindor-server/priv/model`, `data/`) are ignored by git and are
  real data. Leave them.
- Tasks are tracked in tsk (`tsk`), never bd. Commits name the task (`T404`).
- No prices: no price, rate or subcontracting-limit fields or features (docs/roadmap.md).

## Conventions
- Tests live in each package's `test/`; test functions are `pub fn <what_it_shows>_test()`,
  named as a sentence (`a_notice_past_its_deadline_is_not_matched_or_found_test`).
- Module headers are `////` comments that say what the module is for, in plain words.
- No warnings: a build with a warning is not done.

## Pattern: a contract test
```gleam
pub fn matches_read_back_test() {
  let ctx = context("matches")
  let found = read(ctx, get("/api/matches?limit=12"), matches.matches_decoder())
  assert found.matches != []
}
```
