"""Comparisons the frozen predictions did not ask for, computed after `cross-a001` was seen.

    python -I -B -X utf8 cross_detail.py <receipts-dir>

Paired time ratios against the better no-library search, group values for arms `cross.py` does not
tabulate, how answers differ, and the break-even number of tasks for each acquired library.
"""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import cross  # noqa: E402

SETS = ["b", "b-composed", "familiar", "compositions"]


def main():
    root = pathlib.Path(sys.argv[1])
    sets = {name: cross.read(root, name) for name in SETS}

    print("== against N0, paired (below 1 is faster)")
    for name, tasks in sets.items():
        for arm in ("Am", "Af", "Bm", "Bsm", "B24f", "ABm"):
            r = [t[arm]["us"] / t["N0"]["us"] for t in tasks]
            print(f"{name:13} {arm:5} {cross.geo(r):6.3f} {cross.interval(r)}")

    print("== groups")
    arms = ("N0", "Am", "Af", "Bm", "Bsm", "Sm", "B24f", "ABm")
    print(f"{'set / group':34} " + " ".join(f"{a:>6}" for a in arms))
    for name, tasks in sets.items():
        groups = {}
        for t in tasks:
            key = "stratum" if len({u["S0"]["stratum"] for u in tasks}) > 1 else "family"
            groups.setdefault(t["S0"][key], []).append(t)
        for g, ts in sorted(groups.items()):
            print(f"{name + ' / ' + g:34} " + " ".join(
                f"{cross.geo([t[a]['us'] / t['S0']['us'] for t in ts]):6.3f}" for a in arms))

    print("== correct answers gained and lost against S0")
    for name, tasks in sets.items():
        for arm in ("Am", "Af", "Bm", "Bsm", "B24f", "ABm"):
            gained = [t["S0"]["task"] for t in tasks if t[arm]["correct"] and not t["S0"]["correct"]]
            lost = [t["S0"]["task"] for t in tasks if t["S0"]["correct"] and not t[arm]["correct"]]
            ambiguous = sum(t["S0"]["classes"] > 1 for t in tasks)
            if gained or lost:
                how = [(t["S0"]["classes"], t["S0"]["holds_target"]) for t in tasks if t["S0"]["task"] in gained]
                print(f"{name:13} {arm:5} +{len(gained)} -{len(lost)} S0 ambiguous {ambiguous}; "
                      f"(S0 classes, held) on gained: {how[:8]}")

    print("== break-even: tasks before the selection cost is repaid, from mean time saved against S0 and N0")
    notes = [json.loads(line) for line in (root / "libraries.jsonl").read_text(encoding="utf-8").splitlines()]
    cost = {n["selection"]: n["micros"] for n in notes if "selection" in n}
    for arm in ("Am", "A4", "Bm", "B4", "Bsm", "Bum", "B24m", "Sm", "ABm", "ABj"):
        cells = []
        for name, tasks in sets.items():
            for base in ("S0", "N0"):
                saved = sum(t[base]["us"] - t[arm]["us"] for t in tasks) / len(tasks)
                cells.append(f"{name}/{base} {cost[arm] / saved:,.0f}" if saved > 0 else f"{name}/{base} never")
        print(f"{arm:4} {cost[arm] / 1e6:7.2f}s  " + "; ".join(cells))
    print("== mean S0 and N0 time per task, microseconds")
    for name, tasks in sets.items():
        print(name, {a: round(sum(t[a]["us"] for t in tasks) / len(tasks)) for a in ("S0", "N0", "Bm", "Am", "Bsm")})


main()
