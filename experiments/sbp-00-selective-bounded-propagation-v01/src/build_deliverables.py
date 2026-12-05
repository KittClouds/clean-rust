"""Build master RESULTS.json, MECHANISM-REGISTRY.json, and REPRODUCTION-RECEIPTS.json from verified runs."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

import json
import pathlib
from typing import Any

from sbp_common import (
    ROOT_DIR,
    configure_cpu_runtime,
    sha256_file,
    utc_now_iso,
    write_json_compact,
)


def main() -> int:
    rt = configure_cpu_runtime(num_threads=2)

    # Audit zero __pycache__ anywhere under ROOT_DIR
    pycache_dirs = [str(p) for p in ROOT_DIR.rglob("__pycache__")]
    assert len(pycache_dirs) == 0, f"Found unexpected __pycache__: {pycache_dirs}"

    exp_a = json.loads((ROOT_DIR / "data" / "exp_a_results.json").read_text(encoding="utf-8"))
    exp_b = json.loads((ROOT_DIR / "data" / "exp_b_results.json").read_text(encoding="utf-8"))
    exp_c = json.loads((ROOT_DIR / "data" / "exp_c_results.json").read_text(encoding="utf-8"))
    exp_d = json.loads((ROOT_DIR / "data" / "exp_d_results.json").read_text(encoding="utf-8"))
    exp_e = json.loads((ROOT_DIR / "data" / "exp_e_results.json").read_text(encoding="utf-8"))

    # 1. MECHANISM-REGISTRY.json
    mechanisms = [
        {
            "id": "M01_uniform_mean",
            "family": "unselective_normalized",
            "bounded": True,
            "selective": False,
            "verified_evidence": {
                "a1_n1024_acc": exp_a["A1_distractor_accumulation"]["operators"]["uniform_mean"][-1]["acc"],
                "a1_n1024_cosine": exp_a["A1_distractor_accumulation"]["operators"]["uniform_mean"][-1]["signal_cosine"],
                "b_learned_pair1_high_dens": exp_b["learned_neural_operators"]["mean_learned_mp"]["PAIR1_V24_HIGH_DENS"],
                "b_learned_pair2_v96": exp_b["learned_neural_operators"]["mean_learned_mp"]["PAIR2_LOW_DENS_V96"],
            },
            "disposition": "REJECTED_DILUTION_COLLAPSE",
        },
        {
            "id": "M02_unbounded_sum",
            "family": "unselective_unbounded",
            "bounded": False,
            "selective": False,
            "verified_evidence": {
                "a1_n1024_acc": exp_a["A1_distractor_accumulation"]["operators"]["unbounded_sum"][-1]["acc"],
                "a1_n1024_norm": exp_a["A1_distractor_accumulation"]["operators"]["unbounded_sum"][-1]["mean_norm"],
                "b_learned_density": exp_b["learned_neural_operators"]["sum_learned_mp"]["DEV_DENSITY"],
                "b_learned_depth18": exp_b["learned_neural_operators"]["sum_learned_mp"]["DEV_DEPTH_18"],
                "d1_sel0_bnd0_density": exp_d["D1_2x2_factorial"]["Sel=0_Bnd=0"]["graph_density"],
            },
            "disposition": "REJECTED_NORM_EXPLOSION_AND_DEPTH_DRIFT",
        },
        {
            "id": "M03_softmax_attention",
            "family": "soft_normalized",
            "bounded": True,
            "selective": False,
            "verified_evidence": {
                "a1_tau1_n1024_acc": exp_a["A1_distractor_accumulation"]["operators"]["softmax_tau1_0"][-1]["acc"],
                "a1_tau02_n1024_norm": exp_a["A1_distractor_accumulation"]["operators"]["softmax_tau0_2"][-1]["mean_norm"],
                "a3_tau1_eval_acc": exp_a["A3_normalization_compression"]["operators"]["7_softmax_tau1_0"]["eval_acc"],
                "a3_tau015_eval_acc": exp_a["A3_normalization_compression"]["operators"]["8_softmax_tau0_15"]["eval_acc"],
            },
            "disposition": "BOUNDARY_VULNERABLE_TAIL_LEAKAGE",
        },
        {
            "id": "M04_layernorm_residual",
            "family": "variance_normalized",
            "bounded": True,
            "selective": False,
            "verified_evidence": {
                "a3_eval_acc": exp_a["A3_normalization_compression"]["operators"]["4_layernorm_mean"]["eval_acc"],
                "b_learned_dev_in": exp_b["learned_neural_operators"]["residual_layernorm_mp"]["DEV_IN"],
                "b_learned_density": exp_b["learned_neural_operators"]["residual_layernorm_mp"]["DEV_DENSITY"],
            },
            "disposition": "REJECTED_NUISANCE_AMPLIFICATION",
        },
        {
            "id": "M05_variance_pca_svd",
            "family": "variance_compression",
            "bounded": True,
            "selective": False,
            "verified_evidence": {
                "a3_rank16_r2": exp_a["A3_normalization_compression"]["fas_r2_vs_decision_margin"][2]["reconstruction_r2"],
                "a3_rank16_margin": exp_a["A3_normalization_compression"]["fas_r2_vs_decision_margin"][2]["decision_margin"],
                "a3_rank16_acc": exp_a["A3_normalization_compression"]["fas_r2_vs_decision_margin"][2]["acc"],
            },
            "disposition": "DEMONSTRATES_R2_VS_OBSERVER_MARGIN_DECOUPLING",
        },
        {
            "id": "M06_static_threshold_gate",
            "family": "selective_static_threshold",
            "bounded": True,
            "selective": True,
            "verified_evidence": {
                "a1_n1024_acc": exp_a["A1_distractor_accumulation"]["operators"]["selective_bounded_static_gate"][-1]["acc"],
                "d3_adv01_acc": exp_d["D3_adversarial_suite"]["candidate_matrix"]["Iter1_StaticGate_FixedRank"]["Adv01_DistractorFlood_N1024"],
                "d3_adv02_weak_acc": exp_d["D3_adversarial_suite"]["candidate_matrix"]["Iter1_StaticGate_FixedRank"]["Adv02_WeakCoherentEvidence"],
            },
            "disposition": "SUPERSEDED_BY_ADAPTIVE_COHERENCE_GATE",
        },
        {
            "id": "M07_sbp_learned_dual_bounded_graph",
            "family": "selective_bounded_relational",
            "bounded": True,
            "selective": True,
            "params": exp_b["learned_neural_operators"]["sbp_learned_dual_bounded"]["params"],
            "verified_evidence": exp_b["learned_neural_operators"]["sbp_learned_dual_bounded"],
            "disposition": "CANDIDATE_VALIDATED_GRAPH_SUBSTRATE",
        },
        {
            "id": "M08_sbp_iter4_coherent_dual_slot",
            "family": "selective_bounded_hybrid",
            "bounded": True,
            "selective": True,
            "verified_evidence": {
                "d1_sel1_bnd1": exp_d["D1_2x2_factorial"]["Sel=1_Bnd=1"],
                "d3_adversarial_11": exp_d["D3_adversarial_suite"]["candidate_matrix"]["Iter4_CoherentSelectiveBounded_DualSlot"],
                "c2_colliding_roles": exp_c["C2_selective_revision"]["colliding_roles_K12"]["6_selective_gated_residual_slot"],
            },
            "disposition": "LEADING_SBP_MECHANISM_WITH_EXPLICIT_EXTREME_VALUE_FLOOR",
        },
        {
            "id": "M09_selective_bounded_covariance",
            "family": "selective_bounded_associative",
            "bounded": True,
            "selective": True,
            "verified_evidence": exp_e["variants"]["4_selective_bounded_cov"],
            "capacity_boundary": exp_e["capacity_boundary_K48_in_R32"],
            "disposition": "VALIDATED_WITH_FIXED_RANK_K_LT_D_BOUNDARY",
        },
    ]

    reg_path = ROOT_DIR / "MECHANISM-REGISTRY.json"
    reg_sha = write_json_compact(
        reg_path,
        {"campaign": "sbp-00-selective-bounded-propagation-v01", "generated_utc": utc_now_iso(), "mechanisms": mechanisms},
    )

    # 2. RESULTS.json (compact executive empirical summary)
    results_summary = {
        "campaign": "sbp-00-selective-bounded-propagation-v01",
        "generated_utc": utc_now_iso(),
        "isolation": {
            "cpu_only": True,
            "cuda_available": rt["cuda_available"],
            "torch_num_threads": rt["torch_num_threads"],
            "claudia_gf_contact": False,
            "train_eval_overlap_exp_b": exp_b["train_eval_canonical_overlap"],
            "pycache_count": len(pycache_dirs),
        },
        "expedition_a_highlights": {
            "A1_N1024_uniform_mean": exp_a["A1_distractor_accumulation"]["operators"]["uniform_mean"][-1],
            "A1_N1024_static_gate": exp_a["A1_distractor_accumulation"]["operators"]["selective_bounded_static_gate"][-1],
            "A1_N1024_adaptive_topk_sat": exp_a["A1_distractor_accumulation"]["operators"]["selective_bounded_adaptive_topk_sat"][-1],
            "A3_FAS_rank16": exp_a["A3_normalization_compression"]["fas_r2_vs_decision_margin"][2],
            "A3_op11_selective_bounded": exp_a["A3_normalization_compression"]["operators"]["11_selective_bounded_evidence"],
            "A4_anti_shortcut": exp_a["A4_anti_shortcut"],
        },
        "expedition_b_highlights": {
            "learned_neural_operators": exp_b["learned_neural_operators"],
            "algebraic_dev_in": {k: v["acc"] for k, v in exp_b["algebraic_9_operators"]["DEV_IN"].items()},
        },
        "expedition_c_highlights": {
            "C1_K32_ortho_vs_nonortho_rho050": {
                "ortho_K32": exp_c["C1_binding_interference"]["regimes"]["ortho_distinct"][-2],
                "ortho_K40": exp_c["C1_binding_interference"]["regimes"]["ortho_distinct"][-1],
                "nonortho_rho050_K32": exp_c["C1_binding_interference"]["regimes"]["nonortho_rho0_50"][-2],
                "shared_filler_K32": exp_c["C1_binding_interference"]["regimes"]["shared_filler_mixed_overlap"][-2],
            },
            "C2_colliding_roles_K12": exp_c["C2_selective_revision"]["colliding_roles_K12"],
            "C3_capacity_collapse": exp_c["C3_capacity_collapse"]["scaling_curve"],
        },
        "expedition_d_highlights": {
            "D1_2x2_factorial": exp_d["D1_2x2_factorial"],
            "D2_ablations": exp_d["D2_ablations"],
            "D3_candidate_matrix": exp_d["D3_adversarial_suite"]["candidate_matrix"],
            "D3_counterexample_count": len(exp_d["D3_adversarial_suite"]["counterexamples"]),
        },
        "expedition_e_highlights": {
            "variants": exp_e["variants"],
            "capacity_boundary_K48_in_R32": exp_e["capacity_boundary_K48_in_R32"],
        },
    }
    res_path = ROOT_DIR / "RESULTS.json"
    res_sha = write_json_compact(res_path, results_summary)

    # 3. REPRODUCTION-RECEIPTS.json
    file_hashes: dict[str, dict[str, Any]] = {}
    for sub in sorted(ROOT_DIR.rglob("*")):
        if sub.is_file() and sub.name != "REPRODUCTION-RECEIPTS.json":
            rel = str(sub.relative_to(ROOT_DIR)).replace("\\", "/")
            file_hashes[rel] = {
                "bytes": sub.stat().st_size,
                "sha256": sha256_file(sub),
            }

    receipts = {
        "campaign": "sbp-00-selective-bounded-propagation-v01",
        "generated_utc": utc_now_iso(),
        "runtime_verified": rt,
        "pycache_directories_found": pycache_dirs,
        "commands_executed": [
            "python -B src/exp_a_analytical.py",
            "python -B src/exp_b_relational.py",
            "python -B src/exp_c_tensor_binding.py",
            "python -B src/exp_d_hillclimb.py",
            "python -B src/exp_e_associative.py",
            "python -B src/test_instruments.py",
            "python -B src/build_deliverables.py",
        ],
        "artifact_digests": file_hashes,
        "registry_sha256": reg_sha,
        "results_sha256": res_sha,
    }
    rec_path = ROOT_DIR / "REPRODUCTION-RECEIPTS.json"
    rec_sha = write_json_compact(rec_path, receipts)
    print(f"DELIVERABLES_JSON_OK reg={reg_sha[:12]} res={res_sha[:12]} rec={rec_sha[:12]} files={len(file_hashes)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
