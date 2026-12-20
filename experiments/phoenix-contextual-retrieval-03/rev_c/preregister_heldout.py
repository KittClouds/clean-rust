#!/usr/bin/env python3
"""Write and seal the immutable HELD_OUT preregistration record BEFORE opening HELD_OUT."""
from __future__ import annotations

import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
IT0_ARTIFACTS = ROOT / "experiments" / "phoenix-contextual-retrieval-00" / "artifacts"
IT2_DIR = ROOT / "experiments" / "phoenix-contextual-retrieval-02"
IT3_DIR = ROOT / "experiments" / "phoenix-contextual-retrieval-03"
REVC_DIR = IT3_DIR / "rev_c"
EXE_PATH = Path(r"D:\cargo-targets\phoenix-contextual-retrieval-00-probe\release\it3_revc_heldout_eval.exe")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(4 * 1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    # Assert HELD_OUT has NOT been materialized or evaluated yet
    cohort_path = REVC_DIR / "cache" / "heldout_queries_and_qrels.json"
    result_path = REVC_DIR / "results" / "it3_revc_heldout_eval.json"
    if cohort_path.exists() or result_path.exists():
        raise RuntimeError("HELD_OUT cohort or result already exists; preregistration must precede opening HELD_OUT!")
    if not EXE_PATH.is_file():
        raise RuntimeError(f"Compiled frozen release executable missing: {EXE_PATH}")

    # Verify frozen RevC manifest and frozen T8 manifest are intact
    revc_manifest_path = REVC_DIR / "IT3_REVC_CANDIDATE_MANIFEST.json"
    revc_manifest_sha = sha256_file(revc_manifest_path)
    assert revc_manifest_sha == "07eb9a2310bfe9ca4a36c81e3c09c28554516ca076790fd8f6183efa41520a1b", (
        f"RevC manifest hash mismatch: {revc_manifest_sha}"
    )

    files_to_hash = {
        "revc_candidate_manifest_json": revc_manifest_path,
        "revc_cargo_toml": REVC_DIR / "Cargo.toml",
        "revc_cargo_lock": REVC_DIR / "Cargo.lock",
        "revc_lib_rs": REVC_DIR / "src" / "lib.rs",
        "revc_safety_rs": REVC_DIR / "src" / "rev_c_safety.rs",
        "heldout_eval_bin_rs": REVC_DIR / "src" / "bin" / "it3_revc_heldout_eval.rs",
        "heldout_eval_compiled_release_exe": EXE_PATH,
        "materialize_heldout_cohort_py": REVC_DIR / "materialize_heldout_cohort.py",
        "frozen_corpus_lexicon_json": IT2_DIR / "cache" / "corpus_lexicon.json",
        "frozen_partition_manifest_json": IT0_ARTIFACTS / "partition_manifest.json",
        "frozen_it3_t8_manifest_json": IT3_DIR / "IT3_CANDIDATE_MANIFEST.json",
        "frozen_it2_revb_manifest_json": IT2_DIR / "FROZEN_CANDIDATE_REVB_MANIFEST.json",
        "frozen_qps_alt_eval_lib_rs": IT2_DIR / "qps_alt_eval" / "src" / "lib.rs",
        "frozen_rev_b_safety_rs": IT2_DIR / "qps_alt_eval" / "src" / "rev_b_safety.rs",
        "frozen_phoenix_qps_cargo_toml": ROOT / "phoenix-native" / "crates" / "phoenix-lexical-qps" / "Cargo.toml",
        "frozen_phoenix_qps_lib_rs": ROOT / "phoenix-native" / "crates" / "phoenix-lexical-qps" / "src" / "lib.rs",
        "sealed_48case_it3_safety_suite_jsonl": IT3_DIR / "phoenix_it3_safety_suite.jsonl",
        "pinned_36case_it0_safety_suite_jsonl": IT0_ARTIFACTS / "phoenix_dev_adversarial_suite.jsonl",
    }

    prereg = {
        "schema": "phoenix.contextual_retrieval_03.heldout_preregistration/v1",
        "preregistered_at_utc": datetime.now(timezone.utc).isoformat(),
        "authorization": "Single-shot HELD_OUT confirmation of frozen It3_RevC_FastLazy_StrictRevC_T4IdfCov085",
        "held_out_opened_at_preregistration": False,
        "arms": {
            "incumbent": "L0_literal (unchanged phoenix-lexical-qps V2.01)",
            "primary": "It3_RevC_FastLazy_StrictRevC_T4IdfCov085",
            "diagnostic_non_selectable": "T0_Ref_It2_RevB_Raw30.522 (validated Iteration 2 RevB-Strict, fixed and non-selectable)",
        },
        "frozen_configuration": {
            "generator": "A123_Combined_CPU (gen_a123_combined_rev_b)",
            "trigger": "l0_len < 10 || top1_idf_cov < 0.85",
            "trigger_property": "Invariant to positive multiplicative BM25F score rescaling (s -> c*s); NOT claimed corpus-independent",
            "merge": "M1_LockTopP, k_lock=8, scale=0.50, output_k=100 (merge_m1_indexed_bounded_lazy)",
            "safety": "Frozen RevC compound protection (rev_c_safety.rs) + OrigCovMode::RewriteCredit",
        },
        "primary_scientific_question": (
            "Question A: Does RevC reproduce the previously validated short-query retrieval improvement "
            "while preserving exact guarded merge behavior and eliminating the long-document Stage 3 performance regression?"
        ),
        "preregistered_qualification_criteria": {
            "C1": "Positive pooled net relevant @10 versus L0 (net@10 > 0).",
            "C2": "Positive pooled net relevant @100 versus L0 (net@100 > 0).",
            "C3": "Positive pooled Hit@10 improvement versus L0 (dHit@10 > 0).",
            "C4": "Non-negative combined net relevant @10 and @100 across ArguAna, TREC-COVID, and SciDocs (nq_net@10 >= 0 && nq_net@100 >= 0); report each corpus independently with exact query counts and small-sample uncertainty.",
            "C5": "Zero fast-versus-naive RevC ranking mismatches on HELD_OUT, and Stage 3 Lazy100 median < 100 us for each corpus with triggered queries (zero-trigger corpora reported as N/A for Stage 3).",
            "C6": "Zero regressions on the pinned 20-case RevC, 48-case It3, and 36-case It0 safety regression suites (which do not establish unseen semantic safety).",
        },
        "claim_ceiling": {
            "may_establish": "Bounded HELD_OUT replication of the QPS CPU retrieval composition under Question A.",
            "does_not_establish": [
                "Improved long-paragraph ArguAna retrieval",
                "Corpus-independent triggering",
                "Document-level role or polarity entailment",
                "Complete semantic relevance or factual support",
                "Production reliability under all corpus sizes",
                "Authorization to change phoenix-native/",
            ],
        },
        "hard_stop_commitments": {
            "single_shot_only": True,
            "no_post_heldout_tuning_or_selection": True,
            "mark_beir_heldout_permanently_consumed": True,
            "preserve_phoenix_native_and_prior_frozen_candidates": True,
        },
        "frozen_sha256_hashes": {k: sha256_file(p) for k, p in files_to_hash.items()},
    }

    prereg_path = REVC_DIR / "HELDOUT_PREREGISTRATION.json"
    prereg_path.write_text(json.dumps(prereg, indent=2) + "\n", encoding="utf-8")
    prereg_sha = sha256_file(prereg_path)
    (REVC_DIR / "HELDOUT_PREREGISTRATION.sha256").write_text(
        f"{prereg_sha}  HELDOUT_PREREGISTRATION.json\n", encoding="utf-8"
    )
    print(f"Wrote {prereg_path}")
    print(f"HELDOUT_PREREGISTRATION SHA-256: {prereg_sha}")
    print(f"Compiled EXE SHA-256:            {prereg['frozen_sha256_hashes']['heldout_eval_compiled_release_exe']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
