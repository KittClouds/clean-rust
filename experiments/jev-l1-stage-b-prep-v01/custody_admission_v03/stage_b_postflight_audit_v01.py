"""Post-flight multi-artifact traceability audit & Lane 2B outcome summary for JEV-L1 Stage B v03."""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import sys
from typing import Any

DRIVER_DIR = Path(r"C:\code land\clean-rust\experiments\jev-l1-stage-b-prep-v01\package3_executable_instrument")
PKG1_PATH = Path(r"C:\code land\clean-rust\experiments\jev-l1-stage-b-prep-v01\package1_checkpoint_identity\stage-b-checkpoint-and-backbone-binding-v01.json")
sys.path.insert(0, str(DRIVER_DIR))

from stage_b_controls_v03 import CPU_LIMIT_MS, GPU_LIMIT_MS, SCRATCH_LIMIT_BYTES, require, sha_file, strict_json


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--flight-root", required=True, type=Path)
    parser.add_argument("--pre-score-hashes", required=True, type=Path)
    parser.add_argument("--prescore-audit", required=True, type=Path)
    parser.add_argument("--provenance-json", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    root = args.flight_root
    journal = strict_json((root / "state/aggregate-resource-journal-v03.json").read_bytes())
    attempts = journal["attempts"]
    require(
        [a["phase"] for a in attempts] == ["BuildDevPanel", "ExtractFeatures", "PredictOnly", "ScoreAndReplay"],
        f"Incomplete flight journal phases: {[a['phase'] for a in attempts]}",
    )
    for a in attempts:
        require(
            a["status"] == "PASS"
            and a["job"]["exit_code"] == 0
            and a["job"]["active_at_exit"] == 0
            and a["job"]["stop"] is None,
            f"Phase failed post-flight audit: {a}",
        )

    total_cpu_ms = sum(int(a["cpu_ms"]) for a in attempts)
    total_gpu_ms = sum(int(a["gpu_ms"]) for a in attempts)
    total_output_bytes = sum(int(v) for v in journal.get("output_bytes", {}).values())
    require(total_cpu_ms <= CPU_LIMIT_MS, "CPU budget exceeded")
    require(total_gpu_ms <= GPU_LIMIT_MS, "GPU budget exceeded")
    require(total_output_bytes <= SCRATCH_LIMIT_BYTES, "Scratch budget exceeded")

    # Verify PredictOnly outputs did NOT mutate between pre-score lock and post-scoring exit
    pre_hashes = strict_json(args.pre_score_hashes.read_bytes())["file_sha256s"]
    pred_root = root / "runs/PredictOnly"
    for rel, expected_sha in pre_hashes.items():
        p = pred_root / rel
        require(p.is_file(), f"Sealed PredictOnly file disappeared: {rel}")
        actual = sha_file(p)
        require(actual == expected_sha, f"POST_SEAL_MUTATION_DETECTED on runs/PredictOnly/{rel}: {actual} != {expected_sha}")

    # Cross-verify seal, predict receipt, prescore audit, analysis, replay, and score receipt
    seal = strict_json((pred_root / "predictions-v01/prediction-seal-v01.json").read_bytes())
    dev_fit = strict_json((pred_root / "predictions-v01/dev-fit-objects-v01.json").read_bytes())
    pred_receipt = strict_json((pred_root / "predict-phase-receipt-v02.json").read_bytes())
    prescore = strict_json(args.prescore_audit.read_bytes())
    prov = strict_json(args.provenance_json.read_bytes())

    score_dir = root / "custody/ScoreAndReplay/analysis-v01"
    analysis_path = score_dir / "dev-analysis-v01.json"
    replay_path = score_dir / "independent-replay-receipt-v01.json"
    score_receipt_path = score_dir / "score-phase-receipt-v03.json"

    analysis = strict_json(analysis_path.read_bytes())
    replay = strict_json(replay_path.read_bytes())
    score_receipt = strict_json(score_receipt_path.read_bytes())

    require(score_receipt.get("status") == "STAGE_B_SCORE_AND_REPLAY_PASS", "Score phase receipt did not PASS")
    require(replay.get("status") == "STAGE_B_INDEPENDENT_REPLAY_PASS", "Independent replay did not PASS")
    require(float(replay["max_abs_diff"]) <= 1e-7, f"Replay diff > 1e-7: {replay['max_abs_diff']}")
    require(float(replay["max_contrast_identity_residual"]) <= 4e-5, "Replay contrast residual > 4e-5")

    require(
        seal["seal_root_sha256"] == prescore["prediction_seal_root_sha256"]
        == analysis["prediction_seal_root_sha256"] == score_receipt["prediction_seal_root_sha256"],
        "Cross-artifact prediction_seal_root_sha256 mismatch",
    )
    require(
        seal["join_table_sha256"] == prescore["join_table_sha256"]
        == analysis["join_table_sha256"] == replay["join_table_sha256"] == score_receipt["join_table_sha256"],
        "Cross-artifact join_table_sha256 mismatch",
    )
    require(
        analysis["target_join_sha256"] == replay["target_join_sha256"] == score_receipt["target_join_sha256"],
        "Cross-artifact target_join_sha256 mismatch",
    )
    require(sha_file(analysis_path) == score_receipt["analysis_sha256"], "analysis_sha256 drift")
    require(sha_file(replay_path) == score_receipt["replay_receipt_sha256"], "replay_receipt_sha256 drift")

    # Verify ScoreAndReplay ran strictly under JevStageBCustody (not Compute)
    score_task = strict_json((root / "receipts/task-ScoreAndReplay.json").read_bytes())
    policy = strict_json((root / "authority/jev-l1-stage-b-custody-policy-v03.json").read_bytes())
    require(
        score_task["actor_sid"] == policy["actor_sids"]["ScoreAndReplay"]
        and score_task["actor_sid"] != policy["actor_sids"]["PredictOnly"]
        and score_task["is_admin"] is False
        and score_task["exit_code"] == 0,
        "ScoreAndReplay actor/identity mismatch",
    )

    # Terminal held-out boundary verification
    pkg1_sha = sha_file(PKG1_PATH)
    require(pkg1_sha == "ffde7d51610275c925e0014eeb06f4d720309683cc6360c037df2069e78e4fb4", "Package 1 binding drift")
    pkg1 = strict_json(PKG1_PATH.read_bytes())
    require(
        pkg1["split_rule"]["held_out_count"] == 128
        and pkg1["split_rule"]["held_out_checkpoints_opened_or_bound"] is False
        and pkg1["split_rule"]["r3_evaluation_panel_opened"] is False,
        "Held-out cohort boundary violated at terminal audit",
    )

    phase_timings = {
        a["phase"]: {
            "status": a["status"],
            "cpu_ms": a["cpu_ms"],
            "gpu_ms": a["gpu_ms"],
            "wall_ms": a["job"]["wall_ms"],
            "peak_job_memory_bytes": a["job"]["peak_job_memory_bytes"],
            "active_at_exit": a["job"]["active_at_exit"],
            "grant_sha256": a["grant_sha256"],
        }
        for a in attempts
    }

    report: dict[str, Any] = {
        "schema": "jev-l1-stage-b-phase4-postflight-audit-v01",
        "status": "PHASE_4_POSTFLIGHT_TRACEABILITY_AUDIT_PASS",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "flight_id": policy["flight_id"],
        "flight_root": str(root),
        "held_out_opened_or_bound": False,
        "r3_evaluation_panel_opened": False,
        "held_out_count": 128,
        "predict_only_files_verified_immutable_count": len(pre_hashes),
        "provenance": prov,
        "hashes": {
            "policy_sha256": sha_file(root / "authority/jev-l1-stage-b-custody-policy-v03.json"),
            "prediction_seal_root_sha256": seal["seal_root_sha256"],
            "raw_logits_sha256": seal["raw_logits_sha256"],
            "join_table_sha256": seal["join_table_sha256"],
            "dev_fit_objects_sha256": seal["dev_fit_objects_sha256"],
            "target_join_sha256": score_receipt["target_join_sha256"],
            "analysis_sha256": score_receipt["analysis_sha256"],
            "replay_receipt_sha256": score_receipt["replay_receipt_sha256"],
            "score_phase_receipt_sha256": sha_file(score_receipt_path),
            "prescore_audit_sha256": sha_file(args.prescore_audit),
            "aggregate_journal_sha256": sha_file(root / "state/aggregate-resource-journal-v03.json"),
        },
        "resources": {
            "total_cpu_ms": total_cpu_ms,
            "cpu_limit_ms": CPU_LIMIT_MS,
            "total_gpu_ms": total_gpu_ms,
            "gpu_limit_ms": GPU_LIMIT_MS,
            "total_output_bytes": total_output_bytes,
            "scratch_limit_bytes": SCRATCH_LIMIT_BYTES,
            "predict_peak_gpu_allocated_bytes": int(pred_receipt["peak_gpu_allocated_bytes"]),
            "vectors_counted": int(seal["vectors_counted"]),
            "phases": phase_timings,
        },
        "scientific_outcome": {
            "scope_warning": analysis["scope_warning"],
            "parity_and_midpoint": seal["parity_and_midpoint"],
            "native_alignment": dev_fit["native_alignment"],
            "extrapolative_summary": dev_fit["extrapolative_summary"],
            "history_count": analysis["metrics"]["history_count"],
            "neighborhood_count": analysis["metrics"]["neighborhood_count"],
            "denominator_eligible_count": analysis["metrics"]["denominator_eligible_count"],
            "max_cell_contrast_identity_residual": analysis["metrics"]["max_cell_contrast_identity_residual"],
            "max_history_contrast_identity_residual": analysis["metrics"]["max_history_contrast_identity_residual"],
            "independent_replay": replay,
            "summary": analysis["metrics"]["summary"],
        },
    }
    args.output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": report["status"], "output": str(args.output), "sha256": sha_file(args.output)}, indent=2))


if __name__ == "__main__":
    main()
