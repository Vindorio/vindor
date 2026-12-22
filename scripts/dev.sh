#!/usr/bin/env bash
# `make dev`: rookery, Vindor's own account server, and Vindor together on
# this computer. Ctrl-C stops both.
#
#   rookery  http://localhost:2583   accounts in $ROOKERY_DATA
#   Vindor   http://127.0.0.1:3000   reading rookery's stream
#
# Vindor's settings default to this rookery (VINDOR_PDS_URL, VINDOR_PLC_URL,
# VINDOR_STREAM_URL in vindor-server/src/vindor/config.gleam). Open Vindor at
# 127.0.0.1, not localhost: the sign-in comes back to that address.
set -euo pipefail
# Job control: each background job gets a process group of its own, so one
# signal stops a server and everything it started. Ctrl-C reaches only this
# script, and the trap below stops both.
set -m

root="$(cd "$(dirname "$0")/.." && pwd)"
ROOKERY_DIR="${ROOKERY_DIR:-$HOME/github/_gleam/rookery}"
ROOKERY_DATA="${ROOKERY_DATA:-$root/vindor-server/build/rookery}"
GLEAM="${GLEAM:-gleam}"
rookery_url="http://localhost:2583"

if [ ! -d "$ROOKERY_DIR" ]; then
  echo "dev: no rookery at $ROOKERY_DIR; set ROOKERY_DIR" >&2
  exit 1
fi
mkdir -p "$ROOKERY_DATA"

pids=()
stop() {
  trap - INT TERM EXIT
  for pid in "${pids[@]}"; do
    # Each runs in a process group of its own: stop the whole group.
    kill -TERM -- "-$pid" 2>/dev/null || true
  done
  for pid in "${pids[@]}"; do
    wait "$pid" 2>/dev/null || true
  done
  echo "dev: stopped rookery and Vindor"
}
trap stop INT TERM EXIT

echo "dev: starting rookery on $rookery_url (accounts in $ROOKERY_DATA)"
(cd "$ROOKERY_DIR" && ROOKERY_DATA="$ROOKERY_DATA" exec $GLEAM run) &
pids+=($!)

for _ in $(seq 1 600); do
  if curl -fsS -o /dev/null "$rookery_url/xrpc/_health" 2>/dev/null; then
    break
  fi
  if ! kill -0 "${pids[0]}" 2>/dev/null; then
    echo "dev: rookery stopped while starting" >&2
    exit 1
  fi
  sleep 0.5
done

echo "dev: starting Vindor on http://127.0.0.1:3000, reading rookery's stream"
(cd "$root/vindor-server" && VINDOR_JETSTREAM=1 exec $GLEAM run) &
pids+=($!)

# Until either stops, or Ctrl-C.
wait -n "${pids[@]}" || true
