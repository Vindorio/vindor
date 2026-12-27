title: Data and vectors
description: Where Vindor's data comes from, how often it refreshes, what's deliberately left out, and how to download or rebuild the vectors it searches with.
status: mixed
---
Everything Vindor shows is built from data that's already public. This page lists each source,
how fresh it's kept, what Vindor leaves out on purpose, and how the vector search behind
"find by meaning" is built and published so you can check or rebuild it yourself.

## The sources

| Source | What Vindor takes from it | No key needed |
|---|---|---|
| SAM.gov's Contract Opportunities file | Every open notice: title, agency, NAICS code, set-aside, deadline, description | Yes |
| SAM.gov's award notices (same file) | Who won a notice, when, and under which award number — no dollar amount | Yes |
| USAspending's award data | Prime contract awards, joined by Unique Entity ID (UEI) | Yes |
| USAspending's subaward data | Who subcontracts to whom, from subaward reports | Yes |
| SBA's mentor-protégé list | Which companies are approved mentors, and their protégés | Yes |

SAM.gov, USAspending and SBA all publish these without requiring a key. Vindor adds nothing to
them beyond joining them together and making them searchable; it doesn't collect anything that
wasn't already a public record somewhere.

## The daily refresh

A running copy pulls SAM.gov's open-notice file once a day, at 06:15 New York time. That one
pull (`make pull`, under the hood) downloads the file, and the step after it (`make ingest`)
brings the database in line: a notice not seen before gets a first-seen time, one whose text
changed gets embedded again, and one past its deadline or missing from the list gets closed. If
more than a fifth of notices vanish from a single download, none of them are closed — that
pattern means a bad download, not a busy day for the government. The award notices in the same
file are kept even after SAM.gov stops listing them.

> **Being built.** The contract graph is not loaded on vindor.io yet. Until it is,
> `/vectors/evidence.jsonl` answers 404 there and the graph queries answer 503; the rest of
> this page is live.

The contract graph (awards, subawards, mentor agreements) isn't refreshed daily the same way; it
is rebuilt from USAspending and SBA's files on a slower, manual cycle, because those files are
larger and don't change as often.

## What's left out

- **No dollar amount is stored in the contract graph, anywhere.** An award's size is used once,
  while building the graph, only to decide whether a row is worth keeping at all — the file the
  build reads from is too large to keep whole. No dollar column is written, and nothing is read
  from USAspending's subaward files or SBA's mentor list that identifies a phone number or a
  street address.
- **No street address is kept on award notices either** — only who won, when, and the award
  number.
- Award notices older than SAM.gov's own listing window are kept, because SAM.gov stops
  listing a notice's award notice after a while and Vindor doesn't want to lose that record of
  who won.

This is the same "no prices" rule that runs through the whole site: Vindor answers who, what
and when, never how much.

## The vectors

Vindor finds notices, award descriptions and subaward descriptions by meaning, not by matching
words exactly. A search's words, and every notice or description, become a vector: 256 numbers
that point in roughly the same direction for two texts about the same kind of work.

- **Model:** [Model2Vec](https://github.com/MinishLab/model2vec)'s `blink-8M`, cut to 256
  dimensions, an open (MIT-licensed) model that's just a lookup table — no network to run, just
  a tokenizer and one table of word-piece vectors.
- **Recipe:** written as `blink-8M/256/1` (or `blink-8M/256/1/i8` for the smaller, one-byte
  storage the contract graph's vectors use). The recipe is always printed on the first line of
  a published file, so anyone downloading it knows exactly how it was made.

## Download them yourself

```
GET /vectors/notice.jsonl    # every open notice's vector, keyed by SAM.gov notice id
GET /vectors/evidence.jsonl  # every award/subaward description's vector, keyed by its md5
```

Each is lines of JSON: a recipe line, then one line per vector. When there's more than one page
(1,000 notices or 5,000 descriptions), a `Link` header points at the next page. See
[docs/vectors.md](https://github.com/Vindorio/vindor/blob/main/docs/vectors.md) in the
repository for the exact format and a script that walks every page.

Nothing identifying is in these files beyond the key: no company name, no award number, no
description text. A description's key is the md5 of its own text, and that text is already
public at USAspending, so anyone holding the same description can find its vector — but the
file itself names nothing.

## Rebuild them yourself

With a checkout of the repository, Python 3, and the pinned Gleam and Erlang versions:

```sh
scripts/fetch-model.sh                      # the model, checked against its sha256
scripts/fetch-awards.sh 2021-10 2026-10     # USAspending awards, a month at a time
scripts/fetch-subawards.sh 2021-10 2026-10  # USAspending subawards
scripts/fetch-mentors.sh                    # SBA's mentor-protégé list
make graph                                  # the files -> graph.db
make graph-vectors                          # a vector for each description
```

A vector you rebuild for a description should agree, byte for byte, with the published one for
the same key — unless USAspending has since changed that description, in which case its md5,
and so its key, has also changed.
