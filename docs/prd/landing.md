# vindor.io opens on an overview page

Status: built on branch `t485-landing` 2026-12-24; tests and browser check (41 steps) pass; not merged or deployed yet · Epic: `T485` · Roadmap:
`docs/roadmap.md`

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
- No GitHub link to Vindor and no "Is it open source?" answer until `Vindorio/vindor-gleam` is
  public. Rookery's repo is public and may be linked.

## Page

Headings are sentence case. Eyebrows are mono uppercase. Copy below is final; the builder
copies it as written.

### Top bar

Brand "Vindor" (links to `/`) · Matches (`/matches`) · Finder (`/find`) · Stats (`/stats`) ·
then, when sign-in is on: **Sign in** (link to `/oauth/login?return_to=/matches`)
and the button **Create your company's account**.

### 1. Hero

Eyebrow: `FEDERAL CONTRACTS FOR SMALL BUSINESSES`

H1: **SAM.gov tells you a contract exists. Vindor tells you whether to bid, team up or pass.**

Subhead: Vindor reads every open federal notice against your business, says whether you could
win it alone or with a partner, and names the partner.

Three points:
- **Find it early.** Sources-sought notices show up before the solicitation does. Vindor keeps
  them with the rest.
- **Bring the right partner.** When you can't do it alone, Vindor shows who has the
  certifications and the past work to team with.
- **Own your records.** Your company profile lives in an account your company owns, on the
  open AT Protocol network.

Buttons, sign-in on: **Create your company's account** (GET `/oauth/login`, `prompt=create`,
`return_to=/welcome`) · **See today's matches** (`/matches`).

Buttons, sign-in off: **See today's matches** (`/matches`) · **Find contracts you can win**
(`/find`). Under them: "Company accounts open on vindor.io soon."

### 2. Live band

`<N> open federal contracts · <N> partners · updated every morning at 06:15 New York time`

`N` comes from `db.open_contracts(conn, today)` and `db.count(conn, "partners")`, with
thousands separators. If the count of open contracts is 0, the band reads "The first file of
the day is loading." and leaves the numbers out.

### 3. One notice, in full

Eyebrow: `TODAY'S FILE`

H2: **One notice, in full**

Line: "This is the top notice for a first-time bidder in today's SAM.gov file, not a
screenshot."

A card with: title (links to `/notices/<id>`), agency, response deadline and days left,
set-aside, NAICS code and title, the finder's reasons (at most three) and cautions (at most
two). Button: **Read the whole notice** (`/notices/<id>`).

Source: the first result of `finder.find` with no words and no codes. If there is none, the
section is left out.

### 4. How it works

H2: **From notice to decision**

Three cards:
1. **Matches.** Each match says prime, team or pass, and why: how well the work fits, whether
   you are eligible, whether you have the capacity.
2. **Before the RFP.** Sources sought, pre-solicitations and special notices, next to the
   solicitations, so you can answer early.
3. **First-timers.** The finder ranks notices a business with no federal awards can still
   win, and says what to check before you bid.

### 5. Your company's account

Eyebrow: `AT PROTOCOL`

H2: **Your company's account, not ours**

Body: When you sign up, Vindor makes your company an account on the AT Protocol network, the
same open network Bluesky runs on. Your profile and your bid records live in that account.
Vindor is one app that reads them; you can take them to any other.

A three-row table (the T484 wording):

| | |
|---|---|
| **Handle** | Your company's name on the network, like `acme.vindor.io`. You can change it. |
| **Account ID** | Permanent. It stays the same if you change your handle or move servers. |
| **UEI** | SAM.gov's ID for your business. It is saved in your account as a record. It is not your account ID. |

Links: **How the accounts work** (`https://github.com/Vindorio/rookery`) · **Why we built it
this way** (`https://gudetimes.com/blog/we-couldve-built-that`).

### 6. How a match is decided

H2: **How a match is decided**

Body: Vindor finds the twelve contracts closest to your business, then four candidate partners
for each. Jev, a model that answers typed questions with a probability, answers five about
each pair: does the work fit, are you eligible, do you have the capacity, should you go as
prime, team or pass, and is this the right partner. The rank is half fit, three tenths
eligibility and one fifth capacity, and a pass counts for less than half. Every card shows the
answers it was built from.

### 7. Open data

H2: **Built on public data**

Four items:
- **SAM.gov contract opportunities**, from the public daily file.
- **USAspending awards**, for who has won work like it.
- **Stats** built from TxDOT and USAspending, where every number has its formula printed and
  every source is checked (`/stats/review`).
- **Published vectors** (`/vectors/notice.jsonl`), so anyone can rebuild the search.

Sub-head: **When the data moves.** Every morning at 06:15 New York time Vindor pulls the new
file, reads it in and rebuilds Stats. A notice past its deadline drops out the same day.

### 8. What you get

H2: **What's on vindor.io**

Six cards, each a link:
1. **Matches** (`/matches`): prime, team or pass, with the partner.
2. **Search** (`/search`): every open notice, by words or NAICS code.
3. **First-timer finder** (`/find`): notices a new bidder can win, with reasons.
4. **Stats** (`/stats`): who wins what, with every formula shown.
5. **Open alternatives** (`/alternatives`): open-source tools agencies already pay for in
   other forms.
6. **Your account**: your profile on the open network. Link only when sign-in is on;
   otherwise the card says "Opening soon" and has no link.

Line under the grid: "Pursuits and the daily alert run on your own copy of Vindor."

The builder checks each path against the router; a card whose page does not exist is dropped,
not linked to a 404.

### 9. Built for small shops

H2: **Built for the shops doing the work**

Body: Vindor is for businesses of one to twenty people, including ones that have never won a
federal contract. It does the reading, so you can spend your time on the bids worth writing.

### 10. FAQ

H2: **Questions**

1. **How is this different from a SAM.gov saved search?** A saved search sends you every
   notice with the right words. Vindor reads each one against your business and says whether
   to bid, team or pass, and with whom.
2. **Where does the data come from?** SAM.gov's public contract file and USAspending's award
   data, both published by the federal government. Vindor refreshes them every morning.
3. **Is my account ID my UEI?** No. Your UEI is SAM.gov's ID for your business. Your account
   ID belongs to your account on the AT Protocol network. Vindor saves your UEI in the account
   as a record.
4. **Can I take my records somewhere else?** Yes. They live in your account, not in Vindor's
   database. Any AT Protocol app can read them, and you can move the account to another
   server.
5. **What does it cost to look?** Nothing. Matches, search, the finder and Stats are open to
   anyone, signed in or not.

(Add "Is it open source?" when the repo is public.)

### 11. Footer

"Contract data from SAM.gov and USAspending." · Rookery (`https://github.com/Vindorio/rookery`)
· Stats (`/stats`) · Sitemap (`/sitemap.xml`).

## Build

**Server.** `vindor-server/src/vindor/web/landing.gleam` builds the page as a string, in the
style of `finder/pages.gleam` (`layout`, `esc`), with its own layout: title "Vindor: federal
contracts you can win, and the partners to win them with", a meta description (the subhead),
`og:title`, `og:description`, `og:url`, `og:type=website`, and a canonical link to the site
root. `web/router.gleam` sends `GET /` there, before the catch-all, through `arrivals` so a
`?from=` visit is still counted. A signed-in visitor gets a 303 to `/matches`.

**Matches moves.** The page app parses `/` as a `Home` route that loads the server page, and
`/matches` as Matches. Every link that meant "Matches" points to `/matches`. Old portal paths
(`/dashboard`, `/for-you`) go to `/matches`; `/about`, `/pricing`, `/signup` and `/join` go to
`/`. The sign-in `return_to` default becomes `/matches`. `/` joins the sitemap.

**Look.** ui_system tokens, square corners. A soft gradient behind the hero, bands that
alternate their background, a 3-up and a 6-up grid, one column at phone width, no sideways
scroll.

## Steps (`T485`)

| tsk step | Work | Points |
|---|---|---|
| 7 | This PRD, with the final copy | 2 |
| c | Server landing page, redirect, showcase, CSS, sitemap | 5 |
| 1 | Matches moves to `/matches`: route, link sweep, old-path redirects | 3 |
| 6 | `make browser-check` landing step, step counts, roadmap and status | 3 |
