#!/usr/bin/env python3
"""Build graph.db, the contract graph the server reads: who won what, who
subbed to whom, who mentors whom (docs/prd/finder-and-graph.md, stage C2).

    python3 -I scripts/build-graph.py [--data data] [--out data/graph.db]

Reads, under the data folder:
    awards-YYYY-MM.csv        prime contract transactions (scripts/fetch-awards.sh)
    subawards-YYYY-MM/*.csv   subaward reports           (scripts/fetch-subawards.sh)
    mentors-YYYY-MM-DD.xlsx   SBA's mentor list, newest  (scripts/fetch-mentors.sh)

Writes the whole file again each time, beside the old one, and swaps it in
when it is complete. A few minutes on a laptop. Standard library only.

No dollar column is read. From SBA's sheet only names, UEIs, NAICS, states,
certifications and the approval date are kept; it also lists phone numbers
and street addresses, and those are never loaded.

The tables are in vindor-server/priv/graph/schema.sql. Vectors are added
afterwards by `make graph-vectors`.
"""

import argparse
import csv
import datetime
import glob
import os
import re
import sqlite3
import sys
import time
import zipfile
from xml.etree import ElementTree

HERE = os.path.dirname(os.path.abspath(__file__))
SQL = os.path.join(HERE, "..", "vindor-server", "priv", "graph")
# Shorter than this, or a single word, says nothing about the work.
MIN_TEXT = 12
MAX_TEXT = 2000
SPACE = re.compile(r"\s+")


def log(message):
    now = datetime.datetime.now(datetime.timezone.utc)
    print(f"{now:%Y-%m-%dT%H:%M:%S}Z INFO  build-graph  {message}", file=sys.stderr, flush=True)


def day(value):
    """'2028-02-28 00:00:00' -> '2028-02-28'; anything else that isn't a day -> ''."""
    value = (value or "")[:10]
    return value if re.fullmatch(r"\d{4}-\d{2}-\d{2}", value) else ""


class Texts:
    """Each distinct description once, with the kinds of row that use it."""

    AWARD, SUB = 1, 2

    def __init__(self):
        self.ids = {}
        self.kinds = []

    def id(self, raw, kind):
        text = SPACE.sub(" ", (raw or "").strip())[:MAX_TEXT]
        if len(text) < MIN_TEXT or " " not in text:
            return None
        found = self.ids.get(text)
        if found is None:
            found = len(self.kinds) + 1
            self.ids[text] = found
            self.kinds.append(kind)
        else:
            self.kinds[found - 1] |= kind
        return found


class Companies:
    """What the files say about each UEI. An award row beats a subaward row,
    and a newer award beats an older one. "Small" is what the newest award
    that says anything says: a contracting officer decides it award by
    award, and a firm that was small on one award years ago is not a small
    business today. A company seen only in subaward rows is small if any of
    them says so."""

    def __init__(self):
        self.rows = {}

    def from_award(self, uei, name, dba, parent_uei, parent_name, state, small, date):
        if not uei:
            return
        row = self.rows.get(uei)
        if row is None:
            # The last two are the dates of the newest award, and of the
            # newest one that gave a size.
            row = self.rows[uei] = [uei, name, dba, parent_uei, parent_name, state, None, date, ""]
        elif row[7] == "" or date >= row[7]:
            row[1:6] = [name, dba, parent_uei, parent_name, state]
            row[7] = date
        if small is not None and date >= row[8]:
            row[6] = small
            row[8] = date

    def from_sub(self, uei, name, dba, parent_uei, parent_name, state, small):
        if not uei or not name:
            return
        row = self.rows.get(uei)
        if row is None:
            self.rows[uei] = [uei, name, dba, parent_uei, parent_name, state, small, "", ""]
        elif row[7] == "":
            # Only subaward rows so far: fill what is missing.
            row[2] = row[2] or dba
            row[3] = row[3] or parent_uei
            row[4] = row[4] or parent_name
            row[5] = row[5] or state
            if small is not None:
                row[6] = max(row[6] or 0, small)


def read_csv(path):
    with open(path, newline="", encoding="utf-8", errors="replace") as handle:
        yield from csv.DictReader(handle)


def load_awards(db, data, texts, companies, offices):
    files = sorted(glob.glob(os.path.join(data, "awards-*.csv")))
    rows = 0
    for path in files:
        batch = []
        for r in read_csv(path):
            rows += 1
            key = r["contract_award_unique_key"]
            date = day(r["action_date"])
            if not key or not date:
                continue
            uei = r["recipient_uei"].strip()
            size = r["contracting_officers_determination_of_business_size"]
            small = 1 if size == "SMALL BUSINESS" else 0 if size else None
            offers = r["number_of_offers_received"]
            office = r["awarding_office_code"].strip()
            if office and office not in offices:
                offices[office] = (
                    office,
                    r["awarding_office_name"],
                    r["awarding_sub_agency_name"],
                    r["awarding_agency_name"],
                )
            companies.from_award(
                uei,
                r["recipient_name"],
                r["recipient_doing_business_as_name"],
                r["recipient_parent_uei"],
                r["recipient_parent_name"],
                r["recipient_state_code"],
                small,
                date,
            )
            batch.append(
                (
                    key,
                    r["award_id_piid"],
                    r["parent_award_id_piid"],
                    date,
                    day(r["period_of_performance_start_date"]),
                    day(r["period_of_performance_current_end_date"]),
                    day(r["period_of_performance_potential_end_date"]),
                    office,
                    uei,
                    None if uei else r["recipient_name"],
                    r["naics_code"],
                    r["product_or_service_code"],
                    texts.id(
                        r["prime_award_base_transaction_description"]
                        or r["transaction_description"],
                        Texts.AWARD,
                    ),
                    r["solicitation_identifier"],
                    r["type_of_set_aside_code"],
                    int(offers) if offers.isdigit() else None,
                    r["extent_competed_code"],
                    small,
                    r["award_type_code"],
                    r["type_of_idc"],
                )
            )
        # One award has many transactions; the newest says how it stands.
        db.executemany(
            "insert into awards values (null," + ",".join("?" * 20) + ") "
            "on conflict (key) do update set "
            "piid = excluded.piid, parent_piid = excluded.parent_piid, "
            "last_action_date = excluded.last_action_date, "
            "start_date = excluded.start_date, "
            "current_end_date = excluded.current_end_date, "
            "potential_end_date = excluded.potential_end_date, "
            "office_code = excluded.office_code, "
            "recipient_uei = excluded.recipient_uei, "
            "recipient_name = excluded.recipient_name, naics = excluded.naics, "
            "psc = excluded.psc, text_id = excluded.text_id, "
            "solicitation_id = excluded.solicitation_id, "
            "set_aside = excluded.set_aside, offers = excluded.offers, "
            "extent_competed = excluded.extent_competed, small = excluded.small, "
            "award_type = excluded.award_type, idv_type = excluded.idv_type "
            "where excluded.last_action_date >= awards.last_action_date",
            batch,
        )
        db.commit()
    return len(files), rows


def is_small(business_types):
    """SAM business types are a list such as "WOMEN-OWNED SMALL BUSINESS,
    LIMITED LIABILITY COMPANY"."""
    return 1 if "SMALL" in (business_types or "").upper() else 0


def load_subawards(db, data, texts, companies, offices):
    files = sorted(glob.glob(os.path.join(data, "subawards-*", "*.csv")))
    rows = kept = 0
    seen = set()
    # The prime award of each subaward, once: key -> row, newest report wins.
    primes = {}
    for path in files:
        batch = []
        for r in read_csv(path):
            rows += 1
            prime_key = r["prime_award_unique_key"]
            report = r.get("subaward_sam_report_id") or ""
            number = r.get("subaward_number") or ""
            if report:
                ref = "sam-report:" + report
            elif number:
                ref = prime_key + "/" + number
            else:
                continue
            if (
                not prime_key
                or ref in seen
                or not r["subawardee_name"]
                or not r["prime_awardee_name"]
            ):
                continue
            seen.add(ref)
            kept += 1
            prime, sub = r["prime_awardee_uei"].strip(), r["subawardee_uei"].strip()
            small = is_small(r.get("subawardee_business_types"))
            office = r["prime_award_awarding_office_code"].strip()
            date = day(r["subaward_action_date"])
            if office and office not in offices:
                offices[office] = (
                    office,
                    r["prime_award_awarding_office_name"],
                    r["prime_award_awarding_sub_agency_name"],
                    r["prime_award_awarding_agency_name"],
                )
            companies.from_sub(
                prime,
                r["prime_awardee_name"],
                r["prime_awardee_dba_name"],
                r["prime_awardee_parent_uei"],
                r["prime_awardee_parent_name"],
                r.get("prime_awardee_state_code", ""),
                None,
            )
            companies.from_sub(
                sub,
                r["subawardee_name"],
                r["subawardee_dba_name"],
                r["subawardee_parent_uei"],
                r["subawardee_parent_name"],
                r["subawardee_state_code"],
                small,
            )
            award = primes.get(prime_key)
            if award is None or date >= award[-1]:
                number_of = award[0] if award else len(primes) + 1
                primes[prime_key] = (
                    number_of,
                    prime_key,
                    prime,
                    None if prime else r["prime_awardee_name"],
                    r["prime_award_piid"],
                    r["prime_award_parent_piid"],
                    r["prime_award_naics_code"],
                    office,
                    texts.id(r["prime_award_base_transaction_description"], 0),
                    day(r["prime_award_period_of_performance_potential_end_date"]),
                    date,
                )
            batch.append(
                (
                    ref,
                    primes[prime_key][0],
                    sub,
                    None if sub else r["subawardee_name"],
                    date,
                    r["subawardee_state_code"],
                    small,
                    texts.id(r["subaward_description"], Texts.SUB),
                )
            )
        db.executemany(
            "insert into sub_edges values (null," + ",".join("?" * 8) + ")", batch
        )
        db.commit()
    db.executemany(
        "insert into sub_awards values (" + ",".join("?" * 10) + ")",
        (row[:10] for row in primes.values()),
    )
    db.commit()
    return len(files), rows, kept


# --- SBA's mentor list (an .xlsx: a zip of XML) ----------------------------------

NS = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
MENTOR_FIELDS = {
    "Date Approved": "approved",
    "NAICS": "naics",
    "Protégé": "protege",
    "Protégé Unique Entity ID": "protege_uei",
    "Protégé State": "protege_state",
    "Mentor": "mentor",
    "Mentor Unique Entity ID": "mentor_uei",
    "Mentor’s State": "mentor_state",
    "Mentor's State": "mentor_state",
    "Cert Type": "certs",
}


def sheet_rows(path):
    """The first sheet's rows, each a dict of column letters to text."""
    with zipfile.ZipFile(path) as book:
        shared = []
        if "xl/sharedStrings.xml" in book.namelist():
            root = ElementTree.fromstring(book.read("xl/sharedStrings.xml"))
            for item in root.findall("m:si", NS):
                shared.append("".join(t.text or "" for t in item.iter("{%s}t" % NS["m"])))
        sheets = sorted(n for n in book.namelist() if re.fullmatch(r"xl/worksheets/sheet\d+\.xml", n))
        root = ElementTree.fromstring(book.read(sheets[0]))
        for row in root.iter("{%s}row" % NS["m"]):
            cells = {}
            for cell in row.findall("m:c", NS):
                column = re.match(r"[A-Z]+", cell.get("r", "")).group(0)
                kind = cell.get("t")
                if kind == "inlineStr":
                    value = "".join(t.text or "" for t in cell.iter("{%s}t" % NS["m"]))
                else:
                    raw = cell.findtext("m:v", default="", namespaces=NS)
                    value = shared[int(raw)] if kind == "s" and raw else raw
                cells[column] = value.strip()
            yield cells


def excel_date(raw):
    """Excel keeps a date as days since 1899-12-30."""
    try:
        serial = int(float(raw))
    except ValueError:
        return day(raw)
    return (datetime.date(1899, 12, 30) + datetime.timedelta(days=serial)).isoformat()


def load_mentors(db, data):
    files = sorted(glob.glob(os.path.join(data, "mentors-*.xlsx")))
    if not files:
        return "", 0
    path = files[-1]
    snapshot = re.search(r"mentors-(\d{4}-\d{2}-\d{2})", path).group(1)
    names, kept = None, {}
    for cells in sheet_rows(path):
        if names is None:
            # Rows above the header are titles.
            if "Mentor Unique Entity ID" in cells.values():
                names = {c: MENTOR_FIELDS[v] for c, v in cells.items() if v in MENTOR_FIELDS}
            continue
        row = {names[c]: v for c, v in cells.items() if c in names and v}
        if not row.get("mentor_uei") or not row.get("protege_uei"):
            continue
        row["approved"] = excel_date(row.get("approved", ""))
        key = "/".join(
            [row["mentor_uei"], row["protege_uei"], row.get("naics", ""), row["approved"]]
        )
        kept[key] = (
            key,
            row["approved"],
            row.get("naics", ""),
            row["mentor_uei"],
            row.get("mentor", ""),
            row.get("mentor_state", ""),
            row["protege_uei"],
            row.get("protege", ""),
            row.get("protege_state", ""),
            row.get("certs", ""),
        )
    db.executemany(
        "insert into mentor_agreements values (" + ",".join("?" * 10) + ")", kept.values()
    )
    db.commit()
    return snapshot, len(kept)


def months(data):
    """The first and last month there is a file for, of each kind."""
    found = {}
    for kind, pattern in (("awards", "awards-*.csv"), ("subawards", "subawards-*")):
        names = sorted(
            m.group(1)
            for m in (re.search(r"-(\d{4}-\d{2})", os.path.basename(p)) for p in glob.glob(os.path.join(data, pattern)))
            if m
        )
        found[kind] = (names[0], names[-1]) if names else ("", "")
    return found


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--data", default="data")
    parser.add_argument("--out", default=None)
    args = parser.parse_args()
    out = args.out or os.path.join(args.data, "graph.db")
    part = out + ".part"
    for stale in (part, part + "-journal"):
        if os.path.exists(stale):
            os.remove(stale)
    csv.field_size_limit(1 << 30)
    started = time.time()
    db = sqlite3.connect(part)
    db.executescript("pragma journal_mode = off; pragma synchronous = off;")
    with open(os.path.join(SQL, "schema.sql"), encoding="utf-8") as handle:
        db.executescript(handle.read())

    texts, companies, offices = Texts(), Companies(), {}
    award_files, award_rows = load_awards(db, args.data, texts, companies, offices)
    awards = db.execute("select count(*) from awards").fetchone()[0]
    log(f"awards: {award_files} files, {award_rows} transactions, {awards} awards")
    sub_files, sub_rows, subs = load_subawards(db, args.data, texts, companies, offices)
    log(f"subawards: {sub_files} files, {sub_rows} rows, {subs} kept")
    snapshot, mentors = load_mentors(db, args.data)
    log(f"mentor agreements: {mentors} (list of {snapshot or 'none'})")

    db.executemany(
        "insert into texts (id, text, kind) values (?, ?, ?)",
        ((i, text, texts.kinds[i - 1]) for text, i in texts.ids.items()),
    )
    db.executemany("insert into offices values (?, ?, ?, ?)", offices.values())
    db.executemany(
        "insert into companies (uei, name, dba, parent_uei, parent_name, state, small) "
        "values (?, ?, ?, ?, ?, ?, ?)",
        (row[:7] for row in companies.rows.values()),
    )
    db.commit()
    with open(os.path.join(SQL, "indexes.sql"), encoding="utf-8") as handle:
        db.executescript(handle.read())
    db.executescript(
        """
        -- An award's older transactions may have had other words.
        delete from texts where id not in (
          select text_id from awards where text_id is not null
          union select text_id from sub_edges where text_id is not null
          union select text_id from sub_awards where text_id is not null);
        update companies set awards = c.n from (
          select recipient_uei as uei, count(*) as n from awards
          where recipient_uei <> '' group by 1) c where c.uei = companies.uei;
        update companies set subs_out = c.n from (
          select w.prime_uei as uei, count(*) as n
          from sub_edges s join sub_awards w on w.id = s.award
          where w.prime_uei <> '' group by 1) c where c.uei = companies.uei;
        update companies set subs_in = c.n from (
          select sub_uei as uei, count(*) as n from sub_edges
          where sub_uei <> '' group by 1) c where c.uei = companies.uei;
        -- A company whose only award was later re-filed under another UEI.
        delete from companies where awards = 0 and subs_out = 0 and subs_in = 0;
        insert into texts_fts (texts_fts) values ('rebuild');
        insert into texts_fts (texts_fts) values ('optimize');
        """
    )
    count = lambda table: db.execute(f"select count(*) from {table}").fetchone()[0]
    span = months(args.data)
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    meta = {
        "schema": "1",
        "built_at": now,
        "awards": count("awards"),
        "sub_edges": count("sub_edges"),
        "sub_awards": count("sub_awards"),
        "companies": count("companies"),
        "offices": count("offices"),
        "texts": count("texts"),
        "mentor_agreements": mentors,
        "mentors_snapshot": snapshot,
        "awards_from": span["awards"][0],
        "awards_to": span["awards"][1],
        "subawards_from": span["subawards"][0],
        "subawards_to": span["subawards"][1],
    }
    db.executemany("insert into meta values (?, ?)", ((k, str(v)) for k, v in meta.items()))
    db.commit()
    db.execute("pragma optimize")
    db.close()
    os.replace(part, out)
    log(
        f"{out}: {os.path.getsize(out) / 1e6:.0f} MB, {meta['awards']} awards, "
        f"{meta['sub_edges']} subawards, {meta['companies']} companies, "
        f"{meta['texts']} descriptions, in {time.time() - started:.0f} s"
    )


if __name__ == "__main__":
    main()
