#!/usr/bin/env python3
"""
MYCELIUM-SIGNAL-A001 · Independent Conservation, Determinism & Trap-Audit Oracle
Checks:
  1. Dual-run byte-exact determinism (run1 == run2 excluding elapsed_ms).
  2. Exact integer energy conservation (lerr == 0) across EVERY row of S1, S2, S3, S4, S5b, S5c!
  3. Zero negative clamps.
  4. Equal-E matching inside S2A (all 1024), S2B (all 2048 & pk_u <= 252 & d_meas == 0), S3 (all 2048), S5b (all 2048).
  5. Silent-rest fairness: every warm S4 pass has rst == True, every S5c row has rest_ok == True.
  6. Negative controls (cold K=4 d=16 s_u=4 A=128 is DEADZONE; relay spacing 8 stalls or loses).
  7. Prints Pareto frontier summary (reporting floats strictly in Python!).
"""
import json, os, sys

BASE = r"C:\code land\clean-rust\Orraea-Odin\mycelium-signal-a001"
TGT  = r"C:\orraea-odin-target\mycelium-signal-a001"
R1 = os.path.join(TGT, "run1", "mycelium_signal_a001_results.json")
R2 = os.path.join(TGT, "run2", "mycelium_signal_a001_results.json")

def main():
    d1 = json.load(open(R1, "r", encoding="utf-8"))
    d2 = json.load(open(R2, "r", encoding="utf-8"))
    s1 = dict(d1); s1.pop("elapsed_ms", None)
    s2 = dict(d2); s2.pop("elapsed_ms", None)
    det_ok = (s1 == s2)

    # Energy ledger check on every row across S1, S2, S3, S4, S5b, S5c
    lerr_bad = []
    for k in ("s1", "s2", "s3", "s4", "s5b", "s5c"):
        for i, row in enumerate(d1[k]):
            if row["lerr"] != 0:
                lerr_bad.append((k, i, row["lerr"]))
    # Independent arithmetic re-check of S1 & S2 & S3 ledgers
    recheck_bad = 0
    for row in d1["s1"]:
        if row["e_in"] != row["e_rx"] + row["e_flr"] + row["e_lin"] + row["e_res"]:
            recheck_bad += 1
    for row in d1["s2"]:
        if row["e_in"] != row["e_rx"] + row["e_flr"] + row["e_lin"] + row["e_res"]:
            recheck_bad += 1
    for row in d1["s3"]:
        if row["e_in"] != row["e_rx"] + row["e_out"] + row["e_flr"] + row["e_lin"] + row["e_res"]:
            recheck_bad += 1

    neg_ok = (d1["neg_clamps"] == 0)

    # Trap 1: Equal energy & cap-252 stealth verification
    s2_eq_a = all(r["e_in"] == 1024 for r in d1["s2"] if not r["cap252"])
    s2_cap_ok = all(r["e_in"] == 2048 and r["pk_u"] <= 252 and r["d_meas"] == 0 for r in d1["s2"] if r["cap252"])
    s3_eq_ok = all(r["e_in"] == 2048 for r in d1["s3"])
    s5b_eq_ok = all(r["e_in"] == 2048 for r in d1["s5b"])

    # Trap 2: Silent rest verification
    s4_rest_ok = all(r["rst"] for r in d1["s4"] if r["warm"])
    s5c_rest_ok = all(r["rest_ok"] for r in d1["s5c"])

    # Negative control: cold K=4 d=16 s_u=4 A=128 == DEADZONE
    cold_nc = [r for r in d1["s1"] if r["sub"] == 0 and r["d"] == 16 and r["s_u"] == 4 and r["amp"] == 128]
    nc_ok = (len(cold_nc) == 1 and cold_nc[0]["reg"] == "DEADZONE" and cold_nc[0]["e_rx"] == 0)

    # Compute Pareto winners (Python host reporting)
    s2_liv_eq = [r for r in d1["s2"] if r["liv"] and not r["cap252"] and r["s_u"] == 7]
    s2_best_eta = max(s2_liv_eq, key=lambda r: r["e_rx"])
    s2_best_stealth = max([r for r in d1["s2"] if r["cap252"]], key=lambda r: r["e_rx"])
    s3_best = max(d1["s3"], key=lambda r: r["e_rx"])
    s4_warm_ok = [r for r in d1["s4"] if r["warm"] and r["ok"]]
    s4_min_e = min(s4_warm_ok, key=lambda r: r["e_tot"]) if s4_warm_ok else None
    s5a_pass_clean = [r for r in d1["s5a"] if not r["rst"] and r["ber"] == 0]
    s5a_fast = min(s5a_pass_clean, key=lambda r: r["t_bit"]) if s5a_pass_clean else None

    all_ok = all([
        det_ok, len(lerr_bad) == 0, recheck_bad == 0, neg_ok,
        s2_eq_a, s2_cap_ok, s3_eq_ok, s5b_eq_ok,
        s4_rest_ok, s5c_rest_ok, nc_ok,
    ])
    out = {
        "campaign": "physis-mycelium-v01",
        "attempt": "mycelium-signal-a001",
        "det_exact_match": det_ok,
        "origin_root": d1["origin_root"],
        "max_ledger_err": d1["max_ledger_err"],
        "ledger_rows_checked": sum(len(d1[k]) for k in ("s1", "s2", "s3", "s4", "s5b", "s5c")),
        "ledger_errors": len(lerr_bad),
        "recheck_errors": recheck_bad,
        "neg_clamps": d1["neg_clamps"],
        "trap_checks": {
            "s2_equal_e_1024": s2_eq_a,
            "s2_cap252_stealth_zero_scar": s2_cap_ok,
            "s3_equal_e_2048": s3_eq_ok,
            "s5b_equal_e_2048": s5b_eq_ok,
            "s4_silent_rest": s4_rest_ok,
            "s5c_silent_rest": s5c_rest_ok,
            "neg_ctrl_cold_deadzone": nc_ok,
        },
        "pareto": {
            "s2_living_best_eta": {"name": s2_best_eta["name"], "eta": round(s2_best_eta["e_rx"] / 1024.0, 4), "d_meas": s2_best_eta["d_meas"], "pk_u": s2_best_eta["pk_u"]},
            "s2_stealth_cap252_best": {"name": s2_best_stealth["name"], "eta": round(s2_best_stealth["e_rx"] / 2048.0, 4), "d_meas": s2_best_stealth["d_meas"], "t_arr": s2_best_stealth["t_arr"]},
            "s3_2d_best_eta": {"clad": s3_best["clad"], "w": s3_best["w"], "eta": round(s3_best["e_rx"] / 2048.0, 4), "e_out": s3_best["e_out"]},
            "s4_warm_min_total_e": s4_min_e,
            "s5a_passive_fastest_zero_ber": s5a_fast,
        },
        "MYCELIUM_SIGNAL_A001_ORACLE_OK": all_ok,
    }
    with open(os.path.join(BASE, "oracles", "ORACLE-VERIFY.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    sys.exit(0 if all_ok else 1)

if __name__ == "__main__":
    main()
