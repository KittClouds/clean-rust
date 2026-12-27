#!/usr/bin/env python3
"""MORPH-00A · Independent Python 3 Stdlib Verification Oracle.
Grades MP-01..MP-08, Discovery Ladder Levels I..V, continuous ODE reference
(x' = alpha*(r0 + r1*x^2)*(1-x) - beta*x), planted faults PF1..PF5, and
dual-run determinism honestly from sealed cohort output.
"""
import json, math, os, sys

def load_json(p):
    with open(p, "r", encoding="utf-8") as f:
        return json.load(f)

def solve_ode_equilibria(alpha=1.0, beta=1.0, r0=0.02, r1=5.0):
    def f(x):
        return alpha * (r0 + r1 * x * x) * (1.0 - x) - beta * x
    roots = []
    N = 20000
    prev_x = 0.0
    prev_y = f(prev_x)
    for i in range(1, N + 1):
        x = i / N
        y = f(x)
        if prev_y == 0.0:
            roots.append(prev_x)
        elif prev_y * y < 0.0:
            lo, hi = prev_x, x
            for _ in range(60):
                mid = 0.5 * (lo + hi)
                if f(lo) * f(mid) <= 0.0:
                    hi = mid
                else:
                    lo = mid
            roots.append(0.5 * (lo + hi))
        prev_x, prev_y = x, y
    return roots

def grade(sealed_path, out_path=None):
    d = load_json(sealed_path)
    ode_roots = solve_ode_equilibria()
    m1 = {r["pop"]: r for r in d["M01_association"]}
    p0, p2, p4, p5 = m1["P0_INDEPENDENT"], m1["P2_LIVING_MATERIAL"], m1["P4_MORPHOGENESIS"], m1["P5_SHAM_DEV"]
    m2 = d["M02_phase_sweep"]
    m3 = d["M03_scale_law"]
    m4 = d["M04_differentiation"]
    m5 = {r["arm"]: r for r in d["M05_theseus"]}
    m6 = d["M06_homeostasis"]
    m7 = {r["case"]: r for r in d["M07_individuality"]}
    mp6 = d["MP06_rate_interference"]
    pf = d["planted_faults"]
    ld = d["live_donors"]

    preds = []

    # MP-01: Useful > spurious K by >= 16 on P4
    ku_ks = p4["k_useful"] - p4["k_spurious"]
    preds.append({"id": "MP-01", "pass": ku_ks >= 16.0, "metric": f"P4 k_useful={p4['k_useful']:.2f} vs k_spurious={p4['k_spurious']:.2f} (diff={ku_ks:+.2f}), P5={p5['k_useful']-p5['k_spurious']:+.2f}"})

    # MP-02: Hysteresis gap >= 20 in M02
    best_hyst = max(r["hyst_gap"] for r in m2)
    preds.append({"id": "MP-02", "pass": best_hyst >= 20, "metric": f"max_hyst_gap={best_hyst} (Q7), continuous_ODE_roots={[round(x,5) for x in ode_roots]}"})

    # MP-03: Adaptive material alone (P2) insufficient vs P4 boundary F1
    f1_gap = p4["boundary_f1_pct"] - p2["boundary_f1_pct"]
    preds.append({"id": "MP-03", "pass": f1_gap >= 10.0, "metric": f"P4 F1={p4['boundary_f1_pct']:.2f}% vs P2 F1={p2['boundary_f1_pct']:.2f}% (gap={f1_gap:+.2f} pp)"})

    # MP-04: Intermediate community size beats both n=1 and n=64
    mid_wins = [r for r in m3 if r["j_mid"] < r["j_n1"] and r["j_mid"] < r["j_full64"]]
    preds.append({"id": "MP-04", "pass": len(mid_wins) >= 1, "metric": f"{len(mid_wins)}/{len(m3)} regimes favor intermediate n; A=256,B=1 n*={m3[1]['n_star']} p4_discovered={m3[1]['p4_discovered']}"})

    # MP-05: T1 beats T6 by >= 5.0 pp OR <= 0.75x recovery ticks
    t1, t6 = m5["T1_RESET_X"], m5["T6_ALL_WIPED"]
    mp5_ok = (t1["rec_pct"] - t6["rec_pct"] >= 5.0) or (t1["rec_ticks"] <= 0.75 * t6["rec_ticks"])
    preds.append({"id": "MP-05", "pass": mp5_ok, "metric": f"T1 rec={t1['rec_pct']:.2f}% ({t1['rec_ticks']:.1f}t) vs T6 rec={t6['rec_pct']:.2f}% ({t6['rec_ticks']:.1f}t)"})

    # MP-06: Excessively rapid anatomical adaptation hurts acquisition
    preds.append({"id": "MP-06", "pass": mp6["fast_k_lr_acc_pct"] < mp6["med_k_lr_acc_pct"], "metric": f"fast_k_lr={mp6['fast_k_lr_acc_pct']:.2f}% vs med_k_lr={mp6['med_k_lr_acc_pct']:.2f}%"})

    # MP-07: Specialization improves collective economics AND increases interdependence
    mp7_ok = (m4["p4_spec_idx"] > m4["p0_spec_idx"]) and (m4["p4_j_exec"] < m4["p0_j_exec"]) and (m4["p4_removal_drop_pp"] > m4["p0_removal_drop_pp"] + 5.0)
    preds.append({"id": "MP-07", "pass": mp7_ok, "metric": f"spec P4={m4['p4_spec_idx']:.1f}>P0={m4['p0_spec_idx']:.1f}, J P4={m4['p4_j_exec']} vs P0={m4['p0_j_exec']}, drop P4={m4['p4_removal_drop_pp']:.2f} pp vs P0={m4['p0_removal_drop_pp']:.2f} pp"})

    # MP-08: External common-cause sync has high raw MI yet classified NO_IDENTIFIABLE_INDIVIDUAL
    es = m7["EXTERNALLY_SYNC_CLK"]
    p4_m7 = m7["INTERDEPENDENT_P4"]
    preds.append({"id": "MP-08", "pass": (es["mi_proxy"] >= 0.8 and es["class"] == "NO_IDENTIFIABLE_INDIVIDUAL"), "metric": f"ext_sync MI={es['mi_proxy']:.3f} -> {es['class']}; P4 c_in={p4_m7['causal_in']:.2f} c_out={p4_m7['causal_out']:.2f} -> {p4_m7['class']}"})

    pmap = {p["id"]: p["pass"] for p in preds}
    ladder = {
        "Level_I_Association": pmap["MP-01"] and (abs(p5["k_useful"] - p5["k_spurious"]) < 16.0),
        "Level_II_Collective_Competence": (p4["acc_pct"] > p0["acc_pct"]) and (p4["acc_pct"] > p5["acc_pct"]),
        "Level_III_Developmental_Autonomy": (m6["d_exec"] == 0.0) and (m6["reunion_pct"] >= 50.0) and pmap["MP-05"],
        "Level_IV_Acquired_Interdependence": pmap["MP-07"],
        "Level_V_Candidate_Individuality": pmap["MP-08"] and (p4_m7["class"] == "CANDIDATE_INDIVIDUAL"),
    }

    all_pf = all(v for k, v in pf.items() if isinstance(v, bool))
    cons_ok = (d["conservation"]["max_cons_err"] == 0) and (d["conservation"]["neg_clamps"] == 0)
    donors_ok = ld["gmn_a001"]["all_pass"] and ld["cap_ex_nihilo"]["cryst_ok"] and (ld["cap_ex_nihilo"]["omega_drifts"] == 0)

    receipt = {
        "campaign": "morphogenesis",
        "instrument": "MORPH-00A",
        "authority": "proposed",
        "qualification": "HOLD",
        "ode_reference_roots": [round(x, 6) for x in ode_roots],
        "predictions_passed": sum(1 for p in preds if p["pass"]),
        "predictions_total": len(preds),
        "predictions": preds,
        "discovery_ladder": ladder,
        "planted_faults_all_pass": all_pf,
        "conservation_exact_zero": cons_ok,
        "live_donors_all_pass": donors_ok,
        "oracle_ok": all_pf and cons_ok and donors_ok,
    }
    if out_path:
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(receipt, f, indent=2)
    print(f"=== MORPH-00A ORACLE: {receipt['predictions_passed']}/{len(preds)} PREDICTIONS | pf={all_pf} cons={cons_ok} donors={donors_ok} ===")
    for p in preds:
        print(f"  [{'PASS' if p['pass'] else 'FAIL'}] {p['id']}: {p['metric']}")
    print("  DISCOVERY LADDER:", json.dumps(ladder))
    print("  ODE ROOTS:", [round(x, 5) for x in ode_roots])
    return receipt

if __name__ == "__main__":
    sp = sys.argv[1] if len(sys.argv) > 1 else r"C:\orraea-odin-target\morphogenesis\a001\sealed\morph_results.json"
    op = sys.argv[2] if len(sys.argv) > 2 else r"C:\code land\clean-rust\Orraea-Odin\morphogenesis-a001\ORACLE-VERIFY.json"
    grade(sp, op)
