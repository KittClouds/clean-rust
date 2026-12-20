"""Enumerates every seed the exposed and fresh stages use, by role, and asserts disjointness within each role.

    python -B analysis3/seed_ledger.py <out.json>
"""
import json
import pathlib
import sys

KINDS = ("natural", "gaprich", "mixed", "abs", "dist", "dem")
FAMILIES3 = 9


def screen(base, Vs, kinds, n):
    out = {"history": [], "history_synthetic_offline": [], "tests_main": [], "tests_resistant": []}
    for V in Vs:
        tb = base + 100 * V
        out["tests_main"] += [tb + 10 * i for i in range(FAMILIES3)]
        out["tests_resistant"].append(tb + 99)
        for k in kinds:
            for s in range(n):
                h = base + 1000 * V + 50 * KINDS.index(k) + s
                out["history"].append(h)
                out["history_synthetic_offline"].append(h + 7777)
    return out


def contrast(base, Vs, n, exam=60):
    out = {"contrast_learn": [], "contrast_exam": [], "contrast_main": []}
    for V in Vs:
        out["contrast_exam"] += [base + 100 * V + 1, base + 100 * V + 2]
        out["contrast_main"] += [base + 100 * V + 3]
        for s in range(n):
            seed = base + 1000 * V + s
            out["contrast_learn"] += [seed, seed + 500, seed + 900]
    return out


def main(path):
    exposed = {**screen(9500, (4, 10, 12), ("natural", "gaprich"), 5), **contrast(9800, (4, 10, 12), 6), "calibration": [20261215],
               "rename": [9400, 9499] + list(range(9410, 9413)), "profile": [9301, 9302, 9303] + [9301 + 10 * i + s for i in range(3) for s in range(5)]}
    fresh = {**screen(5100, (4, 10, 12), ("natural", "gaprich"), 20), **contrast(5800, (4, 10, 12), 20), "calibration": [5000],
             "rename": [5400, 5499] + list(range(5410, 5420)), "profile": [5901, 5902, 5903, 5904, 5905, 5911, 5912, 5913, 5914, 5915, 5921, 5922, 5923, 5924, 5925]}
    res = {"exposed": {k: [min(v), max(v), len(v)] for k, v in exposed.items()}, "fresh": {k: [min(v), max(v), len(v)] for k, v in fresh.items()}}
    problems = []
    for role in fresh:
        if len(set(fresh[role])) != len(fresh[role]):
            problems.append(f"duplicate within fresh {role}")
        shared = set(fresh[role]) & set(exposed.get(role, []))
        if shared:
            problems.append(f"{role}: fresh seeds also exposed: {sorted(shared)[:5]}")
    allx = {s for v in exposed.values() for s in v}
    cross = sorted({s for v in fresh.values() for s in v} & allx)
    res["same_role_collisions"] = problems
    res["cross_role_numeric_collisions"] = cross[:30]
    res["note"] = "cross-role equal integers seed different generators for different purposes; reported, not forbidden"
    pathlib.Path(path).write_text(json.dumps(res, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(res, indent=1))
    if problems:
        raise SystemExit(1)


if __name__ == "__main__":
    main(sys.argv[1])
