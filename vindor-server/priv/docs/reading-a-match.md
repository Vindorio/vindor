title: Reading a match
description: How Vindor decides a match, the five questions it asks, and where an answer can mislead you.
status: live
---
A match is Vindor's answer to one question: given your business, should you bid on this notice
as prime, team up with a partner, or pass. Here is how that answer is reached, and the places
it is easy to misread.

## How a match is decided

1. **Vector search narrows the field.** Your description is compared with every open contract,
   and the closest 12 go on. A matching NAICS code gives a small boost.
2. **Vector search picks partners.** For each of those 12 contracts, the 4 partners closest to
   the notice become candidates.
3. **Jev answers five questions** about your business, the notice, and those candidate
   partners, in one request per contract:

   | Question | What it answers |
   |---|---|
   | Fit | How well the work matches what you do, as one of four levels |
   | Eligible | The probability you may bid as prime under the set-aside |
   | Capacity | Whether you could deliver it alone, as one of three levels |
   | Route | Bid as prime, team up, or pass |
   | Partner | Which candidate partner fills the gap, or none |

4. **Vindor sorts the results.** A rank is worked out from the three scored questions: fit
   counts for half, eligibility for 30%, and capacity for 20%. A route of "pass" is multiplied
   by 0.4, so a pass drops toward the bottom of the list.

Jev returns numbers, not prose, so a card shows the rubric level Jev thinks most likely (for
example, "the business does most of the work in the notice"), not a written reason. Every card
Jev decided also shows every number behind that decision, including the probability Jev gave
each possible answer, Jev's confidence, and whether the rank was a close call.

> **Live.** On vindor.io, your business description is kept in your own browser, not on the
> server. Jev is not answering on vindor.io now, so the rules decide every card there and the
> page says "Jev off: rules". When Jev is on, it answers up to a daily limit, then rules
> decide until the next day. A card the rules decided is marked **Rules, not Jev**.

## Without a key, or past the daily limit

The same five answers can come from simple rules instead of Jev: a NAICS overlap, a set-aside
table, and whether this looks like your first federal contract. Cards decided this way say
**Rules, not Jev**, and the page says "Jev off: rules". The same thing happens to a single card
when a call to Jev fails. The rules are a stand-in, not a second opinion: they agree with the
expected answer on most, but not all, of Vindor's test cases. See [Test cases](/docs/tests) for
how often.

## Easy to misread

- **Jev says "team up" a lot.** Jev leans toward recommending a partner. Check the [test
  cases](/docs/tests) for how often Jev picked "bid as prime" when a person expected it. If the
  fit is strong and you can do the work alone, bidding as prime is still worth considering even
  when Jev suggests a partner.
- **A high rank isn't permission.** A business that cannot legally bid as prime under a
  set-aside can still rank high if the work fits what it does. The rank only sorts results; it
  never overrides the set-aside. Check the set-aside yourself.
- **Not mentioned isn't "not required".** Jev reads only the first 1,500 characters of a
  notice's text, and no attachments. If a requirement isn't mentioned on the card, it may still be in the notice or
  its attachments. Always read the full notice before you decide.
- **A close call isn't an answer.** When a card's two most likely answers are within 20 points
  of each other, the notice itself hasn't settled the question. Read it and decide for yourself.

## The yardstick

Every card Jev decided also says what the simple rules would have said ("the rules agree" or
"the rules would say pass"), so you can see where the two line up and where they don't. Vindor
also keeps a set of hand-written test cases: a made-up business paired with a real notice, with
the route a person would pick and why. [See every test case and why](/docs/tests) for how often
Jev's answer, and the rules' answer, matched what a person expected, broken down by route.
