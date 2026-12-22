# vindor.io moves from the Rails portal to Vindor and rookery

Status: planned (written 2026-12-12; the owner's four decisions are below). Nothing in production
has changed · Epic: `T380`, after `T378` · Roadmap: `docs/roadmap.md`

## Why

On 2026-12-12 the owner asked for the last steps before "replacing vindor.io with the new setup".
That reverses the cost-plan answer of 2026-12-11 ("keep the Rails portal exactly as is").

## What vindor.io runs today (surveyed 2026-12-12, read only)

- **DNS:** Namecheap. `vindor.io` and `www.vindor.io` point at the Railway service `vindor` (the
  Rails portal, `~/github/vindor/portal`, deployed from its `prod` branch). Mail is Google
  Workspace (MX) and Resend (`domainkey`); neither changes.
- **The portal:** Rails 8, Supabase Auth (email and password; Supabase sends reset emails),
  organisations with members and invitations, Stripe subscriptions (Vindor $19.99/month,
  Enterprise $299/month, a 7-day trial), match emails and digests through Resend, outreach email
  (lane A from the landing form; lane C cold mail from the separate `sam-outreach-sender`
  service, which writes into the portal's Postgres), Solid Queue jobs pulling Tango data daily,
  Umami and Google Ads tags, Sentry. No sitemap; no public notice or company pages.
- **Registered elsewhere, pointing at vindor.io:** Stripe webhook and checkout/portal return
  URLs; Resend webhook; Tango webhook (`/webhooks/tango`); Supabase Site URL and reset redirect.
- **Links already in people's inboxes:** `/unsubscribe/:token` (also the List-Unsubscribe
  header; the law requires these to keep working), `/contracts/:id`, `/dashboard`, `/account`,
  `/invite/:token`, and cold-mail tracking links `/?src=...`.
- **Railway production:** 11 services: the portal, `Postgres-yZZr`, `Redis`, `Valkey`, `umami`,
  `sam-outreach-sender`, the old finder (4 services), and `vindor-site` (this app, only at its
  Railway address). About $41 a month in all (`docs/roadmap.md`, "What it costs to run").

## The new layout

| Address | Serves |
|---|---|
| `vindor.io`, `www.vindor.io` | `vindor-site` (this repo) |
| `pds.vindor.io` | rookery on a GCP free-tier e2-micro in us-east1 (the VM and 30 GB disk cost $0; its public IPv4 address is about $3.65 a month) |
| `<name>.vindor.io` | member handles, a wildcard record to rookery; named records (`www`, `pds`, `status`, mail) still win |

## Phases (each production step is asked for right before it is done)

1. **Ready locally:** `T377` and `T378` merged; `make browser-check` passes against a local
   rookery. Compatibility routes in Vindor for every link above: unsubscribe works (decision 2),
   the others redirect to their new equivalents, `/?src=` lands on the front page.
   **Routes built 2026-12-12** (`vindor/web/portal_moved`, `vindor/web/unsubscribe`,
   `make import-unsubscribes`; tests in `test/hosting_test.gleam`). App pages go to `/`, contract
   pages to `/find`, webhooks and checkout answer 410. Unsubscribe looks in Vindor's own tables
   (SHA-256 hashes of addresses only) and then the portal's Postgres while it exists. Still
   needed: `/terms` and `/privacy` pages, whose text the owner writes or approves.
2. **Rookery hosted:** a GCP e2-micro running rookery and Caddy from `deploy/rookery/`,
   `ROOKERY_SECRET_KEY`, the address `pds.vindor.io` and the wildcard (Caddy's on-demand TLS, one
   certificate per handle, so no DNS API is needed), Resend for its emails, and the first real
   `did:plc` identity (a test account the owner signs up with).
   *Written 2026-12-22: the runbook `docs/hosting/rookery-gcp.md` and the deploy files. Not done:
   the VM, DNS and Fly variables are the owner's steps; the Resend mailer is a change in the
   rookery repo (today rookery writes emails to `/data/outbox`). The "free" e2-micro is not quite
   free: GCP charges about $3.65 a month for a VM's public IPv4 address.*
3. **Vindor hosted:** push `main` (23 local commits), set its variables (`VINDOR_PDS_URL`,
   `VINDOR_PLC_URL`, `VINDOR_STREAM_URL`, `VINDOR_OAUTH_URL`, `VINDOR_SECRET_KEY`,
   `VINDOR_PUBLIC_URL`), the contract graph file (it needs a free place to download from; not
   chosen yet), and a full check at its Railway address before any DNS change.
   *Done differently (2026-12-22): Vindor runs on Fly (`vindor-site`, `fly.toml`), and every
   push to `main` deploys it through `.github/workflows/fly-deploy.yml`.*
4. **The switch:** move the `vindor.io` and `www` custom domains from the portal service to
   `vindor-site`; check every old link; point or remove the Stripe, Resend, Tango and Supabase
   settings (decisions 1 and 3).
5. **Retire:** a backup of the portal's Postgres kept off Railway first, then the portal and its
   stores stopped after a waiting period (decision 4), then Umami, staging and the old finder.
   Expected bill afterwards: about $6 a month.

## The owner's decisions (2026-12-12)

| Question | Decision |
|---|---|
| Portal accounts and subscriptions | Close without email: any active subscription is cancelled in Stripe at the switch, accounts are not carried over |
| Unsubscribe links already sent | Vindor answers `/unsubscribe/<token>` itself (the link and the one-click POST); only the tokens and their suppression state are copied from the portal database |
| Outreach email | Stop both lanes before the switch; `sam-outreach-sender` is removed with the portal; suppression lists are kept |
| How long the portal keeps running | 14 days at its Railway address after the switch, then stopped and deleted, each on the owner's yes; a full database backup is kept off Railway first |

Each of these still happens one step at a time with the owner's yes right before it: cancelling
a subscription, turning outreach off, copying the tokens, the DNS move, and every deletion.
