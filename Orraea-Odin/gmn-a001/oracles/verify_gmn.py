#!/usr/bin/env python3
"""
GMN-A001 · Independent Verification Oracle
Checks dual-run determinism, exact dual conservation (0 GOO lerr, 0 clamps,
0 CAP drifts), all 5 DRC gates, all 5 fault-tolerance recoveries (wire cut,
relay kill, 2000t sleep amnesia 2D & 3D, Byzantine CRC/Belnap/noise,
pool autoscaling 8x8->12x12->3D + Z-bridge, and 90-deg regime flip lifecycle).
"""
import json, os, sys

BASE = r"C:\code land\clean-rust\Orraea-Odin\gmn-a001"
TGT  = r"C:\orraea-odin-target\gmn-a001"
R1 = os.path.join(TGT, "run1", "gmn_a001_results.json")
R2 = os.path.join(TGT, "run2", "gmn_a001_results.json")

def main():
    d1 = json.load(open(R1, "r", encoding="utf-8"))
    d2 = json.load(open(R2, "r", encoding="utf-8"))
    s1 = dict(d1); s1.pop("elapsed_ms", None)
    s2 = dict(d2); s2.pop("elapsed_ms", None)
    det_ok = (s1 == s2)

    checks = {
        "det_exact_match": det_ok,
        "dual_conservation": d1["max_lerr"] == 0 and d1["neg_clamps"] == 0 and d1["total_cap_drifts"] == 0,
        "b0_drc_all_5": all(d1["b0_drc"].values()),
        "b1_wirecut_failover_and_heal": (
            d1["b1_wirecut"]["pre_rx"] > 0
            and d1["b1_wirecut"]["pre_scars"] == 0
            and d1["b1_wirecut"]["used_backup"]
            and d1["b1_wirecut"]["failover_rx"] > 0
            and d1["b1_wirecut"]["healed_edges"] >= 1
            and d1["b1_wirecut"]["post_heal_rx"] == d1["b1_wirecut"]["pre_rx"]
        ),
        "b2_relay_autoscale_and_bypass": (
            d1["b2_relays"]["cold_arr"] > 0
            and d1["b2_relays"]["warm_arr"] > 0
            and d1["b2_relays"]["warm_e"] < d1["b2_relays"]["cold_e"]
            and d1["b2_relays"]["dead_bypass_ok"]
            and d1["b2_relays"]["failovers"] >= 1
            and d1["b2_relays"]["autoscales"] >= 2
        ),
        "b3_sleep_rehyd_2d_3d": (
            d1["b3_sleep"]["d2_fam"] == 0 and d1["b3_sleep"]["d2_reh"] == d1["b3_sleep"]["d2_pre"] > 0
            and d1["b3_sleep"]["d3_fam"] == 0 and d1["b3_sleep"]["d3_reh"] == d1["b3_sleep"]["d3_pre"] > 0
        ),
        "b4_security_byzantine_noise": (
            d1["b4_security"]["good"] == 16
            and d1["b4_security"]["crc_ref"] == 16
            and d1["b4_security"]["belnap_quar"] == 16
            and d1["b4_security"]["cap_noise_fb"] == 0
        ),
        "b5_autoscale_and_zbridge": (
            d1["b5_autoscale"]["scaled_w"] == 12
            and d1["b5_autoscale"]["promoted_dim"] == 2
            and d1["b5_autoscale"]["zbridge_rx"] > 1000
        ),
        "b6_flip_lifecycle": (
            d1["b6_flip"]["ph0_h"] > 0
            and d1["b6_flip"]["ph1_v"] > 0
            and d1["b6_flip"]["ph2_h"] > 0
            and d1["b6_flip"]["rev"] >= 1
            and d1["b6_flip"]["wake"] >= 1
        ),
    }
    all_ok = all(checks.values())
    out = {
        "campaign": "physis-mycelium-v01",
        "attempt": "gmn-a001",
        "origin_root": d1["origin_root"],
        "checks": checks,
        "GMN_A001_ORACLE_OK": all_ok,
    }
    with open(os.path.join(BASE, "oracles", "ORACLE-VERIFY.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    sys.exit(0 if all_ok else 1)

if __name__ == "__main__":
    main()
