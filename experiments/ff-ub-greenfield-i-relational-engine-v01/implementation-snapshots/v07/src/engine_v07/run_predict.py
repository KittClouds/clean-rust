"""Model-contact flight for Greenfield I DEV-A/DEV-B; no truth imports or reads."""
from __future__ import annotations

import hashlib
import json
import os
import sys
import time
import traceback
from pathlib import Path
from typing import Any


CAMPAIGN_DIR = Path(__file__).resolve().parents[2]
V02_SOURCE = CAMPAIGN_DIR / "src" / "v02"
BASE_ENGINE_SOURCE = CAMPAIGN_DIR / "src" / "engine_v01"
ENGINE_SOURCE = CAMPAIGN_DIR / "src" / "engine_v07"
for _path in (str(BASE_ENGINE_SOURCE), str(V02_SOURCE), str(ENGINE_SOURCE)):
    if _path in sys.path:
        sys.path.remove(_path)
    sys.path.insert(0, _path)

from admission import (AVAILABLE_FLOOR, DISK_FLOOR, RUN_DIR, TOTAL_FLOOR,
                       admission_receipt, gpu_snapshot, memory_snapshot, sha_file)
from resource_monitor import ProcessMonitor


POPULATION_DIR = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/population-v02")
PLAN_PATH = RUN_DIR / "RUN-PLAN-v02.json"
SOURCE_MANIFEST_PATH = CAMPAIGN_DIR / "ENGINEERING-SOURCE-MANIFEST-v07.json"
ATTEMPT_RETRY = os.environ.get("GREENFIELD_ATTEMPT_RETRY", "01")
if len(ATTEMPT_RETRY) != 2 or not ATTEMPT_RETRY.isdecimal() or int(ATTEMPT_RETRY) < 1:
    raise ValueError("INVALID_GREENFIELD_ATTEMPT_RETRY")
ATTEMPT_ID = f"predict-dev-ab-v07-attempt-{ATTEMPT_RETRY}"
ATTEMPT_DIR = RUN_DIR / f"attempt-07-r{ATTEMPT_RETRY}"
FEATURE_CAP = 1_310_720
FEATURE_DIM = 1536
WORKING_SET_CAP = 8_589_934_592
CPU_CAP = 3600.0
PRECONTACT_CPU_RESERVE = 300.0
GPU_WALL_CAP = 28_800.0
STAGE_WALL_CAP = 32_400.0
ALLOCATOR_CAP = 4_294_967_296


def read_json(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def read_jsonl(path: Path) -> list[dict[str, Any]]:
    with path.open("r", encoding="utf-8") as stream:
        return [json.loads(line) for line in stream if line.strip()]


def write_json(path: Path, value: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(value, stream, ensure_ascii=False, sort_keys=True, indent=2, allow_nan=False)
        stream.write("\n")


def write_jsonl(path: Path, values: list[dict[str, Any]]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("x", encoding="utf-8", newline="\n") as stream:
        for value in values:
            stream.write(json.dumps(value, ensure_ascii=False, sort_keys=True, allow_nan=False) + "\n")


def prior_resource_usage() -> dict[str, float]:
    path = RUN_DIR / "RESOURCE-LEDGER-v01.jsonl"
    totals = {"gpu_wall_seconds": 0.0, "cpu_seconds": 0.0, "encoder_rows": 0.0,
              "encoder_batches": 0.0, "head_rows": 0.0}
    if not path.exists():
        return totals
    for row in read_jsonl(path):
        values = row.get("totals", {})
        for name in totals:
            totals[name] += float(values.get(name, 0))
    return totals


def _merge_packets(target: dict[str, dict[str, str]], source: dict[str, dict[str, str]]) -> None:
    for key, packet in source.items():
        prior = target.get(key)
        if prior is not None and prior != packet:
            raise ValueError("FEATURE_KEY_COLLISION")
        target[key] = packet


def _build_initial(rows: dict[str, list[dict[str, Any]]], selection: dict[str, Any], abi: str):
    from surface_plan import build_state_views
    menus: dict[str, list[dict[str, Any]]] = {"DEV-A": [], "DEV-B": []}
    packets: dict[str, dict[str, str]] = {}
    for root in ("DEV-A", "DEV-B"):
        for public in rows[root]:
            views, text_map = build_state_views(public, selection, abi)
            menus[root].extend(views)
            _merge_packets(packets, text_map)
    return menus, packets


def _menu_key(record: dict[str, Any]) -> tuple[str, str, str]:
    return record["request_id"], record["state_digest"], record["menu_id"]


def _record_sha_map(paths: list[Path]) -> dict[str, dict[str, Any]]:
    return {path.name: {"sha256": sha_file(path), "bytes": path.stat().st_size} for path in paths}


def _preserve_partial_store(store: Any) -> dict[str, Any] | None:
    if store is None:
        return None
    try:
        store.data.flush()
        store.data._mmap.close()
        return {"path": str(store.path), "rows_reserved": store.max_rows,
                "rows_assigned": store.next_id, "bytes_present": store.path.stat().st_size,
                "sha256": sha_file(store.path)}
    except Exception as exc:
        return {"path": str(store.path), "status": "PRESERVATION_WARNING", "error": repr(exc)}


def main() -> dict[str, Any]:
    attempt_dir = ATTEMPT_DIR
    if attempt_dir.exists():
        raise FileExistsError("ATTEMPT_ID_EXISTS; preserve and version forward")
    attempt_dir.mkdir(parents=True)
    stage_wall_start = time.perf_counter()
    monitor = None
    store = None
    runtime = None
    model_contact = False
    resource_result = None
    admission = None
    admission_diagnostics = None
    parity = None
    final_result: dict[str, Any] | None = None
    try:
        plan = read_json(PLAN_PATH)
        source_manifest = read_json(SOURCE_MANIFEST_PATH)
        if plan["contract_root"] != "22ddb16ab66e1a604d38797b216d515c16a1469a5a66a720ca1038d36cb99454":
            raise ValueError("RUN_PLAN_CONTRACT_ROOT")
        if sha_file(PLAN_PATH) != source_manifest["run_plan_sha256"]:
            raise ValueError("RUN_PLAN_SOURCE_MANIFEST_MISMATCH")
        try:
            admission = admission_receipt(source_manifest_path=SOURCE_MANIFEST_PATH, write=False)
        except Exception as admission_exc:
            if str(admission_exc) == "HOST_MEMORY_ADMISSION_FAIL":
                admission_diagnostics = {
                    "status": "FAIL_HOST_MEMORY_ADMISSION",
                    "error": str(admission_exc),
                    "snapshots_are_post_failure_diagnostics_not_admission_evidence": True,
                    "gpu_check_reached": False,
                    "host_memory_snapshots": [],
                }
                try:
                    for index in range(2):
                        snapshot = memory_snapshot()
                        snapshot["total_gate_pass"] = snapshot["total_bytes"] >= TOTAL_FLOOR
                        snapshot["available_gate_pass"] = snapshot["available_bytes"] >= AVAILABLE_FLOOR
                        admission_diagnostics["host_memory_snapshots"].append(snapshot)
                        if index == 0:
                            time.sleep(0.5)
                except Exception as diagnostic_exc:
                    admission_diagnostics["diagnostic_error"] = repr(diagnostic_exc)
            raise
        import shutil
        free_disk = shutil.disk_usage("D:/").free
        required_disk = DISK_FLOOR + int(plan["feature_cache_max_bytes"]) + 1_073_741_824
        if free_disk < required_disk:
            raise RuntimeError("DISK_CAPACITY_FOR_CACHE_AND_RESERVE_FAIL")
        prior = prior_resource_usage()
        if prior["gpu_wall_seconds"] >= GPU_WALL_CAP or prior["encoder_rows"] >= FEATURE_CAP:
            raise RuntimeError("CUMULATIVE_RESOURCE_CAP_ALREADY_EXHAUSTED")
        attempt_receipt = {
            "schema": "ff-greenfield-i-prediction-attempt-v1", "attempt_id": ATTEMPT_ID,
            "status": "MODEL_CONTACT_AUTHORIZED_AFTER_ADMISSION", "contract_root": plan["contract_root"],
            "source_manifest_sha256": sha_file(SOURCE_MANIFEST_PATH), "run_plan_sha256": sha_file(PLAN_PATH),
            "population_manifest_sha256": plan["population_manifest_sha256"],
            "admission_status": admission["status"], "disk_free_bytes": free_disk,
            "disk_required_bytes": required_disk, "pre_model_contact": True,
            "model_contact": False, "tokenizer_loaded": False, "cuda_initialized": False,
            "truth_opened": False,
        }
        write_json(attempt_dir / "ATTEMPT-START-v01.json", attempt_receipt)
        write_json(attempt_dir / "ADMISSION-RECEIPT-v01.json", admission)

        # Nothing below this point imports torch until all identity and resource checks pass.
        monitor = ProcessMonitor(WORKING_SET_CAP, CPU_CAP - PRECONTACT_CPU_RESERVE)
        monitor.start()
        from native_adapter import FeatureStore, load_frozen_runtime
        import native_adapter as native_adapter_module
        expected_adapter = (ENGINE_SOURCE / "native_adapter.py").resolve()
        if Path(native_adapter_module.__file__).resolve() != expected_adapter:
            raise RuntimeError("FEATURE_ADAPTER_SOURCE_IDENTITY")
        source_map = read_json(CAMPAIGN_DIR / "SOURCE-MAP-v01.json")
        model_contact = True
        runtime = load_frozen_runtime(source_map)
        loading_info = runtime.get("loading_info")
        if not isinstance(loading_info, dict):
            raise RuntimeError("MODEL_LOADING_INFO_UNAVAILABLE")
        write_json(attempt_dir / "MODEL-LOAD-RECEIPT-v01.json", {
            "status": "PASS_PINNED_FROZEN_MODEL_LOAD",
            "attempt_id": ATTEMPT_ID,
            "source_manifest_sha256": sha_file(SOURCE_MANIFEST_PATH),
            "model_type": getattr(runtime["encoder"].config, "model_type", None),
            "encoder_class": type(runtime["encoder"]).__module__ + "." + type(runtime["encoder"]).__qualname__,
            "encoder_parameter_count": sum(parameter.numel() for parameter in runtime["encoder"].parameters()),
            "encoder_frozen": all(not parameter.requires_grad for parameter in runtime["encoder"].parameters()),
            "loading_info": {key: sorted(value) if isinstance(value, set) else value
                             for key, value in loading_info.items()},
            "device": "cuda:0",
            "dtype": "float32",
            "model_contact": True,
            "truth_opened": False,
        })
        monitor.check()
        from observer_inputs import feature_abi_hash
        from runtime_scoring import score_menu
        from trajectory_runner import run_trajectories
        import numpy as np

        store_path = attempt_dir / "FEATURES-v01.f32"
        store = FeatureStore(runtime, store_path, max_rows=FEATURE_CAP)
        store.resource_check = monitor.check
        roots = {root: read_jsonl(POPULATION_DIR / "public" / (root + ".jsonl"))
                 for root in ("DEV-A", "DEV-B")}
        if any(len(roots[root]) != 128 for root in roots):
            raise RuntimeError("PUBLIC_ROOT_ROW_COUNT")
        aliases_path = Path(source_map["native_release"]["path"]) / "ALIAS-SELECTION.json"
        selection = read_json(aliases_path)
        abi = feature_abi_hash(source_map)
        initial_menus, all_packets = _build_initial(roots, selection, abi)
        first_light_ids = set(plan["first_light_request_ids"])
        light_rows = [row for row in roots["DEV-A"] if row["request_id"] in first_light_ids]
        if len(light_rows) != 32 or len(first_light_ids) != 32:
            raise RuntimeError("FIRST_LIGHT_PANEL_IDENTITY")
        from surface_plan import build_state_views
        light_menus: list[dict[str, Any]] = []
        light_packets: dict[str, dict[str, str]] = {}
        for public in light_rows:
            views, texts = build_state_views(public, selection, abi)
            light_menus.extend(views)
            _merge_packets(light_packets, texts)
        parity_keys = plan["parity_feature_keys"]
        if any(key not in light_packets for key in parity_keys):
            raise RuntimeError("PARITY_KEY_NOT_IN_FIRST_LIGHT_PANEL")
        parity = store.parity_check(parity_keys, light_packets, repeat=True)
        if parity["status"] != "PASS_BYTE_IDENTICAL":
            raise RuntimeError("FIRST_LIGHT_FEATURE_PARITY_FAIL")

        light_records = []
        for menu in light_menus:
            monitor.check()
            light_records.append(score_menu(menu, light_packets, runtime, store, parity_check=True))
        light_predictions_path = attempt_dir / "PREDICTIONS-FIRST-LIGHT-DEV-A-v01.jsonl"
        parity_path = attempt_dir / "FIRST-LIGHT-PARITY-v01.json"
        write_jsonl(light_predictions_path, light_records)
        write_json(parity_path, {
            "status": "PASS_NATIVE_FEATURE_AND_SELECTOR_ACTION_PARITY",
            "feature_parity": parity, "selector_action_parity_menus": len(light_records),
            "per_menu_parity": sum(record["parity"] is not None for record in light_records),
            "panel_request_ids": [row["request_id"] for row in light_rows],
            "labels_opened": False, "truth_opened": False,
        })
        first_commit_files = [light_predictions_path, parity_path, attempt_dir / "ADMISSION-RECEIPT-v01.json"]
        first_commit = {
            "schema": "ff-greenfield-i-prediction-commit-v1", "status": "COMMITTED_BEFORE_TRUTH_EVALUATION",
            "attempt_id": ATTEMPT_ID, "stage": "FIRST_LIGHT_DEV_A",
            "contract_root": plan["contract_root"], "source_manifest_sha256": sha_file(SOURCE_MANIFEST_PATH),
            "run_plan_sha256": sha_file(PLAN_PATH), "population_manifest_sha256": plan["population_manifest_sha256"],
            "files": _record_sha_map(first_commit_files), "prediction_rows": len(light_records),
            "model_contact": True, "backbone_updates": 0, "selector_updates": 0,
            "truth_opened": False, "protected_evaluation_opened": False,
        }
        first_commit_path = attempt_dir / "PREDICTION-COMMIT-FIRST-LIGHT-v01.json"
        write_json(first_commit_path, first_commit)

        static_keys = set(all_packets)
        store.add_packets(all_packets)
        light_by_key = {_menu_key(record): record for record in light_records}
        initial_by_root: dict[str, list[dict[str, Any]]] = {"DEV-A": [], "DEV-B": []}
        initial_records: list[dict[str, Any]] = []
        for root in ("DEV-A", "DEV-B"):
            for menu in initial_menus[root]:
                monitor.check()
                record = light_by_key.get(_menu_key(menu))
                if record is None:
                    record = score_menu(menu, all_packets, runtime, store, parity_check=False)
                initial_by_root[root].append(record)
                initial_records.append(record)

        trajectories, rollout_decisions = run_trajectories(
            roots, plan["rollout_start_request_ids"], selection, source_map, runtime,
            store, initial_records, max_decisions=8)
        monitor.check()
        torch = runtime["torch"]
        torch.cuda.synchronize()
        allocator_reserved = int(torch.cuda.max_memory_reserved(0))
        allocator_allocated = int(torch.cuda.max_memory_allocated(0))
        if allocator_reserved > ALLOCATOR_CAP:
            raise RuntimeError("PYTORCH_RESERVED_MEMORY_CEILING_EXCEEDED")
        if store.encoder_rows > FEATURE_CAP or store.encoder_batches > 327_680:
            raise RuntimeError("ENCODER_RESOURCE_CAP_EXCEEDED")
        if store.head_rows > 4_194_304:
            raise RuntimeError("HEAD_SCORING_ROW_CAP_EXCEEDED")

        cache_receipt = store.finalize()
        catalog_path = attempt_dir / "FEATURE-CATALOG-v01.jsonl"
        catalog_rows = [{"feature_key": key, "feature_id": index, "text": store.packets[key]["text"],
                         "fact": store.packets[key]["fact"], "question": store.packets[key]["question"]}
                        for key, index in sorted(store.ids.items(), key=lambda item: item[1])]
        write_jsonl(catalog_path, catalog_rows)
        initial_paths = {}
        for root in ("DEV-A", "DEV-B"):
            path = attempt_dir / ("INITIAL-" + root + "-v01.jsonl")
            write_jsonl(path, initial_by_root[root])
            initial_paths[root] = path
        trajectory_path = attempt_dir / "TRAJECTORIES-DEV-AB-v01.jsonl"
        write_jsonl(trajectory_path, trajectories)
        rollout_decisions_path = attempt_dir / "ROLLOUT-DECISIONS-DEV-AB-v01.jsonl"
        write_jsonl(rollout_decisions_path, rollout_decisions)
        feature_manifest_path = attempt_dir / "FEATURE-CACHE-MANIFEST-v01.json"
        write_json(feature_manifest_path, {
            "status": "PASS_FEATURE_CACHE_COMMITTED", "cache": cache_receipt,
            "catalog_sha256": sha_file(catalog_path), "catalog_bytes": catalog_path.stat().st_size,
            "encoder_input_rows": store.encoder_rows, "encoder_batches_of_four": store.encoder_batches,
            "padded_token_count": store.padded_tokens, "tokenizer_rows": store.tokenizer_rows,
            "max_sequence_length": store.max_sequence_length_seen, "parity_rows": store.parity_rows,
            "parity_batches": store.parity_batches, "feature_extraction_seconds": store.extract_seconds,
            "parity_seconds": store.parity_seconds,
            "encoder_padding_and_repeat_overhead_rows": store.encoder_rows - store.next_id,
            "feature_key_requests": store.feature_key_requests,
            "feature_cache_hits": store.feature_cache_hits,
            "feature_cache_misses": store.feature_cache_misses,
            "head_scoring_rows_including_64_row_padding": store.head_rows,
            "head_forward_calls": store.head_calls, "head_seconds": store.head_seconds,
            "trainable_parameters": 0, "optimizer_updates": 0,
        })

        resource_result = monitor.stop()
        monitor = None
        gpu_end = gpu_snapshot()
        total_wall = time.perf_counter() - stage_wall_start
        if total_wall > STAGE_WALL_CAP:
            raise RuntimeError("TOTAL_STAGE_WALL_CAP_EXCEEDED")
        prior = prior_resource_usage()
        cumulative_gpu = prior["gpu_wall_seconds"] + total_wall
        cumulative_cpu = prior["cpu_seconds"] + PRECONTACT_CPU_RESERVE + resource_result["cpu_seconds_process_total"]
        if cumulative_gpu > GPU_WALL_CAP or cumulative_cpu > CPU_CAP:
            raise RuntimeError("CUMULATIVE_RESOURCE_CAP_EXCEEDED")
        if resource_result["working_set_peak_os_bytes"] > WORKING_SET_CAP or \
                resource_result["working_set_peak_sampled_bytes"] > WORKING_SET_CAP:
            raise RuntimeError("WORKING_SET_CEILING_EXCEEDED")
        resource_receipt_path = attempt_dir / "RESOURCE-RECEIPT-v01.json"
        resource_receipt = {
            "status": "PASS_RESOURCE_CAPS", "attempt_id": ATTEMPT_ID,
            "precontact_cpu_reserve_seconds": PRECONTACT_CPU_RESERVE,
            "precontact_cpu_capture": "NOT_INSTRUMENTED; conservatively charged as 300 seconds",
            "process_monitor": resource_result,
            "allocator": {"max_memory_reserved_bytes": allocator_reserved,
                          "max_memory_allocated_bytes": allocator_allocated,
                          "metric_scope": "extractor process PyTorch CUDA caching allocator only",
                          "device_wide_memory_claimed": False},
            "gpu_before": admission["gpu_aggregate_diagnostic"], "gpu_after": gpu_end,
            "gpu_wall_seconds": total_wall, "total_stage_wall_seconds": total_wall,
            "cumulative_cpu_upper_bound_seconds": cumulative_cpu,
            "cumulative_gpu_wall_seconds": cumulative_gpu,
            "encoder_rows": store.encoder_rows, "encoder_batches": store.encoder_batches,
            "head_scoring_rows": store.head_rows, "optimizer_updates": 0,
            "model_contact": True, "truth_opened": False,
        }
        write_json(resource_receipt_path, resource_receipt)

        commit_files = [first_commit_path, light_predictions_path, parity_path,
                        initial_paths["DEV-A"], initial_paths["DEV-B"], trajectory_path,
                        rollout_decisions_path, catalog_path, feature_manifest_path, store.path, resource_receipt_path,
                        attempt_dir / "ADMISSION-RECEIPT-v01.json"]
        commit = {
            "schema": "ff-greenfield-i-prediction-commit-v1", "status": "COMMITTED_BEFORE_TRUTH_EVALUATION",
            "attempt_id": ATTEMPT_ID, "stage": "DEV_A_B_INITIAL_AND_TRAJECTORIES",
            "contract_root": plan["contract_root"], "source_manifest_sha256": sha_file(SOURCE_MANIFEST_PATH),
            "run_plan_sha256": sha_file(PLAN_PATH), "population_manifest_sha256": plan["population_manifest_sha256"],
            "files": _record_sha_map(commit_files),
            "initial_prediction_menus": len(initial_records), "trajectory_count": len(trajectories),
            "rollout_decision_receipts": len(rollout_decisions),
            "trajectory_policies": ["R_NATIVE", "Q_NATIVE", "N_PUBLIC_U0", "C0_LEGACY", "C0_TYPED"],
            "trajectory_starts_by_root": {root: len(plan["rollout_start_request_ids"][root])
                                           for root in ("DEV-A", "DEV-B")},
            "dev_c_performance_opened": False, "truth_opened": False,
            "model_contact": True, "backbone_updates": 0, "selector_updates": 0,
            "protected_evaluation_opened": False,
        }
        commit_path = attempt_dir / "PREDICTION-COMMIT-DEV-AB-v01.json"
        write_json(commit_path, commit)

        resource_line = {
            "attempt_id": ATTEMPT_ID, "status": "PASS_PREDICTIONS_COMMITTED",
            "model_contact": True, "totals": {
                "gpu_wall_seconds": total_wall, "cpu_seconds": PRECONTACT_CPU_RESERVE + resource_result["cpu_seconds_process_total"],
                "encoder_rows": store.encoder_rows, "encoder_batches": store.encoder_batches,
                "head_rows": store.head_rows,
            }, "resource_receipt_sha256": sha_file(resource_receipt_path),
            "prediction_commit_sha256": sha_file(commit_path),
        }
        ledger_path = RUN_DIR / "RESOURCE-LEDGER-v01.jsonl"
        with ledger_path.open("a", encoding="utf-8", newline="\n") as stream:
            stream.write(json.dumps(resource_line, sort_keys=True) + "\n")
        final_result = {
            "status": "PASS_DEV_AB_PREDICTIONS_COMMITTED",
            "first_light_commit": str(first_commit_path), "first_light_commit_sha256": sha_file(first_commit_path),
            "dev_ab_commit": str(commit_path), "dev_ab_commit_sha256": sha_file(commit_path),
            "resource_receipt": str(resource_receipt_path),
            "feature_rows": store.next_id, "encoder_rows": store.encoder_rows,
            "head_rows": store.head_rows, "trajectory_count": len(trajectories),
            "rollout_decision_receipts": len(rollout_decisions),
            "truth_opened": False, "dev_c_opened": False,
        }
        write_json(attempt_dir / "ATTEMPT-CLOSE-v01.json", final_result)
        return final_result
    except Exception as exc:
        monitor_result = None
        if monitor is not None:
            try:
                monitor_result = monitor.stop()
            except Exception as monitor_exc:
                monitor_result = {"status": "FAIL", "error": repr(monitor_exc)}
        partial_cache = _preserve_partial_store(store)
        allocator = None
        if runtime is not None:
            try:
                torch = runtime["torch"]
                allocator = {"max_memory_reserved_bytes": int(torch.cuda.max_memory_reserved(0)),
                             "max_memory_allocated_bytes": int(torch.cuda.max_memory_allocated(0)),
                             "device_wide_memory_claimed": False}
            except Exception as alloc_exc:
                allocator = {"status": "UNAVAILABLE", "error": repr(alloc_exc)}
        failure = {
            "schema": "ff-greenfield-i-prediction-attempt-stop-v1", "attempt_id": ATTEMPT_ID,
            "status": "STOP_PRESERVED", "stage": "DEV_A_B_MODEL_CONTACT",
            "error_type": type(exc).__name__, "error": str(exc), "traceback": traceback.format_exc(),
            "model_contact": model_contact, "tokenizer_loaded": runtime is not None,
            "cuda_initialized": runtime is not None, "truth_opened": False,
            "admission": admission, "parity": parity, "partial_cache": partial_cache,
            "resource_monitor": monitor_result, "allocator": allocator,
            "admission_diagnostics": admission_diagnostics,
        }
        try:
            write_json(attempt_dir / "ATTEMPT-STOP-v01.json", failure)
        except Exception:
            pass
        raise


if __name__ == "__main__":
    print(json.dumps(main(), indent=2, sort_keys=True))
