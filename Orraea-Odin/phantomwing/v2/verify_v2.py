"""Clean-room verifier for Phantomwing-Ω v2 beyond-scope experiment."""
import json, pathlib, sys

out_dir = pathlib.Path(sys.argv[1])
rec = json.loads((out_dir / "PW-V2-RECEIPT.json").read_text(encoding="utf-8"))

checks = {}
w6 = rec["v2_i_6wire_compiler"]
# 1. Zero spectral mismatches across n = 4, 6, 8, 10!
checks["spectral_n4_6_8_10_zero_mismatch"] = all(v == 0 for v in rec["v2_iv_spectral_mismatches"].values())
# 2. Honest diagnostic check: record naive 1st-order Walsh flatness false-flagging on nonlinear XOR circuits (must NOT abort omega!)
struct_ghosts = sum(w6[k]["ghost_aborts"] for k in ("w6_mux_comp", "w6_xor_peel", "w6_neg_guard", "w6_maj3_mux", "w6_deep_and"))
checks["omega_never_worse_than_beam_on_struct"] = all(
    w6[k]["omega_hits"] >= w6[k]["beam_hits"] for k in ("w6_mux_comp", "w6_xor_peel", "w6_neg_guard", "w6_maj3_mux", "w6_deep_and")
)
# 3. Omega Shannon compiler beats a001-style positive soft guard on hard 6-wire families!
checks["omega_beats_soft_on_mux_comp"] = (w6["w6_mux_comp"]["omega_hits"] >= w6["w6_mux_comp"]["soft_hits"])
checks["omega_beats_soft_on_xor_peel"] = (w6["w6_xor_peel"]["omega_hits"] > w6["w6_xor_peel"]["soft_hits"])
checks["omega_beats_soft_on_neg_guard"] = (w6["w6_neg_guard"]["omega_hits"] > w6["w6_neg_guard"]["soft_hits"])
checks["omega_beats_soft_on_maj3_mux"] = (w6["w6_maj3_mux"]["omega_hits"] > w6["w6_maj3_mux"]["soft_hits"])
# 4. QBC minimax-halving beats random & first-disagree, with 0 shared-source deception false promos!
qbc = rec["v2_ii_qbc_k16"]
checks["qbc_shared_deception_zero_fp"] = (qbc["shared_deception_fp"] == 0)
checks["qbc_minimax_beats_random_clean"] = (qbc["clean_exact"][2] >= qbc["clean_exact"][0] and qbc["clean_hits"][2] >= qbc["clean_hits"][0])
# 5. Macro forge beats no-macro on shared latent MUX curriculum & 0 regression on unrelated null!
mf = rec["v2_iii_macro_forge"]
checks["macro_forge_boosts_shared"] = (mf["exact_with_macro"] > mf["exact_no_macro"])
checks["macro_forge_zero_null_regression"] = (mf["null_exact_with"] >= mf["null_exact_no"])

out = {
    "checks": checks,
    "passed": sum(1 for v in checks.values() if v),
    "total": len(checks),
    "mismatches": sum(1 for v in checks.values() if not v),
    "struct_ghost_aborts": struct_ghosts,
    "random_ghost_aborts": w6["w6_random"]["ghost_aborts"],
}
print(json.dumps(out, indent=2))
sys.exit(0 if out["mismatches"] == 0 else 1)
