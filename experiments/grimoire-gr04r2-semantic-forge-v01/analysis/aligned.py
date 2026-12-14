"""Rung II figures the per-rule tables do not give.

    python -I -B -X utf8 analysis/aligned.py

Reads the fresh receipts `al-{b,held,composed}-a001`, the overlap list and the selection log.
"""
import collections
import json
import pathlib

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent
ns = {}
exec(compile((HERE / "knowledge.py").read_text(encoding="utf-8").replace("\nmain()\n", "\n"), "knowledge", "exec"), ns)
geo, load, aliases, compare, rules_of = (ns[k] for k in ("geo", "load", "aliases", "compare", "rules_of"))

SETS = [("al-b-a001", "b", "B"), ("al-held-a001", "b", "AB"), ("al-held-a001", "familiar", "AB"),
        ("al-held-a001", "compositions", "AB"), ("al-composed-a001", "b-composed", "B")]

shared = collections.defaultdict(set)
for line in (ROOT / "receipts/al-overlap.tsv").read_text(encoding="utf-8").splitlines():
    _, name, _, task = line.split("\t")
    shared[name].add(task)


def arms(names, tasks, rule, source):
    return [names[n] for n in sorted(names)
            if n.split(".")[1] == rule and n.split(".")[0].rstrip("0123456789") == source and names[n] in tasks[0]]


for folder, stem, source in SETS:
    root = ROOT / "receipts" / folder
    names = aliases(root)
    tasks = load(root / f"{stem}.jsonl")
    incomplete = sum(r["incomplete"] for t in tasks for r in t.values())
    print(f"\n== {folder}/{stem}: N0b/N0 {compare(tasks, 'N0b')['ratio']:.3f}; incomplete {incomplete}")
    base_us = sum(t["N0"]["us"] for t in tasks) / len(tasks)
    for rule in rules_of(names):
        found = arms(names, tasks, rule, source)
        saved = sum(base_us - sum(t[a]["us"] for t in tasks) / len(tasks) for a in found) / len(found)
        labels = collections.Counter()
        kept = 0
        for a in found:
            for t in tasks:
                labels[(t["N0"]["claim"], t[a]["claim"])] += 1
        moved = {f"{k[0]}>{k[1]}": round(v / len(found), 1) for k, v in sorted(labels.items()) if k[0] != k[1]}
        per = [compare(tasks, a)["ratio"] for a in found]
        print(f"  {source}.{rule:7} mean saved {saved / 1000:8.1f} ms/task; histories "
              + " ".join(f"{p:.3f}" for p in per) + f"; labels moved {moved}")
    if stem in ("familiar", "compositions"):
        key = f"fresh {stem}"
        for label, keep in (("seen", True), ("unseen", False)):
            sub = [t for t in tasks if (t["N0"]["task"] in shared[key]) == keep]
            row = []
            for rule in rules_of(names):
                for who in ("A", "AB"):
                    found = arms(names, tasks, rule, who)
                    row.append(f"{who}.{rule} {geo(compare(sub, a)['ratio'] for a in found):.3f}")
            print(f"  {label} programs ({len(sub)}): " + ", ".join(row))
