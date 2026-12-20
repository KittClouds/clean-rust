"""Shared CPU-only runtime, verified Windows 64-bit telemetry, ABI & byte-accounting helpers for SBP-02."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["OPENBLAS_NUM_THREADS"] = "2"
os.environ["NUMEXPR_NUM_THREADS"] = "2"

import ctypes
import ctypes.wintypes as wt
from dataclasses import asdict, dataclass
import datetime as _dt
import hashlib
import json
import pathlib
import time
from typing import Any

import numpy as np

ROOT_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-02-atlas-selective-change-v01")
SBP00_ROOT_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-00-selective-bounded-propagation-v01")
SBP01_ROOT_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-01-imperfect-coordinates-v01")
RESOURCE_LEDGER_PATH = ROOT_DIR / "RESOURCE-LEDGER.jsonl"
EXPOSURE_LEDGER_PATH = ROOT_DIR / "EXPOSURE-LEDGER.jsonl"
ITERATIONS_LEDGER_PATH = ROOT_DIR / "DEVELOPMENT-ITERATIONS.jsonl"

BELOW_NORMAL_PRIORITY_CLASS = 0x00004000


class _PROCESS_MEMORY_COUNTERS_EX(ctypes.Structure):
    _fields_ = [
        ("cb", wt.DWORD),
        ("PageFaultCount", wt.DWORD),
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
        ("dwLength", wt.DWORD),
        ("dwMemoryLoad", wt.DWORD),
        ("ullTotalPhys", ctypes.c_ulonglong),
        ("ullAvailPhys", ctypes.c_ulonglong),
        ("ullTotalPageFile", ctypes.c_ulonglong),
        ("ullAvailPageFile", ctypes.c_ulonglong),
        ("ullTotalVirtual", ctypes.c_ulonglong),
        ("ullAvailVirtual", ctypes.c_ulonglong),
        ("sullAvailExtendedVirtual", ctypes.c_ulonglong),
    ]


@dataclass
class FullResourceFootprint:
    """Reconciled Section 6.2.D + 10.6 byte-level accounting."""

    persistent_repr_bytes: int = 0
    param_bytes: int = 0
    address_vectors_bytes: int = 0
    address_table_bytes: int = 0
    provenance_collision_meta_bytes: int = 0
    cached_obs_bytes: int = 0
    temp_solver_alloc_bytes: int = 0
    optimizer_bytes: int = 0

    @property
    def algorithm_managed_bytes(self) -> int:
        return (
            self.persistent_repr_bytes
            + self.param_bytes
            + self.address_vectors_bytes
            + self.address_table_bytes
            + self.provenance_collision_meta_bytes
            + self.cached_obs_bytes
            + self.optimizer_bytes
        )

    @property
    def peak_algorithm_bytes(self) -> int:
        return self.algorithm_managed_bytes + self.temp_solver_alloc_bytes

    def to_dict(self) -> dict[str, int]:
        d = asdict(self)
        d["algorithm_managed_bytes"] = self.algorithm_managed_bytes
        d["peak_algorithm_bytes"] = self.peak_algorithm_bytes
        return d


def utc_now_iso() -> str:
    return _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _win32_handles() -> tuple[Any, Any, int] | None:
    if sys.platform != "win32":
        return None
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    kernel32.GetCurrentProcess.restype = wt.HANDLE
    kernel32.SetPriorityClass.argtypes = [wt.HANDLE, wt.DWORD]
    kernel32.SetPriorityClass.restype = wt.BOOL
    kernel32.GetPriorityClass.argtypes = [wt.HANDLE]
    kernel32.GetPriorityClass.restype = wt.DWORD
    psapi.GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(_PROCESS_MEMORY_COUNTERS_EX), wt.DWORD]
    psapi.GetProcessMemoryInfo.restype = wt.BOOL
    kernel32.GlobalMemoryStatusEx.argtypes = [ctypes.POINTER(_MEMORYSTATUSEX)]
    kernel32.GlobalMemoryStatusEx.restype = wt.BOOL
    return kernel32, psapi, kernel32.GetCurrentProcess()


def set_below_normal_priority() -> tuple[bool, str]:
    info = _win32_handles()
    if info is None:
        return False, "unavailable"
    kernel32, _, proc = info
    kernel32.SetPriorityClass(proc, BELOW_NORMAL_PRIORITY_CLASS)
    prio = int(kernel32.GetPriorityClass(proc))
    return prio == BELOW_NORMAL_PRIORITY_CLASS, hex(prio)


def get_process_rss_mib() -> float | None:
    info = _win32_handles()
    if info is None:
        return None
    _, psapi, proc = info
    pmc = _PROCESS_MEMORY_COUNTERS_EX()
    pmc.cb = ctypes.sizeof(_PROCESS_MEMORY_COUNTERS_EX)
    if psapi.GetProcessMemoryInfo(proc, ctypes.byref(pmc), pmc.cb):
        return round(pmc.WorkingSetSize / (1024.0 * 1024.0), 3)
    return None


def get_host_free_ram_gib() -> float | None:
    info = _win32_handles()
    if info is None:
        return None
    kernel32, _, _ = info
    stat = _MEMORYSTATUSEX()
    stat.dwLength = ctypes.sizeof(_MEMORYSTATUSEX)
    if kernel32.GlobalMemoryStatusEx(ctypes.byref(stat)):
        return round(stat.ullAvailPhys / (1024.0**3), 3)
    return None


def configure_cpu_runtime(num_threads: int = 2, require_torch: bool = False) -> dict[str, Any]:
    assert os.environ.get("CUDA_VISIBLE_DEVICES") == "-1"
    prio_ok, prio_hex = set_below_normal_priority()
    assert prio_ok and prio_hex == "0x4000", f"Failed BELOW_NORMAL priority: {prio_ok} {prio_hex}"

    info: dict[str, Any] = {
        "python_version": sys.version.split()[0],
        "numpy_version": np.__version__,
        "float_dtype_reference": "float64",
        "cuda_visible_devices": os.environ.get("CUDA_VISIBLE_DEVICES"),
        "omp_num_threads": os.environ.get("OMP_NUM_THREADS"),
        "priority_below_normal": prio_ok,
        "priority_class_hex": prio_hex,
        "pid": os.getpid(),
        "rss_mib": get_process_rss_mib(),
        "host_free_ram_gib": get_host_free_ram_gib(),
        "torch_imported": False,
        "cuda_available": False,
        "torch_num_threads": int(num_threads),
    }
    if require_torch:
        import torch

        assert not torch.cuda.is_available()
        assert torch.cuda.device_count() == 0
        torch.set_num_threads(num_threads)
        try:
            torch.set_num_interop_threads(1)
        except RuntimeError:
            pass
        info["torch_imported"] = True
        info["torch_version"] = torch.__version__
        info["cuda_available"] = bool(torch.cuda.is_available())
        info["torch_num_threads"] = int(torch.get_num_threads())
    return info


def append_jsonl(path: pathlib.Path, record: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(record, ensure_ascii=False) + "\n")


def log_resource(experiment: str, wall_seconds: float, extra: dict[str, Any] | None = None) -> None:
    rec: dict[str, Any] = {
        "ts_utc": utc_now_iso(),
        "experiment": experiment,
        "wall_seconds": round(wall_seconds, 4),
        "rss_mib": get_process_rss_mib(),
        "host_free_ram_gib": get_host_free_ram_gib(),
        "priority_class_hex": set_below_normal_priority()[1],
    }
    if extra:
        rec.update(extra)
    append_jsonl(RESOURCE_LEDGER_PATH, rec)


def log_exposure(experiment: str, split_counts: dict[str, int], overlap_count: int, details: dict[str, Any] | None = None) -> None:
    rec: dict[str, Any] = {
        "ts_utc": utc_now_iso(),
        "experiment": experiment,
        "split_counts": split_counts,
        "train_dev_overlap": overlap_count,
    }
    if details:
        rec.update(details)
    append_jsonl(EXPOSURE_LEDGER_PATH, rec)


def log_iteration(iteration: str, phase: str, status: str, summary: str, metrics: dict[str, Any] | None = None) -> None:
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
