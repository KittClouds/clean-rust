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
    rec_path = os.path.join(target_dir, "PW-A002-RECEIPT.json")
    with open(rec_path, "r", encoding="utf-8") as f:
        rec = json.load(f)

    checks = {}
    # 1. Frozen donor custody (10/10 files unchanged)
    custody_ok = True
    for rel, exp in DONOR_EXPECTED.items():
        got = sha256_file(os.path.join(donor_root, rel))
        if got != exp:
            custody_ok = False
    checks["donor_custody_10of10"] = custody_ok
    checks["donor_core_448b"] = (rec["donor_core_bytes"] == 448)

    # 2. C1 Ghost detector repair: v3_ghost == 0 on w6_xor_peel (bent), catches >50% of w6_random!
    c6 = rec["c1_c2b_6wire"]
    checks["c1_bent_zero_false_ghost"] = (c6["w6_xor_peel"]["v3_ghost"] == 0 and c6["w6_xor_peel"]["v2_naive_ghost"] >= 150)
    checks["c1_bent_rm2_exact_256"] = (c6["w6_xor_peel"]["v3_exact"] == 256)
    checks["c1_random_bill_slashed"] = (c6["w6_random"]["v3_bill"] < 3000)

    # 3. C2A 5-wire crack repairs: sealed_mux_or, sealed_maj3_gated, sealed_chain_xor
    c5 = rec["c2a_5wire"]
    checks["c2a_sealed_mux_or_cracked"] = (c5["sealed_mux_or"]["v3_exact"] >= 450 and c5["sealed_mux_or"]["v3_hits"] > c5["sealed_mux_or"]["mb12_hits"] + 800)
    checks["c2a_sealed_maj3_cracked"] = (c5["sealed_maj3_gated"]["v3_exact"] >= 400 and c5["sealed_maj3_gated"]["v3_hits"] > c5["sealed_maj3_gated"]["a001_hits"] + 600)
    checks["c2a_sealed_chain_xor_improved"] = (c5["sealed_chain_xor"]["v3_exact"] >= 200)
    checks["c2a_legacy_zero_regression"] = (c5["pair"]["v3_exact"] == 512 and c5["mux"]["v3_exact"] >= 464 and c5["sealed_neg_parity"]["v3_exact"] >= 445)

    # 4. C2B 6-wire exact breakthroughs
    checks["c2b_w6_maj3_mux_cracked"] = (c6["w6_maj3_mux"]["v3_exact"] >= 240)
    checks["c2b_w6_mux_comp_improved"] = (c6["w6_mux_comp"]["v3_hits"] > c6["w6_mux_comp"]["beam_hits"] + 400)

    # 5. C3 Strict margin-gated witness
    w = rec["c3_witness"]
    checks["c3_zero_deception_fp"] = (w["shared_source"]["v3_fp"] == 0 and w["closed"]["v3_fp"] == 0 and w["qbc16"]["shared_fp"] == 0)
    checks["c3_reduces_indep_noisy_fp"] = (w["independent"]["v3_fp"] <= w["independent"]["a001_fp"] and w["noisy_10"]["v3_fp"] < w["noisy_10"]["a001_fp"])

    # 6. C4 Autonomous Wake-Sleep Macro Forge (NO hard-coded MUX!)
    m = rec["c4_autonomous_macros"]
    checks["c4_autonomous_discovery"] = (m["discovered"] >= 50 and m["exact_mined"] >= 300 and m["exact_no_macro"] == 0 and m["null_mined"] == m["null_no"])

    # 7. C5 Adaptive-Horizon Archive
    a = rec["c5_adaptive_archive"]
    checks["c5_adaptive_fixes_d3"] = (a["d3_abrupt"]["v3_adap"] > a["d3_abrupt"]["a001_ut"] + 1500)
    checks["c5_adaptive_holds_long"] = (a["d5_drift16"]["v3_adap"] >= a["d5_drift16"]["recency"])

    # 8. C6 Wide-32 Retina & Leaky-Windowed Phase/Lag Tracker
    st = rec["c6_stream_and_wide32"]
    checks["c6_phase_flip_cracked"] = (st["win_phase_hits"] > st["cum_phase_hits"] + 1500)
    checks["c6_lag_tap_cracked"] = (st["win_lag_hits"] > st["cum_lag_hits"] + 2500)
    checks["c6_wide32_retina_bent_and_mux"] = (st["wide_support_ok"] >= 100 and st["wide_bent_hits"] >= 3600 and st["wide_mux_hits"] >= 3600)

    all_ok = all(checks.values())
    out = {
        "oracle": "verify_pw_a002.py",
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
