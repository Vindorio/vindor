title: Teaming up
description: Why and how businesses team up on Vindor: partners on a match card, going for a notice, and the partner search.
status: mixed
---
A contract is often too big, or asks for a certification you don't hold, for one business to
bid alone. Vindor helps you find a partner for those cases, three different ways.

## Why team up

Jev, or the simple rules, suggest teaming up for one of a few reasons:

- **Capacity.** The work is bigger than your business can deliver alone.
- **Certifications.** The notice's set-aside needs a certification (8(a), WOSB, EDWOSB,
  SDVOSB, VOSB, HUBZone, Indian-owned) you don't hold, so you can't lead the bid as prime, but a
  partner who holds it can.
- **Past performance.** Pairing with a business that has already delivered this kind of work
  can make a bid stronger, even when you could technically do the work alone.

## Partners on a match card

> **Being built.** On vindor.io, no partner is suggested yet: the public site leaves out the
> sample businesses, and no member has signed up. On a copy you run yourself, 12 sample
> businesses stand in (see [Your company account](/docs/your-company-account)).

For each notice Vindor matches you with, it also looks at the 4 partners closest to that notice
by vector search. When Jev's answer is to team up, it picks the one of those 4 that best fills
the gap, or says none is needed. The card shows which partner Jev picked and why.

## "I'm going for this"

> **Being built.** Posting "I'm going for this" needs a signed-in member and a published
> profile. Sign-in is off on vindor.io today; see [Your company account](/docs/your-company-account)
> for why.

Once accounts are turned on, a signed-in member can say "I'm going for this" on any notice.
That post is a public record in the member's own AT Protocol repository, not something stored
only inside Vindor, and it shows up at once on that notice's page for anyone to see, signed in
or not. Taking it down deletes the record from the member's own repository, and it disappears
from Vindor too.

A notice's public page (`/notices/<id>`) lists everyone who has said they are going for it, so
a business that is still deciding whether to bid can see, before they commit, who else is
already circling the same notice and consider reaching out to team up instead of competing.

## Members as partners

> **Being built.** Matching and the partner search choose among real members once there are
> any. Until then, they use 12 made-up sample businesses, which the public site leaves out
> entirely.

Once a business signs in, publishes a profile, and that profile is folded into Vindor's teaming
board, it is treated exactly like one of the sample partners: it can be suggested on a match
card, found in partner search, and listed as going for a notice. A member's profile is a public
record in their own repository (an `io.vindor.teaming.profile`), so Vindor never holds the only
copy of it.

## Partner search

> **Live.** As an API only: there is no page for it yet, and with no members on vindor.io it
> answers with an empty list there.

`GET /xrpc/io.vindor.teaming.searchPartners` answers "who is worth teaming with for this", best
first, with a reason for each ("posted on this notice", "same NAICS code", "works in Texas").
It takes a notice (which fills in the industry and state for you), a NAICS code, states,
certifications, the role you're looking to fill, and plain words, and returns up to `limit`
results. It takes GET only, answers from any site (it sends
`access-control-allow-origin: *`), and never includes a price, a rate, or a dollar figure.

A `primes` list is in every answer and stays empty until public subaward data is loaded, which
would let the search also suggest primes that are known to subcontract work like this out.

## Related queries

`GET /xrpc/io.vindor.teaming.getNotice?notice=<id>` returns one notice and the addresses of the
posts and teams recorded against it. Both queries, and the record types behind them, are
described under `lexicons/io/vindor/` in the repository.
