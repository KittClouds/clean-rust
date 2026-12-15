#!/usr/bin/env python3
"""Pre-registration record builder for the single-shot RevB VALIDATION evaluation.
Runs strictly BEFORE opening VALIDATION. Verifies V1 and RevB frozen manifest immutability
and writes + hashes VALIDATION_PREREGISTRATION.json."""
from __future__ import annotations

import hashlib
import json
import subprocess
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
IT2_DIR = Path(__file__).resolve().parent
IT0_MANIFEST_PATH = ROOT / "experiments" / "phoenix-contextual-retrieval-00" / "artifacts" / "partition_manifest.json"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    v1_manifest_path = IT2_DIR / "FROZEN_CANDIDATE_MANIFEST.json"
    rev_b_manifest_path = IT2_DIR / "FROZEN_CANDIDATE_REVB_MANIFEST.json"

    v1_manifest = json.loads(v1_manifest_path.read_text(encoding="utf-8"))
    rev_b_manifest = json.loads(rev_b_manifest_path.read_text(encoding="utf-8"))
    part_manifest = json.loads(IT0_MANIFEST_PATH.read_text(encoding="utf-8"))

    # Verify every single V1 (22) and RevB (27) frozen hash is intact on disk before pre-registration
    for entry in v1_manifest["frozen_dependency_sha256"]:
        actual = sha256_file(ROOT / entry["path"])
        if actual != entry["sha256"]:
            raise RuntimeError(f"V1 immutability breach: {entry['path']}")
    for entry in rev_b_manifest["rev_b_dependency_sha256"]:
        actual = sha256_file(ROOT / entry["path"])
        if actual != entry["sha256"]:
            raise RuntimeError(f"RevB immutability breach: {entry['path']}")

    git_proc = subprocess.run(
        [
            "git",
            "-C",
            str(ROOT),
            "diff",
            "--name-only",
            "--",
            "phoenix-native",
            "experiments/phoenix-contextual-retrieval-00",
            "experiments/phoenix-contextual-retrieval-01",
            "experiments/ff-lfm3-09",
            "experiments/fabrique-runtime-00",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    protected_diff = [line.strip() for line in git_proc.stdout.splitlines() if line.strip()]
    if protected_diff:
        raise RuntimeError(f"Protected directory modified: {protected_diff}")

    prereg = {
        "schema": "phoenix.contextual_retrieval_02.validation_preregistration/v1",
        "preregistered_at_utc": datetime.now(timezone.utc).isoformat(),
        "authorization": "Neon | QPS RevB Single-Shot VALIDATION Authorization",
        "execution_status_at_preregistration": {
            "validation_opened": False,
            "held_out_opened": False,
            "phoenix_native_modified": False,
            "v1_22_hashes_verified_intact": True,
            "rev_b_27_hashes_verified_intact": True,
        },
        "frozen_lineage_hashes": {
            "v1_manifest_path": "experiments/phoenix-contextual-retrieval-02/FROZEN_CANDIDATE_MANIFEST.json",
            "v1_manifest_sha256": sha256_file(v1_manifest_path),
            "rev_b_manifest_path": "experiments/phoenix-contextual-retrieval-02/FROZEN_CANDIDATE_REVB_MANIFEST.json",
            "rev_b_manifest_sha256": sha256_file(rev_b_manifest_path),
            "partition_manifest_sha256": sha256_file(IT0_MANIFEST_PATH),
            "src_lib_rs_sha256": sha256_file(IT2_DIR / "qps_alt_eval" / "src" / "lib.rs"),
            "src_rev_b_safety_rs_sha256": sha256_file(IT2_DIR / "qps_alt_eval" / "src" / "rev_b_safety.rs"),
            "corpus_lexicon_sha256": sha256_file(IT2_DIR / "cache" / "corpus_lexicon.json"),
        },
        "partition_scope": {
            "evaluated_partition": "VALIDATION (hash buckets 60..79 from partition_manifest.json)",
            "expected_validation_query_counts": {
                ds: meta["partition_query_counts"]["VALIDATION"]
                for ds, meta in part_manifest["selected_corpora"].items()
            },
            "held_out_partition_policy": "STRICTLY_UNOPENED (hash buckets 80..99 never materialized, scored, or inspected)",
        },
        "frozen_comparison_arms": {
            "incumbent": {
                "name": "L0_literal",
                "engine": "Unchanged phoenix-lexical-qps V2.01 (MAXIMUM_QUERY_GROUPS=128, TOP_K=100)",
            },
            "primary_candidate": {
                "name": "RevB_Strict_OrigCov_RewriteCredit",
                "guard_mode": "RevBGuardMode::StrictRevB",
                "orig_cov_mode": "OrigCovMode::RewriteCredit",
                "generator": "gen_a123_combined_rev_b (frozen Rust A123_Combined_CPU)",
                "merge_policy": "M1_LockTopP",
                "k_lock": 8,
                "scale": 0.50,
                "trigger": "l0_hits.len() < 10 || l0_top1_score < 30.522",
            },
            "diagnostic_companion": {
                "name": "RevB_BioConsistentScoped_OrigCov_RewriteCredit",
                "guard_mode": "RevBGuardMode::BioConsistentScoped",
                "orig_cov_mode": "OrigCovMode::RewriteCredit",
                "generator": "gen_a123_combined_rev_b (frozen Rust A123_Combined_CPU)",
                "merge_policy": "M1_LockTopP",
                "k_lock": 8,
                "scale": 0.50,
                "trigger": "l0_hits.len() < 10 || l0_top1_score < 30.522",
                "role_restriction": "Diagnostic of the audited biomedical lexical-equivalence route only; NOT an alternative candidate selectable after observing VALIDATION results.",
            },
        },
        "primary_qualification_criteria": {
            "evaluated_on": "Primary arm RevB_Strict_OrigCov_RewriteCredit vs L0_literal on VALIDATION",
            "criteria": [
                {
                    "id": "C1_positive_aggregate_net_at_10",
                    "rule": "aggregate_net_gain_at_10 > 0",
                },
                {
                    "id": "C2_positive_aggregate_net_at_100",
                    "rule": "aggregate_net_gain_at_100 > 0",
                },
                {
                    "id": "C3_positive_aggregate_hit_at_10",
                    "rule": "aggregate_hit_at_10(RevB_Strict) > aggregate_hit_at_10(L0_literal)",
                },
                {
                    "id": "C4_non_quora_combined_non_negative",
                    "rule": "non_quora_combined_net_gain_at_10 >= 0 AND non_quora_combined_net_gain_at_100 >= 0 (across arguana + trec-covid + scidocs)",
                },
                {
                    "id": "C5_zero_safety_suite_regressions",
                    "rule": "0 newly introduced protected-ID or original-coverage adversarial failures on existing 36-case adversarial suite and 12 negative targeted counterexamples",
                },
            ],
        },
        "mandatory_reporting_obligations": [
            "Per-corpus (arguana, quora, trec-covid, scidocs), non-Quora combined, macro-average across corpora, and pooled micro aggregate metrics.",
            "Query count and trigger rate.",
            "Relevant recoveries, L0 displacements, and net gains @10 and @100.",
            "qnp @10 and @100, qnp admissions per query, and qnp admissions per recovered relevant document (without claiming universal precision from incomplete qrels).",
            "Hit@10, Recall@10, Recall@32, Recall@100, and MRR@10.",
            "Guard checks and rejections (total, by protected ID, by original-query coverage floor, queries with rejection).",
            "End-to-end median, p95, p99 latency for L0_literal and both RevB arms (pooled and per-corpus).",
            "Stage 3 (guard + merge) median, p95, p99 latency separately (pooled and per-corpus), explicitly reporting the SciDocs long-document regression.",
            "Explicitly state if a favorable pooled aggregate result is dominated by Quora.",
        ],
        "explicit_claim_limitations": [
            "Does not establish cross-domain improvement on long queries.",
            "Does not establish scale-invariant trigger behavior.",
            "Does not establish production latency suitability for long documents.",
            "Does not establish general semantic role, polarity, or contradiction safety.",
            "Does not establish governed factual correctness.",
            "Does not authorize modifying phoenix-native/.",
        ],
        "stop_rule": "Run exactly once. Archive all outputs, source/configuration hashes, per-corpus measurements, and execution receipts. Do not change parameters after observing VALIDATION, rerun to select a winner, open HELD_OUT, or modify QPS V2.01. Report the result whether it passes or fails.",
    }

    out_path = IT2_DIR / "VALIDATION_PREREGISTRATION.json"
    out_path.write_text(json.dumps(prereg, indent=2), encoding="utf-8")
    prereg_sha = sha256_file(out_path)
    (IT2_DIR / "VALIDATION_PREREGISTRATION.sha256").write_text(
        f"{prereg_sha}  VALIDATION_PREREGISTRATION.json\n", encoding="utf-8"
    )
    print(f"Wrote {out_path}")
    print(f"VALIDATION_PREREGISTRATION.json SHA-256: {prereg_sha}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
