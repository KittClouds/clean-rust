#!/usr/bin/env python3
"""
Post-principal quantitative analyzer for PANTHEON VIA INVICTA-a001.
Reads CSV/JSON outputs from the completed 3,600s+ native run and prints exact
derived tables:
  - Physical efficiency eta_physical = L* / L
  - Unwalked-path 4-condition fractions (c1, c2, c3, c4)
  - Interaction effects I_JC = Y11 - Y10 - Y01 + Y00 (Virgin & Mature strata)
  - Cost vector C = (C_move, C_query, C_model, C_court, C_memory)
  - Baseline comparison (online fair vs labeled full-map refs)
  - Impossible Corridor summary across all 8 mechanisms
  - Implicit Dimension Scaling (2..256 dims, up to 2^256 states)
  - Top/bottom labyrinth families by exit rate and C4 causal avoidance
"""
import csv
import json
import os
import sys

def analyze(run_dir: str):
    with open(os.path.join(run_dir, "FACULTY-FACTORIAL.csv"), "r", encoding="utf-8") as f:
        arms = {r["arm"]: {k: int(v) if k != "arm" else v for k, v in r.items()} for r in csv.DictReader(f)}
    with open(os.path.join(run_dir, "BASELINE-COMPETITION.csv"), "r", encoding="utf-8") as f:
        baselines = list(csv.DictReader(f))
    with open(os.path.join(run_dir, "DIMENSION-SCALING.csv"), "r", encoding="utf-8") as f:
        dims = list(csv.DictReader(f))
    with open(os.path.join(run_dir, "CAUSAL-DATAFLOW-RECEIPTS.json"), "r", encoding="utf-8") as f:
        causal = json.load(f)
    with open(os.path.join(run_dir, "HILLCLIMB-LEDGER.json"), "r", encoding="utf-8") as f:
        hc = json.load(f)

    def pct(n, d):
        return (100.0 * n / d) if d else 0.0

    def eta(a):
        return (a["sum_opt_cost"] / a["sum_phys_cost"]) if a["sum_phys_cost"] else 0.0

    print(f"ELAPSED_MS={causal['elapsed_ms']} EPOCHS={causal['epochs']} TOTAL_EPS={causal['total_episodes']} MOTHER_BAD={causal['mother_bad']}")
    print("\n=== PRIMARY FACTORIAL & INTERVENTIONS (20 ARMS) ===")
    for name, a in arms.items():
        ep = a["episodes"]
        ex_r = pct(a["exits"], ep)
        et = eta(a)
        ab = a["sum_avoid_bad"] if "sum_avoid_bad" in a else a["avoid_bad"]
        c1 = a["avoid_c1"]
        c2 = a["avoid_c2"]
        c3 = a["avoid_c3"]
        c4 = a["avoid_c4"]
        print(f"{name:22s} eps={ep:8d} ex={ex_r:5.2f}% eta={et:.4f} first={pct(a['first_ok'],ep):5.2f}% "
              f"echo/ep={a['echoes_created']/max(1,ep):6.1f} q={a['c_query']} m={a['c_model']} ct={a['c_court']} "
              f"unwalked={c1}/{c2}/{c3}/{c4} of {ab} ({pct(c4,ab):5.2f}%)")

    # Interaction effect I_JC = Y11 - Y10 - Y01 + Y00
    print("\n=== INTERACTION EFFECTS I_JC = Y11 - Y10 - Y01 + Y00 ===")
    for label, k00, k10, k01, k11 in [
        ("Virgin", "A00_Off_Off_Virgin", "A01_On_Off_Virgin", "A02_Off_On_Virgin", "A03_On_On_Virgin"),
        ("Mature", "A04_Off_Off_Mature", "A05_On_Off_Mature", "A06_Off_On_Mature", "A07_On_On_Mature"),
    ]:
        a00, a10, a01, a11 = arms[k00], arms[k10], arms[k01], arms[k11]
        ex_ijc = pct(a11["exits"], a11["episodes"]) - pct(a10["exits"], a10["episodes"]) - pct(a01["exits"], a01["episodes"]) + pct(a00["exits"], a00["episodes"])
        eta_ijc = eta(a11) - eta(a10) - eta(a01) + eta(a00)
        f_ijc = pct(a11["first_ok"], a11["episodes"]) - pct(a10["first_ok"], a10["episodes"]) - pct(a01["first_ok"], a01["episodes"]) + pct(a00["first_ok"], a00["episodes"])
        print(f"  {label:6s}: I_JC(exit_pct)={ex_ijc:+.3f}pp  I_JC(eta_phys)={eta_ijc:+.5f}  I_JC(first_ok_pct)={f_ijc:+.3f}pp")

    print("\n=== BASELINES (14) ===")
    for b in baselines:
        ep = int(b["episodes"])
        ex = int(b["exits"])
        sc = int(b["sum_cost"])
        oc = int(b["sum_opt_cost"])
        print(f"  {b['baseline']:18s} fair={b['online_fair']:5s} eps={ep:8d} ex={pct(ex,ep):5.2f}% eta={oc/max(1,sc):.4f} nodes/ep={int(b['sum_nodes_exp'])/max(1,ep):6.1f}")

    print("\n=== IMPOSSIBLE CORRIDOR (8 MECHANISMS x 4 ARMS) ===")
    for tw in causal["twin_worlds"]:
        tot = 2 * tw["pairs"]
        ok = tw["w0_ok"] + tw["w1_ok"]
        ex = tw["w0_exit"] + tw["w1_exit"]
        print(f"  {tw['mech']:24s} {tw['arm']:20s} pairs={tw['pairs']:6d} ok={ok}/{tot} ({pct(ok,tot):5.2f}%) ex={pct(ex,tot):5.2f}% q={tw['queries']} c={tw['cost']}")

    print("\n=== DIMENSION SCALING (A00 vs A07, 2..256) ===")
    for r in dims:
        if r["arm"] in ("A00_Off_Off_Virgin", "A07_On_On_Mature"):
            ep = int(r["episodes"])
            ex = int(r["exits"])
            st = int(r["sum_steps"])
            op = int(r["sum_opt_steps"])
            q = int(r["sum_queries"])
            print(f"  d={int(r['coord_dim']):3d} {r['arm']:20s} eps={ep:7d} ex={pct(ex,ep):5.2f}% steps/ep={st/max(1,ep):6.1f} opt/ep={op/max(1,ep):5.1f} q/ep={q/max(1,ep):6.1f}")

    print(f"\n=== HILLCLIMB === holdout_ok={hc['holdout_evaluated']} exits={hc['holdout_exits']}/{hc['holdout_eps']} mean_cost={hc['holdout_mean_cost']} entries={len(hc['entries'])}")

if __name__ == "__main__":
    rd = sys.argv[1] if len(sys.argv) > 1 else r"C:\orraea-odin-target\pantheon\runs\via-invicta-a001"
    analyze(rd)
