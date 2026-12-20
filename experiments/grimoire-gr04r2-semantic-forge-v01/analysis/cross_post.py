"""Tables for the follow-up run `cross-a002` (post-hoc: its tasks had been run once already).

    python -I -B -X utf8 cross_post.py <cross-a002> <cross-a001>

A trailing `*` marks a library run under the guide setting `N0` uses. Ratios are paired geometric
means over tasks, below 1 faster, with 95% bootstrap intervals.
"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import cross  # noqa: E402

cross.GROUPS = {"RPaf": 2, "RPam": 3, "RPbm": 3, "RPb24f": 2, "RPbsm": 3,
                "RPaf*": 2, "RPam*": 3, "RPbm*": 3, "RPb24f*": 2, "RPbsm*": 3}
SETS = ["b", "b-composed", "familiar", "compositions"]
ARMS = ["Am", "Af", "Bm", "Bsm", "B24f", "ABm"]
CONTROL = {"Am": "RPam", "Af": "RPaf", "Bm": "RPbm", "Bsm": "RPbsm", "B24f": "RPb24f"}


def read(root, name):
    """`cross.read`, with starred control groups (`RPbm*` is the arms `RPbm0*`, `RPbm1*`, ...)."""
    groups = cross.GROUPS
    cross.GROUPS = {}
    tasks = cross.read(root, name)
    cross.GROUPS = groups
    for t in tasks:
        for group, size in groups.items():
            star = "*" if group.endswith("*") else ""
            members = [f"{group.rstrip('*')}{i}{star}" for i in range(size)]
            if all(m in t for m in members):
                t[group] = dict(t[members[0]], members=members,
                                us=cross.geo([t[m]["us"] for m in members]))
    return tasks


def ratio(tasks, a, b):
    r = [t[a]["us"] / t[b]["us"] for t in tasks]
    lo, hi = cross.interval(r)
    return f"{cross.geo(r):6.3f} [{lo:.3f}, {hi:.3f}]"


def total(tasks, a, b):
    return sum(t[a]["us"] for t in tasks) / sum(t[b]["us"] for t in tasks)


def main():
    post, first = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    for name in SETS:
        tasks = read(post, name)
        before = {t["S0"]["task"]: t for t in cross.read(first, name)}
        differ = sum(t[a]["survivor_key"] != before[t["S0"]["task"]][a]["survivor_key"]
                     for t in tasks for a in ARMS + ["S0", "N0"])
        print(f"\n== {name}: {len(tasks)} tasks, answers differing from the first run: {differ}")
        print(f"{'arm':6} {'against S0, run 1':>24} {'run 2':>24} {'* against N0':>24} {'total':>6} "
              f"{'* against control*':>24} {'against control':>24} correct(*)")
        print(f"{'N0':6} {ratio(list(before.values()), 'N0', 'S0'):>24} {ratio(tasks, 'N0', 'S0'):>24}")
        for a in ARMS:
            c = CONTROL.get(a)
            star = a + "*"
            print(f"{a:6} {ratio(list(before.values()), a, 'S0'):>24} {ratio(tasks, a, 'S0'):>24} "
                  f"{ratio(tasks, star, 'N0'):>24} {total(tasks, star, 'N0'):6.3f} "
                  f"{(ratio(tasks, star, c + '*') if c else '-'):>24} "
                  f"{(ratio(tasks, a, c) if c else '-'):>24} "
                  f"{sum(t[star]['correct'] for t in tasks)}")
        print(f"N0 correct {sum(t['N0']['correct'] for t in tasks)}, S0 correct {sum(t['S0']['correct'] for t in tasks)}")
        key = "stratum" if len({t["S0"]["stratum"] for t in tasks}) > 1 else "family"
        groups = {}
        for t in tasks:
            groups.setdefault(t["S0"][key], []).append(t)
        shown = ["Am*", "Af*", "Bm*", "Bsm*", "B24f*", "ABm*"]
        print(f"{'group, against N0':28} " + " ".join(f"{a:>7}" for a in shown))
        for g, ts in sorted(groups.items()):
            print(f"{g:28} " + " ".join(f"{cross.geo([t[a]['us'] / t['N0']['us'] for t in ts]):7.3f}" for a in shown))


main()
