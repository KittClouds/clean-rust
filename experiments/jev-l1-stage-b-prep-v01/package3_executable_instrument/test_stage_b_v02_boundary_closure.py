"""JEV-L1 Stage B: Zero-head-vector boundary closure verification for Run-StageBNative-v02.ps1 & run_stage_b_native_v02.py.

Spends ZERO synthetic head vectors (v02 fixture ledger remains strictly 1,068 / 4,096; 3,028 reserved).
Opens ZERO real checkpoints, ZERO R3 panel rows, ZERO private adjudication judgments, and ZERO answer key.
"""
from __future__ import annotations

import json
import subprocess
import tempfile
from pathlib import Path

import run_stage_b_native_v01 as v1
import run_stage_b_native_v02 as v2


LAUNCHER_V02 = Path(__file__).resolve().parent / "Run-StageBNative-v02.ps1"
REAL_BLIND_RECEIPT = Path(r"C:\Users\shuga\AppData\Local\Kammi-JEV-L1-BlindReview-v01\blind-comparison-receipt-v01.json")


def main() -> None:
    out_path = Path(__file__).resolve().parent / "stage-b-v02-boundary-closure-receipt-v01.json"
    checks: dict[str, bool] = {}

    # 1. Verify actual Chief blind-comparison receipt passes WITHOUT touching private judgments or key
    blind_ok = v2.verify_scoped_blind_comparison_receipt(REAL_BLIND_RECEIPT, v2.EXPECTED_BLIND_RECEIPT_SHA256)
    checks["real_blind_comparison_receipt_verified"] = (
        blind_ok["receipt_sha256"] == v2.EXPECTED_BLIND_RECEIPT_SHA256 and blind_ok["matched_items"] == 24
    )

    with tempfile.TemporaryDirectory(prefix="jev_l1_v02_closure_") as tmp:
        tmp_dir = Path(tmp)

        # 2. Tampered blind receipt (matched_items=23) rejected
        tamp = json.loads(REAL_BLIND_RECEIPT.read_text(encoding="utf-8"))
        tamp["matched_items"] = 23
        tamp["mismatched_items"] = 1
        tamp_p = tmp_dir / "bad-blind-receipt.json"
        tamp_p.write_text(json.dumps(tamp), encoding="utf-8")
        try:
            v2.verify_scoped_blind_comparison_receipt(tamp_p, v1.sha_file(tamp_p))
            checks["tampered_blind_receipt_rejected"] = False
        except RuntimeError as exc:
            checks["tampered_blind_receipt_rejected"] = "CANDIDATE_IDENTITIES_UNAVAILABLE" in str(exc)

        # 3. Custody negative probe: absent file passes, readable file triggers EARLY_TARGET_ACCESS
        probe_absent = v2.verify_custody_target_inaccessible(tmp_dir / "not-present-targets.jsonl")
        checks["custody_probe_absent_passes"] = (probe_absent["worker_can_read"] is False and probe_absent["outcome"] == "ABSENT_FROM_WORKER_VIEW")

        readable_tgt = tmp_dir / "readable-targets.jsonl"
        readable_tgt.write_text("{}\n", encoding="utf-8")
        try:
            v2.verify_custody_target_inaccessible(readable_tgt)
            checks["custody_probe_readable_file_rejected"] = False
        except RuntimeError as exc:
            checks["custody_probe_readable_file_rejected"] = "EARLY_TARGET_ACCESS" in str(exc)

        # 4. Run-StageBNative-v02.ps1 -Phase ExtractFeatures rejects -TargetJoinPath
        ps_ext_tgt = subprocess.run(
            [
                "powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(LAUNCHER_V02),
                "-Phase", "ExtractFeatures",
                "-FlightRoot", str(tmp_dir / "f1"),
                "-PhaseRunDir", str(tmp_dir / "f1/ext"),
                "-TargetJoinPath", str(readable_tgt),
            ],
            capture_output=True, text=True, check=False,
        )
        checks["launcher_v02_extract_rejects_target_arg"] = (
            ps_ext_tgt.returncode != 0 and "EARLY_TARGET_ACCESS" in (ps_ext_tgt.stdout + ps_ext_tgt.stderr)
        )

        # 5. Run-StageBNative-v02.ps1 enforces aggregate 4 CPU-h & 10 GPU-h budget exhaustion BEFORE launch
        exhausted_root = tmp_dir / "f-exhausted"
        exhausted_root.mkdir()
        (exhausted_root / "aggregate-resource-ledger-v01.json").write_text(
            json.dumps(
                {
                    "schema": "jev-l1-stage-b-aggregate-resource-ledger-v01",
                    "cumulative_cpu_seconds": 14400.0,
                    "cumulative_gpu_wall_ms": 1000.0,
                    "phases": [],
                }
            ),
            encoding="utf-8",
        )
        ps_cpu_cap = subprocess.run(
            [
                "powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(LAUNCHER_V02),
                "-Phase", "PreflightOnly",
                "-FlightRoot", str(exhausted_root),
                "-PhaseRunDir", str(exhausted_root / "p1"),
            ],
            capture_output=True, text=True, check=False,
        )
        checks["launcher_v02_enforces_aggregate_cpu_cap"] = (
            ps_cpu_cap.returncode != 0 and "BUDGET_BREACH" in (ps_cpu_cap.stdout + ps_cpu_cap.stderr)
        )

        # 6. Live Run-StageBNative-v02.ps1 -Phase PreflightOnly verifies all 15 v02 hashes & non-disruptive VRAM check
        preflight_root = tmp_dir / "f-preflight"
        preflight_phase = preflight_root / "preflight-01"
        ps_pre = subprocess.run(
            [
                "powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(LAUNCHER_V02),
                "-Phase", "PreflightOnly",
                "-FlightRoot", str(preflight_root),
                "-PhaseRunDir", str(preflight_phase),
            ],
            capture_output=True, text=True, check=False,
        )
        rec_path = preflight_phase / "logs-v02/launch-record-v03.json"
        v1.require(rec_path.is_file(), f"Missing v03 launch record: {ps_pre.stdout}\n{ps_pre.stderr}")
        pre_rec = json.loads(rec_path.read_text(encoding="utf-8"))
        checks["launcher_v02_preflight_pins_all_15_hashes"] = (
            len(pre_rec["verified_hashes"]) == 15
            and pre_rec["verified_hashes"]["generator_dev_v02_release.exe"] == "0542a21b873e4a962df99ffb24902db35d6663949ee8622af25abb092cd80f59"
            and pre_rec["verified_hashes"]["extract_stage_b_dev_features_v02.py"] == "8b0f88c33d4a1b424292f6b2b3e0b7612229c0a099d07086dc860d883daa284b"
            and pre_rec["verified_hashes"]["blind_comparison_receipt.json"] == v2.EXPECTED_BLIND_RECEIPT_SHA256
        )
        checks["launcher_v02_preflight_honest_vram_and_controls"] = (
            pre_rec["status"] in ("STAGE_B_ADMISSION_DEFERRED_INSUFFICIENT_VRAM", "STAGE_B_PreflightOnly_PASS")
            and pre_rec["resource_controls_audit"]["gpu_vram_free_floor_mib"]["unrelated_gpu_workloads_terminated"] is False
            and pre_rec["resource_controls_audit"]["aggregate_cpu_time_seconds"]["enforcement_mode"] == "OS_ENFORCED_JOB_OBJECT_AGGREGATE_REMAINING"
            and pre_rec["resource_controls_audit"]["aggregate_scratch_cap_bytes"]["enforcement_mode"] == "POST_RUN_MEASURED_NOT_OS_QUOTA"
        )

    v1.require(all(checks.values()), f"One or more v02 boundary checks failed: {checks}")

    report = {
        "schema": "jev-l1-stage-b-v02-boundary-closure-receipt-v01",
        "status": "STAGE_B_V02_BOUNDARY_CLOSURE_PASS",
        "head_vectors_spent_this_run": 0,
        "cumulative_fixture_vectors_unchanged": 1068,
        "remaining_fixture_reserve": 3028,
        "checks_passed": sum(1 for v in checks.values() if v),
        "checks_total": len(checks),
        "checks": checks,
        "blind_comparison_receipt_bound": blind_ok,
        "live_preflight_status": pre_rec["status"],
        "live_gpu_telemetry": pre_rec.get("gpu_check"),
        "v02_successor_hashes": {
            "run_stage_b_native_v02.py": v1.sha_file(Path(__file__).resolve().parent / "run_stage_b_native_v02.py"),
            "Run-StageBNative-v02.ps1": v1.sha_file(LAUNCHER_V02),
            "test_stage_b_v02_boundary_closure.py": v1.sha_file(Path(__file__).resolve()),
        },
    }
    out_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
