"""Rung III: what the estimators predict, how the bodies complement each other, the hindsight gap and
the lifecycle arithmetic.

    python -B -X utf8 recruit_extra.py <cr-fresh> <cr-screen-dev-a002> <cr-screen-dev-a001> <al-select-a004>
"""
import json
import math
import pathlib
import sys

from recruit import label, load, mean
from recruit_sim import fit_work, predicted, rows

LIBRARY_ARMS = ["AB.preq", "AB.util", "AB.across", "AB.joint3", "AB.safe", "AB.archive"]
POLICIES = {"R1": "@s7/4:A.preq,AB.util,AB.archive", "R2": "@s7/4:A.preq,AB.preq,AB.plain"}


def gm(values):
    return math.exp(mean([math.log(v) for v in values]))


def hindsight(sets):
    print("-- hindsight on the fresh sets: per task, the best of no library and the accumulated libraries")
    print("   (the minimum of measured times is optimistic; `noise` is the same minimum over N0 and N0b)")
    for name, tasks in sets.items():
        first = next(iter(tasks.values()))
        arms = {label(a): [x for x in first if label(x) == label(a)] for a in first}
        ratio = {k: [] for k in ["oracle", "noise", "AB.preq", "AB.util"] + list(POLICIES)}
        for found in tasks.values():
            free = found["N0"]["search_us"]
            for h in range(5):
                at = lambda key: found[sorted(arms[key])[h % len(arms[key])]]["search_us"] / free
                ratio["oracle"].append(min([1.0] + [at(a) for a in LIBRARY_ARMS]))
                ratio["noise"].append(min(1.0, found["N0b"]["search_us"] / free))
                ratio["AB.preq"].append(at("AB.preq"))
                ratio["AB.util"].append(at("AB.util"))
                for short, key in POLICIES.items():
                    ratio[short].append(at(key))
        g = {k: gm(v) for k, v in ratio.items()}
        print(f"  {name:13} " + "  ".join(f"{k} {v:.3f}" for k, v in g.items()))
        for base in ("AB.preq", "AB.util"):
            gap = math.log(g[base]) - math.log(g["oracle"])
            print(f"      share of the gap from {base} recovered: " + "  ".join(
                f"{p} {(math.log(g[base]) - math.log(g[p])) / gap:+.2f}" for p in POLICIES))


def complementarity(dev):
    print("\n-- which bodies answer the same tasks (development, share of tasks the step runs on)")
    for name in ("b", "composed", "composed2"):
        tasks = [r for r in dev[name] if r["invoked"]]
        counts = {}
        for h in range(5):
            for row in tasks:
                hit = {k: row["steps"][f"AB{h}.{k}"]["level"] is not None for k in ("preq", "util", "archive")}
                for key, value in (("preq", hit["preq"]), ("util", hit["util"]), ("archive", hit["archive"]),
                                   ("both", hit["preq"] and hit["util"]), ("preq only", hit["preq"] and not hit["util"]),
                                   ("util only", hit["util"] and not hit["preq"]),
                                   ("archive only", hit["archive"] and not (hit["util"] or hit["preq"]))):
                    counts[key] = counts.get(key, 0) + value
        n = 5 * len(tasks)
        print(f"  {name:10} " + "  ".join(f"{k} {v / n:.3f}" for k, v in counts.items()))


def estimators(dev, small, notes):
    print("\n-- estimators (development data not used to fit them)")
    fit = next(v["scoring"] for v in notes if "scoring" in v)
    error, seen, predict, step = [], [], [], []
    for tasks in small.values():
        for row in tasks:
            for s in row.get("steps", {}).values():
                # The rung II fit: base + per signature op + per call + per pair; ops are not recorded here
                # and their coefficient is the smallest.
                guess = fit["base_us"] + fit["per_call_us"] * s["calls"] + fit["per_pair_us"] * s["calls"] ** 2
                error.append(abs(guess - s["us"]))
                seen.append(s["us"])
                predict.append(s["predict_us"])
                step.append(s["us"])
    mid = mean(seen)
    explained = 1 - sum(e * e for e in error) / sum((v - mid) ** 2 for v in seen)
    error.sort()
    print(f"  step time: fit {fit['base_us']:.0f} + {fit['per_call_us']:.1f} per call us; median absolute error "
          f"{error[len(error) // 2]:.0f} us on a mean of {mid:.0f}; variance explained {explained:.2f} "
          f"(without signature ops)")
    print(f"  exact prediction of the step's answer reads its calls: {mean(predict):.0f} us against the step's "
          f"{mean(step):.0f} us")
    return


def work(fit_dir, dev):
    w, n, fitted = fit_work(rows(fit_dir))
    out = sorted(abs(math.log(predicted(w, r)) - math.log(r["full"]))
                 for rs in dev.values() for r in rs if r["invoked"])
    print(f"  primitive work: median factor {math.exp(out[len(out) // 2]):.1f}, 90th percentile "
          f"{math.exp(out[int(0.9 * len(out))]):.1f}, on {len(out)} development tasks")


def economics(sets, notes):
    print("\n-- lifecycle: acquisition seconds per source (one machine, rung II selection runs)")
    cost = {}
    for note in notes:
        if "selection" in note:
            source, rule = note["selection"].split(".")
            if source.startswith("AB"):
                cost.setdefault(rule, []).append(note["micros"] / 1e6)
    scoring = next(v["scoring"] for v in notes if "scoring" in v)["total_us"] / 1e6
    for rule, values in cost.items():
        print(f"  {rule:8} {mean(values):7.1f}")
    print(f"  scoring set (library-free search and fit, shared by every scored rule): {scoring:.0f}")
    plain = sum(mean(cost[r]) for r in ("preq", "across", "fan4"))
    archive = plain + sum(mean(cost[r]) for r in ("joint3", "util", "safe")) + scoring
    bodies = {"AB.preq": mean(cost["preq"]), "AB.util": mean(cost["util"]) + scoring,
              "R1": mean(cost["preq"]) + archive, "R2": plain}
    print("  tasks to repay acquisition from mean time saved per task, shared scoring charged in full once")
    for name, tasks in sets.items():
        first = next(iter(tasks.values()))
        line = f"  {name:13}"
        for short, seconds in bodies.items():
            key = POLICIES.get(short, short)
            arms = [a for a in first if label(a) == key]
            saved = mean([found["N0"]["search_us"] - found[a]["search_us"] for found in tasks.values() for a in arms])
            line += f"  {short} {seconds * 1e6 / saved:8.0f}" if saved > 0 else f"  {short}    never"
        print(line)


def strata(sets):
    print("\n-- fresh B by stratum: time against no library, geometric mean over histories")
    arms = {"AB.preq": "AB.preq", "AB.util": "AB.util", "AB.archive": "AB.archive", **POLICIES}
    tasks = sets["b"]
    first = next(iter(tasks.values()))
    for stratum in sorted({f["N0"]["stratum"] for f in tasks.values()}):
        here = [f for f in tasks.values() if f["N0"]["stratum"] == stratum]
        cells = []
        for short, key in arms.items():
            members = [a for a in first if label(a) == key]
            cells.append(f"{short} {gm([f[a]['search_us'] / f['N0']['search_us'] for f in here for a in members]):.3f}")
        print(f"  {stratum:12} " + "  ".join(cells))


def misses(sets):
    print("\n-- tasks on which every body tried missed: what the attempts added to the primitive search")
    for name, tasks in sets.items():
        first = next(iter(tasks.values()))
        for short, key in POLICIES.items():
            members = [a for a in first if label(a) == key]
            found = [(f[a]["search_us"], f["N0"]["search_us"]) for f in tasks.values() for a in members
                     if f[a]["tried"] and not f[a]["hit_body"]]
            if found:
                print(f"  {name:13} {short}: {len(found) / (len(tasks) * len(members)):.3f} of runs, ratio "
                      f"{gm([t / free for t, free in found]):.3f}, mean added {mean([t - f for t, f in found]) / 1000:.2f} ms "
                      f"on {mean([f for _, f in found]) / 1000:.1f} ms")


def main():
    fresh = load(sys.argv[1])
    dev, small = rows(sys.argv[2]), rows(sys.argv[3])
    notes = [json.loads(x) for x in (pathlib.Path(sys.argv[4]) / "libraries.jsonl").open(encoding="utf-8")]
    hindsight(fresh)
    strata(fresh)
    misses(fresh)
    complementarity(dev)
    estimators(dev, small, notes)
    work(sys.argv[3].replace("dev-a001", "fit-a001"), small)
    economics(fresh, notes)


main()
