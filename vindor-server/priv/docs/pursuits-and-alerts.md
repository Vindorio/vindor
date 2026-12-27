title: Pursuits and alerts
description: Tracking a notice through its stages, the checklist, and the daily email that tells you what to look at.
status: building
---
A pursuit is a notice you've decided to follow, from the day you start tracking it to the day
it's won, lost or passed on. The daily alert is the email that tells you when something new is
worth a look.

> **Being built.** The pursuit code and its API are built, but the pursuit pages and the Track
> button are hidden in the app for now, on vindor.io and on your own copy alike. The daily
> alert runs on your own copy; see [Your company account](/docs/your-company-account) for why
> accounts, and the features that depend on them, aren't open on vindor.io.

## Starting a pursuit

Pressing Track on a match card or a search result starts a pursuit for that notice. `/pursuits`
lists every pursuit you're tracking by stage, and `/pursuits/<id>` is the workspace for one.

## The stages

A pursuit moves through a fixed set of stages:

**Tracking → Pursuing → Bid ready → Submitted → Won or Lost**

**Passed** (deciding not to bid) is open from any stage before a bid goes in. Each stage can
step back once if you change your mind, a result can be taken back to Submitted, and a passed
notice can be picked up again later. Only these moves are allowed; the server refuses any
other change of stage.

## Your part

Three facts you fill in yourself, separate from anything Jev or the rules decided:

- **Your role**: whether you're the prime or a subcontractor.
- **Your partner**: your prime or teaming partner for this pursuit, and whether that
  partnership is secured.
- **Whether you held this work before.**

## The saved reading

When you start tracking a notice, the judgement Matches showed you at that moment is saved with
the pursuit: either Jev's answer, with the model's versioned name, or the rules' answer, with
the reason Jev wasn't asked. That reading is kept exactly as it was, so you can compare it with
the award result later. Saving it doesn't move the pursuit to a new stage.

## The checklist

A pursuit's workspace shows a checklist and a next step for its current stage, built from seven
narrow questions about the notice:

| What it checks | What it tells you to do |
|---|---|
| A site visit, walkthrough or pre-bid conference | Go to it |
| A bid, performance or payment bond | Line up a surety |
| A date by which questions must be sent | Send your questions before that date |
| A license, registration or certification beyond SAM.gov | Check you hold it |
| A facility or personnel security clearance | Confirm you can meet it |
| Past performance or references | Line up the examples you'd cite |
| Resumes or qualifications for key personnel | Pick your people and gather their resumes |

Each item is answered "likely asked for", "check the notice", or left off the checklist
entirely. Until you press **Ask Jev about the notice**, simple rules read the notice and answer
these seven questions, and nothing is written or spent. Pressing it sends one request to Jev
(the rules answer instead when there's no key). Tick items off the checklist as you go.

## History

Every stage move, change to your facts, note, reading, Jev or rules answer, and checklist tick
is kept with its time, so a pursuit's whole history can be replayed. The checklist you see is
folded from that history, and you can look at the checklist as it stood after any earlier event.

**Stopping a pursuit.** You can stop tracking a pursuit only while it's still at Tracking.
After that, Passed is the way out, and the history is kept either way.

## The daily alert

> **Being built.** The daily alert runs on your own copy, by hand (`make alert`, or `make daily`
> for the pull, ingest and alert together). It has not been turned on for the public site: no
> real alert email has gone out yet, because sending one needs a mail key that isn't set there.
> On your own copy, setting `VINDOR_DAILY_ALERT=1` makes the server run the alert itself as
> part of its own daily refresh, instead of running `make alert` by hand.

Each day, the alert:

1. Downloads SAM.gov's public notice list and brings the database in line with it: new
   notices get noted, changed ones are re-read, closed ones are closed.
2. Takes the open notices first seen since the last alert and never emailed, keeps the 40
   closest to your profile by vector search, and has Jev judge those the same way Matches
   does.
3. Emails the ones that aren't a pass and rank high enough, the best 10. If there's nothing to
   say, no email goes out.

A notice is only ever recorded as sent after the mail provider accepts it, so nothing goes out
twice, and a failed send is tried again the next day.

**Reminders.** Each tracked notice whose bid hasn't gone in yet (Tracking, Pursuing, or Bid
ready) is listed in the alert email once it's 7 days from its deadline, and again at 2 days,
each only once — once pursuits are visible.

### Notifications beyond the daily alert

> **Planned.** Nothing here is built yet.

Watching a notice or company you haven't started tracking, an in-app inbox, and email to other
members are all proposed, not built.
