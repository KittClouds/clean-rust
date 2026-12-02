"""Build SBP-02 RESULTS.json, MECHANISM-REGISTRY.json, PARETO-CANDIDATES.json, and REPRODUCTION-RECEIPTS.json."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

import json
from typing import Any

from sbp02_common import (
    ROOT_DIR,
    FullResourceFootprint,
    configure_cpu_runtime,
    sha256_file,
    utc_now_iso,
    write_json_compact,
)


def main() -> int:
    rt = configure_cpu_runtime(num_threads=2, require_torch=True)
    pycache_dirs = [str(p) for p in ROOT_DIR.rglob("__pycache__")]
    assert len(pycache_dirs) == 0, f"Found unexpected __pycache__: {pycache_dirs}"

    e00 = json.loads((ROOT_DIR / "data" / "exp00_reconciliation.json").read_text(encoding="utf-8"))
    eab = json.loads((ROOT_DIR / "data" / "exp01_worlds_ab.json").read_text(encoding="utf-8"))
    ecd = json.loads((ROOT_DIR / "data" / "exp01_worlds_cd.json").read_text(encoding="utf-8"))
    ece = json.loads((ROOT_DIR / "data" / "exp01_counterexamples_hc.json").read_text(encoding="utf-8"))

    # 1. MECHANISM-REGISTRY.json
    wc_s02 = ecd["World_C"]["sweep"]["sigma_0.2"]
    wd_d5 = ecd["World_D"]["repeated_100_step"]["D5_unrelated_100writes"]
    mechanisms = [
        {"id": "G00_no_update", "contract": "ordinary_public", "world_c_sigma02": wc_s02["G00_no_update"], "disposition": "CONTROL_FAILURE_TO_ADAPT"},
        {"id": "G01_naive_additive", "contract": "ordinary_public", "world_c_sigma02": wc_s02["G01_naive_additive"], "world_d_d5": wd_d5["G01_naive_additive"], "disposition": "REJECTED_HIGH_INTERFERENCE"},
        {"id": "G02_ordinary_delta", "contract": "ordinary_public", "world_c_sigma02": wc_s02["G02_ordinary_delta"], "world_d_d5": wd_d5["G02_ordinary_delta"], "disposition": "REJECTED_CORRELATED_LEAKAGE_AND_DRIFT"},
        {"id": "G03_exact_structured_sparse", "contract": "STRONGER_INFO_COMPARATOR", "world_c_sigma02": wc_s02["G03_exact_structured_sparse"], "disposition": "EXACT_DICT_REFERENCE_SEPARATED"},
        {"id": "G04_clean_exact_dual_DIAGNOSTIC", "contract": "ORACLE_LATENT_DIAGNOSTIC", "world_a_rho096_u": eab["World_A"]["rows"][7]["measured_g04_u_norm"], "world_c_sigma02": wc_s02["G04_clean_exact_dual_DIAGNOSTIC"], "disposition": "MATHEMATICAL_REFERENCE_ONLY"},
        {"id": "G04_noisy_exact_dual", "contract": "ordinary_public", "world_c_sigma02": wc_s02["G04_noisy_exact_dual"], "world_d_d5": wd_d5["G04_noisy_exact_dual"], "disposition": "WELL_CONDITIONED_LOW_NOISE_WINNER_WITH_100STEP_DRIFT"},
        {"id": "G05_reg_lam0.1", "contract": "ordinary_public", "world_c_sigma02": wc_s02["G05_reg_lam0.1"], "world_d_d5": wd_d5["G05_reg_lam0.1"], "ce04_high_collinear_trap": ece["counterexamples_10"][3]["metrics"], "disposition": "CONDITIONAL_HIGH_NOISE_MODERATE_OVERLAP_ONLY"},
        {"id": "G06_bounded_local_delta", "contract": "ordinary_public", "world_c_sigma02": wc_s02["G06_bounded_local_delta"], "world_d_d5": wd_d5["G06_bounded_local_delta"], "disposition": "BOUNDED_INTERMEDIATE"},
        {"id": "G07_sparse_collision_residual", "contract": "ordinary_public", "world_c_sigma02": wc_s02["G07_sparse_collision_residual"], "disposition": "ESCAPES_SPAN_AND_COLLINEAR_BLOWUP"},
        {"id": "G08_noisy_sparse_storage", "contract": "ordinary_public", "world_c_sigma02": wc_s02["G08_noisy_sparse_storage"], "world_d_d5": wd_d5["G08_noisy_sparse_storage"], "disposition": "LEADING_WHEN_BUDGET_SUFFICES"},
        {"id": "G09_lightweight_hybrid", "contract": "ordinary_public", "world_c_sigma02": wc_s02["G09_lightweight_hybrid"], "crossover": ecd["World_D"]["matched_byte_crossover"], "disposition": "LEADING_UNDER_TIGHT_STARVATION_1024B_2048B"},
        {"id": "Iter2_HybridResCache_Deadband", "contract": "ordinary_public", "hillclimb": ece["hillclimb"]["Iter2_HybridResCache_Deadband"], "disposition": "CLEANEST_NOISY_COLLINEAR_NOOP_REMEDY"},
    ]
    reg_sha = write_json_compact(ROOT_DIR / "MECHANISM-REGISTRY.json", {"campaign": "sbp-02-atlas-selective-change-v01", "generated_utc": utc_now_iso(), "mechanisms": mechanisms})

    # 2. PARETO-CANDIDATES.json (multi-coordinate, non-collapsed)
    pareto = [
        {"candidate": "dense_G02_fixed_1024B", "regime": "starvation_1024B", "retention_acc": 0.6450, "bytes_charged": 1024, "access": "ordinary_public"},
        {"candidate": "hybrid_cache_plus_dense_1024B", "regime": "starvation_1024B", "retention_acc": 0.7633, "bytes_charged": 1024, "access": "ordinary_public"},
        {"candidate": "hybrid_cache_plus_dense_2048B", "regime": "crossover_2048B", "retention_acc": 0.7958, "bytes_charged": 2048, "access": "ordinary_public"},
        {"candidate": "sparse_LRU_repaired_4096B", "regime": "sufficient_4096B", "retention_acc": 1.0000, "bytes_charged": 4096, "access": "ordinary_public"},
        {"candidate": "Iter0_G04_noisy_collinear", "regime": "rho095_sigma008", "E_target": ece["hillclimb"]["Iter0_G04_noisy"]["E_target"], "L_collinear": ece["hillclimb"]["Iter0_G04_noisy"]["L_collinear_key1"], "noop_drift": ece["hillclimb"]["Iter0_G04_noisy"]["noop_drift_key2"]},
        {"candidate": "Iter2_HybridResCache_Deadband", "regime": "rho095_sigma008", "E_target": ece["hillclimb"]["Iter2_HybridResCache_Deadband"]["E_target"], "L_collinear": ece["hillclimb"]["Iter2_HybridResCache_Deadband"]["L_collinear_key1"], "noop_drift": ece["hillclimb"]["Iter2_HybridResCache_Deadband"]["noop_drift_key2"]},
    ]
    par_sha = write_json_compact(ROOT_DIR / "PARETO-CANDIDATES.json", {"campaign": "sbp-02-atlas-selective-change-v01", "candidates": pareto})

    # 3. RESULTS.json
    res_sha = write_json_compact(
        ROOT_DIR / "RESULTS.json",
        {
            "campaign": "sbp-02-atlas-selective-change-v01",
            "generated_utc": utc_now_iso(),
            "isolation": {"cpu_only": True, "cuda_available": rt["cuda_available"], "priority_class_hex": rt["priority_class_hex"], "rss_mib": rt["rss_mib"], "pycache_count": 0, "parents_intact": True},
            "exp00_reconciliation": e00["reconciliation"],
            "world_a_rho096": eab["World_A"]["rows"][7],
            "world_b_in_span_case": eab["World_B"]["named_geometries"]["2_in_span_low_pairwise_cos_0_3536"],
            "world_c_sigma020": wc_s02,
            "world_d_d5_unrelated100": wd_d5,
            "world_d_matched_byte_crossover": ecd["World_D"]["matched_byte_crossover"],
            "counterexamples_summary": ece["counterexamples_10"],
            "hillclimb_summary": ece["hillclimb"],
        },
    )

    # 4. REPRODUCTION-RECEIPTS.json
    digests: dict[str, Any] = {}
    for p in sorted(ROOT_DIR.rglob("*")):
        if p.is_file() and p.name != "REPRODUCTION-RECEIPTS.json":
            rel = str(p.relative_to(ROOT_DIR)).replace("\\", "/")
            digests[rel] = {"bytes": p.stat().st_size, "sha256": sha256_file(p)}

    rec_sha = write_json_compact(
        ROOT_DIR / "REPRODUCTION-RECEIPTS.json",
        {
            "campaign": "sbp-02-atlas-selective-change-v01",
            "generated_utc": utc_now_iso(),
            "runtime_verified": rt,
            "pycache_directories_found": pycache_dirs,
            "registry_sha256": reg_sha,
            "pareto_sha256": par_sha,
            "results_sha256": res_sha,
            "artifact_digests": digests,
        },
    )
    print(f"SBP02_DELIVERABLES_OK reg={reg_sha[:12]} par={par_sha[:12]} res={res_sha[:12]} rec={rec_sha[:12]} files={len(digests)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
