"""Compile MECHANISM-REGISTRY.json, PARETO-CANDIDATES.json, RESULTS.json, and REPRODUCTION-RECEIPTS.json."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

import json
import pathlib
from typing import Any

from sbp03_common import (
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

    s0 = json.loads((ROOT_DIR / "STAGE-0-DISPOSITION.json").read_text(encoding="utf-8"))
    sa = json.loads((ROOT_DIR / "data" / "stage_a_validity.json").read_text(encoding="utf-8"))
    sb = json.loads((ROOT_DIR / "data" / "stage_b_evidence.json").read_text(encoding="utf-8"))
    sc = json.loads((ROOT_DIR / "data" / "stage_c_arbitration.json").read_text(encoding="utf-8"))
    sd = json.loads((ROOT_DIR / "data" / "stage_d_supersession.json").read_text(encoding="utf-8"))
    s0_rcp = json.loads((ROOT_DIR / "INSTRUMENT-ISOLATION-RECEIPTS.json").read_text(encoding="utf-8"))

    # Verify parent immutability across SBP-00..SBP-02R
    p_before = s0_rcp["parent_anchors_sha256"]
    p_after = verify_parent_anchors()
    assert p_before == p_after, "Parent campaign files changed!"

    # 1. MECHANISM-REGISTRY.json
    reg = {
        "campaign": "sbp-03-authority-of-change-v01",
        "mechanisms": [
            {"id": "V02_packet_freshness", "stage": "A", "scope": "ordinary", "rule": "arrival_order + packet valid_hi"},
            {"id": "V05_field_with_bounded_id_anchor", "stage": "A", "scope": "ordinary", "rule": "field checks + unrevoked anchor fallback (fails reassignment)"},
            {"id": "V06_explicit_version_and_authority", "stage": "A", "scope": "ordinary", "rule": "field validity + retract-aware anchor + conflict defer + version check"},
            {"id": "E06_source_collapse", "stage": "B", "scope": "ordinary", "rule": "max-1 vote per source_id"},
            {"id": "E07_public_dep_graph", "stage": "B", "scope": "ordinary", "rule": "DAG parent ref dedup (fragile under missing lineage)"},
            {"id": "E09_calibrated_chain", "stage": "B", "scope": "ordinary", "rule": "provenance dedup + pairwise corr discount + late defeater retract"},
            {"id": "E10_lightweight_learned", "stage": "B", "scope": "ordinary_learned", "rule": "10-feature logistic scorer fit on seeds [511, 522]"},
            {"id": "C5_unified_calibrated", "stage": "C", "scope": "ordinary_learned", "rule": "10-feature bilinear logistic unified p >= C/(B+C)"},
            {"id": "C8_indep_IVF_feasibility", "stage": "C", "scope": "ordinary", "rule": "separated deterministic I, V, F threshold gates"},
            {"id": "C9_bounded_evidence_req", "stage": "C", "scope": "ordinary", "rule": "observable margin < 0.12 triggers extra finite probe (cost q=0.08)"},
            {"id": "S3_wb_eviction_flush", "stage": "D", "scope": "ordinary", "bytes": 376, "rule": "write-back LRU flush without version watermark/tombstone"},
            {"id": "S5_wb_tombstone_unknown", "stage": "D", "scope": "ordinary", "bytes": 628, "rule": "write-back + monotonic watermark + tombstone + UNKNOWN_SUPERSEDED"},
        ],
    }
    sha_reg = write_json_compact(ROOT_DIR / "MECHANISM-REGISTRY.json", reg)

    # 2. PARETO-CANDIDATES.json
    pareto = {
        "campaign": "sbp-03-authority-of-change-v01",
        "stage_a_noisy_id": {
            "V02_harm": sa["modes"]["noisy_id"]["overall"]["V02_packet_freshness"]["harm_rate"]["mean"],
            "V06_harm": sa["modes"]["noisy_id"]["overall"]["V06_explicit_version_and_authority"]["harm_rate"]["mean"],
            "V06_acc": sa["modes"]["noisy_id"]["overall"]["V06_explicit_version_and_authority"]["accuracy"]["mean"],
        },
        "stage_b_noisy_forged_prov": {
            "E05_harm": sb["by_provenance"]["C_noisy_forged_prov"]["overall"]["E05_event_dedup"]["harm_rate"]["mean"],
            "E07_harm": sb["by_provenance"]["C_noisy_forged_prov"]["overall"]["E07_public_dep_graph"]["harm_rate"]["mean"],
            "E09_harm": sb["by_provenance"]["C_noisy_forged_prov"]["overall"]["E09_calibrated_chain"]["harm_rate"]["mean"],
            "E10_harm": sb["by_provenance"]["C_noisy_forged_prov"]["overall"]["E10_lightweight_learned"]["harm_rate"]["mean"],
        },
        "stage_c_arbitration": {
            "sym_C5_brier": sc["C2_C3_arbitration"]["U_sym_B1_C1_p0.50"]["mechanisms"]["C5_unified_calibrated"]["brier"],
            "sym_C8_brier": sc["C2_C3_arbitration"]["U_sym_B1_C1_p0.50"]["mechanisms"]["C8_indep_IVF_feasibility"]["brier"],
            "sym_C5_util": sc["C2_C3_arbitration"]["U_sym_B1_C1_p0.50"]["mechanisms"]["C5_unified_calibrated"]["utility"]["mean"],
            "sym_C9_util": sc["C2_C3_arbitration"]["U_sym_B1_C1_p0.50"]["mechanisms"]["C9_bounded_evidence_req"]["utility"]["mean"],
        },
        "stage_d_supersession": {
            "S1_stale": sd["D2_lifecycle"]["S1_ordinary_write_back"]["stale_resurrect_any"]["mean"],
            "S3_stale": sd["D2_lifecycle"]["S3_wb_eviction_flush"]["stale_resurrect_any"]["mean"],
            "S5_stale": sd["D2_lifecycle"]["S5_wb_tombstone_unknown"]["stale_resurrect_any"]["mean"],
            "S5_bytes": sd["D2_lifecycle"]["S5_wb_tombstone_unknown"]["bytes"]["total_bytes"],
        },
    }
    sha_par = write_json_compact(ROOT_DIR / "PARETO-CANDIDATES.json", pareto)

    # 3. RESULTS.json
    results = {
        "campaign": "sbp-03-authority-of-change-v01",
        "disposition": "INDEPENDENT_EXPLORATORY_RESEARCH",
        "qualification": "HOLD",
        "generated_at_utc": utc_now_iso(),
        "runtime": rt,
        "parent_anchors_verified": len(p_after),
        "stage_0": s0["status"],
        "stage_a_summary": pareto["stage_a_noisy_id"],
        "stage_b_summary": {
            "b1_max_err": sb["B1_math_reference"]["chain_rule_max_abs_err"],
            "b1_copy_llr": sb["B1_math_reference"]["deterministic_copy_max_llr"],
            **pareto["stage_b_noisy_forged_prov"],
        },
        "stage_c_summary": pareto["stage_c_arbitration"],
        "stage_d_summary": pareto["stage_d_supersession"],
        "hypothesis_dispositions": {
            "H02": "SUPPORTED_WITH_RETRACT_AWARE_ANCHOR_AND_VALID_OPP_CAVEAT",
            "H03": "SUPPORTED_VIA_PROVENANCE_PLUS_CORR_DISCOUNT",
            "H07": "FALSIFIED_ON_PHYSICAL_MODULARITY_BILINEAR_UNIFIED_TIES_WITH_LOWER_BRIER",
            "H12": "SUPPORTED_BOUNDED_BY_2_TO_N_INFORMATION_LIMIT",
            "C2-05": "CONFIRMED_FUNCTIONAL_CONJUNCTION_IVF_REQUIRED",
            "H10": "NOT_REQUIRED_DETERMINISTIC_MATCHES_OR_BEATS_TESTED_LEARNERS",
        },
    }
    sha_res = write_json_compact(ROOT_DIR / "RESULTS.json", results)

    # 4. REPRODUCTION-RECEIPTS.json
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
        "campaign": "sbp-03-authority-of-change-v01",
        "generated_at_utc": utc_now_iso(),
        "parent_anchors_sha256": p_after,
        "pycache_count": 0,
        "file_count": len(file_hashes),
        "files": file_hashes,
    }
    sha_rcp = write_json_compact(ROOT_DIR / "REPRODUCTION-RECEIPTS.json", receipts)

    wall = timer.elapsed()
    log_resource("build_sbp03_deliverables", wall, {"results_sha256": sha_res, "receipts_sha256": sha_rcp, "file_count": len(file_hashes)})
    print(f"SBP03_DELIVERABLES_OK files={len(file_hashes)} res_sha={sha_res[:12]} rcp_sha={sha_rcp[:12]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
