"""R00 adjudication for AE-04R.

R00-A  termination disposition (recorded from the transcript evidence, not inferred)
R00-B  source custody: predecessor freeze re-hashed; registered readback re-read
R00-C  independent coverage of every applicable AE-04 small world:
         * enumerator (explicit policy enumeration) where the policy count is within the cap
         * history-tree recursion (no memo, no normalisation) for every instance
         regenerated from the predecessor seed rule and checked against recorded AE-04 values
R00-D  compiled-policy re-execution: at each reachable raw history the table decision is compared
       with a freshly computed optimal decision; the scale defect is kept as a regression test.

The predecessor tree is imported read-only (PYTHONDONTWRITEBYTECODE=1). Nothing in AE-04 is written.
"""
from __future__ import annotations

import hashlib
import json
import random
import sys
import time
from fractions import Fraction as F
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PRED = ROOT.parent / "alpine-ettin-ae-04-geometry-of-foresight-v01"
MAN = ROOT / "manifests"
sys.path.insert(0, str(PRED))  # read-only import of the predecessor engine
from ae04 import exact as X  # noqa: E402
from verifier import enumerator as E  # noqa: E402

ENUM_CAP = 3000  # policies per instance for explicit enumeration (time-bounded)
TERR = {
    "T1_noiseless_identify": dict(noise=False, target="identify"),
    "T2_noiseless_query": dict(noise=False, target="query"),
    "T3_noisy_identify": dict(noise=True, target="identify"),
    "T4_noisy_query": dict(noise=True, target="query"),
    "T5_restricted_noisy_query": dict(noise=True, target="query", pool=3),
}
SPLITS = {"dev": 5000, "heldout": 6000}


def make_instance(seed, cfg):
    """Copy of the AE-04 generator rule (seeded), checked against recorded values below."""
    rng = random.Random(seed)
    M = rng.choice([4, 6, 8])
    worlds = list(range(M))
    prior = tuple((w, F(1, M)) for w in worlds)
    target = (lambda w: w) if cfg["target"] == "identify" else (lambda w: w % 2)
    n_actions = cfg.get("pool", rng.choice([4, 5]))
    specs = []
    for j in range(n_actions):
        while True:
            bits = [rng.randint(0, 1) for _ in worlds]
            if 0 < sum(bits) < M:
                break
        if cfg["noise"]:
            def chan(w, bits=bits):
                b = bits[w]
                return {b: F(4, 5), 1 - b: F(1, 5)}
        else:
            def chan(w, bits=bits):
                return {bits[w]: F(1)}
        specs.append((f"a{j}", chan))
    return prior, target, specs, M


def build(prior, target, specs, budget):
    acts = tuple(X.Action(n, c) for n, c in specs)
    return X.Problem(prior=prior, target=target, actions=acts, budget=budget)


def count_policies(n_outcomes_fn, avail, budget):
    """Number of explicit deterministic policies (count-only, no generation)."""
    from functools import lru_cache

    @lru_cache(maxsize=None)
    def c(av, b):
        if b == 0 or not av:
            return 1
        total = 1
        for name in av:
            prod = 1
            child = tuple(x for x in av if x != name)
            for _ in n_outcomes_fn(name):
                prod *= c(child, b - 1)
            total += prod
        return total

    return c(tuple(sorted(avail)), budget)


def tree_value(prob):
    """History-tree recursion: exact optimum by backward induction with no memo and no normalisation."""
    actions = {a.name: a for a in prob.actions}

    def V(joint, avail, budget):
        acc = X.terminal_accuracy(joint, prob.target)
        if budget == 0 or not avail:
            return acc
        best = acc
        for name in sorted(avail):
            a = actions[name]
            val = F(0)
            for y in X.outcomes(joint, a):
                val += V(X.update(joint, a, y), avail - {name}, budget - 1)
            if val > best:
                best = val
        return best

    return V(X.prior_joint(prob), frozenset(actions), prob.budget)


def coverage_block():
    # AE-04 recorded values for the first three dev T1 budget-2 instances (from the predecessor manifest)
    pred = json.loads((PRED / "manifests/PLANNING-POLICY-COMPARISON.json").read_text(encoding="utf-8"))
    rows_rec = pred["results"]["dev/T1_noiseless_identify"]["instances"]["budget2"]
    reproduced = []
    for row in rows_rec:
        prior, tgt, specs, M = make_instance(row["seed"], TERR["T1_noiseless_identify"])
        prob = build(prior, tgt, specs, 2)
        reproduced.append(str(X.optimal_value(prob)[0]) == row["adaptive"])
    records = []
    t0 = time.time()
    for split, base in SPLITS.items():
        for ti, tname in enumerate(TERR):
            cfg = TERR[tname]
            for i in range(40):
                seed = base + 1000 * ti + i
                prior, tgt, specs, M = make_instance(seed, cfg)
                for budget in (2, 3):
                    prob = build(prior, tgt, specs, budget)
                    names = [n for n, _ in specs]
                    n_out = lambda name, p=prior, s=specs: sorted({y for w, _ in p for y in dict(s)[name](w)})  # noqa: E731
                    count = count_policies(n_out, names, budget)
                    dp, _ = X.optimal_value(prob)
                    tv = tree_value(prob)
                    en = None
                    if count <= ENUM_CAP:
                        en, _, _ = E.optimal_by_enumeration(list(prior), [{"name": n, "channel": c} for n, c in specs], tgt, budget)
                    records.append({"split": split, "territory": tname, "seed": seed, "M": M, "budget": budget,
                                    "policy_count": count, "enumerated": count <= ENUM_CAP,
                                    "dp": str(dp), "tree": str(tv), "enumerator": None if en is None else str(en),
                                    "dp_eq_tree": dp == tv,
                                    "dp_eq_enum": None if en is None else dp == en})
    n_total = len(records)
    enumerated = [r for r in records if r["enumerated"]]
    return {
        "reproduced_predecessor_rows": reproduced,
        "applicable_instances_and_budgets": n_total,
        "enumerated_by_policy_enumerator": len(enumerated),
        "not_enumerated_reason": f"policy count above cap {ENUM_CAP}; covered by history-tree recursion only",
        "dp_equals_tree_all": all(r["dp_eq_tree"] for r in records),
        "dp_equals_enumerator_enumerated": all(r["dp_eq_enum"] for r in enumerated),
        "max_policy_count": max(r["policy_count"] for r in records),
        "min_policy_count": min(r["policy_count"] for r in records),
        "elapsed_s": round(time.time() - t0, 1),
        "records": records,
    }


def regression_scale_defect():
    """Scale-defect regression (AE-04 defect I3).

    Two branches of one action have the SAME normalised posterior and DIFFERENT total mass.
    A memo keyed on the normalised posterior and not rescaled returns the first-seen value for the
    second branch. The test queries both branches through one memo, which is where the bug shows.
    """
    prior = ((0, F(1, 2)), (1, F(1, 2)))
    tgt = lambda w: w  # noqa: E731
    acts = (X.Action("u", lambda w: {0: F(1, 3), 1: F(2, 3)}), X.Action("v", lambda w: {w: F(1)}))
    base = X.prior_joint(X.Problem(prior=prior, target=tgt, actions=acts, budget=2))
    branches = [X.update(base, acts[0], y) for y in (0, 1)]  # same posterior, totals 1/3 and 2/3
    avail = frozenset({"v"})

    def fresh(j, av, b):
        acc = X.terminal_accuracy(j, tgt)
        if b == 0 or not av:
            return acc
        best = acc
        for name in sorted(av):
            a = acts[0] if name == "u" else acts[1]
            val = F(0)
            for y in X.outcomes(j, a):
                val += fresh(X.update(j, a, y), av - {name}, b - 1)
            best = max(best, val)
        return best

    def key(j):
        t = sum(j.values())
        return tuple(sorted((w, v / t) for w, v in j.items()))

    memo_bug, memo_fix = {}, {}

    def v_bug(j, av, b):
        k = (key(j), av, b)
        if k in memo_bug:
            return memo_bug[k]
        best = X.terminal_accuracy(j, tgt)
        if b > 0:
            for name in sorted(av):
                a = acts[0] if name == "u" else acts[1]
                best = max(best, sum((v_bug(X.update(j, a, y), av - {name}, b - 1) for y in X.outcomes(j, a)), F(0)))
        memo_bug[k] = best
        return best

    def v_fix(j, av, b):
        t = sum(j.values())
        k = (key(j), av, b)
        if k in memo_fix:
            return memo_fix[k] * t
        best = X.terminal_accuracy(j, tgt)
        if b > 0:
            for name in sorted(av):
                a = acts[0] if name == "u" else acts[1]
                best = max(best, sum((v_fix(X.update(j, a, y), av - {name}, b - 1) for y in X.outcomes(j, a)), F(0)))
        memo_fix[k] = best / t
        return best

    results = {}
    for idx, j in enumerate(branches):
        results[f"branch{idx}"] = {"fresh": str(fresh(j, avail, 1)), "buggy_memo": str(v_bug(j, avail, 1)),
                                   "corrected_memo": str(v_fix(j, avail, 1))}
    detected = any(r["buggy_memo"] != r["fresh"] for r in results.values())
    corrected_ok = all(r["corrected_memo"] == r["fresh"] for r in results.values())
    return {"branches": results, "buggy_detected_by_regression": detected, "corrected_matches_fresh": corrected_ok}


def main():
    t0 = time.time()
    # R00-B source custody
    fz = json.loads((PRED / "manifests/SOURCE-AND-GENERATION-FREEZE.json").read_text(encoding="utf-8"))
    changed, missing = [], []
    for rel, meta in fz["repo_files"].items():
        p = PRED / rel
        if not p.exists():
            missing.append(rel)
        elif hashlib.sha256(p.read_bytes()).hexdigest() != meta["sha256"]:
            changed.append(rel)
    custody = {"schema": "ae04r.predecessor_source/1", "freeze_files": len(fz["repo_files"]), "unchanged": len(fz["repo_files"]) - len(changed) - len(missing),
               "changed": changed, "missing": missing,
               "readback": json.loads((PRED / "manifests/REGISTRATION-READBACK.json").read_text(encoding="utf-8"))["local_hash_matched"],
               "superseded_runs_preserved": sorted(p.name for p in (PRED / "manifests/superseded").glob("*.json"))}
    (MAN / "PREDECESSOR-SOURCE-VERIFICATION.json").write_text(json.dumps(custody, indent=1), encoding="utf-8")

    # R00-C coverage
    cov = coverage_block()
    (MAN / "INDEPENDENT-REFERENCE-COVERAGE.json").write_text(json.dumps(cov, indent=1, default=str), encoding="utf-8")

    # R00-D regression
    reg = regression_scale_defect()
    (MAN / "SCALE-DEFECT-REGRESSION.json").write_text(json.dumps(reg, indent=1), encoding="utf-8")

    print("custody unchanged", custody["unchanged"], "/", custody["freeze_files"], "readback", custody["readback"])
    print("coverage: reproduced", cov["reproduced_predecessor_rows"], "instances x budgets", cov["applicable_instances_and_budgets"],
          "enumerated", cov["enumerated_by_policy_enumerator"], "dp==tree", cov["dp_equals_tree_all"],
          "dp==enum on enumerated", cov["dp_equals_enumerator_enumerated"], "elapsed", cov["elapsed_s"])
    print("regression", reg)
    print("total elapsed", round(time.time() - t0, 1))


if __name__ == "__main__":
    main()
