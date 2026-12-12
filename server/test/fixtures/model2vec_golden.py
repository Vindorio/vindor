# Regenerates model2vec_golden.json (run in a venv with `pip install model2vec`):
#   python test/fixtures/model2vec_golden.py  (writes out/model2vec_golden.json)
import json, sys
from model2vec import StaticModel
texts = [
    "lawn mowing",
    "Grounds Maintenance, Fort Carson",
    "IT help desk support for the VA",
    "Janitorial   services,\r\nweekly floor-care!",
    "Café résumé naïve Ångström",
    "C++/C# developers (50%) at $120,000/yr — 3-5 years' experience",
    "supercalifragilisticexpialidociousxyzzy unknowable antidisestablishmentarianism",
    "a" * 120 + " word",
    "北京 cloud migration",
    "",
    "W912EK27BA003 - Detroit Project Office, Detroit, MI 48226 USA",
    "Tab\tseparated nbsp and zero​width",
]
out = {"texts": texts, "models": {}}
for name, repo in [("blink-8M", "minishlab/blink-8M")]:
    m = StaticModel.from_pretrained(repo)
    ids = m.tokenize(texts)
    vecs = m.encode(texts, max_length=None, use_multiprocessing=False)
    out["models"][name] = {
        "dim": int(m.dim),
        "ids": ids,
        "vectors": [[round(float(x), 7) for x in v] for v in vecs],
    }
    print(name, m.dim, m.max_length, file=sys.stderr)
json.dump(out, open("out/model2vec_golden.json", "w"))
