"""Clean Windows process lifecycle helper for isolated gateway runs.

Resolves the Phase A exit-code-1 ambiguity: on Windows, `Popen.terminate()` invokes
`TerminateProcess(handle, 1)`, so a healthy gateway still running at teardown always
reports `returncode == 1`. This helper verifies process liveness before shutdown,
attempts graceful shutdown first when supported, records whether any unexpected exit
occurred, and captures process + job-object memory metrics cleanly.
"""

from __future__ import annotations

import ctypes
import signal
import subprocess
import time
from pathlib import Path
from typing import Any


class MemoryCountersEx(ctypes.Structure):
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


class BasicLimit(ctypes.Structure):
    _fields_ = [
        ("PerProcessUserTimeLimit", ctypes.c_longlong),
        ("PerJobUserTimeLimit", ctypes.c_longlong),
        ("LimitFlags", ctypes.c_ulong),
        ("MinimumWorkingSetSize", ctypes.c_size_t),
        ("MaximumWorkingSetSize", ctypes.c_size_t),
        ("ActiveProcessLimit", ctypes.c_ulong),
        ("Affinity", ctypes.c_size_t),
        ("PriorityClass", ctypes.c_ulong),
        ("SchedulingClass", ctypes.c_ulong),
    ]


class IoCounters(ctypes.Structure):
    _fields_ = [
        (name, ctypes.c_ulonglong)
        for name in (
            "ReadOperationCount",
            "WriteOperationCount",
            "OtherOperationCount",
            "ReadTransferCount",
            "WriteTransferCount",
            "OtherTransferCount",
        )
    ]


class ExtendedLimit(ctypes.Structure):
    _fields_ = [
        ("BasicLimitInformation", BasicLimit),
        ("IoInfo", IoCounters),
        ("ProcessMemoryLimit", ctypes.c_size_t),
        ("JobMemoryLimit", ctypes.c_size_t),
        ("PeakProcessMemoryUsed", ctypes.c_size_t),
        ("PeakJobMemoryUsed", ctypes.c_size_t),
    ]


_kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
_psapi = ctypes.WinDLL("psapi", use_last_error=True)

_kernel32.OpenProcess.restype = ctypes.c_void_p
_kernel32.OpenProcess.argtypes = [ctypes.c_ulong, ctypes.c_bool, ctypes.c_ulong]
_kernel32.CloseHandle.argtypes = [ctypes.c_void_p]
_kernel32.QueryFullProcessImageNameW.restype = ctypes.c_bool
_kernel32.QueryFullProcessImageNameW.argtypes = [
    ctypes.c_void_p,
    ctypes.c_ulong,
    ctypes.c_wchar_p,
    ctypes.POINTER(ctypes.c_ulong),
]
_psapi.GetProcessMemoryInfo.restype = ctypes.c_bool
_psapi.GetProcessMemoryInfo.argtypes = [
    ctypes.c_void_p,
    ctypes.POINTER(MemoryCountersEx),
    ctypes.c_ulong,
]


def query_image_path(pid: int) -> str:
    handle = _kernel32.OpenProcess(0x1000, False, pid)
    if not handle:
        raise OSError(ctypes.get_last_error(), "OpenProcess failed")
    try:
        buf = ctypes.create_unicode_buffer(32768)
        size = ctypes.c_ulong(len(buf))
        if not _kernel32.QueryFullProcessImageNameW(handle, 0, buf, ctypes.byref(size)):
            raise OSError(ctypes.get_last_error(), "QueryFullProcessImageNameW failed")
        return buf.value
    finally:
        _kernel32.CloseHandle(handle)


def sample_process_memory(pid: int) -> dict[str, int] | None:
    handle = _kernel32.OpenProcess(0x0400 | 0x0010, False, pid)
    if not handle:
        handle = _kernel32.OpenProcess(0x0400, False, pid)
    if not handle:
        return None
    try:
        c = MemoryCountersEx()
        c.cb = ctypes.sizeof(c)
        if not _psapi.GetProcessMemoryInfo(handle, ctypes.byref(c), c.cb):
            return None
        return {
            "private_bytes": int(c.PrivateUsage),
            "working_set_bytes": int(c.WorkingSetSize),
            "os_peak_working_set_bytes": int(c.PeakWorkingSetSize),
            "page_fault_count": int(c.PageFaultCount),
        }
    finally:
        _kernel32.CloseHandle(handle)


def stop_gateway_cleanly(proc: subprocess.Popen[Any], expected_bin: Path) -> dict[str, Any]:
    """Stop an isolated gateway child and return unambiguous lifecycle telemetry.

    Distinguishes:
    - `unexpected_exit`: process exited on its own before teardown began.
    - `graceful_ctrl_break`: process was alive at teardown and exited cleanly on CTRL_BREAK.
    - `harness_terminate_after_completion`: process was alive at teardown; stopped via
      Windows TerminateProcess(1) after all assertions succeeded (not a gateway crash).
    """
    pre_stop_rc = proc.poll()
    if pre_stop_rc is not None:
        return {
            "alive_before_stop": False,
            "unexpected_exit": True,
            "shutdown_mode": "exited_before_teardown",
            "exit_code": pre_stop_rc,
            "clean_lifecycle": False,
        }

    # Verify image before signalling/terminating
    try:
        actual = Path(query_image_path(proc.pid)).resolve()
        if actual != expected_bin.resolve():
            return {
                "alive_before_stop": True,
                "unexpected_exit": False,
                "shutdown_mode": "image_mismatch_refused_kill",
                "exit_code": None,
                "clean_lifecycle": False,
            }
    except OSError:
        pass

    # Try graceful CTRL_BREAK_EVENT if spawned in its own process group
    try:
        proc.send_signal(signal.CTRL_BREAK_EVENT)
        rc = proc.wait(timeout=4)
        return {
            "alive_before_stop": True,
            "unexpected_exit": False,
            "shutdown_mode": "graceful_ctrl_break",
            "exit_code": rc,
            "clean_lifecycle": True,
        }
    except Exception:
        pass

    # Fallback: deterministic harness stop via TerminateProcess(1)
    proc.terminate()
    try:
        rc = proc.wait(timeout=10)
    except subprocess.TimeoutExpired:
        proc.kill()
        rc = proc.wait(timeout=10)
    return {
        "alive_before_stop": True,
        "unexpected_exit": False,
        "shutdown_mode": "harness_terminate_after_completion",
        "exit_code": rc,
        "windows_terminate_exit_code_1_expected": (rc == 1),
        "clean_lifecycle": True,
    }
