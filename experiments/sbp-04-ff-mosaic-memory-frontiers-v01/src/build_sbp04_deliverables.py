"""Compile MECHANISM-REGISTRY.json, PARETO-CANDIDATES.json, RESULTS.json, and REPRODUCTION-RECEIPTS.json for SBP-04."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

import json
import pathlib
from typing import Any

from sbp04_common import (
    ROOT_DIR,
    RunTimer,
    configure_cpu_runtime,
    log_resource,
    sha256_file,
    utc_now_iso,
    verify_parent_anchors,
    write_json_compact,
)


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)

    pycaches = [str(p) for p in ROOT_DIR.rglob("__pycache__")]
    assert not pycaches, f"__pycache__ found: {pycaches}"

    s0 = json.loads((ROOT_DIR / "INSTRUMENT-ISOLATION-RECEIPTS.json").read_text(encoding="utf-8"))
    sa = json.loads((ROOT_DIR / "data" / "stage_a_content.json").read_text(encoding="utf-8"))
    sb = json.loads((ROOT_DIR / "data" / "stage_b_authority.json").read_text(encoding="utf-8"))
    sc = json.loads((ROOT_DIR / "data" / "stage_c_migration.json").read_text(encoding="utf-8"))
    sd = json.loads((ROOT_DIR / "data" / "stage_d_anchors.json").read_text(encoding="utf-8"))

    p_before = s0["parent_anchors_sha256"]
    p_after = verify_parent_anchors()
    assert p_before == p_after, "Parent campaign files changed!"

    reg = {
        "campaign": "sbp-04-ff-mosaic-memory-frontiers-v01",
        "mechanisms": [
            {"id": "A1_sparse_LRU", "stage": "A", "bytes_K20": "976-3280B", "role": "Content LRU"},
            {"id": "A2_sparse_LFU", "stage": "A", "bytes_K20": "976-3280B", "role": "Content LFU (Zipf)"},
            {"id": "A3_dense_delta_fp32", "stage": "A", "bytes_K20": "1424B", "role": "Dense incremental delta"},
            {"id": "A4_dense_int8_lowrank", "stage": "A", "bytes_K20": "800B", "role": "Low-rank int8 dense (1024B winner)"},
            {"id": "A5_dense_dual_solver", "stage": "A", "bytes_K20": "2704B pers / 6800B peak", "role": "Regularized dual solver"},
            {"id": "A6_hybrid_25_75", "stage": "A", "bytes_K20": "944-4304B", "role": "Fixed 25% cache + dense"},
            {"id": "B5_group_OR_summary", "stage": "B", "bytes_N128_025": "12B", "role": "Monotone grouped OR invalidation"},
            {"id": "B6_monotone_bloom", "stage": "B", "bytes_N128_025": "12B+seeds", "role": "Monotone Bloom invalidation"},
            {"id": "M3_version_write_through", "stage": "C", "bytes": "616B", "role": "Required S2 strong write-through comparator"},
            {"id": "M6_full_contract_migration", "stage": "C", "bytes": "652B", "role": "Full epoch+ver+qual+fence contract migration"},
            {"id": "D4_int8_quantized_anchors_2048B", "stage": "D", "bytes": "2048B", "role": "Quantized int8 selective public anchors"},
            {"id": "D5_lowrank4_proj_anchors_1920B", "stage": "D", "bytes": "1920B", "role": "Rank-4 projected anchors (negative drift)"},
        ],
    }
    sha_reg = write_json_compact(ROOT_DIR / "MECHANISM-REGISTRY.json", reg)

    pareto = {
        "campaign": "sbp-04-ff-mosaic-memory-frontiers-v01",
        "stage_a_all_in": {
            "W1_1024B_best": {"arm": "A4_dense_int8_lowrank", "acc": sa["workloads"]["W1_uniform"]["1024"]["A4_dense_int8_lowrank"]["cat_acc"]["mean"]},
            "W1_2048B_best": {"arm": "A6_hybrid_25_75", "acc": sa["workloads"]["W1_uniform"]["2048"]["A6_hybrid_25_75"]["cat_acc"]["mean"]},
            "W1_4096B_best": {"arm": "A1_sparse_LRU", "acc": sa["workloads"]["W1_uniform"]["4096"]["A1_sparse_LRU"]["cat_acc"]["mean"]},
            "W2_4096B_dual": sa["workloads"]["W2_zipf_hot_k28"]["4096"]["A5_dense_dual_solver"]["cat_acc"]["mean"],
            "W2_4096B_hyb50": sa["workloads"]["W2_zipf_hot_k28"]["4096"]["A7_hybrid_50_50"]["cat_acc"]["mean"],
        },
        "stage_b_authority": {
            "p_star_n8_b2": sb["B1_B2_B3_math"]["B2_N8_b2_m4"]["p_star_exact"],
            "noisy_id_s024_stale": sb["noisy_identity_sensitivity"][-1]["stale_return_on_queries"],
        },
        "stage_c_migration": {
            "M3_lossy": sc["overall"]["M3_version_write_through"]["lossy_corrupt_rate"]["mean"],
            "M6_stale": sc["overall"]["M6_full_contract_migration"]["stale_any_rate"]["mean"],
            "M6_lossy": sc["overall"]["M6_full_contract_migration"]["lossy_corrupt_rate"]["mean"],
            "M6_wrong_id": sc["overall"]["M6_full_contract_migration"]["wrong_id_rate"]["mean"],
        },
        "stage_d_anchor": {
            "D0_prot": sd["pilot"]["arms"]["D0_no_anchor_plus2slots"]["prot_drift_keys0_1"]["mean"],
            "D4_q8_prot": sd["pilot"]["arms"]["D4_int8_quantized_anchors_2048B"]["prot_drift_keys0_1"]["mean"],
            "D5_lr4_prot": sd["pilot"]["arms"]["D5_lowrank4_proj_anchors_1920B"]["prot_drift_keys0_1"]["mean"],
        },
    }
    sha_par = write_json_compact(ROOT_DIR / "PARETO-CANDIDATES.json", pareto)

    results = {
        "campaign": "sbp-04-ff-mosaic-memory-frontiers-v01",
        "disposition": "INDEPENDENT_EXPLORATORY_RESEARCH",
        "qualification": "HOLD",
        "generated_at_utc": utc_now_iso(),
        "runtime": rt,
        "parent_anchors_verified": len(p_after),
        "stage_0": "PASS_REAL_ARM_REVERSAL_AND_ORACLE_GUARDS",
        "stage_a_summary": pareto["stage_a_all_in"],
        "stage_b_summary": pareto["stage_b_authority"],
        "stage_c_summary": pareto["stage_c_migration"],
        "stage_d_summary": pareto["stage_d_anchor"],
        "hypothesis_dispositions": {
            "M1_representational_complementarity": "SUPPORTED_ALL_IN_FRONTIER_REGIME_INDEXED",
            "M2_conservative_authority_compression": "SUPPORTED_BELOW_P_STAR_AND_CLUSTERED_ZERO_STALE_CLEAN_ID",
            "M3_migration_integrity": "SUPPORTED_M6_652B_CLOSES_M3_LOSSY_FLUSH_GAP",
            "M4_economical_anchoring": "PARTIAL_INT8_SUCCEEDS_AT_CONTENT_COST_LOWRANK_FAILS",
            "M5_adaptive_allocation": "RESERVED_UNEXECUTED",
        },
    }
    sha_res = write_json_compact(ROOT_DIR / "RESULTS.json", results)

    file_hashes = {}
    json_dirs: dict[str, int] = {}
    for p in sorted(ROOT_DIR.rglob("*")):
        if p.is_file() and p.name != "REPRODUCTION-RECEIPTS.json":
            rel = str(p.relative_to(ROOT_DIR)).replace("\\", "/")
            sz = p.stat().st_size
            assert not (p.suffix == ".json" and sz > 2_000_000), f"Oversize JSON: {rel}"
            file_hashes[rel] = {"bytes": sz, "sha256": sha256_file(p)}
            if rel.endswith(".json"):
                par = str(pathlib.Path(rel).parent)
                json_dirs[par] = json_dirs.get(par, 0) + 1
                assert json_dirs[par] <= 40, f"Too many JSONs in {par}"

    receipts = {
        "campaign": "sbp-04-ff-mosaic-memory-frontiers-v01",
        "generated_at_utc": utc_now_iso(),
        "parent_anchors_sha256": p_after,
        "pycache_count": 0,
        "file_count": len(file_hashes),
        "files": file_hashes,
    }
    sha_rcp = write_json_compact(ROOT_DIR / "REPRODUCTION-RECEIPTS.json", receipts)

    wall = timer.elapsed()
    log_resource("build_sbp04_deliverables", wall, {"results_sha256": sha_res, "receipts_sha256": sha_rcp, "file_count": len(file_hashes)})
    print(f"SBP04_DELIVERABLES_OK files={len(file_hashes)} res_sha={sha_res[:12]} rcp_sha={sha_rcp[:12]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
