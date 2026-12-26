"""Clean-room verifier for Spectre-Ω v2 beyond-scope experiment."""
import json, pathlib, sys

out_dir = pathlib.Path(sys.argv[1])
rec = json.loads((out_dir / "SP-V2-RECEIPT.json").read_text(encoding="utf-8"))

mb = rec["v2_i_minimax_basis"]
pm = rec["v2_ii_phase_memory"]

checks = {
    "v2_i_minimax_beats_z_only": mb["unique_ok"][2] > mb["unique_ok"][0] and mb["mean_surv_x100"][2] < mb["mean_surv_x100"][0],
    "v2_i_minimax_beats_random": mb["unique_ok"][2] > mb["unique_ok"][1] and mb["mean_surv_x100"][2] < mb["mean_surv_x100"][1],
    "v2_ii_vbell_recovers_100pct_phase": pm["g0_vbell_phase"] == 1024 and pm["g0_both_exact"] == 1024,
    "v2_ii_z_only_phase_blind": 450 <= pm["g0_z_only_phase"] <= 575,
    "v2_ii_zero_norm_violations_all_gammas": (pm["g0_norm_viols"] + pm["g32_norm_viols"] + pm["g128_norm_viols"]) == 0,
}
out = {
    "checks": checks,
    "passed": sum(1 for v in checks.values() if v),
    "total": len(checks),
    "mismatches": sum(1 for v in checks.values() if not v),
}
print(json.dumps(out, indent=2))
sys.exit(0 if out["mismatches"] == 0 else 1)
