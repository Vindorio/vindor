#!/usr/bin/env python3
"""Build the name-match eval set (E1 in docs/prd/model-evals.md).

    scripts/build-names-eval.py          # vindor-server/stats.db -> vindor-server/priv/eval/names.jsonl

Each row is two company names and whether they are the same registered entity.
The labels come from USAspending's own identifiers, not from a model:

- same UEI under two spellings            -> expect true  (kind "spelling" or "rename")
- a recipient and its parent, two UEIs    -> expect false (kind "parent_child")
- two UEIs whose names share most words   -> expect false (kind "near")
- two UEIs picked at random               -> expect false (kind "random")

One UEI is one registration, so a same-UEI pair is the same entity by
definition and needs no check. Two UEIs can still be one company, so those
labels can be wrong. Jev picks the ones a person should look at: a two-UEI
pair is marked `"sample": true` when Jev's saved reading
(vindor-server/priv/eval/results/names-jev.jsonl, from `make eval-names`) says
"same" at 50% or more. scripts/check-names.py shows those with each side's
address and parent. Rows already checked keep their verdict when this is
rerun.

The cost of letting Jev choose: a wrong label that Jev agrees with is never
looked at, and Jev is scored as right on it.

Two names that normalise to the same text under different UEIs are left out:
the data can't say which way they go.
"""

import itertools
import json
import pathlib
import random
import re
import sqlite3

ROOT = pathlib.Path(__file__).resolve().parent.parent
DB = ROOT / "vindor-server" / "stats.db"
OUT = ROOT / "vindor-server" / "priv" / "eval" / "names.jsonl"
JEV = ROOT / "vindor-server" / "priv" / "eval" / "results" / "names-jev.jsonl"

SEED = 20261208
POSITIVES = 100
PARENT_CHILD = 30
NEAR = 50
RANDOM = 20

SUFFIXES = {
    "INC", "INCORPORATED", "LLC", "LC", "LLP", "LP", "CO", "COMPANY", "CORP",
    "CORPORATION", "LTD", "LIMITED", "THE", "PLLC", "PC",
}


def tokens(name: str) -> list[str]:
    text = name.upper().replace("&", " AND ")
    text = re.sub(r"\bL\.?\s?L\.?\s?C\b\.?", " LLC ", text)
    text = re.sub(r"[^A-Z0-9 ]", " ", text)
    return [t for t in text.split() if t not in SUFFIXES]


def normalise(name: str) -> str:
    return " ".join(tokens(name))


def jaccard(a: str, b: str) -> float:
    x, y = set(tokens(a)), set(tokens(b))
    return len(x & y) / len(x | y) if x | y else 0.0


def load() -> tuple[dict[str, set[str]], list[tuple[str, str, str, str]]]:
    """Every raw name seen for each UEI, and (uei, name, parent_uei, parent_name)."""
    db = sqlite3.connect(DB)
    names: dict[str, set[str]] = {}
    parents = []
    for uei, name, parent_uei, parent_name, alternates in db.execute(
        "select uei, name, parent_uei, parent_name, alternate_names from fed_recipient"
    ):
        names.setdefault(uei, set()).add(name.strip())
        for alt in json.loads(alternates or "[]"):
            names[uei].add(" ".join(alt.split()))
        if parent_uei and parent_uei != uei and parent_name:
            parents.append((uei, name.strip(), parent_uei, parent_name.strip()))
    for uei, name in db.execute(
        "select sub_uei, sub_name from fed_subaward union select prime_uei, prime_name from fed_subaward"
    ):
        if uei and name:
            names.setdefault(uei, set()).add(" ".join(name.split()))
    return names, parents


def row(a, b, expect, kind, uei_a, uei_b):
    return {"a": a, "b": b, "expect": expect, "kind": kind, "uei_a": uei_a, "uei_b": uei_b,
            "sample": False, "checked": False, "why": ""}


def positives(names, rng):
    """One pair per UEI: its two least alike spellings."""
    renames, spellings = [], []
    for uei in sorted(names):
        variants = sorted(names[uei])
        if len(variants) < 2:
            continue
        a, b = min(itertools.combinations(variants, 2), key=lambda p: (jaccard(*p), p))
        if normalise(a) == normalise(b):
            spellings.append(row(a, b, True, "spelling", uei, uei))
        else:
            renames.append(row(a, b, True, "rename", uei, uei))
    rng.shuffle(renames)
    rng.shuffle(spellings)
    picked = renames[: POSITIVES * 6 // 10]
    return picked + spellings[: POSITIVES - len(picked)]


def negatives(names, parents, rng):
    canonical = {uei: sorted(v)[0] for uei, v in names.items()}

    related = [
        row(name, parent_name, False, "parent_child", uei, parent_uei)
        for uei, name, parent_uei, parent_name in sorted(parents)
        if normalise(name) != normalise(parent_name)
    ]
    rng.shuffle(related)
    related = related[:PARENT_CHILD]
    taken = {frozenset((r["uei_a"], r["uei_b"])) for r in related}

    near, seen = [], set()
    for (u1, n1), (u2, n2) in itertools.combinations(sorted(canonical.items()), 2):
        if frozenset((u1, u2)) in taken or normalise(n1) == normalise(n2):
            continue
        # Several UEIs can carry one name; keep each pair of names once.
        pair = frozenset((normalise(n1), normalise(n2)))
        score = jaccard(n1, n2)
        if score >= 0.4 and pair not in seen:
            seen.add(pair)
            near.append((score, row(n1, n2, False, "near", u1, u2)))
    near.sort(key=lambda p: (-p[0], p[1]["a"], p[1]["b"]))
    near = [r for _, r in near[:NEAR]]

    ueis = sorted(canonical)
    far = []
    while len(far) < RANDOM:
        u1, u2 = rng.sample(ueis, 2)
        if jaccard(canonical[u1], canonical[u2]) == 0:
            far.append(row(canonical[u1], canonical[u2], False, "random", u1, u2))
    return related + near + far


def keep_verdicts(rows):
    """Carry over `checked`, `expect` and `why` from rows a person already checked."""
    if not OUT.exists():
        return
    old = {}
    for line in OUT.read_text().splitlines():
        if line.strip():
            r = json.loads(line)
            if r.get("checked"):
                old[(r["a"], r["b"])] = r
    for r in rows:
        seen = old.get((r["a"], r["b"]))
        if seen:
            r.update(checked=True, expect=seen["expect"], why=seen.get("why", ""))


def main():
    rng = random.Random(SEED)
    names, parents = load()
    rows = positives(names, rng) + negatives(names, parents, rng)

    by_kind: dict[str, list[dict]] = {}
    for r in rows:
        by_kind.setdefault(r["kind"], []).append(r)
    # A person checks the two-UEI pairs that Jev reads as the same company.
    readings = {}
    if JEV.exists():
        for line in JEV.read_text().splitlines():
            if line.strip():
                reading = json.loads(line)
                readings[(reading["a"], reading["b"])] = reading["p"]
    for r in rows:
        r["sample"] = r["uei_a"] != r["uei_b"] and readings.get((r["a"], r["b"]), 0.0) >= 0.5

    keep_verdicts(rows)
    OUT.write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows))

    print(f"wrote {len(rows)} pairs to {OUT.relative_to(ROOT)}")
    for kind in sorted(by_kind):
        print(f"  {kind:13} {len(by_kind[kind])}")
    if not readings:
        print("  no Jev readings yet: run `make eval-names`, then this again")
    todo = sum(r["sample"] and not r["checked"] for r in rows)
    print(f"  Jev disputes {sum(r['sample'] for r in rows)} two-UEI labels, {todo} left to check")


if __name__ == "__main__":
    main()
