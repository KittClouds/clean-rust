"""Rung III: paired ratios between arms, history by history, and the checks the predictions name.

    python -B -X utf8 recruit_pairs.py <receipts/cr-fresh-a001>
"""
import math
import sys

from recruit import interval, label, load, mean

R1 = "@s7/4:A.preq,AB.util,AB.archive"
R2 = "@s7/4:A.preq,AB.preq,AB.plain"
PAIRS = [("R1", R1, "AB.util"), ("R1", R1, "AB.preq"), ("R2", R2, "AB.preq"), ("R1", R1, "R2", R2),
         ("R1", R1, "A.preq"), ("AB.util", "AB.util", "A.preq"), ("AB.preq", "AB.preq", "A.preq"),
         ("late", "@s7/5:A.preq,AB.util,AB.archive", "R1", R1), ("/x", "@s7/4/x:A.preq,AB.util,AB.archive", "R1", R1),
         ("work gate", "@w600/4:A.preq,AB.util,AB.archive", "R1", R1),
         ("R1", R1, "no gate", "@all/4:A.preq,AB.util,AB.archive"),
         ("ordered", "@s7/4:AB.util,AB.archive", "union", "@s7/4:AB.archive"),
         ("gate AB.util", "@s7/4:AB.util", "AB.util"), ("gate AB.preq", "@s7/4:AB.preq", "AB.preq"),
         ("gate archive", "@s7/4:AB.archive", "AB.archive"),
         ("A first", R1, "not first", "@s7/4:AB.util,AB.archive")]


def members(tasks, key):
    return sorted(a for a in next(iter(tasks.values())) if label(a) == key)


def main():
    for name, tasks in load(sys.argv[1]).items():
        print(f"\n== {name}")
        for spec in PAIRS:
            (left_name, left, right_name, right) = spec if len(spec) == 4 else (*spec, spec[2])
            a, b = members(tasks, left), members(tasks, right)
            per_task, history = [], [[] for _ in range(5)]
            for found in tasks.values():
                logs = []
                for h in range(5):
                    log = math.log(found[a[h % len(a)]]["search_us"] / found[b[h % len(b)]]["search_us"])
                    logs.append(log)
                    history[h].append(log)
                first = found["N0"]
                per_task.append((f"{first['stratum']}/{first['family']}", logs))
            low, high = interval(per_task)
            total = (sum(found[x]["search_us"] for found in tasks.values() for x in a) / len(a)) / (
                sum(found[x]["search_us"] for found in tasks.values() for x in b) / len(b))
            print(f"  {left_name:12} / {right_name:10} {math.exp(mean([mean(x) for _, x in per_task])):.3f} "
                  f"[{low:.3f}, {high:.3f}]  total {total:.3f}  histories "
                  + " ".join(f"{math.exp(mean(h)):.3f}" for h in history))
        differ = sum(found[x]["survivor_key"] != found[y]["survivor_key"] for found in tasks.values()
                     for x, y in zip(members(tasks, "@s7/4/x:A.preq,AB.util,AB.archive"), members(tasks, R1)))
        print(f"  tasks and histories where exact exclusion changed the answer: {differ}")


main()
