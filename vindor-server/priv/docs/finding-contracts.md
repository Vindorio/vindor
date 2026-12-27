title: Finding contracts
description: The three ways to find government contracts on Vindor, and how to read a notice.
status: live
---
Vindor gives you three ways into the open federal contracts a small business can go after:
Matches, built around your business; Search, built around whatever words you type; and the
first-timer finder, built for a business that has never held a federal contract.

## Matches

[Matches](/matches) starts from a description of your business, not a search term. You write a
plain description of what you do, Vindor finds the closest open notices by vector search, and
Jev (or, when Jev is off, simple rules) decides for each one whether you should bid as prime,
team up with a partner, or pass. See [Reading a match](/docs/reading-a-match) for how that
decision is made.

Matches suits you once you have a description worth matching against: an established business,
or a first-timer who has already written a few sentences about what they do.

## Search

[Search](/search) is a plain box over a vector search that runs on Vindor's own server, with
no outside service. Type any
words, or a NAICS code, and it returns the notices closest in meaning. Search does not need a
business description and does not score anything as prime, team or pass: it is for looking
something up, not for deciding what to do about it.

## The first-timer finder

[The finder](/find) answers a narrower question: which open notices does a company with no
federal track record have a real shot at, and why. It needs no sign-in and no saved profile.
You type what your company does, or give NAICS codes directly, and it scores every open,
actionable notice with reasons stated in plain words and cautions about what could get in the
way.

- **Certifications vs. set-asides.** The finder takes the certifications you hold (small
  business, 8(a), WOSB, EDWOSB, SDVOSB, VOSB, HUBZone, Indian-owned, SDB) and compares them
  with each notice's set-aside. A notice with no set-aside decided yet, still at the sources
  sought stage, is flagged as a chance for a small business's answer to help get the work
  reserved for one.
- **Reasons and cautions.** Every point the finder gives or takes away comes with a sentence
  that says what the notice itself says: a title that matches your words, a set-aside you
  qualify for, a deadline that is close. Reasons never predict who will win, and nothing on
  the finder is about what an award is worth.
- **Needing a partner.** When a set-aside needs a certification you don't hold, the finder
  says so and lists which certification a partner would need to lead the bid instead of you.

## Notice stages

Every notice on Vindor is one of four kinds, and only the first three are something you can
still act on:

1. **Sources sought.** The agency is asking who could do this work. No set-aside has been
   decided. This is the easiest stage for a small business to matter: an agency often reserves
   the work for small business only after small businesses answer here. Answering early, before
   the agency has decided anything, is how a first-timer gets noticed.
2. **Presolicitation.** The agency is still planning, but the shape of the work is firmer than
   at sources sought.
3. **Solicitation** (including a combined synopsis/solicitation). Offers are being accepted
   now. This is the only stage where you can submit a bid.
4. **Award.** The work has already been given to someone. Award notices show up next to open
   ones on a notice's page, under who has won work like it, with no dollar amounts.

Stages 1 through 3 are what the finder, Matches and Search score. Award notices show on a
notice page, as names and dates only.

## Reading a notice page

A notice's own page (`/notices/<id>`) shows:

- when it closes, and who can bid under its set-aside;
- why a first-timer has a shot at it, and what to watch, when the finder has scored it;
- the members who have said they are going for it (none yet on vindor.io, where sign-in is
  off; see [Teaming up](/docs/teaming-up));
- who has won work like it before: names and dates from SAM.gov's award notices, never an
  amount or a street address;
- what you need to bid, read from the set-aside.

The notice's own text is linked from the page. Vindor points you to it; it never replaces it.

## Reading a set-aside in plain words

A set-aside limits who may bid as prime. Vindor reads the SAM.gov code and says what it means:

- **No set-aside.** Open to a company of any size.
- **A small business set-aside**, or one for a certification you hold (8(a), WOSB, EDWOSB,
  SDVOSB, VOSB, HUBZone, Indian-owned). You are eligible to prime it.
- **A set-aside for a certification you don't hold.** You are not eligible to prime it, but you
  can still team up with a partner who holds it.
- **A sole-source code.** The agency already intends to buy from one company it has chosen.
  This is not a competition a newcomer, or anyone else, can enter.

An industry's open notices that are reserved for small business, and not promised to one
company, are also listed by NAICS code at `/trades/<naics>`.
