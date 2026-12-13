"""Per arm and target kind: levels, mean search and verification time, work counts, correctness.

    python -I summarize_by_kind.py <arms.jsonl[.gz]>
"""
import collections
import gzip
import json
import sys

path = sys.argv[1]
opened = gzip.open(path, "rt", encoding="utf-8") if path.endswith(".gz") else open(path, encoding="utf-8")
groups = collections.defaultdict(list)
for line in opened:
    r = json.loads(line)
    groups[(r["arm"], r["task"].rsplit("-", 1)[0])].append(r)
for key, rows in sorted(groups.items()):
    def mean(field):
        return sum(r[field] for r in rows) / len(rows)

    print(key, len(rows), dict(collections.Counter(str(r["level"]) for r in rows)),
          "search ms %.3f verify ms %.3f built %d sigops %d surv %.1f correct %d incomplete %d"
          % (mean("search_us") / 1000, mean("verify_us") / 1000, mean("constructed"), mean("sig_ops"),
             mean("survivors"), sum(r["correct"] for r in rows), sum(r["incomplete"] for r in rows)))
