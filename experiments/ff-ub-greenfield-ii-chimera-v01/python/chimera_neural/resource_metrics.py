"""Process and host resource snapshots with an optional psutil fast path."""

from __future__ import annotations

import ctypes
import os
from ctypes import wintypes
from typing import Any


def _windows_snapshot() -> dict[str, Any]:
    if os.name != "nt":
        raise RuntimeError("psutil is unavailable and native resource metrics are implemented only for Windows")

    class MEMORYSTATUSEX(ctypes.Structure):
        _fields_ = [("dwLength", wintypes.DWORD), ("dwMemoryLoad", wintypes.DWORD),
                    ("ullTotalPhys", ctypes.c_ulonglong), ("ullAvailPhys", ctypes.c_ulonglong),
                    ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
                    ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong),
                    ("ullAvailExtendedVirtual", ctypes.c_ulonglong)]

    class PROCESS_MEMORY_COUNTERS_EX(ctypes.Structure):
        _fields_ = [("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD),
                    ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
                    ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
                    ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                    ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
                    ("PrivateUsage", ctypes.c_size_t)]

    class FILETIME(ctypes.Structure):
        _fields_ = [("dwLowDateTime", wintypes.DWORD), ("dwHighDateTime", wintypes.DWORD)]

    def filetime_seconds(value: FILETIME) -> float:
        ticks = (int(value.dwHighDateTime) << 32) | int(value.dwLowDateTime)
        return ticks / 10_000_000.0

    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    kernel32.GlobalMemoryStatusEx.argtypes = [ctypes.POINTER(MEMORYSTATUSEX)]
    kernel32.GlobalMemoryStatusEx.restype = wintypes.BOOL
    kernel32.GetCurrentProcess.restype = wintypes.HANDLE
    kernel32.GetProcessTimes.argtypes = [
        wintypes.HANDLE, ctypes.POINTER(FILETIME), ctypes.POINTER(FILETIME),
        ctypes.POINTER(FILETIME), ctypes.POINTER(FILETIME),
    ]
    kernel32.GetProcessTimes.restype = wintypes.BOOL
    psapi.GetProcessMemoryInfo.argtypes = [
        wintypes.HANDLE, ctypes.POINTER(PROCESS_MEMORY_COUNTERS_EX), wintypes.DWORD,
    ]
    psapi.GetProcessMemoryInfo.restype = wintypes.BOOL

    status = MEMORYSTATUSEX()
    status.dwLength = ctypes.sizeof(status)
    if not kernel32.GlobalMemoryStatusEx(ctypes.byref(status)):
        raise OSError(ctypes.get_last_error(), "GlobalMemoryStatusEx failed")
    process = kernel32.GetCurrentProcess()
    memory = PROCESS_MEMORY_COUNTERS_EX()
    memory.cb = ctypes.sizeof(memory)
    if not psapi.GetProcessMemoryInfo(process, ctypes.byref(memory), memory.cb):
        raise OSError(ctypes.get_last_error(), "GetProcessMemoryInfo failed")
    creation, exit_time, kernel_time, user_time = FILETIME(), FILETIME(), FILETIME(), FILETIME()
    if not kernel32.GetProcessTimes(
        process, ctypes.byref(creation), ctypes.byref(exit_time), ctypes.byref(kernel_time), ctypes.byref(user_time)
    ):
        raise OSError(ctypes.get_last_error(), "GetProcessTimes failed")
    return {
        "process_rss_bytes": int(memory.WorkingSetSize),
        "process_peak_working_set_bytes": int(memory.PeakWorkingSetSize),
        "process_vms_bytes": int(memory.PagefileUsage),
        "cpu_user_seconds": filetime_seconds(user_time),
        "cpu_system_seconds": filetime_seconds(kernel_time),
        "host_available_memory_bytes": int(status.ullAvailPhys),
        "measurement": "Windows GetProcessMemoryInfo/GetProcessTimes/GlobalMemoryStatusEx",
    }


def process_host_snapshot() -> dict[str, Any]:
    """Return psutil-compatible metrics, using native Windows APIs if absent."""
    try:
        import psutil
    except ModuleNotFoundError:
        return _windows_snapshot()

    process = psutil.Process()
    memory = process.memory_info()
    cpu = process.cpu_times()
    host = psutil.virtual_memory()
    return {
        "process_rss_bytes": int(memory.rss),
        "process_peak_working_set_bytes": getattr(memory, "peak_wset", None),
        "process_vms_bytes": int(memory.vms),
        "cpu_user_seconds": float(cpu.user),
        "cpu_system_seconds": float(cpu.system),
        "host_available_memory_bytes": int(host.available),
        "measurement": "psutil process counters and OS-visible available memory",
    }
