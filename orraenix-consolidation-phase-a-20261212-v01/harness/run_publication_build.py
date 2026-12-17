import argparse
import ctypes
import hashlib
import json
import os
import subprocess
import threading
import time
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(r"D:\orraenix-consolidation-phase-a-20261212-v01")
BASE_STORE = ROOT / "copy/LocalAppData/KammiHybridRuntime/fob01-operational"
BUILDER = ROOT / "target/release/kammi-hybrid-runtime.exe"


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


class MemoryCounters(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.c_ulong), ("PageFaultCount", ctypes.c_ulong),
        ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
        ("PrivateUsage", ctypes.c_size_t),
    ]


class IoCounters(ctypes.Structure):
    _fields_ = [(name, ctypes.c_ulonglong) for name in (
        "ReadOperationCount", "WriteOperationCount", "OtherOperationCount",
        "ReadTransferCount", "WriteTransferCount", "OtherTransferCount")]


def sample_process(pid: int, stop: threading.Event, data: dict):
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    kernel.OpenProcess.restype = ctypes.c_void_p
    kernel.OpenProcess.argtypes = [ctypes.c_ulong, ctypes.c_bool, ctypes.c_ulong]
    kernel.CloseHandle.argtypes = [ctypes.c_void_p]
    psapi.GetProcessMemoryInfo.restype = ctypes.c_bool
    psapi.GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(MemoryCounters), ctypes.c_ulong]
    handle = kernel.OpenProcess(0x0400, False, pid)
    if not handle:
        data["sampling_error"] = "OpenProcess failed"
        return
    try:
        counters = MemoryCounters()
        counters.cb = ctypes.sizeof(counters)
        while not stop.is_set():
            if psapi.GetProcessMemoryInfo(handle, ctypes.byref(counters), counters.cb):
                data["private_bytes_peak_sampled"] = max(data.get("private_bytes_peak_sampled", 0), int(counters.PrivateUsage))
                data["working_set_peak_sampled"] = max(data.get("working_set_peak_sampled", 0), int(counters.WorkingSetSize))
                data["os_peak_working_set_bytes"] = int(counters.PeakWorkingSetSize)
            time.sleep(0.1)
        data["os_peak_working_set_bytes"] = max(data.get("os_peak_working_set_bytes", 0), int(counters.PeakWorkingSetSize))
        io = IoCounters()
        kernel.GetProcessIoCounters.restype = ctypes.c_bool
        kernel.GetProcessIoCounters.argtypes = [ctypes.c_void_p, ctypes.POINTER(IoCounters)]
        if kernel.GetProcessIoCounters(handle, ctypes.byref(io)):
            data["logical_read_bytes"] = int(io.ReadTransferCount)
            data["logical_write_bytes"] = int(io.WriteTransferCount)
            data["read_operations"] = int(io.ReadOperationCount)
            data["write_operations"] = int(io.WriteOperationCount)
    finally:
        kernel.CloseHandle(handle)


parser = argparse.ArgumentParser()
parser.add_argument("--case", required=True)
parser.add_argument("--generation", required=True)
args = parser.parse_args()
case_root = ROOT / "publication" / args.case
local_data = case_root / "LocalAppData"
store = local_data / "KammiHybridRuntime/fob01-operational"
base_pointer_hash = sha256(BASE_STORE / "CURRENT.json")
base_manifest_hash = sha256(BASE_STORE / "generations" / "live-20261212T200455489Z" / "manifest.json")
env = os.environ.copy()
env["LOCALAPPDATA"] = str(local_data)
stop = threading.Event()
metrics = {}
start = time.perf_counter()
p = subprocess.Popen([str(BUILDER), "publish-ops-generation", args.generation], env=env,
                     stdout=subprocess.PIPE, stderr=subprocess.PIPE, creationflags=subprocess.CREATE_NO_WINDOW)
thread = threading.Thread(target=sample_process, args=(p.pid, stop, metrics), daemon=True)
thread.start()
stdout, stderr = p.communicate()
wall_ms = (time.perf_counter() - start) * 1000
stop.set()
thread.join(timeout=3)
stderr_text = stderr.decode("utf-8", errors="replace")
payload = None
parse_error = None
if p.returncode == 0:
    try:
        payload = json.loads(stdout.decode("utf-8"))
    except Exception as exc:
        parse_error = type(exc).__name__

generation_dir = store / "generations" / args.generation
generation_bytes = sum(f.stat().st_size for f in generation_dir.iterdir() if f.is_file()) if generation_dir.is_dir() else 0
receipt = {
    "schema": "orraenix-consolidation/publication-build-v1",
    "captured_utc": datetime.now(timezone.utc).isoformat(),
    "case": args.case,
    "requested_generation": args.generation,
    "builder": {"path": str(BUILDER), "sha256": sha256(BUILDER), "exit_code": p.returncode},
    "wall_ms": round(wall_ms, 3),
    "process_resource_counters": metrics,
    "base_isolation_check": {
        "source_current_pointer_hash_before": base_pointer_hash,
        "source_current_pointer_hash_after": sha256(BASE_STORE / "CURRENT.json"),
        "source_base_manifest_sha256_before": base_manifest_hash,
        "source_base_manifest_sha256_after": sha256(BASE_STORE / "generations" / "live-20261212T200455489Z" / "manifest.json"),
        "source_unchanged": base_pointer_hash == sha256(BASE_STORE / "CURRENT.json") and base_manifest_hash == sha256(BASE_STORE / "generations" / "live-20261212T200455489Z" / "manifest.json"),
    },
    "generation_bytes_observed": generation_bytes,
    "builder_output": None,
    "stderr_sha256": hashlib.sha256(stderr).hexdigest(),
    "stderr_empty": not bool(stderr_text.strip()),
    "json_parse_error": parse_error,
}
if payload is not None:
    receipt["builder_output"] = {
        key: payload.get(key) for key in (
            "status", "generation_id", "document_count", "span_count", "revision_groups",
            "sqlite_rows_scanned", "bootstrap_reused_vectors_loaded", "embed_lifecycle",
            "derived_metrics", "corpus_snapshot_sha256", "manifest_sha256")
    }
    receipt["builder_output"]["fob01_docs_included_count"] = len(payload.get("fob01_docs_included", []))

dest = ROOT / "receipts" / f"PUB-{args.generation}.json"
dest.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"receipt": str(dest), "exit_code": p.returncode, "wall_ms": round(wall_ms, 3),
                  "generation_bytes": generation_bytes,
                  "snapshot_sha256": None if payload is None else payload.get("corpus_snapshot_sha256"),
                  "manifest_sha256": None if payload is None else payload.get("manifest_sha256"),
                  "source_unchanged": receipt["base_isolation_check"]["source_unchanged"],
                  "stderr_sha256": receipt["stderr_sha256"]}, indent=2))
