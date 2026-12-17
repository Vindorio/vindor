#!/usr/bin/env bash
# Download USAspending contract subawards, one month per request, into
# data/subawards-YYYY-MM/ (docs/prd/finder-and-graph.md, stage C2). Public
# domain; no key. Months already downloaded are skipped, so it can be re-run
# to resume.
#
#   scripts/fetch-subawards.sh 2021-10 2026-10     # FY2022 onwards
#   make graph                                     # build vindor-server/graph.db
#
# One month is ~4 MB zipped (~25-30 MB of CSV, ~15-25K rows). Bulk
# downloads filter by date and agency only, so every agency comes back.
# The files are kept as USAspending sends them; the build reads no dollar
# column from them.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/log.sh

from="${1:?usage: fetch-subawards.sh FROM-YYYY-MM TO-YYYY-MM}"
to="${2:?usage: fetch-subawards.sh FROM-YYYY-MM TO-YYYY-MM}"
mkdir -p data

skipped=()
month="$from"
while [[ "$month" < "$to" || "$month" == "$to" ]]; do
  dir="data/subawards-$month"
  next=$(date -d "$month-01 +1 month" +%Y-%m)
  if compgen -G "$dir/*.csv" >/dev/null; then
    log info fetch-subawards "$month: have it"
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
      -d "{\"filters\":{\"sub_award_types\":[\"procurement\"],\"date_type\":\"action_date\",\"date_range\":{\"start_date\":\"$start\",\"end_date\":\"$end\"},\"agencies\":[{\"type\":\"awarding\",\"tier\":\"toptier\",\"name\":\"All\"}]},\"file_format\":\"csv\"}") || req='{}'
    status_url=$(jq -r .status_url <<<"$req")
    file_url=$(jq -r .file_url <<<"$req")
    status=""
    # The file is built server-side; wait for it.
    [[ "$status_url" == null ]] || for _ in $(seq 1 120); do
      status=$(curl -sf "$status_url" | jq -r .status)
      [[ "$status" == "finished" || "$status" == "failed" ]] && break
      sleep 10
    done
    [[ "$status" == "finished" ]] && break
    log warn fetch-subawards "$month: attempt $attempt ${status:-no answer}"
    sleep 60
  done
  if [[ "$status" != "finished" ]]; then
    log warn fetch-subawards "$month: skipped; rerun later to fill it in"
    skipped+=("$month")
    month="$next"
    continue
  fi
  curl -sfL "$file_url" -o "$dir.zip"
  mkdir -p "$dir"
  unzip -oq "$dir.zip" -d "$dir"
  rm "$dir.zip"
  log info fetch-subawards "$month: downloaded" rows=$(($(cat "$dir"/*.csv | wc -l) - 1))
  month="$next"
done
if (( ${#skipped[@]} )); then
  log warn fetch-subawards "skipped: ${skipped[*]}"
  exit 1
fi
