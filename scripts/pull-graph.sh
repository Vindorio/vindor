#!/usr/bin/env bash
# Fetch a finished contract graph (scripts/build-graph.py makes it, `make
# graph-pack` packs it) and put it where the server reads it. The hosted
# copy runs this when it starts: its host is too small to build the graph.
#
#   VINDOR_GRAPH_URL      where the file is; a name ending in .gz is unpacked
#   VINDOR_GRAPH_SHA256   the sha256 of the file at that address (required:
#                         it is how a broken download is told from a good one,
#                         and how the next start knows it has this one already)
#   VINDOR_GRAPH_DB       where it goes (default graph.db, beside the server)
#
# Disk: nothing but the graph itself is written. The download is unpacked
# and its sha256 taken as it streams by, so no packed copy is kept.
#
# With room for two graphs, the new one is written beside the one in use and
# swapped in at the end, so a download that fails or does not match leaves
# the old one as it was. Without that room (a 2 GB volume and a 0.9 GB graph)
# the old one is removed first: the graph's pages say "not loaded" for the
# minute the download takes, and if it fails, until a later start succeeds.
set -euo pipefail

url=${VINDOR_GRAPH_URL:?set VINDOR_GRAPH_URL}
want=${VINDOR_GRAPH_SHA256:?set VINDOR_GRAPH_SHA256}
out=${VINDOR_GRAPH_DB:-graph.db}
want=$(printf '%s' "$want" | tr 'A-F' 'a-f')

if [[ -f "$out" && -f "$out.sha256" && "$(cat "$out.sha256")" == "$want" ]]; then
  echo "contract graph: already have $want"
  exit 0
fi

part="$out.part"
pipe="$out.pipe"
sum="$out.sum"
trap 'rm -f "$part" "$pipe" "$sum"' EXIT
rm -f "$part" "$pipe" "$sum" "$out.download"

# Say what is left after a failure: the old graph, or none.
fail() {
  if [[ -f "$out" ]]; then
    echo "contract graph: $1; keeping what is here" >&2
  else
    echo "contract graph: $1; there is no graph until a later start fetches one" >&2
  fi
  exit 1
}

# Bytes free where the graph goes. (VINDOR_GRAPH_FREE_BYTES stands in for the
# disk in the tests.)
free_bytes() {
  if [[ -n "${VINDOR_GRAPH_FREE_BYTES:-}" ]]; then
    printf '%s\n' "$VINDOR_GRAPH_FREE_BYTES"
  else
    df -Pk "$(dirname -- "$out")" | awk 'NR == 2 { printf "%.0f\n", $4 * 1024 }'
  fi
}

# Room for a second graph a fifth larger than this one, or this one goes first.
if [[ -f "$out" ]]; then
  have=$(stat -c %s "$out")
  free=$(free_bytes)
  if (( free < have + have / 5 )); then
    echo "contract graph: $free bytes free, not room for a second copy; removing the one here first"
    rm -f "$out" "$out.sha256"
  fi
fi

unpack() {
  if [[ "${url%%\?*}" == *.gz ]]; then gunzip -c; else cat; fi
}

echo "contract graph: downloading"
mkfifo "$pipe"
sha256sum < "$pipe" | cut -d' ' -f1 > "$sum" &
summing=$!
if ! curl -sfL --retry 3 "$url" | tee "$pipe" | unpack > "$part"; then
  wait "$summing" || true
  fail "the download failed"
fi
wait "$summing"
got=$(cat "$sum")
if [[ "$got" != "$want" ]]; then
  fail "the download's sha256 is $got, not $want"
fi

if [[ "$(head -c 15 "$part")" != "SQLite format 3" ]]; then
  fail "the download is not a SQLite file"
fi

mv "$part" "$out"
printf '%s\n' "$want" > "$out.sha256"
echo "contract graph: in place, $(stat -c %s "$out") bytes"
