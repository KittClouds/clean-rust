"""T00-C evaluation custody: lineage-grouped partitions and the title-as-query population.

Deterministic, no model calls, no AI judgments. Reads identity tables written by t00_extract.py and
record titles from the Workbench store (read-only). Writes partitions.json and queries.json.

Partition unit = source resource (document / Hall segment). u = sha256(SALT + resource_id) as [0,1):
  dev u < 0.50, selection 0.50 <= u < 0.70, held-out u >= 0.70.
Query admission rule (frozen): title with any Hall code prefix "X-5-NNN " removed must contain at least
two alphabetic tokens of 3+ letters and must not end in a file extension. Duplicate title texts within a
population keep the lowest resource_id; targets = every row of the titled resource (known item).
Usage: python -I -B t00_queries.py <data_dir> <out_dir>
"""
import hashlib
import json
import re
import sqlite3
import sys
from pathlib import Path

SALT = "thist-living-atlas-gf-01-v01|partition|"
HALL_CODE = re.compile(r"^[A-H]-\d+-\d+\s+")
WORD = re.compile(r"[A-Za-z]{3,}")
FILEEXT = re.compile(r"\.(json|md|txt|py|rs|toml|csv|jsonl|html|yaml|yml|log)$", re.I)


def unit(rid):
    return int(hashlib.sha256((SALT + rid).encode()).hexdigest()[:15], 16) / float(1 << 60)


def split(rid):
    u = unit(rid)
    return "dev" if u < 0.5 else ("selection" if u < 0.7 else "heldout")


def main():
    data, out = Path(sys.argv[1]), Path(sys.argv[2])
    db = sqlite3.connect("file:D:/orraenix-workbench-r02/orraenix.sqlite?mode=ro", uri=True)
    pops = {"foxglove": [f"foxglove-{b}" for b in "ABCDEFGH"], "library": ["library"], "notebook": ["notebook"]}
    partitions, queries = {}, []
    for pop, parts in pops.items():
        rids, offset = {}, 0
        for p in parts:
            for row in json.load(open(data / f"{p}.identity.json")):
                rids.setdefault(row["resource_id"], []).append(offset + row["ordinal"])
            offset += len(json.load(open(data / f"{p}.identity.json")))
        partitions[pop] = {"rows": offset,
                           "row_split": [None] * offset,
                           "resources": {r: split(r) for r in sorted(rids)}}
        for r, rows in rids.items():
            for i in rows:
                partitions[pop]["row_split"][i] = split(r)
        seen = set()
        for r in sorted(rids):
            t = db.execute("select title from typed_record where resource_id=? order by revision_id limit 1",
                           (r,)).fetchone()
            text = HALL_CODE.sub("", (t[0] if t else "") or "").strip()
            if len(WORD.findall(text)) < 2 or FILEEXT.search(text) or text.lower() in seen:
                continue
            seen.add(text.lower())
            queries.append({"qid": f"{pop}-t{len(queries):05d}", "population": pop, "family": "title",
                            "text": text, "target_resource": r, "target_rows": sorted(rids[r]),
                            "split": split(r)})
    out.mkdir(parents=True, exist_ok=True)
    (out / "partitions.json").write_text(json.dumps(partitions), encoding="utf-8")
    (out / "queries.json").write_text(json.dumps(queries, ensure_ascii=False), encoding="utf-8")
    summ = {}
    for q in queries:
        k = (q["population"], q["split"])
        summ[k] = summ.get(k, 0) + 1
    for pop, p in partitions.items():
        c = {s: sum(1 for v in p["resources"].values() if v == s) for s in ("dev", "selection", "heldout")}
        print(pop, "rows", p["rows"], "resources", c, "queries",
              {s: summ.get((pop, s), 0) for s in ("dev", "selection", "heldout")})


if __name__ == "__main__":
    main()
