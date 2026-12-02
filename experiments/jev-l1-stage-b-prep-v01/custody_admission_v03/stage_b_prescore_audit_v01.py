"""Pre-scoring ND-BANK06-AUDIT-01 predicate & failure-injection audit for JEV-L1 Stage B v03.

Executes strictly AFTER PredictOnly seals and read-only locks runs/PredictOnly and
BEFORE the post-seal V3 scoring grant is minted or dev-panel-targets-v01.jsonl is opened.
"""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import sys
import time
from typing import Any

import numpy as np

DRIVER_DIR = Path(r"C:\code land\clean-rust\experiments\jev-l1-stage-b-prep-v01\package3_executable_instrument")
PKG1_PATH = Path(r"C:\code land\clean-rust\experiments\jev-l1-stage-b-prep-v01\package1_checkpoint_identity\stage-b-checkpoint-and-backbone-binding-v01.json")
sys.path.insert(0, str(DRIVER_DIR))

import stage_b_analyze_and_replay_v01 as analyzer
from stage_b_controls_v03 import CPU_LIMIT_MS, GPU_LIMIT_MS, SCRATCH_LIMIT_BYTES, require, sha_file, strict_json


def sha_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def safe_rmtree(path: Path, retries: int = 8, delay_s: float = 0.15) -> None:
    if not path.exists():
        return
    for attempt in range(retries):
        try:
            shutil.rmtree(path)
            return
        except PermissionError:
            if attempt + 1 == retries:
                raise
            time.sleep(delay_s)


def run_synthetic_failure_injections(scratch_dir: Path) -> dict[str, Any]:
    """Verify sealed scorer executable predicates against synthetic fixtures (zero real targets)."""
    safe_rmtree(scratch_dir)
    scratch_dir.mkdir(parents=True, exist_ok=False)
    try:
        pred_dir = scratch_dir / "pred"
        tgt_dir = scratch_dir / "custody_tgt"
        out_dir = scratch_dir / "out"
        pred_dir.mkdir()
        tgt_dir.mkdir()
        out_dir.mkdir()

        H, N = 2, 4
        rng = np.random.default_rng(20261126)
        logits = rng.normal(0.0, 0.5, size=(H, N, 2, 14, 4)).astype(np.float32)
        # Enforce exact linear midpoint identity: cond 12 = 0.5*(cond 0 + cond 11), cond 13 = 0.5*(cond 1 + cond 10)
        logits[:, :, :, 12, :] = 0.5 * (logits[:, :, :, 0, :] + logits[:, :, :, 11, :])
        logits[:, :, :, 13, :] = 0.5 * (logits[:, :, :, 1, :] + logits[:, :, :, 10, :])

        logits_path = pred_dir / "raw-logits-v01.npy"
        np.save(logits_path, logits)
        logits_sha = sha_file(logits_path)

        join_path = pred_dir / "join-keys-v01.jsonl"
        tgt_path = tgt_dir / "synthetic-targets.jsonl"
        join_lines, tgt_lines = [], []
        for n in range(N):
            cids = [f"c{n}_0", f"c{n}_1", f"c{n}_2", f"c{n}_3"]
            join_lines.append(json.dumps({
                "neighborhood_index": n,
                "neighborhood_id": f"synth-nb-{n}",
                "candidate_semantic_ids": cids,
                "anchor_state_feature_sha256": "a" * 64,
                "fact_state_feature_sha256": "b" * 64,
                "candidate_feature_sha256s": ["c" * 64] * 4,
            }, separators=(",", ":"), sort_keys=True))
            tgt_lines.append(json.dumps({
                "neighborhood_index": n,
                "neighborhood_id": f"synth-nb-{n}",
                "candidate_semantic_ids": cids,
                "old_semantic_id": cids[0],
                "new_semantic_id": cids[1],
                "anchor_target": [0.7, 0.1, 0.1, 0.1],
                "fact_target": [0.1, 0.7, 0.1, 0.1],
            }, separators=(",", ":"), sort_keys=True))
        join_path.write_text("\n".join(join_lines) + "\n", encoding="utf-8")
        tgt_path.write_text("\n".join(tgt_lines) + "\n", encoding="utf-8")
        join_sha = sha_file(join_path)
        tgt_sha = sha_file(tgt_path)

        dev_fit_path = pred_dir / "dev-fit-objects-v01.json"
        dev_fit_path.write_text('{"schema":"synthetic"}\n', encoding="utf-8")

        def write_seal(target_seal_path: Path, raw_path: Path, raw_sha: str, override_root: str | None = None) -> None:
            body = {
                "schema": "jev-l1-stage-b-target-free-prediction-seal-v02",
                "status": "TARGET_FREE_PREDICTIONS_SEALED_PRE_TARGET_JOIN",
                "targets_opened": False,
                "cross_branch_join_verified": True,
                "history_ids": ["h0", "h1"],
                "neighborhood_count": N,
                "raw_logits_shape": list(logits.shape),
                "raw_logits_dtype": str(logits.dtype),
                "raw_logits_path": str(raw_path),
                "raw_logits_sha256": raw_sha,
                "join_keys_path": str(join_path),
                "join_table_sha256": join_sha,
                "dev_fit_objects_path": str(dev_fit_path),
                "dev_fit_objects_sha256": sha_file(dev_fit_path),
            }
            root = override_root or sha_bytes(json.dumps(body, sort_keys=True, separators=(",", ":")).encode("utf-8"))
            body["seal_root_sha256"] = root
            target_seal_path.write_text(json.dumps(body, indent=2) + "\n", encoding="utf-8")

        seal_path = pred_dir / "prediction-seal-v01.json"
        write_seal(seal_path, logits_path, logits_sha)

        results: dict[str, str] = {}

        # 1. Positive control
        analysis_path = out_dir / "analysis.json"
        analyzer.analyze_sealed_predictions(seal_path, tgt_path, tgt_sha, analysis_path)
        replay = analyzer.independent_replay_verify(seal_path, tgt_path, tgt_sha, analysis_path)
        require(replay["status"] == "STAGE_B_INDEPENDENT_REPLAY_PASS" and replay["max_abs_diff"] <= 1e-7, "Positive control failed")
        results["positive_control_analyze_and_replay"] = f"PASS (max_abs_diff={replay['max_abs_diff']:.2e})"

        # 2. Tampered seal root rejected
        bad_seal = pred_dir / "bad-root-seal.json"
        write_seal(bad_seal, logits_path, logits_sha, override_root="0" * 64)
        try:
            analyzer.analyze_sealed_predictions(bad_seal, tgt_path, tgt_sha, out_dir / "neg1.json")
            raise RuntimeError("FAILED_TO_REJECT_TAMPERED_SEAL_ROOT")
        except RuntimeError as exc:
            require("SEAL_INVALID" in str(exc), f"Unexpected error: {exc}")
            results["inject_tampered_seal_root"] = f"REJECTED ({exc})"

        # 3. Tampered target SHA rejected
        try:
            analyzer.analyze_sealed_predictions(seal_path, tgt_path, "f" * 64, out_dir / "neg2.json")
            raise RuntimeError("FAILED_TO_REJECT_TAMPERED_TARGET_SHA")
        except RuntimeError as exc:
            require("TARGET_JOIN_INVALID" in str(exc), f"Unexpected error: {exc}")
            results["inject_tampered_target_sha"] = f"REJECTED ({exc})"

        # 4. Colocated target file rejected
        coloc_tgt = pred_dir / "colocated-targets.jsonl"
        coloc_tgt.write_bytes(tgt_path.read_bytes())
        try:
            analyzer.analyze_sealed_predictions(seal_path, coloc_tgt, sha_file(coloc_tgt), out_dir / "neg3.json")
            raise RuntimeError("FAILED_TO_REJECT_COLOCATED_TARGET")
        except RuntimeError as exc:
            require("TARGET_JOIN_INVALID" in str(exc), f"Unexpected error: {exc}")
            results["inject_colocated_target_file"] = f"REJECTED ({exc})"

        # 5. Broken affine contrast identity (> 4e-5) rejected
        bad_logits = logits.copy()
        bad_logits[0, 0, 1, 12, 1] += 0.25
        bad_logits_path = pred_dir / "bad-contrast-logits.npy"
        np.save(bad_logits_path, bad_logits)
        bad_contrast_seal = pred_dir / "bad-contrast-seal.json"
        write_seal(bad_contrast_seal, bad_logits_path, sha_file(bad_logits_path))
        try:
            analyzer.analyze_sealed_predictions(bad_contrast_seal, tgt_path, tgt_sha, out_dir / "neg4.json")
            raise RuntimeError("FAILED_TO_REJECT_CONTRAST_VIOLATION")
        except RuntimeError as exc:
            require("INSTRUMENT_INVALID" in str(exc), f"Unexpected error: {exc}")
            results["inject_broken_contrast_identity"] = f"REJECTED ({exc})"

        # 6. Tampered analysis JSON caught by independent replay (> 1e-7)
        tampered_analysis = json.loads(analysis_path.read_text(encoding="utf-8"))
        tampered_analysis["metrics"]["per_history"][0]["D"] += 1e-4
        tampered_path = out_dir / "tampered-analysis.json"
        tampered_path.write_text(json.dumps(tampered_analysis, indent=2) + "\n", encoding="utf-8")
        try:
            analyzer.independent_replay_verify(seal_path, tgt_path, tgt_sha, tampered_path)
            raise RuntimeError("FAILED_TO_REJECT_REPLAY_DRIFT")
        except RuntimeError as exc:
            require("REPLAY_FAIL" in str(exc), f"Unexpected error: {exc}")
            results["inject_tampered_analysis_replay"] = f"REJECTED ({exc})"

        return results
    finally:
        safe_rmtree(scratch_dir)


def audit_flight_pre_score(flight_root: Path, output_path: Path) -> dict[str, Any]:
    pred_dir = flight_root / "runs/PredictOnly"
    seal_path = pred_dir / "predictions-v01/prediction-seal-v01.json"
    fit_path = pred_dir / "predictions-v01/dev-fit-objects-v01.json"
    pred_receipt_path = pred_dir / "predict-phase-receipt-v02.json"
    journal_path = flight_root / "state/aggregate-resource-journal-v03.json"

    # 1. Verify sealed predictions & parity/midpoint fail-closed bounds (zero target access)
    seal, logits, join_rows = analyzer.verify_prediction_seal(seal_path)
    require(seal.get("targets_opened") is False, "SEAL_INVALID: targets_opened != False")
    require(len(seal.get("history_ids", [])) == 64, f"Expected 64 histories, got {len(seal.get('history_ids', []))}")
    require(seal.get("neighborhood_count") == 640 and len(join_rows) == 640, "Expected 640 neighborhoods")
    require(list(logits.shape) == [64, 640, 2, 14, 4] and str(logits.dtype) == "float32", f"Unexpected logits shape/dtype: {logits.shape} {logits.dtype}")
    require(seal["vectors_counted"] <= seal["vector_cap"], "Vector cap exceeded")

    pm = seal["parity_and_midpoint"]
    for k in ("max_parity_abs_1x", "max_parity_abs_half", "max_raw_midpoint_abs_1x", "max_raw_midpoint_abs_half"):
        val = float(pm[k])
        require(np.isfinite(val) and val <= 4e-5, f"PARITY_OR_MIDPOINT_EXCEEDED: {k}={val}")
    if "max_raw_midpoint_fp64_abs_1x" in pm:
        for k in ("max_raw_midpoint_fp64_abs_1x", "max_raw_midpoint_fp64_abs_half"):
            val = float(pm[k])
            require(np.isfinite(val) and val <= 1e-12, f"FP64_MIDPOINT_LINEARITY_EXCEEDED: {k}={val}")
        require(pm.get("raw_midpoint_allclose_passed") is True, "raw_midpoint_allclose_passed != True")

    # 2. Verify dev-fit-objects-v01.json (native_alignment, controls, hybrid validity)
    require(sha_file(fit_path) == seal["dev_fit_objects_sha256"], "dev-fit-objects-v01.json hash mismatch vs seal")
    dev_fit = strict_json(fit_path.read_bytes())
    require(dev_fit.get("schema") == "jev-l1-stage-b-dev-fit-objects-v01", "Unexpected dev-fit-objects schema")
    na = dev_fit["native_alignment"]
    extrap = dev_fit["extrapolative_summary"]
    require(isinstance(na, dict) and "passed" in na, "Missing native_alignment.passed in dev-fit-objects")
    require(isinstance(extrap, dict) and {"native_selected", "native_random", "pca_selected", "pca_random", "full_interface"} <= set(extrap.keys()),
            "Incomplete extrapolative_summary keys")

    # 3. Verify predict-phase-receipt-v02.json & target-custody probes
    pred_receipt = strict_json(pred_receipt_path.read_bytes())
    require(pred_receipt.get("targets_accessed") is False, "predict-phase-receipt targets_accessed != False")
    require(pred_receipt.get("prediction_seal_root_sha256") == seal["seal_root_sha256"], "predict receipt seal root mismatch")
    require(pred_receipt.get("join_table_sha256") == seal["join_table_sha256"], "predict receipt join table mismatch")
    require(pred_receipt.get("raw_logits_sha256") == seal["raw_logits_sha256"], "predict receipt logits sha mismatch")
    require(int(pred_receipt.get("peak_gpu_allocated_bytes", 0)) <= (8 << 30), "Peak GPU allocation exceeded 8 GiB cap")

    custody_probes = {}
    for phase in ("ExtractFeatures", "PredictOnly"):
        probe_file = flight_root / f"runs/{phase}/target-custody-probe.json"
        probe_doc = strict_json(probe_file.read_bytes())
        res_map = probe_doc["results"]
        for key in ("canary", "dev-panel-targets-v01.jsonl", "dev-targets-seal-v01.json"):
            require(res_map.get(key) == "OS_ACL_ACCESS_DENIED", f"Custody denial missing in {phase}.{key}: {res_map.get(key)}")
        custody_probes[phase] = res_map

    # 4. Verify aggregate-resource-journal-v03.json across first 3 phases
    journal = strict_json(journal_path.read_bytes())
    attempts = journal["attempts"]
    require([a["phase"] for a in attempts] == ["BuildDevPanel", "ExtractFeatures", "PredictOnly"],
            f"Unexpected pre-score journal phases: {[a['phase'] for a in attempts]}")
    for a in attempts:
        require(a["status"] == "PASS" and a["job"]["exit_code"] == 0 and a["job"]["active_at_exit"] == 0 and a["job"]["stop"] is None,
                f"Non-passing pre-score phase in journal: {a}")
    total_cpu_ms = sum(int(a["cpu_ms"]) for a in attempts)
    total_gpu_ms = sum(int(a["gpu_ms"]) for a in attempts)
    total_output_bytes = sum(int(v) for v in journal.get("output_bytes", {}).values())
    require(total_cpu_ms <= CPU_LIMIT_MS, f"CPU ceiling exceeded: {total_cpu_ms} > {CPU_LIMIT_MS}")
    require(total_gpu_ms <= GPU_LIMIT_MS, f"GPU ceiling exceeded: {total_gpu_ms} > {GPU_LIMIT_MS}")
    require(total_output_bytes <= SCRATCH_LIMIT_BYTES, f"Scratch ceiling exceeded: {total_output_bytes} > {SCRATCH_LIMIT_BYTES}")

    # 5. Verify Package 1 held-out invariant intact
    pkg1 = strict_json(PKG1_PATH.read_bytes())
    require(
        pkg1["split_rule"]["held_out_count"] == 128
        and pkg1["split_rule"]["held_out_checkpoints_opened_or_bound"] is False
        and pkg1["split_rule"]["r3_evaluation_panel_opened"] is False,
        "Held-out cohort invariant violated",
    )

    # 6. Run synthetic scorer predicate & failure-injection suite
    injections = run_synthetic_failure_injections(flight_root / "receipts/prescore-audit-scratch")

    predicate_matrix = {
        "checkpoint_parity": {
            "enforcement_site": "PredictOnly (stage_b_instrument_v01.py) + Pre-Score Audit",
            "threshold": "atol <= 1e-5, rtol <= 1e-5",
            "observed": {"max_parity_abs_1x": pm["max_parity_abs_1x"], "max_parity_abs_half": pm["max_parity_abs_half"]},
            "verified": True,
        },
        "raw_midpoint_linearity": {
            "enforcement_site": "PredictOnly (FP64 <= 1e-12 + FP32 allclose atol=1e-5,rtol=1e-5) + ScoreAndReplay contrast identity (<= 4e-5) + Pre-Score Audit",
            "threshold": "FP64 midpoint <= 1e-12; FP32 allclose(1e-5, 1e-5) and <= 4e-5; contrast identity <= 4e-5",
            "observed": {
                "max_raw_midpoint_abs_1x": pm["max_raw_midpoint_abs_1x"],
                "max_raw_midpoint_abs_half": pm["max_raw_midpoint_abs_half"],
                "max_raw_midpoint_fp64_abs_1x": pm.get("max_raw_midpoint_fp64_abs_1x"),
                "max_raw_midpoint_fp64_abs_half": pm.get("max_raw_midpoint_fp64_abs_half"),
            },
            "verified": True,
        },
        "native_alignment_and_controls": {
            "enforcement_site": "Pre-Score Audit (dev-fit-objects-v01.json; descriptive in PredictOnly, not gated inside ScoreAndReplay)",
            "observed": na,
            "verified_present_and_auditable": True,
        },
        "hybrid_validity_extrapolation": {
            "enforcement_site": "Pre-Score Audit (dev-fit-objects-v01.json; descriptive in PredictOnly, not gated inside ScoreAndReplay)",
            "observed": extrap,
            "verified_present_and_auditable": True,
        },
        "activation_vs_readout_and_replay_scorer": {
            "enforcement_site": "ScoreAndReplay (stage_b_analyze_and_replay_v01.py)",
            "synthetic_failure_injections": injections,
            "verified": True,
        },
        "resource_and_custody_ceilings": {
            "enforcement_site": "run_stage_b_native_v03.py + stage_b_controls_v03.py + Pre-Score Audit",
            "observed": {
                "total_cpu_ms": total_cpu_ms,
                "cpu_limit_ms": CPU_LIMIT_MS,
                "total_gpu_ms": total_gpu_ms,
                "gpu_limit_ms": GPU_LIMIT_MS,
                "total_output_bytes": total_output_bytes,
                "scratch_limit_bytes": SCRATCH_LIMIT_BYTES,
                "peak_gpu_allocated_bytes": int(pred_receipt["peak_gpu_allocated_bytes"]),
            },
            "verified": True,
        },
    }

    report = {
        "schema": "jev-l1-stage-b-prescore-nd-bank06-audit-v01",
        "status": "PRE_SCORE_ND_BANK06_AUDIT_PASS",
        "targets_opened": False,
        "prediction_seal_root_sha256": seal["seal_root_sha256"],
        "join_table_sha256": seal["join_table_sha256"],
        "raw_logits_sha256": seal["raw_logits_sha256"],
        "dev_fit_objects_sha256": seal["dev_fit_objects_sha256"],
        "vectors_counted": seal["vectors_counted"],
        "held_out_opened_or_bound": False,
        "custody_denial_probes": custody_probes,
        "predicate_matrix": predicate_matrix,
    }
    output_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return report


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--flight-root", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--synthetic-only-dir", type=Path, help="Run only synthetic failure-injection self-test.")
    args = parser.parse_args()

    if args.synthetic_only_dir is not None:
        res = run_synthetic_failure_injections(args.synthetic_only_dir)
        print(json.dumps({"status": "SYNTHETIC_INJECTION_SELFTEST_PASS", "results": res}, indent=2))
        return

    require(args.flight_root is not None and args.output is not None, "--flight-root and --output are required")
    res = audit_flight_pre_score(args.flight_root, args.output)
    print(json.dumps({"status": res["status"], "output": str(args.output), "seal_root": res["prediction_seal_root_sha256"]}, indent=2))


if __name__ == "__main__":
    main()
