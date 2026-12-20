"""Tables for `cross-a003`: compact libraries from the inherited selection and from the one that looks
across a step of the call code (`+`), on tasks generated after the predictions were frozen.

    python -I -B -X utf8 cross_repair.py <cross-a003>

Every library arm runs under the guide setting `N0` uses (`*`). Ratios are paired geometric means of
time over tasks, below 1 faster, with 95% bootstrap intervals. The `RP..+` controls are matched to the
`+` libraries only.
"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import cross  # noqa: E402

SETS = ["b", "b-composed", "familiar", "compositions"]
ARMS = ["Af", "Am", "Am+", "Bm", "Bm+", "Bsm", "Bsm+", "ABm", "ABm+"]
GROUPS = ["RPam+", "RPbm+", "RPbsm+"]


def read(root, name):
    """`cross.read` with the starred control groups averaged by geometric mean."""
    cross.GROUPS = {}
    tasks = cross.read(root, name)
    for t in tasks:
        for group in GROUPS:
            members = [f"{group}{i}*" for i in range(3)]
            t[group + "*"] = dict(t[members[0]], us=cross.geo([t[m]["us"] for m in members]))
    return tasks


def ratio(tasks, a, b):
    r = [t[a]["us"] / t[b]["us"] for t in tasks]
    lo, hi = cross.interval(r)
    return f"{cross.geo(r):6.3f} [{lo:.3f}, {hi:.3f}]"


def total(tasks, a, b):
    return sum(t[a]["us"] for t in tasks) / sum(t[b]["us"] for t in tasks)


def correct(tasks, arm):
    return sum(t[arm]["correct"] for t in tasks)


def main():
    root = pathlib.Path(sys.argv[1])
    for name in SETS:
        tasks = read(root, name)
        print(f"\n== {name}: {len(tasks)} tasks; N0 against S0 {ratio(tasks, 'N0', 'S0')}; "
              f"correct S0 {correct(tasks, 'S0')}, N0 {correct(tasks, 'N0')}")
        print(f"{'arm':7} {'* against N0':>24} {'total':>6} correct wrong-unique")
        for a in ARMS:
            s = a + "*"
            wrong = sum(t[s]["classes"] == 1 and not t[s]["holds_target"] for t in tasks)
            print(f"{a:7} {ratio(tasks, s, 'N0'):>24} {total(tasks, s, 'N0'):6.3f} {correct(tasks, s):7} {wrong:12}")
        for label, a, b in [
            ("Bm+* / Bm*", "Bm+*", "Bm*"),
            ("Bsm+* / Bsm*", "Bsm+*", "Bsm*"),
            ("ABm+* / Am*", "ABm+*", "Am*"),
            ("ABm+* / ABm*", "ABm+*", "ABm*"),
            ("Am+* / Am*", "Am+*", "Am*"),
            ("Am+* / RPam+*", "Am+*", "RPam+*"),
            ("Bm+* / RPbm+*", "Bm+*", "RPbm+*"),
            ("Bsm+* / RPbsm+*", "Bsm+*", "RPbsm+*"),
        ]:
            print(f"  {label:18} {ratio(tasks, a, b)}")
        key = "stratum" if len({t["S0"]["stratum"] for t in tasks}) > 1 else "family"
        groups = {}
        for t in tasks:
            groups.setdefault(t["S0"][key], []).append(t)
        shown = ["Am*", "Bm*", "Bm+*", "Bsm*", "Bsm+*", "ABm*", "ABm+*"]
        print(f"  {'group, against N0':28} n    " + " ".join(f"{a:>7}" for a in shown))
        for g, ts in sorted(groups.items()):
            print(f"  {g:28} {len(ts):<4} "
                  + " ".join(f"{cross.geo([t[a]['us'] / t['N0']['us'] for t in ts]):7.3f}" for a in shown))


main()
