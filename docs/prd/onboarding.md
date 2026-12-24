# Sign-up starts with your own account

Status: being built on branch `t484-onboarding` (started 2026-12-23; M1 and M2 built, browser check next) · Epic: `T484` · Rookery's
records: `~/github/_gleam/rookery/docs/prd/bid-records.md` · Roadmap: `docs/roadmap.md`

## Why

Rookery 0.3 stores the parts of a bid as AT Protocol records (`io.vindor.bid.*`), but nothing in
Vindor shows them. A visitor sees Matches for a sample business, and "Create account" is a
small button in the sign-in box. When someone signs up, rookery makes them a `did:plc`, sends
them straight back, and never tells them they now own an account on the open network.

After this epic, a new member:

- creates their company's account first;
- sees what they got (a handle and a permanent account ID);
- learns that the account ID is not their UEI;
- adds their company's basics as a record they own.

The rest of the bid (past performance, key people, certifications, the package) comes later,
one piece at a time.

## What we borrow

From Tangled (tangled.org quick start and "Why AT Protocol"), and from the atproto Identity,
Data repos and Statusphere guides:

1. **Say "account", not "DID", up front.** Tangled says "Tangled accounts are AT Protocol
   accounts… it works in any other atproto application too". It never shows a new user the DID.
   We show the DID once, on the welcome card, as "Account ID".
2. **The handle is a name; the DID is the ID that never changes.** The handle is the ID a
   person reads. The DID is the stable one, and it holds the key and the server address.
3. **One short, optional setup after the first sign-in.** That is two screens, and each one has
   a Skip.
4. **Show the record you just saved, with its address.** After the company is saved, the page
   shows `at://<handle>/io.vindor.bid.company/self`.
5. **Already have an account? Sign in; there is nothing to link.** Rookery only accepts its
   own accounts today (`T378`), so the page says "sign in" and nothing more.

## Words on every screen

| Thing | What we call it | The one line we say |
|---|---|---|
| `acme.vindor.io` | Handle | Your company's name on the network. You can change it. |
| `did:plc:…` | Account ID | Permanent. It stays the same if you change your handle or move servers. |
| UEI | UEI | SAM.gov's ID for your business. It is saved in your account as a record. It is not your account ID. |

## The path

1. **vindor.io, signed out.** One line above the sign-in box: "Your company gets its own
   account on the open network. You own it; Vindor is one app that uses it." The main button
   is **Create your company's account**. Sign in is the second button.
2. **Rookery's create form.** It has three fields (email, handle, password), as today. Its
   notes: "This account works in any AT Protocol app" and "Your handle is your name on the
   network… You can change it later; your account ID stays the same." Rookery 0.3.1.
3. **Rookery's consent page.** Scopes with the same actions in one namespace read as one line:
   "Create, change and delete your company, past performance, … records (io.vindor.bid)".
   Rookery 0.3.1.
4. **`/welcome`**, shown on the first sign-in only. It has:
   - the heading "Your account is ready";
   - the handle, and the account ID with a Copy button;
   - a box headed "This is not your UEI";
   - **Next: add your company** and "Skip for now".
5. **`/welcome/company`.** Legal name is the only required field; UEI, CAGE, NAICS codes and
   website are optional.
   - Save writes `io.vindor.bid.company/self` and shows the receipt line.
   - It also fills empty fields in the working profile, so Matches uses them at once.
   - It does not publish the teaming profile.

A link to an outside account viewer (pdsls.dev) appears only when `VINDOR_PUBLIC_ACCOUNTS=1`.
A local rookery uses its in-process PLC stand-in, so its DIDs don't resolve anywhere else.

## Steps

| # | Step | Points |
|---|---|---|
| 1 | This PRD | 2 |
| 2 | Rookery 0.3.1: create-form wording, one consent line per namespace | 2 |
| 3 | M1: front-door copy, bid scope, first sign-in to `/welcome`, the welcome card | 5 |
| 4 | M2: UEI check (pure, in vindor-core), `GET`/`POST /api/company`, `/welcome/company` | 5 |
| 5 | `make browser-check` walks sign-up → welcome → company; roadmap and status | 3 |

## Rules

- The OAuth scope adds the six bid record types by full name (`io.vindor.bid.company` and so
  on). Rookery, like the atproto permission spec, accepts only full names or a bare `*`, not
  `io.vindor.bid.*`. The reader's Jetstream filter doesn't add them, because the reader has no
  table for bid records.
- A session that signed in before the scope changed is asked to sign in again. It doesn't get
  an error.
- No price, rate or cost fields (`docs/roadmap.md`). Rookery's lexicons have none.
- Nothing is pushed or deployed without the owner's yes. vindor.io deploys from `main`.

## After this

These are separate epics, and the owner puts them on deck.

1. **Your records** (`/account`): counts for company, past performance, key people and
   certifications, with one sentence and an Add button for each empty one.
2. **Get ready to bid** from a notice: the solicitation and package, with `checkBid` shown as a
   checklist.
3. **Rookery 0.4:**
   - teaming partners in a package, which item 2 needs;
   - amendment acknowledgments;
   - SAM expiry and size;
   - commitment letters;
   - more certification kinds.
