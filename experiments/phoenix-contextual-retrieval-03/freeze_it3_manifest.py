#!/usr/bin/env python3
"""Freeze the Iteration 3 DEV candidate manifest BEFORE running the sealed 48-case safety suite."""

import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
IT3 = ROOT / "experiments" / "phoenix-contextual-retrieval-03"
IT2 = ROOT / "experiments" / "phoenix-contextual-retrieval-02"


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> None:
    bench_path = IT3 / "results" / "it3_dev_bench.json"
    bench = json.loads(bench_path.read_text(encoding="utf-8"))
    assert bench["priority1_all_10363_exact_parity_verified"] is True, (
        "Cannot freeze candidate without 100% bit-for-bit parity across all 10,363 DEV queries!"
    )

    suite_path = IT3 / "phoenix_it3_safety_suite.jsonl"
    suite_sha_expected = (IT3 / "phoenix_it3_safety_suite.sha256").read_text(encoding="utf-8").strip().split()[0]
    suite_sha_actual = sha256_file(suite_path)
    assert suite_sha_actual == suite_sha_expected, (
        f"Sealed safety suite hash mismatch: {suite_sha_actual} != {suite_sha_expected}"
    )

    safety_out = IT3 / "results" / "it3_independent_safety_eval.json"
    assert not safety_out.exists(), (
        "Independent safety eval output already exists! Candidate must be frozen BEFORE running safety suite."
    )

    selected_policy_name = "T8_Comp_IdfCov0.85_Or_Ratio1.45"
    selected_pol = next(
        p for p in bench["priority2_trigger_policies"] if p["policy_name"] == selected_policy_name
    )
    ref_pol = next(
        p for p in bench["priority2_trigger_policies"] if p["policy_name"] == "T0_Ref_RevBStrict_RawLt30.522_FastLat"
    )

    files_to_hash = {
        "it3_cargo_toml": IT3 / "qps_it3_eval" / "Cargo.toml",
        "it3_lib_rs": IT3 / "qps_it3_eval" / "src" / "lib.rs",
        "it3_dev_bench_rs": IT3 / "qps_it3_eval" / "src" / "bin" / "it3_dev_bench.rs",
        "it3_dev_bench_json": bench_path,
        "it2_ref_qps_alt_eval_lib_rs": IT2 / "qps_alt_eval" / "src" / "lib.rs",
        "it2_ref_rev_b_safety_rs": IT2 / "qps_alt_eval" / "src" / "rev_b_safety.rs",
        "it2_ref_rev_b_manifest_json": IT2 / "FROZEN_CANDIDATE_REVB_MANIFEST.json",
        "sealed_it3_safety_suite_jsonl": suite_path,
    }

    manifest = {
        "schema": "phoenix.contextual_retrieval_03.candidate_manifest/v1",
        "candidate_id": "It3_FastLazy_StrictRevB_PortableCovOrMargin",
        "frozen_at_utc": datetime.now(timezone.utc).isoformat(),
        "lineage": "phoenix-contextual-retrieval-03",
        "partition_discipline": {
            "development_used": True,
            "validation_reopened": False,
            "held_out_opened": False,
            "it3_48case_safety_suite_status": "SEALED_AND_UNRUN_AT_FREEZE_TIME",
            "it3_48case_safety_suite_sha256": suite_sha_actual,
        },
        "components": {
            "incumbent": "phoenix-lexical-qps V2.01 (unchanged)",
            "reference_arm": "RevB_Strict_OrigCov_RewriteCredit (l0_top1 < 30.522)",
            "generator": "A123_Combined_CPU (gen_a123_combined_rev_b)",
            "guard_index": "FastDocGuardIndex (sorted TermId CSR exact+sub_terms, bio flags, streaming compound fallback)",
            "merge_algorithm": "merge_m1_indexed_bounded_lazy (exact tie-group parity, k_lock=8, scale=0.50, output_k=100)",
            "guard_mode": "RevBGuardMode::StrictRevB",
            "orig_cov_mode": "OrigCovMode::RewriteCredit",
            "trigger_policy_name": selected_policy_name,
            "trigger_policy": selected_pol["policy"],
            "trigger_formula": "l0_len < 10 || top1_idf_cov < 0.85 || top1_to_top10_ratio < 1.45",
        },
        "verified_dev_summary": {
            "total_dev_queries": bench["total_dev_queries"],
            "exact_bit_for_bit_parity_10363_beir": bench["priority1_all_10363_exact_parity_verified"],
            "exact_bit_for_bit_parity_120_multipage_phoenix": (
                bench["priority1_multipage_phoenix_bench"]["exact_top100_parity_eager_mismatches"] == 0
                and bench["priority1_multipage_phoenix_bench"]["exact_top100_parity_lazy100_mismatches"] == 0
                and bench["priority1_multipage_phoenix_bench"]["exact_top10_parity_lazy10_mismatches"] == 0
            ),
            "selected_pooled_net_at_10": selected_pol["pooled_micro"]["net_gain_at_10"],
            "selected_pooled_qnp_at_10": selected_pol["pooled_micro"]["qnp_pulls_at_10"],
            "selected_pooled_net_at_100": selected_pol["pooled_micro"]["net_gain_at_100"],
            "selected_non_quora_net_at_10": selected_pol["non_quora_combined"]["net_gain_at_10"],
            "selected_non_quora_net_at_100": selected_pol["non_quora_combined"]["net_gain_at_100"],
            "ref_revb_pooled_net_at_10": ref_pol["pooled_micro"]["net_gain_at_10"],
            "ref_revb_pooled_qnp_at_10": ref_pol["pooled_micro"]["qnp_pulls_at_10"],
            "ref_revb_pooled_net_at_100": ref_pol["pooled_micro"]["net_gain_at_100"],
            "ref_revb_non_quora_net_at_10": ref_pol["non_quora_combined"]["net_gain_at_10"],
            "ref_revb_non_quora_net_at_100": ref_pol["non_quora_combined"]["net_gain_at_100"],
        },
        "sha256_hashes": {k: sha256_file(p) for k, p in files_to_hash.items()},
    }

    out_path = IT3 / "IT3_CANDIDATE_MANIFEST.json"
    out_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {out_path}")
    print(f"Manifest SHA-256: {sha256_file(out_path)}")


if __name__ == "__main__":
    main()
