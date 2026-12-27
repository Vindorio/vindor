title: Your company account
description: What a Vindor account is, the AT Protocol behind it, and why sign-in isn't open on vindor.io yet.
status: building
---
Vindor accounts are not a login on Vindor's own database. They are AT Protocol accounts, the
same kind of account Bluesky uses, hosted by Vindor's own account server, rookery. You own the
account, not Vindor, which is why you can leave and take it with you.

> **Being built.** Sign-in is off on vindor.io today. This page describes how an account works
> once it is on: see "Why accounts aren't open yet" below.

## What the account is

When you create a Vindor account, rookery makes you a `did:plc` identity: a permanent,
portable ID that works with any AT Protocol app, not only Vindor. Rookery holds your repository
of records and signs you in with a password; Vindor itself never sees your password, only a
token from rookery.

## Words on the screen

| What you see | What it is |
|---|---|
| Handle | Your company's name on the network (for example `acme.vindor.io`). You can change it any time. |
| Account ID | Your `did:plc`, shown once with a copy button. It is permanent: it stays the same even if you change your handle or move to another server. |
| UEI | SAM.gov's ID for your business. It is saved as a record in your account, but it is not your account ID, and it is not the same thing. |

The account ID is shown as "Account ID", not "DID", because it is a detail most people never
need to think about again once they've seen it once.

## Your profile and bid records are yours

Once you have an account, you add your company's basics (legal name, and optionally UEI, CAGE
code, NAICS codes and a website) as a record you own: `io.vindor.bid.company`. Publishing your
full teaming profile, so Matches and partner search can find you, writes a separate record,
`io.vindor.teaming.profile`.

Both are public records in your own AT Protocol repository, not rows in a database only Vindor
can read:

- **You can delete a record** with any AT Protocol tool, not only Vindor's own interface. Once
  it's gone from your repository, it's gone from Vindor too, usually within a minute.
- **You can move servers.** Your account ID stays the same if you move your repository to
  another AT Protocol host. Vindor keeps working with it either way.
- **Anyone can read it.** A public record is public to everyone, not only to Vindor, which is
  part of why nothing on it is ever a price, rate, or dollar figure.

## Why accounts aren't open on vindor.io yet

Vindor's public copy runs read-only today, and sign-in is off while that is the case. The
groundwork (rookery, publishing a profile as a record, reading it back from the network) is
already built and tested, but Vindor hasn't turned sign-in on for the public site yet.
Until it does, every visitor to Matches sees a sample business profile, kept in their own
browser, and can try Vindor without ever creating an account.
