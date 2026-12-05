"""Single-process Windows working-set and CPU monitor for bounded GPU stages."""
from __future__ import annotations

import ctypes
import threading
import time
from dataclasses import dataclass
from typing import Any
from ctypes import wintypes


class PROCESS_MEMORY_COUNTERS_EX(ctypes.Structure):
    _fields_ = [
        ("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD),
        ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
        ("PrivateUsage", ctypes.c_size_t),
    ]


@dataclass
class ProcessSample:
    working_set_bytes: int
    peak_working_set_bytes: int
    cpu_seconds: float


def _memory_counters() -> tuple[int, int]:
    """Return this process's working set and OS peak using typed Win32 handles."""
    if not hasattr(ctypes, "WinDLL"):
        raise OSError("PROCESS_MEMORY_COUNTERS_REQUIRE_WINDOWS")
    counters = PROCESS_MEMORY_COUNTERS_EX()
    counters.cb = ctypes.sizeof(counters)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    get_current_process = kernel32.GetCurrentProcess
    get_current_process.argtypes = []
    get_current_process.restype = wintypes.HANDLE
    get_process_memory_info = psapi.GetProcessMemoryInfo
    get_process_memory_info.argtypes = [
        wintypes.HANDLE, ctypes.POINTER(PROCESS_MEMORY_COUNTERS_EX), wintypes.DWORD,
    ]
    get_process_memory_info.restype = wintypes.BOOL
    handle = get_current_process()
    if not get_process_memory_info(handle, ctypes.byref(counters), counters.cb):
        error = ctypes.get_last_error()
        raise ctypes.WinError(error)
    return int(counters.WorkingSetSize), int(counters.PeakWorkingSetSize)


class ProcessMonitor:
    """Monitor one campaign process; caller guarantees no live child processes."""

    def __init__(self, working_set_limit_bytes: int, cpu_limit_seconds: float,
                 interval_seconds: float = 0.1):
        self.working_set_limit_bytes = working_set_limit_bytes
        self.cpu_limit_seconds = cpu_limit_seconds
        self.interval_seconds = interval_seconds
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None
        self._cpu_start = 0.0
        self._wall_start = 0.0
        self._peak_sampled = 0
        self._peak_os = 0
        self._samples = 0
        self._error: str | None = None

    def start(self) -> None:
        self._cpu_start = time.process_time()
        self._wall_start = time.perf_counter()
        self._sample()
        self._thread = threading.Thread(target=self._run, name="greenfield-resource-monitor", daemon=True)
        self._thread.start()

    def _sample(self) -> None:
        try:
            current, peak = _memory_counters()
            self._peak_sampled = max(self._peak_sampled, current)
            self._peak_os = max(self._peak_os, peak)
            self._samples += 1
            cpu = time.process_time() - self._cpu_start
            if current > self.working_set_limit_bytes:
                self._error = "PROCESS_WORKING_SET_LIMIT_EXCEEDED"
            if cpu > self.cpu_limit_seconds:
                self._error = "PROCESS_CPU_BUDGET_EXCEEDED"
        except Exception as exc:  # preserve monitor failures as a hard execution stop
            self._error = "RESOURCE_MONITOR_FAILURE:" + type(exc).__name__

    def _run(self) -> None:
        while not self._stop.wait(self.interval_seconds):
            self._sample()

    def check(self) -> None:
        if self._error is not None:
            raise RuntimeError(self._error)

    def stop(self) -> dict[str, Any]:
        self._stop.set()
        if self._thread is not None:
            self._thread.join(timeout=2)
        self._sample()
        cpu_seconds = time.process_time() - self._cpu_start
        wall_seconds = time.perf_counter() - self._wall_start
        result = {
            "status": "PASS" if self._error is None else "FAIL",
            "error": self._error,
            "working_set_peak_sampled_bytes": self._peak_sampled,
            "working_set_peak_os_bytes": self._peak_os,
            "cpu_seconds_process_total": cpu_seconds,
            "wall_seconds": wall_seconds,
            "sample_count": self._samples,
            "sample_interval_seconds": self.interval_seconds,
            "monitored_process_count": 1,
            "live_child_processes": 0,
        }
        if self._error is not None:
            raise RuntimeError(self._error + " " + str(result))
        return result

