"""ES-00 analysis: atlases, frontiers, scaling laws, economics, bounds and the machine-readable phase-diagram inputs.

Reads raw/{B_arity,C_hypothesis,D_experiment_space,E_horizon,F_components,G_coupling,H_inventory,I_constructive}.json.
Writes manifests/*.json frontiers and raw/analysis.json (consumed by es00_report.py). Nothing here re-runs a mechanism.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
import math  # noqa: E402
from collections import defaultdict  # noqa: E402
from fractions import Fraction as F  # noqa: E402
from pathlib import Path  # noqa: E402

import numpy as np  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from es00 import paths  # noqa: E402

RNG = np.random.default_rng(7)
PRICES = {"10us": 1e-5, "100us": 1e-4, "1ms": 1e-3, "10ms": 1e-2, "100ms": 1e-1, "1s": 1.0}
AE03_FIT_S = {31: 51.0, 32: 51.3, 33: 51.9}   # recorded AE-03 proposal training expenditure (ACQUISITION-POLICY-COMPARISON)


def load(name):
    p = paths.RAW / f"{name}.json"
    return json.loads(p.read_text(encoding="utf-8")) if p.exists() else []


def ok_records(ladders):
    for L in ladders:
        for r in L["records"]:
            if r["outcome"] == "OK":
                yield L, r


def stops(ladders):
    return [{"ladder": L["ladder"], "last_ok": L["last_ok"], "first_stop": L["first_stop"], "not_executed": L["not_executed"]}
            for L in ladders]


def boot_ci(x, stat=np.mean, reps=2000):
    x = np.asarray(x, float)
    if len(x) < 2:
        return [float("nan"), float("nan")]
    idx = RNG.integers(0, len(x), (reps, len(x)))
    s = np.array([stat(x[i]) for i in idx])
    return [float(np.quantile(s, 0.025)), float(np.quantile(s, 0.975))]


def paired_diff(a, b, reps=2000):
    """Grouped paired bootstrap of mean(a - b) over tasks (same task index = same world)."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = a - b
    return {"mean": float(d.mean()), "ci95": boot_ci(d, reps=reps), "n": len(d)}


def alpha(series):
    """Local scaling exponents between adjacent measured points: list of (x, y) with y > 0."""
    out = []
    pts = [(x, y) for x, y in series if y and y > 0]
    for (x1, y1), (x2, y2) in zip(pts, pts[1:]):
        out.append({"from": x1, "to": x2, "alpha": math.log(y2 / y1) / math.log(x2 / x1)})
    return out


def alpha_boot(per_point, reps=2000):
    """per_point: list of (x, array of per-task costs). Bootstrap CI of alpha on medians, resampling tasks independently."""
    out = []
    for (x1, a1), (x2, a2) in zip(per_point, per_point[1:]):
        a1, a2 = np.asarray(a1, float), np.asarray(a2, float)
        if len(a1) < 2 or len(a2) < 2 or np.median(a1) <= 0 or np.median(a2) <= 0:
            continue
        i1 = RNG.integers(0, len(a1), (reps, len(a1)))
        i2 = RNG.integers(0, len(a2), (reps, len(a2)))
        m1 = np.median(a1[i1], 1)
        m2 = np.median(a2[i2], 1)
        al = np.log(np.maximum(m2, 1e-12) / np.maximum(m1, 1e-12)) / math.log(x2 / x1)
        out.append({"from": x1, "to": x2, "alpha": float(math.log(np.median(a2) / np.median(a1)) / math.log(x2 / x1)),
                    "ci95": [float(np.quantile(al, .025)), float(np.quantile(al, .975))]})
    return out


# ------------------------------------------------------------------ B / D acquisition
def acq_table(ladders, axis):
    cells = defaultdict(dict)        # (eps, policy) -> n -> summary
    per_task = defaultdict(dict)     # (eps, policy, seed) -> n -> rows
    for L, r in ok_records(ladders):
        res = r["result"]
        if "rows" not in res or "policy" not in res:
            continue
        rows = res["rows"]
        key = (res["eps"], res["policy"], res["seed"])
        per_task[key][res["n"]] = rows
        obs = np.array([x["obs"] for x in rows], float)
        dec = np.maximum(obs, 1)
        plan_s = np.array([x["plan_ms"] for x in rows]) / 1000
        cells[(res["eps"], res["policy"], res["seed"])][res["n"]] = {
            "tasks": len(rows), "solved_rate": float(np.mean([x["solved"] for x in rows])),
            "false_claim_rate": float(np.mean([x["false_claim"] for x in rows])),
            "deferred_rate": float(np.mean([x["deferred"] for x in rows])),
            "mean_obs": float(obs.mean()), "mean_obs_ci95": boot_ci(obs), "median_obs": float(np.median(obs)),
            "accuracy_final": float(np.mean([x["accuracy_final"] for x in rows])),
            "plan_s_per_decision_median": float(np.median(plan_s / dec)),
            "plan_s_per_decision_p95": float(np.quantile(plan_s / dec, .95)) if len(rows) >= 20 else None,
            "plan_s_per_task_median": float(np.median(plan_s)), "episode_s_median": float(np.median([x["episode_s"] for x in rows])),
            "nominal_experiment_space_log10": res["nominal_experiment_space_log10"],
            "candidates_scored_per_decision": res["candidates_scored_per_decision"],
            "cell_wall_s": r["wall_s"], "cell_peak_commit_mib": r["observed_peak_commit_mib"],
            "cell_cpu_s": (r.get("child") or {}).get("cpu_user_s")}
    return cells, per_task


def matched(per_task, eps, n, a_key, b_key):
    a, b = per_task.get(a_key, {}).get(n), per_task.get(b_key, {}).get(n)
    if not a or not b or len(a) != len(b):
        return None
    return {"obs": paired_diff([x["obs"] for x in a], [x["obs"] for x in b]),
            "plan_s": paired_diff([x["plan_ms"] / 1000 for x in a], [x["plan_ms"] / 1000 for x in b]),
            "solved": paired_diff([x["solved"] for x in a], [x["solved"] for x in b])}


def economics(per_task, eps, n_values, policies):
    """J = T_internal + N_obs * c_o per task (seconds). Unsolved tasks are censored at tmax and flagged, not dropped."""
    out = {}
    for n in n_values:
        row = {}
        for pk in policies:
            rows = per_task.get(pk, {}).get(n)
            if not rows:
                continue
            plan = np.array([x["plan_ms"] / 1000 for x in rows])
            obs = np.array([x["obs"] for x in rows], float)
            row[f"{pk[1]}:s{pk[2]}"] = {"solved_rate": float(np.mean([x["solved"] for x in rows])),
                                       "J_mean_s": {lab: float(np.mean(plan + obs * c)) for lab, c in PRICES.items()},
                                       "plan_mean_s": float(plan.mean()), "obs_mean": float(obs.mean()),
                                       "false_claim_rate": float(np.mean([x["false_claim"] for x in rows]))}
        if row:
            best = {}
            for lab in PRICES:
                full = {k: v for k, v in row.items() if v["solved_rate"] >= 0.95}
                cand = full or row
                k = min(cand, key=lambda k: cand[k]["J_mean_s"][lab])
                best[lab] = {"policy": k, "J_mean_s": cand[k]["J_mean_s"][lab], "restricted_to_solved_ge_0.95": bool(full)}
            out[n] = {"policies": row, "best_by_price": best}
    return out


# ------------------------------------------------------------------ main
def main():
    A = {}
    B = load("B_arity")
    sup = {L["ladder"]: L for L in load("B_arity_supplement")}   # reruns of ladders stopped by host headroom
    A["B_superseded_headroom_stops"] = [L["ladder"] for L in B if L["ladder"] in sup]
    B = [sup.get(L["ladder"], L) for L in B]
    cellsB, ptB = acq_table(B, "n")
    A["B_cells"] = {f"eps{k[0]}|{k[1]}|s{k[2]}": v for k, v in cellsB.items()}
    A["B_stops"] = stops(B)
    learned = [("A6_learned", s) for s in (31, 32, 33)] + [("A7_learned_plus_exact", s) for s in (31, 32, 33)]
    comp = {}
    for eps in (0.0, 0.1):
        for n in (4, 8, 12, 16, 32, 64, 128):
            row = {}
            for pol, s in learned + [("A1_random", 0), ("A2_canonical", 0), ("CA_coordinate_ascent", 0), ("A4_exact_eig", 0)]:
                m = matched(ptB, eps, n, (eps, pol, s), (eps, "R32_random_plus_exact", 0))
                if m:
                    row[f"{pol}:s{s}_minus_R32"] = m
            if row:
                comp[f"eps{eps}|n{n}"] = row
    A["B_matched_vs_R32"] = comp
    A["B_scaling_plan_per_decision"] = {}
    for (eps, pol, s), byn in ptB.items():
        pts = [(n, [x["plan_ms"] / 1000 / max(1, x["obs"]) for x in rows]) for n, rows in sorted(byn.items())]
        A["B_scaling_plan_per_decision"][f"eps{eps}|{pol}|s{s}"] = alpha_boot(pts)
    A["B_economics_eps0"] = economics(ptB, 0.0, (4, 8, 16, 32, 64, 128),
                                      [(0.0, p, s) for p, s in [("A1_random", 0), ("A2_canonical", 0), ("R32_random_plus_exact", 0),
                                                                ("CA_coordinate_ascent", 0), ("A4_exact_eig", 0)] + learned])
    A["B_economics_eps0.1"] = economics(ptB, 0.1, (4, 16, 64, 128),
                                        [(0.1, p, s) for p, s in [("A1_random", 0), ("A2_canonical", 0), ("R32_random_plus_exact", 0),
                                                                  ("CA_coordinate_ascent", 0), ("A4_exact_eig", 0)] + learned])
    # lifecycle: learned proposal training charged against marginal saving vs R32 in J at each price
    life = {}
    for n, e in A["B_economics_eps0"].items():
        r32 = e["policies"].get("R32_random_plus_exact:s0")
        if not r32:
            continue
        for k, v in e["policies"].items():
            if not k.startswith(("A6", "A7")):
                continue
            seed = int(k.split(":s")[1])
            for lab in PRICES:
                saving = r32["J_mean_s"][lab] - v["J_mean_s"][lab]
                be = AE03_FIT_S[seed] / saving if saving > 0 else None
                life.setdefault(f"n{n}|{k}", {})[lab] = {"saving_per_task_s": saving, "training_s": AE03_FIT_S[seed],
                                                          "break_even_tasks": be,
                                                          "within_N_128": bool(be is not None and be <= 128),
                                                          "solved_rate": v["solved_rate"], "r32_solved_rate": r32["solved_rate"]}
    A["B_lifecycle_learned_vs_R32"] = life

    D = load("D_experiment_space")
    sc = [L for L in D if L["ladder"] == "D:scoring_cost"]
    rowsD = []
    for L, r in ok_records(sc):
        x = r["result"]
        rowsD.append({"pool": x["pool"], "n": x["n"], "exhaustive_median_s": float(np.median(x["exhaustive_s"])) if x["exhaustive_s"] else None,
                      "r32_median_s": float(np.median(x["r32_s"])), "ca_median_s": float(np.median(x["ca_s"])),
                      "ca_evaluated_median": float(np.median(x["ca_evaluated"])), "pool_bytes": x["pool_bytes"],
                      "materialise_s": x["materialise_s"],
                      "r32_best_fraction_of_exhaustive": (float(np.mean(x["r32_best"]) / x["exhaustive_best"]) if x["exhaustive_best"] else None),
                      "ca_best_fraction_of_exhaustive": (float(np.mean(x["ca_best"]) / x["exhaustive_best"]) if x["exhaustive_best"] else None),
                      "cell_peak_commit_mib": r["observed_peak_commit_mib"]})
    A["D_scoring"] = rowsD
    A["D_scoring_alpha"] = {"exhaustive_vs_pool": alpha([(r["pool"], r["exhaustive_median_s"]) for r in rowsD]),
                            "r32_vs_pool": alpha([(r["pool"], r["r32_median_s"]) for r in rowsD]),
                            "ca_vs_pool": alpha([(r["pool"], r["ca_median_s"]) for r in rowsD])}
    cellsD, ptD = acq_table([L for L in D if L["ladder"] != "D:scoring_cost"], "n")
    A["D_cells"] = {f"{k[1]}|s{k[2]}": v for k, v in cellsD.items()}
    A["D_stops"] = stops(D)
    md = {}
    for n in (7, 10, 14, 17, 20):
        row = {}
        for pol, s in [("A4_exact_eig", 0), ("CA_coordinate_ascent", 0), ("A1_random", 0)] + learned:
            m = matched(ptD, 0.0, n, (0.0, pol, s), (0.0, "R32_random_plus_exact", 0))
            if m:
                row[f"{pol}:s{s}_minus_R32"] = m
        if row:
            md[f"pool2^{n}"] = row
    A["D_matched_vs_R32"] = md
    A["D_economics"] = economics(ptD, 0.0, (7, 10, 14, 17, 20),
                                 [(0.0, p, s) for p, s in [("A1_random", 0), ("A2_canonical", 0), ("R32_random_plus_exact", 0),
                                                           ("CA_coordinate_ascent", 0), ("A4_exact_eig", 0)] + learned])

    # ------------------------------------------------------------------ C hypothesis
    C = load("C_hypothesis")
    rowsC = []
    for L, r in ok_records(C):
        x = r["result"]
        rows = x["rows"]
        rec = {"family": x["family"], "eps": x["eps"], "n": x["n"], "H": x["H"], "log10_H": x["log10_H"],
               "enumerate_s": x["enumerate_s"], "joint_bytes_logical": x["joint_table_bytes"] + x["joint_logpost_bytes"],
               "factored_bytes_logical": x["factored_bytes"], "cell_peak_commit_mib": r["observed_peak_commit_mib"],
               "max_factored_vs_joint": max(t["factored_vs_joint_max_abs"] for t in rows),
               "joint_identified": float(np.mean([t["joint_identified"] for t in rows])),
               "joint_false_identification": float(np.mean([t["joint_false_identification"] for t in rows])),
               "factored_identified": float(np.mean([t["factored_identified"] for t in rows])),
               "factored_false_identification": float(np.mean([t["factored_false_identification"] for t in rows])),
               "factored_map_in_family": float(np.mean([t["factored_map_in_family"] for t in rows])),
               "brier_joint": float(np.mean([t["brier_joint"] for t in rows])), "brier_factored": float(np.mean([t["brier_factored"] for t in rows])),
               "update_s_joint_per_obs_median": float(np.median([t["update_s_joint"] / x["max_obs"] for t in rows])),
               "update_s_factored_per_obs_median": float(np.median([t["update_s_factored"] / x["max_obs"] for t in rows])),
               "update_joint_per_obs": [t["update_s_joint"] / x["max_obs"] for t in rows]}
        for f in ("0.01", "0.1"):
            b = [t[f"bank_{f}"] for t in rows]
            rec[f"bank_{f}"] = {"size": b[0]["size"], "coverage": float(np.mean([y["covered"] for y in b])),
                                "contradicted": float(np.mean([y["contradicted"] for y in b])),
                                "identified": float(np.mean([y["identified"] for y in b])),
                                "false_identification": float(np.mean([y["false_identification"] for y in b]))}
        rowsC.append(rec)
    A["C_rows"] = [{k: v for k, v in r.items() if k != "update_joint_per_obs"} for r in rowsC]
    A["C_stops"] = stops(C)
    A["C_alpha_joint_update_vs_H"] = {}
    for fam in ("unrestricted", "permutation"):
        for eps in (0.0, 0.1):
            pts = [(r["H"], r["update_joint_per_obs"]) for r in sorted(rowsC, key=lambda r: r["H"]) if r["family"] == fam and r["eps"] == eps]
            A["C_alpha_joint_update_vs_H"][f"{fam}|eps{eps}"] = alpha_boot(pts)

    # ------------------------------------------------------------------ E horizon
    E = load("E_horizon")
    ref = {}
    for L, r in ok_records(E):
        x = r["result"]
        if x["planner"] == "P4":
            for row in x["rows"]:
                ref[(x["A"], x["h"], row["instance"])] = F(row["value"])
    rowsE = []
    for L, r in ok_records(E):
        x = r["result"]
        reg = [float(ref[(x["A"], x["h"], row["instance"])] - F(row["value"])) for row in x["rows"] if (x["A"], x["h"], row["instance"]) in ref]
        rowsE.append({"planner": x["planner"], "A": x["A"], "h": x["h"], "nominal_unmerged_tree": x["nominal_unmerged_tree"],
                      "plan_s_median": float(np.median([row["plan_s"] for row in x["rows"]])),
                      "plan_s": [row["plan_s"] for row in x["rows"]],
                      "expanded_edges_median": float(np.median([row["expanded_edges"] for row in x["rows"]])),
                      "memo_entries_median": (float(np.median([row["memo_entries"] for row in x["rows"]])) if "memo_entries" in x["rows"][0] else None),
                      "table_entries_median": (float(np.median([row["table_entries"] for row in x["rows"]])) if "table_entries" in x["rows"][0] else None),
                      "regret_mean": float(np.mean(reg)) if reg else None, "regret_max": float(np.max(reg)) if reg else None,
                      "regret_reference": "P4 exact" if reg else "unavailable (no exact reference at this point)",
                      "cell_peak_commit_mib": r["observed_peak_commit_mib"]})
    A["E_rows"] = [{k: v for k, v in r.items() if k != "plan_s"} for r in rowsE]
    A["E_stops"] = stops(E)
    A["E_alpha_vs_h"] = {}
    for pl in ("P0", "P1", "P2", "P3", "P4", "P5"):
        for Aa in (4, 8, 16):
            pts = [(r["h"], r["plan_s"]) for r in sorted(rowsE, key=lambda r: r["h"]) if r["planner"] == pl and r["A"] == Aa]
            if len(pts) > 1:
                A["E_alpha_vs_h"][f"{pl}|A{Aa}"] = alpha_boot(pts)

    # ------------------------------------------------------------------ F components and bounds
    Fl = load("F_components")
    rowsF = []
    for L, r in ok_records(Fl):
        x = r["result"]
        rowsF.append({"ladder": L["ladder"], "method": x["method"], "m": x["m"], "B": x["B"], "objective": x["objective"],
                      "value": x["value"], "plan_s": x["plan_s"], "memo": x.get("memo"), "joint_worlds": x.get("joint_worlds"),
                      "parity_m2": x.get("parity_with_admitted_pairwise"), "cell_peak_commit_mib": r["observed_peak_commit_mib"]})
    A["F_rows"] = rowsF
    A["F_stops"] = stops(Fl)
    idx = defaultdict(dict)
    for r in rowsF:
        idx[(r["objective"], r["B"], r["m"])][r["method"]] = r
    bounds, c0 = [], []
    for (obj, B, m), d in sorted(idx.items()):
        exact = d.get("joint_shared") or d.get("factored_shared")
        if obj == "add" and B == 1 and "local_C0" in d:
            c0.append({"m": m, "local_s": d["local_C0"]["plan_s"], "joint_s": d.get("joint_C0", {}).get("plan_s"),
                       "equal": (d["joint_C0"]["value"] == d["local_C0"]["value"]) if "joint_C0" in d else None,
                       "ratio_joint_over_local": (d["joint_C0"]["plan_s"] / d["local_C0"]["plan_s"]) if "joint_C0" in d else None})
        if exact and obj in ("add", "mult") and B >= 2:
            V = F(exact["value"])
            L_ = F(d["frontier_shared"]["value"]) if "frontier_shared" in d else None
            U = F(d["lagrangian_shared"]["value"]) if "lagrangian_shared" in d else None
            fj = (d["factored_shared"]["value"] == d["joint_shared"]["value"]) if ("factored_shared" in d and "joint_shared" in d) else None
            bounds.append({"objective": obj, "B": B, "m": m, "exact_source": "joint" if "joint_shared" in d else "factored",
                           "V": float(V), "L_frontier": float(L_) if L_ is not None else None, "U_lagrangian": float(U) if U is not None else None,
                           "L_le_V": (L_ <= V) if L_ is not None else None, "U_ge_V": (U >= V) if U is not None else None,
                           "frontier_regret": float(V - L_) if L_ is not None else None,
                           "bound_gap_U_minus_V": float(U - V) if U is not None else None,
                           "certified_gap_U_minus_L": float(U - L_) if (U is not None and L_ is not None) else None,
                           "factored_equals_joint": fj,
                           "times_s": {k: v["plan_s"] for k, v in d.items()}})
        elif obj == "add" and B >= 2 and "frontier_shared" in d and "lagrangian_shared" in d:
            L_, U = F(d["frontier_shared"]["value"]), F(d["lagrangian_shared"]["value"])
            bounds.append({"objective": obj, "B": B, "m": m, "exact_source": None, "V": None, "L_frontier": float(L_),
                           "U_lagrangian": float(U), "L_le_U": L_ <= U, "certified_gap_U_minus_L": float(U - L_),
                           "optimality_gap": "unknown beyond U - L (no exact reference)",
                           "times_s": {k: v["plan_s"] for k, v in d.items()}})
    A["F_C0_penalty"] = c0
    A["F_bounds"] = bounds
    A["F_false_certificates"] = sum(1 for b in bounds if b.get("L_le_V") is False or b.get("U_ge_V") is False)

    # ------------------------------------------------------------------ G coupling
    G = load("G_coupling")
    A["G_rows"] = [{k: v for k, v in r["result"].items() if not k.endswith("_value") and k not in ("factored_believed", "factored_policy_true_value")}
                   | {"cell_peak_commit_mib": r["observed_peak_commit_mib"]} for L, r in ok_records(G)]
    A["G_stops"] = stops(G)
    rows = A["G_rows"]
    if len(rows) >= 4:
        y = np.log([max(r["exact_s"], 1e-6) for r in rows])
        feats = {"m": [r["m"] for r in rows], "edges": [r["edges"] for r in rows], "treewidth": [r["treewidth"] for r in rows],
                 "max_degree": [r["max_degree"] for r in rows]}
        A["G_cost_predictors_spearman"] = {k: float(_spearman(v, y)) for k, v in feats.items()}
        regs = [r["factored_regret_f"] for r in rows if r["kind"] != "independent"]
        A["G_factored_regret_nonindependent"] = {"max": max(regs) if regs else None, "n": len(regs),
                                                 "independent_max": max([r["factored_regret_f"] for r in rows if r["kind"] == "independent"] or [0])}

    # ------------------------------------------------------------------ H inventory
    H = load("H_inventory")
    CAPF = load("CAP4096_followup")
    A["CAP4096_followup"] = [{"ladder": L["ladder"], "last_ok": L["last_ok"], "first_stop": L["first_stop"],
                              "records": [{"label": r["label"], "outcome": r["outcome"], "wall_s": r["wall_s"],
                                           "peak_commit_mib": r.get("observed_peak_commit_mib")} for r in L["records"]]} for L in CAPF]
    rowsH = []
    for L, r in list(ok_records(H)) + [(L, r) for L, r in ok_records(CAPF) if L["ladder"].startswith("H:")]:
        x = r["result"]
        qs = x["query_stats"]
        tot = {k: sum(v[k] for v in qs.values()) for k in ("n", "ord_hit", "can_hit", "ord_s", "can_s", "cold_ord_s", "cold_can_s")}
        cold_per = (x["build_ordinary_s"] / max(1, x["ordinary_entries"]))
        rowsH.append({"R": x["R"], "ordinary_entries": x["ordinary_entries"], "canonical_entries": x["canonical_entries"],
                      "canonical_duplicates_at_build": x["canonical_duplicates_at_build"],
                      "build_ordinary_s": x["build_ordinary_s"], "build_canonical_s": x["build_canonical_s"],
                      "canonicalise_at_build_s": x["canonicalise_at_build_s"],
                      "retained_bytes_canonical": x["retained_bytes_canonical"], "retained_bytes_ordinary": x["retained_bytes_ordinary"],
                      "lookup_ord_median_us": x["lookup_ord_median_us"], "lookup_can_median_us": x["lookup_can_median_us"],
                      "hit_rate_ordinary": tot["ord_hit"] / tot["n"], "hit_rate_canonical": tot["can_hit"] / tot["n"],
                      "hit_by_kind": {k: {"ordinary": v["ord_hit"] / max(1, v["n"]), "canonical": v["can_hit"] / max(1, v["n"]),
                                          "canonical_wrong_in_audit": v["can_wrong"]} for k, v in qs.items()},
                      "stream_total_s_ordinary": tot["ord_s"] + tot["cold_ord_s"],
                      "stream_total_s_canonical": tot["can_s"] + tot["cold_can_s"],
                      "stream_total_s_cold_only_estimate": cold_per * tot["n"],
                      "cold_per_problem_s": cold_per,
                      "serialise_s": x.get("serialise_s"), "disk_bytes": x.get("disk_bytes"), "restore_s": x.get("restore_s"),
                      "restore_ok": x.get("restore_ok"), "restore_sample": x.get("restore_sample"),
                      "generation_bump_refused": x.get("generation_bump_refused"), "revalidate_s": x.get("revalidate_s"),
                      "cell_wall_s": r["wall_s"], "cell_peak_commit_mib": r["observed_peak_commit_mib"], "cell_cap_mib": r.get("mem_cap_mib"),
                      "label": r["label"]})
    A["H_rows"] = rowsH
    A["H_stops"] = stops(H)

    # ------------------------------------------------------------------ I constructive
    I = load("I_constructive")
    A["I_rows"] = [{"axis": L["ladder"].split(":")[1], **r["result"], "cell_peak_commit_mib": r["observed_peak_commit_mib"]}
                   for L, r in ok_records(I)]
    A["I_stops"] = stops(I)
    A["I_alpha"] = {}
    for ax, key in (("components", "m"), ("depth", "d"), ("actions", "k"), ("budget", "B")):
        pts = [(r[key], r["dp_s"]) for r in A["I_rows"] if r["axis"] == ax]
        A["I_alpha"][ax] = {"dp_s": alpha(sorted(pts)), "memo": alpha(sorted((r[key], r["memo_states"]) for r in A["I_rows"] if r["axis"] == ax))}

    (paths.RAW / "analysis.json").write_text(json.dumps(A, indent=1, default=str), encoding="utf-8")
    print("analysis written; sections", list(A))


def _spearman(x, y):
    rx = np.argsort(np.argsort(x)).astype(float)
    ry = np.argsort(np.argsort(y)).astype(float)
    if rx.std() == 0 or ry.std() == 0:
        return float("nan")
    return float(np.corrcoef(rx, ry)[0, 1])


if __name__ == "__main__":
    main()
