"""Read-only contract, asset, host, disk, and aggregate-GPU admission checks."""
from __future__ import annotations

import ctypes
import hashlib
import importlib.metadata
import json
import shutil
import subprocess
import sys
import time
from pathlib import Path
from typing import Any


CAMPAIGN_DIR = Path(__file__).resolve().parents[2]
POPULATION_DIR = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/population-v02")
RUN_DIR = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/greenfield-i-v01")
GPU_UUID = "GPU-e850fbf0-df85-9230-9d82-d284b236261e"
TOTAL_FLOOR = 33_822_867_456
AVAILABLE_FLOOR = 8_589_934_592
DISK_FLOOR = 34_359_738_368
GPU_FREE_FLOOR_MIB = 7168


def sha_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def memory_snapshot() -> dict[str, int]:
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
        raise OSError("GlobalMemoryStatusEx failed")
    return {"total_bytes": int(status.ullTotalPhys), "available_bytes": int(status.ullAvailPhys),
            "load_percent": int(status.dwMemoryLoad)}


def gpu_snapshot() -> dict[str, Any]:
    result = subprocess.run(
        ["nvidia-smi", "--query-gpu=uuid,name,memory.total,memory.free,utilization.gpu,driver_version",
         "--format=csv,noheader,nounits"], check=True, capture_output=True, text=True, timeout=20)
    rows = []
    for line in result.stdout.splitlines():
        fields = [part.strip() for part in line.split(",")]
        if len(fields) != 6:
            raise ValueError("NVIDIA_SMI_SCHEMA")
        rows.append({"uuid": fields[0], "name": fields[1], "total_mib": int(fields[2]),
                     "free_mib": int(fields[3]), "utilization_percent": int(fields[4]),
                     "driver_version": fields[5]})
    selected = [row for row in rows if row["uuid"] == GPU_UUID]
    if len(selected) != 1:
        raise ValueError("AUTHORIZED_GPU_IDENTITY_MISMATCH")
    return selected[0]


def _verify_hash(path: Path, expected: str, label: str, records: list[dict[str, Any]]) -> None:
    if not isinstance(expected, str) or len(expected) != 64 or any(
            character not in "0123456789abcdefABCDEF" for character in expected):
        raise ValueError("EXPECTED_HASH_NOT_SHA256_HEX:" + label)
    actual = sha_file(path)
    matches = actual.casefold() == expected.casefold()
    records.append({"identity": label, "path": str(path), "expected_sha256": expected,
                    "actual_sha256": actual, "comparison": "case-insensitive hexadecimal value",
                    "status": "PASS" if matches else "FAIL"})
    if not matches:
        raise ValueError("IDENTITY_HASH_MISMATCH:" + label)


def verify_bound_assets(source_manifest_path: Path | None = None) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    source_map_path = CAMPAIGN_DIR / "SOURCE-MAP-v01.json"
    source_map = json.loads(source_map_path.read_text(encoding="utf-8"))
    native_root = Path(source_map["native_release"]["path"])
    _verify_hash(native_root / "RUN-MANIFEST.json", source_map["native_release"]["run_manifest_sha256"],
                 "FF53_RUN_MANIFEST", records)
    _verify_hash(native_root / "DESIGN-FREEZE.json", source_map["native_release"]["design_freeze_sha256"],
                 "FF53_DESIGN_FREEZE", records)
    _verify_hash(native_root / "ALIAS-SELECTION.json", source_map["native_release"]["alias_selection_sha256"],
                 "ALIAS_SELECTION", records)
    for name, expected in source_map["native_release"]["source_file_sha256"].items():
        _verify_hash(native_root / "source" / name, expected, "FF53_SOURCE:" + name, records)
    for dep_name, dep in source_map["runtime_dependencies"].items():
        root = Path(dep["path"])
        _verify_hash(root / "RUN-MANIFEST.json", dep["run_manifest_sha256"], dep_name + "_MANIFEST", records)
        for name, expected in dep["source_file_sha256"].items():
            _verify_hash(root / "source" / name, expected, dep_name + ":" + name, records)
    model_info = source_map["model_and_tokenizer"]
    model_root = Path(model_info["model_path"])
    for name, expected in model_info["files_sha256"].items():
        _verify_hash(model_root / name, expected, "MODEL_ASSET:" + name, records)
    _verify_hash(Path(model_info["release_inspection_path"]), model_info["release_inspection_sha256"],
                 "MODEL_RELEASE_INSPECTION", records)
    _verify_hash(Path(model_info["loader_source"]["path"]), model_info["loader_source"]["sha256"],
                 "MODEL_LOADER_SOURCE", records)
    _verify_hash(Path(model_info["loader_common_source"]["path"]), model_info["loader_common_source"]["sha256"],
                 "MODEL_LOADER_COMMON_SOURCE", records)
    _verify_hash(Path(model_info["selector_source"]["path"]), model_info["selector_source"]["sha256"],
                 "SELECTOR_SOURCE", records)
    _verify_hash(native_root / "MOVING-head.pt", model_info["selector_head_sha256"], "SELECTOR_HEAD", records)
    _verify_hash(native_root / "SELECTOR-SCALER.npz", model_info["selector_scaler_sha256"], "SELECTOR_SCALER", records)
    if source_manifest_path is not None:
        manifest = json.loads(source_manifest_path.read_text(encoding="utf-8"))
        for item in manifest["sources"]:
            path = CAMPAIGN_DIR / item["path"]
            _verify_hash(path, item["sha256"], "CAMPAIGN_SOURCE:" + item["path"], records)
    return records


def runtime_versions() -> dict[str, str]:
    names = {"torch": "torch", "transformers": "transformers", "numpy": "numpy",
             "safetensors": "safetensors", "tokenizers": "tokenizers", "huggingface_hub": "huggingface-hub"}
    result = {key: importlib.metadata.version(package) for key, package in names.items()}
    import re
    cuda_tag = re.search(r"\+cu([0-9]+)", result["torch"])
    if cuda_tag is None or len(cuda_tag.group(1)) != 3:
        raise ValueError("TORCH_CUDA_BUILD_TAG_MISSING")
    result["torch_cuda"] = cuda_tag.group(1)[:2] + "." + cuda_tag.group(1)[2:]
    result["python"] = sys.version.split()[0]
    result["python_executable"] = str(Path(sys.executable).resolve())
    result["python_executable_sha256"] = sha_file(Path(sys.executable))
    return result


def check_contract_and_population() -> dict[str, Any]:
    seal = json.loads((CAMPAIGN_DIR / "CONTRACT-SEAL-v01.json").read_text(encoding="utf-8"))
    if seal["contract_root"] != "22ddb16ab66e1a604d38797b216d515c16a1469a5a66a720ca1038d36cb99454":
        raise ValueError("CONTRACT_ROOT_MISMATCH")
    subprocess.run([sys.executable, str(CAMPAIGN_DIR / "verify_contract.py")], check=True,
                   capture_output=True, text=True, timeout=30)
    population_manifest_path = POPULATION_DIR / "POPULATION-MANIFEST-v02.json"
    manifest = json.loads(population_manifest_path.read_text(encoding="utf-8"))
    if sha_file(population_manifest_path) != "889312a3a3bafb1e0f445d645e4aaf4fb218abf253d8922532e4a826b92a4a3d":
        raise ValueError("POPULATION_MANIFEST_IDENTITY_MISMATCH")
    audit_path = POPULATION_DIR / "POPULATION-AUDIT-v02.json"
    if sha_file(audit_path) != "c097fd1752808187eecfa2992634cdf7b013d6653da1070d06979de6f1ea3793":
        raise ValueError("POPULATION_AUDIT_IDENTITY_MISMATCH")
    for name in ("public/DEV-A.jsonl", "public/DEV-B.jsonl"):
        item = manifest["files"][name]
        path = POPULATION_DIR / Path(name)
        if path.stat().st_size != item["bytes"] or sha_file(path) != item["sha256"]:
            raise ValueError("PUBLIC_POPULATION_HASH_MISMATCH:" + name)
    return {"contract_root": seal["contract_root"], "population_manifest_sha256": sha_file(population_manifest_path),
            "public_roots_verified": ["DEV-A", "DEV-B"],
            "dev_c_opened": False, "truth_opened": False}


def admission_receipt(*, source_manifest_path: Path, write: bool = False) -> dict[str, Any]:
    contract = check_contract_and_population()
    identities = verify_bound_assets(source_manifest_path)
    versions = runtime_versions()
    expected = json.loads((CAMPAIGN_DIR / "SOURCE-MAP-v01.json").read_text(encoding="utf-8"))["runtime_versions"]
    for key in ("python", "torch", "torch_cuda", "transformers", "numpy", "safetensors", "tokenizers", "huggingface_hub"):
        actual = versions["python"] if key == "python" else versions.get(key)
        if actual != expected[key]:
            raise ValueError("RUNTIME_VERSION_MISMATCH:" + key + ":" + str(actual))
    disk = shutil.disk_usage("D:/").free
    plan_path = RUN_DIR / "RUN-PLAN-v02.json"
    plan = json.loads(plan_path.read_text(encoding="utf-8"))
    cache_bytes = int(plan["feature_cache_max_bytes"])
    disk_required = DISK_FLOOR + cache_bytes + 1_073_741_824
    if disk < disk_required:
        raise ValueError("DISK_ADMISSION_FAIL")
    memory = []
    for index in range(2):
        snap = memory_snapshot()
        if snap["total_bytes"] < TOTAL_FLOOR or snap["available_bytes"] < AVAILABLE_FLOOR:
            raise ValueError("HOST_MEMORY_ADMISSION_FAIL")
        memory.append(snap)
        if index == 0:
            time.sleep(0.5)
    gpu = gpu_snapshot()
    if gpu["free_mib"] < GPU_FREE_FLOOR_MIB:
        raise ValueError("GPU_FREE_MEMORY_ADMISSION_FAIL")
    receipt = {
        "schema": "ff-greenfield-i-admission-receipt-v1", "status": "PASS_PREMODEL_ADMISSION",
        "created_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "contract_and_population": contract, "source_identity_checks": identities,
        "runtime_versions": versions, "host_memory_snapshots": memory,
        "disk_free_bytes_d": disk, "disk_required_bytes_d": disk_required,
        "disk_components_bytes": {"free_space_reserve": DISK_FLOOR,
                                  "max_feature_cache": cache_bytes,
                                  "misc_output_reserve": 1_073_741_824},
        "gpu_aggregate_diagnostic": gpu,
        "gpu_device_wide_memory_claimed": False,
        "model_contact": False, "tokenizer_loaded": False, "cuda_initialized": False,
        "truth_opened": False,
    }
    if write:
        output = RUN_DIR / "ADMISSION-RECEIPT-v01.json"
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        receipt["receipt_path"] = str(output)
        receipt["receipt_sha256"] = sha_file(output)
    return receipt
