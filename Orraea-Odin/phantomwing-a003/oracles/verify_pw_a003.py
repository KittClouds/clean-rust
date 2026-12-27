import hashlib, json, os, sys

DONOR_EXPECTED = {
    "src/pw_cold_h.odin": "aa2e1a52c610bc38a0177cd0df3284b9f10ba8a8619f1a845fffb4523faac612",
    "src/pw_compiler.odin": "2bdb1f0bbbc9fbb18dd4cb811d2c609a5cd5bdfd4b380a7aa90c1fde29f4bf4a",
    "src/pw_online.odin": "e04b482ac3fce8d865f0e10717d39f84973cacc39416a6143b9944f734fc284e",
    "src/pw_spectral.odin": "44ab249cfc8cf96bf28ebf661143920d3840dd37f06b7887d99058aeab0bda7d",
    "src/pw_test.odin": "6c3b6758517c33026dce942f51b2334a056236c4561960efc4c5acf839692f73",
    "src/pw_types.odin": "393e206345b2aab8a13b3b46f06c1b0eddcf26582b2db557b5c085613a69c22e",
    "src/pw_witness.odin": "4380249ec28c1c0bc2a5ae43113bb0a8d4193bc8cb02af2b4cebcdfe8ed9c91e",
    "v2/build-v2.ps1": "3fe4d95ccfae6a065284bcdbdeb5e6a0301177df8e7550c1868d8ee4c8f90e53",
    "v2/pw_v2.odin": "263e607dca1be68416d77cfe359649c43eb7a0509c65645ac459a6970588e54e",
    "v2/verify_v2.py": "e1cfd2dd24098e2cad6bea79b588fd0586ee470eb5d371bd6d0998143a39bba1",
}

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read())
    return h.hexdigest()

def main():
    target_dir = sys.argv[1]
    donor_root = sys.argv[2]
    a002_receipt = sys.argv[3]
    with open(os.path.join(target_dir, "PW-A003-RECEIPT.json"), "r", encoding="utf-8") as f:
        rec = json.load(f)

    checks = {}
    checks["donor_custody_10of10"] = all(
        sha256_file(os.path.join(donor_root, rel)) == exp for rel, exp in DONOR_EXPECTED.items()
    )
    checks["a002_baseline_preserved"] = (
        sha256_file(a002_receipt) == "7ef74a4c500928c0daae0f315d61d5a479d6b7fbd11e2d6f936501afade6ae65"
    )
    checks["donor_core_448b"] = (rec["donor_core_bytes"] == 448)

    c6 = rec["c1_c2b_6wire"]
    checks["c1_bent_zero_false_ghost"] = (c6["w6_xor_peel"]["v4_ghost"] == 0 and c6["w6_xor_peel"]["v2_naive_ghost"] >= 150)
    checks["c1_bent_rm2_exact_256"] = (c6["w6_xor_peel"]["v4_exact"] == 256)
    checks["c1_random_bill_slashed_lt2500"] = (c6["w6_random"]["v4_bill"] < 2500)

    c5 = rec["c2a_5wire"]
    checks["c2a_sealed_mux_or_cracked"] = (c5["sealed_mux_or"]["v4_exact"] >= 450)
    checks["c2a_sealed_maj3_cracked"] = (c5["sealed_maj3_gated"]["v4_exact"] >= 400)
    checks["c2a_sealed_chain_xor_cracked"] = (c5["sealed_chain_xor"]["v4_exact"] >= 250)
    checks["c2a_legacy_zero_regression"] = (
        c5["pair"]["v4_exact"] == 512 and c5["mux"]["v4_exact"] == 512 and
        c5["mixed"]["v4_exact"] >= 495 and c5["sealed_neg_parity"]["v4_exact"] >= 445
    )

    checks["c2b_w6_maj3_mux_cracked"] = (c6["w6_maj3_mux"]["v4_exact"] >= 250)
    checks["c2b_w6_mux_comp_cracked"] = (c6["w6_mux_comp"]["v4_exact"] >= 220 and c6["w6_mux_comp"]["v4_hits"] >= 3950)

    w = rec["c3_witness"]
    checks["c3_zero_deception_fp"] = (w["shared_source"]["v4_fp"] == 0 and w["closed"]["v4_fp"] == 0)
    checks["c3_cuts_fp_keeps_hits"] = (w["independent"]["v4_fp"] <= w["independent"]["a001_fp"] and w["noisy_10"]["v4_fp"] < w["noisy_10"]["a001_fp"])

    m = rec["c4_autonomous_macros"]
    checks["c4_autonomous_discovery"] = (m["discovered"] >= 60 and m["exact_mined"] >= 340 and m["exact_no_macro"] == 0 and m["null_mined"] == m["null_no"])

    a = rec["c5_adaptive_archive"]
    checks["c5_adaptive_fixes_d3"] = (a["d3_abrupt"]["v4_adap"] > a["d3_abrupt"]["a001_ut"] + 1500)
    checks["c5_adaptive_holds_long"] = (a["d5_drift16"]["v4_adap"] > a["d5_drift16"]["recency"] and a["d8_drift16"]["v4_adap"] > a["d8_drift16"]["recency"])

    st = rec["c6_stream_and_wide32"]
    checks["c6_phase_flip_cracked"] = (st["v4_phase_hits"] >= 6800)
    checks["c6_lag_tap_cracked"] = (st["v4_lag_hits"] >= 7400)
    checks["c6_wide32_twostage_mux_and_bent"] = (st["wide32_supp_ok"] >= 115 and st["wide32_mux_hits"] >= 3800 and st["wide32_bent_hits"] >= 3900)

    c7 = rec["c7_unseen_stress"]
    checks["c7_unseen_neg2_and"] = (c7["u6_neg2_and"]["v4_exact"] >= 110 and c7["u6_neg2_and"]["beam_exact"] == 0)
    checks["c7_unseen_xor_mux_deep"] = (c7["u6_xor_mux_deep"]["v4_exact"] >= 100 and c7["u6_xor_mux_deep"]["beam_exact"] == 0)
    checks["c7_unseen_bent_noisy1"] = (c7["u6_bent_noisy1"]["v4_exact"] >= 115 and c7["u6_bent_noisy1"]["beam_exact"] == 0)
    checks["c7_unseen_wide64_bent"] = (c7["u6_wide64_bent"]["hits"] >= 3700)

    all_ok = all(checks.values())
    out = {
        "oracle": "verify_pw_a003.py",
        "origin_root": rec["origin_root"],
        "all_ok": all_ok,
        "passed": sum(1 for v in checks.values() if v),
        "total": len(checks),
        "checks": checks,
    }
    print(json.dumps(out, indent=2))
    sys.exit(0 if all_ok else 1)

if __name__ == "__main__":
    main()
