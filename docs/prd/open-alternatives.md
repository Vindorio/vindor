# Open alternatives

Status: approved 2026-12-21. Thread `open-alternatives`; epics `T466` (W0), `T464` (W1), `T467` (W2),
`T468` (W3), `T465` (V1), `T469` (V2), `T470` (V3). Built on branches, not pushed (2026-12-22):
T466, T464, T467, T465, T469 and T470 done; followers get news in the app (built under `T340`), not
yet by email;
T468 waits for the owner's three picks. Follow and Team up add the record type
`io.vindor.alternatives.follow`, which widens the sign-in scope: members signed in before it
must sign in again to follow.
Related: the open data platform (`T379`) and We Could've Built That (WCBT,
https://wecouldhavebuiltthat.github.io/, repo `~/github/we-couldve-built-that`).

## What it is

A public list that turns people who care about locked-up civic software into people building
the open version.

Each entry pairs one company with three things:

- its record of failing governments
- the government systems it sells
- the open-source projects that could replace them, or the gap where one should exist

Anyone can read the list. Anyone can propose an entry or a correction through a pull request
or an issue. A person approves every entry before it is published.

## Who it is for, and what "winning them" means

It is for developers, designers, public servants and small firms who already work on
government software, often closed. An entry has done its job when one of them takes a next step:

- opens the open project's repo and picks up an issue
- follows the entry on Vindor
- joins or forms a team to bid the open alternative when the incumbent's contract comes up for
  rebid
- adds an entry

We count those four actions. We do not count page views.

## The company is judged, not the product

An entry is about a vendor whose record as a company shows repeated failure, in any of its
products. These events count:

- contracts terminated for default
- sustained bid protests
- auditor, inspector-general or GAO findings
- court judgments and settlements
- systems dropped or replaced (link the WCBT entry when there is one)
- outages and data breaches reported by named outlets

Every event is a sentence with a footnote to its source, in the source's words. We add no
adjectives of our own: the page never calls a company "unreliable" or "bad". It lists what
happened, cited, and the reader decides. An event without a readable source is left out.

## Naming a company

A list like this can ruin a company that did nothing wrong, so names are held to a higher
standard than anything else on the page.

Never:

- Never name a vendor unless the source names it for that system.
- Never treat an open recommendation as proof of failure.
- Never state a protest or lawsuit claim as fact.
- Never match companies on similar names. Confirm the legal name and UEI.
- Never imply a listed contract is related to a failure without a source.

Examples:

- ❌ "Infor's EMPowerSF failed." Why: the source names SAP and Infosys. Similar name, wrong
  company.
- ❌ "GAO found Vendor X failed," when GAO only criticized the agency. Why: it moves the blame
  without evidence.
- ✅ "GAO reported the program was 3 years late (GAO-XX-XXXXX, p. 12). No vendor named." Why:
  specific, checkable, and says what's missing.

In the data: every event carries `vendor_named: true | false` and an optional `page`. An event
with `vendor_named: false` stands on the agency's failure and the page says "No vendor named in
this source". An entry's `company` block is filled only when at least one source names the
company for a listed system; otherwise the entry is about the agency's system and `company` is
empty. A `protest` or `court` event's text says "alleged" or "claimed" unless the source reports
a ruling.

Candidates come from a leads table (`docs/leads/gao.md` in the WCBT repo) built from GAO
reports; the owner picks which leads become entries. Claude picks none.

## Each entry holds

1. **A title, the company and the government systems it sells:** product, kind of system, and
   example buyers, each cited. The title names the entry; an agency-system entry, with no company
   named by its sources, is titled after the system.
2. **Its record:** the cited events above, newest first. Each carries `vendor_named` and,
   where the source has pages, `page`.
3. **Open alternatives:** for each project:
   - name, repo and license
   - who uses it in government, cited
   - how close it is to a drop-in replacement: in production, partial, early, or none yet

   "None yet" is a valid answer and an invitation to start one.
4. **Tags:**
   - The kind of system: `#payroll`, `#benefits`, `#permits`, `#courts`, `#elections`,
     `#licensing`, `#311`, `#records`.
   - Its openness: `#opendata` where the public data behind the system is or should be open,
     and `#openstandard` where a published standard exists.

   The tag list lives in one file. A new tag is added by pull request.
5. **How to join:**
   - links to good-first-issues
   - the "Follow" and "Team up" buttons on Vindor
   - "Suggest a correction"
6. **When the entry was last checked.**

## How it is done differently

- No account is needed to read, to contribute code, or to suggest an entry.
- Nothing about the list is behind a sales call, an NDA or a login.
- The data is open: CC BY 4.0, with a JSON file anyone can download.
- Open projects are listed whoever runs them, including ones that Vindor's own members compete
  with.
- We never ask anyone for their employer's code, documents or internal information. Public
  sources only.
- If a reader works for a company on the list, the page says two things plainly:
  - Contributing to an open project on their own time, with public information, is their
    right.
  - They should check their own employment contract.

## What it does not hold

- No prices, rates or bid amounts (see the no-pricing rule in `CLAUDE.md`).
- What a failure cost the public lives on the linked WCBT entry, cited there.

## Sourcing

- The first entries are researched for us, then read and approved by a person.
- The page cites its sources. It does not describe how they were found.
- Every quote is checked against the fetched source text, as WCBT does (its `docs/claims.md`).

## Where it lives

- **The entries:** files in the public WCBT repo (a new `alternatives` collection), edited
  through pull requests. They are published there with their footnotes and as
  `alternatives.json`.
- **Vindor:**
  - It reads `alternatives.json` once a day.
  - It adds what only Vindor knows: the incumbent's live contracts and when each comes up for
    rebid.
  - It offers "Follow" and "Team up".

## Work

Seven small epics, each 1–2 days and 2–3 steps; one step is one commit, so the owner reviews a
step with `git show`. All stay in backlog until the owner picks them.

**WCBT repo** (worktree `~/github/wcbt-alternatives`, branch `alternatives`):

- `T466` **W0: GAO leads.** `docs/leads/gao.md`, quote-checked, vendor column "not named"
  unless the report names it; 10 leads ranked by checkability. The owner picks.
- `T464` **W1: schema and fixtures.** The `alternatives` collection, `src/lib/alternatives.ts`,
  `tests/schema.sh` with good and failing fixtures.
- `T467` **W2: pages and JSON.** Index, tag and entry pages with `Cites` footnotes,
  `alternatives.json` (CC BY 4.0), issue templates, daily link check.
- `T468` **W3: three seed entries** from the owner's picks, claims tables, UEIs confirmed,
  left `draft: true`.

**Vindor** (branch `open-alternatives`):

- `T465` **V1: reads alternatives.json.** Shape and decoder in `vindor_core/api/`, daily fetch,
  `GET /api/alternatives` joining live awards by UEI, contract test in `api_test.gleam`.
- `T469` **V2: the page.** Find-group link, list and entry views with a Live contracts panel,
  browser-check step.
- `T470` **V3: Follow and Team up** as `io.vindor.alternatives.follow` records (`intent`
  "follow" or "team"). Followers are told, in the app, about a new cited event on an entry and
  about one of its company's awards entering its rebid window (built under `T340`: a daily
  "news" step, `GET /api/alternatives/news`, a "New on what you follow" panel above the list).
  Email waits: Vindor holds no member's address, and sending needs a Resend key.

## How we know it works

**WCBT:**

- `npm run build` and `tests/schema.sh` pass.
- A fixture with an uncited event fails the build.
- Each seed entry's claims table checks every quote against the fetched text.

**Vindor:**

- `make test` and `make browser-check` pass, with a new step for this page at desktop and phone
  width.
- A seed entry's incumbent shows its real contracts and the next rebid date.

Nothing goes live without the owner: no `draft: false` and no push to a branch Railway deploys
from without an explicit yes.
