#!/usr/bin/env bash
# Download SBA's current list of active mentor-protégé agreements into
# data/mentors-YYYY-MM-DD.xlsx (docs/prd/finder-and-graph.md, stage C2).
# Public; no key. SBA replaces the file every few weeks; its name carries
# the date (e.g. "...10-27-26..."), which becomes the date in ours.
#
#   scripts/fetch-mentors.sh
#   make graph                # build vindor-server/graph.db; it reads the newest list
#
# The sheet also lists phone numbers and street addresses. The build never
# loads them (scripts/build-graph.py).
set -euo pipefail
cd "$(dirname "$0")/.."

# The page is on both hosts, but only legacy.sba.gov serves the file (www 404s).
page=https://legacy.sba.gov/document/support-active-mentor-protege-agreements
href=$(curl -sfL -A "Mozilla/5.0" "$page" | grep -o 'href="[^"]*\.xlsx[^"]*"' | head -1 | sed 's/^href="//; s/"$//')
[[ -n "$href" ]] || { echo "no .xlsx link on $page" >&2; exit 1; }
[[ "$href" == http* ]] || href="https://legacy.sba.gov$href"
# "10-27-26" in the file name -> 2026-10-27
snapshot=$(grep -oE '[0-9]{2}-[0-9]{2}-[0-9]{2}' <<<"$href" | head -1 \
  | awk -F- '{ printf "20%s-%s-%s", $3, $1, $2 }')
[[ -n "$snapshot" ]] || snapshot=$(date +%Y-%m-%d)
mkdir -p data
out="data/mentors-$snapshot.xlsx"
curl -sfL -A "Mozilla/5.0" "$href" -o "$out"
echo "$out (list of $snapshot)"
