title: What Vindor is for
description: Why Vindor exists, what it does today, and where it is going.
status: mixed
---
Vindor finds the government contracts a small business can win, and the partners to win them
with. That is the part you can use today. The rest of this page is about why it exists and
where it is going.

## The problem

Government contracting is gatekept by certifications and paperwork. You register, you learn a
set of acronyms, you write proposals that describe work you have not been asked to prove you
can do. A lot of the businesses actually doing the work the government needs do not even know
they count as government contractors, because nothing about the process says "you could do
this." The mission is not "help small government contractors": you cannot pitch someone on a
thing they do not know they are.

Meanwhile the money pools with a handful of large firms that know how to work the paperwork,
whether or not they do the best work.

## The answer

Before an agency writes a solicitation, it often posts a **sources sought notice**: a public
description of a problem it has not yet decided how to buy a fix for. That is the opening.
Instead of answering with a proposal, show up with working software. Open source lets a group
of people start building the moment the notice is public, in the open, and publish something
real before the paperwork catches up.

## What Vindor does today

> **Live.** Describe your business on [Matches](/matches) and Vindor ranks the open notices it
> should go after, and says whether to bid alone, team up or pass. [Search](/search)
> and the [first-timer finder](/find) work the same public data without a profile. None of this
> needs an account.

## The front door

> **Planned.** The idea goes further than finding contracts. Vindor is meant to be the one
> front door: it holds the contract and the certifications that come with holding one, and
> routes the money to whoever actually built the thing, with every dollar's destination public.
> The cert becomes paperwork at one door, not a wall in front of every developer who wants to
> help. None of this is built. Today Vindor only helps you find and read notices; it holds no
> contracts and moves no money.

## Your record, in your own account

> **Being built.** Vindor is building company accounts on [rookery](https://github.com/Vindorio/rookery),
> its own AT Protocol account server. Your profile, and later your bid records, are meant to
> live in your own account, not in Vindor's database, published as records anyone can read.
> Sign-in is off on vindor.io while this is built, so you cannot create an account there yet.

**Why AT Protocol.** Your identity and work history should go with you, not stay locked in one
company's database. If Vindor's account server holds your record, moving to any other server on
the network should take your record along, in full, with nothing left behind.

**Easy to leave, by design.** This is the safeguard against Vindor becoming exactly the kind of
middleman it is trying to replace. A platform that controls the money and will not show you
anything is the same problem as the paperwork-gatekept contracting it is meant to fix. The
answer is not a promise to behave. It is a system where leaving is always possible: the code is
open source (Apache-2.0), so anyone can run their own copy or fork it, and your account and its
records are yours to move, not Vindor's to keep.

## The atproto parallel

This follows the same idea the [AT Protocol ethos](https://atproto.com/articles/atproto-ethos)
describes: a company can own how its own product works and still leave your data and identity
open and portable. Vindor decides how Vindor works. It does not get to decide what happens to
your business's record, because that record is not stored inside Vindor at all.
