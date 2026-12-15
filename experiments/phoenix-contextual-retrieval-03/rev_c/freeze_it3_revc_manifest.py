#!/usr/bin/env python3
"""Freeze the separately versioned It3_RevC candidate manifest with full SHA-256 lineage."""

import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
IT3 = ROOT / "experiments" / "phoenix-contextual-retrieval-03"
REVC = IT3 / "rev_c"
IT2 = ROOT / "experiments" / "phoenix-contextual-retrieval-02"


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> None:
    ablation_path = REVC / "results" / "it3_revc_dev_ablation.json"
    ab = json.loads(ablation_path.read_text(encoding="utf-8"))
    assert ab["all_10363_revc_fast_vs_naive_parity_ok"] is True, "10,363 BEIR DEV RevC parity must be 100%!"
    assert ab["revc_20case_repair_suite_pass_count"] == 20, "20/20 RevC repair suite must pass!"
    assert ab["revc_20case_repair_suite_parity_mismatches"] == 0, "0 parity mismatches on repair suite!"
    assert ab["sealed_48case_it3_regression"]["revc_fast_vs_naive_parity_mismatches"] == 0
    assert ab["legacy_36case_it0_regression"]["revc_fast_vs_naive_parity_mismatches"] == 0
    assert ab["real_doc_r1_revc_check"]["revc_fast_vs_naive_lazy100_mismatches"] == 0
    assert ab["real_doc_r2_revc_check"]["revc_fast_vs_naive_lazy100_mismatches"] == 0

    # Verify frozen T8 lineage is completely unchanged
    t8_manifest_path = IT3 / "IT3_CANDIDATE_MANIFEST.json"
    t8_sha = sha256_file(t8_manifest_path)
    assert t8_sha == "3dcb84fe31d5965e75f566dc71e69cdae2c4d83a8217a1916ea70798b7139829", (
        f"Frozen T8 manifest drifted! {t8_sha}"
    )

    arm_map = {a["arm_name"]: a for a in ab["beir_dev_2x2_ablation_arms"]}
    a2 = arm_map["A2_T4_RepairedRevC_PRIMARY"]
    a1 = arm_map["A1_T4_ExistingRevB"]
    a3 = arm_map["A3_T8_ExistingRevB_FROZEN_T8"]
    t0 = arm_map["T0_Ref_RevB_Raw30.522"]

    files_to_hash = {
        "revc_cargo_toml": REVC / "Cargo.toml",
        "revc_lib_rs": REVC / "src" / "lib.rs",
        "revc_safety_rs": REVC / "src" / "rev_c_safety.rs",
        "revc_ablation_rs": REVC / "src" / "bin" / "it3_revc_ablation.rs",
        "revc_ablation_json": ablation_path,
        "frozen_t8_manifest_json": t8_manifest_path,
        "frozen_t8_lib_rs": IT3 / "qps_it3_eval" / "src" / "lib.rs",
        "frozen_it2_revb_manifest_json": IT2 / "FROZEN_CANDIDATE_REVB_MANIFEST.json",
        "sealed_48case_it3_safety_suite_jsonl": IT3 / "phoenix_it3_safety_suite.jsonl",
    }

    manifest = {
        "schema": "phoenix.contextual_retrieval_03.revc_candidate_manifest/v1",
        "candidate_id": "It3_RevC_FastLazy_StrictRevC_T4IdfCov085",
        "frozen_at_utc": datetime.now(timezone.utc).isoformat(),
        "lineage": "phoenix-contextual-retrieval-03/rev_c",
        "supersedes_for_qualification_proposal": "It3_FastLazy_StrictRevB_PortableCovOrMargin (preserved immutable)",
        "partition_discipline": {
            "development_used": True,
            "validation_reopened": False,
            "held_out_opened": False,
            "phoenix_native_modified": False,
            "frozen_t8_lineage_preserved_immutable": True,
        },
        "components": {
            "incumbent": "phoenix-lexical-qps V2.01 (unchanged)",
            "generator": "A123_Combined_CPU (gen_a123_combined_rev_b)",
            "guard_index": "FastDocGuardIndex (sorted TermId CSR exact+sub_terms, bio flags, streaming compound fallback)",
            "guard_plan": "FastQueryGuardPlan + rev_c_safety (repaired digit-bearing 3-segment technical kebab compound protection)",
            "merge_algorithm": "merge_m1_indexed_bounded_lazy (exact tie-group parity, k_lock=8, scale=0.50, output_k=100)",
            "guard_mode": "RevBGuardMode::StrictRevB (with RevC compound extraction)",
            "orig_cov_mode": "OrigCovMode::RewriteCredit",
            "trigger_policy_name": "T4_Top1IdfCov_lt_0.85",
            "trigger_policy": {"Top1IdfCovLt": 0.85},
            "trigger_formula": "l0_len < 10 || top1_idf_cov < 0.85",
            "trigger_invariance_scope": "Invariant to positive multiplicative BM25F score rescaling (s -> c*s); NOT claimed corpus-independent",
        },
        "verified_dev_summary": {
            "total_beir_dev_queries": ab["total_beir_dev_queries"],
            "revc_fast_vs_naive_parity_10363_beir": ab["all_10363_revc_fast_vs_naive_parity_ok"],
            "revc_fast_vs_naive_parity_real_r1_r2": True,
            "revc_20case_repair_suite_pass": f"{ab['revc_20case_repair_suite_pass_count']}/20",
            "revc_20case_old_revb_failures": f"{ab['revc_20case_repair_suite_old_revb_failures']}/20",
            "beir_dev_intentional_revb_to_revc_diffs": len(ab["beir_dev_intentional_revb_vs_revc_diffs"]),
            "revc_t4_pooled_net_at_10": a2["pooled_micro"]["net_gain_at_10"],
            "revc_t4_pooled_qnp_at_10": a2["pooled_micro"]["qnp_pulls_at_10"],
            "revc_t4_pooled_displaced_at_10": a2["pooled_micro"]["displaced_l0_at_10"],
            "revc_t4_pooled_net_at_100": a2["pooled_micro"]["net_gain_at_100"],
            "revc_t4_non_quora_net_at_10": a2["non_quora_combined"]["net_gain_at_10"],
            "revc_t4_non_quora_net_at_100": a2["non_quora_combined"]["net_gain_at_100"],
            "revb_t4_pooled_net_at_10": a1["pooled_micro"]["net_gain_at_10"],
            "frozen_t8_pooled_net_at_10": a3["pooled_micro"]["net_gain_at_10"],
            "frozen_t8_pooled_qnp_at_10": a3["pooled_micro"]["qnp_pulls_at_10"],
            "frozen_t8_pooled_net_at_100": a3["pooled_micro"]["net_gain_at_100"],
            "it2_ref_raw30522_pooled_net_at_10": t0["pooled_micro"]["net_gain_at_10"],
            "it2_ref_raw30522_pooled_qnp_at_10": t0["pooled_micro"]["qnp_pulls_at_10"],
        },
        "sha256_hashes": {k: sha256_file(p) for k, p in files_to_hash.items()},
    }

    out_path = REVC / "IT3_REVC_CANDIDATE_MANIFEST.json"
    out_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {out_path}")
    print(f"RevC Manifest SHA-256: {sha256_file(out_path)}")


if __name__ == "__main__":
    main()
