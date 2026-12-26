"""AXON Living Bus · Master Runner, Zero-Float Hygiene & Clean-Room Verifier.

Runs all 7 passes (plus ABI audit) twice (RUN-01 == RUN-02 byte-identical check)
into <target_dir> and emits AXON-A001-ORACLE-VERIFY.json.
Zero floating-point arithmetic in core simulation modules.
Authority: proposed / Qualification: HOLD / Review: ai_only.
"""
import ast
import hashlib
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import axon_abi
import axon_p1_transport
import axon_p2_frontier
import axon_p3_credits
import axon_p4_lineage
import axon_p5_topology
import axon_p6_routing
import axon_p7_cold_h


def check_zero_float_hygiene() -> dict:
    """AST-scan all axon_*.py files for float literals, float() calls, or math imports."""
    hits = []
    files = sorted(HERE.glob("axon_*.py"))
    for p in files:
        tree = ast.parse(p.read_text(encoding="utf-8"), filename=str(p))
        for node in ast.walk(tree):
            if isinstance(node, ast.Constant) and isinstance(node.value, float):
                hits.append(f"{p.name}:{node.lineno}:float_const={node.value}")
            elif isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id == "float":
                hits.append(f"{p.name}:{node.lineno}:float_call")
            elif isinstance(node, ast.Import):
                for a in node.names:
                    if a.name in ("math", "numpy", "scipy", "statistics"):
                        hits.append(f"{p.name}:{node.lineno}:import={a.name}")
            elif isinstance(node, ast.ImportFrom) and node.module in ("math", "numpy", "scipy", "statistics"):
                hits.append(f"{p.name}:{node.lineno}:from_import={node.module}")
            elif isinstance(node, ast.BinOp) and isinstance(node.op, ast.Div):
                hits.append(f"{p.name}:{node.lineno}:true_div")
    return {"files_scanned": len(files), "float_or_div_hits": len(hits), "hits": hits}


def run_all_once(cold_dir: pathlib.Path) -> dict:
    return {
        "schema": "axon-living-bus-receipt-v1",
        "campaign": "ginger-kitsune-odin-lab-v01",
        "run": "axon-living-bus-a001",
        "authority": "proposed",
        "qualification": "HOLD",
        "review_kind": "ai_only",
        "reviewers": [],
        "hygiene": check_zero_float_hygiene(),
        "abi_audit": axon_abi.run_abi_audit(),
        "p1_transport": axon_p1_transport.run_pass1(),
        "p2_frontier": axon_p2_frontier.run_pass2(),
        "p3_credits": axon_p3_credits.run_pass3(),
        "p4_lineage": axon_p4_lineage.run_pass4(),
        "p5_topology": axon_p5_topology.run_pass5(),
        "p6_routing": axon_p6_routing.run_pass6(),
        "p7_cold_h": axon_p7_cold_h.run_pass7(cold_dir),
    }


def verify_receipt(r: dict) -> dict:
    p1 = r["p1_transport"]
    p2 = r["p2_frontier"]
    p3 = r["p3_credits"]
    p4 = r["p4_lineage"]
    p5 = r["p5_topology"]
    p6 = r["p6_routing"]
    p7 = r["p7_cold_h"]

    checks = {
        "zero_float_and_no_truediv_hygiene": (r["hygiene"]["float_or_div_hits"] == 0),
        "abi_all_6_structs_zero_padding": all(x["zero_padding"] for x in r["abi_audit"]),
        "p1_draft_repro_exact_deliveries": (
            p1["draft_repro"]["shared"]["unique_delivered"] == 352697
            and p1["draft_repro"]["shared"]["dup_suppressed"] == 70568
            and p1["draft_repro"]["shared"]["stale_rejected"] == 3838
            and p1["draft_repro"]["broadcast"]["bytes"] == 80777088
            and p1["draft_repro"]["unicast"]["bytes"] == 27334592
            and p1["draft_repro"]["shared"]["bytes"] == 8657544
        ),
        "p1_hardened_fence_blocks_all_stale": (
            p1["hardened_bounded_u32wrap"]["shared_fenced"]["stale_mutated"] == 0
            and p1["hardened_bounded_u32wrap"]["shared_fenced"]["stale_rejected"] == 3838
            and p1["hardened_bounded_u32wrap"]["shared_no_fence"]["stale_mutated"] == 3838
        ),
        "p2_draft_w32_zero_retries": (
            p2["draft_repro_batch32"]["8"]["retries"] == 88069
            and p2["draft_repro_batch32"]["16"]["retries"] == 33481
            and p2["draft_repro_batch32"]["32"]["retries"] == 0
        ),
        "p2_batch96_w128_zero_retries": (p2["arbitrary_reorder_batch96"]["128"]["retries"] == 0),
        "p2_perm_loss_naive_deadlocks_cured_zero_silent": (
            p2["permanent_loss_5pct"]["naive_w64"]["deadlocked_seeds"] == 32
            and p2["permanent_loss_5pct"]["hardened_w64_gap_ttl16"]["deadlocked_seeds"] == 0
            and p2["permanent_loss_5pct"]["hardened_w64_gap_ttl16"]["silent_losses"] == 0
            and p2["permanent_loss_5pct"]["hardened_w64_gap_ttl16"]["explicit_gap_receipts"]
            == p2["permanent_loss_5pct"]["hardened_w64_gap_ttl16"]["dropped_truth"]
        ),
        "p2_u32_wraparound_naive_fails_rfc1982_passes": (
            p2["u32_wraparound"]["naive_window"]["false_duplicates"] == 1536
            and p2["u32_wraparound"]["hardened_rfc1982_window"]["pass"] is True
        ),
        "p3_cycle_deadlocks_cured_zero_drops_zero_invar_viols": (
            p3["cyclic_backpressure_4ring"]["blocking_naive"]["deadlocked_seeds"] == 32
            and p3["cyclic_backpressure_4ring"]["credit_single_pool"]["deadlocked_seeds"] == 32
            and p3["cyclic_backpressure_4ring"]["no_credit_drop"]["dropped"] > 0
            and p3["cyclic_backpressure_4ring"]["axon_vc_credit"]["deadlocked_seeds"] == 0
            and p3["cyclic_backpressure_4ring"]["axon_vc_credit"]["delivered"] == 1632
            and p3["cyclic_backpressure_4ring"]["axon_vc_credit"]["ctrl_delivered"] == 96
            and p3["cyclic_backpressure_4ring"]["axon_vc_credit"]["dropped"] == 0
            and p3["cyclic_backpressure_4ring"]["axon_vc_credit"]["credit_invariant_violations"] == 0
        ),
        "p3b_rr_eliminates_overload_and_ctrl_starvation": (
            p3["starvation_overload_160t"]["axon_vc_credit_rr"]["sparse_delivered"] == 128
            and p3["starvation_overload_160t"]["axon_vc_credit_rr"]["ctrl_delivered"] == 160
            and p3["starvation_overload_160t"]["axon_vc_credit_rr"]["max_ctrl_wait_ticks"] == 1
            and p3["starvation_full_drain_960t"]["axon_vc_credit_rr"]["max_sparse_wait_ticks"]
            < p3["starvation_full_drain_960t"]["axon_vc_credit_age"]["max_sparse_wait_ticks"]
            < p3["starvation_full_drain_960t"]["shared_fifo_no_vc"]["max_sparse_wait_ticks"]
        ),
        "p4_lineage_exact_zero_false_confirms_retract_ok": (
            p4["amplification_and_retract"]["arms"]["none_msg_id"]["false_confirm_1root_echo"] == 32
            and p4["amplification_and_retract"]["arms"]["axon_lineage_64"]["exact_match_vs_oracle"] == 32
            and p4["amplification_and_retract"]["arms"]["axon_lineage_64"]["post_retract_zombie_support"] == 0
            and p4["amplification_and_retract"]["diamond_primary_retract_test"]["fixed_single_root_surviving"] == 0
            and p4["amplification_and_retract"]["diamond_primary_retract_test"]["axon_lineage_64_surviving"] == 1
        ),
        "p4_epoch_overflow_abstains_and_poison_blocked": (
            p4["epoch_overflow_and_poison"]["naive_mod64_silent_collisions"] == 32
            and p4["epoch_overflow_and_poison"]["axon_epoch_overflow_abstains"] == 32
            and p4["epoch_overflow_and_poison"]["axon_epoch_overflow_false_claims"] == 0
            and p4["epoch_overflow_and_poison"]["shared_source_poison_axon_blocked"] == 32
        ),
        "p5_live_plastic_zero_dormant_zero_drops_zero_stale_zero_burst_wakes": (
            p5["arms"]["static_mesh"]["dormant_data_bytes"] > 0
            and p5["arms"]["static_mesh"]["stale_leaked"] == 96
            and p5["arms"]["rebuild_on_change"]["inflight_dropped"] > 0
            and p5["arms"]["rebuild_on_change"]["burst_false_wakes"] > 0
            and p5["arms"]["axon_live_plastic"]["dormant_data_bytes"] == 0
            and p5["arms"]["axon_live_plastic"]["rebuild_count"] == 0
            and p5["arms"]["axon_live_plastic"]["inflight_dropped"] == 0
            and p5["arms"]["axon_live_plastic"]["stale_leaked"] == 0
            and p5["arms"]["axon_live_plastic"]["burst_false_wakes"] == 0
            and p5["arms"]["axon_live_plastic"]["dup_graft_suppressed"] == 64
            and p5["arms"]["axon_live_plastic"]["repair_ok"] == 32
            and p5["arms"]["axon_live_plastic"]["unaffected_edges_kept"] == 32
        ),
        "p6c_regime_switch_wins_both_stable_and_thrash": (
            p6["shifting_clusters_phase128"]["axon_adaptive_regime_switch"]["total_billed_bytes"]
            < p6["shifting_clusters_phase128"]["axon_adaptive_heat2"]["total_billed_bytes"]
            and p6["shifting_clusters_phase128"]["axon_adaptive_regime_switch"]["total_billed_bytes"]
            < p6["shifting_clusters_phase128"]["static_sub_fallback"]["total_billed_bytes"]
            and p6["fast_thrash_neg_ctrl_phase8"]["axon_adaptive_regime_switch"]["total_billed_bytes"]
            < p6["fast_thrash_neg_ctrl_phase8"]["static_broadcast"]["total_billed_bytes"]
            and p6["fast_thrash_neg_ctrl_phase8"]["axon_adaptive_regime_switch"]["total_billed_bytes"]
            < p6["fast_thrash_neg_ctrl_phase8"]["axon_adaptive_1shot_lru"]["total_billed_bytes"]
            and p6["fast_thrash_neg_ctrl_phase8"]["axon_adaptive_regime_switch"]["hit_rate_bp"] >= 9000
        ),
        "p7_cold_h_child_exact_match_and_refusals": (
            all(h["exact_digest_match"] for h in p7["horizons"])
            and p7["horizons"][2]["inflight_at_checkpoint"] > 0
            and p7["horizons"][2]["nonzero_bitmaps_at_checkpoint"] > 0
            and p7["horizons"][2]["post_restore_dup_caught"] is True
            and p7["refusal_controls"]["byte_flip_refused"] is True
            and p7["refusal_controls"]["truncated_refused"] is True
            and p7["refusal_controls"]["mother_tamper_refused"] is True
        ),
    }
    return {
        "checks": checks,
        "passed": sum(1 for v in checks.values() if v),
        "total": len(checks),
        "mismatches": sum(1 for v in checks.values() if not v),
    }


def main():
    out_dir = pathlib.Path(sys.argv[1]) if len(sys.argv) >= 2 else pathlib.Path(r"C:\orraea-odin-target\axon\a001")
    out_dir.mkdir(parents=True, exist_ok=True)

    r1 = run_all_once(out_dir / "cold_h_run1")
    r2 = run_all_once(out_dir / "cold_h_run2")
    j1 = json.dumps(r1, indent=2, sort_keys=True) + "\n"
    j2 = json.dumps(r2, indent=2, sort_keys=True) + "\n"
    s1 = hashlib.sha256(j1.encode("utf-8")).hexdigest()
    s2 = hashlib.sha256(j2.encode("utf-8")).hexdigest()
    assert j1 == j2 and s1 == s2, f"DUAL-PASS DETERMINISM MISMATCH: {s1} vs {s2}"

    rec_path = out_dir / "AXON-A001-RECEIPT.json"
    rec_path.write_text(j1, encoding="utf-8")

    ver = verify_receipt(r1)
    ver["dual_pass_byte_identical"] = True
    ver["receipt_sha256"] = s1
    ver["receipt_bytes"] = len(j1.encode("utf-8"))
    ver_path = out_dir / "AXON-A001-ORACLE-VERIFY.json"
    ver_path.write_text(json.dumps(ver, indent=2) + "\n", encoding="utf-8")

    print(json.dumps({
        "receipt_sha256": s1,
        "receipt_bytes": len(j1.encode("utf-8")),
        "oracle_passed": ver["passed"],
        "oracle_total": ver["total"],
        "mismatches": ver["mismatches"],
        "hygiene": r1["hygiene"],
        "p6_phase128": r1["p6_routing"]["shifting_clusters_phase128"],
        "p6_phase8": r1["p6_routing"]["fast_thrash_neg_ctrl_phase8"],
    }, indent=2))
    if ver["mismatches"] != 0:
        print("FAILED_CHECKS:", [k for k, v in ver["checks"].items() if not v])
        sys.exit(1)


if __name__ == "__main__":
    main()
