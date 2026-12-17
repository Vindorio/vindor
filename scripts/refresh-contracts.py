#!/usr/bin/env python3
"""Turn SAM.gov's public Contract Opportunities file into contracts the app reads.

Two modes:

    scripts/refresh-contracts.py --all      # every open notice -> data/notices.jsonl
                                            # and who won what   -> data/awards.jsonl
    scripts/refresh-contracts.py            # a small sample    -> vindor-server/priv/seed/contracts.jsonl

`--all` is the daily one (`make pull` then `make ingest`): every active
solicitation, combined synopsis, sources sought and presolicitation whose
deadline is today or later, the newest version of each. It also writes the
award notices in the file: who won, when, and under which award number. The
award amount is not read: Vindor keeps no prices.

The sample keeps notices in the NAICS codes the seed partners work in whose
deadline is at least 4 days away, and takes up to 40 per NAICS code.

Either mode takes a file to read as its last argument:

    scripts/refresh-contracts.py [--all] FILE.csv

If vindor-atproto is checked out next door and has the file, that copy is
used. Otherwise the file (about 200 MB) is downloaded to data/.
"""

import csv
import datetime
import html
import json
import os
import pathlib
import random
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "vindor-server/priv/seed/contracts.jsonl"
ALL_OUT = ROOT / "data/notices.jsonl"
AWARDS_OUT = ROOT / "data/awards.jsonl"
ALL = "--all" in sys.argv[1:]
ARGS = [a for a in sys.argv[1:] if a != "--all"]
URL = (
    "https://sam.gov/api/prod/fileextractservices/v1/api/download/"
    "Contract%20Opportunities/datagov/ContractOpportunitiesFullCSV.csv?privacy=Public"
)
NAICS = (
    "541512", "541511", "541519", "541330", "541340", "541611",
    "561720", "561740", "236220", "238210", "238990",
)
TYPES = {"Solicitation", "Combined Synopsis/Solicitation", "Sources Sought", "Presolicitation"}
PER_NAICS = 40


def source():
    if ARGS:
        return pathlib.Path(ARGS[0])
    pulled = ROOT / "data/opportunities.utf8.csv"
    if pulled.exists():
        return pulled
    atproto = pathlib.Path(os.environ.get("VINDOR_LEGACY_REPO", pathlib.Path.home() / "github/vindor/atproto"))
    neighbour = atproto / "data/opportunities.utf8.csv"
    if neighbour.exists():
        return neighbour
    local = ROOT / "data/opportunities.csv"
    if not local.exists():
        local.parent.mkdir(exist_ok=True)
        print(f"downloading {URL}")
        subprocess.run(["curl", "-sfL", URL, "-o", str(local)], check=True)
    return local


def award_row(r):
    """An award notice that names one winner and a real date, or None."""
    awardee = re.sub(r"\s+", " ", r["Awardee"] or "").strip()
    date = (r["AwardDate"] or "")[:10]
    if not awardee or awardee.lower().startswith("multiple"):
        return None
    if not re.fullmatch(r"20\d\d-\d\d-\d\d", date) or date > datetime.date.today().isoformat():
        return None
    return {
        "id": r["NoticeId"],
        "title": r["Title"].strip(),
        "solicitation": (r["Sol#"] or "").strip(),
        "agency": (r["Department/Ind.Agency"] or "").strip(),
        "office": (r["Office"] or "").strip(),
        "naics": r["NaicsCode"] or "",
        "state": r["PopState"] or "",
        "awardee": awardee,
        "award_date": date,
        "award_number": (r["AwardNumber"] or "").strip(),
        "link": r["Link"],
    }


def main():
    path = source()
    ahead = 0 if ALL else 4
    earliest = (datetime.date.today() + datetime.timedelta(days=ahead)).isoformat()
    csv.field_size_limit(10**9)
    newest = {}
    awards = {}
    # SAM.gov publishes the file as Windows-1252; vindor-atproto's copy is UTF-8.
    encoding = "utf-8" if "utf8" in path.name else "cp1252"
    with open(path, encoding=encoding, errors="replace", newline="") as f:
        for r in csv.DictReader(f):
            if ALL and r["Type"] == "Award Notice":
                award = award_row(r)
                if award:
                    awards[award["id"]] = award
                continue
            if r["Active"] != "Yes" or r["Type"] not in TYPES:
                continue
            if r["ResponseDeadLine"][:10] < earliest:
                continue
            if not ALL and not r["NaicsCode"].startswith(NAICS):
                continue
            text = re.sub(r"<[^>]+>", " ", html.unescape(r["Description"] or ""))
            text = re.sub(r"\s+", " ", text).strip()
            if len(text) < 200:
                continue
            key = (r["Sol#"] or "").strip() or r["Title"].strip().lower()
            row = {
                "id": r["NoticeId"],
                "title": r["Title"].strip(),
                "agency": (r["Department/Ind.Agency"] or "").strip(),
                "office": (r["Office"] or "").strip(),
                "type": r["Type"],
                "naics": r["NaicsCode"],
                "set_aside": r["SetASideCode"] or "",
                "set_aside_label": r["SetASide"] or "None",
                "state": r["PopState"] or "",
                "deadline": r["ResponseDeadLine"][:10],
                "link": r["Link"],
                "description": text[:2000],
                # For the finder and the public pages (`vindor/finder/store`).
                "posted": r["PostedDate"][:10],
                "solicitation": (r["Sol#"] or "").strip(),
                "city": (r["PopCity"] or "").strip(),
                "psc": (r["ClassificationCode"] or "").strip(),
                "_posted": r["PostedDate"],
            }
            # The rest of the text, read for wording and not stored.
            if ALL and len(text) > 2000:
                row["more"] = text[2000:20000]
            if key not in newest or row["_posted"] > newest[key]["_posted"]:
                newest[key] = row

    seen, by_naics = set(), {}
    for row in sorted(newest.values(), key=lambda r: r["_posted"], reverse=True):
        title = row["title"].lower()
        if title in seen and not ALL:
            continue
        seen.add(title)
        del row["_posted"]
        by_naics.setdefault(row["naics"], []).append(row)

    if ALL:
        out = [row for rows in by_naics.values() for row in rows]
        ALL_OUT.parent.mkdir(exist_ok=True)
        with open(ALL_OUT, "w") as f:
            for row in out:
                f.write(json.dumps(row) + "\n")
        print(f"{len(out)} open notices from {path} (deadline {earliest} or later) -> {ALL_OUT.relative_to(ROOT)}")
        with open(AWARDS_OUT, "w") as f:
            for row in awards.values():
                f.write(json.dumps(row) + "\n")
        print(f"{len(awards)} award notices -> {AWARDS_OUT.relative_to(ROOT)}")
        return

    random.seed(7)
    out = []
    for naics, rows in sorted(by_naics.items()):
        random.shuffle(rows)
        out += rows[:PER_NAICS]
    with open(OUT, "w") as f:
        for row in out:
            f.write(json.dumps(row) + "\n")
    print(f"{len(out)} contracts from {path} (deadline {earliest} or later) -> {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
