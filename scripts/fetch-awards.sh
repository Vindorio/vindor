#!/usr/bin/env bash
# Download USAspending prime contract transactions, one month per request,
# cut to the slice Vindor keeps (scripts/filter-awards.py), into
# data/awards-YYYY-MM.csv (docs/prd/finder-and-graph.md, stage C2). Public
# domain; no key. Months already done are skipped, so it can be re-run to
# resume.
#
#   scripts/fetch-awards.sh 2021-10 2026-10      # FY2022 onwards
#   make graph                                   # build vindor-server/graph.db
#
# A month is ~200 MB zipped and ~1.8 GB unzipped; only the cut file is kept
# (~9% of rows, ~35 of ~300 columns, none of them a dollar amount). Set
# KEEP_RAW=1 to keep the zip too.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/log.sh

from="${1:?usage: fetch-awards.sh FROM-YYYY-MM TO-YYYY-MM}"
to="${2:?usage: fetch-awards.sh FROM-YYYY-MM TO-YYYY-MM}"
mkdir -p data/raw
# Under data/, not /tmp: an unzipped month is ~1.8 GB and /tmp is often RAM.
work=$(mktemp -d -p data)
trap 'rm -rf "$work"' EXIT

skipped=()
month="$from"
while [[ "$month" < "$to" || "$month" == "$to" ]]; do
  out="data/awards-$month.csv"
  next=$(date -d "$month-01 +1 month" +%Y-%m)
  if [[ -s "$out" ]]; then
    log info fetch-awards "$month: have it"
    month="$next"
    continue
  fi
  start="$month-01"
  end=$(date -d "$next-01 -1 day" +%Y-%m-%d)
  # USAspending's bulk queue sometimes fails a job; ask again, then move on.
  status=""
  for attempt in 1 2 3; do
    req=$(curl -sf -X POST https://api.usaspending.gov/api/v2/bulk_download/awards/ \
      -H 'Content-Type: application/json' \
      -d "{\"filters\":{\"prime_award_types\":[\"A\",\"B\",\"C\",\"D\"],\"date_type\":\"action_date\",\"date_range\":{\"start_date\":\"$start\",\"end_date\":\"$end\"},\"agencies\":[{\"type\":\"awarding\",\"tier\":\"toptier\",\"name\":\"All\"}]},\"file_format\":\"csv\"}") || req='{}'
    status_url=$(jq -r .status_url <<<"$req")
    file_url=$(jq -r .file_url <<<"$req")
    status=""
    [[ "$status_url" == null ]] || for _ in $(seq 1 360); do
      status=$(curl -sf "$status_url" | jq -r .status)
      [[ "$status" == "finished" || "$status" == "failed" ]] && break
      sleep 10
    done
    [[ "$status" == "finished" ]] && break
    log warn fetch-awards "$month: attempt $attempt ${status:-no answer}"
    sleep 60
  done
  if [[ "$status" != "finished" ]]; then
    log warn fetch-awards "$month: skipped; rerun later to fill it in"
    skipped+=("$month")
    month="$next"
    continue
  fi
  curl -sfL "$file_url" -o "$work/m.zip"
  unzip -oq "$work/m.zip" -d "$work/m"
  # A month can come as several files; filter each, then join under one header.
  first=1
  for f in "$work"/m/*.csv; do
    python3 -I scripts/filter-awards.py "$f" "$work/cut.csv"
    if [[ $first == 1 ]]; then cat "$work/cut.csv" > "$out.part"; first=0
    else tail -n +2 "$work/cut.csv" >> "$out.part"; fi
  done
  mv "$out.part" "$out"
  [[ "${KEEP_RAW:-}" == 1 ]] && mv "$work/m.zip" "data/raw/awards-$month.zip"
  rm -rf "$work/m" "$work/m.zip"
  log info fetch-awards "$month: filtered" lines_kept=$(($(wc -l < "$out") - 1))
  month="$next"
done
if (( ${#skipped[@]} )); then
  log warn fetch-awards "skipped: ${skipped[*]}"
  exit 1
fi
