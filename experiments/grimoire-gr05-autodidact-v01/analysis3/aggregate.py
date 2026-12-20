"""AD-DF-03 history-level aggregation of a screen3 receipt (and optionally a contrast3 receipt).

    python -B analysis3/aggregate.py <screen.json> <out.json> [contrast.json]

The replication unit is the independent history. For each (V, kind) and comparator: the list of paired history means
(main denominator and census-resistant set separately), their mean, SD, worst history, a two-sided t interval and a
percentile bootstrap interval over histories (seeded). Lifecycle: acquisition seconds plus execution seconds per target
for experience against the inference-time improver, with the deployment horizon at which the totals cross.
"""
import json
import math
import pathlib
import random
import statistics
import sys
from collections import defaultdict

T975 = {1: 12.706, 2: 4.303, 3: 3.182, 4: 2.776, 5: 2.571, 6: 2.447, 7: 2.365, 8: 2.306, 9: 2.262, 10: 2.228, 11: 2.201, 12: 2.179,
        15: 2.131, 20: 2.086, 30: 2.042}


def tcrit(df):
    for k in sorted(T975):
        if df <= k:
            return T975[k]
    return 1.96


def summarize(xs, rng):
    n = len(xs)
    m = statistics.fmean(xs)
    sd = statistics.stdev(xs) if n > 1 else 0.0
    se = sd / math.sqrt(n) if n > 1 else float("nan")
    half = tcrit(n - 1) * se if n > 1 else float("nan")
    boots = sorted(statistics.fmean(rng.choices(xs, k=n)) for _ in range(2000)) if n > 1 else [m, m]
    return {"n": n, "mean": round(m, 4), "sd": round(sd, 4), "se": round(se, 4), "worst": round(min(xs), 4), "best": round(max(xs), 4),
            "t95": [round(m - half, 4), round(m + half, 4)] if n > 1 else None,
            "boot95": [round(boots[int(0.025 * len(boots))], 4), round(boots[int(0.975 * len(boots)) - 1], 4)]}


def main(path, out, contrast=None):
    data = json.load(open(path, encoding="utf-8"))
    rng = random.Random(7)
    groups = defaultdict(list)
    for r in data["rows"]:
        groups[(r["V"], r["kind"])].append(r)
    res = {"source": str(path), "groups": {}}
    for (V, kind), rows in sorted(groups.items()):
        g = {"histories": len(rows), "paired": {}, "arms": {}, "lifecycle": {}, "causal": {}, "overlap": {}}
        keys = set()
        for r in rows:
            keys.update(r["paired"].keys())
        for k in sorted(keys):
            for part in ("main", "resistant"):
                xs = [r["paired"][k][part]["mean"] for r in rows if k in r["paired"]]
                g["paired"][f"{k} [{part}]"] = summarize(xs, rng)
        for arm in sorted({a for r in rows for a in r["arms"]}):
            g["arms"][arm] = {"main_mean": round(statistics.fmean(r["arms"][arm]["main_mean"] for r in rows), 4),
                              "resistant_mean": round(statistics.fmean(r["arms"][arm]["resistant_mean"] for r in rows), 4),
                              "unsound_total": sum(r["arms"][arm]["unsound"] for r in rows)}
        H = max(int(k) for k in rows[0]["snapshots"])
        acq = statistics.fmean(r["acq_exp"]["cpu"] for r in rows)
        e_exec = statistics.fmean(r["arms"][f"exp@{H}"]["run_cpu_main"] for r in rows) / (len(rows[0]["arms"][f"exp@{H}"]["main_per_family"]) * data["per_family_tests"])
        i_exec = statistics.fmean(r["arms"]["inference"]["run_cpu_main"] for r in rows) / (len(rows[0]["arms"]["inference"]["main_per_family"]) * data["per_family_tests"])
        c_exec = statistics.fmean(r["arms"]["census"]["run_cpu_main"] for r in rows) / (len(rows[0]["arms"]["census"]["main_per_family"]) * data["per_family_tests"])
        g["lifecycle"] = {"experience_acquisition_seconds": round(acq, 4), "exec_seconds_per_target": {"experience": round(e_exec, 6), "inference": round(i_exec, 6), "census": round(c_exec, 6)},
                          "crossover_targets_experience_vs_inference": (round(acq / (i_exec - e_exec)) if i_exec > e_exec else None),
                          "note": "wall seconds, single process; experience total = acquisition + H x exec; inference total = H x exec (setup shared)"}
        g["causal"] = {k: statistics.fmean(r["causal"][k] for r in rows) for k in rows[0]["causal"]}
        g["overlap"] = {k: round(statistics.fmean(r["overlap_mean"][k] for r in rows), 4) for k in ("exact", "renaming", "semantic")}
        res["groups"][f"V{V}/{kind}"] = g
    if contrast:
        c = json.load(open(contrast, encoding="utf-8"))
        by = defaultdict(list)
        for r in c["rows"]:
            by[r["V"]].append(r)
        res["contrast"] = {f"V{V}": {"D": summarize([r["D"] for r in rs], rng), "D_vs_generic_offline": summarize([r["D_vs_generic_offline"] for r in rs], rng),
                                     "own_family_gain": summarize([(r["reduction_vs_census"]["K_A"]["H_A"] + r["reduction_vs_census"]["K_B"]["H_B"]) / 2 for r in rs], rng),
                                     "generic_offline_gain": summarize([(r["reduction_vs_census"]["K_O"]["H_A"] + r["reduction_vs_census"]["K_O"]["H_B"]) / 2 for r in rs], rng)}
                           for V, rs in by.items()}
    pathlib.Path(out).write_text(json.dumps(res, indent=1) + "\n", encoding="utf-8", newline="\n")
    for gk, g in res["groups"].items():
        print(gk, "histories", g["histories"], "overlap", g["overlap"], "causal", g["causal"])
        for k, v in g["paired"].items():
            if "exp@480" in k:
                print("   ", k, "mean", v["mean"], "sd", v["sd"], "worst", v["worst"], "t95", v["t95"])
        print("   lifecycle", g["lifecycle"])
    if "contrast" in res:
        for k, v in res["contrast"].items():
            print(k, {x: (y["mean"], y["sd"], y["worst"]) for x, y in v.items()})


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)
