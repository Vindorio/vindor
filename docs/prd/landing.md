# vindor.io opens on an overview page

Status: `T485` shipped — merged to `main` (commit `773c490`) and deployed, tests and browser check
(41 steps) passing. This document is now being revised by `T496` for a new homepage design, built
on the atproto.com structure (hero, live band, feature grid) rather than the old portal's layout
· Roadmap: `docs/roadmap.md`

## Why

vindor.io/ opens straight into Matches for a sample business. A first-time visitor sees cards
with no word on what Vindor is, where the data comes from or why to come back. The old Rails
portal (`~/github/vindor/portal`, `app/frontend/pages/Landing.tsx`) had a landing page that did
this well. This brings it back, rewritten for what Vindor does now.

## Decisions (owner, 2026-12-24)

1. `/` is an overview page. Matches moves to `/matches`.
2. A signed-in visitor who opens `/` is sent to `/matches` (303).
3. The page is full width, with its own top bar and footer. The app sidebar starts at `/matches`.
4. The showcase is a real notice from today's file, not a demo.

## What the page may say

The public copy runs read-only (`VINDOR_READONLY=1`). The page describes that copy, not a copy
on your own computer:

- Jev is not asked on the public copy. Matches there are the ones already scored. Don't show
  "Jev live".
- Pursuits and the daily alert run on your own copy only. No alert email has gone to a member.
  The page mentions them in one line, as things your own copy does.
- Sign-in is off on vindor.io today (`config.signin`: read-only and no `VINDOR_OAUTH_URL`).
  The account buttons render only when `ctx.atproto` is `Some`. Otherwise the page shows the
  fallback buttons and the line "Company accounts open on vindor.io soon."
- No price, rate, trial or dollar figure, anywhere. The showcase shows no award amount.

## Decisions (owner, 2026-12-26)

1. This design replaces `/` outright. T485's page (hero + three-point list + six single-column
   bands) is superseded, not kept alongside the new one.
2. The feature grid links only to pages that already exist: `/matches`, `/find`, `/docs`,
   `/docs/tests`, the in-page account section (`#account`), and the Vindor repo on GitHub. No new
   docs system is built for this page.
3. Stats is dropped from this page entirely — out of the top bar, the feature grid and the FAQ.
   It keeps working everywhere else in the app (`/stats` is untouched).
4. The visual style borrows atproto.com's structure — hero band, a live stats band, a feature
   grid, an account/identity section, FAQ — not its skin. Colors, type and components stay
   Vindor's own ui_system look (square corners, the existing token set); nothing is copied from
   Bluesky's navy/yellow palette or its dotted-globe graphic.
5. "The People Can Work for the People" (an essay kept outside this repo) is background for this
   page's tone and framing only. It is not being finished or published as part of this work.
6. The repo (`https://github.com/Vindorio/vindor`) is public as of this revision (verified
   2026-12-26: a signed-out request to it returns 200), so the old gate on linking it or
   answering "Is it open source?" no longer applies — both are back on the page.

## Page

Headings are sentence case. Eyebrows are mono uppercase. Copy below is final; the builder
copies it as written. The page is built by `vindor-server/src/vindor/web/landing.gleam`.

### Top bar

Brand "Vindor" (links to `/`) · Docs (`/docs`) · Matches (`/matches`) · Finder (`/find`) ·
then, when sign-in is on: **Sign in** (link to `/oauth/login?return_to=/matches`)
and the button **Create your company's account**.

### 1. Hero

Eyebrow: `VINDOR · OPEN SOURCE · ON AT PROTOCOL`

H1: **The people can work for the people.**

Subhead: SAM.gov tells you a contract exists. Vindor tells you whether to bid, team up or pass,
and names the partner. Your company's record stays in an account you own.

Buttons: **Read the docs** (`/docs`) · **See today's matches** (`/matches`).

### 2. Live band

`<N> open federal contracts   <N> partners   06:15 new file every morning, New York time`

`N` comes from `db.open_contracts(conn, today)` and `db.count(conn, "partners")`, with
thousands separators. If the count of open contracts is 0, the band reads "The first file of
the day is loading." and leaves the numbers out.

### 3. Feature grid

H2: **Start here**

Six cards in a two-column grid, each an icon, a title and a one-liner, linking out:

1. **Matches** (`/matches`): prime, team or pass for each notice, with the partner to bring.
2. **First-timer finder** (`/find`): notices a business with no federal awards can still win,
   and what to check first.
3. **How a match is decided** (`/docs`): five questions, one rank, and the places it can
   mislead you.
4. **Test cases** (`/docs/tests`): every test Jev is checked against, including the ones it
   gets wrong.
5. **Your company's account** (`#account`, the in-page account section): your profile and bid
   records, in an account you own.
6. **The code** (`https://github.com/Vindorio/vindor`): Apache-2.0. Run it on your computer,
   change it, or fork it.

Every link is to a page that already exists today — nothing here depends on a new docs system
being built. Line under the grid: "Pursuits and the daily alert run on your own copy of
Vindor."

### 4. One notice, in full

Eyebrow: `TODAY'S FILE`

H2: **One notice, in full**

Line: "This is the top notice for a first-time bidder in today's SAM.gov file, not a
screenshot."

A card with: title (links to `/notices/<id>`), agency, response deadline and days left,
set-aside, NAICS code and title, the finder's reasons (at most three) and cautions (at most
two). Button: **Read the whole notice** (`/notices/<id>`).

Source: the first result of `finder.find` with no words and no codes. If there is none, the
section is left out.

### 5. Your company's account

Section id: `account` (the feature grid links to it directly).

Eyebrow: `AT PROTOCOL`

H2: **Your company's account, not ours**

Body: Vindor builds its own product and decides how it works, so it can change fast. What it
builds on stays open. When you sign up, Vindor makes your company an account on the AT Protocol
network, the same open network Bluesky runs on. Your profile and your bid records live in that
account. Vindor is one app that reads them; any other app can read them too.

So you don't have to trust Vindor to stay good. If it stops working for you, move your account
to another server and take your record with you. The code is open source too: anyone can run
their own copy or change it.

A three-row table:

| | |
|---|---|
| **Handle** | Your company's name on the network, like `acme.vindor.io`. You can change it. |
| **Account ID** | Permanent. It stays the same if you change your handle or move servers. |
| **UEI** | SAM.gov's ID for your business. It is saved in your account as a record. It is not your account ID. |

Then: sign-in on shows the **Create your company's account** button; sign-in off shows "Company
accounts open on vindor.io soon."

Links: **How the accounts work** (`https://github.com/Vindorio/rookery`) · **Why we built it
this way** (`https://gudetimes.com/blog/we-couldve-built-that`) · **Read the code**
(`https://github.com/Vindorio/vindor`).

### 6. FAQ

H2: **Questions**

1. **How is this different from a SAM.gov saved search?** A saved search sends you every
   notice with the right words. Vindor reads each one against your business and says whether
   to bid, team or pass, and with whom.
2. **Does it show notices before the RFP?** Yes. Sources sought, pre-solicitations and special
   notices sit next to the solicitations, so you can answer an agency while it is still
   describing its problem.
3. **Who is it for?** Businesses of one to twenty people, including ones that have never won a
   federal contract. Vindor does the reading, so you can spend your time on the bids worth
   writing.
4. **Where does the data come from?** SAM.gov's public contract file and USAspending's award
   data, both published by the federal government. Vindor pulls them every morning at 06:15 New
   York time, and a notice past its deadline drops out the same day. The search vectors are
   published (`/vectors/notice.jsonl`) too, so anyone can rebuild the search.
5. **Is my account ID my UEI?** No. Your UEI is SAM.gov's ID for your business. Your account
   ID belongs to your account on the AT Protocol network. Vindor saves your UEI in the account
   as a record.
6. **Can I take my records somewhere else?** Yes. They live in your account, not in Vindor's
   database. Any AT Protocol app can read them, and you can move the account to another
   server.
7. **Is it open source?** Yes, under Apache-2.0. The code is on GitHub
   (`https://github.com/Vindorio/vindor`), and the docs (`/docs`) say how to run it on your
   computer.
8. **What does it cost to look?** Nothing. Matches, the finder and search are open to anyone,
   signed in or not.

Stats is not mentioned here (dropped per the 2026-12-26 decisions above).

### 7. Footer

"Contract data from SAM.gov and USAspending." · Docs (`/docs`) · Code
(`https://github.com/Vindorio/vindor`) · Rookery (`https://github.com/Vindorio/rookery`) ·
Sitemap (`/sitemap.xml`).

## Build

**Server.** `vindor-server/src/vindor/web/landing.gleam` builds the page as a string, in the
style of `finder/pages.gleam` (`layout`, `esc`), with its own layout: title "Vindor: federal
contracts you can win, and the partners to win them with", a meta description (the subhead),
`og:title`, `og:description`, `og:url`, `og:type=website`, and a canonical link to the site
root. `web/router.gleam` sends `GET /` there, before the catch-all, through `arrivals` so a
`?from=` visit is still counted. A signed-in visitor gets a 303 to `/matches`.

**Icons.** The six feature-grid icons are inlined from ui_system's icon set
(`vindor-web/vendor/ui_system/src/ui_system/icon.gleam`: `target`, `check_circled`, `reader`,
`checkbox`, `id_card`, `code`) as raw SVG path strings, since the server page has no Lustre
runtime to render them through.

**Look.** ui_system tokens, square corners. The structure borrows atproto.com's shape — hero,
live stats band, feature grid, account/identity section, FAQ — but the skin stays Vindor's own:
no navy/yellow palette, no globe graphic.

## Steps (`T485`)

| tsk step | Work | Points |
|---|---|---|
| 7 | This PRD, with the final copy | 2 |
| c | Server landing page, redirect, showcase, CSS, sitemap | 5 |
| 1 | Matches moves to `/matches`: route, link sweep, old-path redirects | 3 |
| 6 | `make browser-check` landing step, step counts, roadmap and status | 3 |
