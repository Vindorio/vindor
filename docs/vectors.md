# The vectors Vindor searches over, and how to rebuild them

Vindor finds notices and companies by meaning: a search's words become a list of 256 numbers
(a vector), and so does each notice and each award or subaward description. Two texts about
the same work have vectors that point the same way.

Everything needed to check that is public: the texts come from public sources, the model is
open, and the vectors themselves can be downloaded. This page says how to download them and
how to make the same ones yourself.

## Download

| Address | What is in it | How it is keyed |
|---|---|---|
| `/vectors/notice.jsonl` | Open notices' vectors | SAM.gov notice id |
| `/vectors/evidence.jsonl` | The contract graph's award and subaward descriptions | md5 of the description, lowercase hex |

Each answer is lines of JSON. The first line is the recipe. Every other line is one vector:

```
{"recipe":"blink-8M/256/1/i8","kind":"evidence","text":"…","model":"…","storage":"…","howto":"docs/vectors.md in the Vindor repository"}
{"id":"0b6c…","vec":[12,-3,40,…]}
```

An answer is one page (1,000 notices or 5,000 descriptions). When there are more, a `Link`
header gives the next page's address:

```
link: </vectors/evidence.jsonl?after=5001>; rel="next"
```

To fetch all of them, follow that header until an answer has none:

```
site=http://127.0.0.1:3000          # or the address of any running Vindor
url=/vectors/evidence.jsonl
while [ -n "$url" ]; do
  curl -s -D headers.txt "$site$url" | tail -n +2 >> evidence.jsonl
  url=$(grep -i '^link:' headers.txt | sed -E 's/.*<([^>]+)>.*/\1/')
done
```

The `after` value for evidence is a number the current build of the graph gave each
description. It is only good for walking the pages of one build. If the graph is rebuilt
while you are downloading, start again.

**What is not in these files.** No company, no award number and no description: a line is a
key and a vector. The descriptions are already public at USAspending, and a key is the md5 of
one, so anyone holding the same description can find its vector. No amount of money is in the
graph at all (see "The contract graph" in the README).

## The recipe

A recipe is three or four parts: `blink-8M/256/1` or `blink-8M/256/1/i8`.

1. **The model: `blink-8M`.** A Model2Vec model (MIT licence) from `minishlab/blink-8M` on
   Hugging Face, at the revision `scripts/fetch-model.sh` pins, with a sha256 for each file.
   It is a table with one row of numbers for each word piece. There is no neural network to
   run: a text's vector is the mean of the rows for its word pieces.
2. **The dimensions: `256`.** The first 256 numbers of each row are used.
3. **The text version: `1`.** Which text is embedded (below). It changes when that changes.
4. **The storage: `i8`**, on evidence only. One signed byte a dimension, in place of four.

### Which text

- **A notice:** its title, its agency, `NAICS <code>`, and the first 2,000 characters of its
  description, joined by `. ` (`contract_text` in `vindor-server/src/vindor/db.gleam`).
- **A description:** an award's base description or a subaward's description as USAspending
  reports it, trimmed, with each run of whitespace made one space, cut to 2,000 characters.
  One shorter than 12 characters, or one word long, is left out
  (`scripts/build-graph.py`).

### From text to vector

1. Split the text into WordPiece tokens with the model's `tokenizer.json`: lowercased,
   accents stripped, unknown pieces dropped (`vindor-server/src/vindor/embed/wordpiece.gleam`).
2. Take the model's row for each token, and its first 256 numbers.
3. Take the mean of those rows, dimension by dimension.
4. Scale the result to length 1.

That is `vindor-server/src/vindor/embed/model2vec.gleam`. A text with no known word piece has no vector.

- A notice's vector is stored as it is: 256 four-byte floats. The published file prints six
  decimal places.
- A description's vector is stored as bytes: each number times 127, rounded
  (`quantize` in `vindor-server/src/vindor_graph_ffi.erl`).

### Comparing

Every vector has length 1, so the closeness of two is their dot product: 1 is the same
direction, 0 is unrelated. With a byte vector, divide the dot product by 127.

**What the bytes cost.** A byte holds less than a four-byte float, so near-ties can swap
places. Measured on 2026-12-11 with `make graph-check`, which takes a search's closest 50
descriptions, embeds each afresh at full precision, and compares the two orders: of the ten
the bytes rank closest, 97% are also in the full-precision ten (80 plain-word searches over
689,436 award descriptions; the same 97% for 60 pasted descriptions over 274,105 subaward
descriptions). The file is 256 MB of vectors in place of 983 MB.

## Rebuild them yourself

You need this repository, Python 3, and the Gleam and Erlang versions in `mise.toml`.

```
scripts/fetch-model.sh                       # the model, checked against its sha256
scripts/fetch-awards.sh 2021-10 2026-10      # USAspending awards, a month at a time
scripts/fetch-subawards.sh 2021-10 2026-10   # USAspending subawards
scripts/fetch-mentors.sh                     # SBA's mentor-protégé list
make graph                                   # the files -> vindor-server/graph.db
make graph-vectors                           # a vector for each description
```

With five years of files that is about five minutes on a laptop, after the downloads. Then:

```
make                                         # start Vindor at http://127.0.0.1:3000
curl -s http://127.0.0.1:3000/vectors/evidence.jsonl | head -2
```

A vector you made for a description and the published one with the same key should agree in
every byte. If USAspending has changed a description since the published graph was built,
its md5 changes too, and you will not find the old key.

Notices' vectors are made when notices are read in (`make pull`, then `make ingest`), with the
same model.
