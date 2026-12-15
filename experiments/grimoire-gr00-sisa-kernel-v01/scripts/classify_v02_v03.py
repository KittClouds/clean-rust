"""Classifies differences between two fixture-runner outputs by line kind and changed fields.

Usage: python -I classify_v02_v03.py <baseline-output> <candidate-output>
Standard library only. Reports counts per (kind, changed fields) and one example per class.
"""
import sys
from collections import Counter


def fields(line):
    out = {}
    for part in line.split("\t"):
        if "=" in part:
            k, v = part.split("=", 1)
            out[k] = v
    return out


def main(argv):
    with open(argv[1], encoding="utf-8") as fh:
        a = fh.read().splitlines()
    with open(argv[2], encoding="utf-8") as fh:
        b = fh.read().splitlines()
    if len(a) != len(b):
        print("LINE COUNT DIFFERS: %d vs %d" % (len(a), len(b)))
        return 1
    counts = Counter()
    examples = {}
    same = 0
    for x, y in zip(a, b):
        if x == y:
            same += 1
            continue
        if "\tFIND\t" in x:
            kind = "FIND"
        elif "\tASK\t" in x:
            kind = "ASK"
        else:
            kind = "other"
        fx, fy = fields(x), fields(y)
        changed = tuple(sorted(k for k in set(fx) | set(fy) if fx.get(k) != fy.get(k)))
        # Also detect status-label or class changes that are not key=value fields.
        status_x = x.split("\t")[3] if kind == "ASK" and len(x.split("\t")) > 3 else ""
        status_y = y.split("\t")[3] if kind == "ASK" and len(y.split("\t")) > 3 else ""
        if status_x != status_y:
            changed = changed + ("STATUS",)
        key = (kind, changed)
        counts[key] += 1
        examples.setdefault(key, (x, y))
    print("identical lines: %d of %d" % (same, len(a)))
    for key, n in sorted(counts.items(), key=lambda kv: (-kv[1], kv[0])):
        print("%6d  %s  changed=%s" % (n, key[0], ",".join(key[1]) or "-"))
    for key, (x, y) in examples.items():
        print("EXAMPLE %s %s" % (key[0], ",".join(key[1])))
        print("  baseline: " + x[:400])
        print("  candidate: " + y[:400])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
