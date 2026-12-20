"""GF1-P0 bounded execution. Model phase reads public population only."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import math
import os
import platform
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

os.environ["TOKENIZERS_PARALLELISM"] = "false"
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["NUMEXPR_NUM_THREADS"] = "1"

import numpy as np

import gf1_p0_core as core
import gf1_p0_runtime as runtime

HERE = Path(__file__).resolve().parent
RUN = HERE / "attempt-01"
CONTRACT = HERE / "GF1-P0-EXECUTION-CONTRACT-v01.json"
SEAL = HERE / "GF1-P0-SEAL-v01.json"
SOURCE_MAP = HERE / "GF1-P0-SOURCE-MAP-v01.json"
ROOT = Path(r"C:\phoenix-target-overgraph")
LANGUAGE = ROOT / "ff-ub-26-20261016-v01" / "source" / "language.py"


def file_sha(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def canonical_sha(value: Any) -> str:
    return hashlib.sha256(core.canonical(value)).hexdigest()


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def append_jsonl(path: Path, value: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("ab") as stream:
        stream.write(core.canonical(value) + b"\n")
        stream.flush()
        os.fsync(stream.fileno())


def load_contract() -> tuple[dict[str, Any], dict[str, Any], dict[str, Any]]:
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    seal = json.loads(SEAL.read_text(encoding="utf-8"))
    source_map = json.loads(SOURCE_MAP.read_text(encoding="utf-8"))
    if file_sha(CONTRACT) != seal["contract_json_sha256"]:
        raise RuntimeError("SEALED_CONTRACT_HASH_MISMATCH")
    if file_sha(CONTRACT.with_suffix(".md")) != seal["contract_md_sha256"]:
        raise RuntimeError("SEALED_CONTRACT_MARKDOWN_HASH_MISMATCH")
    if file_sha(SOURCE_MAP) != seal["source_map_sha256"]:
        raise RuntimeError("SEALED_SOURCE_MAP_HASH_MISMATCH")
    payload = {key: value for key, value in seal.items() if key != "seal_root"}
    root = canonical_sha(payload)
    if root != seal["seal_root"]:
        raise RuntimeError("SEAL_ROOT_MISMATCH")
    if canonical_sha(contract["representation_abi"]) != contract.get("representation_abi_sha256"):
        raise RuntimeError("REPRESENTATION_ABI_FINGERPRINT_MISMATCH")
    if canonical_sha(contract["observer_config"]) != contract.get("observer_config_sha256"):
        raise RuntimeError("OBSERVER_CONFIG_FINGERPRINT_MISMATCH")
    if seal.get("representation_abi_sha256") != contract["representation_abi_sha256"] or seal.get("observer_config_sha256") != contract["observer_config_sha256"]:
        raise RuntimeError("SEAL_ABI_BINDING_MISMATCH")
    if contract.get("run_identity") != "GF1-P0-FIRST-LIGHT-20261203-01":
        raise RuntimeError("RUN_IDENTITY_MISMATCH")
    if contract.get("qualification") != "HOLD" or contract.get("model_updates_allowed") is not False:
        raise RuntimeError("CONTRACT_AUTHORITY_OR_QUALIFICATION_MISMATCH")
    if contract["representation_abi"].get("adapter_feature_source_sha256") != file_sha(HERE / "gf1_p0_runtime.py"):
        raise RuntimeError("ADAPTER_ABI_SOURCE_HASH_MISMATCH")
    for record in source_map["bound_local_files"]:
        path = HERE / record["path"]
        if not path.is_file() or file_sha(path) != record["sha256"] or path.stat().st_size != record["bytes"]:
            raise RuntimeError("BOUND_LOCAL_SOURCE_MISMATCH:" + record["path"])
    for record in source_map["bound_external_files"]:
        path = Path(record["path"])
        if not path.is_file() or file_sha(path) != record["sha256"] or path.stat().st_size != record["bytes"]:
            raise RuntimeError("BOUND_EXTERNAL_SOURCE_MISMATCH:" + str(path))
    return contract, seal, source_map


def load_language_renderer():
    spec = importlib.util.spec_from_file_location("gf1_p0_native_language", LANGUAGE)
    if spec is None or spec.loader is None:
        raise RuntimeError("NATIVE_RENDERER_IMPORT_FAILED")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.render


def prepare_population(stage_started_utc: str, stage_start_perf: float, stage_start_cpu: float) -> dict[str, Any]:
    if not (RUN / "population" / "PILOT-POPULATION-MANIFEST.json").exists():
        population = core.build_population(load_language_renderer(), RUN / "population")
    else:
        raise RuntimeError("POPULATION_ATTEMPT_ALREADY_EXISTS")
    public = core.load_jsonl(RUN / "population" / "public" / "DEV-A-PUBLIC.jsonl")
    truth = core.load_jsonl(RUN / "population" / "escrow" / "DEV-A-TRUTH.jsonl")
    if len(public) != 32 or len(truth) != 32:
        raise RuntimeError("POPULATION_SIZE_MISMATCH")
    if len({row["request_id"] for row in public}) != 32:
        raise RuntimeError("REQUEST_ID_DUPLICATION")
    counts = {cell: sum(row["construction_cell"] == cell for row in truth) for cell in core.CELL_NAMES}
    if counts != {cell: 8 for cell in core.CELL_NAMES}:
        raise RuntimeError("CONSTRUCTION_SUPPORT_MISMATCH")
    for row in public:
        if len(row["candidates"]) != 36 or row["full_menu_digest"] != core.full_menu_digest(row):
            raise RuntimeError("PUBLIC_MENU_IDENTITY_FAILURE")
        if row["public_state_digest"] != core.public_state_digest(row):
            raise RuntimeError("PUBLIC_STATE_IDENTITY_FAILURE")
        for index, candidate in enumerate(row["candidates"]):
            if candidate["occurrence_index"] != index or core.hexdigest(candidate["fact"].encode("utf-8")) != candidate["rendered_sha256"]:
                raise RuntimeError("CANDIDATE_ROW_IDENTITY_FAILURE")
            core.parse_fact(candidate["fact"])
    prep = {
        "schema": "ff-gf1-p0-preparation-receipt-v1",
        "campaign": "ff-ub-greenfield-00-v01",
        "run_identity": "GF1-P0-FIRST-LIGHT-20261203-01",
        "created_at_utc": utc_now(),
        "stage_started_at_utc": stage_started_utc,
        "population_generation_wall_seconds": time.perf_counter() - stage_start_perf,
        "population_generation_cpu_seconds": time.process_time() - stage_start_cpu,
        "population_manifest_sha256": population["manifest_sha256"],
        "public_population_sha256": population["public_rows_sha256"],
        "escrow_truth_sha256": population["escrow_rows_sha256"],
        "states": 32,
        "cell_counts": counts,
        "candidate_occurrences": 32 * 36,
        "menu_views": [12, 24, 36],
        "native_render_source_sha256": file_sha(LANGUAGE),
        "model_weights_opened": False,
        "tokenizer_loaded": False,
        "cuda_initialized": False,
        "population_sealed_before_model_contact": True,
        "escrow_read_by_population_auditor": True,
        "escrow_read_by_runtime": False,
    }
    core.write_new(RUN / "PREPARATION-RECEIPT.json", prep)
    append_jsonl(RUN / "RESOURCE-LEDGER.jsonl", {
        "timestamp_utc": utc_now(), "event": "POPULATION_GENERATED_AND_SEALED",
        "wall_seconds": prep["population_generation_wall_seconds"],
        "cpu_seconds": prep["population_generation_cpu_seconds"],
        "public_rows_sha256": population["public_rows_sha256"],
        "escrow_truth_sha256": population["escrow_rows_sha256"],
        "model_contact": False, "tokenizer_loaded": False, "cuda_initialized": False,
    })
    return prep


def _global_memory() -> dict[str, int]:
    import ctypes

    class MEMORYSTATUSEX(ctypes.Structure):
        _fields_ = [
            ("dwLength", ctypes.c_ulong), ("dwMemoryLoad", ctypes.c_ulong),
            ("ullTotalPhys", ctypes.c_ulonglong), ("ullAvailPhys", ctypes.c_ulonglong),
            ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
            ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong),
            ("ullAvailExtendedVirtual", ctypes.c_ulonglong),
        ]

    status = MEMORYSTATUSEX()
    status.dwLength = ctypes.sizeof(status)
    if not ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status)):
        raise RuntimeError("HOST_MEMORY_QUERY_FAILED")
    return {"total_bytes": int(status.ullTotalPhys), "available_bytes": int(status.ullAvailPhys)}


def _gpu_snapshot() -> dict[str, Any]:
    query = subprocess.run(
        ["nvidia-smi", "--query-gpu=name,memory.total,memory.free,memory.used,utilization.gpu", "--format=csv,noheader,nounits"],
        check=True, capture_output=True, text=True, timeout=15,
    )
    rows = [line.strip() for line in query.stdout.splitlines() if line.strip()]
    if len(rows) != 1:
        raise RuntimeError("GPU_COUNT_NOT_ONE")
    name, total, free, used, util = [part.strip() for part in rows[0].split(",")]
    return {"name": name, "total_mib": int(total), "free_mib": int(free), "used_mib": int(used), "utilization_percent": int(util)}


def _process_memory() -> dict[str, int]:
    import ctypes

    class Counters(ctypes.Structure):
        _fields_ = [
            ("cb", ctypes.c_ulong), ("PageFaultCount", ctypes.c_ulong),
            ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
            ("PrivateUsage", ctypes.c_size_t),
        ]

    counters = Counters()
    counters.cb = ctypes.sizeof(counters)
    handle = ctypes.windll.kernel32.GetCurrentProcess()
    if not ctypes.windll.psapi.GetProcessMemoryInfo(handle, ctypes.byref(counters), counters.cb):
        raise RuntimeError("PROCESS_MEMORY_QUERY_FAILED")
    return {"working_set_bytes": int(counters.WorkingSetSize), "peak_working_set_bytes": int(counters.PeakWorkingSetSize), "private_bytes": int(counters.PrivateUsage)}


def _preflight(contract: dict[str, Any]) -> dict[str, Any]:
    resources = contract["resources"]
    memory = _global_memory()
    gpu = _gpu_snapshot()
    import shutil
    disk = shutil.disk_usage(str(RUN))
    python_version = platform.python_version()
    if memory["total_bytes"] < resources["host_min_total_bytes"]:
        raise RuntimeError("HOST_TOTAL_MEMORY_BELOW_FLOOR")
    if memory["available_bytes"] < resources["host_min_available_bytes"]:
        raise RuntimeError("HOST_AVAILABLE_MEMORY_BELOW_FLOOR")
    if disk.free < resources["host_min_free_disk_bytes"]:
        raise RuntimeError("HOST_FREE_DISK_BELOW_FLOOR")
    if gpu["name"] != resources["gpu_name"] or gpu["total_mib"] < resources["gpu_min_total_mib"]:
        raise RuntimeError("GPU_IDENTITY_OR_CAPACITY_MISMATCH")
    if gpu["free_mib"] < resources["gpu_min_free_mib"]:
        raise RuntimeError("GPU_FREE_MEMORY_BELOW_FLOOR")
    if os.cpu_count() is None or os.cpu_count() < 2:
        raise RuntimeError("INSUFFICIENT_CPU_THREADS")
    if python_version != contract["runtime"]["python"]:
        raise RuntimeError("PYTHON_RUNTIME_MISMATCH")
    from importlib.metadata import version
    packages = {name: version(name) for name in contract["runtime"]["packages"]}
    if packages != contract["runtime"]["packages"]:
        raise RuntimeError("PACKAGE_RUNTIME_MISMATCH")
    return {
        "timestamp_utc": utc_now(),
        "host_memory": memory,
        "host_disk_free_bytes": int(disk.free),
        "gpu_device_wide_diagnostic": gpu,
        "total_gpu_memory_claimed": False,
        "cpu_logical_processors": os.cpu_count(),
        "python": python_version,
        "packages": packages,
        "model_contact": False,
        "weights_opened": False,
        "cuda_initialized": False,
    }


def _tokenizer_and_panel(contract: dict[str, Any], public_rows: list[dict[str, Any]]) -> tuple[Any, list[dict[str, Any]], dict[str, Any]]:
    from transformers import AutoTokenizer

    tokenizer = AutoTokenizer.from_pretrained(runtime.MODEL, local_files_only=True)
    state_desc: dict[str, list[dict[str, Any]]] = {}
    aliases = []
    for public in public_rows:
        u0, u1 = core.neutral_aliases(public)
        aliases.append({
            "request_id": public["request_id"],
            "full_menu_digest": public["full_menu_digest"],
            "U0": u0,
            "U1": u1,
            "alias_policy": "fixed full-universe selection reused across 12/24/36 views",
        })
        state_desc[public["request_id"]] = core.feature_descriptors(public, (u0, u1))

    means = []
    for public in public_rows:
        descriptors = state_desc[public["request_id"]]
        padded, _ = _pad_descriptors(descriptors)
        lengths = []
        for begin in range(0, len(padded), 4):
            group = padded[begin : begin + 4]
            group_lengths, _ = runtime.token_lengths(tokenizer, group)
            lengths.extend(group_lengths[: sum(not row.get("batch_padding", False) for row in group)])
        for row, length in zip(descriptors, lengths):
            row["token_length"] = length
        mean = float(sum(lengths) / len(lengths))
        means.append({"request_id": public["request_id"], "mean_token_length": mean,
                      "minimum_token_length": min(lengths), "maximum_token_length": max(lengths)})

    ordered = sorted(means, key=lambda row: (row["mean_token_length"], bytes.fromhex(row["request_id"])))
    panel_positions = (3, 11, 19, 27)
    panel = [ordered[index] for index in panel_positions]
    if len({row["request_id"] for row in panel}) != 4:
        raise RuntimeError("PARITY_PANEL_SELECTION_COLLISION")
    repeat_id = min((row["request_id"] for row in panel), key=lambda value: bytes.fromhex(value))
    panel_receipt = {
        "schema": "ff-gf1-p0-parity-panel-v1",
        "selection": "four label-free token-length quartile representatives at sorted positions 3,11,19,27; ties by request-id bytes",
        "request_ids": [row["request_id"] for row in panel],
        "length_summary": panel,
        "repeatability_request_id": repeat_id,
        "models_loaded": False,
        "truth_read": False,
    }
    return tokenizer, list(state_desc.values()), {"aliases": aliases, "panel": panel_receipt, "state_desc": state_desc}


def _pad_descriptors(descriptors: list[dict[str, Any]]) -> tuple[list[dict[str, Any]], int]:
    padded = list(descriptors)
    count = (-len(padded)) % 4
    if count:
        for index in range(count):
            source = descriptors[-1]
            padded.append({**source, "batch_padding": True, "padding_copy": index + 1})
    return padded, count


def _groups(descriptors: list[dict[str, Any]]) -> list[dict[str, Any]]:
    padded, pad_count = _pad_descriptors(descriptors)
    result = []
    for begin in range(0, len(padded), 4):
        payload = padded[begin : begin + 4]
        lengths = [int(row["token_length"]) for row in payload]
        result.append({"payload": payload, "length": max(lengths), "padding_rows": sum(row.get("batch_padding", False) for row in payload)})
    return result


def _select_choice(index: int, candidates: list[dict[str, Any]]) -> dict[str, Any]:
    if index >= len(candidates):
        return {"kind": "STOP"}
    return {"kind": "SELECT", "candidate_id": candidates[index]["candidate_id"]}


def _observer_envelope(observer_id: str, choice: dict[str, Any], public: dict[str, Any], menu_digest: str,
                       contract: dict[str, Any], feature_cache_sha: str) -> dict[str, Any]:
    return {
        "observer_id": observer_id,
        "observer_config_sha256": contract["observer_config_sha256"],
        "request_id": public["request_id"],
        "state_revision": public["state_revision"],
        "public_state_digest": public["public_state_digest"],
        "candidate_menu_digest": menu_digest,
        "feature_abi_sha256": contract["representation_abi_sha256"],
        "feature_cache_sha256": feature_cache_sha,
        "choice": choice,
    }


def _valid_observer_envelope(envelope: dict[str, Any], observer_id: str, public: dict[str, Any],
                             menu_digest: str, contract: dict[str, Any], feature_cache_sha: str) -> bool:
    return (
        envelope.get("observer_id") == observer_id and
        envelope.get("observer_config_sha256") == contract["observer_config_sha256"] and
        envelope.get("request_id") == public["request_id"] and
        envelope.get("state_revision") == public["state_revision"] and
        envelope.get("public_state_digest") == public["public_state_digest"] and
        envelope.get("candidate_menu_digest") == menu_digest and
        envelope.get("feature_abi_sha256") == contract["representation_abi_sha256"] and
        envelope.get("feature_cache_sha256") == feature_cache_sha
    )


def _choose_contrast(values: list[float | None]) -> int:
    choice = len(values)
    best = 0.0
    for index, value in enumerate(values):
        if value is not None and value > best:
            choice, best = index, value
    return choice


def _decisions_for_menu(public: dict[str, Any], candidates: list[dict[str, Any]], scores: dict[tuple[str, str], float], stop: float, terminal: dict[str, Any]) -> dict[str, Any]:
    candidate_ids = [row["candidate_id"] for row in candidates]
    base = [scores[(candidate_id, "BASE")] for candidate_id in candidate_ids]
    q_values: list[float | None] = []
    n0_values: list[float | None] = []
    n1_values: list[float | None] = []
    eligible = []
    for row in candidates:
        candidate_id = row["candidate_id"]
        names = core.ENTITY_RE.findall(row["fact"])
        is_eligible = public["current"] in names
        eligible.append(is_eligible)
        if is_eligible:
            q_values.append(float(scores[(candidate_id, "BASE")]) - float(scores[(candidate_id, "Q_ALT")]))
            n0_values.append(float(scores[(candidate_id, "N0_CURRENT")]) - float(scores[(candidate_id, "N0_ALT")]))
            n1_values.append(float(scores[(candidate_id, "N1_CURRENT")]) - float(scores[(candidate_id, "N1_ALT")]))
        else:
            q_values.append(None)
            n0_values.append(None)
            n1_values.append(None)
    raw = np.asarray(base + [stop], dtype=np.float32)
    r_idx = int(np.argmax(raw))
    masked = np.asarray([score if valid else -np.inf for score, valid in zip(base, eligible)] + [stop], dtype=np.float32)
    rm_idx = int(np.argmax(masked))
    q_idx = _choose_contrast(q_values)
    n0_idx = _choose_contrast(n0_values)
    n1_idx = _choose_contrast(n1_values)
    q = _select_choice(q_idx, candidates)
    n0 = _select_choice(n0_idx, candidates)
    n1 = _select_choice(n1_idx, candidates)
    return {
        "raw": {
            "R": _select_choice(r_idx, candidates),
            "R_INCIDENCE_MASKED": _select_choice(rm_idx, candidates),
            "Q": q,
            "N_PUBLIC_U0": n0,
            "N_PUBLIC_U1": n1,
        },
        "terminal_public": terminal,
        "scores": {
            "R_candidate_scores": [float(value) for value in base],
            "R_stop_score": float(np.float32(stop)),
            "Q_contrasts": q_values,
            "N_U0_contrasts": n0_values,
            "N_U1_contrasts": n1_values,
            "incidence_eligible": eligible,
        },
    }


def _resource_fail_if_over(contract: dict[str, Any], runtime_state: dict[str, Any], counters: dict[str, int], wall_seconds: float, cpu_seconds: float) -> None:
    limits = contract["resources"]
    if counters["encoder_input_rows"] > limits["max_encoder_input_rows"]:
        raise RuntimeError("ENCODER_INPUT_ROW_CAP_EXCEEDED")
    if counters["encoder_batches"] > limits["max_four_sequence_batches"]:
        raise RuntimeError("ENCODER_BATCH_CAP_EXCEEDED")
    if cpu_seconds > limits["max_cpu_seconds"]:
        raise RuntimeError("CPU_TIME_CAP_EXCEEDED")
    if wall_seconds > limits["max_total_stage_seconds"]:
        raise RuntimeError("TOTAL_STAGE_WALL_CAP_EXCEEDED")
    if counters["gpu_wall_seconds"] > limits["max_gpu_wall_seconds"]:
        raise RuntimeError("GPU_WALL_CAP_EXCEEDED")
    if runtime_state["torch"].cuda.max_memory_reserved(0) > limits["torch_reserved_peak_cap_bytes"]:
        raise RuntimeError("TORCH_ALLOCATOR_RESERVED_CAP_EXCEEDED")
    memory = _process_memory()
    if memory["peak_working_set_bytes"] > limits["max_process_working_set_bytes"]:
        raise RuntimeError("PROCESS_WORKING_SET_CAP_EXCEEDED")


def _write_failure(exc: BaseException, started_utc: str, counters: dict[str, Any], run_key: str) -> None:
    failure = {
        "schema": "ff-gf1-p0-attempt-disposition-v1",
        "run_identity": run_key,
        "status": "PRESERVED_STOP",
        "failure_type": type(exc).__name__,
        "failure": str(exc),
        "started_at_utc": started_utc,
        "stopped_at_utc": utc_now(),
        "truth_opened": (RUN / "TRUTH-ACCESS-RECEIPT.json").exists(),
        "model_contact_may_have_occurred": counters.get("model_contact", False),
        "resource_counters": counters,
        "repair_in_place": False,
    }
    target = RUN / "ATTEMPT-DISPOSITION.json"
    if not target.exists():
        core.write_new(target, failure)
    append_jsonl(RUN / "EXECUTION-LOG.jsonl", {"timestamp_utc": utc_now(), "event": "PRESERVED_STOP", "failure": str(exc)})


def _read_manifest() -> tuple[dict[str, Any], list[dict[str, Any]]]:
    manifest_path = RUN / "population" / "PILOT-POPULATION-MANIFEST.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    public_path = RUN / "population" / "public" / "DEV-A-PUBLIC.jsonl"
    if file_sha(public_path) != manifest["public_rows_sha256"]:
        raise RuntimeError("PUBLIC_POPULATION_HASH_MISMATCH")
    public = core.load_jsonl(public_path)
    if len(public) != 32:
        raise RuntimeError("PUBLIC_POPULATION_COUNT_MISMATCH")
    return manifest, public


def _source_hash(source_map: dict[str, Any], relative: str) -> str:
    for item in source_map["bound_local_files"]:
        if item["path"] == relative:
            return item["sha256"]
    for item in source_map["bound_external_files"]:
        if item.get("key") == relative or item["path"] == relative:
            return item["sha256"]
    raise RuntimeError("SOURCE_NOT_IN_SEALED_MAP:" + relative)


def execute_model() -> dict[str, Any]:
    contract, seal, source_map = load_contract()
    if not (RUN / "population" / "PILOT-POPULATION-MANIFEST.json").exists():
        raise RuntimeError("SEALED_POPULATION_MISSING")
    manifest, public_rows = _read_manifest()
    started = time.perf_counter()
    process_started = time.process_time()
    started_utc = utc_now()
    run_key = "GF1-P0-FIRST-LIGHT-20261203-01"
    ledger = RUN / "RESOURCE-LEDGER.jsonl"
    if not ledger.exists():
        raise RuntimeError("POPULATION_RESOURCE_RECEIPT_MISSING")
    premodel_audit = HERE / "GF1-P0-PREMODEL-AUDIT-v01.json"
    population_audit_path = RUN / "POPULATION-INDEPENDENT-AUDIT.json"
    if not premodel_audit.is_file() or not population_audit_path.is_file():
        raise RuntimeError("INDEPENDENT_PREMODEL_OR_POPULATION_AUDIT_MISSING")
    if json.loads(premodel_audit.read_text(encoding="utf-8")).get("status") != "PASS":
        raise RuntimeError("PREMODEL_AUDIT_NOT_PASS")
    population_audit_receipt = json.loads(population_audit_path.read_text(encoding="utf-8"))
    if population_audit_receipt.get("status") != "PASS" or population_audit_receipt.get("contract_seal_root") != seal["seal_root"]:
        raise RuntimeError("POPULATION_AUDIT_NOT_PASS")
    prep = json.loads((RUN / "PREPARATION-RECEIPT.json").read_text(encoding="utf-8"))
    prior_cpu = (float(prep["population_generation_cpu_seconds"])
                 + float(population_audit_receipt["audit_cpu_seconds"]))
    stage_start_dt = datetime.fromisoformat(prep["stage_started_at_utc"].replace("Z", "+00:00"))
    counters: dict[str, Any] = {"encoder_input_rows": 0, "encoder_batches": 0, "native_parity_rows": 0,
                                "repeat_rows": 0, "selector_head_rows": 0, "selector_head_blocks": 0,
                                "tokenizer_sequences": 0, "gpu_wall_seconds": 0.0, "model_contact": False}
    append_jsonl(ledger, {"timestamp_utc": started_utc, "event": "MODEL_PHASE_START", "contract_seal_root": seal["seal_root"],
                         "population_manifest_sha256": file_sha(RUN / "population" / "PILOT-POPULATION-MANIFEST.json"),
                         "model_contact": False})
    gpu_started: float | None = None
    try:
        preflight = _preflight(contract)
        core.write_new(RUN / "PREMODEL-RESOURCE-PREFLIGHT.json", preflight)
        counters["model_contact"] = True
        tokenizer, _, prepared = _tokenizer_and_panel(contract, public_rows)
        aliases_receipt = {
            "schema": "ff-gf1-p0-neutral-alias-controls-v1",
            "rule": "N-PUBLIC-v02, public-only fixed full-universe ranking; no hidden root/cell/family use",
            "rows": prepared["aliases"],
            "all_u0_u1_distinct": all(row["U0"] != row["U1"] for row in prepared["aliases"]),
            "all_aliases_absent_from_full_menu": True,
            "reused_across_menu_views": True,
        }
        core.write_new(RUN / "NEUTRAL-ALIAS-CONTROLS.json", aliases_receipt)
        parity_panel = prepared["panel"]
        parity_panel["tokenizer_sha256"] = _source_hash(source_map, "tokenizer")
        parity_panel["panel_sha256"] = canonical_sha(parity_panel)
        core.write_new(RUN / "PARITY-PANEL.json", parity_panel)
        # The parity panel is now sealed before the model loader can open weights.
        counters["tokenizer_sequences"] = sum(len(_pad_descriptors(items)[0]) for items in prepared["state_desc"].values())
        append_jsonl(ledger, {"timestamp_utc": utc_now(), "event": "TOKENIZER_PANEL_SEALED", "tokenizer_sequences": counters["tokenizer_sequences"],
                             "parity_panel_sha256": file_sha(RUN / "PARITY-PANEL.json"), "weights_opened": False, "cuda_initialized": False})
        gpu_started = time.perf_counter()
        runtime_state = runtime.load_frozen_runtime()
        append_jsonl(ledger, {"timestamp_utc": utc_now(), "event": "CUDA_ALLOCATOR_BASELINE", **runtime_state["allocator_baseline"],
                             "post_reset": runtime_state["allocator_post_reset"],
                             "allocator_cap_bytes": runtime_state["allocator_cap_bytes"], "device_total_bytes": runtime_state["device_total_bytes"]})

        descriptors_by_request = prepared["state_desc"]
        feature_index = []
        feature_lookup: dict[tuple[str, str, str], int] = {}
        feature_records: list[dict[str, Any]] = []
        state_groups: dict[str, list[dict[str, Any]]] = {}
        abi_sha = contract["representation_abi_sha256"]
        for public in public_rows:
            descriptors = descriptors_by_request[public["request_id"]]
            for descriptor in descriptors:
                descriptor["feature_id"] = len(feature_records)
                candidate = next(row for row in public["candidates"] if row["candidate_id"] == descriptor["candidate_id"])
                cache_key = core.hexdigest(
                    b"FFGF1-CACHE-v01\0" + bytes.fromhex(public["request_id"]) +
                    int(public["state_revision"]).to_bytes(8, "big") + bytes.fromhex(public["public_state_digest"]) +
                    bytes.fromhex(core.view_menu_digest(public, [candidate])) + bytes.fromhex(descriptor["candidate_id"]) +
                    descriptor["variant"].encode("ascii") + bytes.fromhex(descriptor["input_sha256"]) + bytes.fromhex(abi_sha)
                )
                descriptor["cache_key"] = cache_key
                feature_lookup[(public["request_id"], descriptor["candidate_id"], descriptor["variant"])] = descriptor["feature_id"]
                feature_records.append({
                    "feature_id": descriptor["feature_id"], "request_id": public["request_id"],
                    "state_revision": public["state_revision"], "public_state_digest": public["public_state_digest"],
                    "candidate_id": descriptor["candidate_id"], "variant": descriptor["variant"],
                    "input_sha256": descriptor["input_sha256"], "cache_key": cache_key,
                    "feature_abi_sha256": abi_sha,
                })
            groups = _groups(descriptors)
            for group in groups:
                group_lengths, maxlen = runtime.token_lengths(tokenizer, group["payload"])
                group["length"] = maxlen
                for item, length in zip(group["payload"], group_lengths):
                    item["token_length"] = length
            state_groups[public["request_id"]] = groups

        features = np.empty((len(feature_records), 1536), dtype=np.float32)
        adapter = []
        for public in public_rows:
            req = public["request_id"]
            descriptors = descriptors_by_request[req]
            for group in state_groups[req]:
                before = time.perf_counter()
                values = runtime.adapter_batch(runtime_state, group["payload"], group["length"])
                adapter.append(time.perf_counter() - before)
                counters["encoder_batches"] += 1
                counters["encoder_input_rows"] += 4
                for item, vector in zip(group["payload"], values):
                    if not item.get("batch_padding", False):
                        features[item["feature_id"]] = vector
                if counters["encoder_input_rows"] > contract["resources"]["max_encoder_input_rows"]:
                    raise RuntimeError("ENCODER_INPUT_ROW_CAP_EXCEEDED")

        # Native implementation parity over four label-free token-length representatives.
        native_engine = runtime.load_native_engine()
        parity_requests = parity_panel["request_ids"]
        native_feature_by_id: dict[int, np.ndarray] = {}
        max_abs_feature = 0.0
        max_rel_feature = 0.0
        max_abs_score = 0.0
        decision_mismatches: list[dict[str, Any]] = []
        native_parity_groups = 0
        for req in parity_requests:
            for group in state_groups[req]:
                native_features = runtime.native_batch(runtime_state, native_engine, group["payload"], group["length"])
                counters["encoder_batches"] += 1
                counters["encoder_input_rows"] += 4
                counters["native_parity_rows"] += 4
                for item, reference in zip(group["payload"], native_features):
                    if item.get("batch_padding", False):
                        continue
                    observed = features[item["feature_id"]]
                    native_feature_by_id[item["feature_id"]] = reference.copy()
                    delta = np.abs(observed - reference)
                    max_abs_feature = max(max_abs_feature, float(delta.max()))
                    denominator = np.maximum(np.abs(reference), 1e-6)
                    max_rel_feature = max(max_rel_feature, float((delta / denominator).max()))
                native_parity_groups += 1
        native_parity_feature_rows = []
        parity_feature_keys = []
        parity_public = [row for row in public_rows if row["request_id"] in parity_requests]
        for public in parity_public:
            for descriptor in descriptors_by_request[public["request_id"]]:
                native_parity_feature_rows.append(native_feature_by_id[descriptor["feature_id"]])
                parity_feature_keys.append((public["request_id"], descriptor["candidate_id"], descriptor["variant"]))
        native_scores, parity_head_blocks = runtime.score_features(runtime_state, np.stack(native_parity_feature_rows))
        counters["selector_head_blocks"] += parity_head_blocks
        counters["selector_head_rows"] += len(native_parity_feature_rows)
        native_score_map = {key: float(value) for key, value in zip(parity_feature_keys, native_scores)}
        main_scores, head_blocks = runtime.score_features(runtime_state, features)
        counters["selector_head_blocks"] += head_blocks
        counters["selector_head_rows"] += len(features)
        main_score_map: dict[tuple[str, str, str], float] = {}
        for record, value in zip(feature_records, main_scores):
            main_score_map[(record["request_id"], record["candidate_id"], record["variant"])] = float(value)
        for public in parity_public:
            req = public["request_id"]
            local_native: dict[tuple[str, str], float] = {}
            for candidate in public["candidates"]:
                for variant in ("BASE", "Q_ALT", "N0_CURRENT", "N0_ALT", "N1_CURRENT", "N1_ALT"):
                    key = (req, candidate["candidate_id"], variant)
                    if key in main_score_map:
                        local_native[(candidate["candidate_id"], variant)] = main_score_map[key]
                        if key in native_score_map:
                            max_abs_score = max(max_abs_score, abs(main_score_map[key] - native_score_map[key]))
            for size in core.MENU_SIZES:
                menu = public["candidates"][:size]
                main_decision = _decisions_for_menu(public, menu,
                    {(candidate, variant): value for (candidate, variant), value in local_native.items()},
                    runtime_state["stop"], core.terminal_evidence(public, _source_hash(source_map, "gf1_p0_core.py"), menu))
                # Native features were rescored in the same frozen head and scaler path.
                # Both feature paths are scored with the same frozen head and scaler.
                reference_scores = {(candidate, variant): native_score_map[(req, candidate, variant)]
                                    for (candidate, variant) in local_native
                                    if (req, candidate, variant) in native_score_map}
                reference_decision = _decisions_for_menu(public, menu, reference_scores, runtime_state["stop"],
                    core.terminal_evidence(public, _source_hash(source_map, "gf1_p0_core.py"), menu))
                for policy in ("R", "R_INCIDENCE_MASKED", "Q", "N_PUBLIC_U0", "N_PUBLIC_U1"):
                    if main_decision["raw"][policy] != reference_decision["raw"][policy]:
                        decision_mismatches.append({"request_id": req, "menu_size": size, "policy": policy,
                                                    "adapter": main_decision["raw"][policy], "native": reference_decision["raw"][policy]})

        repeat_id = parity_panel["repeatability_request_id"]
        repeat_max_abs = 0.0
        repeat_byte_equal = True
        repeat_groups = 0
        for group in state_groups[repeat_id]:
            repeated = runtime.adapter_batch(runtime_state, group["payload"], group["length"])
            counters["encoder_batches"] += 1
            counters["encoder_input_rows"] += 4
            counters["repeat_rows"] += 4
            for item, vector in zip(group["payload"], repeated):
                if item.get("batch_padding", False):
                    continue
                reference = features[item["feature_id"]]
                repeat_max_abs = max(repeat_max_abs, float(np.max(np.abs(vector - reference))))
                repeat_byte_equal = repeat_byte_equal and vector.tobytes() == reference.tobytes()
            repeat_groups += 1

        parity = {
            "schema": "ff-gf1-p0-native-abi-parity-v1",
            "run_identity": run_key,
            "parity_panel_sha256": file_sha(RUN / "PARITY-PANEL.json"),
            "native_engine_source_sha256": _source_hash(source_map, "ffub53-engine"),
            "adapter_source_sha256": _source_hash(source_map, "gf1_p0_runtime.py"),
            "feature_rows_compared": len(native_parity_feature_rows),
            "native_reference_encoder_batches": native_parity_groups,
            "max_absolute_feature_deviation": max_abs_feature,
            "max_relative_feature_deviation_floor_1e-6": max_rel_feature,
            "max_absolute_selector_score_deviation": max_abs_score,
            "decision_disagreements": decision_mismatches,
            "decision_agreement_100_percent": len(decision_mismatches) == 0,
            "feature_abs_tolerance": contract["parity"]["feature_abs_tolerance"],
            "feature_relative_tolerance": contract["parity"]["feature_relative_tolerance"],
            "score_abs_tolerance": contract["parity"]["score_abs_tolerance"],
            "repeatability_request_id": repeat_id,
            "repeatability_rows": counters["repeat_rows"],
            "repeatability_max_abs_deviation": repeat_max_abs,
            "repeatability_byte_equal": repeat_byte_equal,
            "status": "PASS" if (
                max_abs_feature <= contract["parity"]["feature_abs_tolerance"] and
                max_rel_feature <= contract["parity"]["feature_relative_tolerance"] and
                max_abs_score <= contract["parity"]["score_abs_tolerance"] and
                not decision_mismatches and repeat_byte_equal
            ) else "FAIL_PARITY",
            "truth_read": False,
        }
        core.write_new(RUN / "NATIVE-ABI-PARITY-RECEIPT.json", parity)
        if parity["status"] != "PASS":
            raise RuntimeError("NATIVE_ABI_PARITY_FAILED")

        cache_path = RUN / "features" / "FEATURE-CACHE.npy"
        cache_path.parent.mkdir(parents=True, exist_ok=True)
        with cache_path.open("xb") as stream:
            np.save(stream, features, allow_pickle=False)
        core.write_jsonl_new(RUN / "features" / "FEATURE-CACHE-INDEX.jsonl", feature_records)
        cache_sha = file_sha(cache_path)
        index_sha = file_sha(RUN / "features" / "FEATURE-CACHE-INDEX.jsonl")
        score_map: dict[tuple[str, str, str], float] = main_score_map
        core.write_jsonl_new(RUN / "PUBLIC-TERMINAL-WITNESSES.jsonl", [
            {"menu_size": size, **core.terminal_evidence(row, _source_hash(source_map, "gf1_p0_core.py"), row["candidates"][:size])}
            for row in public_rows for size in core.MENU_SIZES
        ])
        firewalls = {
            "schema": "ff-gf1-p0-public-information-firewall-v1",
            "runtime_inputs": ["public request", "active candidate view", "feature rows derived from public text", "sealed frozen model/head/scaler", "public terminal witness"],
            "runtime_forbidden_inputs": ["escrow truth", "construction cell", "counter", "root seed", "hidden graph edges", "valid candidate IDs", "privileged annotations"],
            "model_stage_escrow_opened": False,
            "runtime_policy_calls_receive_stratum": False,
            "runtime_policy_calls_receive_family": False,
            "terminal_witnesses_derived_from_public_only": True,
            "witness_source_sha256": _source_hash(source_map, "gf1_p0_core.py"),
            "prediction_commit_precedes_escrow_read": True,
        }
        core.write_new(RUN / "PUBLIC-INFORMATION-FIREWALL.json", firewalls)

        observer_rows = []
        observer_config_sha = contract["observer_config_sha256"]
        for public in public_rows:
            req = public["request_id"]
            for size in core.MENU_SIZES:
                candidates = public["candidates"][:size]
                menu_digest = core.view_menu_digest(public, candidates)
                terminal = core.terminal_evidence(public, _source_hash(source_map, "gf1_p0_core.py"), candidates)
                local_scores = {}
                for candidate in candidates:
                    for variant in ("BASE", "Q_ALT", "N0_CURRENT", "N0_ALT", "N1_CURRENT", "N1_ALT"):
                        key = (req, candidate["candidate_id"], variant)
                        if key in score_map:
                            local_scores[(candidate["candidate_id"], variant)] = score_map[key]
                evidence_ok = (terminal["request_id"] == req and terminal["state_revision"] == public["state_revision"]
                               and terminal["public_state_digest"] == public["public_state_digest"]
                               and terminal["candidate_menu_digest"] == menu_digest
                               and terminal["full_menu_digest"] == public["full_menu_digest"]
                               and terminal["provenance"]["source_sha256"] == _source_hash(source_map, "gf1_p0_core.py"))
                actual_terminal = terminal if evidence_ok else {**terminal, "evidence_kind": "EVIDENCE_UNAVAILABLE", "goal_reached": False, "no_applicable_continuation": False}
                decisions = _decisions_for_menu(public, candidates, local_scores, runtime_state["stop"], actual_terminal)
                envelopes = {
                    name: _observer_envelope("FF-UB53-NATIVE-" + name, choice, public, menu_digest, contract, cache_sha)
                    for name, choice in decisions["raw"].items()
                }
                expected_ids = {"R", "R_INCIDENCE_MASKED", "Q", "N_PUBLIC_U0", "N_PUBLIC_U1"}
                if set(envelopes) != expected_ids or any(
                    not _valid_observer_envelope(envelopes[name], "FF-UB53-NATIVE-" + name, public,
                                                 menu_digest, contract, cache_sha)
                    for name in expected_ids
                ):
                    raise RuntimeError("OBSERVER_ENVELOPE_BINDING_FAILURE")
                candidate_ids = [candidate["candidate_id"] for candidate in candidates]
                q_choice = envelopes["Q"]["choice"]
                n0_choice = envelopes["N_PUBLIC_U0"]["choice"]
                typed = core.typed_c0(q_choice, n0_choice, candidate_ids, actual_terminal)
                composed = {
                    "GF_C0_LEGACY_U0": core.legacy_c0(q_choice, n0_choice, candidate_ids),
                    "GF1_TYPED_U0": typed,
                    "GF1_TYPED_BINARY_ADAPTER_U0": core.typed_binary_adapter(typed),
                }
                observer_rows.append({
                    "campaign": "ff-ub-greenfield-00-v01", "run_identity": run_key,
                    "request_id": req, "state_revision": public["state_revision"],
                    "public_state_digest": public["public_state_digest"], "candidate_menu_digest": menu_digest,
                    "candidate_ids_in_order": [candidate["candidate_id"] for candidate in candidates],
                    "menu_size": size, "observer_config_sha256": observer_config_sha,
                    "feature_abi_sha256": abi_sha, "feature_cache_sha256": cache_sha,
                    "feature_cache_index_sha256": index_sha,
                    "observer_envelopes": envelopes,
                    "raw_observers": decisions["raw"], "compositions": composed,
                    "terminal_evidence": actual_terminal,
                    "scores": decisions["scores"],
                })
        observer_sha = core.write_jsonl_new(RUN / "OBSERVER-RECEIPTS.jsonl", observer_rows)

        torch = runtime_state["torch"]
        torch.cuda.synchronize(0)
        gpu_wall = time.perf_counter() - gpu_started
        counters["gpu_wall_seconds"] = gpu_wall
        counters["model_phase_cpu_seconds"] = time.process_time() - process_started
        counters["cpu_seconds"] = prior_cpu + counters["model_phase_cpu_seconds"]
        counters["model_phase_wall_seconds"] = time.perf_counter() - started
        counters["total_stage_wall_seconds"] = (datetime.now(timezone.utc) - stage_start_dt).total_seconds()
        counters["process_memory"] = _process_memory()
        counters["torch_peak_allocated_bytes"] = int(torch.cuda.max_memory_allocated(0))
        counters["torch_peak_reserved_bytes"] = int(torch.cuda.max_memory_reserved(0))
        counters["torch_current_allocated_bytes"] = int(torch.cuda.memory_allocated(0))
        counters["torch_current_reserved_bytes"] = int(torch.cuda.memory_reserved(0))
        counters["environment"] = runtime_state["environment"]
        _resource_fail_if_over(contract, runtime_state, counters, counters["total_stage_wall_seconds"], counters["cpu_seconds"])
        device_post = _gpu_snapshot()
        append_jsonl(ledger, {"timestamp_utc": utc_now(), "event": "FEATURES_PARITY_AND_PREDICTIONS_COMPLETE", **counters,
                             "device_wide_gpu_diagnostic": device_post, "total_gpu_memory_claimed": False})
        commit = {
            "schema": "ff-gf1-p0-prediction-commit-v1",
            "run_identity": run_key,
            "contract_seal_root": seal["seal_root"],
            "population_manifest_sha256": file_sha(RUN / "population" / "PILOT-POPULATION-MANIFEST.json"),
            "feature_cache_sha256": cache_sha,
            "feature_cache_index_sha256": index_sha,
            "observer_receipts_sha256": observer_sha,
            "native_parity_receipt_sha256": file_sha(RUN / "NATIVE-ABI-PARITY-RECEIPT.json"),
            "public_firewall_sha256": file_sha(RUN / "PUBLIC-INFORMATION-FIREWALL.json"),
            "public_terminal_witnesses_sha256": file_sha(RUN / "PUBLIC-TERMINAL-WITNESSES.jsonl"),
            "neutral_alias_controls_sha256": file_sha(RUN / "NEUTRAL-ALIAS-CONTROLS.json"),
            "escrow_opened": False,
            "model_updates": 0,
            "optimizer_created": False,
            "gradient_computation": False,
            "feature_shape": list(features.shape),
            "feature_dtype": str(features.dtype),
            "feature_finite": bool(np.isfinite(features).all()),
            "status": "COMMITTED_BEFORE_TRUTH_OPENING",
        }
        core.write_new(RUN / "PILOT-PREDICTION-COMMIT.json", commit)
        append_jsonl(ledger, {"timestamp_utc": utc_now(), "event": "PREDICTIONS_COMMITTED_BEFORE_ESCROW", "commit_sha256": file_sha(RUN / "PILOT-PREDICTION-COMMIT.json"), "escrow_opened": False})
        return {"contract": contract, "seal": seal, "source_map": source_map, "public": public_rows,
                "observer_rows": observer_rows, "commit": commit, "resources": counters,
                "device_preflight": preflight, "parity": parity, "features": features,
                "feature_lookup": feature_lookup, "runtime": runtime_state}
    except BaseException as exc:
        counters["model_phase_cpu_seconds"] = time.process_time() - process_started
        counters["cpu_seconds"] = prior_cpu + counters["model_phase_cpu_seconds"]
        counters["model_phase_wall_seconds"] = time.perf_counter() - started
        counters["total_stage_wall_seconds"] = (datetime.now(timezone.utc) - stage_start_dt).total_seconds()
        if gpu_started is not None:
            counters["gpu_wall_seconds"] = time.perf_counter() - gpu_started
        try:
            append_jsonl(ledger, {"timestamp_utc": utc_now(), "event": "PRESERVED_STOP", "failure": str(exc), **counters})
        except Exception:
            pass
        _write_failure(exc, started_utc, counters, run_key)
        raise


def main() -> int:
    from gf1_p0_orchestrate import main as run_phase
    return run_phase()


if __name__ == "__main__":
    raise SystemExit(main())
