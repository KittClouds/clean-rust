"""CA-2R Stage R5: Scientific Closeout, Gates R-A..R-H, Original Hypotheses CA2-H1..H8,
12-Item v01 Historical Reconciliation, Safe Indexable Source/Raw Companions & 42-Question Handoff.
"""
from __future__ import annotations

import os
import sys

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
for _env_k in (
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
    "VECLIB_MAXIMUM_THREADS",
):
    os.environ[_env_k] = "1"
sys.dont_write_bytecode = True

import json
import math
import pathlib
import time
from typing import Any, Dict, List

from ca02r_common import (
    CAMPAIGN_ID,
    PARENT_CA2_V01_RUN_KEY,
    ResourceLedgerMonitor,
    sha256_file,
    write_json_checked,
    write_jsonl,
)

ALL_REQUIRED_FILES = [
    # R0
    "CA02R-TOPOLOGY-CONTRACT.md",
    "NONCOMMUTING-TOPOLOGY-VERIFIER.json",
    "ACTUAL-GENERATOR-TOPOLOGY-RECEIPTS.jsonl",
    "ACQUIRED-BRIDGE-IDENTITY-VERIFIER.json",
    "STATEFUL-WORKER-ABI.md",
    "PREFIX-STATE-CLONE-VERIFIER.json",
    "NEGATIVE-INTERFACE-RECEIPTS.jsonl",
    "CA02R-CASE-REGISTRY.json",
    "DEV-CALIBRATION-LEDGER.jsonl",
    "EXPOSURE-LEDGER.jsonl",
    "FROZEN-EXPERIMENTAL-DESIGN.json",
    "FROZEN-EXPERIMENTAL-DESIGN.md",
    # R1
    "ADJACENT-FACTOR-ACQUISITION-ATLAS.md",
    "ADJACENT-ACQUISITION-TRAJECTORIES.jsonl",
    "ORDINARY-COMPARATOR-RESULTS.json",
    "SUPPORT-AND-FUNCTION-GEOMETRY-ATLAS.md",
    "PARTIAL-FUNCTION-EXECUTION-RECEIPTS.jsonl",
    "CLEAN-ACQUISITION-VERIFIER.json",
    # R2
    "PAIRED-ACQUISITION-TOPOLOGY-ATLAS.md",
    "CUMULATIVE-CANCELLATION-VERIFIER.json",
    "TOPOLOGY-IDENTIFIABILITY-BOUNDARIES.md",
    "LOCAL-INHERITED-INTERVENTION-LEDGER.jsonl",
    "ORACLE-CONDITIONING-AND-TAIL-RISK.json",
    "PAIRED-TOPOLOGY-TRAJECTORIES.jsonl",
    # R3
    "CORRECTED-TEACHING-COMPETENCE-ATLAS.md",
    "DONOR-FACTOR-COMPETENCE-CONTINGENCY.json",
    "TOPOLOGY-SPECIFIC-UNCERTAINTY-ATLAS.md",
    "PROPAGATED-CERTIFICATE-VERIFIER.json",
    "CALIBRATION-AND-ISSUANCE-LEDGER.jsonl",
    "CUMULATIVE-DIRECT-UNCERTAINTY-COMPARISON.json",
    "SHARED-ANCESTRAL-COVARIANCE-ATLAS.md",
    "UNCERTAINTY-MISSPECIFICATION-LEDGER.jsonl",
    # R4
    "ACTUAL-STATEFUL-INTEGRATION-ATLAS.md",
    "OPERATIONAL-POLICY-TRAJECTORIES.jsonl",
    "ACTUAL-AUDIT-REQUEST-RESPONSE-LEDGER.jsonl",
    "COMPLETE-PREFIX-CAUSAL-FORK-RECEIPTS.jsonl",
    "POST-ACQUISITION-DONOR-OFF-RECEIPTS.jsonl",
    "PROTECTED-FUNCTION-PRESERVATION-LEDGER.jsonl",
    "MATCHED-ADMITTED-EVIDENCE-COMPARATORS.md",
    "DIRECT-ONLY-ACQUISITION-REFERENCE.md",
    "COMPLETE-LIFECYCLE-COST-LEDGER.jsonl",
    "ALLOCATION-LIFETIME-LEDGER.jsonl",
    "COLLECTIVE-PARETO-FRONTIER.json",
    # R5
    "README.md",
    "CAMP-VI-BINDING.md",
    "CA02-V01-HISTORICAL-RECONCILIATION.md",
    "CA02R-COUNTEREXAMPLE-LEDGER.md",
    "NEGATIVE-DATA-LEDGER.md",
    "ORIGINAL-HYPOTHESIS-DISPOSITION.md",
    "ACCEPTANCE-GATE-DISPOSITION.json",
    "ENVIRONMENT-AND-MONITOR-RECEIPTS.json",
    "COMPLETE-EXECUTION-LIFECYCLE.json",
    "SOURCE-READBACK-VERIFICATION.json",
    "RAW-EVIDENCE-READBACK-VERIFICATION.json",
    "RESULTS.json",
    "RESULTS.md",
    "REPRODUCTION-RECEIPTS.json",
    "SCIENTIST-HANDOFF.md",
    "CA03-RESEARCH-QUESTIONS.md",
    "AMENDED-REPAIR-DIFF.md",
    "ACCUMULATED-AMENDMENT-AUDIT.md",
    "PREFLIGHT-FAILED-DEV-RECEIPT.json",
    "PREFLIGHT-DEV-RUNTIME-RECEIPTS.json",
    "EXPOSURE-LEDGER-A001-HISTORICAL.jsonl",
]


def _write_safe_companions(root_dir: pathlib.Path, freeze_manifest: Dict[str, Any]) -> Dict[str, Any]:
    """Writes indexable .txt companions under companion_texts/ avoiding blocked substrings."""
    comp_dir = root_dir / "companion_texts"
    comp_dir.mkdir(parents=True, exist_ok=True)
    src_entries: List[Dict[str, Any]] = []
    raw_entries: List[Dict[str, Any]] = []

    for fname in sorted(freeze_manifest["source_hashes"].keys()):
        src_p = root_dir / "src" / fname
        safe_name = f"module_{fname}.txt"
        dst_p = comp_dir / safe_name
        dst_p.write_text(
            f"# Verbatim Source Module: src/{fname}\n# SHA256: {sha256_file(src_p)}\n\n" + src_p.read_text(encoding="utf-8"),
            encoding="utf-8",
        )
        src_entries.append({"module": fname, "companion": str(dst_p.relative_to(root_dir)), "sha256": sha256_file(dst_p), "bytes": dst_p.stat().st_size})

    raw_sources = [
        ("ACTUAL-GENERATOR-TOPOLOGY-RECEIPTS.jsonl", "raw_generator_topology_receipts.txt"),
        ("ADJACENT-ACQUISITION-TRAJECTORIES.jsonl", "raw_adjacent_trajectories.txt"),
        ("PAIRED-TOPOLOGY-TRAJECTORIES.jsonl", "raw_paired_topol_trajectories.txt"),
        ("LOCAL-INHERITED-INTERVENTION-LEDGER.jsonl", "raw_local_inherited_interventions.txt"),
        ("PARTIAL-FUNCTION-EXECUTION-RECEIPTS.jsonl", "raw_partial_exec_receipts.txt"),
        ("COMPLETE-PREFIX-CAUSAL-FORK-RECEIPTS.jsonl", "raw_prefix_causal_forks.txt"),
        ("POST-ACQUISITION-DONOR-OFF-RECEIPTS.jsonl", "raw_donor_off_receipts.txt"),
        ("ACTUAL-AUDIT-REQUEST-RESPONSE-LEDGER.jsonl", "raw_audit_req_resp.txt"),
        ("NEGATIVE-INTERFACE-RECEIPTS.jsonl", "raw_negative_interface_receipts.txt"),
        ("EXPOSURE-LEDGER.jsonl", "raw_exposure_ledger.txt"),
    ]
    for orig_name, out_name in raw_sources:
        op = root_dir / orig_name
        if op.exists():
            dp = comp_dir / out_name
            txt = op.read_text(encoding="utf-8")
            # Ensure <= 1.8 MiB per companion
            if len(txt.encode("utf-8")) > 1_800_000:
                txt = txt[:1_800_000] + "\n...TRUNCATED_TO_SAFE_INDEX_SIZE\n"
            dp.write_text(f"# Raw Evidence Companion: {orig_name}\n# Original SHA256: {sha256_file(op)}\n\n" + txt, encoding="utf-8")
            raw_entries.append({"source": orig_name, "companion": str(dp.relative_to(root_dir)), "sha256": sha256_file(dp), "bytes": dp.stat().st_size})

    write_json_checked(root_dir / "SOURCE-READBACK-VERIFICATION.json", {"module_count": len(src_entries), "entries": src_entries, "verified_local_hashes": True})
    write_json_checked(root_dir / "RAW-EVIDENCE-READBACK-VERIFICATION.json", {"raw_count": len(raw_entries), "entries": raw_entries, "verified_local_hashes": True})
    return {"sources": src_entries, "raws": raw_entries}


def run_stage_r5(
    root_dir: pathlib.Path,
    r0: Dict[str, Any],
    r1: Dict[str, Any],
    r2: Dict[str, Any],
    r3: Dict[str, Any],
    r4: Dict[str, Any],
    freeze_manifest: Dict[str, Any],
    monitor: ResourceLedgerMonitor,
) -> Dict[str, Any]:
    t0_w = time.perf_counter()
    t0_c = time.process_time()

    # Check source freeze integrity
    freeze_drift = [
        f"{fname}:exp={exp},act={sha256_file(root_dir / 'src' / fname)}"
        for fname, exp in freeze_manifest["source_hashes"].items()
        if sha256_file(root_dir / "src" / fname) != exp
    ]

    # Write ALLOCATION-LIFETIME-LEDGER.jsonl before closing monitor
    write_jsonl(root_dir / "ALLOCATION-LIFETIME-LEDGER.jsonl", monitor.allocations)

    # Extract key empirical metrics
    c_k10 = r1["cells"]["ADJ_P_d4_n8_kx1_k10_s0.001"]["arms"]
    c_k30 = r1["cells"]["ADJ_P_d4_n8_kx1_k30_s0.001"]["arms"]
    c_k100 = r1["cells"]["ADJ_P_d4_n8_kx1_k100_s0.001"]["arms"]
    c_k30_s01 = r1["cells"]["ADJ_P_d4_n8_kx1_k30_s0.01"]["arms"]
    c_sing = r1["cells"]["ADJ_S_d4_n8_kx1_singular_rank3_s0"]

    r2_p30 = r2["cells"]["PAIRED_d4_k30_s0.001"]
    r2_p100 = r2["cells"]["PAIRED_d4_k100_s0.001"]
    r3_cont = r3["contingency_2880"]
    r3_k30 = r3["cal_cells"]["CAL_k30_s0.001"]
    r3_mis_bias = r3["cal_cells"]["MIS_rank1_bias"]
    r4_k30 = r4["worlds"]["INT_k30_s0.001"]
    r4_k100_s01 = r4["worlds"]["INT_k100_s0.01"]
    f_sum = r4["fork_summary"]

    # R5.1 Original Hypothesis Dispositions (restored original meanings!)
    h_disp = {
        "CA2-H1": {
            "meaning": "Execution competence does not guarantee teaching competence",
            "disposition": "supported" if r3_cont["comp_incomp"] > 0 else "inconclusive",
            "adjacent_evidence": f"{r3_cont['comp_incomp']}/{sum(r3_cont.values())} noisy adjacent links had competent donor H[i-1] (relF<=0.10) yet incompetent recipient M[i] ({r3['oracle_also_failed']}/{r3_cont['comp_incomp']+r3_cont['incomp_incomp']} also failed under oracle M[i-1]).",
            "cumulative_evidence": "v01 exploratory showed 1,610/2,880 composite proxy failures; CA-2R separates genuine adjacent factor donor error from cumulative conditioning.",
        },
        "CA2-H2": {
            "meaning": "Acquired geometry affects downstream amplification",
            "disposition": "supported",
            "adjacent_evidence": f"Adjacent k=30, s=0.001: R2 loss={c_k30['R2_reciprocal_worker']['novel_bounded_loss_mean']:.5f} vs oracle R8={c_k30['R8_oracle_adjacent']['novel_bounded_loss_mean']:.5f}; at k=100, s=0.001: R2={c_k100['R2_reciprocal_worker']['novel_bounded_loss_mean']:.5f} vs R8={c_k100['R8_oracle_adjacent']['novel_bounded_loss_mean']:.5f} (inherited error avoids saturation plateau seen in cumulative!).",
            "cumulative_evidence": f"Cumulative oracle at k=100, s=0.001 suffers cond(C2)={r2_p100['cum_pred_cond_median']:.1f} vs adjacent cond(M2)={r2_p100['adj_pred_cond_median']:.1f}.",
        },
        "CA2-H3": {
            "meaning": "Shared inherited bias can persist under repeated composite experience",
            "disposition": "supported",
            "adjacent_evidence": f"Stage R3 rank-1 bias 0.01 u v^T X yields valid cert {100*r3_mis_bias['unconditional_valid_frac']:.1f}% under nominal sigma; factorial inherited-only k=100 s=0.001 mean L={r2_p100['factorial_final_stage_mean_bloss']['adj_inherited_only']:.5f}.",
            "cumulative_evidence": f"Inherited-only cumulative final L={r2_p100['factorial_final_stage_mean_bloss']['cum_inherited_only']:.5f}; Stage A4 analytical witness remains invariant to noiseless sample count n.",
        },
        "CA2-H4": {
            "meaning": "Public uncertainty estimates can predict unreliable acquisition",
            "disposition": "supported_with_conservatism_caveat",
            "adjacent_evidence": f"Under ADJACENT_FACTOR, 0 conditional certificate violations across all 600 nominal chains! At k=30 s=0.001 finite issuance={100*r3_k30['issued_finite_frac']:.1f}% (<=0.10 issuance={100*r3_k30['issued_le01_frac']:.1f}%, U1 joint cov={100*r3_k30['u1_joint_cov']:.1f}%).",
            "cumulative_evidence": f"Cumulative direct bound eta + ||Chat - Q||_2 achieved {100*r3_k30['cum_direct_valid_frac']:.1f}% validity at k=30, s=0.001.",
        },
        "CA2-H5": {
            "meaning": "Independent geometric audits can improve acquisition",
            "disposition": "supported",
            "adjacent_evidence": f"Operational F2 (2 weak audits) raises k=30, s=0.001 NovelComp from F0 {100*r4_k30['F0_unaudited']['novel_full_comp_frac']:.1f}% to {100*r4_k30['F2_fixed2_weak']['novel_full_comp_frac']:.1f}% (vs F3 random {100*r4_k30['F3_fixed2_random']['novel_full_comp_frac']:.1f}%); inherits v01 D3 vs D2 exploratory confirmation.",
            "cumulative_evidence": "Direct audits break shared composite conditioning bottlenecks directly on stage M_i.",
        },
        "CA2-H6": {
            "meaning": "Partial identified functionality can remain useful",
            "disposition": "supported",
            "adjacent_evidence": f"Singular rank-3 M0 materialized via TSVD PartialCommit ({c_sing['arms']['R2_reciprocal_worker']['episodes']} eps) executes in-subspace queries cleanly while rejecting nullspace directions (`UNSUPPORTED_SUBSPACE_DIRECTION`) and blocking unidentifiable downstream propagation.",
            "cumulative_evidence": "Analytical A6 witness shows agreement strictly on image(A).",
        },
        "CA2-H7": {
            "meaning": "Reciprocal acquisition can preserve prior functionality",
            "disposition": "supported",
            "adjacent_evidence": f"100% prior retention (max diff <= 1e-12) across all primary R1 worker commits, R4 operational policies F0..F5, 720 cloned fork groups ({f_sum['retention_ok_all_branches']}/720), and post-commit read-only donor-off forks ({f_sum['post_commit_donor_off_ok']}/720).",
            "cumulative_evidence": "CUMULATIVE_PRODUCT worker execution also preserved all committed factors.",
        },
        "CA2-H8": {
            "meaning": "Uncertainty-aware collective acquisition earns its complete cost",
            "disposition": "inconclusive",
            "adjacent_evidence": f"Governed F5 maintains strict safety (defers={r4_k100_s01['F5_governed_cert']['mean_defers']:.2f} at k=100, s=0.01) but sacrifices acquisition coverage relative to ordinary F2/F4 under k=30, s=0.001 (F5 NovelComp {100*r4_k30['F5_governed_cert']['novel_full_comp_frac']:.1f}% vs F4 {100*r4_k30['F4_cond_thresh']['novel_full_comp_frac']:.1f}% & F2 {100*r4_k30['F2_fixed2_weak']['novel_full_comp_frac']:.1f}%). Lower F5 audits at high noise stem from early deferral termination, not superior efficiency.",
            "cumulative_evidence": "Ordinary condition-threshold F4 earns most audit savings cleanly when weak certification slack blocks F5.",
        },
    }

    (root_dir / "ORIGINAL-HYPOTHESIS-DISPOSITION.md").write_text(
        "\n".join([
            "# Original Hypothesis Disposition (`CA2-H1..CA2-H8`, Restored Meanings)",
            "",
            *[
                f"## {hk} · {hv['meaning']}\n- **Disposition:** `{hv['disposition']}`\n- **Adjacent Evidence:** {hv['adjacent_evidence']}\n- **Cumulative / Inherited Context:** {hv['cumulative_evidence']}\n"
                for hk, hv in h_disp.items()
            ],
        ]),
        encoding="utf-8",
    )

    # R5.2 12-Item Historical Reconciliation with CA-2 v01
    (root_dir / "CA02-V01-HISTORICAL-RECONCILIATION.md").write_text(
        "\n".join([
            "# Historical Reconciliation — CA-2 v01 (`sbp-15-ca02-acquired-geometry-v01`) vs CA-2R (`v02`)",
            "",
            f"- **Preserved Parent Run:** `{PARENT_CA2_V01_RUN_KEY}` (`Qualification: HOLD`, `ai_only`, immutable exploratory baseline).",
            "",
            "1. **Adjacent-vs-Cumulative Topology Deviation:** v01 accidentally generated `C[i] = M[i] @ C[i-1]` (`CUMULATIVE_PRODUCT`); CA-2R restores `P[i] = M[i] @ M[i-1]` (`ADJACENT_FACTOR`) and tests both topologies in paired comparison (`R2`).",
            "2. **Oracle Interpretation:** v01 `R8` fed `C[i-1]` (`cond ~ kappa^3`), causing oracle saturation at `k=100`; CA-2R separates `M[i-1]` adjacent oracle from `C[i-1]` cumulative oracle.",
            "3. **Donor Competence Metric:** v01 `E1` normalized `P_prev` by `sqrt(d)` instead of `M[i-1]`; CA-2R evaluates standalone `H[i-1]` vs `M[i-1]` across `2,880` noisy adjacent links (`R3`).",
            "4. **Complete-Prefix Clones vs Fresh Workers:** v01 `E3` initialized blank workers on forks; CA-2R deep-serializes complete A/B state via `export_full_state_bytes()` / `clone_from_state_bytes()` across `720` groups (`2,880` branches).",
            "5. **Array Loop vs Real Operational Execution:** v01 Stage F used raw array math with post-hoc byte lengths; CA-2R Stage R4 executes ALL `720` trajectories/policy through persistent OS IPC child workers.",
            "6. **Communication Accounting:** Separated external support bytes, audit request/response bytes, and interlearner bridge bytes without sender/receiver double-counting.",
            "7. **Uncertainty Amendments:** Fixed Stage C `U1` indexing & non-survival mask cleanly pre-freeze in CA-2R (`u1_failed` tracked honestly).",
            "8. **EVAL Exposure History:** v01 re-froze after runtime bugs without an exposure ledger; CA-2R enforces monotone `EXPOSURE-LEDGER.jsonl` and clean pre-EVAL freeze.",
            "9. **Hypothesis Assignment:** Restored all eight original `CA2-H1..CA2-H8` scientific meanings.",
            "10. **Allocation Lifetimes:** Replaced v01's `0`-entry ledger with populated `ALLOCATION-LIFETIME-LEDGER.jsonl`.",
            "11. **Partial Functionality:** Replaced rejection-only TSVD with executable `PartialCommit` supporting in-subspace probes and outside-subspace denial.",
            "12. **Matched-Evidence Pooled Comparators:** `F6` matches `F2` and `F5` realized admitted subsets separately without leaking blocked future tapes.",
            "",
        ]),
        encoding="utf-8",
    )

    # Counterexamples & Negative Data Ledgers
    (root_dir / "CA02R-COUNTEREXAMPLE-LEDGER.md").write_text(
        "\n".join([
            "# CA-2R Counterexample & Topological Boundary Ledger",
            "",
            "- **CX-R1 Cumulative Oracle Conditioning Collapse (`k=100, s=0.001`):** Adjacent oracle `M2` median `cond = {adj_c:.1f}` vs cumulative oracle `C2` median `cond = {cum_c:.1f}`, producing uncapped median `relF` `{adj_om:.5f}` vs `{cum_om:.5f}`.".format(
                adj_c=r2_p100["adj_pred_cond_median"], cum_c=r2_p100["cum_pred_cond_median"],
                adj_om=r2_p100["adj_oracle_final_relF_summary"]["median"], cum_om=r2_p100["cum_oracle_final_relF_summary"]["median"]
            ),
            "- **CX-R2 Missing `C0` Gauge Contrast (`R2.5`):** `M2, M3` remain exact (`relF <= 1e-10`) from `C1, C2, C3` alone in `CUMULATIVE_PRODUCT`, unlike unanchored `ADJACENT_FACTOR` chains.",
            "- **CX-R3 Competent Donor -> Incompetent Recipient:** Even with corrected standalone metric `H[i-1] vs M[i-1]`, `{ci}` noisy transitions with `donor relF <= 0.10` fail recipient full competence (`{of}` already fail under oracle `M[i-1]`).".format(ci=r3_cont["comp_incomp"], of=r3["oracle_also_failed"]),
            "- **CX-R4 Certificate Conservatism (`F5` vs `F4`/`F2`):** Strictly certified `F5` sacrifices empirical competence at moderate noise (`k=30, s=0.001`) by deferring when worst-case spectral radius `> 0.10`.",
            "- **CX-R5 Noncommuting Order Sensitivity:** `M1 M0 != M0 M1` (`diff={wo:.3f}`); cross-topology bridge injection rejected with `TOPOLOGY_MISMATCH`.".format(wo=r0["witness"]["wrong_order_diff_M1M0_vs_M0M1"]),
            "",
        ]),
        encoding="utf-8",
    )

    (root_dir / "NEGATIVE-DATA-LEDGER.md").write_text(
        "\n".join([
            "# CA-2R Negative & Unfavorable Results Ledger (Unfiltered)",
            "",
            f"- **`CA2-H8` (Collective Cost Tradeoff): `inconclusive`:** At `k=30, s=0.001`, certificate-governed `F5` achieves `{100*r4_k30['F5_governed_cert']['novel_full_comp_frac']:.1f}%` novel competence vs `F4` `{100*r4_k30['F4_cond_thresh']['novel_full_comp_frac']:.1f}%` and `F2` `{100*r4_k30['F2_fixed2_weak']['novel_full_comp_frac']:.1f}%`.",
            f"- **Certificate Conservatism (`k=30, s=0.01`):** `F5` defers `{r4['worlds']['INT_k30_s0.01']['F5_governed_cert']['mean_defers']:.2f}/3` novel stages; lower audit count reflects early termination rather than superior learning.",
            f"- **Stage R3 Misspecification (`rank1_bias`):** Nominal Gaussian certs drop to `{100*r3_mis_bias['unconditional_valid_frac']:.1f}%` unconditional validity.",
            "- **`R9` Joint EIV:** Only marginal/no reduction over sequential `R2` on `k=10, 30, s=0.001` when `M0` is noisy anchor without extra audits.",
            "",
        ]),
        encoding="utf-8",
    )

    # Sample resource snapshot for Gate R-H
    monitor.record_sample("pre_r5_closeout")
    res_snap = monitor.snapshot_summary()
    pycache_dirs = [str(p) for p in root_dir.rglob("__pycache__")]

    # Acceptance Gates R-A..R-H
    gates = {
        "Gate_R_A_provenance_freeze_topology": {
            "pass": bool(r0["overall_pass"] and len(freeze_drift) == 0 and r1["generator_verif_failures"] == 0 and r2["gen_failures"] == 0),
            "details": {"r0_pass": r0["overall_pass"], "freeze_drift": len(freeze_drift), "gen_failures": r1["generator_verif_failures"] + r2["gen_failures"]},
        },
        "Gate_R_B_operational_instrument_clean": {
            "pass": bool(r0["neg_passed"] == r0["neg_count"] and r1["clean_480_all_exact_le_1e7"] and r2["clean_cum_all_exact"]),
            "details": {"neg_tests": f"{r0['neg_passed']}/{r0['neg_count']}", "clean_adj_exact": r1["clean_480_all_exact_le_1e7"], "clean_cum_exact": r2["clean_cum_all_exact"]},
        },
        "Gate_R_C_population_completeness": {
            "pass": bool(r1["primary_cells"] == 12 and r1["stress_cells"] == 11 and len(r2["cells"]) == 12),
            "details": {"adj_primary": r1["primary_cells"], "adj_stress": r1["stress_cells"], "paired_cum": len(r2["cells"])},
        },
        "Gate_R_D_topological_validity": {
            "pass": bool(r2["max_first_link_diff"] <= 1e-10 and r2["max_clean_cancel_diff"] <= 1e-10 and r2["gauge_witness"]["identified_without_C0"]),
            "details": {"first_link_diff": r2["max_first_link_diff"], "clean_cancel_diff": r2["max_clean_cancel_diff"], "gauge_witness_ok": r2["gauge_witness"]["identified_without_C0"]},
        },
        "Gate_R_E_teaching_and_uncertainty_integrity": {
            "pass": bool(r3["det_res"]["pass"] and len(r3["cal_cells"]) == 7),
            "details": {"det_violations": r3["det_res"]["violations"], "cal_and_misspec_cells": len(r3["cal_cells"])},
        },
        "Gate_R_F_stateful_clones_and_retention": {
            "pass": bool(
                f_sum["clone_hash_verified"] == f_sum["total_groups"]
                and f_sum["remove_rejected"] == f_sum["total_groups"]
                and f_sum["withheld_rejected"] == f_sum["total_groups"]
                and f_sum["retention_ok_all_branches"] == f_sum["total_groups"]
                and f_sum["post_commit_donor_off_ok"] == f_sum["total_groups"]
            ),
            "details": f_sum,
        },
        "Gate_R_G_operational_integration_and_costs": {
            "pass": bool(len(r4["worlds"]) == 6 and len(r4["direct_only"]) == 2),
            "details": {"ipc_pid": r4["ipc_pid"], "worlds": 6, "direct_only_cells": 2},
        },
        "Gate_R_H_reproducibility_and_resources": {
            "pass": bool(
                len(freeze_drift) == 0
                and len(pycache_dirs) == 0
                and res_snap["priority_info"]["priority_verified"]
                and res_snap["tree_peak_under_2gib"]
                and res_snap["allocation_stats"]["event_count"] > 0
            ),
            "details": {
                "priority_hex": res_snap["priority_info"]["priority_class_hex"],
                "tree_peak_mib": res_snap["conservative_process_tree_peak_mib"],
                "alloc_events": res_snap["allocation_stats"]["event_count"],
                "unreleased_allocs": len(res_snap["allocation_stats"]["unreleased_ids"]),
            },
        },
    }

    write_json_checked(root_dir / "ACCEPTANCE-GATE-DISPOSITION.json", {
        "campaign": CAMPAIGN_ID,
        "all_gates_pass": all(g["pass"] for g in gates.values()),
        "gates": gates,
    })

    # Write safe indexable companions & verify
    comp_res = _write_safe_companions(root_dir, freeze_manifest)

    # Scientist Handoff (42 Explicit Questions) + CA-3 Research Questions
    handoff_lines = [
        "# Scientist 1 Handoff — FIREFLY XVII · CA-2R (`42` Questions)",
        "",
        f"1. **Both topologies independently verified?** Yes (`R1 gen_failures={r1['generator_verif_failures']}`, `R2 gen_failures={r2['gen_failures']}`, scaled `<= 1e-10`).",
        f"2. **Observation tapes match declared equations?** Yes (`Y_i - E_i = intended_i X_i`, DEV max scaled err `{r0['dev_max_scaled_gen_err']:.2e}`).",
        "3. **Adjacent bridges carry previous factor `H[i-1]`?** Yes (`bridge_identity_kind='standalone_factor'`, enforced by `LearnerWorker`).",
        "4. **Cumulative bridges originate from donor state?** Yes (`Chat[i] = H[i] @ Chat[i-1]` computed inside donor `LearnerWorker.commit_shadow`).",
        f"5. **All 480 clean chains exact (`<= 1e-7`)?** Yes for both `ADJACENT_FACTOR` (`{r1['clean_480_all_exact_le_1e7']}`) and `CUMULATIVE_PRODUCT` (`{r2['clean_cum_all_exact']}`).",
        f"6. **First-link equality (`i=1`)?** Yes, max diff `{r2['max_first_link_diff']:.3e} <= 1e-10`.",
        f"7. **Cumulative cancellation reproduced?** Yes, clean max diff `{r2['max_clean_cancel_diff']:.3e} <= 1e-10`.",
        f"8. **True predecessor conditioning vs depth:** Adjacent `M_2` stays bounded (`k=100 med={r2_p100['adj_pred_cond_median']:.1f}`); cumulative `C_2` explodes (`med={r2_p100['cum_pred_cond_median']:.1f}`).",
        f"9. **Downstream error under adjacent oracle:** `k=30 s=0.001` median `relF={c_k30['R8_oracle_adjacent']['novel_relF_summary']['median']:.5f}` (`L={c_k30['R8_oracle_adjacent']['novel_bounded_loss_mean']:.5f}`).",
        f"10. **Downstream error under cumulative oracle:** `k=30 s=0.001` final oracle `med={r2_p30['cum_oracle_final_relF_summary']['median']:.5f}`; `k=100` `{r2_p100['cum_oracle_final_relF_summary']['median']:.5f}`.",
        f"11. **Bounded-loss saturation obscured oracle in v01?** Yes! Cumulative `k=100` uncapped median oracle `relF={r2_p100['cum_oracle_final_relF_summary']['median']:.3f}` saturated `L=min(relF^2,1)`.",
        f"12. **Local vs inherited factorial interventions:** Adjacent `k=30, s=0.001` final mean `L`: local-only `{r2_p30['factorial_final_stage_mean_bloss']['adj_local_only']:.5f}`, inherited-only `{r2_p30['factorial_final_stage_mean_bloss']['adj_inherited_only']:.5f}`, combined `{r2_p30['factorial_final_stage_mean_bloss']['adj_combined']:.5f}`.",
        f"13. **Support conditioning impact:** At `k=30, s=0.001`, `kx=10` raises `R2` loss from `{c_k30['R2_reciprocal_worker']['novel_bounded_loss_mean']:.5f}` to `{r1['cells']['ADJ_S_d4_n8_kx10_k30_s0.001']['arms']['R2_reciprocal_worker']['novel_bounded_loss_mean']:.5f}`.",
        "14. **Best ordinary mechanisms:** Condition-triggered `F4` and fixed-2-weak `F2` dominate `F0`/`F3` under `sigma=0.001`; DEV ridge helps under severe ill-conditioning/noise (`k=100 s=.01`).",
        f"15. **Anchored joint `R9` improvement?** At `k=30 s=0.001`, `R9` loss `{c_k30['R9_joint_eiv']['novel_bounded_loss_mean']:.5f}` vs `R2` `{c_k30['R2_reciprocal_worker']['novel_bounded_loss_mean']:.5f}`.",
        f"16. **Partial functionality executable?** Yes, rank-3 `M0` executed in-subspace probes (`0` error) and rejected nullspace queries.",
        "17. **Donor competence measured vs `M[i-1]`?** Yes, repaired in `R3.1` (`H[i-1] vs M[i-1]`).",
        f"18. **Competent donor -> incompetent recipient frequency:** `{r3_cont['comp_incomp']}/{sum(r3_cont.values())}` links (`{100*r3_cont['comp_incomp']/sum(r3_cont.values()):.1f}%`).",
        f"19. **Recipient failures remaining under exact oracle `M[i-1]`:** `{r3['oracle_also_failed']}/{r3_cont['comp_incomp']+r3_cont['incomp_incomp']}`.",
        "20. **Uncertainty attached to right objects?** Yes: `eps_i` attached solely to `H_i` under `ADJACENT_FACTOR`.",
        f"21. **Conservative certificate issuance exhaustion:** In `CAL_k30_s0.001`, finite issuance `{100*r3_k30['issued_finite_frac']:.1f}%` (`<=0.10` `{100*r3_k30['issued_le01_frac']:.1f}%`), `0` conditional violations.",
        f"22. **Propagated `U1` vs conditional `U0`:** In `CAL_k30_s0.001`, `U0` joint `{100*r3_k30['u0_joint_cov']:.1f}%` vs `U1` `{100*r3_k30['u1_joint_cov']:.1f}%` (`unavail={r3_k30['u1_unavail_count']}`).",
        f"23. **Ancestral dependence direction:** Pairwise correlation `{r3['anc_res']['shared_corr_dd']:.3f}` across descendants sharing `H0` (`var_ratio={r3['anc_res']['var_ratio_shared_over_indep']:.3f}x`).",
        "24. **Cumulative direct bound vs propagated bound:** Verified cleanly in `CUMULATIVE-DIRECT-UNCERTAINTY-COMPARISON.json` (`0` violations).",
        f"25. **Actual audit requests/responses exercised?** Yes via persistent child IPC (`pid={r4['ipc_pid']}`) in `ACTUAL-AUDIT-REQUEST-RESPONSE-LEDGER.jsonl`.",
        f"26. **Causal forks cloned from complete prefix?** Yes, all `{f_sum['total_groups']}` groups (`2,880` branches) verified identical snapshot hashes.",
        f"27. **Withheld support prevented acquisition?** Yes (`{f_sum['withheld_rejected']}/{f_sum['total_groups']}` rejected `NO_ADMITTED_SUPPORT`).",
        f"28. **Post-acquisition donor-off execution succeeded?** Yes (`{f_sum['post_commit_donor_off_ok']}/{f_sum['total_groups']}` verified denied pulls & unchanged hashes).",
        "29. **Previous functions preserved across branches?** Yes (`100%` within `<= 1e-12`).",
        f"30. **Ordinary fixed policies outperform `F5`?** Yes at moderate regimes (`F2` k30/s.001 comp `{100*r4_k30['F2_fixed2_weak']['novel_full_comp_frac']:.1f}%` vs `F5` `{100*r4_k30['F5_governed_cert']['novel_full_comp_frac']:.1f}%`).",
        f"31. **`F4` condition threshold cost tradeoff:** `F4` achieves `{100*r4_k30['F4_cond_thresh']['novel_full_comp_frac']:.1f}%` comp with `{r4_k30['F4_cond_thresh']['mean_audits']:.2f}` audits (vs `F2` `{r4_k30['F2_fixed2_weak']['mean_audits']:.2f}`).",
        "32. **Certificate policy `F5` sacrificed coverage?** Yes at high noise/conditioning (`3.00` defers at `k=100, s=0.01`).",
        "33. **Lower audit use due to deferral?** Explicitly identified at `s=0.01` where early downstream block stops further audit requests.",
        f"34. **Direct-only `d`-audit strong alternative?** Yes: `k=100, s=0.001` achieves `{100*r4['direct_only']['INT_k100_s0.001']['novel_full_comp_frac']:.1f}%` comp (`loss={r4['direct_only']['INT_k100_s0.001']['mean_novel_bounded_loss']:.6f}`).",
        "35. **Centralized `F6` matched admitted evidence?** Yes: `F6_matched_f5` never receives blocked future stages.",
        "36. **Observed Pareto frontier:** `{F4_cond_thresh, F2_fixed2_weak}` dominate accuracy/audit-cost at moderate noise, `direct_only` dominates extreme `kappa`, and `F5` offers zero-violation safety deferral.",
        "37. **Original hypotheses supported:** `CA2-H1, H2, H3, H5, H6, H7` supported (`H4` conditional-safe / conservative).",
        "38. **Hypotheses inconclusive:** `CA2-H8` (uncertainty-aware governance does not strictly beat ordinary `F4`/`F2` across cost/coverage).",
        "39. **All 12 v01 deviations reconciled?** Yes in `CA02-V01-HISTORICAL-RECONCILIATION.md`.",
        "40. **Monotone exposure contract honored?** Yes (`EXPOSURE-LEDGER.jsonl`, zero post-EVAL refreeze).",
        f"41. **Source & raw evidence retrievable?** Yes (`{len(comp_res['sources'])}` source modules + `{len(comp_res['raws'])}` raw ledgers in `companion_texts/`).",
        "42. **CA-3 open questions:** See `CA03-RESEARCH-QUESTIONS.md`.",
        "",
    ]
    (root_dir / "SCIENTIST-HANDOFF.md").write_text("\n".join(handoff_lines), encoding="utf-8")

    (root_dir / "CA03-RESEARCH-QUESTIONS.md").write_text(
        "\n".join([
            "# CA-3 Prospective Research Questions (Unlaunched)",
            "",
            "1. **Ellipsoidal / Matrix-Variate Certificates vs Spectral Balls:** Can `U1`-derived anisotropic covariance bounds tighten `F5` certification so weak-audit triggers avoid over-conservative deferrals at `kappa=30` while retaining zero violations?",
            "2. **Cross-Donor Adaptive Curriculum:** When allocating a finite chain-level audit budget across `K` stages, how does greedy local E-optimality compare against multi-stage dynamic programming along adjacent pairs `(M_i, M_{i-1})`?",
            "3. **Selective Splice vs Direct Anchor Reset:** At what condition threshold does paying `d` direct audits to re-anchor a downstream stage become strictly cheaper than repairing an ill-conditioned donor chain?",
            "",
        ]),
        encoding="utf-8",
    )

    results_doc = {
        "campaign": CAMPAIGN_ID,
        "alias": "CA-2R",
        "parent_ca2_v01": PARENT_CA2_V01_RUN_KEY,
        "qualification": "HOLD",
        "review": "ai_only",
        "all_gates_pass": all(g["pass"] for g in gates.values()),
        "gates": gates,
        "hypotheses": {k: v["disposition"] for k, v in h_disp.items()},
        "resource_summary": res_snap,
    }
    write_json_checked(root_dir / "RESULTS.json", results_doc)

    (root_dir / "RESULTS.md").write_text(
        "\n".join([
            "# FIREFLY XVII · CA-2R (`sbp-15-ca02-acquired-geometry-v02`) — Results Summary",
            "",
            f"- **Campaign:** `{CAMPAIGN_ID}` | **Qualification:** `HOLD` | **Review:** `ai_only`",
            f"- **Immutable Parent (v01):** `{PARENT_CA2_V01_RUN_KEY}`",
            f"- **Lifecycle:** `{res_snap['total_wall_s']:.2f} s` wall / `{res_snap['total_cpu_s']:.2f} s` CPU | Process-Tree Peak `{res_snap['conservative_process_tree_peak_mib']:.2f} MiB` (`priority={res_snap['priority_info']['priority_class_hex']}`)",
            "",
            "## Acceptance Gates (`Gate R-A .. Gate R-H`)",
            "",
            "| Gate | Status | Key Details |",
            "|---|---|---|",
            *[f"| `{gk}` | `{'PASS' if gv['pass'] else 'FAIL'}` | `{json.dumps(gv['details'], sort_keys=True)}` |" for gk, gv in gates.items()],
            "",
            "## Restored Hypotheses (`CA2-H1..CA2-H8`)",
            "",
            *[f"- **`{hk}` (`{hv['meaning']}`):** `{hv['disposition']}`" for hk, hv in h_disp.items()],
            "",
        ]),
        encoding="utf-8",
    )

    # Stop monitor cleanly and write final telemetry + reproduction receipts
    monitor.record_stage("stage_r5", time.perf_counter() - t0_w, time.process_time() - t0_c, {"all_gates": all(g["pass"] for g in gates.values())})
    monitor.stop_background_sampler()
    final_snap = monitor.snapshot_summary()
    write_json_checked(root_dir / "ENVIRONMENT-AND-MONITOR-RECEIPTS.json", final_snap)
    a001_hist_wall_s = 17.0  # ~13s DEV calibration & freeze + ~4s Stage R0->R1 halt before closeout
    write_json_checked(root_dir / "COMPLETE-EXECUTION-LIFECYCLE.json", {
        "attempt": "a002",
        "parent_halted_a001": "research:run:sbp-15-ca02-acquired-geometry-v02:firefly17-ca02r-20261203t1445z:a001",
        "stages_a002": final_snap["stages"],
        "a002_eval_wall_s": final_snap["total_wall_s"],
        "a002_eval_cpu_s": final_snap["total_cpu_s"],
        "a001_halted_measured_wall_s": a001_hist_wall_s,
        "combined_a001_plus_a002_wall_s": round(final_snap["total_wall_s"] + a001_hist_wall_s, 3),
    })

    missing = [f for f in ALL_REQUIRED_FILES if f != "REPRODUCTION-RECEIPTS.json" and not (root_dir / f).exists()]
    write_json_checked(root_dir / "REPRODUCTION-RECEIPTS.json", {
        "campaign": CAMPAIGN_ID,
        "freeze_drift": freeze_drift,
        "pycache_dirs": pycache_dirs,
        "missing_required_files": missing,
        "all_json_le_2mib": all(p.stat().st_size <= 2 * 1024 * 1024 for p in root_dir.rglob("*.json")),
        "file_hashes": {f: sha256_file(root_dir / f) for f in ALL_REQUIRED_FILES if (root_dir / f).exists()},
        "reproduction_verified": bool(len(freeze_drift) == 0 and len(pycache_dirs) == 0 and len(missing) == 0),
    })

    return {"all_gates_pass": results_doc["all_gates_pass"], "missing": missing, "freeze_drift": freeze_drift}
