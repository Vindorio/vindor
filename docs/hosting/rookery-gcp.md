# Rookery on a GCP e2-micro

Status: runbook, written 2026-12-22 (`T380`, step "Rookery hosted"). Nothing below has been
run; every step is the owner's, on the owner's yes. Files: `deploy/rookery/`.

## What it costs

| Item | A month |
|---|---|
| `e2-micro` VM in `us-east1` (2 shared vCPU, 1 GB) | $0 (Free Tier: one e2-micro's hours a month, 30 GB standard disk, 1 GB egress from North America) |
| Its external IPv4 address | **about $3.65** ($0.005 an hour; the Free Tier gives one hour a month, so the VM is not free in all) |
| Egress past 1 GB | $0.085 to $0.12 a GB; a PDS with a handful of members stays under 1 GB |
| Resend | $0 (free plan: 3,000 emails a month; the domain `vindor.io` is already verified there by the portal) |

Checked 2026-12-22 against GCP's Free Tier page and network pricing page. The IPv4 charge is
the one surprise: the plan said "free e2-micro". It can be avoided only by an IPv6-only VM,
which IPv4-only clients could not reach, so pay it. Still about $4 less a month than the
Railway service the cutover PRD first proposed.

## How it is put together

```
browser ──HTTPS──▶ Caddy (port 443) ──▶ rookery (port 2583) ──▶ /data (volume)
                    │
                    └─ ask: GET localhost:9123/allowed?domain=<host>
                             ▶ rookery resolveHandle  (200 = issue a cert, 400 = refuse)
```

- Two containers, one `docker compose` (`deploy/rookery/compose.yaml`).
- `pds.vindor.io` gets an ordinary Let's Encrypt certificate.
- Every member handle `<name>.vindor.io` must answer `https://<name>.vindor.io/.well-known/atproto-did`.
  A wildcard certificate would need Namecheap's DNS API (which Namecheap gates behind account
  minimums), so Caddy's on-demand TLS issues one certificate per handle the first time it is
  asked for, after checking with rookery that the handle exists (`Caddyfile`). The wildcard
  `A` record brings every `<name>.vindor.io` here; the named records (`www`, `pds`, mail)
  still win because DNS prefers an exact name over the wildcard.
- The rookery image is built on the laptop and copied over with `docker save`; the VM's 1 GB
  of memory cannot build Erlang and Gleam.

## Steps

Time: about an hour at the keyboard, plus waiting on DNS (minutes to an hour).

### 1. The VM (5 minutes)

GCP project and billing account: the one the owner already has (a Free Tier needs a billing
account; a card is on file but the VM line stays $0). Then, with `gcloud` signed in:

```sh
gcloud compute instances create rookery \
  --zone=us-east1-b --machine-type=e2-micro \
  --image-family=debian-12 --image-project=debian-cloud \
  --boot-disk-size=30GB --boot-disk-type=pd-standard \
  --tags=http-server,https-server
gcloud compute addresses create rookery-ip --region=us-east1
gcloud compute instances delete-access-config rookery --zone=us-east1-b
gcloud compute instances add-access-config rookery --zone=us-east1-b \
  --address="$(gcloud compute addresses describe rookery-ip --region=us-east1 --format='value(address)')"
gcloud compute firewall-rules create allow-web --allow=tcp:80,tcp:443,udp:443 \
  --target-tags=http-server,https-server
```

`pd-standard` and 30 GB: exactly the Free Tier disk. `e2-micro` must be `us-east1`,
`us-central1` or `us-west1` to be free.

### 2. Docker and a swap file on the VM (10 minutes)

```sh
gcloud compute ssh rookery --zone=us-east1-b
# on the VM:
sudo apt-get update -q && sudo apt-get install -y -q docker.io docker-compose-v2
sudo usermod -aG docker "$USER"
sudo fallocate -l 1G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
mkdir -p ~/rookery
exit
```

The swap file keeps a 1 GB VM alive through Caddy's first certificate burst.

### 3. DNS at Namecheap (2 minutes, then wait)

With `IP` the address from step 1:

| Type | Host | Value |
|---|---|---|
| A | `pds` | `IP` |
| A | `*` | `IP` |

Leave `@`, `www`, MX, the Resend `domainkey` and every other named record alone. Check:
`dig +short pds.vindor.io` and `dig +short anything.vindor.io` both print `IP`.

### 4. Build the image on the laptop, carry it over (10 minutes)

```sh
cd ~/github/_gleam/rookery
systemd-run --user --scope -q -p CPUQuota=400% -- nice -n 19 docker build -q -t rookery:latest .
docker save rookery:latest | gzip | gcloud compute ssh rookery --zone=us-east1-b -- 'gunzip | docker load'
gcloud compute scp deploy/rookery/compose.yaml deploy/rookery/Caddyfile rookery:~/rookery/ --zone=us-east1-b
```

(The `scp` runs from this repo's root, not from rookery's.)

### 5. Settings and start (5 minutes)

```sh
gcloud compute ssh rookery --zone=us-east1-b
# on the VM:
cd ~/rookery
cat > rookery.env <<'EOF'
ROOKERY_PUBLIC_URL=https://pds.vindor.io
PORT=2583
ROOKERY_HANDLE_DOMAIN=.vindor.io
ROOKERY_PLC_URL=https://plc.directory
ROOKERY_TRUST_PROXY=true
ROOKERY_DATA=/data
EOF
echo "ROOKERY_SECRET_KEY=$(openssl rand -hex 32)" >> rookery.env
chmod 600 rookery.env
docker compose up -d
docker compose logs -f   # until rookery says it is listening, then Ctrl-C
```

Copy `ROOKERY_SECRET_KEY` into the password manager now. It seals every identity's signing
key: lose it and the accounts cannot sign anything again.

### 6. Check (5 minutes)

```sh
curl -sS https://pds.vindor.io/xrpc/_health
curl -sS https://pds.vindor.io/xrpc/com.atproto.server.describeServer
```

`describeServer` must list `.vindor.io` under `availableUserDomains`. A hostname with no
account, say `https://nobody.vindor.io/`, must fail its TLS handshake (Caddy refused it).

### 7. The first real identity (10 minutes)

Rookery's `/` is a text banner, not a page: sign up goes through Vindor's "Sign in" button once
step 8 is done (it opens rookery's OAuth page with "create an account"). Make a test account,
then:

```sh
curl -sS https://<handle>.vindor.io/.well-known/atproto-did        # the DID, as text
curl -sS "https://pds.vindor.io/xrpc/com.atproto.identity.resolveHandle?handle=<handle>.vindor.io"
curl -sS https://plc.directory/<did>                               # the public directory has it
```

The first request to `<handle>.vindor.io` takes a few seconds: Caddy is getting its certificate.

The confirmation code: until Resend is wired (below), rookery writes every email to the
volume. Read it with
`docker compose exec rookery sh -c 'ls -t /data/outbox | head -1 | xargs -I{} cat /data/outbox/{}'`.

### 8. Point Vindor at it (2 minutes, a Fly deploy)

In `fly.toml`'s `[env]`:

```toml
VINDOR_PDS_URL = "https://pds.vindor.io"
VINDOR_PLC_URL = "https://plc.directory"
VINDOR_STREAM_URL = "wss://pds.vindor.io/subscribe"
VINDOR_OAUTH_URL = "https://vindor.io"
```

`VINDOR_OAUTH_URL` is where the internet reaches *Vindor* (a sign-in comes back there); setting
it turns sign-in on, so it also needs the `VINDOR_SECRET_KEY` Fly secret
(`vindor-server/src/vindor/config.gleam`). Pushing to `main` deploys.

## Resend: not built yet

Rookery sends two emails (a confirmation code, a password reset code) and today writes both
to `<data>/outbox/` through a `Mailer` hook (`~/github/_gleam/rookery/src/rookery/outbox.gleam`).
A Resend mailer is a change in the rookery repo, not here:

- a `Mailer` that POSTs to `https://api.resend.com/emails` with `RESEND_API_KEY`, from an
  address on `vindor.io` (the domain is already verified in Resend by the portal; the
  `domainkey` record stays);
- chosen in `context` when `RESEND_API_KEY` is set, the folder otherwise;
- one test with a pretend HTTP client.

Then `RESEND_API_KEY=...` goes in `rookery.env` and the image is rebuilt (step 4). Until then,
codes are read from the outbox (step 7), which is fine for the owner's own test account but
not for a member.

## Keeping it

- **Backups:** `docker compose exec rookery sh -c 'cd /data && tar czf - .' > rookery-$(date +%F).tgz`
  from the laptop, by hand, before anything risky; a nightly copy to a Cloud Storage bucket
  (5 GB free) can come later.
- **Updates:** repeat step 4, then `docker compose up -d`. Rookery keeps its data on the volume.
- **Logs:** `docker compose logs --since 1h`. They may carry DIDs and handles, never keys or codes.
- **Memory:** `free -m` after a day. If rookery and Caddy together pass about 700 MB, the swap
  file is doing the work and that is the sign to look at `ERL_FLAGS` in rookery's Dockerfile.
