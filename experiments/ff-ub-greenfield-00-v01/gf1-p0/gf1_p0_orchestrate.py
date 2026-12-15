"""Phase orchestration kept separate from the model-facing executor."""
from __future__ import annotations

import argparse
import json
import time
from datetime import datetime, timezone

import gf1_p0_execute as execution


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("phase", choices=("prepare", "execute"))
    args = parser.parse_args()
    run = execution.RUN
    if args.phase == "prepare":
        contract, seal, _ = execution.load_contract()
        if run.exists() and any(run.iterdir()):
            raise RuntimeError("ATTEMPT_ID_ALREADY_EXISTS")
        run.mkdir(parents=True, exist_ok=True)
        started_utc = execution.utc_now()
        started_perf, started_cpu = time.perf_counter(), time.process_time()
        run_key = contract["run_identity"]
        execution.append_jsonl(run / "RESOURCE-LEDGER.jsonl", {
            "timestamp_utc": started_utc, "event": "PREPARATION_START", "run_identity": run_key,
            "contract_seal_root": seal["seal_root"], "model_contact": False,
            "tokenizer_loaded": False, "cuda_initialized": False,
        })
        try:
            execution.prepare_population(started_utc, started_perf, started_cpu)
            return 0
        except BaseException as exc:
            counters = {"model_contact": False, "tokenizer_loaded": False, "cuda_initialized": False,
                        "cpu_seconds": time.process_time() - started_cpu,
                        "total_stage_wall_seconds": time.perf_counter() - started_perf}
            execution._write_failure(exc, started_utc, counters, run_key)
            raise
    contract, _, _ = execution.load_contract()
    run_key = contract["run_identity"]
    consumed = ("ATTEMPT-DISPOSITION.json", "PILOT-PREDICTION-COMMIT.json",
                "TRUTH-ACCESS-RECEIPT.json", "GF1-P0-TERMINAL-DISPOSITION.json")
    if any((run / name).exists() for name in consumed):
        raise RuntimeError("ATTEMPT_ID_ALREADY_CONSUMED")
    try:
        result = execution.execute_model()
        from gf1_p0_analysis import analyze
        analysis_perf, analysis_cpu = time.perf_counter(), time.process_time()
        summary = analyze()
        result["resources"]["analysis_cpu_seconds"] = time.process_time() - analysis_cpu
        result["resources"]["analysis_wall_seconds"] = time.perf_counter() - analysis_perf
        result["resources"]["cpu_seconds"] += result["resources"]["analysis_cpu_seconds"]
        prep = json.loads((run / "PREPARATION-RECEIPT.json").read_text(encoding="utf-8"))
        stage_started = datetime.fromisoformat(prep["stage_started_at_utc"].replace("Z", "+00:00"))
        result["resources"]["total_stage_wall_seconds"] = (datetime.now(timezone.utc) - stage_started).total_seconds()
        result["resources"]["process_memory_after_analysis"] = execution._process_memory()
        execution._resource_fail_if_over(result["contract"], result["runtime"], result["resources"],
                                         result["resources"]["total_stage_wall_seconds"], result["resources"]["cpu_seconds"])
        execution.append_jsonl(run / "RESOURCE-LEDGER.jsonl", {
            "timestamp_utc": execution.utc_now(), "event": "DEV_A_ANALYSIS_COMPLETE",
            **result["resources"], "truth_opened_after_prediction_commit": True,
            "decision_rows": summary["decision_rows"],
        })
        audit_perf, audit_cpu = time.perf_counter(), time.process_time()
        from gf1_p0_audit import audit_postrun
        audit = audit_postrun()
        result["resources"]["independent_audit_cpu_seconds"] = time.process_time() - audit_cpu
        result["resources"]["independent_audit_wall_seconds"] = time.perf_counter() - audit_perf
        result["resources"]["cpu_seconds"] += result["resources"]["independent_audit_cpu_seconds"]
        from gf1_p0_finalize import reports, closeout
        finalize_perf, finalize_cpu = time.perf_counter(), time.process_time()
        report_hashes = reports(result, summary, audit)
        result["resources"]["reports_cpu_seconds"] = time.process_time() - finalize_cpu
        result["resources"]["reports_wall_seconds"] = time.perf_counter() - finalize_perf
        result["resources"]["cpu_seconds"] += result["resources"]["reports_cpu_seconds"]
        result["resources"]["total_stage_wall_seconds"] = (datetime.now(timezone.utc) - stage_started).total_seconds()
        result["resources"]["process_memory_at_closeout"] = execution._process_memory()
        execution._resource_fail_if_over(result["contract"], result["runtime"], result["resources"],
                                         result["resources"]["total_stage_wall_seconds"], result["resources"]["cpu_seconds"])
        execution.append_jsonl(run / "RESOURCE-LEDGER.jsonl", {
            "timestamp_utc": execution.utc_now(), "event": "RESOURCE_LIMITS_PASS_BEFORE_FINAL_METADATA",
            **result["resources"], "truth_opened_after_prediction_commit": True,
            "total_gpu_memory_claimed": False,
        })
        receipt = closeout(result, summary, audit, report_hashes)
        return 0
    except BaseException as exc:
        counters = {"model_contact": (run / "PREMODEL-RESOURCE-PREFLIGHT.json").exists(),
                    "truth_opened": (run / "TRUTH-ACCESS-RECEIPT.json").exists()}
        if not (run / "ATTEMPT-DISPOSITION.json").exists():
            execution._write_failure(exc, execution.utc_now(), counters, run_key)
        raise
