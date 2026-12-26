# Vindor. Everything runs through mise so the pinned Gleam and
# Erlang are used. `make` with no target builds what's missing and runs it.

# The Jev key lives in .env (ignored by git), written by `make key`.
ifneq (,$(wildcard .env))
include .env
# A hand-written .env may spell the name in lower case; accept that too.
TYPESAFE_API_KEY ?= $(typesafe_api_key)
export TYPESAFE_API_KEY
# The alert email: a Resend key and who gets it. Without them `make alert`
# is a dry run that writes data/last-alert.html.
RESEND_API_KEY ?= $(resend_api_key)
RESEND_FROM ?= $(resend_from)
VINDOR_ALERT_TO ?= $(vindor_alert_to)
VINDOR_PUBLIC_URL ?= $(vindor_public_url)
export RESEND_API_KEY RESEND_FROM VINDOR_ALERT_TO VINDOR_PUBLIC_URL
endif

GLEAM = mise exec -- gleam
MODEL = vindor-server/priv/model/blink-8M/model.safetensors
BUNDLE = vindor-server/priv/static/vindor_web.js
# Every file under vindor-web/src and vindor-core/src, at any depth.
CLIENT_SRC = $(shell find vindor-web/src vindor-core/src -type f) vindor-web/gleam.toml vindor-core/gleam.toml
DB = vindor-server/vindor.db

# Where a checkout of ui_system is, for `make ui-css` and `make vendor-ui`.
UI_SYSTEM ?= $(HOME)/github/_gleam/ui_system

.PHONY: import-unsubscribes run dev model client ui-css vendor-ui test eval eval-names eval-guide eval-cases eval-local model-server-pull model-server-health key data reset pull ingest alert daily leads leads-go candidates-read candidates-read-go stats-data stats-suggest stats-timing stats-timing-go stats-timing-check replay backfill import-log picks numbers sources graph graph-vectors graph-neighbours graph-neighbours-fresh graph-check graph-pack graph-publish browser-check

run: $(MODEL) $(BUNDLE)
	cd vindor-server && $(GLEAM) run

model: $(MODEL)
$(MODEL):
	scripts/fetch-model.sh

client: $(BUNDLE)
$(BUNDLE): $(CLIENT_SRC)
	cd vindor-web && $(GLEAM) run -m lustre/dev build --minify

# Copy ui_system's stylesheet (tokens and every component) next to app.css.
# The copy is committed; run this again after updating ui_system.
ui-css:
	cp $(UI_SYSTEM)/priv/static/ui_system.css vindor-server/priv/assets/ui_system.css

# Copy ui_system's source into vindor-web/vendor/ui_system, the path the client's
# gleam.toml depends on, so the repo builds without ~/github/_gleam (in Docker,
# on Railway). The copy is committed; run this again after updating ui_system.
vendor-ui:
	rm -rf vindor-web/vendor/ui_system
	mkdir -p vindor-web/vendor/ui_system
	tar -C $(UI_SYSTEM) --exclude=./build --exclude=./.git --exclude=./.github \
		--exclude=./.lustre --exclude=./node_modules -cf - . \
		| tar -C vindor-web/vendor/ui_system -xf -

test: $(MODEL)
	cd vindor-core && $(GLEAM) test --target erlang && $(GLEAM) test --target javascript
	cd vindor-server && $(GLEAM) test
	cd vindor-web && $(GLEAM) test

# Walk the site in a headless browser, signed out and as a made-up member,
# at a desktop and a phone width, then as a new member with a real account.
# Needs chromium and chromedriver, and rookery in ROOKERY_DIR. It starts a
# fresh rookery on a temporary data folder and its own dev server (`gleam
# dev`: a fresh sample database under vindor-server/build/browser, a stand-in for
# a made-up member's server, real sign-in at that rookery, the stream reader
# on), and stops both. It signs up a new account on rookery's page,
# publishes a profile and sees it come back through the stream.
# Pictures of every step: vindor-server/build/browser/shots. ARGS="--only 390" etc.
browser-check: $(MODEL) $(BUNDLE)
	VINDOR_DEV_CMD="$(GLEAM) dev" ROOKERY_DIR="$(ROOKERY_DIR)" \
		ROOKERY_CMD="$(GLEAM) run" scripts/browser-check.py $(ARGS)

# Vindor's own account server, for `make dev` and `make browser-check`.
ROOKERY_DIR ?= $(HOME)/github/_gleam/rookery
# Where `make dev` keeps rookery's accounts between runs.
ROOKERY_DATA ?= $(CURDIR)/vindor-server/build/rookery

# Rookery and Vindor together on this computer: rookery on
# http://localhost:2583, Vindor on http://127.0.0.1:3000 (open that address,
# not localhost, for sign-in) reading rookery's stream. Ctrl-C stops both.
dev: $(MODEL) $(BUNDLE)
	ROOKERY_DIR="$(ROOKERY_DIR)" ROOKERY_DATA="$(ROOKERY_DATA)" GLEAM="$(GLEAM)" scripts/dev.sh

# The route and notice-question evals (priv/eval/golden.jsonl, notices.jsonl):
# the rules, Jev when there is a key, and the models on this computer named by
# VINDOR_LOCAL_ENDPOINT and VINDOR_LOCAL_MODELS. Scores go to docs/eval-report-tasks.md.
eval: $(MODEL)
	cd vindor-server && $(GLEAM) run -m vindor/matching/eval

# The name-match eval: every contender it can reach reads priv/eval/names.jsonl,
# and the scores go to docs/eval-report.md. Jev is asked when there is a key; a
# model on this computer when VINDOR_LOCAL_ENDPOINT and VINDOR_LOCAL_MODELS are set.
eval-names: $(MODEL)
	cd vindor-server && $(GLEAM) run -m vindor/matching/eval/names

# The checklist eval: the phrase rules against priv/eval/requirements.jsonl, and
# what asking Jev would cost. Jev is asked only with JEV=1 and a key.
eval-guide: $(MODEL)
	cd vindor-server && $(GLEAM) run -m vindor/matching/eval/requirements

# Tier 2, local (docs/prd/model-evals.md, docs/local-model-server.md): Gemma 4
# E2B and Qwen3.5 4B on this computer (E1), served by Ollama's unauthenticated
# OpenAI-compatible endpoint, one model resident on the GPU at a time. These
# defaults are what eval, eval-names and the tier engine read from
# VINDOR_LOCAL_ENDPOINT and VINDOR_LOCAL_MODELS; override either to point at
# a different server or model set.
LOCAL_MODEL_ENDPOINT ?= http://127.0.0.1:11434/v1/chat/completions
LOCAL_MODELS ?= gemma4:e2b,qwen3.5:4b

# Pull both local models into Ollama. Needs `ollama serve` running (a system
# service on this machine: `systemctl status ollama`).
model-server-pull:
	ollama pull gemma4:e2b
	ollama pull qwen3.5:4b

# Check the server answers and both models are loaded, then ask each one a
# smoke-test prompt and print what it said back: vindor/matching/local_model,
# the interface a tier engine wraps.
model-server-health: $(MODEL)
	cd vindor-server && VINDOR_LOCAL_ENDPOINT="$(LOCAL_MODEL_ENDPOINT)" \
		VINDOR_LOCAL_MODELS="$(LOCAL_MODELS)" $(GLEAM) run -m vindor/matching/local_model

# Tier 2 through the tier engine: each local model answers E1's 200 name
# pairs as the one tier of a waggle race at VINDOR_TIER_THRESHOLD (or the
# engine's default). Every answer, kept or handed on, its latency and whether
# it was a real call go to local_tier_evals in the app database (VINDOR_DB,
# default vindor-server/vindor.db), the engine's decisions to tier_runs, and
# which models clear the threshold to docs/eval-report-local.md.
eval-local: $(MODEL)
	cd vindor-server && VINDOR_LOCAL_ENDPOINT="$(LOCAL_MODEL_ENDPOINT)" \
		VINDOR_LOCAL_MODELS="$(LOCAL_MODELS)" $(GLEAM) run -m vindor/matching/eval/local

# Rewrite the test cases the page shows (/docs/tests) from the golden set and
# Jev's saved answers. Run it after `make eval`.
eval-cases:
	scripts/build-eval-cases.py

# Save the Jev key that is on the clipboard to .env, then check it works.
key:
	@scripts/set-key.sh

# Rebuild the contract list from SAM.gov's public file, then start clean.
data:
	scripts/refresh-contracts.py
	$(MAKE) reset

# Forget the database: contracts, your profile, vectors and Jev's cached answers.
reset:
	rm -f $(DB) $(DB)-shm $(DB)-wal

# Every open notice from SAM.gov (about 200 MB to download) into data/.
pull:
	scripts/pull-notices.sh

# Throw away what was built from the atproto event log (the records and the
# teaming board) and build it again from the log. The log is not touched.
replay:
	cd vindor-server && $(GLEAM) run -m vindor/atproto/replay

# Ask the network what members' records are now: a relay for the accounts,
# each account's own server for the records. Appends what is new, changed
# or gone to the event log. Public data; nobody signs in.
backfill:
	cd vindor-server && $(GLEAM) run -m vindor/atproto/backfill

# Copy the old portal's unsubscribe tokens and do-not-email list into
# vindor.db (hashes of addresses only). Reads VINDOR_OUTREACH_DATABASE_URL.
import-unsubscribes:
	cd vindor-server && $(GLEAM) run -m vindor/alerts/unsubscribe_import

# Append a file of older events (one JSON object a line) to the event log.
import-log:
	cd vindor-server && VINDOR_IMPORT_FILE="$(abspath $(FILE))" $(GLEAM) run -m vindor/atproto/old_log

# Drafts of a Bluesky post and a Reddit reply for the best notices in one
# trade to post about: make picks TRADE=janitorial [STATE=TX] [COUNT=3] [CERT=small]
# Prints text; posts nothing.
picks: $(MODEL)
	cd vindor-server && VINDOR_PICKS_TRADE="$(TRADE)" VINDOR_PICKS_STATE="$(STATE)" VINDOR_PICKS_COUNT="$(COUNT)" VINDOR_PICKS_CERT="$(CERT)" $(GLEAM) run -m vindor/finder/picks

# Today's counts per trade, for a numbers post: make numbers TRADES="janitorial,landscaping"
numbers: $(MODEL)
	cd vindor-server && VINDOR_PICKS_NUMBERS="$(TRADES)" $(GLEAM) run -m vindor/finder/picks

# Which posted links brought visitors and members (the ?from= tag on a link).
sources:
	cd vindor-server && $(GLEAM) run -m vindor/finder/sources

# Build vindor-server/graph.db, the contract graph: who won what, who subbed to
# whom, who mentors whom. Reads the award, subaward and mentor files in DATA
# (scripts/fetch-awards.sh, fetch-subawards.sh, fetch-mentors.sh). A few
# minutes; a running server reads the new file on its next request.
DATA ?= data
graph:
	python3 -I scripts/build-graph.py --data "$(DATA)" --out vindor-server/graph.db

# Give each description in vindor-server/graph.db its vector, so the company and
# graph searches can rank by meaning. A few minutes; picks up where it
# stopped. Run it after every make graph.
graph-vectors: $(MODEL)
	cd vindor-server && $(GLEAM) run -m vindor/graph/embed

# Find, for each live software award's description, the others whose vectors
# are close (text_neighbours in graph.db), for the open candidates' shared-need
# signal. Minutes the first time, seconds after; picks up where it stopped.
# Run it after every make graph-vectors.
graph-neighbours:
	cd vindor-server && $(GLEAM) run -m vindor/graph/neighbours

# The same from scratch: clears text_neighbours first, so the texts compared
# earlier learn of the ones added since.
graph-neighbours-fresh:
	cd vindor-server && VINDOR_NEIGHBOURS_FRESH=1 $(GLEAM) run -m vindor/graph/neighbours

# How much a graph search misses by not comparing every description: runs
# each line of QUERIES both ways and says how many of the exact closest the
# search found. ROLE is award (what companies won) or sub (what was subbed).
# Loads every vector into memory, about 250 MB.
ROLE ?= award
graph-check: $(MODEL)
	cd vindor-server && VINDOR_CHECK_ROLE="$(ROLE)" VINDOR_CHECK_FILE="$(abspath $(QUERIES))" $(GLEAM) run -m vindor/graph/check

# Pack vindor-server/graph.db for a host that fetches it (scripts/pull-graph.sh):
# data/graph.db.gz, and the sha256 the host is given with its address.
graph-pack:
	mkdir -p data
	gzip -c vindor-server/graph.db > data/graph.db.gz
	@sha256sum data/graph.db.gz

# Put the packed graph on this repo's GitHub releases, where the hosted copy can
# fetch it, and print the settings to give the host. Needs gh, signed in.
graph-publish: graph-pack
	scripts/publish-graph.sh data/graph.db.gz

# Load data/notices.jsonl into the database: new, changed and closed notices,
# and the award notices in data/awards.jsonl.
ingest: $(MODEL)
	cd vindor-server && $(GLEAM) run -m vindor/ops/ingest

# Email the new notices worth a look (a dry run without a Resend key).
alert: $(MODEL)
	cd vindor-server && $(GLEAM) run -m vindor/alerts/alert

# What a daily timer runs.
daily: pull ingest alert

# The lead board: which open notices you could reach and who to contact. This
# is a dry run: it says what asking Jev would cost and sends nothing.
leads: $(MODEL)
	cd vindor-server && $(GLEAM) run -m vindor/matching/leads

# Ask Jev and print the board. Refused above VINDOR_LEADS_MAX_USD (0.25).
leads-go: $(MODEL)
	cd vindor-server && VINDOR_LEADS_GO=1 $(GLEAM) run -m vindor/matching/leads

# What Jev reading each open candidate would cost: a dry run that sends nothing.
candidates-read:
	cd vindor-server && $(GLEAM) run -m vindor/candidates/reading

# Ask Jev what each open candidate is mainly for. Refused above VINDOR_CANDIDATES_MAX_USD (0.30).
candidates-read-go:
	cd vindor-server && VINDOR_CANDIDATES_GO=1 $(GLEAM) run -m vindor/candidates/reading

# Fetch the open data behind the Stats pages into vindor-server/stats.db. `make reset`
# does not touch that file.
stats-data:
	cd vindor-server && $(GLEAM) run -m vindor/stats/ingest

# Ask Jev (or, with VINDOR_JEV_ENDPOINT set, a model on this computer) whether the name of each group
# of matching names on the supply chain page is distinctive. The answer is one reason behind the
# card's suggestion. A guess: it changes no number.
stats-suggest:
	cd vindor-server && $(GLEAM) run -m vindor/stats/suggest

# When in the job each pay item's work is mostly done, as a model reads its description: a dry
# run that says how many items would be asked and what it would cost, and sends nothing.
stats-timing:
	cd vindor-server && $(GLEAM) run -m vindor/stats/timing

# Ask Jev (or, with VINDOR_JEV_ENDPOINT set, a model on this computer) and keep the labels. Shown
# on the unbalanced bidding page as a model reading. Refused above VINDOR_TIMING_MAX_USD (0.25).
stats-timing-go:
	cd vindor-server && VINDOR_TIMING_GO=1 $(GLEAM) run -m vindor/stats/timing

# Answer the same question by hand for a sample of the labelled items: the page shows how often
# the model agrees with you.
stats-timing-check:
	cd vindor-server && $(GLEAM) run -m vindor/stats/timing_check
