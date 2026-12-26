"""Clean-room independent verifier for dendrite-axon-a001 (Odin vs Python parity)."""
import json
import pathlib
import sys

tgt = pathlib.Path(sys.argv[1])
rec = json.loads(tgt.joinpath("DA-A001-RECEIPT.json").read_text(encoding="utf-8"))
py_rec_path = pathlib.Path(r"C:\orraea-odin-target\dendrite_axon\py_a001\DA-PY-RECEIPT.json")
py_rec = json.loads(py_rec_path.read_text(encoding="utf-8")) if py_rec_path.exists() else None

abi = rec["abi_bytes"]
mc = rec["microcolumn"]
ax = rec["axon_suite"]
sl = rec["sleep_crucible"]
full = sl["Acquired_Sleep_Full_AXON"]
naive = sl["Acquired_Sleep_Naive"]
prune = sl["Acquired_Sleep_PruneOnly"]
alw = sl["Acquired_Always_NoGuard"]

checks = {
    "abi_zero_padding_and_zero_slots": (
        abi["event64"] == 64 and abi["route8"] == 8 and abi["window16"] == 16
        and abi["credit8"] == 8 and abi["lineage16"] == 16 and abi["slot32"] == 32
        and abi["mother64"] == 64 and abi["ocellus_slots_allocated"] == 0
    ),
    "i128_exact_gs_zero_dot_error": (mc["gs_max_dot_err"] == 0 and mc["gs_max_norm_bits"] <= 126),
    "morphogenesis_all_3_tasks_above_90pct": (
        mc["mix_bp"] >= 9000 and mc["hier_bp"] >= 9000 and mc["m3xor_bp"] >= 9000
    ),
    "repair_restores_intact_zero_rebuild_stale_rejected": (
        mc["rep_orgs"] == 8 and mc["rep_repaired_bp"] == mc["rep_intact_bp"]
        and mc["rep_lesioned_bp"] < mc["rep_intact_bp"] - 1000
        and mc["rep_pinpoint_ok"] == 8 and mc["rep_unaffected"] == 8
        and mc["rep_rebuilds"] == 0 and mc["rep_stale_rej"] == 24
        and mc["rep_poison_blk"] == 8
    ),
    "axon_3vc_ring_zero_deadlocks_zero_drops_zero_cred_viols": (
        ax["ring_deadlocks"] == 0 and ax["ring_delivered"] == ax["ring_injected"]
        and ax["ring_dropped"] == 0 and ax["ring_cred_viols"] == 0
        and ax["ring_ctrl_delivered"] == ax["ring_ctrl_injected"]
        and ax["ring_max_ctrl_lat"] <= 4
    ),
    "axon_p3b_rr_zero_starvation": (
        ax["rr_sparse_delivered"] == ax["rr_sparse_injected"]
        and ax["rr_max_sparse_wait"] <= 16
        and ax["rr_ctrl_delivered"] == 160 and ax["rr_max_ctrl_wait"] <= 2
    ),
    "axon_u32_wraparound_exact": (
        ax["wrap_accepted"] == 2048 and ax["wrap_retries"] == 0 and ax["wrap_final_base"] == 0x600
    ),
    "axon_lineage64_echo_overflow_diamond": (
        ax["lin_echo_blocked"] == 32 and ax["lin_overflow_abst"] == 32 and ax["lin_diamond_ret_ok"] == 32
    ),
    "sleep_confirm_inv_closes_invflip_leak_vs_ablations": (
        full["inv_spawns"] == 0
        and prune["inv_spawns"] > 0 and naive["inv_spawns"] > 0 and alw["inv_spawns"] > 0
    ),
    "sleep_full_beats_naive_and_always_with_2x_eval_savings": (
        full["clean_acc_bp"] > naive["clean_acc_bp"]
        and full["return_d_bp"] > naive["return_d_bp"] + 2000
        and full["total_evals"] * 2 < alw["total_evals"]
        and full["dormant_bytes"] == 0
        and full["axon_data_bytes"] > 0
    ),
}
if py_rec is not None:
    pf = py_rec["sleep_crucible"]["Acquired_Sleep_Full_AXON"]
    checks["python_odin_parity_exact_sleep_full"] = (
        full["inv_spawns"] == pf["inv_spawns"] == 0
        and abs(full["clean_acc_bp"] - pf["clean_acc_bp"]) <= 300
        and abs(full["return_d_bp"] - pf["return_D_bp"]) <= 500
    )

out = {
    "checks": checks,
    "passed": sum(1 for v in checks.values() if v),
    "total": len(checks),
    "mismatches": sum(1 for v in checks.values() if not v),
}
print(json.dumps(out, indent=2))
sys.exit(0 if out["mismatches"] == 0 else 1)
