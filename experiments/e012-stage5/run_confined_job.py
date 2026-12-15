"""Run a command inside a Windows Job Object with process-tree, memory, and time limits.

Pure Python (ctypes + kernel32.dll), zero external dependencies.
Spawns the child process suspended, assigns it to a Job Object configured with
JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE plus optional active-process and memory caps,
and only then resumes execution so no descendant process can escape the job.
"""

from __future__ import annotations

import argparse
import ctypes
from ctypes import wintypes
import json
import os
from pathlib import Path
import subprocess
import sys
import time


# Windows Job Object constants
JobObjectBasicAccountingInformation = 1
JobObjectExtendedLimitInformation = 9

JOB_OBJECT_LIMIT_WORKINGSET = 0x00000001
JOB_OBJECT_LIMIT_PROCESS_TIME = 0x00000002
JOB_OBJECT_LIMIT_JOB_TIME = 0x00000004
JOB_OBJECT_LIMIT_ACTIVE_PROCESS = 0x00000008
JOB_OBJECT_LIMIT_PROCESS_MEMORY = 0x00000100
JOB_OBJECT_LIMIT_JOB_MEMORY = 0x00000200
JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x00002000

CREATE_SUSPENDED = 0x00000004
CREATE_NEW_PROCESS_GROUP = 0x00000200
CREATE_UNICODE_ENVIRONMENT = 0x00000400
STARTF_USESTDHANDLES = 0x00000100
HANDLE_FLAG_INHERIT = 0x00000001

WAIT_OBJECT_0 = 0x00000000
WAIT_TIMEOUT = 0x00000102
INFINITE = 0xFFFFFFFF

if ctypes.sizeof(ctypes.c_void_p) == 8:
    ULONG_PTR = ctypes.c_uint64
    SIZE_T = ctypes.c_uint64
else:
    ULONG_PTR = ctypes.c_uint32
    SIZE_T = ctypes.c_uint32


class LARGE_INTEGER(ctypes.Structure):
    _fields_ = [("QuadPart", ctypes.c_int64)]


class IO_COUNTERS(ctypes.Structure):
    _fields_ = [
        ("ReadOperationCount", ctypes.c_uint64),
        ("WriteOperationCount", ctypes.c_uint64),
        ("OtherOperationCount", ctypes.c_uint64),
        ("ReadTransferCount", ctypes.c_uint64),
        ("WriteTransferCount", ctypes.c_uint64),
        ("OtherTransferCount", ctypes.c_uint64),
    ]


class JOBOBJECT_BASIC_LIMIT_INFORMATION(ctypes.Structure):
    _fields_ = [
        ("PerProcessUserTimeLimit", LARGE_INTEGER),
        ("PerJobUserTimeLimit", LARGE_INTEGER),
        ("LimitFlags", wintypes.DWORD),
        ("MinimumWorkingSetSize", SIZE_T),
        ("MaximumWorkingSetSize", SIZE_T),
        ("ActiveProcessLimit", wintypes.DWORD),
        ("Affinity", ULONG_PTR),
        ("PriorityClass", wintypes.DWORD),
        ("SchedulingClass", wintypes.DWORD),
    ]


class JOBOBJECT_EXTENDED_LIMIT_INFORMATION(ctypes.Structure):
    _fields_ = [
        ("BasicLimitInformation", JOBOBJECT_BASIC_LIMIT_INFORMATION),
        ("IoInfo", IO_COUNTERS),
        ("ProcessMemoryLimit", SIZE_T),
        ("JobMemoryLimit", SIZE_T),
        ("PeakProcessMemoryUsed", SIZE_T),
        ("PeakJobMemoryUsed", SIZE_T),
    ]


class JOBOBJECT_BASIC_ACCOUNTING_INFORMATION(ctypes.Structure):
    _fields_ = [
        ("TotalUserTime", LARGE_INTEGER),
        ("TotalKernelTime", LARGE_INTEGER),
        ("ThisPeriodTotalUserTime", LARGE_INTEGER),
        ("ThisPeriodTotalKernelTime", LARGE_INTEGER),
        ("TotalPageFaultCount", wintypes.DWORD),
        ("TotalProcesses", wintypes.DWORD),
        ("ActiveProcesses", wintypes.DWORD),
        ("TotalTerminatedProcesses", wintypes.DWORD),
    ]


class STARTUPINFOW(ctypes.Structure):
    _fields_ = [
        ("cb", wintypes.DWORD),
        ("lpReserved", wintypes.LPWSTR),
        ("lpDesktop", wintypes.LPWSTR),
        ("lpTitle", wintypes.LPWSTR),
        ("dwX", wintypes.DWORD),
        ("dwY", wintypes.DWORD),
        ("dwXSize", wintypes.DWORD),
        ("dwYSize", wintypes.DWORD),
        ("dwXCountChars", wintypes.DWORD),
        ("dwYCountChars", wintypes.DWORD),
        ("dwFillAttribute", wintypes.DWORD),
        ("dwFlags", wintypes.DWORD),
        ("wShowWindow", wintypes.WORD),
        ("cbReserved2", wintypes.WORD),
        ("lpReserved2", ctypes.POINTER(ctypes.c_byte)),
        ("hStdInput", wintypes.HANDLE),
        ("hStdOutput", wintypes.HANDLE),
        ("hStdError", wintypes.HANDLE),
    ]


class PROCESS_INFORMATION(ctypes.Structure):
    _fields_ = [
        ("hProcess", wintypes.HANDLE),
        ("hThread", wintypes.HANDLE),
        ("dwProcessId", wintypes.DWORD),
        ("dwThreadId", wintypes.DWORD),
    ]


kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)

kernel32.CreateJobObjectW.argtypes = [wintypes.LPVOID, wintypes.LPCWSTR]
kernel32.CreateJobObjectW.restype = wintypes.HANDLE

kernel32.SetInformationJobObject.argtypes = [
    wintypes.HANDLE,
    ctypes.c_int,
    wintypes.LPVOID,
    wintypes.DWORD,
]
kernel32.SetInformationJobObject.restype = wintypes.BOOL

kernel32.QueryInformationJobObject.argtypes = [
    wintypes.HANDLE,
    ctypes.c_int,
    wintypes.LPVOID,
    wintypes.DWORD,
    ctypes.POINTER(wintypes.DWORD),
]
kernel32.QueryInformationJobObject.restype = wintypes.BOOL

kernel32.AssignProcessToJobObject.argtypes = [wintypes.HANDLE, wintypes.HANDLE]
kernel32.AssignProcessToJobObject.restype = wintypes.BOOL

kernel32.TerminateJobObject.argtypes = [wintypes.HANDLE, wintypes.UINT]
kernel32.TerminateJobObject.restype = wintypes.BOOL

kernel32.CreateProcessW.argtypes = [
    wintypes.LPCWSTR,
    wintypes.LPWSTR,
    wintypes.LPVOID,
    wintypes.LPVOID,
    wintypes.BOOL,
    wintypes.DWORD,
    wintypes.LPVOID,
    wintypes.LPCWSTR,
    ctypes.POINTER(STARTUPINFOW),
    ctypes.POINTER(PROCESS_INFORMATION),
]
kernel32.CreateProcessW.restype = wintypes.BOOL

kernel32.ResumeThread.argtypes = [wintypes.HANDLE]
kernel32.ResumeThread.restype = wintypes.DWORD

kernel32.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
kernel32.WaitForSingleObject.restype = wintypes.DWORD

kernel32.GetExitCodeProcess.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
kernel32.GetExitCodeProcess.restype = wintypes.BOOL

kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
kernel32.CloseHandle.restype = wintypes.BOOL

kernel32.SetHandleInformation.argtypes = [wintypes.HANDLE, wintypes.DWORD, wintypes.DWORD]
kernel32.SetHandleInformation.restype = wintypes.BOOL

kernel32.GetStdHandle.argtypes = [wintypes.DWORD]
kernel32.GetStdHandle.restype = wintypes.HANDLE

STD_INPUT_HANDLE = wintypes.DWORD(-10).value
STD_OUTPUT_HANDLE = wintypes.DWORD(-11).value
STD_ERROR_HANDLE = wintypes.DWORD(-12).value


def _win_error(action: str) -> OSError:
    err = ctypes.get_last_error()
    return ctypes.WinError(err, f"{action} failed (Win32 error {err})")


def run_confined(
    command: list[str],
    *,
    cwd: Path | None = None,
    timeout_seconds: float = 300.0,
    max_processes: int = 64,
    max_job_memory_mb: int = 4096,
    max_process_memory_mb: int | None = None,
    log_path: Path | None = None,
) -> dict:
    if not command:
        raise ValueError("command must not be empty")
    if timeout_seconds <= 0:
        raise ValueError("timeout_seconds must be positive")
    if max_processes <= 0:
        raise ValueError("max_processes must be positive")
    if max_job_memory_mb <= 0:
        raise ValueError("max_job_memory_mb must be positive")

    job = kernel32.CreateJobObjectW(None, None)
    if not job:
        raise _win_error("CreateJobObjectW")

    proc_info = PROCESS_INFORMATION()
    log_file = None
    try:
        ext = JOBOBJECT_EXTENDED_LIMIT_INFORMATION()
        flags = (
            JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
            | JOB_OBJECT_LIMIT_ACTIVE_PROCESS
            | JOB_OBJECT_LIMIT_JOB_MEMORY
        )
        ext.BasicLimitInformation.ActiveProcessLimit = int(max_processes)
        ext.JobMemoryLimit = int(max_job_memory_mb) * 1024 * 1024
        if max_process_memory_mb is not None:
            if max_process_memory_mb <= 0:
                raise ValueError("max_process_memory_mb must be positive")
            flags |= JOB_OBJECT_LIMIT_PROCESS_MEMORY
            ext.ProcessMemoryLimit = int(max_process_memory_mb) * 1024 * 1024
        ext.BasicLimitInformation.LimitFlags = flags

        if not kernel32.SetInformationJobObject(
            job,
            JobObjectExtendedLimitInformation,
            ctypes.byref(ext),
            ctypes.sizeof(ext),
        ):
            raise _win_error("SetInformationJobObject")

        startup = STARTUPINFOW()
        startup.cb = ctypes.sizeof(startup)
        inherit_handles = False
        if log_path is not None:
            import msvcrt

            log_file = log_path.open("xb")
            win_log_handle = msvcrt.get_osfhandle(log_file.fileno())
            os.set_handle_inheritable(win_log_handle, True)
            startup.dwFlags = STARTF_USESTDHANDLES
            startup.hStdInput = kernel32.GetStdHandle(STD_INPUT_HANDLE)
            startup.hStdOutput = win_log_handle
            startup.hStdError = win_log_handle
            inherit_handles = True

        cmdline = subprocess.list2cmdline(command)
        cmdline_buf = ctypes.create_unicode_buffer(cmdline)
        cwd_str = str(cwd.resolve()) if cwd is not None else None

        started = time.monotonic()
        ok = kernel32.CreateProcessW(
            None,
            cmdline_buf,
            None,
            None,
            inherit_handles,
            CREATE_SUSPENDED | CREATE_NEW_PROCESS_GROUP,
            None,
            cwd_str,
            ctypes.byref(startup),
            ctypes.byref(proc_info),
        )
        if not ok:
            raise _win_error("CreateProcessW")

        if not kernel32.AssignProcessToJobObject(job, proc_info.hProcess):
            err = _win_error("AssignProcessToJobObject")
            kernel32.TerminateJobObject(job, 1)
            raise err

        if kernel32.ResumeThread(proc_info.hThread) == 0xFFFFFFFF:
            err = _win_error("ResumeThread")
            kernel32.TerminateJobObject(job, 1)
            raise err

        wait_ms = max(1, int(timeout_seconds * 1000))
        wait_result = kernel32.WaitForSingleObject(proc_info.hProcess, wait_ms)
        timed_out = False
        if wait_result == WAIT_TIMEOUT:
            timed_out = True
            kernel32.TerminateJobObject(job, 124)
            kernel32.WaitForSingleObject(proc_info.hProcess, 5000)
        elif wait_result != WAIT_OBJECT_0:
            kernel32.TerminateJobObject(job, 1)
            raise _win_error("WaitForSingleObject")

        elapsed_ms = round((time.monotonic() - started) * 1000)

        exit_code = wintypes.DWORD(0)
        if not kernel32.GetExitCodeProcess(proc_info.hProcess, ctypes.byref(exit_code)):
            raise _win_error("GetExitCodeProcess")

        # Query pre-termination accounting, then force-terminate any surviving descendants
        # left behind by a parent that exited cleanly while spawning background processes.
        acct_before = JOBOBJECT_BASIC_ACCOUNTING_INFORMATION()
        ret_len = wintypes.DWORD(0)
        kernel32.QueryInformationJobObject(
            job,
            JobObjectBasicAccountingInformation,
            ctypes.byref(acct_before),
            ctypes.sizeof(acct_before),
            ctypes.byref(ret_len),
        )
        ext_after = JOBOBJECT_EXTENDED_LIMIT_INFORMATION()
        kernel32.QueryInformationJobObject(
            job,
            JobObjectExtendedLimitInformation,
            ctypes.byref(ext_after),
            ctypes.sizeof(ext_after),
            ctypes.byref(ret_len),
        )

        # Always terminate the job before closing so detached grandchildren cannot survive.
        if acct_before.ActiveProcesses > 0 or timed_out:
            kernel32.TerminateJobObject(job, 124 if timed_out else exit_code.value)
            # Wait briefly for kernel teardown so active_processes_after_cleanup reflects 0.
            deadline = time.monotonic() + 2.0
            while time.monotonic() < deadline:
                acct_check = JOBOBJECT_BASIC_ACCOUNTING_INFORMATION()
                if kernel32.QueryInformationJobObject(
                    job,
                    JobObjectBasicAccountingInformation,
                    ctypes.byref(acct_check),
                    ctypes.sizeof(acct_check),
                    ctypes.byref(ret_len),
                ) and acct_check.ActiveProcesses == 0:
                    break
                time.sleep(0.02)

        acct_final = JOBOBJECT_BASIC_ACCOUNTING_INFORMATION()
        kernel32.QueryInformationJobObject(
            job,
            JobObjectBasicAccountingInformation,
            ctypes.byref(acct_final),
            ctypes.sizeof(acct_final),
            ctypes.byref(ret_len),
        )

        return {
            "schema": "e012.pc.stage5-job-receipt.v1",
            "command": command,
            "cwd": cwd_str,
            "root_pid": int(proc_info.dwProcessId),
            "exit_code": int(exit_code.value),
            "timed_out": timed_out,
            "elapsed_ms": elapsed_ms,
            "limits": {
                "kill_on_job_close": True,
                "timeout_seconds": timeout_seconds,
                "max_processes": max_processes,
                "max_job_memory_mb": max_job_memory_mb,
                "max_process_memory_mb": max_process_memory_mb,
            },
            "accounting": {
                "total_processes": int(acct_final.TotalProcesses),
                "active_processes_before_cleanup": int(acct_before.ActiveProcesses),
                "active_processes_after_cleanup": int(acct_final.ActiveProcesses),
                "total_terminated_processes": int(acct_final.TotalTerminatedProcesses),
                "peak_process_memory_bytes": int(ext_after.PeakProcessMemoryUsed),
                "peak_job_memory_bytes": int(ext_after.PeakJobMemoryUsed),
            },
        }
    finally:
        if proc_info.hThread:
            kernel32.CloseHandle(proc_info.hThread)
        if proc_info.hProcess:
            kernel32.CloseHandle(proc_info.hProcess)
        if job:
            kernel32.CloseHandle(job)
        if log_file is not None:
            log_file.close()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cwd", type=Path, default=None)
    parser.add_argument("--timeout-seconds", type=float, default=300.0)
    parser.add_argument("--max-processes", type=int, default=64)
    parser.add_argument("--max-job-memory-mb", type=int, default=4096)
    parser.add_argument("--max-process-memory-mb", type=int, default=None)
    parser.add_argument("--log", type=Path, default=None)
    parser.add_argument("--receipt", type=Path, default=None)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()

    cmd = list(args.command)
    if cmd and cmd[0] == "--":
        cmd = cmd[1:]
    if not cmd:
        parser.error("Provide a command after --")

    receipt = run_confined(
        cmd,
        cwd=args.cwd,
        timeout_seconds=args.timeout_seconds,
        max_processes=args.max_processes,
        max_job_memory_mb=args.max_job_memory_mb,
        max_process_memory_mb=args.max_process_memory_mb,
        log_path=args.log,
    )
    payload = json.dumps(receipt, indent=2) + "\n"
    if args.receipt is not None:
        with args.receipt.open("x", encoding="utf-8") as stream:
            stream.write(payload)
    else:
        sys.stdout.write(payload)

    return 124 if receipt["timed_out"] else receipt["exit_code"]


if __name__ == "__main__":
    raise SystemExit(main())
