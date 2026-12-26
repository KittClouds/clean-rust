"""Clean-room verifier for isolated Aether-Omega v2."""
import json
import pathlib
import sys

tgt = pathlib.Path(sys.argv[1])
r = json.loads(tgt.joinpath("AM-V2-RECEIPT.json").read_text(encoding="utf-8"))
v1 = r["v2_i_selector"]
v2 = r["v2_ii_factorized_delta"]
v3 = r["v2_iii_prism_volume"]

checks = {
    "v2_i_auto_beats_both_fixed_and_saves_memory": (
        v1["auto_bp"] > v1["fixed_s3_bp"]
        and v1["auto_bp"] > v1["fixed_s1p_bp"]
        and v1["auto_avg_bytes"] < 8192
        and v1["picked_s3_on_struct"] >= 14
        and v1["picked_s1p_on_rand"] >= 14
    ),
    "v2_ii_factorized_delta_100pct_overwrite_beats_s2_and_s1p": (
        v2["overwrite_s2p_512b_bp"] == 10000
        and v2["overwrite_s2p_512b_bp"] > v2["overwrite_s2_bp"]
        and v2["overwrite_s2p_512b_bp"] >= v2["overwrite_s1p_8k_bp"]
    ),
    "v2_ii_factorized_3hop_matches_or_beats_dense": (
        v2["hop3_s2p_ok"] >= v2["hop3_s1p_ok"]
        and v2["hop3_s2p_ok"] * 100 >= v2["hop3_total"] * 98
    ),
    "v2_iii_prism_volume_expands_strictly_with_zero_norm_viols": (
        v3["norm_viols"] == 0
        and v3["foem_h3"] > v3["foem_h2"] > v3["foem_h1"] > v3["unassisted"]
    ),
}
out = {
    "checks": checks,
    "passed": sum(1 for v in checks.values() if v),
    "total": len(checks),
    "mismatches": sum(1 for v in checks.values() if not v),
}
print(json.dumps(out, indent=2))
sys.exit(0 if out["mismatches"] == 0 else 1)
