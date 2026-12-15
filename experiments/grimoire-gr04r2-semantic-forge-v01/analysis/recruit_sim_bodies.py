"""Development screening of the ordered bodies, with the first environment's and the accumulated
bodies measured on the second generator's tasks too (`cr-screen-*-a002`).

    python -B -X utf8 recruit_sim_bodies.py <receipts/cr-screen-dev-a002>
"""
import sys

from recruit_sim import by_size, evaluate, rows

SETS = ["b", "composed", "composed2", "familiar", "compositions"]


def bodies(*names):
    return by_size(list(names), list(names))


def large(*names):
    return by_size([], list(names))


POLICIES = [
    ("AB.preq always", bodies("preq")),
    ("AB.util always", bodies("util")),
    ("AB.archive always", bodies("archive")),
    ("AB.util s7", large("util")),
    ("AB.preq s7", large("preq")),
    ("AB.archive s7", large("archive")),
    ("A>util>archive always", bodies("A:preq", "util", "archive")),
    ("A>util>archive s7", large("A:preq", "util", "archive")),
    ("A>preq>plain s7", large("A:preq", "preq", "plain")),
    ("A>preq>archive s7", large("A:preq", "preq", "archive")),
    ("A>joint3>archive s7", large("A:preq", "joint3", "archive")),
    ("util>archive s7", large("util", "archive")),
    ("preq>plain s7", large("preq", "plain")),
    ("A>util s7", large("A:preq", "util")),
    ("A>archive s7", large("A:preq", "archive")),
    ("A>util>archive 6:A", by_size(["A:preq"], ["A:preq", "util", "archive"])),
    ("A>util>archive s7 late", by_size([], ["A:preq", "util", "archive"], 5)),
]

data = rows(sys.argv[1])
for source in ("AB", "B", "A"):
    print(f"\n-- bodies from {source} (gm ratio, total ratio, correct per 192)")
    print("policy".ljust(26) + "".join(f"{s:>19}" for s in SETS))
    for label, policy in POLICIES:
        if source != "AB" and "A:" in label + "A>" * label.startswith("A>"):
            continue
        line = label.ljust(26)
        for s in SETS:
            has_b = s in ("b", "composed", "composed2")
            if source == "B" and not has_b:
                line += " " * 19
                continue
            if source == "A" and label.startswith("A"):
                pass
            names = ["A"] if source == "A" else [f"{source}{i}" for i in range(5)]
            try:
                r = evaluate(data[s], names, policy, None)
                line += f"  {r['gm']:.3f} {r['total']:.2f} {r['correct']:5.1f}"
            except KeyError:
                line += " " * 19
        print(line)
