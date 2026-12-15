import ctypes
import json
import sys
import time
from datetime import datetime, timezone
from pathlib import Path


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
    _fields_ = [(name, ctypes.c_ulonglong) for name in (
        "ReadOperationCount", "WriteOperationCount", "OtherOperationCount",
        "ReadTransferCount", "WriteTransferCount", "OtherTransferCount")]


class ExtendedLimit(ctypes.Structure):
    _fields_ = [
        ("BasicLimitInformation", BasicLimit),
        ("IoInfo", IoCounters),
        ("ProcessMemoryLimit", ctypes.c_size_t),
        ("JobMemoryLimit", ctypes.c_size_t),
        ("PeakProcessMemoryUsed", ctypes.c_size_t),
        ("PeakJobMemoryUsed", ctypes.c_size_t),
    ]


def fail(api):
    raise OSError(ctypes.get_last_error(), f"{api} failed")


def main():
    pids = [int(value) for value in sys.argv[1:]]
    if not pids:
        raise SystemExit("usage: attach_compile_job.py PID [PID ...]")
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateJobObjectW.restype = ctypes.c_void_p
    kernel.CreateJobObjectW.argtypes = [ctypes.c_void_p, ctypes.c_wchar_p]
    kernel.SetInformationJobObject.restype = ctypes.c_bool
    kernel.SetInformationJobObject.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p, ctypes.c_ulong]
    kernel.AssignProcessToJobObject.restype = ctypes.c_bool
    kernel.AssignProcessToJobObject.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    kernel.OpenProcess.restype = ctypes.c_void_p
    kernel.OpenProcess.argtypes = [ctypes.c_ulong, ctypes.c_bool, ctypes.c_ulong]
    kernel.WaitForSingleObject.restype = ctypes.c_ulong
    kernel.WaitForSingleObject.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
    kernel.QueryInformationJobObject.restype = ctypes.c_bool
    kernel.QueryInformationJobObject.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p, ctypes.c_ulong, ctypes.c_void_p]
    kernel.CloseHandle.argtypes = [ctypes.c_void_p]

    job = kernel.CreateJobObjectW(None, None)
    if not job:
        fail("CreateJobObjectW")
    info = ExtendedLimit()
    info.BasicLimitInformation.LimitFlags = 0x00000200  # JOB_OBJECT_LIMIT_JOB_MEMORY
    info.JobMemoryLimit = 16 * 1024**3
    if not kernel.SetInformationJobObject(job, 9, ctypes.byref(info), ctypes.sizeof(info)):
        fail("SetInformationJobObject(memory cap)")

    handles = []
    assigned = []
    try:
        for pid in pids:
            handle = kernel.OpenProcess(0x0100 | 0x0001 | 0x00100000, False, pid)
            if not handle:
                fail(f"OpenProcess({pid})")
            handles.append((pid, handle))
            if not kernel.AssignProcessToJobObject(job, handle):
                fail(f"AssignProcessToJobObject({pid})")
            assigned.append(pid)
        info.BasicLimitInformation.LimitFlags |= 0x00002000  # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        if not kernel.SetInformationJobObject(job, 9, ctypes.byref(info), ctypes.sizeof(info)):
            fail("SetInformationJobObject(kill-on-close)")
        print(json.dumps({"state": "contained", "pids": assigned, "hard_commit_cap_bytes": 16 * 1024**3}), flush=True)
        pending = set(pid for pid, _ in handles)
        while pending:
            for pid, handle in handles:
                if pid in pending and kernel.WaitForSingleObject(handle, 0) == 0:
                    pending.remove(pid)
            time.sleep(0.5)
        final = ExtendedLimit()
        if not kernel.QueryInformationJobObject(job, 9, ctypes.byref(final), ctypes.sizeof(final), None):
            fail("QueryInformationJobObject")
        receipt = {
            "state": "completed",
            "pids": assigned,
            "hard_commit_cap_bytes": int(final.JobMemoryLimit),
            "peak_job_commit_bytes": int(final.PeakJobMemoryUsed),
            "finished_at_utc": datetime.now(timezone.utc).isoformat(),
        }
        out = Path(__file__).resolve().parents[1] / "receipts" / "COMPILE-JOB-CONTAINMENT-V01.json"
        out.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(receipt), flush=True)
    finally:
        for _, handle in handles:
            kernel.CloseHandle(handle)
        kernel.CloseHandle(job)


if __name__ == "__main__":
    main()
