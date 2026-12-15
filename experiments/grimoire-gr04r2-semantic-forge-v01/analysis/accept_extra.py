"""Rung IV: what a single answer under each contract is worth, and paired ratios.

    python -I -B -X utf8 accept_extra.py <receipts-dir>

A single answer is `identified` when every consistent program within the size bound has its meaning.
"""
import math
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from accept import ARMS, HISTORIES, classes, contracts, gmean, load  # noqa: E402
from recruit import interval  # noqa: E402


def main():
    sets = load(sys.argv[1])
    for name, tasks in sets.items():
        print(f"\n== {name}: single answers per 192, and how many of them are identified within the bound")
        rows = [("library-free", None, None)] + [(f"{a} {c}", a, c) for a in ARMS
                                                 for c in ("first", "rank", "witness", "least", "exact")]
        for label, arm, contract in rows:
            single = identified = 0
            for t in tasks:
                for h in range(HISTORIES):
                    meanings = classes(t["n0"][h]) if arm is None else contracts(t, arm, h)[contract][0]
                    if len(meanings) == 1:
                        single += 1
                        identified += meanings == {t["identified"]}
            scale = 192 / (len(tasks) * HISTORIES)
            print(f"  {label:13} single {single * scale:6.1f}  identified {identified * scale:6.1f}  "
                  f"share {identified / single:.3f}")
        print("  paired time ratios (contract / same arm's first answer)")
        for a in ARMS:
            for c in ("witness", "exact"):
                per_task = [(t["family"], [math.log(contracts(t, a, h)[c][1] / contracts(t, a, h)["first"][1])
                                           for h in range(HISTORIES)]) for t in tasks]
                low, high = interval(per_task)
                every = [x for _, logs in per_task for x in logs]
                print(f"    {a} {c:8} {gmean(every):.3f} [{low:.3f}, {high:.3f}]")


if __name__ == "__main__":
    main()
