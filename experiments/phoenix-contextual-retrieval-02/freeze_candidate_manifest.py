#!/usr/bin/env python3
"""Iteration 2 Candidate Freeze Manifest builder: hashes all frozen Rust code, lexicon, and safety deps
and compiles audited DEVELOPMENT comparison & adversarial receipts prior to VALIDATION authorization."""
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
    parity = json.loads((RESULTS_DIR / "frozen_generator_parity.json").read_text(encoding="utf-8"))
    dev_eval = json.loads((RESULTS_DIR / "frozen_candidate_dev_eval.json").read_text(encoding="utf-8"))
    r1 = json.loads((RESULTS_DIR / "round1_cpu_alts.json").read_text(encoding="utf-8"))
    r1_a123 = next(a for a in r1["arms"] if a["arm"] == "A123_Combined_CPU")
    r1_b1000 = next(m["point"] for m in r1_a123["matched_budgets"] if m["budget_max_qnp_at_10"] == 1000)

    # Collect exact files to hash cleanly
    dep_paths: list[Path] = [
        IT2_DIR / "qps_alt_eval" / "Cargo.toml",
        IT2_DIR / "qps_alt_eval" / "Cargo.lock",
        IT2_DIR / "qps_alt_eval" / "src" / "lib.rs",
        IT2_DIR / "qps_alt_eval" / "src" / "bin" / "frozen_candidate_eval.rs",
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

    arm_map = {a["arm_name"]: a for a in dev_eval["arms"]}
    fr = arm_map["Frozen_A123_Guarded_BioConsistent"]
    ug = arm_map["Rust_A123_Unguarded"]
    st = arm_map["Diagnostic_A123_Guarded_Strict"]
    l0 = arm_map["L0_literal"]

    manifest = {
        "schema": "phoenix.contextual_retrieval_02.frozen_candidate_manifest/v1",
        "frozen_at_utc": datetime.now(timezone.utc).isoformat(),
        "freeze_status": "FROZEN_FOR_PRE_VALIDATION_REVIEW_VALIDATION_UNOPENED",
        "partition_boundaries": {
            "development_evaluated": True,
            "validation_opened": False,
            "held_out_opened": False,
            "phoenix_native_modified": False,
            "protected_git_diff_files": protected_diff,
        },
        "candidate_specification": {
            "name": "QPS_V2.01_plus_Frozen_A123_Guarded_M1",
            "incumbent_engine": "phoenix-lexical-qps V2.01 (unchanged, MAXIMUM_QUERY_GROUPS=128, TOP_K=100)",
            "generator": "A123_Combined_CPU (Rust port in qps_alt_eval/src/lib.rs: dedup(a3_bio[:1] + a2_salient[:2] + a1_morph[:1])[:2])",
            "phrase_route_policy": "A3_Phrase_Term_Bio retained strictly as a lexical retrieval equivalence mechanism; disease/virus aliases are NOT factual identity assertions.",
            "trigger": "l0_hits.len() < 10 || l0_top1_score < 30.522 (DEV-derived q50 constant)",
            "merge_policy": "M1_LockTopP",
            "k_lock": 8,
            "scale": 0.50,
            "admission_guard": {
                "mechanism": "prot_tokens_in_doc (online document-text scan of original query protected IDs/versions/numbers before admitting alt hits into merge)",
                "primary_mode": "BioConsistent",
                "diagnostic_mode": "Strict",
                "scope_note": "Eliminates protected-ID/no-result coverage_floor bypasses; does NOT independently resolve semantic role reversals or missing domain nouns.",
            },
        },
        "frozen_dependency_sha256": hashes,
        "generator_parity_receipt": parity,
        "dev_comparison_receipt": {
            "total_dev_queries": dev_eval["total_dev_queries"],
            "pre_guard_python_round1_a123_b1000": {
                "queries_triggered": r1_b1000["queries_triggered"],
                "net_gain_at_10": r1_b1000["net_gain_at_10"],
                "recovered_rel_at_10": r1_b1000["recovered_rel_at_10"],
                "displaced_l0_at_10": r1_b1000["displaced_l0_at_10"],
                "qnp_pulls_at_10": r1_b1000["qnp_pulls_at_10"],
                "net_gain_at_100": r1_b1000["net_gain_at_100"],
                "hit_at_10": r1_b1000["hit_at_10"],
                "recall_at_100": r1_b1000["recall_at_100"],
                "mrr_at_10": r1_b1000["mrr_at_10"],
            },
            "l0_literal": l0,
            "rust_a123_unguarded": ug,
            "frozen_a123_guarded_bioconsistent": fr,
            "diagnostic_a123_guarded_strict": st,
            "guard_impact_on_dev": {
                "bioconsistent_vs_unguarded_net10_delta": fr["net_gain_at_10"] - ug["net_gain_at_10"],
                "bioconsistent_vs_unguarded_qnp10_delta": fr["qnp_pulls_at_10"] - ug["qnp_pulls_at_10"],
                "strict_vs_unguarded_net10_delta": st["net_gain_at_10"] - ug["net_gain_at_10"],
                "strict_vs_unguarded_qnp10_delta": st["qnp_pulls_at_10"] - ug["qnp_pulls_at_10"],
            },
        },
        "end_to_end_rust_latency": dev_eval["latency"],
        "adversarial_36_summary": {
            k: v
            for k, v in dev_eval["adversarial_36"].items()
            if k not in ("all_cases", "semantic_cases_separate_inspection")
        },
    }

    out_path = IT2_DIR / "FROZEN_CANDIDATE_MANIFEST.json"
    out_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote frozen candidate manifest ({len(hashes)} hashed artifacts) to {out_path}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())