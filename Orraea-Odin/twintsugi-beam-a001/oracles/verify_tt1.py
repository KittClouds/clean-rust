#!/usr/bin/env python3
"""
TWINTSUGI-BEAM-A001 · Independent Verification Oracle
"""
import json, os, sys

BASE = r"C:\code land\clean-rust\Orraea-Odin\twintsugi-beam-a001"
TGT  = r"C:\orraea-odin-target\twintsugi-beam-a001"
R1 = os.path.join(TGT, "run1", "tt1_a001_results.json")
R2 = os.path.join(TGT, "run2", "tt1_a001_results.json")

def main():
    d1 = json.load(open(R1, "r", encoding="utf-8"))
    d2 = json.load(open(R2, "r", encoding="utf-8"))
    s1 = dict(d1); s1.pop("elapsed_ms", None)
    s2 = dict(d2); s2.pop("elapsed_ms", None)

    checks = {
        "det_exact_match": s1 == s2,
        "dual_conservation": d1["max_lerr"] == 0 and d1["neg_clamps"] == 0 and d1["cap_drifts"] == 0,
        "t1_exact_1byte_coding": (
            d1["t1"]["sz_1b"] == 1 and d1["t1"]["sz_arr"] == 1
            and d1["t1"]["heals_48"] == 48 and d1["t1"]["glitch_false"] == 0 and d1["t1"]["welds_8"] == 8
            and d1["t1"]["arr_1b"] == 128 and d1["t1"]["arr_2b"] == 448
        ),
        "t2_phased_array_gain_zero_scars": (
            d1["t2"]["in_sc"] == 0 and d1["t2"]["s_brute_sc"] > 0
            and d1["t2"]["in_pk"] > d1["t2"]["s_stealth_pk"]
            and d1["t2"]["in_pk"] > d1["t2"]["out_pk"]
        ),
        "t3_closed_loop_1byte_steer": (
            d1["t3"]["false_sw"] == 0 and d1["t3"]["rad_healed"] >= 6
            and d1["t3"]["weld"] and d1["t3"]["f2_pk"] > 0 and d1["t3"]["off_f0"] == 0
            and d1["t3"]["cut"] and d1["t3"]["fail_pk"] > 0 and d1["t3"]["healed_e"] >= 2
        ),
        "t4_secded_sheet_burst_immunity": (
            d1["t4"]["h1b"] == 36 and d1["t4"]["c2b"] == 24 and d1["t4"]["nbr_mend"] == 24
            and d1["t4"]["glitch_false"] == 0 and d1["t4"]["steer_ok"] and d1["t4"]["final"] == 13
        ),
    }
    all_ok = all(checks.values())
    out = {
        "campaign": "physis-mycelium-v01",
        "attempt": "twintsugi-beam-a001",
        "origin_root": d1["origin_root"],
        "checks": checks,
        "TT1_A001_ORACLE_OK": all_ok,
    }
    with open(os.path.join(BASE, "oracles", "ORACLE-VERIFY.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    sys.exit(0 if all_ok else 1)

if __name__ == "__main__":
    main()
