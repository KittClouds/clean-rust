#!/usr/bin/env python3
"""Three-way reconciliation of evaluator outputs (H10-E, owner directive section 5).

    A: Rust K0 candidate           B: existing v03 regression reference     C: clean-room reference

Compares the three output files line by line and pairwise. For every differing line it records which
fields differ, so each discrepancy can be classified as a candidate defect, a reference defect, a fixture
defect, a contract ambiguity or a harness defect. The classification itself is recorded by hand in the
reconciliation log; this script only reports what differs and where.

Agreement between two evaluators does not override disagreement from the third.

Usage:
  python -I threeway_v04.py <A-output> <B-output> <C-output> <receipt-out.json> <population-label>
"""
import hashlib
import json
import sys
from collections import Counter


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        h.update(fh.read())
    return h.hexdigest()


def read_lines(path):
    with open(path, encoding="utf-8") as fh:
        return [line.rstrip("\n") for line in fh]


def fields_of(line):
    """Splits an output line into named fields. The positional prefix is fixture and op."""
    parts = line.split("\t")
    out = {"_prefix": "\t".join(parts[:2]) if len(parts) >= 2 else line, "_kind": parts[2] if len(parts) > 2 else ""}
    for p in parts[2:]:
        if "=" in p:
            k, v = p.split("=", 1)
            out[k] = v
    return out


def diff_fields(x, y):
    keys = set(fields_of(x)) | set(fields_of(y))
    fx, fy = fields_of(x), fields_of(y)
    return sorted(k for k in keys if fx.get(k) != fy.get(k) and not k.startswith("_"))


def pair(name, a, b):
    stats = Counter()
    field_counts = Counter()
    examples = []
    n = min(len(a), len(b))
    stats["length_a"] = len(a)
    stats["length_b"] = len(b)
    stats["length_equal"] = int(len(a) == len(b))
    for i in range(n):
        if a[i] == b[i]:
            stats["identical"] += 1
            continue
        stats["different"] += 1
        d = diff_fields(a[i], b[i])
        if not d:
            d = ["<payload-order-or-kind>"]
        for f in d:
            field_counts[f] += 1
        if len(examples) < 10:
            examples.append({"line": i + 1, "a": a[i][:400], "b": b[i][:400], "fields": d})
    stats["only_in_a"] = max(0, len(a) - len(b))
    stats["only_in_b"] = max(0, len(b) - len(a))
    return {"pair": name, "counts": dict(stats), "differing_fields": dict(field_counts), "examples": examples}


def main(argv):
    if len(argv) != 6:
        sys.stderr.write(__doc__)
        return 2
    a_path, b_path, c_path, receipt_path, label = argv[1:6]
    a, b, c = read_lines(a_path), read_lines(b_path), read_lines(c_path)
    report = {
        "schema": "grimoire.gr00.hardening.three-way-differential-receipt.v01",
        "population": label,
        "evaluators": {
            "A": {"role": "Rust K0 candidate", "output": a_path.replace("\\", "/").split("/")[-1], "sha256": sha256_file(a_path), "lines": len(a)},
            "B": {"role": "existing v03 regression reference", "output": b_path.replace("\\", "/").split("/")[-1], "sha256": sha256_file(b_path), "lines": len(b)},
            "C": {"role": "independently derived clean-room reference", "output": c_path.replace("\\", "/").split("/")[-1], "sha256": sha256_file(c_path), "lines": len(c)},
        },
        "pairs": [pair("A-B", a, b), pair("A-C", a, c), pair("B-C", b, c)],
        "classification_status": "NOT CLASSIFIED: see the reconciliation log for each discrepancy",
    }
    with open(receipt_path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(report, fh, indent=2)
        fh.write("\n")
    for p in report["pairs"]:
        print("%s identical=%s different=%s length_equal=%s" % (p["pair"], p["counts"].get("identical", 0), p["counts"].get("different", 0), p["counts"]["length_equal"]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
