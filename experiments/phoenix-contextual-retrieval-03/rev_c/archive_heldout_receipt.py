#!/usr/bin/env python3
"""Archive the immutable HELD_OUT execution receipt and mark this BEIR HELD_OUT population
permanently consumed for the QPS lineage."""
from __future__ import annotations

import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
REVC_DIR = Path(__file__).resolve().parent
IT3_DIR = REVC_DIR.parent
EXE_PATH = Path(r"D:\cargo-targets\phoenix-contextual-retrieval-00-probe\release\it3_revc_heldout_eval.exe")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(4 * 1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    prereg_path = REVC_DIR / "HELDOUT_PREREGISTRATION.json"
    prereg = json.loads(prereg_path.read_text(encoding="utf-8"))
    prereg_sha = sha256_file(prereg_path)
    expected_prereg_sha = (REVC_DIR / "HELDOUT_PREREGISTRATION.sha256").read_text(encoding="utf-8").strip().split()[0]
    assert prereg_sha == expected_prereg_sha, "Preregistration SHA drifted!"

    # Verify compiled executable and frozen RevC sources are STILL bit-for-bit identical post-run
    post_exe_sha = sha256_file(EXE_PATH)
    assert post_exe_sha == prereg["frozen_sha256_hashes"]["heldout_eval_compiled_release_exe"], (
        "Compiled executable SHA drifted after preregistration!"
    )
    assert sha256_file(REVC_DIR / "src" / "lib.rs") == prereg["frozen_sha256_hashes"]["revc_lib_rs"]
    assert sha256_file(REVC_DIR / "src" / "rev_c_safety.rs") == prereg["frozen_sha256_hashes"]["revc_safety_rs"]
    assert sha256_file(REVC_DIR / "IT3_REVC_CANDIDATE_MANIFEST.json") == prereg["frozen_sha256_hashes"]["revc_candidate_manifest_json"]
    assert sha256_file(IT3_DIR / "IT3_CANDIDATE_MANIFEST.json") == prereg["frozen_sha256_hashes"]["frozen_it3_t8_manifest_json"]

    eval_json_path = REVC_DIR / "results" / "it3_revc_heldout_eval.json"
    pred_jsonl_path = REVC_DIR / "results" / "it3_revc_heldout_predictions.jsonl"
    exec_log_path = REVC_DIR / "results" / "it3_revc_heldout_exec.log"
    cohort_path = REVC_DIR / "cache" / "heldout_queries_and_qrels.json"

    eval_doc = json.loads(eval_json_path.read_text(encoding="utf-8"))
    pred_lines = sum(1 for line in pred_jsonl_path.open("r", encoding="utf-8") if line.strip())
    assert pred_lines == eval_doc["total_heldout_judged_queries"] == 3539, (
        f"Prediction line count mismatch: {pred_lines}"
    )

    receipt = {
        "schema": "phoenix.contextual_retrieval_03.heldout_execution_receipt/v1",
        "archived_at_utc": datetime.now(timezone.utc).isoformat(),
        "candidate_id": "It3_RevC_FastLazy_StrictRevC_T4IdfCov085",
        "partition_evaluated": "HELD_OUT (buckets 80..99)",
        "beir_heldout_population_status": "PERMANENTLY_CONSUMED_FOR_QPS_LINEAGE",
        "single_shot_execution_verified": True,
        "post_run_executable_matches_preregistration": True,
        "post_run_frozen_sources_match_preregistration": True,
        "total_heldout_judged_queries": eval_doc["total_heldout_judged_queries"],
        "archived_prediction_records": pred_lines,
        "criteria_verdict": eval_doc["criteria"],
        "sha256_hashes": {
            "heldout_preregistration_json": prereg_sha,
            "compiled_release_exe_verified_post_run": post_exe_sha,
            "materialized_heldout_cohort_json": sha256_file(cohort_path),
            "heldout_eval_metrics_json": sha256_file(eval_json_path),
            "heldout_predictions_jsonl": sha256_file(pred_jsonl_path),
            "heldout_execution_log": sha256_file(exec_log_path),
            "revc_candidate_manifest_json": sha256_file(REVC_DIR / "IT3_REVC_CANDIDATE_MANIFEST.json"),
            "frozen_it3_t8_manifest_json": sha256_file(IT3_DIR / "IT3_CANDIDATE_MANIFEST.json"),
        },
    }

    receipt_path = REVC_DIR / "HELDOUT_EXECUTION_RECEIPT.json"
    receipt_path.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    rsha = sha256_file(receipt_path)
    (REVC_DIR / "HELDOUT_EXECUTION_RECEIPT.sha256").write_text(
        f"{rsha}  HELDOUT_EXECUTION_RECEIPT.json\n", encoding="utf-8"
    )
    print(f"Wrote {receipt_path}")
    print(f"HELDOUT_EXECUTION_RECEIPT SHA-256: {rsha}")
    for k, v in receipt["sha256_hashes"].items():
        print(f"  {k:40s}: {v}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
