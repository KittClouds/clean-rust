"""Runtime host/process resource monitor and hard budget guards for LG-C01."""

from __future__ import annotations

import ctypes
import os
import platform
import sys
import time
from dataclasses import dataclass, asdict
from typing import Dict, Any


class ResourceGuardError(RuntimeError):
    """Raised when CPU, process RSS, or host free RAM guard is breached."""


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
        ("ullAvailExtendedVirtual", ctypes.c_ulonglong),
    ]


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


def configure_single_thread_blas() -> None:
    """Restrict numerical library thread pools for deterministic CPU accounting."""
    for var in (
        "OMP_NUM_THREADS",
        "OPENBLAS_NUM_THREADS",
        "MKL_NUM_THREADS",
        "VECLIB_MAXIMUM_THREADS",
        "NUMEXPR_NUM_THREADS",
    ):
        os.environ[var] = "1"


def get_host_memory_bytes() -> Dict[str, int]:
    """Query live Windows host physical memory."""
    if platform.system() == "Windows":
        stat = _MEMORYSTATUSEX()
        stat.dwLength = ctypes.sizeof(_MEMORYSTATUSEX)
        ok = ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(stat))
        if ok:
            return {
                "total_phys_bytes": int(stat.ullTotalPhys),
                "avail_phys_bytes": int(stat.ullAvailPhys),
                "memory_load_pct": int(stat.dwMemoryLoad),
            }
    return {"total_phys_bytes": 0, "avail_phys_bytes": 0, "memory_load_pct": -1}


def get_process_memory_bytes() -> Dict[str, int]:
    """Query live current process working set (RSS) and peak working set."""
    if platform.system() == "Windows":
        counters = _PROCESS_MEMORY_COUNTERS_EX()
        counters.cb = ctypes.sizeof(_PROCESS_MEMORY_COUNTERS_EX)
        kernel32 = ctypes.windll.kernel32
        kernel32.GetCurrentProcess.restype = ctypes.c_void_p
        hproc = kernel32.GetCurrentProcess()
        fn = getattr(kernel32, "K32GetProcessMemoryInfo", None)
        if fn is None:
            fn = ctypes.windll.psapi.GetProcessMemoryInfo
        fn.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_ulong]
        fn.restype = ctypes.c_int
        ok = fn(hproc, ctypes.byref(counters), counters.cb)
        if ok:
            return {
                "rss_bytes": int(counters.WorkingSetSize),
                "peak_rss_bytes": int(counters.PeakWorkingSetSize),
                "private_bytes": int(counters.PrivateUsage),
            }
    return {"rss_bytes": 0, "peak_rss_bytes": 0, "private_bytes": 0}


@dataclass
class ResourceEnvelope:
    max_cpu_core_hours: float = 4.0
    max_process_rss_gib: float = 2.0
    min_host_free_ram_gib: float = 2.5

    @property
    def max_cpu_seconds(self) -> float:
        return self.max_cpu_core_hours * 3600.0

    @property
    def max_process_rss_bytes(self) -> int:
        return int(self.max_process_rss_gib * (1024 ** 3))

    @property
    def min_host_free_ram_bytes(self) -> int:
        return int(self.min_host_free_ram_gib * (1024 ** 3))


class ResourceLedger:
    """Tracks cumulative wall/CPU/memory usage and enforces Owner GO caps."""

    def __init__(self, envelope: ResourceEnvelope | None = None) -> None:
        self.envelope = envelope or ResourceEnvelope()
        self.start_wall = time.perf_counter()
        self.start_cpu = time.process_time()
        self.prior_cpu_seconds = 0.0
        self.prior_wall_seconds = 0.0
        self.peak_rss_bytes = 0
        self.min_host_free_bytes: int | None = None
        self.checkpoints: list[Dict[str, Any]] = []

    def add_prior_usage(self, cpu_seconds: float, wall_seconds: float) -> None:
        self.prior_cpu_seconds += float(cpu_seconds)
        self.prior_wall_seconds += float(wall_seconds)

    def elapsed_wall_seconds(self) -> float:
        return self.prior_wall_seconds + (time.perf_counter() - self.start_wall)

    def elapsed_cpu_seconds(self) -> float:
        return self.prior_cpu_seconds + (time.process_time() - self.start_cpu)

    def snapshot(self, label: str) -> Dict[str, Any]:
        host_mem = get_host_memory_bytes()
        proc_mem = get_process_memory_bytes()
        avail = host_mem["avail_phys_bytes"]
        rss = proc_mem["rss_bytes"]
        peak_rss = proc_mem["peak_rss_bytes"]
        if peak_rss > self.peak_rss_bytes:
            self.peak_rss_bytes = peak_rss
        if avail > 0 and (self.min_host_free_bytes is None or avail < self.min_host_free_bytes):
            self.min_host_free_bytes = avail

        snap = {
            "label": label,
            "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "elapsed_wall_s": round(self.elapsed_wall_seconds(), 4),
            "elapsed_cpu_s": round(self.elapsed_cpu_seconds(), 4),
            "elapsed_cpu_core_hours": round(self.elapsed_cpu_seconds() / 3600.0, 6),
            "process_rss_gib": round(rss / (1024 ** 3), 4),
            "process_peak_rss_gib": round(peak_rss / (1024 ** 3), 4),
            "host_avail_ram_gib": round(avail / (1024 ** 3), 4),
            "host_total_ram_gib": round(host_mem["total_phys_bytes"] / (1024 ** 3), 4),
            "python_version": sys.version.split()[0],
        }
        self.checkpoints.append(snap)
        return snap

    def check_guards(self, label: str) -> Dict[str, Any]:
        snap = self.snapshot(label)
        cpu_s = self.elapsed_cpu_seconds()
        proc_mem = get_process_memory_bytes()
        host_mem = get_host_memory_bytes()

        if cpu_s > self.envelope.max_cpu_seconds:
            raise ResourceGuardError(
                f"CPU core-hour cap exceeded at '{label}': {cpu_s/3600.0:.4f}h > {self.envelope.max_cpu_core_hours:.2f}h"
            )
        if proc_mem["rss_bytes"] > self.envelope.max_process_rss_bytes:
            raise ResourceGuardError(
                f"Process RSS cap exceeded at '{label}': {proc_mem['rss_bytes']/(1024**3):.3f} GiB > {self.envelope.max_process_rss_gib:.2f} GiB"
            )
        if 0 < host_mem["avail_phys_bytes"] < self.envelope.min_host_free_ram_bytes:
            raise ResourceGuardError(
                f"Host free RAM guard triggered at '{label}': {host_mem['avail_phys_bytes']/(1024**3):.3f} GiB < {self.envelope.min_host_free_ram_gib:.2f} GiB"
            )
        return snap

    def to_dict(self) -> Dict[str, Any]:
        return {
            "envelope": asdict(self.envelope),
            "total_wall_s": round(self.elapsed_wall_seconds(), 4),
            "total_cpu_s": round(self.elapsed_cpu_seconds(), 4),
            "total_cpu_core_hours": round(self.elapsed_cpu_seconds() / 3600.0, 6),
            "peak_rss_bytes": self.peak_rss_bytes,
            "peak_rss_gib": round(self.peak_rss_bytes / (1024 ** 3), 4),
            "min_host_free_bytes": self.min_host_free_bytes,
            "min_host_free_gib": (
                round(self.min_host_free_bytes / (1024 ** 3), 4)
                if self.min_host_free_bytes is not None
                else None
            ),
            "checkpoints": self.checkpoints,
        }
