"""Longest verbatim run (in words) between document pairs, from 12-word shingle matches.

For each pair with at least 20 shared 12-grams, walk document A and find the longest run of consecutive
positions whose 12-word window occurs in document B. Run length in words = positions + 11. This is an
approximation: a run in A is attributed to B's first matching alignment.
Lineage rule (A1.2 of the criteria): a pair is treated as the same lineage when its longest verbatim
run is at least 80 words, or when the overlap of the smaller document is at least 0.25.
"""
import json, os, sys, re
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import b1_extract_and_lineage as m

B1 = "."
d = json.load(open("receipts/b1_extract_lineage.json", encoding="utf-8"))
docs = sorted(d["documents"])
ws = {k: m.words(open(f"text/{k}.txt", encoding="utf-8").read()) for k in docs}
sh = {k: {tuple(ws[k][i:i+12]): None for i in range(max(0, len(ws[k]) - 11))} for k in docs}
pos_in = {}
for k in docs:
    pos = {}
    for i in range(max(0, len(ws[k]) - 11)):
        pos.setdefault(tuple(ws[k][i:i+12]), []).append(i)
    pos_in[k] = pos
rows = []
for p in d["pairs_sorted_by_overlap"]:
    if p["shared_12grams"] < 20:
        continue
    a, b = p["a"], p["b"]
    best = 0
    for x, y in ((a, b), (b, a)):
        run = 0
        longest = 0
        for i in range(max(0, len(ws[x]) - 11)):
            if tuple(ws[x][i:i+12]) in pos_in[y]:
                run += 1
                longest = max(longest, run)
            else:
                run = 0
        best = max(best, longest + 11 if longest else 0)
    lineage = best >= 80 or p["overlap_of_smaller"] >= 0.25
    rows.append({"a": a, "b": b, "shared_12grams": p["shared_12grams"], "overlap_of_smaller": p["overlap_of_smaller"],
                 "longest_verbatim_run_words": best, "same_lineage_by_rule": lineage})
out = {"schema": "rob02b.b1_verbatim_runs/v01", "rule": "same lineage if longest verbatim run >= 80 words or overlap_of_smaller >= 0.25",
       "pairs": sorted(rows, key=lambda r: -r["longest_verbatim_run_words"])}
json.dump(out, open("receipts/b1_verbatim_runs.json", "w", encoding="utf-8"), indent=1)
for r in out["pairs"][:20]:
    print(r["longest_verbatim_run_words"], r["same_lineage_by_rule"], r["a"], "|", r["b"], "| shared", r["shared_12grams"], r["overlap_of_smaller"])
