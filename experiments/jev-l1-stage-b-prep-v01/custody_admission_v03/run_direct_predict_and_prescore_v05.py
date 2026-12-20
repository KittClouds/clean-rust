"""Direct non-admin PredictOnly (in Win32 Job Object) + Pre-Scoring ND-BANK06-AUDIT-01 gate.

Reuses attempt-03's already-sealed public/dev panel & features while verifying OS_ACL_ACCESS_DENIED
on attempt-03/custody/* from non-elevated shuga. Runs completely without Admin elevation.
"""

from __future__ import annotations

import ctypes
from datetime import datetime, timezone
import json
from pathlib import Path
import sys

DRIVER_DIR = Path(r"C:\code land\clean-rust\experiments\jev-l1-stage-b-prep-v01\package3_executable_instrument")
ADM_DIR = Path(r"C:\code land\clean-rust\experiments\jev-l1-stage-b-prep-v01\custody_admission_v03")
PKG1_PATH = Path(r"C:\code land\clean-rust\experiments\jev-l1-stage-b-prep-v01\package1_checkpoint_identity\stage-b-checkpoint-and-backbone-binding-v01.json")
sys.path.insert(0, str(DRIVER_DIR))
sys.path.insert(0, str(ADM_DIR))

import run_stage_b_native_v05 as v5
import stage_b_analyze_and_replay_v01 as analyzer
from stage_b_controls_v03 import current_process_sid, require, require_custody_denial, require_free_gpu, sha_file, strict_json
from stage_b_job_v04 import child_environment, read_platform_helper, run_job
from stage_b_prescore_audit_v01 import run_synthetic_failure_injections

ATTEMPT3_ROOT = Path(r"D:\kammi-stageb-flight-v05-attempt03")
DEV_DIR = ATTEMPT3_ROOT / "public/dev"
BLIND_PATH = ATTEMPT3_ROOT / "inputs/blind-comparison-receipt-v01.json"
PRES_DIR = Path(r"D:\kammi-preservation\jev-l1-stage-b-v03")
RUN_DIR = PRES_DIR / "flight-v05-direct-predict"


def main() -> None:
    require(not ctypes.windll.shell32.IsUserAnAdmin(), "Must run as non-admin shuga")
    require(not RUN_DIR.exists(), f"Create-only output dir already exists: {RUN_DIR}")
    require_free_gpu()

    # 1. Prove non-elevated shuga gets Win32 Error 5 (OS_ACL_ACCESS_DENIED) on ALL custody targets
    custody_denials = {
        "canary": require_custody_denial(ATTEMPT3_ROOT / "custody/compute-denial-canary.bin"),
        "dev-panel-targets-v01.jsonl": require_custody_denial(ATTEMPT3_ROOT / "custody/panel/dev-panel-targets-v01.jsonl"),
        "dev-targets-seal-v01.json": require_custody_denial(ATTEMPT3_ROOT / "custody/panel/dev-targets-seal-v01.json"),
    }
    print("SHUGA_CUSTODY_DENIALS:", json.dumps(custody_denials))

    python = Path(sys.executable).resolve()
    code_shas = {k: sha_file(v) for k, v in v5.code_files(python).items()}

    RUN_DIR.mkdir(parents=True, exist_ok=False)
    scratch = RUN_DIR / "scratch"
    scratch.mkdir()

    # 2. Emit target-free predict grant JSON pinned to attempt-03's sealed public/dev & Option A v05 hashes
    grant_path = RUN_DIR / "direct-predict-grant-v02.json"
    grant = {
        "schema": "jev-l1-stage-b-predict-grant-v02",
        "phase": "PREDICT_ONLY",
        "status": "AUTHORIZED",
        "flight_id": "jev-l1-stage-b-dev-v05-attempt03-direct-predict-20261126",
        "actor_sid": current_process_sid(),
        "blind_comparison_receipt_path": str(BLIND_PATH),
        "blind_comparison_receipt_sha256": sha_file(BLIND_PATH),
        "checkpoint_binding_sha256": sha_file(PKG1_PATH),
        "dev_panel_seal_sha256": sha_file(DEV_DIR / "dev-panel-seal-v01.json"),
        "feature_cache_seal_sha256": sha_file(DEV_DIR / "dev-feature-cache-seal-v01.json"),
        "feature_repeat_receipt_sha256": sha_file(DEV_DIR / "dev-feature-repeat-receipt-v01.json"),
        "admitted_code_sha256s": code_shas,
    }
    grant_path.write_text(json.dumps(grant, indent=2) + "\n", encoding="utf-8")

    # 3. Execute PredictOnly inside stage_b_job_v04 Win32 Job Object (16 GiB RAM, 8 GiB CUDA cap, offline)
    helper = read_platform_helper(v5.JOB_HELPER)
    env = child_environment(python, scratch, gpu=True)
    worker_code = (
        f"import sys; from pathlib import Path; sys.path.insert(0, {str(DRIVER_DIR)!r}); "
        "import run_stage_b_native_v05_predict as p; "
        f"p.run_predict_v02(Path({str(RUN_DIR)!r}), Path({str(grant_path)!r}), Path({str(BLIND_PATH)!r}), Path({str(DEV_DIR)!r}))"
    )
    print("Launching PredictOnly in Win32 Job Object...")
    job_report = run_job(helper, [python, "-I", "-B", "-c", worker_code], RUN_DIR, env, cpu_budget_ms=14_000_000, wall_budget_ms=3_600_000)
    print("JOB_REPORT:", json.dumps(job_report))
    if job_report["exit_code"] != 0 or job_report["stop"] is not None:
        log_txt = (RUN_DIR / "child.log").read_text(encoding="utf-8", errors="replace")
        raise RuntimeError(f"PredictOnly failed: {job_report}\n{log_txt}")

    # 4. Hash all PredictOnly outputs BEFORE scoring
    file_hashes = {}
    for p in sorted(RUN_DIR.rglob("*")):
        if p.is_file():
            file_hashes[str(p.relative_to(RUN_DIR))] = sha_file(p)
    lock_manifest_path = PRES_DIR / "flight-v05-direct-predict-hashes-v01.json"
    lock_manifest_path.write_text(json.dumps({
        "schema": "jev-l1-stage-b-predict-only-lock-v01",
        "locked_utc": datetime.now(timezone.utc).isoformat(),
        "locked_root": str(RUN_DIR),
        "file_count": len(file_hashes),
        "file_sha256s": file_hashes,
    }, indent=2) + "\n", encoding="utf-8")

    # 5. Run Pre-Scoring ND-BANK06-AUDIT-01 (sealed predictions + dev-fit + synthetic 6/6 failure injections)
    seal_path = RUN_DIR / "predictions-v01/prediction-seal-v01.json"
    fit_path = RUN_DIR / "predictions-v01/dev-fit-objects-v01.json"
    pred_rec_path = RUN_DIR / "predict-phase-receipt-v02.json"

    seal, logits, join_rows = analyzer.verify_prediction_seal(seal_path)
    require(seal.get("targets_opened") is False, "targets_opened != False")
    require(len(seal["history_ids"]) == 64 and seal["neighborhood_count"] == 640 and len(join_rows) == 640, "Shape/count mismatch")
    require(list(logits.shape) == [64, 640, 2, 14, 4] and str(logits.dtype) == "float32", "Logits shape/dtype mismatch")

    pm = seal["parity_and_midpoint"]
    require(float(pm["max_raw_midpoint_fp64_abs_1x"]) <= 1e-12 and float(pm["max_raw_midpoint_fp64_abs_half"]) <= 1e-12, "FP64 midpoint > 1e-12")
    require(float(pm["max_raw_midpoint_abs_1x"]) <= 4e-5 and float(pm["max_raw_midpoint_abs_half"]) <= 4e-5, "FP32 midpoint > 4e-5")

    dev_fit = strict_json(fit_path.read_bytes())
    pred_rec = strict_json(pred_rec_path.read_bytes())
    require(pred_rec["targets_accessed"] is False, "targets_accessed != False")
    require(int(pred_rec["peak_gpu_allocated_bytes"]) <= (8 << 30), "peak_gpu > 8 GiB")
    require(all(v == "OS_ACL_ACCESS_DENIED" for v in custody_denials.values()), "Custody denials incomplete")

    pkg1 = strict_json(PKG1_PATH.read_bytes())
    require(pkg1["split_rule"]["held_out_count"] == 128 and pkg1["split_rule"]["held_out_checkpoints_opened_or_bound"] is False and pkg1["split_rule"]["r3_evaluation_panel_opened"] is False, "Held-out invariant violated")

    injections = run_synthetic_failure_injections(PRES_DIR / "prescore-audit-scratch-v05")

    prescore_report = {
        "schema": "jev-l1-stage-b-prescore-nd-bank06-audit-v01",
        "status": "PRE_SCORE_ND_BANK06_AUDIT_PASS",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "actor_user": "DESKTOP-N8K3I16\\shuga (non-admin)",
        "actor_sid": current_process_sid(),
        "targets_opened": False,
        "held_out_opened_or_bound": False,
        "custody_denials": custody_denials,
        "predict_job_report": job_report,
        "predict_peak_gpu_allocated_bytes": int(pred_rec["peak_gpu_allocated_bytes"]),
        "prediction_seal_root_sha256": seal["seal_root_sha256"],
        "join_table_sha256": seal["join_table_sha256"],
        "raw_logits_sha256": seal["raw_logits_sha256"],
        "dev_fit_objects_sha256": seal["dev_fit_objects_sha256"],
        "vectors_counted": seal["vectors_counted"],
        "parity_and_midpoint": pm,
        "native_alignment": dev_fit["native_alignment"],
        "extrapolative_summary": dev_fit["extrapolative_summary"],
        "synthetic_failure_injections": injections,
        "attempt3_dev_panel_seal_sha256": grant["dev_panel_seal_sha256"],
        "attempt3_feature_cache_seal_sha256": grant["feature_cache_seal_sha256"],
        "stage_b_instrument_v02_sha256": code_shas["stage_b_instrument_v02.py"],
    }
    prescore_out = PRES_DIR / "flight-v05-prescore-audit-v01.json"
    prescore_out.write_text(json.dumps(prescore_report, indent=2) + "\n", encoding="utf-8")
    print("PRE_SCORE_AUDIT_PASS", prescore_out, "sha256=" + sha_file(prescore_out))
    print("PARITY_AND_MIDPOINT:", json.dumps(pm, indent=2))
    print("NATIVE_ALIGNMENT:", json.dumps(dev_fit["native_alignment"], indent=2))
    print("EXTRAPOLATIVE_SUMMARY:", json.dumps(dev_fit["extrapolative_summary"], indent=2))


if __name__ == "__main__":
    main()
