# Notifications beyond the pursuit alert

Status: proposed 2026-12-25, not approved, not built. From a tour of the app against Tangled
(comment on `T340`, 2026-12-24): "know when something changes, on your own terms, not just a
pursuit's daily reminders." This page separates what `T340` built (the owner's own alert, on a
server timer, with stage-aware reminders) from what the tour asked for beyond it, so the owner
can pick which of the gaps below become epics.

No prices: no price, rate or subcontracting-limit fields or features (`CLAUDE.md`).

## What exists today

- The owner's daily alert email (`vindor/alerts/alert`): new matches worth a look, plus
  reminders for open (tracked) pursuits at 7 days and 2 days to deadline. Resend-gated; a dry
  run without a key. Built 2026-12-25 (`T340`): an opt-in step in the server's own daily
  refresh (`VINDOR_DAILY_ALERT=1`, never on a read-only copy — `make daily` still works by
  hand), and each reminder now names the pursuit's stage and the guide's next step, not just a
  day count.
- `T470`'s Follow on open-alternatives entries (`io.vindor.alternatives.follow` records) and
  the "New on what you follow" panel (`GET /api/alternatives/news`), filled by the refresh's
  `news` step. This is the one place the app already does "watch a thing, see news about it
  in the app."
- `/alert/preview`: one preview of the owner's own digest. No per-notice or per-company Watch.
  No in-app inbox. No email to members (plural) at all.

## What the tour asked for

A Subscribe/Watch control on any notice or company (not only tracked pursuits and
open-alternatives entries), an in-app inbox split into work and social, and batched email per
thread — the Tangled shapes are `feed.subscription`, a Watch/Subscribe button per item, and a
split inbox.

## Gaps, and what each needs before it can be built

1. **Amendment email on a tracked or watched notice.** Blocked: Vindor cannot tell an amended
   notice from a new one today. `data/notices.jsonl` keeps one flat snapshot per notice id, no
   amendment number, no previous id, no history. Fixing this is a pull-script and storage
   rework, written up in `docs/prd/notice-qa.md` (`T487`), which asks the owner whether that
   work happens before or after `T373` settles how notices are stored. This page doesn't
   repeat that decision; it just names it as the blocker for amendment email specifically.

2. **Watch a notice.** Needs a decision on where the watch lives. `T470`'s follows are public
   AT Protocol records — fine for following a public list entry, but a public watch on a
   government notice tells competitors what a business is bidding on. Options:
   - **A.** A public record, the `T470` pattern.
   - **B.** A private row on Vindor's own server, keyed by the member's DID.
   - **C.** Private by default, made public only when the member also wants to team up on it.
   Recommend B or C.

3. **Watch a company.** Needs "what counts as a change" pinned down first: a new award (needs
   the contract graph, `T373`), a new notice naming the company, or a change to its teaming
   profile. Until one of those is picked, there's nothing for a daily step to check.

4. **An in-app inbox.** One `notifications` table (member DID, kind, subject reference, title,
   created, read) that the daily steps fill — today's reminders, the alternatives news, and
   later amendments once gap 1 is unblocked. Work = notices, pursuits, deadlines; social =
   follows, team-ups, open-alternatives news. Open question: does this replace `T470`'s news
   panel, or sit beside it? Also: pursuits are local-only today (`README.md`, "Not done" —
   "pursuits, the alert and Jev stay with a copy on your own computer"), so the "work" half of
   an inbox on the public copy also waits on pursuits going hosted (pursuit epic 5).

5. **Email to members, batched per thread or per day.** Blocked on how Vindor gets a member's
   address at all (rookery holds it at sign-up; whether an OAuth scope can expose it to Vindor
   hasn't been checked), a Resend key for member-facing send, and unsubscribe handling (there
   is already `vindor/web/unsubscribe` for the old outreach sender's links, which would need
   to cover this too).

6. **Stage-specific timing (optional).** For example, a 14-day "decide whether to pursue"
   nudge while a pursuit is still at Tracking. This needs a new `reminded_*` column per stage
   and wasn't added in `T340` so the existing 7-day/2-day behaviour didn't change under this
   PRD's own scope. Worth doing once gap 2 is settled, since a per-notice watch would want the
   same kind of timing.

## Decisions for the owner

1. Amendment history before or after `T373` (already asked in `notice-qa.md`; repeated here
   because it blocks gap 1).
2. Are notice and company watches public AT Protocol records or private rows on Vindor (gap 2
   and 3)?
3. Is an in-app inbox in scope, and does it replace or sit beside `T470`'s news panel (gap 4)?
4. How are members' email addresses obtained, and is a batched member email worth building
   before pursuits go hosted (gap 5)?
5. Is stage-specific reminder timing worth adding now or later (gap 6)?

## If approved: suggested epics, in order

1. Notice history (with `docs/prd/notice-qa.md`'s amendment-diff piece).
2. Watch a notice (private), folded into an in-app inbox that absorbs `T470`'s news panel.
3. Amendment email, once 1 and 2 exist.
4. Email to members (batched), once addresses and a Resend key for member-facing send exist.
5. Watch a company, after `T373` gives the contract graph a "new award" signal to watch for.

Nothing here is built. The owner picks which gaps become epics, the way `notice-qa.md` was
picked up as `T487`.
