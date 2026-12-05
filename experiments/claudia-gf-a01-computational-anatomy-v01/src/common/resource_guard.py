"""Resource, CPU-only, thread-cap, priority, and RSS telemetry guard for CLAUDIA-GF-A01.

Must be imported at the very top of every A01 entrypoint BEFORE importing torch or numpy.
Enforces:
  - CUDA_VISIBLE_DEVICES = "-1"
  - OMP / MKL / OPENBLAS / NUMEXPR threads <= 2
  - sys.dont_write_bytecode = True
  - Windows BELOW_NORMAL_PRIORITY_CLASS (0x00004000) verified via GetPriorityClass
  - Host free RAM >= 2.0 GiB preflight check
  - Live RSS / Peak RSS tracking via psapi.GetProcessMemoryInfo (<= 2.0 GiB target ceiling)
"""
from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["OPENBLAS_NUM_THREADS"] = "2"
os.environ["NUMEXPR_NUM_THREADS"] = "2"
os.environ["VECLIB_MAXIMUM_THREADS"] = "2"

import ctypes
import ctypes.wintypes as wt
import datetime as dt
import hashlib
import json
import time
from pathlib import Path
from typing import Any, Dict, Optional

A01_ROOT = Path(r"C:\code land\clean-rust\experiments\claudia-gf-a01-computational-anatomy-v01")
A01_RUNS = Path(r"D:\codex-runs\claudia-gf-a01-computational-anatomy-v01")
GF_ROOT = Path(r"C:\code land\clean-rust\experiments\claudia-gf-v01")
GF_RUNS = Path(r"D:\codex-runs\claudia-gf-v01")

BELOW_NORMAL_PRIORITY_CLASS = 0x00004000
MIN_HOST_FREE_MIB = 2048.0
TARGET_RSS_CEILING_MIB = 2048.0


class _MEMORYSTATUSEX(ctypes.Structure):
    _fields_ = [
        ("dwLength", wt.DWORD),
        ("dwMemoryLoad", wt.DWORD),
        ("ullTotalPhys", ctypes.c_uint64),
        ("ullAvailPhys", ctypes.c_uint64),
        ("ullTotalPageFile", ctypes.c_uint64),
        ("ullAvailPageFile", ctypes.c_uint64),
        ("ullTotalVirtual", ctypes.c_uint64),
        ("ullAvailVirtual", ctypes.c_uint64),
        ("ullAvailExtendedVirtual", ctypes.c_uint64),
    ]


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


_k32 = ctypes.WinDLL("kernel32", use_last_error=True)
_psapi = ctypes.WinDLL("psapi", use_last_error=True)

_k32.GetCurrentProcess.argtypes = []
_k32.GetCurrentProcess.restype = wt.HANDLE
_k32.SetPriorityClass.argtypes = [wt.HANDLE, wt.DWORD]
_k32.SetPriorityClass.restype = wt.BOOL
_k32.GetPriorityClass.argtypes = [wt.HANDLE]
_k32.GetPriorityClass.restype = wt.DWORD
_k32.GlobalMemoryStatusEx.argtypes = [ctypes.POINTER(_MEMORYSTATUSEX)]
_k32.GlobalMemoryStatusEx.restype = wt.BOOL
_psapi.GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(_PROCESS_MEMORY_COUNTERS_EX), wt.DWORD]
_psapi.GetProcessMemoryInfo.restype = wt.BOOL


def query_host_ram_mib() -> Dict[str, float]:
    st = _MEMORYSTATUSEX()
    st.dwLength = ctypes.sizeof(st)
    ok = _k32.GlobalMemoryStatusEx(ctypes.byref(st))
    if not ok:
        raise RuntimeError("GlobalMemoryStatusEx failed")
    return {
        "total_mib": round(st.ullTotalPhys / (1024 * 1024), 2),
        "free_mib": round(st.ullAvailPhys / (1024 * 1024), 2),
        "memory_load_pct": float(st.dwMemoryLoad),
    }


def query_process_ram_mib() -> Dict[str, float]:
    hproc = _k32.GetCurrentProcess()
    pmc = _PROCESS_MEMORY_COUNTERS_EX()
    pmc.cb = ctypes.sizeof(pmc)
    ok = _psapi.GetProcessMemoryInfo(hproc, ctypes.byref(pmc), pmc.cb)
    if not ok:
        raise RuntimeError("GetProcessMemoryInfo failed")
    return {
        "rss_mib": round(pmc.WorkingSetSize / (1024 * 1024), 3),
        "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024 * 1024), 3),
        "private_mib": round(pmc.PrivateUsage / (1024 * 1024), 3),
    }


def enforce_below_normal_priority() -> Dict[str, Any]:
    hproc = _k32.GetCurrentProcess()
    set_ok = bool(_k32.SetPriorityClass(hproc, BELOW_NORMAL_PRIORITY_CLASS))
    prio = int(_k32.GetPriorityClass(hproc))
    return {
        "set_ok": set_ok,
        "priority_class_hex": hex(prio),
        "is_below_normal": prio == BELOW_NORMAL_PRIORITY_CLASS,
    }


def configure_torch_cpu():
    import torch
    torch.set_num_threads(2)
    try:
        torch.set_num_interop_threads(1)
    except RuntimeError:
        pass
    assert not torch.cuda.is_available(), "CUDA must be disabled in A01 CPU-only mode!"
    assert not torch.cuda.is_initialized(), "CUDA must remain uninitialized in A01!"
    return {
        "torch_version": torch.__version__,
        "num_threads": torch.get_num_threads(),
        "num_interop_threads": torch.get_num_interop_threads(),
        "cuda_available": bool(torch.cuda.is_available()),
        "cuda_initialized": bool(torch.cuda.is_initialized()),
    }


def preflight_environment() -> Dict[str, Any]:
    prio = enforce_below_normal_priority()
    assert prio["is_below_normal"], f"Failed to verify BELOW_NORMAL_PRIORITY_CLASS: {prio}"
    host = query_host_ram_mib()
    if host["free_mib"] < MIN_HOST_FREE_MIB:
        raise MemoryError(f"Host free RAM {host['free_mib']} MiB < {MIN_HOST_FREE_MIB} MiB floor!")
    torch_info = configure_torch_cpu()
    proc = query_process_ram_mib()
    return {
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "priority": prio,
        "host_ram": host,
        "proc_ram_start": proc,
        "torch": torch_info,
        "cuda_visible_devices": os.environ.get("CUDA_VISIBLE_DEVICES"),
        "omp_num_threads": os.environ.get("OMP_NUM_THREADS"),
        "mkl_num_threads": os.environ.get("MKL_NUM_THREADS"),
    }


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def append_jsonl(path: Path, entry: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "a", encoding="utf-8") as f:
        f.write(json.dumps(entry) + "\n")


class ResourceTelemetry:
    """Context manager measuring wall time, CPU time, RSS delta/peak, and logging to RESOURCE-LEDGER.jsonl."""

    def __init__(self, stage: str, task: str, log_to_ledger: bool = True, extra: Optional[dict] = None):
        self.stage = stage
        self.task = task
        self.log_to_ledger = log_to_ledger
        self.extra = extra or {}
        self.start_info: Dict[str, Any] = {}
        self.end_info: Dict[str, Any] = {}

    def __enter__(self) -> "ResourceTelemetry":
        self.start_info = preflight_environment()
        self._t0 = time.perf_counter()
        self._c0 = time.process_time()
        return self

    def snapshot(self) -> Dict[str, float]:
        ram = query_process_ram_mib()
        host = query_host_ram_mib()
        return {**ram, "host_free_mib": host["free_mib"], "elapsed_s": round(time.perf_counter() - self._t0, 3)}

    def __exit__(self, exc_type, exc_val, exc_tb) -> None:
        wall_s = round(time.perf_counter() - self._t0, 3)
        cpu_s = round(time.process_time() - self._c0, 3)
        proc_end = query_process_ram_mib()
        host_end = query_host_ram_mib()
        inc_rss = round(proc_end["peak_rss_mib"] - self.start_info["proc_ram_start"]["rss_mib"], 3)
        import torch
        self.end_info = {
            "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
            "stage": self.stage,
            "task": self.task,
            "status": "ERROR" if exc_type else "OK",
            "wall_s": wall_s,
            "cpu_s": cpu_s,
            "priority_verified": self.start_info["priority"]["is_below_normal"],
            "threads": self.start_info["torch"]["num_threads"],
            "cuda_initialized": bool(torch.cuda.is_initialized()),
            "start_rss_mib": self.start_info["proc_ram_start"]["rss_mib"],
            "end_rss_mib": proc_end["rss_mib"],
            "peak_rss_mib": proc_end["peak_rss_mib"],
            "incremental_peak_rss_mib": inc_rss,
            "rss_within_2gib_target": bool(inc_rss <= TARGET_RSS_CEILING_MIB),
            "host_free_start_mib": self.start_info["host_ram"]["free_mib"],
            "host_free_end_mib": host_end["free_mib"],
            **self.extra,
        }
        if self.log_to_ledger:
            append_jsonl(A01_ROOT / "RESOURCE-LEDGER.jsonl", self.end_info)
