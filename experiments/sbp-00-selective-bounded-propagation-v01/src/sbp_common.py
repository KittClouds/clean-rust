"""Shared CPU-only isolated runtime, determinism, telemetry, and ledger helpers for SBP-00."""

from __future__ import annotations

import os
import sys

# Enforce strict CPU-only, low-thread, zero-bytecode execution before heavy imports.
sys.dont_write_bytecode = True
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
# On Windows, empty string removes the env var in PowerShell/CRT; "-1" reliably hides all CUDA devices from PyTorch.
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["OPENBLAS_NUM_THREADS"] = "2"
os.environ["NUMEXPR_NUM_THREADS"] = "2"

import ctypes
import datetime as _dt
import hashlib
import json
import pathlib
import time
from typing import Any

ROOT_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-00-selective-bounded-propagation-v01")
RESOURCE_LEDGER_PATH = ROOT_DIR / "RESOURCE-LEDGER.jsonl"
EXPOSURE_LEDGER_PATH = ROOT_DIR / "EXPOSURE-LEDGER.jsonl"
ITERATIONS_LEDGER_PATH = ROOT_DIR / "DEVELOPMENT-ITERATIONS.jsonl"

BELOW_NORMAL_PRIORITY_CLASS = 0x00004000


class _PROCESS_MEMORY_COUNTERS_EX(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.c_ulong),
        ("PageFaultCount", ctypes.c_ulong),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
        ("PrivateUsage", ctypes.c_size_t),
    ]


class _MEMORYSTATUSEX(ctypes.Structure):
    _fields_ = [
        ("dwLength", ctypes.c_ulong),
        ("dwMemoryLoad", ctypes.c_ulong),
        ("ullTotalPhys", ctypes.c_ulonglong),
        ("ullAvailPhys", ctypes.c_ulonglong),
        ("ullTotalPageFile", ctypes.c_ulonglong),
        ("ullAvailPageFile", ctypes.c_ulonglong),
        ("ullTotalVirtual", ctypes.c_ulonglong),
        ("ullAvailVirtual", ctypes.c_ulonglong),
        ("sullAvailExtendedVirtual", ctypes.c_ulonglong),
    ]


def utc_now_iso() -> str:
    return _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def set_below_normal_priority() -> bool:
    if sys.platform != "win32":
        return False
    try:
        kernel32 = ctypes.windll.kernel32
        handle = kernel32.GetCurrentProcess()
        res = kernel32.SetPriorityClass(handle, BELOW_NORMAL_PRIORITY_CLASS)
        return bool(res)
    except Exception:
        return False


def get_process_rss_mib() -> float:
    if sys.platform != "win32":
        return -1.0
    try:
        psapi = ctypes.windll.psapi
        kernel32 = ctypes.windll.kernel32
        counters = _PROCESS_MEMORY_COUNTERS_EX()
        counters.cb = ctypes.sizeof(_PROCESS_MEMORY_COUNTERS_EX)
        ok = psapi.GetProcessMemoryInfo(
            kernel32.GetCurrentProcess(),
            ctypes.byref(counters),
            counters.cb,
        )
        if ok:
            return round(counters.WorkingSetSize / (1024.0 * 1024.0), 3)
    except Exception:
        pass
    return -1.0


def get_host_free_ram_gib() -> float:
    if sys.platform != "win32":
        return -1.0
    try:
        kernel32 = ctypes.windll.kernel32
        stat = _MEMORYSTATUSEX()
        stat.dwLength = ctypes.sizeof(_MEMORYSTATUSEX)
        if kernel32.GlobalMemoryStatusEx(ctypes.byref(stat)):
            return round(stat.ullAvailPhys / (1024.0**3), 3)
    except Exception:
        pass
    return -1.0


def configure_cpu_runtime(num_threads: int = 2) -> dict[str, Any]:
    """Configure CPU-only bounded runtime and verify CUDA is strictly unavailable."""
    assert os.environ.get("CUDA_VISIBLE_DEVICES") in ("", "-1"), "CUDA_VISIBLE_DEVICES must disable GPUs"
    priority_ok = set_below_normal_priority()

    import numpy as np
    import torch

    assert not torch.cuda.is_available(), "CUDA must remain unavailable in SBP-00"
    assert torch.cuda.device_count() == 0, "Zero CUDA devices permitted in SBP-00"
    torch.set_num_threads(num_threads)
    try:
        torch.set_num_interop_threads(1)
    except RuntimeError:
        pass

    return {
        "python_version": sys.version.split()[0],
        "numpy_version": np.__version__,
        "torch_version": torch.__version__,
        "cuda_available": bool(torch.cuda.is_available()),
        "torch_num_threads": int(torch.get_num_threads()),
        "priority_below_normal": priority_ok,
        "pid": os.getpid(),
        "rss_mib": get_process_rss_mib(),
        "host_free_ram_gib": get_host_free_ram_gib(),
    }


def append_jsonl(path: pathlib.Path, record: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(record, ensure_ascii=False) + "\n")


def log_resource(
    experiment: str,
    wall_seconds: float,
    extra: dict[str, Any] | None = None,
) -> None:
    rec: dict[str, Any] = {
        "ts_utc": utc_now_iso(),
        "experiment": experiment,
        "wall_seconds": round(wall_seconds, 4),
        "rss_mib": get_process_rss_mib(),
        "host_free_ram_gib": get_host_free_ram_gib(),
        "cuda_visible_devices": os.environ.get("CUDA_VISIBLE_DEVICES", ""),
    }
    if extra:
        rec.update(extra)
    append_jsonl(RESOURCE_LEDGER_PATH, rec)


def log_exposure(
    experiment: str,
    split_counts: dict[str, int],
    overlap_count: int,
    details: dict[str, Any] | None = None,
) -> None:
    rec: dict[str, Any] = {
        "ts_utc": utc_now_iso(),
        "experiment": experiment,
        "split_counts": split_counts,
        "train_dev_overlap": overlap_count,
        "oracle_mask_used_in_learned_arms": False,
    }
    if details:
        rec.update(details)
    append_jsonl(EXPOSURE_LEDGER_PATH, rec)


def log_iteration(
    iteration: str,
    phase: str,
    status: str,
    summary: str,
    metrics: dict[str, Any] | None = None,
) -> None:
    rec: dict[str, Any] = {
        "ts_utc": utc_now_iso(),
        "iteration": iteration,
        "phase": phase,
        "status": status,
        "summary": summary,
    }
    if metrics:
        rec["metrics"] = metrics
    append_jsonl(ITERATIONS_LEDGER_PATH, rec)


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def write_json_compact(path: pathlib.Path, obj: dict[str, Any], max_bytes: int = 2_000_000) -> str:
    payload = json.dumps(obj, indent=2, ensure_ascii=False)
    raw = payload.encode("utf-8")
    if len(raw) > max_bytes:
        raise ValueError(f"{path} exceeds size cap ({len(raw)} > {max_bytes} bytes)")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(raw)
    return sha256_bytes(raw)


class RunTimer:
    def __init__(self) -> None:
        self.t0 = time.perf_counter()

    def elapsed(self) -> float:
        return time.perf_counter() - self.t0
