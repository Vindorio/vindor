#!/usr/bin/env python3
"""Check the name-match labels that Jev disputes.

    scripts/check-names.py

A same-UEI pair is the same entity by definition. A two-UEI pair is labelled
"different", and that can be wrong: one company can hold two registrations.
scripts/build-names-eval.py marks the two-UEI pairs that Jev reads as the
same company; this shows each one with both sides' address and parent from
vindor-server/stats.db and asks for your verdict. Your answer becomes the label.
Answers are saved after every row, so quitting loses nothing.

    y  same company       n  different companies
    s  skip for now       q  quit
"""

import json
import pathlib
import sqlite3

ROOT = pathlib.Path(__file__).resolve().parent.parent
FILE = ROOT / "vindor-server" / "priv" / "eval" / "names.jsonl"
DB = ROOT / "vindor-server" / "stats.db"


def evidence(db, uei):
    found = db.execute(
        "select address, city, state, parent_uei, parent_name from fed_recipient where uei = ?",
        (uei,),
    ).fetchone()
    if not found:
        return ["no recipient record: the name comes from an award or a parent field"]
    address, city, state, parent_uei, parent_name = found
    lines = [f"{address}, {city}, {state}"]
    if parent_uei and parent_uei != uei:
        lines.append(f"parent: {parent_name} ({parent_uei})")
    else:
        lines.append("no parent on record")
    return lines


def main():
    db = sqlite3.connect(DB)
    rows = [json.loads(line) for line in FILE.read_text().splitlines() if line.strip()]
    todo = [r for r in rows if r["sample"] and not r["checked"]]
    print(f"{len(todo)} to check\n")

    changed = 0
    for i, r in enumerate(todo, 1):
        print(f"[{i}/{len(todo)}] two registrations. One company, or two?")
        for side, name, uei in (("A", r["a"], r["uei_a"]), ("B", r["b"], r["uei_b"])):
            print(f"  {side}  {name}   ({uei})")
            for line in evidence(db, uei):
                print(f"       {line}")
        answer = ""
        while answer not in ("y", "n", "s", "q"):
            answer = input("  same company? [y/n/s/q] ").strip().lower()
        if answer == "q":
            break
        if answer == "s":
            print()
            continue
        verdict = answer == "y"
        if verdict != r["expect"]:
            changed += 1
            r["why"] = input("  one line on why: ").strip()
        r["expect"] = verdict
        r["checked"] = True
        FILE.write_text("".join(json.dumps(x, ensure_ascii=False) + "\n" for x in rows))
        print()

    left = sum(1 for r in rows if r["sample"] and not r["checked"])
    print(f"done: {changed} labels changed this time, {left} left to check")


if __name__ == "__main__":
    main()
