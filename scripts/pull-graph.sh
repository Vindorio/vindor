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
# The file in use is replaced in one step at the end, so a download that
# fails or does not match leaves it as it was. For a moment the disk holds
# the old file, the new one and the download.
set -euo pipefail

url=${VINDOR_GRAPH_URL:?set VINDOR_GRAPH_URL}
want=${VINDOR_GRAPH_SHA256:?set VINDOR_GRAPH_SHA256}
out=${VINDOR_GRAPH_DB:-graph.db}
want=$(printf '%s' "$want" | tr 'A-F' 'a-f')

if [[ -f "$out" && -f "$out.sha256" && "$(cat "$out.sha256")" == "$want" ]]; then
  echo "contract graph: already have $want"
  exit 0
fi

download="$out.download"
part="$out.part"
trap 'rm -f "$download" "$part"' EXIT

echo "contract graph: downloading"
curl -sfL --retry 3 "$url" -o "$download"
got=$(sha256sum "$download" | cut -d' ' -f1)
if [[ "$got" != "$want" ]]; then
  echo "contract graph: the download's sha256 is $got, not $want; keeping what is here" >&2
  exit 1
fi

if [[ "${url%%\?*}" == *.gz ]]; then
  gunzip -c "$download" > "$part"
  rm -f "$download"
else
  mv "$download" "$part"
fi

if [[ "$(head -c 15 "$part")" != "SQLite format 3" ]]; then
  echo "contract graph: the download is not a SQLite file; keeping what is here" >&2
  exit 1
fi

mv "$part" "$out"
printf '%s\n' "$want" > "$out.sha256"
echo "contract graph: in place, $(stat -c %s "$out") bytes"
