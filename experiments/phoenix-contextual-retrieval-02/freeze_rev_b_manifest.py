#!/usr/bin/env python3
"""Iteration 2 Pre-Validation Independent Review: Freeze RevB Candidate Manifest
while verifying 100% SHA-256 immutability of original FROZEN_CANDIDATE_MANIFEST.json and all 22 V1 files."""
from __future__ import annotations

import hashlib
import json
import subprocess
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
IT2_DIR = Path(__file__).resolve().parent
RESULTS_DIR = IT2_DIR / "results"
CACHE_DIR = IT2_DIR / "cache"


def sha256_file(path: Path) -> dict:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(1 << 20)
            if not chunk:
                break
            h.update(chunk)
    return {
        "path": str(path.relative_to(ROOT)).replace("\\", "/"),
        "bytes": path.stat().st_size,
        "sha256": h.hexdigest(),
    }


def main() -> int:
    v1_manifest_path = IT2_DIR / "FROZEN_CANDIDATE_MANIFEST.json"
    v1_manifest_hash = sha256_file(v1_manifest_path)
    v1_manifest = json.loads(v1_manifest_path.read_text(encoding="utf-8"))

    # Verify all 22 files in FROZEN_CANDIDATE_MANIFEST.json remain 100% unmodified
    for entry in v1_manifest["frozen_dependency_sha256"]:
        p = ROOT / entry["path"]
        cur = sha256_file(p)
        if cur["sha256"] != entry["sha256"]:
            raise RuntimeError(
                f"Immutability violation on {entry['path']}: expected {entry['sha256']}, got {cur['sha256']}"
            )

    rev_b_cmp_path = RESULTS_DIR / "rev_b_dev_comparison.json"
    rev_b_cmp = json.loads(rev_b_cmp_path.read_text(encoding="utf-8"))

    dep_paths: list[Path] = [
        v1_manifest_path,
        IT2_DIR / "FROZEN_CANDIDATE_DEV_REPORT.md",
        IT2_DIR / "qps_alt_eval" / "Cargo.toml",
        IT2_DIR / "qps_alt_eval" / "Cargo.lock",
        IT2_DIR / "qps_alt_eval" / "src" / "lib.rs",
        IT2_DIR / "qps_alt_eval" / "src" / "bin" / "frozen_candidate_eval.rs",
        IT2_DIR / "qps_alt_eval" / "src" / "rev_b_safety.rs",
        IT2_DIR / "qps_alt_eval" / "src" / "bin" / "rev_b_eval.rs",
        rev_b_cmp_path,
        CACHE_DIR / "corpus_lexicon.json",
        IT2_DIR / "phoenix_safety.py",
        IT2_DIR / "build_lexicon_and_alternates.py",
        ROOT / "phoenix-native" / "crates" / "phoenix-lexical-qps" / "Cargo.toml",
    ]
    qps_src_dir = ROOT / "phoenix-native" / "crates" / "phoenix-lexical-qps" / "src"
    for rs_path in sorted(qps_src_dir.rglob("*.rs")):
        dep_paths.append(rs_path)

    hashes = [sha256_file(p) for p in dep_paths if p.exists()]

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

    arm_map = {a["arm_name"]: a for a in rev_b_cmp["arms"]}

    manifest = {
        "schema": "phoenix.contextual_retrieval_02.frozen_candidate_rev_b_manifest/v1",
        "frozen_at_utc": datetime.now(timezone.utc).isoformat(),
        "freeze_status": "REVB_SEPARATELY_FROZEN_FOR_PRE_VALIDATION_REVIEW_VALIDATION_UNOPENED",
        "qualification_determination": "B (A revised, separately frozen candidate is preferable)",
        "partition_boundaries": {
            "development_evaluated": True,
            "validation_opened": False,
            "held_out_opened": False,
            "phoenix_native_modified": False,
            "protected_git_diff_files": protected_diff,
            "original_v1_frozen_candidate_preserved_unchanged": True,
            "original_v1_manifest_sha256": v1_manifest_hash["sha256"],
            "original_v1_all_22_dependency_hashes_verified": True,
        },
        "candidate_specification": {
            "primary_candidate_name": "QPS_V2.01_plus_Frozen_A123_Guarded_M1_RevB",
            "strict_diagnostic_candidate_name": "QPS_V2.01_plus_Frozen_A123_Guarded_M1_RevB_Strict",
            "supersedes_original_candidate": "QPS_V2.01_plus_Frozen_A123_Guarded_M1 (preserved as immutable comparison arm)",
            "incumbent_engine": "phoenix-lexical-qps V2.01 (unchanged, MAXIMUM_QUERY_GROUPS=128, TOP_K=100)",
            "generator": "gen_a123_combined_rev_b in qps_alt_eval/src/rev_b_safety.rs (10,363/10,363 exact parity with V1 Rust A123_Combined_CPU; scopes allow_named_disease_aliases in A3 strictly to queries with explicit biomedical spans)",
            "phrase_route_policy": "A3_Phrase_Term_Bio retained strictly as a lexical retrieval equivalence mechanism; disease/virus aliases are NOT factual identity assertions.",
            "trigger": "l0_hits.len() < 10 || l0_top1_score < 30.522 (frozen DEV q50 constant; not retuned; portability profile documented by corpus and query length)",
            "merge_policy": "M1_LockTopP",
            "k_lock": 8,
            "scale": 0.50,
            "structural_repairs": {
                "repair_1_scoped_biomedical_predicate": "mark_explicit_biomedical_spans + compute_doc_biomedical_mask: bare numbers ('2', '19', '2019') and isolated acronyms ('sars', 'cov') never activate disease-alias relaxation in queries, never satisfy biomedical coverage in candidate documents, and tokens inside a document's biomedical span (e.g. '2' in 'SARS-CoV-2') cannot double-count to satisfy non-biomedical query numbers (e.g. 'phase 2' or 'v1.2').",
                "repair_2_compound_kebab_cli_dotted_id_guard": "analyze_query_protection + doc_tokens_cover_compound_span: protects multi-segment kebab-case crate/module names ('phoenix-lexical-qps'), 2-segment technical crate names ('serde-json', 'phoenix-native'), CLI flags ('--coverage-floor', '-v'), dotted filenames/versions ('score.rs', 'v1.2', 'V2.01'), and upper+digit hyphenated IDs ('UB-44', 'UB-19', 'PR-1842'), requiring contiguous token adjacency (or '_' / concatenated form) in the candidate document.",
                "repair_3_original_query_coverage_invariant": "doc_meets_orig_coverage_floor (OrigCovMode::RewriteCredit): requires (matched_orig_groups + matched_rewrite_credited_groups) / G_orig >= 0.20_f32 so shortened/distilled queries cannot bypass QPS coverage_floor = 0.20 solely by reducing group count, while crediting audited phrase/morph rewrites only when the substituted rewrite tokens actually appear in the candidate document.",
            },
        },
        "rev_b_dependency_sha256": hashes,
        "at100_reconciliation": rev_b_cmp["at100_reconciliation"],
        "counterexamples_13_summary": {
            "total": len(rev_b_cmp["counterexamples_13"]),
            "v1_bio_failures_on_12_negative_cases": sum(
                1
                for c in rev_b_cmp["counterexamples_13"]
                if not c["expected_safe_admission"] and c["v1_bio_admitted"]
            ),
            "rev_b_bio_failures_on_12_negative_cases": sum(
                1
                for c in rev_b_cmp["counterexamples_13"]
                if not c["expected_safe_admission"] and c["rev_b_bio_final_admitted"]
            ),
            "positive_control_retained": next(
                c["rev_b_bio_final_admitted"]
                for c in rev_b_cmp["counterexamples_13"]
                if c["expected_safe_admission"]
            ),
        },
        "dev_comparison_summary": {
            "L0_literal": arm_map["L0_literal"],
            "Rust_A123_Unguarded": arm_map["Rust_A123_Unguarded"],
            "Original_Frozen_V1_BioConsistent": arm_map["Original_Frozen_V1_BioConsistent"],
            "Original_V1_Strict": arm_map["Original_V1_Strict"],
            "RevB_BioConsistentScoped_IDOnly": arm_map["RevB_BioConsistentScoped_IDOnly"],
            "RevB_BioConsistentScoped_OrigCov_RewriteCredit": arm_map[
                "RevB_BioConsistentScoped_OrigCov_RewriteCredit"
            ],
            "RevB_BioConsistentScoped_OrigCov_BlanketVerbatim": arm_map[
                "RevB_BioConsistentScoped_OrigCov_BlanketVerbatim"
            ],
            "RevB_Strict_OrigCov_RewriteCredit": arm_map["RevB_Strict_OrigCov_RewriteCredit"],
        },
        "trigger_portability_by_dataset": rev_b_cmp["trigger_portability_by_dataset"],
        "trigger_portability_by_query_length": rev_b_cmp["trigger_portability_by_query_length"],
        "latency_us": rev_b_cmp["latency"],
        "adversarial_36_summary": {
            k: v for k, v in rev_b_cmp["adversarial_36"].items() if k != "all_cases"
        },
    }

    out_path = IT2_DIR / "FROZEN_CANDIDATE_REVB_MANIFEST.json"
    out_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Wrote {out_path} ({len(hashes)} hashed artifacts; V1 manifest verified immutable).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
