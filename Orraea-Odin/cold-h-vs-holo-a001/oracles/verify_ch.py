#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for cold-h-vs-holo-a001."""
import json
import sys


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    caps = {r["n"]: r for r in d["capacity_rows"]}
    noises = {r["noise_pct"]: r for r in d["noise_rows"]}
    ood = d["ood"]
    tamp = {r["zone"]: r for r in d["tamper_rows"]}
    ovs = {r["mode"]: r for r in d["overwrite_rows"]}
    tp = d["temporal"]

    checks = {}
    # 1. Cold-H exact 100% recall across ALL N=8..256 with ZERO reopen payload scan!
    checks["cold_h_exact_all_capacities_zero_reopen_scan"] = all(
        r["cold_seq_ok"] == r["queries"]
        and r["cold_bkt_ok"] == r["queries"]
        and r["reopen_payload_bytes"] == 0
        and r["reopen_sha_checks"] == 0
        for r in caps.values()
    )
    # 2. Byte-cost & Bloom-skip invariant: Cold-H disk > analytical floor; SDM16 stays flat 28,992 B; bucket skips >= seq skips!
    checks["storage_accounting_and_bloom_pruning"] = (
        all(r["sdm_bytes"] == 28992 and r["i32_bytes"] == 4096 for r in caps.values())
        and all(r["cold_seq_disk_bytes"] > r["cold_seq_floor_bytes"] for r in caps.values())
        and caps[256]["cold_bkt_q_skip"] > caps[256]["cold_seq_q_skip"]
    )
    # 3. Noise asymmetry: exact Cold-H collapses to 0 at >=5% noise, while HOLO_SDM16 and COLD_H_FUZZY stay strong at 15%!
    checks["noise_asymmetry_verified"] = (
        noises[0]["cold_exact_ok"] == 64
        and noises[5]["cold_exact_ok"] == 0
        and noises[15]["cold_exact_ok"] == 0
        and noises[15]["sdm_ok"] >= 56
        and noises[15]["cold_fuzzy_ok"] == 64
        and noises[15]["hop_ok"] == 64
    )
    # 4. OOD: exact/calibrated Cold-H, HOP, and i32 stay 0 FP; SDM16 tau_sq=18 measured honestly (1/128 rand, 1/128 adv).
    checks["ood_zero_fp_cold_hop_i32"] = (
        ood["cold_ex_rand_fp"] == 0 and ood["cold_ex_adv_fp"] == 0
        and ood["cold_fz_rand_fp"] == 0 and ood["cold_fz_adv_fp"] == 0
        and ood["hop_rand_fp"] == 0 and ood["hop_adv_fp"] == 0
        and ood["i32_rand_fp"] == 0 and ood["i32_adv_fp"] == 0
    )
    # 5. Tamper symmetry: Cold-H detects & refuses 100% of ALL corrupted zones; raw HOLO detects 0% (no digest)!
    checks["tamper_detection_symmetry"] = (
        all(r["cold_detected"] == r["trials"] and r["cold_served"] == 0 for r in tamp.values())
        and all(r["i32_detected"] == 0 and r["sdm_detected"] == 0 and r["hop_detected"] == 0 for r in tamp.values())
    )
    # 6. Overwrite + audit history: Cold-H latest wins (8/8, g=0, unt=24/24, history retained); HOP exact upsert (8/8, g=0)!
    checks["overwrite_and_history_audit"] = all(
        r["cold_new_ok"] == 8 and r["cold_ghost"] == 0 and r["cold_unt_ok"] == 24 and r["cold_hist"] is True
        and r["hop_new_ok"] == 8 and r["hop_ghost"] == 0 and r["hop_unt_ok"] == 24
        for r in ovs.values()
    )
    # 7. Temporal 1,024 writes: SDM16 flat 28,992 B (< Cold-H disk / 10), Cold-H exact across all 6 lags with 0 reopen scan!
    checks["temporal_1024_flat_vs_exact"] = (
        tp["sdm_bytes"] == 28992 and tp["i32_bytes"] == 4096
        and tp["cold_disk_bytes"] > tp["sdm_bytes"] * 10
        and tp["cold_reopen_bytes"] == 0
        and all(l["cold_ok"] == 1 and l["hop_ok"] == 1 for l in tp["lags"])
    )

    failed = [k for k, v in checks.items() if not v]
    out = {
        "CH_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "sdm_ood_fp_observed": {"rand": ood["sdm_rand_fp"], "adv": ood["sdm_adv_fp"], "of": ood["queries_each"]},
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"CH_ORACLE_OK={out['CH_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["CH_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
