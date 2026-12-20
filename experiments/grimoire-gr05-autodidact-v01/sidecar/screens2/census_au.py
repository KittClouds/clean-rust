"""Exhaustive paired anti-unification census (3 atoms, terms of size <= 7) with adverse controls.

Every non-minimal term l of the unpruned census is paired with the smallest equal term r of its class. For each
pair and each mode (whole, shape, typed) all generalisations are enumerated and verified. Reported: totals, the
valid laws (canonical, deduplicated), the instance-valid but universally invalid generalisations (adverse
controls), censored candidates, and any failure of the independent re-check (must be zero).

    python -B sidecar/screens2/census_au.py <receipt.json>
"""
import json
import pathlib
import random
import sys
from collections import Counter

HERE = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / "ad"))
sys.path.insert(0, str(HERE / "ad2"))

from census import Census, learn  # noqa: E402
from au import generalizations, independent_recheck, instance_recovers, verify  # noqa: E402
from pattern import Cost, canonical, dense  # noqa: E402
from terms import fmt, size  # noqa: E402

V, DEPTH = 3, 7


def main(out_path):
    c = Census(V, semantic=False)
    c.extend_to(DEPTH)
    pairs = []
    for level in c.levels:
        for t in level:
            best = c.best[c.signature(t)]
            if size(best) < size(t):
                pairs.append((t, best))
    census_rules, _d, _a, _r = learn(c.levels, c.ws, key=c.signature)
    census_keys = {canonical(l, r) for l, r in census_rules}

    report = {"scope": "exhaustive paired AU census, 3 atoms, size <= 7; development data",
              "pairs": len(pairs), "census_rules": len(census_rules), "modes": {}}
    all_valid = {}
    for mode in ("whole", "shape", "typed"):
        cost = Cost()
        rng = random.Random(7)
        valid, invalid, censored, recheck_fail, nonrecover = {}, {}, 0, 0, 0
        for l, r in pairs:
            for L, R, info in generalizations(l, r, mode, cost):
                if not instance_recovers(L, R, l, r):
                    nonrecover += 1
                key = (L, R)
                if key in valid or key in invalid:
                    continue
                v = verify(L, R, cost)
                if v["status"] == "censored":
                    censored += 1
                elif v["status"] == "valid":
                    ok, why = independent_recheck(L, R, cost, rng)
                    if not ok:
                        recheck_fail += 1
                    valid[key] = info
                else:
                    invalid[key] = {"counterexamples": v["counterexamples"][:1], "equal_worlds": v["equal_worlds"],
                                    "worlds": v["worlds"]}
        sizes_L = Counter(size(k[0]) for k in valid)
        report["modes"][mode] = {
            "candidates_enumerated": cost.candidates,
            "distinct_valid_laws": len(valid),
            "distinct_invalid_generalisations": len(invalid),
            "censored": censored,
            "independent_recheck_failures": recheck_fail,
            "instance_recovery_failures": nonrecover,
            "valid_law_lhs_size_histogram": dict(sorted(sizes_L.items())),
            "census_rules_recovered_exactly": sum(1 for k in census_keys if k in valid),
            "census_rules": len(census_keys),
            "cost": cost.as_dict(),
            "adverse_examples": [
                {"rule": f"{fmt(k[0])} -> {fmt(k[1])}", **v} for k, v in list(invalid.items())[:5]],
        }
        all_valid[mode] = set(valid)
    # generality: shape laws not already present as whole laws
    report["shape_laws_not_whole"] = len(all_valid["shape"] - all_valid["whole"])
    report["whole_laws_not_shape"] = len(all_valid["whole"] - all_valid["shape"])
    pathlib.Path(out_path).write_text(json.dumps(report, indent=2, default=str) + "\n", encoding="utf-8", newline="\n")
    for mode, m in report["modes"].items():
        print(mode, {k: m[k] for k in ("candidates_enumerated", "distinct_valid_laws", "distinct_invalid_generalisations",
                                       "censored", "independent_recheck_failures", "instance_recovery_failures",
                                       "census_rules_recovered_exactly", "census_rules")})
    print("shape-not-whole", report["shape_laws_not_whole"], "whole-not-shape", report["whole_laws_not_shape"],
          "pairs", report["pairs"])


if __name__ == "__main__":
    main(sys.argv[1])
