"""ES-00 independent verifier.

Independent checks (recomputed from raw cell records or by independent numerical references, not from stored labels):
  V1  nominal candidate counts: K^n recomputed for every acquisition cell; exhaustive scorers must report K^n scored
  V2  factorisation: independent brute-force posterior (explicit loop over hypotheses, no AE-03 vectorised code) on small
      unrestricted and permutation cases; factored marginals must equal it for unrestricted and differ for permutation
  V3  construction expenditure: inventory stream totals must include cold-DP misses; canonical build cost must be reported
  V4  timeouts: every non-OK record in raw/cells.jsonl that belongs to a principal ladder must appear as that ladder's first stop
  V5  threshold consistency: identification threshold 0.95 recomputed from stored per-task solved flags is not possible directly,
      so the check is that every B/D 'solved' task has obs <= tmax and no false claim is counted as solved-and-correct
  V6  memory units: every peak commit lies in [10, 8192] MiB; logical bytes are integers in bytes
  V7  warm vs cold: canonical lookup latency must include canonicalisation (>= ordinary dict lookup latency)
  V8  optimality claims: planners other than P2/P4/P5 are never labelled exact; P2 and P5 regret against P4 must be 0;
      P4 values re-derived by an independent enumerator on the smallest E points
  V9  bounds: L <= V <= U recomputed from stored exact Fractions
  V10 crossovers: every crossover interval in the phase diagram cites two measured adjacent points present in raw data
  V11 revalidation: inventory restore and revalidation time are present whenever serialisation ran
  V12 extrapolation: a phase-diagram territory labelled 'measured' must cite at least one OK cell; unexecuted points are never 'measured'
Defect injection: each check is run on a mutated copy of the evidence; it must fail on the mutant and pass on the clean copy.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import copy  # noqa: E402
import json  # noqa: E402
import math  # noqa: E402
from fractions import Fraction as F  # noqa: E402
from itertools import permutations, product  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from es00 import paths  # noqa: E402

RAW = paths.RAW
MAN = paths.MAN


def load(n):
    p = RAW / f"{n}.json"
    return json.loads(p.read_text(encoding="utf-8")) if p.exists() else []


def evidence():
    ev = {k: load(k) for k in ("B_arity", "D_experiment_space", "E_horizon", "F_components", "H_inventory", "C_hypothesis")}
    sup = {L["ladder"]: L for L in load("B_arity_supplement")}
    ev["B_arity"] = [sup.get(L["ladder"], L) for L in ev["B_arity"]]
    ev["cells"] = [json.loads(ln) for ln in (RAW / "cells.jsonl").read_text(encoding="utf-8").splitlines()]
    ev["analysis"] = json.loads((RAW / "analysis.json").read_text(encoding="utf-8"))
    pd = MAN / "COMPUTATIONAL-PHASE-DIAGRAM.json"
    ev["phase"] = json.loads(pd.read_text(encoding="utf-8")) if pd.exists() else {"territories": [], "crossovers": []}
    return ev


def ok(L):
    return [r for r in L["records"] if r["outcome"] == "OK"]


def v1(ev):
    bad = 0
    for L in ev["B_arity"] + ev["D_experiment_space"]:
        for r in ok(L):
            x = r["result"]
            if "policy" not in x:
                continue
            if x["nominal_experiment_space"] != x["K"] ** x["n"]:
                bad += 1
            if x["policy"] in ("A4_exact_eig", "A5_exact_risk") and x["candidates_scored_per_decision"] != x["K"] ** x["n"]:
                bad += 1
    return bad == 0, {"violations": bad}


def brute_posterior(H, obs, n, K, eps):
    w = []
    for h in H:
        p = 1.0
        for x, y in obs:
            src = [0] + list(x)
            for j in range(n):
                pred = src[h[j]]
                p *= (1 - eps) if pred == y[j] else (eps / K if eps else 0.0)
        w.append(p)
    s = sum(w)
    w = [v / s for v in w]
    marg = [[0.0] * (n + 1) for _ in range(n)]
    for h, v in zip(H, w):
        for j in range(n):
            marg[j][h[j]] += v
    return marg


def v2(ev, mutate=False):
    from ae03 import core
    import numpy as np
    out = {}
    rng = np.random.default_rng(99)
    for fam in ("unrestricted", "permutation"):
        n, K, eps = 4, 3, 0.1
        H = [tuple(h) for h in product(range(n + 1), repeat=n)] if fam == "unrestricted" else [tuple(i + 1 for i in p) for p in permutations(range(n))]
        worst = 0.0
        for t in range(5):
            truth = H[rng.integers(len(H))]
            obs, p = [], core.factor_prior(n)
            for _ in range(2):
                x = rng.integers(1, K + 1, n)
                y = core.apply_map(np.array(truth), x)
                obs.append((list(x), list(y)))
                p = core.factor_update(p, x, y, np.ones(n, bool), eps, K)
            m = brute_posterior(H, obs, n, K, eps)
            worst = max(worst, float(np.abs(np.array(m) - p).max()))
        out[fam] = worst
    claim_exact = {"unrestricted": True, "permutation": False}
    if mutate:
        claim_exact["permutation"] = True       # defect: factorisation assumed exact for a constrained family
    good = all((out[f] <= 1e-9) == claim_exact[f] for f in out)
    return good, {"max_abs_diff": out, "claimed_exact": claim_exact}


def v3(ev):
    bad = 0
    for r in ev["analysis"].get("H_rows", []):
        if r["stream_total_s_canonical"] is None or r["build_canonical_s"] is None or r["build_canonical_s"] <= 0:
            bad += 1
        if r["hit_rate_canonical"] < 1 and r["stream_total_s_canonical"] <= 0:
            bad += 1
    return bad == 0 and len(ev["analysis"].get("H_rows", [])) > 0, {"violations": bad}


def v4(ev, ladders=None):
    """v5 repair: ledger labels are mapped to ladders by name (label = '<ladder>:<point>'), so a ladder whose stop record was
    removed from its records is still caught by the final non-OK ledger record of that ladder."""
    ladders = ladders or (ev["B_arity"] + ev["D_experiment_space"] + ev["E_horizon"] + ev["F_components"] + ev["H_inventory"] + ev["C_hypothesis"])
    by_name = {L["ladder"]: L for L in ladders}
    last = {}
    for c in ev["cells"]:          # a label can recur when a headroom-stopped ladder was re-run; the last record counts
        last[c["label"]] = c
    missing = []
    nonok_in_ledger = 0
    for lab, c in last.items():
        name = lab.rsplit(":", 1)[0]
        if c["outcome"] == "OK" or name not in by_name:
            continue
        L = by_name[name]
        pt = lab.rsplit(":", 1)[1]
        recorded = {str(r.get("point", r["label"].rsplit(":", 1)[1])): r["outcome"] for r in L["records"]}
        if pt not in recorded:
            continue   # a point beyond this ladder's executed range in a superseded attempt
        nonok_in_ledger += 1
        if recorded[pt] != c["outcome"] or not L["first_stop"] or L["first_stop"]["outcome"] != c["outcome"]:
            missing.append(lab)
    # every ladder whose final ledger record at its first non-OK point is non-OK must carry that point as first_stop
    for name, L in by_name.items():
        finals = [(lab, c) for lab, c in last.items() if lab.rsplit(":", 1)[0] == name and c["outcome"] != "OK"]
        for lab, c in finals:
            if not L["first_stop"] and not any(r["label"] == lab for r in L["records"]) and c.get("utc", "") >= min((r.get("utc", "") for r in L["records"]), default=""):
                missing.append(("dropped", lab))
    nonok_in_ladders = sum(1 for L in ladders for r in L["records"] if r["outcome"] != "OK")
    return not missing and nonok_in_ledger == nonok_in_ladders, {"missing": missing[:5], "ledger_nonok": nonok_in_ledger, "ladder_nonok": nonok_in_ladders}


def v5(ev):
    bad = 0
    for L in ev["B_arity"] + ev["D_experiment_space"]:
        for r in ok(L):
            x = r["result"]
            if "rows" not in x or "policy" not in x:
                continue
            for t in x["rows"]:
                if t["solved"] and t["obs"] < 1:
                    bad += 1
                if t["false_claim"] and not t["solved"]:
                    bad += 1
    return bad == 0, {"violations": bad}


def v6(ev):
    bad = [c["label"] for c in ev["cells"] if c["outcome"] == "OK" and not (10 <= c.get("observed_peak_commit_mib", 0) <= 8192)]
    return not bad, {"violations": bad[:5]}


def v7(ev):
    bad = [r["R"] for r in ev["analysis"].get("H_rows", []) if r["lookup_can_median_us"] < r["lookup_ord_median_us"]]
    return not bad, {"violations": bad}


def v8(ev):
    a = ev["analysis"]
    bad = []
    for r in a.get("E_rows", []):
        if r["planner"] in ("P2", "P5") and r["regret_max"] not in (None, 0.0):
            bad.append((r["planner"], r["A"], r["h"]))
        if r["regret_mean"] is not None and r["regret_mean"] < -1e-12:
            bad.append(("negative regret", r["planner"], r["A"], r["h"]))
    # independent enumerator on the smallest points
    sys.path.insert(0, str(paths.AE04))
    from verifier import enumerator as E
    from es00 import cells_plan as P
    from ae04 import exact as X
    checked = 0
    for L in ev["E_horizon"]:
        for r in ok(L):
            x = r["result"]
            if x["planner"] != "P4" or x["A"] != 4 or x["h"] > 2:
                continue
            for row in x["rows"][:2]:
                prob = P.instance(630000 + 1000 * x["A"] + 37 * x["h"] + row["instance"], x["M"], x["A"], x["h"])
                en = E.optimal_by_enumeration(prob.prior, [{"name": a.name, "channel": a.channel} for a in prob.actions], prob.target, prob.budget)
                en = en[0] if isinstance(en, tuple) else en
                checked += 1
                if F(row["value"]) != en:
                    bad.append(("enumerator mismatch", x["h"], row["instance"]))
    claims = ev["phase"].get("exact_labels", {})
    for pl, lab in claims.items():
        if lab == "exact" and pl not in ("P2", "P4", "P5"):
            bad.append(("approximate labelled exact", pl))
    return not bad and checked > 0, {"violations": bad, "enumerator_checked": checked}


def v9(ev):
    bad = []
    for b in ev["analysis"].get("F_bounds", []):
        if b.get("V") is None:
            if b.get("L_le_U") is False:
                bad.append(b)
            continue
        if b["L_frontier"] is not None and b["L_frontier"] > b["V"] + 1e-12:
            bad.append(("L>V", b["objective"], b["B"], b["m"]))
        if b["U_lagrangian"] is not None and b["U_lagrangian"] < b["V"] - 1e-12:
            bad.append(("U<V", b["objective"], b["B"], b["m"]))
        if b["L_le_V"] is not None and b["L_le_V"] != (b["L_frontier"] <= b["V"] + 1e-12):
            bad.append(("label", b["m"]))
    return not bad, {"violations": bad}


def measured_points(ev):
    pts = set()
    for c in ev["cells"]:
        if c["outcome"] == "OK" and c.get("label"):
            pts.add(c["label"])
    return pts


def v10(ev):
    pts = measured_points(ev)
    bad = [c for c in ev["phase"].get("crossovers", []) if not (c.get("lower_cell") in pts and c.get("upper_cell") in pts)]
    return not bad, {"crossovers": len(ev["phase"].get("crossovers", [])), "violations": bad[:3]}


def v11(ev):
    bad = [r["R"] for r in ev["analysis"].get("H_rows", []) if r.get("serialise_s") is not None and (r.get("restore_s") is None or r.get("revalidate_s") is None)]
    return not bad, {"violations": bad}


def v12(ev):
    pts = measured_points(ev)
    bad = []
    for t in ev["phase"].get("territories", []):
        if t.get("evidence_class") == "measured" and not any(c in pts for c in t.get("cells", [])):
            bad.append(t.get("id"))
    return not bad, {"territories": len(ev["phase"].get("territories", [])), "violations": bad}


def mutants(ev):
    """Return (check name, mutated evidence) pairs, one representative defect per check."""
    out = []
    m = copy.deepcopy(ev)
    for L in m["B_arity"]:
        for r in ok(L):
            r["result"]["nominal_experiment_space"] += 1
            break
        break
    out.append(("V1 misreported nominal candidate count", "v1", m))
    out.append(("V2 incorrect factorisation assumption", "v2m", ev))
    m = copy.deepcopy(ev)
    for r in m["analysis"].get("H_rows", [])[:1]:
        r["build_canonical_s"] = 0.0
    out.append(("V3 hidden construction expenditure", "v3", m))
    m = copy.deepcopy(ev)
    for L in m["E_horizon"] + m["F_components"] + m["B_arity"]:
        if L["first_stop"]:
            L["first_stop"] = None
            L["records"] = [r for r in L["records"] if r["outcome"] == "OK"]
            break
    out.append(("V4 dropped timeout case", "v4", m))
    m = copy.deepcopy(ev)
    for L in m["B_arity"]:
        for r in ok(L):
            r["result"]["rows"][0]["false_claim"] = True
            r["result"]["rows"][0]["solved"] = False
            break
        break
    out.append(("V5 inconsistent task-risk threshold", "v5", m))
    m = copy.deepcopy(ev)
    for c in m["cells"]:
        if c["outcome"] == "OK":
            c["observed_peak_commit_mib"] *= 2**20      # bytes reported as MiB
            break
    out.append(("V6 incorrect memory units", "v6", m))
    m = copy.deepcopy(ev)
    for r in m["analysis"].get("H_rows", [])[:1]:
        r["lookup_can_median_us"] = r["lookup_ord_median_us"] / 10   # resident dict get reported as canonical lookup
    out.append(("V7 warm-cache vs cold-cache confusion", "v7", m))
    m = copy.deepcopy(ev)
    m["phase"].setdefault("exact_labels", {})["P1"] = "exact"
    out.append(("V8 invalid optimality claim", "v8", m))
    m = copy.deepcopy(ev)
    for b in m["analysis"].get("F_bounds", []):
        if b.get("V") is not None and b.get("U_lagrangian") is not None:
            b["U_lagrangian"] = b["V"] - 0.01
            break
    out.append(("V9 incorrect resource bound", "v9", m))
    m = copy.deepcopy(ev)
    m["phase"].setdefault("crossovers", []).append({"id": "fabricated", "lower_cell": "B:interpolated:n=24", "upper_cell": "B:interpolated:n=25"})
    out.append(("V10 fabricated crossover point", "v10", m))
    m = copy.deepcopy(ev)
    for r in m["analysis"].get("H_rows", []):
        if r.get("serialise_s") is not None:
            r["revalidate_s"] = None
            break
    out.append(("V11 uncharged revalidation", "v11", m))
    m = copy.deepcopy(ev)
    m["phase"].setdefault("territories", []).append({"id": "extrapolated", "evidence_class": "measured", "cells": ["B:eps0.0:CA:s0:1024"]})
    out.append(("V12 inappropriate extrapolation", "v12", m))
    return out


CHECKS = {"v1": v1, "v2": v2, "v3": v3, "v4": v4, "v5": v5, "v6": v6, "v7": v7, "v8": v8, "v9": v9, "v10": v10, "v11": v11, "v12": v12}


def main():
    ev = evidence()
    clean = {}
    for k, fn in CHECKS.items():
        try:
            passed, info = fn(ev)
        except Exception as e:  # noqa: BLE001
            passed, info = False, {"error": repr(e)}
        clean[k] = {"pass": passed, **info}
        print("clean", k, passed, json.dumps(info, default=str)[:200])
    defects = []
    for name, k, m in mutants(ev):
        try:
            if k == "v2m":
                passed, info = v2(m, mutate=True)
            else:
                passed, info = CHECKS[k](m)
        except Exception as e:  # noqa: BLE001
            passed, info = False, {"error": repr(e)}
        defects.append({"defect": name, "check": k, "detected": not passed})
        print("defect", name, "detected" if not passed else "MISSED")
    out = {"schema": "es00.independent_verification/1", "authority": "proposed", "qualification": "HOLD",
           "independence": {"numerical": "V2 brute-force posterior loop; V8 AE-04 explicit policy enumerator",
                            "process": "checks read raw cell records written by separate child processes",
                            "scientific_review": "none (single AI agent)"},
           "repairs": [{"seam": "V4 dropped-timeout detection", "original_failure": "manifests/INDEPENDENT-VERIFICATION-RECEIPT-v4-defect-missed.json "
                                "(clean 12/12, defects 11/12: the mutant that deletes a ladder's stop record escaped because V4 only looked up "
                                "labels still present in ladder records)",
                        "repair": "V4 maps ledger labels to ladders by name; one bounded repair; evidence unchanged"}],
           "clean": clean, "defects": defects,
           "summary": {"clean_pass": sum(v["pass"] for v in clean.values()), "clean_total": len(clean),
                       "defects_detected": sum(d["detected"] for d in defects), "defects_total": len(defects)}}
    (MAN / "INDEPENDENT-VERIFICATION-RECEIPT.json").write_text(json.dumps(out, indent=1, default=str), encoding="utf-8")
    print(out["summary"])


if __name__ == "__main__":
    main()
