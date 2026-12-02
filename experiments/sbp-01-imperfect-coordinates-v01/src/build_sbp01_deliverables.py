"""Build SBP-01 master MECHANISM-REGISTRY.json, RESULTS.json, and REPRODUCTION-RECEIPTS.json."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

import json
from typing import Any

from sbp01_common import (
    ROOT_DIR,
    configure_cpu_runtime,
    sha256_file,
    utc_now_iso,
    write_json_compact,
)


def main() -> int:
    rt = configure_cpu_runtime(num_threads=2)
    pycache_dirs = [str(p) for p in ROOT_DIR.rglob("__pycache__")]
    assert len(pycache_dirs) == 0, f"Found unexpected __pycache__: {pycache_dirs}"

    exp_a = json.loads((ROOT_DIR / "data" / "exp_a_results.json").read_text(encoding="utf-8"))
    exp_b = json.loads((ROOT_DIR / "data" / "exp_b_results.json").read_text(encoding="utf-8"))
    exp_c = json.loads((ROOT_DIR / "data" / "exp_c_results.json").read_text(encoding="utf-8"))
    exp_d = json.loads((ROOT_DIR / "data" / "exp_d_results.json").read_text(encoding="utf-8"))
    exp_e = json.loads((ROOT_DIR / "data" / "exp_e_results.json").read_text(encoding="utf-8"))

    mechanisms = [
        {"id": "S1_B_coherence_only", "stage": "admission", "evidence": exp_b["results"]["4_coherence_gated_only"], "disposition": "REJECTED_COHERENT_DISTRACTOR_AND_ORTHOGONAL_COLLAPSE"},
        {"id": "S1_B_multifeature_analytic", "stage": "admission", "evidence": exp_b["results"]["7_multifeature_analytic"], "disposition": "VALIDATED_DETERMINISTIC_ADMISSION"},
        {"id": "S1_B_hybrid_learned_provenance", "stage": "admission", "evidence": exp_b["results"]["9_hybrid_learned_plus_provenance"], "disposition": "VALIDATED_LEARNED_ADMISSION"},
        {"id": "S1_C_dense_tensor_binding", "stage": "addressing", "fixed6": exp_c["fixed_capacity_max6_on_14addrs"]["4_dense_tensor_binding"], "expand24": exp_c["expandable_capacity_max24"]["4_dense_tensor_binding"]["DEV_STANDARD"], "disposition": "SUPERIOR_UNDER_SEVERE_CAPACITY_STARVATION"},
        {"id": "S1_C_sbp00_static_slots", "stage": "addressing", "expand24": exp_c["expandable_capacity_max24"]["5_sbp00_collision_guarded_slots"]["DEV_STANDARD"], "disposition": "REJECTED_NOISE_FALSE_SPLITTING"},
        {"id": "S1_C_hybrid_det_learned_addr", "stage": "addressing", "expand24": exp_c["expandable_capacity_max24"]["8_hybrid_det_learned_addressing"], "fixed6": exp_c["fixed_capacity_max6_on_14addrs"]["8_hybrid_det_learned_addressing"], "disposition": "VALIDATED_EXPANDABLE_ADDRESSING"},
        {"id": "S1_D_addr_bounded_fixed", "stage": "revision", "overall": exp_d["overall_10_mechanisms"]["7_addr_conditioned_bounded_fixed"], "rule_change": exp_d["by_regime_cumulative_acc"]["7_addr_conditioned_bounded_fixed"]["13_rule_change"], "disposition": "VALIDATED_STATIONARY_AND_CONFLICT_REVISION"},
        {"id": "S1_D_learned_full_plastic", "stage": "revision", "overall": exp_d["overall_10_mechanisms"]["10_learned_full_plastic"], "rule_change": exp_d["by_regime_cumulative_acc"]["10_learned_full_plastic"]["13_rule_change"], "stale": exp_d["by_regime_cumulative_acc"]["10_learned_full_plastic"]["09_stale_obs"], "disposition": "VALIDATED_RULE_SHIFT_WITH_CORRUPTION_SENSITIVITY"},
        {"id": "S1_E_p5_cosine_defer_alias_bridge", "stage": "integrated", "summary_3seed": exp_e["summary_3seed"]["P5_CosineDefer_LearnedAliasBridge"], "disposition": "LEADING_PARETO_CANDIDATE"},
        {"id": "S1_E_p4_integrated_hybrid", "stage": "integrated", "summary_3seed": exp_e["summary_3seed"]["P4_Integrated_Hybrid"], "disposition": "HIGHEST_MEAN_ACCURACY_CANDIDATE"},
    ]

    reg_sha = write_json_compact(ROOT_DIR / "MECHANISM-REGISTRY.json", {"campaign": "sbp-01-imperfect-coordinates-v01", "generated_utc": utc_now_iso(), "mechanisms": mechanisms})

    results = {
        "campaign": "sbp-01-imperfect-coordinates-v01",
        "generated_utc": utc_now_iso(),
        "isolation": {
            "cpu_only": True,
            "cuda_available": rt["cuda_available"],
            "priority_class_hex": rt["priority_class_hex"],
            "torch_num_threads": rt["torch_num_threads"],
            "rss_mib": rt["rss_mib"],
            "claudia_gf_contact": False,
            "pycache_count": len(pycache_dirs),
            "canonical_overlaps": {"exp_a": exp_a["canonical_overlap"], "exp_c": exp_c["canonical_overlap"], "exp_d": exp_d["canonical_overlap"]},
        },
        "exp_a_highlights": exp_a,
        "exp_b_highlights": exp_b["results"],
        "exp_c_highlights": {
            "learned_scorer_params": exp_c["learned_scorer_params"],
            "dev_standard": exp_c["expandable_capacity_max24"],
            "fixed_capacity_max6": exp_c["fixed_capacity_max6_on_14addrs"],
        },
        "exp_d_highlights": {
            "overall_10_mechanisms": exp_d["overall_10_mechanisms"],
            "key_regimes": {m: exp_d["by_regime_cumulative_acc"][m] for m in ["3_global_decay", "6_local_subtractive_replace", "7_addr_conditioned_bounded_fixed", "9_learned_admit_revision", "10_learned_full_plastic"]},
        },
        "exp_e_highlights": exp_e["summary_3seed"],
    }
    res_sha = write_json_compact(ROOT_DIR / "RESULTS.json", results)

    digests: dict[str, Any] = {}
    for p in sorted(ROOT_DIR.rglob("*")):
        if p.is_file() and p.name != "REPRODUCTION-RECEIPTS.json":
            rel = str(p.relative_to(ROOT_DIR)).replace("\\", "/")
            digests[rel] = {"bytes": p.stat().st_size, "sha256": sha256_file(p)}

    rec_sha = write_json_compact(
        ROOT_DIR / "REPRODUCTION-RECEIPTS.json",
        {
            "campaign": "sbp-01-imperfect-coordinates-v01",
            "generated_utc": utc_now_iso(),
            "runtime_verified": rt,
            "pycache_directories_found": pycache_dirs,
            "registry_sha256": reg_sha,
            "results_sha256": res_sha,
            "artifact_digests": digests,
        },
    )
    print(f"SBP01_DELIVERABLES_OK reg={reg_sha[:12]} res={res_sha[:12]} rec={rec_sha[:12]} files={len(digests)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
