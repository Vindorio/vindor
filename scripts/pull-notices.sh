#!/usr/bin/env bash
# Download today's SAM.gov Contract Opportunities file (public, no key, about
# 200 MB) and turn it into data/notices.jsonl, every open notice. `make
# ingest` then loads that into the database.
#
# The download and the checks follow vindor-atproto's scripts/refresh.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p data
tmp=data/opportunities.download.csv

echo "downloading the SAM.gov opportunities file"
curl -sfL 'https://sam.gov/api/prod/fileextractservices/v1/api/download/Contract%20Opportunities/datagov/ContractOpportunitiesFullCSV.csv?privacy=Public' -o "$tmp"

# A short file means the download stopped part-way: keep yesterday's.
size=$(stat -c %s "$tmp")
if [ "$size" -lt 50000000 ]; then
  echo "the download is only $size bytes; keeping the previous file" >&2
  rm -f "$tmp"
  exit 1
fi

# SAM.gov publishes Windows-1252; everything after this reads UTF-8.
iconv -c -f WINDOWS-1252 -t UTF-8 "$tmp" > data/opportunities.utf8.csv
rm -f "$tmp"
echo "downloaded $size bytes"

python3 scripts/refresh-contracts.py --all data/opportunities.utf8.csv

# On the hosted site the 200 MB file is not needed once the notices are out,
# and while it sits on the volume its pages count against the memory limit.
# VGJ_DROP_CSV is the old name of VINDOR_DROP_CSV; a host may still set it.
if [ -n "${VINDOR_DROP_CSV:-${VGJ_DROP_CSV:-}}" ]; then
  rm -f data/opportunities.utf8.csv
fi
