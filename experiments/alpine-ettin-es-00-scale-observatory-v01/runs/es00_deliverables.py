"""ES-00 machine-readable deliverables, generated from raw/analysis.json and raw/cells.jsonl only (no mechanism is re-run).

Writes to manifests/:
  CANDIDATE-RECRUITMENT-FRONTIER.json, EXACTNESS-AND-REGRET-FRONTIER.json, MEMORY-AND-LATENCY-FRONTIER.json,
  OBSERVATION-PRICE-SENSITIVITY.json, EMPIRICAL-SCALING-LAWS.json, RESOURCE-STOP-LEDGER.json,
  COMPLETE-PHYSICAL-EXPENDITURE-LEDGER.json, COMPUTATIONAL-PHASE-DIAGRAM.json
Every territory and crossover cites ledger labels; the script refuses to write a 'measured' territory or a crossover whose
cited cells are not OK records in raw/cells.jsonl.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
import platform  # noqa: E402
from collections import defaultdict  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from es00 import paths  # noqa: E402

A = json.loads((paths.RAW / "analysis.json").read_text(encoding="utf-8"))
CELLS = [json.loads(ln) for ln in (paths.RAW / "cells.jsonl").read_text(encoding="utf-8").splitlines()]
OK = {c["label"] for c in CELLS if c["outcome"] == "OK"}
LAST = {}
for c in CELLS:
    LAST[c["label"]] = c
MAN = paths.MAN
COMMON = {"authority": "proposed", "qualification": "HOLD", "review": "AI-only (single agent); no human adjudication",
          "timing_class": "provisional (shared desktop host; background workload present, see RESOURCE-PREFLIGHT and journal)"}


def w(name, obj):
    (MAN / name).write_text(json.dumps({**COMMON, **obj}, indent=1, default=str), encoding="utf-8")


def stopclass(c):
    o = c["outcome"]
    if o == "RESOURCE_STOP_HEADROOM":
        return "host_headroom (not executed; cell never started)"
    if o == "RESOURCE_STOP":
        return f"per-cell memory cap {c.get('mem_cap_mib')} MiB reached"
    if o == "TIMEOUT":
        return f"deadline {c.get('deadline_s')} s reached"
    return o


# ---------------------------------------------------------------- resource-stop ledger
def resource_stop_ledger():
    rows = []
    for i, c in enumerate(CELLS):
        if c["outcome"] == "OK":
            continue
        later_ok = any(d["label"] == c["label"] and d["outcome"] == "OK" for d in CELLS[i + 1:])
        rows.append({"seq": i, "utc": c.get("utc"), "label": c["label"], "outcome": c["outcome"], "class": stopclass(c),
                     "cap_mib": c.get("mem_cap_mib"), "deadline_s": c.get("deadline_s"), "wall_s": c.get("wall_s"),
                     "observed_peak_commit_mib": c.get("observed_peak_commit_mib"),
                     "machine_commit_avail_mib": (c.get("machine") or c.get("machine_before") or {}).get("commit_avail_mib"),
                     "superseded_by_later_ok_record_same_label": later_ok,
                     "final_for_label": LAST[c["label"]] is c})
    finals = [r for r in rows if r["final_for_label"]]
    summary = defaultdict(int)
    for r in finals:
        summary[r["outcome"]] += 1
    w("RESOURCE-STOP-LEDGER.json", {
        "schema": "es00.resource_stop_ledger/1",
        "rule": "first non-OK point stops a ladder; unexecuted points are listed per ladder in analysis stops and are never measured failures. "
                "A stop is a resource boundary, not a scientific falsification.",
        "all_non_ok_records": rows, "final_non_ok_by_outcome": dict(summary),
        "ladder_stops": {k: A[k] for k in A if k.endswith("_stops")},
        "cap_restored_followup": A.get("CAP4096_followup"),
        "envelope_history": [
            "principal cap 4096 MiB/cell (contract amended at preflight after owner freed memory)",
            "attempt 2: host commit headroom collapsed (external process, not touched); caps reduced to 1536 MiB (E-I) and 2048 MiB (B supplement); "
            "most cells refused by the headroom guard (commit_avail < cap + 1536 MiB)",
            "attempt 3: caps reduced further to 1024 MiB (E-I) and 1536 MiB (B supplement); all ladders executed",
            "cap-restored follow-up: only the points stopped by the reduced caps were re-measured at the contracted 4096 MiB once headroom recovered"]})


# ---------------------------------------------------------------- physical expenditure ledger
def expenditure_ledger():
    by_stage = defaultdict(lambda: {"cells": 0, "ok": 0, "wall_s": 0.0, "cpu_user_s": 0.0, "max_peak_commit_mib": 0.0, "max_peak_ws_mib": 0.0})
    for c in CELLS:
        st = c["label"].split(":")[0]
        s = by_stage[st]
        s["cells"] += 1
        s["ok"] += c["outcome"] == "OK"
        s["wall_s"] += c.get("wall_s") or 0.0
        s["cpu_user_s"] += ((c.get("child") or {}).get("cpu_user_s") or 0.0)
        s["max_peak_commit_mib"] = max(s["max_peak_commit_mib"], c.get("observed_peak_commit_mib") or 0.0)
        s["max_peak_ws_mib"] = max(s["max_peak_ws_mib"], c.get("observed_peak_ws_mib") or 0.0)
    jr = json.loads((MAN / "EXECUTION-STAGE-JOURNAL.json").read_text(encoding="utf-8"))
    bank_bytes = sum(f.stat().st_size for f in paths.BANK.rglob("*") if f.is_file()) if paths.BANK.exists() else 0
    raw_bytes = sum(f.stat().st_size for f in paths.RAW.rglob("*") if f.is_file())
    w("COMPLETE-PHYSICAL-EXPENDITURE-LEDGER.json", {
        "schema": "es00.physical_expenditure/1",
        "campaign_start_utc": jr["campaign_start_utc"], "journal_last_utc": jr["events"][-1]["utc"],
        "per_stage": dict(by_stage),
        "totals": {"cells": len(CELLS), "ok": sum(c["outcome"] == "OK" for c in CELLS),
                   "cell_wall_s": sum(c.get("wall_s") or 0.0 for c in CELLS),
                   "cell_cpu_user_s_ok_cells": sum(((c.get("child") or {}).get("cpu_user_s") or 0.0) for c in CELLS),
                   "max_cell_peak_commit_mib": max((c.get("observed_peak_commit_mib") or 0.0) for c in CELLS)},
        "gpu": {"used": False, "gpu_seconds": 0.0, "note": "learned proposals A6/A7 ran on CPU (inference only, no training)"},
        "disk": {"repo_raw_bytes": raw_bytes, "bank_bytes_at_generation": bank_bytes,
                 "inventory_cells": "H writes HMAC artifact files to the bank and deletes them after restore; disk_bytes per R in H rows"},
        "construction_expenditure_charged": {
            "AE-03 proposal training (historical, recorded)": {"s31": 51.0, "s32": 51.3, "s33": 51.9, "unit": "s", "charged_in": "B lifecycle"},
            "H inventory build": {str(r["R"]): {"ordinary_s": r["build_ordinary_s"], "canonical_s": r["build_canonical_s"],
                                                "canonicalise_s": r["canonicalise_at_build_s"]} for r in A["H_rows"]},
            "E P5 compile": "included in P5 plan_s (table build + walk)"},
        "measurement": {"wall": "time.perf_counter in parent (includes interpreter start, ~0.3-0.6 s/cell)",
                        "memory": "GetProcessMemoryInfo of the child PID polled every 50 ms plus child self-report at exit (PeakPagefileUsage)",
                        "memory_distinction": "observed process commit (MiB) is distinct from logical payload bytes reported by cells",
                        "machine": {"python": sys.version.split()[0], "platform": platform.platform(), "processor": platform.processor()},
                        "background": "desktop session with unrelated applications; one external process committed ~39.5 GB during attempt 2"}})


# ---------------------------------------------------------------- frontiers
def frontiers():
    w("CANDIDATE-RECRUITMENT-FRONTIER.json", {
        "schema": "es00.candidate_recruitment_frontier/1",
        "D_scoring_cost_per_decision": A["D_scoring"], "D_alpha": A["D_scoring_alpha"],
        "D_matched_vs_R32": A["D_matched_vs_R32"], "B_matched_vs_R32": A["B_matched_vs_R32"],
        "B_plan_per_decision_alpha": A["B_scaling_plan_per_decision"],
        "reading": "Exhaustive EIG per-decision cost grows ~linearly in pool size (alpha 1.09-1.13 from 2^10 to 2^20; 1.9 s/decision at 2^20) and "
                   "the A4 acquisition cell times out at 2^20; R32 is pool-size flat (alpha <= 0.34) and CA evaluates ~160 candidates. "
                   "Recruitment (CA/R32) reaches the exhaustive best score where measured; in the noise-free regime the fixed canonical "
                   "design A2 dominates all recruiters on observations and cost."})
    exact = {"E_rows": A["E_rows"], "E_stops": A["E_stops"], "F_bounds": A["F_bounds"], "F_false_certificates": A["F_false_certificates"],
             "G_rows": [{k: r[k] for k in ("kind", "m", "edges", "treewidth", "exact_s", "factored_regret_f", "factored_misestimate_f")} for r in A["G_rows"]],
             "I_rows": [{k: r.get(k) for k in ("axis", "m", "d", "k", "B", "memo_states", "dp_s", "adaptive_gain_f", "greedy_regret_f", "dp_equals_enumeration")} for r in A["I_rows"]],
             "C_factored_vs_joint": [{k: r[k] for k in ("family", "eps", "n", "H", "max_factored_vs_joint", "factored_map_in_family", "factored_false_identification")} for r in A["C_rows"]],
             "labels": {"exact": ["P2", "P4", "P5", "joint", "factored (unrestricted family / independent components only)", "constructive DP"],
                        "approximate": ["P0", "P1", "P3", "frontier allocation (exact on every measured point but not certified in general)",
                                        "factored under coupling or permutation constraint"],
                        "regret_unknown_when": "no exact reference completed at that point (E A16 h>=8)"}}
    w("EXACTNESS-AND-REGRET-FRONTIER.json", {"schema": "es00.exactness_regret_frontier/1", **exact})
    mem = []
    for r in A["C_rows"]:
        mem.append({"axis": "C", "family": r["family"], "eps": r["eps"], "H": r["H"], "logical_joint_bytes": r["joint_bytes_logical"],
                    "observed_peak_commit_mib": r["cell_peak_commit_mib"], "joint_update_s_per_obs": r["update_s_joint_per_obs_median"],
                    "factored_update_s_per_obs": r["update_s_factored_per_obs_median"]})
    for r in A["D_scoring"]:
        mem.append({"axis": "D", "pool": r["pool"], "logical_pool_bytes": r["pool_bytes"], "observed_peak_commit_mib": r["cell_peak_commit_mib"],
                    "exhaustive_s_per_decision": r["exhaustive_median_s"]})
    for r in A["H_rows"]:
        mem.append({"axis": "H", "R": r["R"], "retained_bytes_canonical": r["retained_bytes_canonical"], "observed_peak_commit_mib": r["cell_peak_commit_mib"],
                    "lookup_ord_us": r["lookup_ord_median_us"], "lookup_can_us": r["lookup_can_median_us"], "cap_mib": r.get("cell_cap_mib")})
    for r in A["F_rows"]:
        mem.append({"axis": "F", "method": r["method"], "objective": r["objective"], "B": r["B"], "m": r["m"], "plan_s": r["plan_s"],
                    "memo": r["memo"], "observed_peak_commit_mib": r["cell_peak_commit_mib"]})
    w("MEMORY-AND-LATENCY-FRONTIER.json", {"schema": "es00.memory_latency_frontier/1", "points": mem,
                                           "cap_restored_followup": A.get("CAP4096_followup"),
                                           "reading": "Under the reduced 1024 MiB cap, F C1xC2 factored/joint, E A16 P4 h=8 and H R=16384 stopped on memory; "
                                                      "at the contracted 4096 MiB the same F and E points stop on the 120 s deadline instead "
                                                      "(peaks 1.3-2.0 GiB) and H R=16384 completes (2.7 GiB). Memory and time boundaries lie within one ladder step."})
    w("OBSERVATION-PRICE-SENSITIVITY.json", {
        "schema": "es00.observation_price_sensitivity/1",
        "objective": "J = T_internal + N_obs * c_o (seconds per task); construction charged separately in lifecycle; failure cost undeclared, "
                     "false-claim rates reported alongside and NOT monetised",
        "prices_s": {"10us": 1e-5, "100us": 1e-4, "1ms": 1e-3, "10ms": 1e-2, "100ms": 0.1, "1s": 1.0},
        "prices_are": "hypothetical sensitivity scenarios, not measured environmental costs",
        "B_eps0": A["B_economics_eps0"], "B_eps0.1": A["B_economics_eps0.1"], "D_eps0": A["D_economics"],
        "lifecycle_learned_vs_R32": A["B_lifecycle_learned_vs_R32"],
        "lifecycle_horizons": [1, 2, 4, 8, 16, 32, 64, 128]})


# ---------------------------------------------------------------- scaling laws
def scaling():
    w("EMPIRICAL-SCALING-LAWS.json", {
        "schema": "es00.empirical_scaling_laws/1",
        "method": "local exponent alpha = log(T2/T1)/log(x2/x1) between adjacent measured points; bootstrap 95% CI (2000 reps, seed 7) where per-task "
                  "costs exist; no global power law fitted; no extrapolation beyond the last OK point",
        "B_plan_per_decision_vs_n": A["B_scaling_plan_per_decision"],
        "C_joint_update_vs_H": A["C_alpha_joint_update_vs_H"],
        "D_scoring_vs_pool": A["D_scoring_alpha"],
        "E_plan_vs_h": A["E_alpha_vs_h"],
        "I_constructive": A["I_alpha"],
        "regimes": {
            "constant_overhead": ["R32 and CA per-decision cost vs pool (alpha <= 0.34)", "C joint update below H~600 (alpha ~0.2, interpreter overhead)",
                                  "E P5 at A=8 (0.59 s compile floor dominates for h<=4)"],
            "approximately_linear": ["exhaustive EIG vs pool (alpha 1.09-1.13)", "C joint update vs H above ~8e3 (alpha 0.94-1.07)",
                                     "I budget axis DP time (alpha ~1)"],
            "polynomial_or_faster": ["E P2 (no memo) vs h: A16 h3->h4 x18 time", "F joint_shared vs m (4^m worlds): m 2->4 x54-x115",
                                     "I components axis: local alpha rising 1.4 -> 4.6 (exponential in m, memo ~ 3^m)"],
            "saturation": ["I depth axis: memo saturates at 231 states for d>=16 (budget-limited)", "I actions axis: memo saturates at 110 states for k>=4"],
            "memory_bound": ["F C1xC2 factored/joint and E A16 P4 h8 under 1024 MiB cap", "H R=16384 under 1024 MiB cap"],
        }})


# ---------------------------------------------------------------- phase diagram
def phase():
    T = []

    def terr(id_, regime, axes, cells, evidence_class, mechanisms, boundary, note):
        if evidence_class == "measured":
            missing = [c for c in cells if c not in OK]
            assert not missing, (id_, missing)
        T.append({"id": id_, "regime": regime, "axes": axes, "cells": cells, "evidence_class": evidence_class,
                  "pareto_mechanisms": mechanisms, "measured_boundary": boundary, "note": note})

    terr("B-noisefree", "Fixed-design-dominated", {"axis": "arity n", "range": "4..128", "eps": 0.0, "K": 3},
         [f"B:eps0.0:A2_canonical:s0:{n}" for n in (8, 16, 32, 64, 128)], "measured", ["A2_canonical"],
         "none within n<=128 (A2 lowest J at every price for n>=8)",
         "A2 uses fewer observations than R32 (-1.92 obs at n=128, CI [-1.98,-1.83]) at ~zero planning cost; CA ties A2 on observations at higher cost.")
    terr("D-noisefree", "Fixed-design-dominated", {"axis": "pool size", "range": "2^7..2^20", "K": 2, "eps": 0.0},
         [f"D:A2_canonical:s0:{n}" for n in (7, 10, 14, 17, 20)], "measured", ["A2_canonical"], "none within 2^20", "A2 best J at every declared price.")
    terr("B-noisy", "Search-dominated", {"axis": "arity n", "range": "16..128", "eps": 0.1, "K": 3},
         [f"B:eps0.1:R32_random_plus_exact:s0:{n}" for n in (16, 64, 128)] + [f"B:eps0.1:CA_coordinate_ascent:s0:{n}" for n in (16, 64, 128)],
         "measured", ["A1_random (c_o<=1ms)", "R32_random_plus_exact (10-100 ms)", "CA_coordinate_ascent (1 s, n<=64)"],
         "fixed design collapses under noise already at n=4 (A2 +0.85 obs vs R32); recruiter choice is price-dependent",
         "False-claim rates (0.017-0.15) are not matched across policies and are not monetised; A2 has the highest (0.117-0.15).")
    terr("B-noisy-exhaustive", "Resource-blocked", {"axis": "arity n", "eps": 0.1, "mechanism": "A4 exhaustive EIG"},
         ["B:eps0.1:A4_exact_eig:s0:cap4096:12"], "measured_stop", ["(none: A4 stopped)"],
         "A4 last OK n=8 (eps 0.1); n=12 stopped (1536 MiB cap; 300 s deadline at 4096 MiB)",
         "3^12 = 531,441 explicit candidates per decision.")
    terr("C-unrestricted", "Factorization-dominated", {"axis": "|H|", "range": "64..2.1e6", "family": "all maps"},
         [f"C:unrestricted:eps{e}:{n}" for e in ("0.0", "0.1") for n in (3, 4, 5, 6, 7)], "measured", ["factored posterior (exact)"],
         "no factorization boundary within 2.1e6 (factored = joint to <=1e-14)",
         "joint update 0.28 s/obs at H=2.1e6 vs factored 1.3e-4 s; joint ~1 GiB commit.")
    terr("C-permutation", "Exact-dominated", {"axis": "|H|", "range": "120..3.6e6", "family": "permutations (joint constraint)"},
         [f"C:permutation:eps{e}:{n}" for e in ("0.0", "0.1") for n in (5, 6, 7, 8, 9, 10)], "measured", ["explicit joint posterior"],
         "factored marginals lose exactness under noise at every n (max |diff| up to 0.97); joint feasible to 3.6e6 (~1.7 GiB)",
         "Beyond n=10 is unobserved territory (ladder design limit), not a measured failure.")
    terr("D-exhaustive", "Search-dominated", {"axis": "pool size", "range": "2^17..2^20", "mechanism": "A4 vs CA/R32"},
         ["D:A4_exact_eig:s0:17", "D:CA_coordinate_ascent:s0:20", "D:R32_random_plus_exact:s0:20"], "measured",
         ["CA_coordinate_ascent", "R32_random_plus_exact"], "A4 last OK 2^17, TIMEOUT at 2^20 (30 tasks)",
         "candidate scoring dominates A4 expenditure above ~2^14; recruiters remain flat.")
    terr("E-small", "Exact-dominated", {"axis": "horizon h x actions A", "range": "A in {4,8}, h<=8; A=16, h<=4"},
         ["E:A4:P4:4", "E:A8:P4:8", "E:A16:P4:4"], "measured", ["P4 memoised exact", "P0/P3 when regret 0"],
         "P4 exact within 2.3 s up to A16 h4", "P0/P3 regret up to 0.18 (A16 h3) where exact reference exists.")
    terr("E-deep", "Foresight-limited", {"axis": "horizon h", "range": "A=16, h>=8"},
         ["E:A16:P1:16", "E:A16:P3:16", "E:A16:P0:16"], "measured", ["P0", "P1", "P3 (regret unknown)"],
         "exact planners stop between h=4 (OK) and h=8 (P4 TIMEOUT 120 s at 4096 MiB; RESOURCE_STOP at 1024 MiB)",
         "Bounded planners complete to h=16 but their regret is unknown beyond h=4; they are not labelled exact.")
    terr("E-compiled-A16", "Resource-blocked", {"axis": "actions A", "mechanism": "P5 compiled table"}, ["E:A16:P5:1"], "measured_stop",
         ["(none)"], "P5 compile completes at A=8 for h<=8; TIMEOUT at A=16 even for h=1", "Compilation enumerates the full canonical belief table.")
    terr("F-C0", "Factorization-dominated", {"axis": "components m", "range": "2..64", "territory": "C0 separate budgets"},
         [f"F:C0:local_C0:{m}" for m in (2, 4, 8, 16, 32, 64)], "measured", ["independent local planning"],
         "joint coordination equal-valued and 11x (m=2) -> 18,600x (m=4) slower; joint TIMEOUT at m=8",
         "Coordination incurs overhead without benefit in the separable territory.")
    terr("F-C1", "Approximation-favorable", {"axis": "components m", "range": "2..64", "territory": "C1 shared budget, additive"},
         [f"F:C1:frontier_shared:B2:{m}" for m in (2, 4, 8, 16, 32, 64)] + [f"F:C1:frontier_shared:B3:{m}" for m in (2, 4, 8, 16, 32, 64)],
         "measured", ["frontier allocation (regret 0 wherever exact reference exists)", "factored exact (m<=32 B2, m<=8 B3)"],
         "exact references stop at m=64 (B2 factored) and m=16 (B3 factored); joint at m=8",
         "Frontier allocation is not certified in general; it matched the exact value at every measured point (B2 m<=32, B3 m<=8).")
    terr("F-C1xC2", "Approximation-favorable", {"axis": "components m", "territory": "shared budget, multiplicative (hybrid)"},
         [f"F:C1xC2:frontier_shared:B2:{m}" for m in (2, 4, 8, 16, 32, 64)], "measured", ["frontier allocation"],
         "factored exact reference to m=32 (B2) / m=8 (B3)",
         "AE-04R's corrected hybrid classification of the multiplicative territory is retained; here frontier allocation matched exact on every measured point.")
    terr("F-bounds", "Unresolved", {"axis": "components m", "mechanism": "Lagrangian relaxation bound"},
         [f"F:C1:lagrangian_shared:B2:{m}" for m in (2, 4, 8, 16, 32, 64)], "measured", ["Lagrangian (valid, 0 false certificates)"],
         "bound gap <= 0.1 but bound cost 4-73 s vs frontier 0.01-0.33 s",
         "Valid bound, not economically beneficial as a stopping rule in the measured range because the incumbent was already exact.")
    terr("G-coupling", "Unresolved", {"axis": "coupling geometry", "m": "2..8"},
         [f"G:{k}:8" for k in ("independent", "pairs", "chain", "star", "cycle", "dense")], "measured", ["explicit joint (exact)", "factored where regret 0"],
         "exact cost tracks m (Spearman 0.97) not geometry; factored regret depends on geometry non-monotonically (chain 0.61, pairs 0.40, cycle 0.28, star/dense 0)",
         "Geometry predicts approximation adequacy, not exact cost, for this mechanism.")
    terr("H-reuse", "Reuse-dominated", {"axis": "inventory R", "range": "16..16384", "query_mix": "30/30/30/10 repeat/relabel/fresh/invalid"},
         [f"H:inventory:{r}" for r in (16, 64, 256, 1024, 4096)] + ["H:inventory:cap4096:16384"], "measured",
         ["ordinary memo", "canonical memo (marginal)"],
         "ordinary memo beats cold at every R; canonical beats ordinary on stream total by 0.8-1.6 s / 2000 queries after paying 1.1-1.9 ms canonicalisation per lookup",
         "Amortisation is query-mix dependent; build cost equals R cold solves (ordinary 137 s at R=16384).")
    terr("H-maintenance", "Unresolved", {"axis": "invalidation", "mechanism": "generation bump / restore"},
         [f"H:inventory:{r}" for r in (16, 64, 256, 1024, 4096)], "measured", ["authenticated restore + generation refusal"],
         "no maintenance-dominated regime observed: restore 0.16-0.78 s per sample of <=64, revalidation 5-26 ms, generation-bumped artifacts refused 100%",
         "Maintenance-dominated territory not reached within R<=4096 serialised; R=16384 not serialised by design.")
    terr("I-constructive", "Exact-dominated", {"axes": "components 1..8, depth 1..32, actions 1..16, budget 1..32"},
         ["I:components:8", "I:depth:32", "I:actions:16", "I:budget:32"], "measured", ["constructive DP (exact by construction)"],
         "no stop; DP <= 0.12 s everywhere; independent policy-enumeration reference only at m=1 and B<=2 (m=2 enumeration TIMEOUT 120 s)",
         "Exactness beyond the enumeration-verified points rests on the DP's construction, not on an independent reference.")
    terr("F-joint-large", "Resource-blocked", {"axis": "components m", "mechanism": "explicit joint (C0/C1/C1xC2)"},
         ["F:C0:joint_C0:8", "F:C1:joint_shared:B2:8", "F:C1xC2:joint_shared:B2:cap4096:8"], "measured_stop", ["(none)"],
         "joint last OK m=4; m=8 stops (TIMEOUT 120 s; RESOURCE_STOP at 1024 MiB)", "4^8 = 65,536 joint worlds.")
    terr("unobserved", "Unresolved", {"examples": "C n>10 permutations; B n>128; D pool>2^20; F m>64; I m>8; H R>16384"}, [], "unobserved",
         [], "not executed", "Unexecuted territory; no claim.")

    X = []

    def cross(id_, lower, upper, what):
        assert lower in OK and upper in OK, (id_, lower, upper)
        X.append({"id": id_, "lower_cell": lower, "upper_cell": upper, "interval": what})

    cross("B-noise-fixed-design-to-search", "B:eps0.0:A2_canonical:s0:4", "B:eps0.1:A2_canonical:s0:4",
          "fixed design dominant at eps 0 vs dominated at eps 0.1 (same n=4): noise level between 0 and 0.1")
    cross("D-exhaustive-cost-dominates", "D:A4_exact_eig:s0:14", "D:A4_exact_eig:s0:17",
          "A4 plan time per task exceeds 1 s between pool 2^14 and 2^17")
    cross("E-exact-foresight", "E:A16:P4:3", "E:A16:P4:4", "P4 latency crosses 1 s between h=3 (0.47 s) and h=4 (2.2 s) at A=16")
    cross("E-memo-delay", "E:A16:P2:3", "E:A16:P2:4", "unmemoised P2 jumps 0.9 s -> 16.5 s (memo P4 delays this by ~7x)")
    cross("F-C0-joint", "F:C0:joint_C0:2", "F:C0:joint_C0:4", "coordination penalty grows from 11x to 18,600x between m=2 and m=4")
    cross("F-factored-exact-B3", "F:C1:factored_shared:B3:4", "F:C1:factored_shared:B3:8", "factored exact crosses 1 s between m=4 (0.7 s) and m=8 (20 s)")
    cross("H-canonical-hit-gain", "H:inventory:4096", "H:inventory:cap4096:16384", "fresh-query canonical hit rate rises 0.027 -> 0.118")
    cross("C-joint-update", "C:unrestricted:eps0.1:6", "C:unrestricted:eps0.1:7", "joint update crosses 0.1 s/obs between H=1.2e5 and 2.1e6")
    w("COMPUTATIONAL-PHASE-DIAGRAM.json", {
        "schema": "es00.phase_diagram/1",
        "evidence_classes": {"measured": "cites OK cells", "measured_stop": "cites stopped cells (a resource boundary, not a failure)",
                             "analytical": "derived bound", "unobserved": "not executed"},
        "territories": T, "crossovers": X,
        "exact_labels": {"P2": "exact", "P4": "exact", "P5": "exact", "P0": "approximate", "P1": "approximate", "P3": "approximate"},
        "regimes_not_assigned": ["Maintenance-dominated (not observed)"]})


def main():
    resource_stop_ledger()
    expenditure_ledger()
    frontiers()
    scaling()
    phase()
    print("deliverables written")


if __name__ == "__main__":
    main()
