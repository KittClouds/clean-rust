"""Attribution tables for a transfer run.

    python -I -B transfer.py <receipts-dir> [out.json]

Time of an arm on a task is search plus certified confirmation. Ratios are against `S0`.
"""
import collections
import gzip
import json
import math
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
SETS = ["independent", "compositions", "familiar"]
RANDOM = {"RS": ["RS0", "RS1", "RS2"], "RP": ["RP0", "RP1", "RP2"]}
ORDER = ["G0", "S0", "N0", "A", "H109", "H4", "RS", "RP", "RS0", "RS1", "RS2", "RP0", "RP1", "RP2",
         "R4S0", "R4S1", "RF0", "U0", "U1"]


def read(name):
    path = root / f"{name}.jsonl"
    if not path.exists():
        path = root / f"{name}.jsonl.gz"
    opener = gzip.open if path.suffix == ".gz" else open
    with opener(path, "rt", encoding="utf-8") as handle:
        rows = [json.loads(line) for line in handle]
    tasks = collections.OrderedDict()
    for r in rows:
        r["us"] = r["search_us"] + r["cert_us"]
        tasks.setdefault(r["task"], {})[r["arm"]] = r
    return list(tasks.values())


def geo(values):
    return math.exp(sum(map(math.log, values)) / len(values))


def ratio(tasks, arm, base="S0"):
    return geo([t[arm]["us"] / t[base]["us"] for t in tasks])


def total(tasks, arm, base="S0"):
    return sum(t[arm]["us"] for t in tasks) / sum(t[base]["us"] for t in tasks)


def table(tasks):
    out = {}
    for arm in tasks[0]:
        out[arm] = {
            "geo": ratio(tasks, arm), "total": total(tasks, arm),
            "correct": sum(t[arm]["correct"] for t in tasks),
            "holds_target": sum(t[arm]["holds_target"] for t in tasks),
            "incomplete": sum(t[arm]["incomplete"] for t in tasks),
            "solved": sum(t[arm]["level"] is not None for t in tasks),
            "different_answer_from_S0": sum(t[arm]["survivor_key"] != t["S0"]["survivor_key"] for t in tasks),
            "ms": sum(t[arm]["us"] for t in tasks) / 1000,
        }
    for name, members in RANDOM.items():
        out[name] = {k: geo([max(out[m][k], 1e-12) for m in members]) for k in ("geo", "total")}
        out[name].update({k: sum(out[m][k] for m in members) / 3 for k in
                          ("correct", "holds_target", "incomplete", "solved", "ms")})
    return out


def oracle(tasks, arms):
    pick = [min(t[a]["us"] for a in arms) for t in tasks]
    return {"geo": geo([p / t["S0"]["us"] for p, t in zip(pick, tasks)]),
            "total": sum(pick) / sum(t["S0"]["us"] for t in tasks)}


def certification(tasks):
    counts = collections.Counter(t["S0"]["reference"] for t in tasks)
    identified = [t for t in tasks if t["S0"]["reference"] == "identified"]
    insufficient = [t for t in tasks if t["S0"]["reference"] == "insufficient"]
    arms = list(tasks[0])
    return {
        "reference": counts,
        "identified_wrong_unique": {a: sum(t[a]["classes"] == 1 and not t[a]["correct"] for t in identified) for a in arms},
        "identified_not_correct": {a: sum(not t[a]["correct"] for t in identified) for a in arms},
        "insufficient_unique_wrong": {a: sum(t[a]["classes"] == 1 and not t[a]["holds_target"] for t in insufficient) for a in arms},
        "insufficient_ambiguous": {a: sum(t[a]["classes"] > 1 for t in insufficient) for a in arms},
        "uncertified_unique_wrong": {a: sum(t[a]["classes"] == 1 and not t[a]["holds_target"]
                                           for t in tasks if t[a]["reference"] == "uncertified") for a in arms},
    }


report = {}
for name in SETS:
    if not ((root / f"{name}.jsonl").exists() or (root / f"{name}.jsonl.gz").exists()):
        continue
    tasks = read(name)
    group = lambda key: {g: [t for t in tasks if t["S0"][key] == g]
                         for g in sorted({t["S0"][key] for t in tasks}, key=str)}
    strata = group("stratum" if name == "independent" else "family")
    report[name] = {
        "tasks": len(tasks),
        "overall": table(tasks),
        "groups": {g: {"tasks": len(ts), "arms": table(ts),
                       "oracle_S0_H109": oracle(ts, ["S0", "H109"])} for g, ts in strata.items()},
        "by_max_size": {str(g): {"tasks": len(ts), "H109": ratio(ts, "H109"), "RP": geo([ratio(ts, a) for a in RANDOM["RP"]]),
                                 "A": ratio(ts, "A")} for g, ts in group("max_size").items()},
        "by_atoms_over_40": {str(k): {"tasks": len(ts), "N0": ratio(ts, "N0"), "H109": ratio(ts, "H109")}
                             for k in (False, True) if (ts := [t for t in tasks if (t["S0"]["atoms"] > 40) == k])},
        "oracle_S0_H109": oracle(tasks, ["S0", "H109"]),
        "oracle_portfolio": oracle(tasks, [a for a in tasks[0] if a != "G0"]),
        "library_solved_calls": sum(t["H109"]["survivor_key"] != t["S0"]["survivor_key"] for t in tasks),
        "certification": certification(tasks),
    }

if len(sys.argv) > 2:
    pathlib.Path(sys.argv[2]).write_text(json.dumps(report, indent=1) + "\n", encoding="utf-8", newline="\n")

for name, r in report.items():
    print(f"\n== {name}: {r['tasks']} tasks")
    print(f"{'arm':6} {'geo':>6} {'total':>6} {'correct':>7} {'holds':>6} {'solved':>6} {'incpl':>5}")
    for arm in ORDER:
        a = r["overall"][arm]
        print(f"{arm:6} {a['geo']:6.3f} {a['total']:6.3f} {a['correct']:7.0f} {a['holds_target']:6.0f} "
              f"{a['solved']:6.0f} {a['incomplete']:5.0f}")
    print("oracle S0|H109", {k: round(v, 3) for k, v in r["oracle_S0_H109"].items()},
          "portfolio", {k: round(v, 3) for k, v in r["oracle_portfolio"].items()})
    print(f"{'group':22} {'n':>4} " + " ".join(f"{a:>6}" for a in ["N0", "A", "H109", "H4", "RS", "RP", "RF0", "U0", "U1"]) + "  oracle")
    for g, v in r["groups"].items():
        print(f"{g:22} {v['tasks']:4} " + " ".join(f"{v['arms'][a]['geo']:6.3f}" for a in ["N0", "A", "H109", "H4", "RS", "RP", "RF0", "U0", "U1"])
              + f"  {v['oracle_S0_H109']['geo']:.3f}")
    print("by bound", {k: {x: round(y, 3) for x, y in v.items()} for k, v in r["by_max_size"].items()})
    print("atoms>40", {k: {x: round(y, 3) for x, y in v.items()} for k, v in r["by_atoms_over_40"].items()})
    c = r["certification"]
    print("certification", dict(c["reference"]))
    for k in ("identified_wrong_unique", "identified_not_correct", "insufficient_unique_wrong", "insufficient_ambiguous", "uncertified_unique_wrong"):
        print("  ", k, {a: n for a, n in c[k].items() if a in ("G0", "S0", "A", "H109", "H4", "RS0", "RP0", "U0")})
