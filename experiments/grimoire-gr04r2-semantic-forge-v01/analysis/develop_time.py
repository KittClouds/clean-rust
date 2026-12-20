"""Rung V native study: flat and hierarchical libraries under the same execution contracts.

    python -I -B -X utf8 develop_time.py <receipts-dir> [<identify-receipts-dir>]

Times are a task's time over its library-free search time (geometric mean over tasks and histories),
and, for two libraries under one policy, the paired ratio of their times. Intervals resample task
families and histories.
"""
import math
import pathlib
import sys
from collections import Counter

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from accept import HISTORIES, classes, contracts, gmean, identification, judge, load  # noqa: E402
from recruit import interval  # noqa: E402

# R: rung III's staged recruitment. F, W, H: A's definitions then the history's (flat, hierarchically
# coded, after Pass II), staged. M: the size control, staged. P, T, Q: flat, Pass II and control at first
# preference on every task.
ARMS = ("R", "F", "W", "H", "M", "P", "T", "Q")
PAIRS = (("H", "F"), ("W", "F"), ("M", "F"), ("H", "M"), ("H", "R"), ("T", "P"), ("Q", "P"), ("T", "Q"))
CONTRACTS = ("first", "witness", "exact")


def table(name, tasks):
    n = len(tasks)
    scale = 192 / (n * HISTORIES)
    print(f"\n== {name}: {n} tasks. Counts per 192; library-free search = 1")
    base = Counter()
    for t in tasks:
        c, w, a, h = judge(classes(t["n0"][0]), t["target"])
        base.update(correct=c, wrong=w, ambiguous=a)
    print("  library-free: " + "  ".join(f"{k} {v * 192 / n:.1f}" for k, v in base.items()))
    print(f"  {'arm contract':10} {'gm':>6} {'interval':>16} {'total':>6} | {'correct':>7} {'wrong':>6} {'>amb':>5} | "
          f"{'recruited':>9} {'proved amb':>10} {'unrefuted':>9} {'exact':>6}")
    times = {}
    for arm in ARMS:
        for c in CONTRACTS:
            per_task, k, free, spent = [], Counter(), 0.0, 0.0
            for t in tasks:
                logs = []
                for h in range(HISTORIES):
                    meanings, us, status = contracts(t, arm, h)[c]
                    now = judge(meanings, t["target"])
                    logs.append(math.log(us / t["n0_us"]))
                    times[(arm, c, t["task"], h)] = us
                    free += t["n0_us"]
                    spent += us
                    k.update(correct=now[0], wrong=now[1], amb=now[2])
                    k[status] += 1
                    k["hit"] += bool(t["arms"][f"{arm}{h}"]["hit"])
                per_task.append((t["family"], logs))
            every = [x for _, logs in per_task for x in logs]
            low, high = interval(per_task)
            share = lambda key: k[key] / (n * HISTORIES)
            print(f"  {arm + ' ' + c:10} {gmean(every):6.3f} [{low:6.3f},{high:6.3f}] {spent / free:6.3f} | "
                  f"{k['correct'] * scale:7.1f} {k['wrong'] * scale:6.1f} {k['amb'] * scale:5.1f} | {share('hit'):9.3f} "
                  f"{share('ambiguous'):10.3f} {share('unrefuted'):9.3f} {share('exact'):6.3f}")
    print("  paired time ratios (same task, same history):")
    for one, other in PAIRS:
        for c in CONTRACTS:
            per_task = []
            for t in tasks:
                per_task.append((t["family"], [math.log(times[(one, c, t["task"], h)] / times[(other, c, t["task"], h)])
                                               for h in range(HISTORIES)]))
            every = [x for _, logs in per_task for x in logs]
            low, high = interval(per_task)
            total = sum(v for key, v in times.items() if key[0] == one and key[1] == c) / sum(
                v for key, v in times.items() if key[0] == other and key[1] == c)
            print(f"    {one}/{other} {c:8} {gmean(every):6.3f} [{low:6.3f},{high:6.3f}] total {total:6.3f}")
    # Answers gained and lost between two libraries under one policy.
    print("  answers (first preference): correct only with the first, only with the second, per 192:")
    for one, other in PAIRS:
        gained = lost = 0
        for t in tasks:
            for h in range(HISTORIES):
                a = judge(contracts(t, one, h)["first"][0], t["target"])[0]
                b = judge(contracts(t, other, h)["first"][0], t["target"])[0]
                gained += a and not b
                lost += b and not a
        print(f"    {one}/{other}: +{gained * scale:.1f} -{lost * scale:.1f}")


def main():
    sets = load(sys.argv[1])
    reference = load(sys.argv[2]) if len(sys.argv) > 2 else {}
    # Two composed populations were generated to be read together. Their task identifiers repeat, so
    # each is prefixed with its set before pooling.
    if "composed2" in sets:
        for part in ("composed", "composed2"):
            for row in sets[part] + reference.get(part, []):
                row["task"] = f"{part}/{row['task']}"
        sets["composed-pooled"] = sets["composed"] + sets["composed2"]
        if "composed" in reference:
            reference["composed-pooled"] = reference["composed"] + reference["composed2"]
    for name, tasks in sets.items():
        table(name, tasks)
        if name in reference:
            identification(name, tasks, reference[name])


if __name__ == "__main__":
    main()
