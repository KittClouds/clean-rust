"""Tables for the cross-environment study.

    python -I -B cross.py <receipts-dir> <set,...> [out.json]

Time of an arm on a task is search plus certified confirmation. Ratios are geometric means over
tasks against `S0` (below 1 is faster); `N0` is the better no-library search on some workloads and is
reported beside it. Intervals are 95% bootstrap intervals over tasks, seeded.
"""
import collections
import gzip
import json
import math
import pathlib
import random
import sys

GROUPS = {"RPaf": 2, "RPbf": 1, "RPbfa": 1, "RPam": 3, "RPbm": 3, "RSbm": 3, "U": 2}
# Each library and the random controls matched to it.
MATCHED = {"Af": "RPaf", "Am": "RPam", "Bf": "RPbf", "Bfa": "RPbfa", "Bm": "RPbm"}


def read(root, name):
    path = root / f"{name}.jsonl"
    if not path.exists():
        path = root / f"{name}.jsonl.gz"
    opener = gzip.open if path.suffix == ".gz" else open
    tasks = collections.OrderedDict()
    with opener(path, "rt", encoding="utf-8") as handle:
        for line in handle:
            r = json.loads(line)
            r["us"] = r["search_us"] + r["cert_us"]
            tasks.setdefault(r["task"], {})[r["arm"]] = r
    for t in tasks.values():
        for group, size in GROUPS.items():
            members = [f"{group}{i}" for i in range(size)]
            if all(m in t for m in members):
                t[group] = dict(t[members[0]], us=math.exp(sum(math.log(t[m]["us"]) for m in members) / size),
                                members=members)
    return list(tasks.values())


def geo(values):
    return math.exp(sum(map(math.log, values)) / len(values)) if values else float("nan")


def interval(ratios, seed=1, draws=2000):
    rng = random.Random(seed)
    logs = [math.log(r) for r in ratios]
    means = sorted(sum(rng.choices(logs, k=len(logs))) / len(logs) for _ in range(draws))
    return [round(math.exp(means[int(draws * q)]), 3) for q in (0.025, 0.975)]


def members(task, arm):
    return [task[m] for m in task[arm]["members"]] if "members" in task[arm] else [task[arm]]


def summary(tasks, arm):
    ratios = [t[arm]["us"] / t["S0"]["us"] for t in tasks]
    same = [t[arm]["us"] / t["S0"]["us"] for t in tasks
            if all(m["survivor_key"] == t["S0"]["survivor_key"] for m in members(t, arm))]
    mean = lambda f: sum(sum(map(f, members(t, arm))) / len(members(t, arm)) for t in tasks)
    return {
        "geo": geo(ratios), "ci": interval(ratios), "vs_N0": geo([t[arm]["us"] / t["N0"]["us"] for t in tasks]),
        "total": sum(t[arm]["us"] for t in tasks) / sum(t["S0"]["us"] for t in tasks),
        "gated": geo([(t[arm] if t["S0"]["max_size"] == 7 else t["S0"])["us"] / t["S0"]["us"] for t in tasks]),
        "geo_same_answer": geo(same), "same_answer": len(same),
        "correct": mean(lambda r: r["correct"]),
        "wrong_unique": mean(lambda r: r["classes"] == 1 and not r["holds_target"]),
        "ambiguous": mean(lambda r: r["classes"] > 1),
        "wrong_unique_where_S0_holds_it": mean(lambda r: r["classes"] == 1 and not r["holds_target"]
                                               and tasks_by_id[r["task"]]["S0"]["holds_target"]),
        "incomplete": mean(lambda r: r["incomplete"]),
    }


def against_controls(tasks, arm, control):
    ratios = [t[arm]["us"] / t[control]["us"] for t in tasks]
    return {"geo": geo(ratios), "ci": interval(ratios)}


def oracle(tasks, arms):
    return geo([min(t[a]["us"] for a in arms) / t["S0"]["us"] for t in tasks])


def table(tasks, arms):
    return {a: summary(tasks, a) for a in arms}


def main():
    global tasks_by_id
    root = pathlib.Path(sys.argv[1])
    report = {}
    for name in sys.argv[2].split(","):
        tasks = read(root, name)
        tasks_by_id = {t["S0"]["task"]: t for t in tasks}
        arms = [a for a in tasks[0] if a not in {f"{g}{i}" for g, n in GROUPS.items() for i in range(n)}]
        out = {"tasks": len(tasks), "arms": table(tasks, arms)}
        out["against_controls"] = {a: against_controls(tasks, a, c) for a, c in MATCHED.items()
                                   if a in tasks[0] and c in tasks[0]}
        key = "stratum" if len({t["S0"]["stratum"] for t in tasks}) > 1 else "family"
        groups = {}
        for t in tasks:
            groups.setdefault(t["S0"][key], []).append(t)
        out["groups"] = {g: {"tasks": len(ts), "arms": table(ts, arms),
                             "against_controls": {a: against_controls(ts, a, c) for a, c in MATCHED.items()
                                                  if a in ts[0] and c in ts[0]}} for g, ts in sorted(groups.items())}
        out["by_max_size"] = {str(s): {"tasks": len(ts), "arms": {a: geo([t[a]["us"] / t["S0"]["us"] for t in ts]) for a in arms}}
                              for s in (5, 6, 7) if (ts := [t for t in tasks if t["S0"]["max_size"] == s])}
        if all(a in tasks[0] for a in ("Am", "Bm")):
            out["oracle"] = {"S0|Am": oracle(tasks, ["S0", "Am"]), "S0|Bm": oracle(tasks, ["S0", "Bm"]),
                             "S0|Am|Bm": oracle(tasks, ["S0", "Am", "Bm"])}
        report[name] = out

    if len(sys.argv) > 3:
        pathlib.Path(sys.argv[3]).write_text(json.dumps(report, indent=1) + "\n", encoding="utf-8", newline="\n")
    for name, out in report.items():
        print(f"\n== {name}: {out['tasks']} tasks")
        print(f"{'arm':6} {'geo':>6} {'95% interval':>15} {'vsN0':>6} {'total':>6} {'gated':>6} {'same':>6} "
              f"{'correct':>7} {'wrong1':>6} {'lost':>5}")
        for a, s in out["arms"].items():
            print(f"{a:6} {s['geo']:6.3f} {str(s['ci']):>15} {s['vs_N0']:6.3f} {s['total']:6.3f} {s['gated']:6.3f} "
                  f"{s['geo_same_answer']:6.3f} {s['correct']:7.1f} {s['wrong_unique']:6.1f} "
                  f"{s['wrong_unique_where_S0_holds_it']:5.1f}")
        print("against matched random:", {a: (round(v['geo'], 3), v['ci']) for a, v in out["against_controls"].items()})
        if "oracle" in out:
            print("oracle:", {k: round(v, 3) for k, v in out["oracle"].items()})
        shown = [a for a in ("N0", "Am", "Af", "Bm", "Bfa", "Bf", "RPbm", "RPbfa", "ABm", "ABf") if a in out["arms"]]
        print(f"{'group':28} {'n':>4} " + " ".join(f"{a:>6}" for a in shown))
        for g, v in out["groups"].items():
            print(f"{g:28} {v['tasks']:4} " + " ".join(f"{v['arms'][a]['geo']:6.3f}" for a in shown))
        for s, v in out["by_max_size"].items():
            print(f"{'bound ' + s:28} {v['tasks']:4} " + " ".join(f"{v['arms'][a]:6.3f}" for a in shown))


tasks_by_id = {}
if __name__ == "__main__":
    main()
