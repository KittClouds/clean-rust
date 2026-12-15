"""Windows Job Object runner for bounded Camp IV child executions."""
from __future__ import annotations

import argparse
import ctypes
from ctypes import wintypes
import json
import os
from pathlib import Path
import subprocess
import shutil
import sys
import time

GIB = 1024 ** 3
JOB_OBJECT_EXTENDED_LIMIT_INFORMATION = 9
JOB_OBJECT_LIMIT_JOB_MEMORY = 0x00000200
JOB_OBJECT_LIMIT_PROCESS_MEMORY = 0x00000100
JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x00002000
CREATE_SUSPENDED = 0x00000004
STILL_ACTIVE = 259
DISK_STOP_BYTES = 6 * GIB
POLL_SECONDS = 0.10
DISK_POLL_SECONDS = 1.0


class IO_COUNTERS(ctypes.Structure):
    _fields_ = [(name, ctypes.c_uint64) for name in (
        "ReadOperationCount", "WriteOperationCount", "OtherOperationCount",
        "ReadTransferCount", "WriteTransferCount", "OtherTransferCount")]


class BASIC_LIMIT(ctypes.Structure):
    _fields_ = [
        ("PerProcessUserTimeLimit", ctypes.c_int64),
        ("PerJobUserTimeLimit", ctypes.c_int64),
        ("LimitFlags", wintypes.DWORD),
        ("MinimumWorkingSetSize", ctypes.c_size_t),
        ("MaximumWorkingSetSize", ctypes.c_size_t),
        ("ActiveProcessLimit", wintypes.DWORD),
        ("Affinity", ctypes.c_size_t),
        ("PriorityClass", wintypes.DWORD),
        ("SchedulingClass", wintypes.DWORD),
    ]


class EXTENDED_LIMIT(ctypes.Structure):
    _fields_ = [
        ("BasicLimitInformation", BASIC_LIMIT),
        ("IoInfo", IO_COUNTERS),
        ("ProcessMemoryLimit", ctypes.c_size_t),
        ("JobMemoryLimit", ctypes.c_size_t),
        ("PeakProcessMemoryUsed", ctypes.c_size_t),
        ("PeakJobMemoryUsed", ctypes.c_size_t),
    ]


class BASIC_ACCOUNTING(ctypes.Structure):
    _fields_ = [
        ("TotalUserTime", ctypes.c_int64), ("TotalKernelTime", ctypes.c_int64),
        ("ThisPeriodTotalUserTime", ctypes.c_int64), ("ThisPeriodTotalKernelTime", ctypes.c_int64),
        ("TotalPageFaultCount", wintypes.DWORD), ("TotalProcesses", wintypes.DWORD),
        ("ActiveProcesses", wintypes.DWORD), ("TotalTerminatedProcesses", wintypes.DWORD),
    ]


class STARTUPINFO(ctypes.Structure):
    _fields_ = [
        ("cb", wintypes.DWORD), ("lpReserved", wintypes.LPWSTR),
        ("lpDesktop", wintypes.LPWSTR), ("lpTitle", wintypes.LPWSTR),
        ("dwX", wintypes.DWORD), ("dwY", wintypes.DWORD),
        ("dwXSize", wintypes.DWORD), ("dwYSize", wintypes.DWORD),
        ("dwXCountChars", wintypes.DWORD), ("dwYCountChars", wintypes.DWORD),
        ("dwFillAttribute", wintypes.DWORD), ("dwFlags", wintypes.DWORD),
        ("wShowWindow", wintypes.WORD), ("cbReserved2", wintypes.WORD),
        ("lpReserved2", ctypes.c_void_p), ("hStdInput", wintypes.HANDLE),
        ("hStdOutput", wintypes.HANDLE), ("hStdError", wintypes.HANDLE),
    ]


class PROCESS_INFORMATION(ctypes.Structure):
    _fields_ = [("hProcess", wintypes.HANDLE), ("hThread", wintypes.HANDLE),
                ("dwProcessId", wintypes.DWORD), ("dwThreadId", wintypes.DWORD)]


kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
kernel32.CreateJobObjectW.restype = wintypes.HANDLE
kernel32.SetInformationJobObject.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD]
kernel32.SetInformationJobObject.restype = wintypes.BOOL
kernel32.QueryInformationJobObject.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD, ctypes.c_void_p]
kernel32.QueryInformationJobObject.restype = wintypes.BOOL
kernel32.AssignProcessToJobObject.argtypes = [wintypes.HANDLE, wintypes.HANDLE]
kernel32.AssignProcessToJobObject.restype = wintypes.BOOL
kernel32.ResumeThread.argtypes = [wintypes.HANDLE]
kernel32.ResumeThread.restype = wintypes.DWORD
kernel32.TerminateJobObject.argtypes = [wintypes.HANDLE, wintypes.UINT]
kernel32.TerminateJobObject.restype = wintypes.BOOL
kernel32.GetExitCodeProcess.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
kernel32.GetExitCodeProcess.restype = wintypes.BOOL
kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
kernel32.CloseHandle.restype = wintypes.BOOL
kernel32.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
kernel32.WaitForSingleObject.restype = wintypes.DWORD
kernel32.CreateProcessW.argtypes = [
    wintypes.LPCWSTR, wintypes.LPWSTR, ctypes.c_void_p, ctypes.c_void_p,
    wintypes.BOOL, wintypes.DWORD, ctypes.c_void_p, wintypes.LPCWSTR,
    ctypes.POINTER(STARTUPINFO), ctypes.POINTER(PROCESS_INFORMATION)]
kernel32.CreateProcessW.restype = wintypes.BOOL


def wincheck(ok: bool, operation: str) -> None:
    if not ok:
        raise ctypes.WinError(ctypes.get_last_error(), operation)


def disk_bytes(roots: list[Path]) -> int:
    total = 0
    for root in roots:
        if not root.exists():
            continue
        for path in root.rglob("*"):
            try:
                if path.is_file():
                    total += path.stat().st_size
            except (FileNotFoundError, PermissionError):
                continue
    return total


def ledger_state(ledger: Path, roots: list[Path]) -> tuple[float, int, int]:
    if not ledger.exists():
        return 0.0, disk_bytes(roots), 0
    total = 0.0
    baseline = None
    peak = 0
    for line in ledger.read_text(encoding="utf-8").splitlines():
        row = json.loads(line)
        total += float(row.get("wall_seconds", 0.0))
        if baseline is None:
            baseline = int(row["campaign_disk_baseline_bytes"])
        peak = max(peak, int(row.get("disk_growth_peak_sampled_bytes", 0)))
    if baseline is None:
        baseline = disk_bytes(roots)
    return total, baseline, peak


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--ledger", required=True)
    parser.add_argument("--target-dir", required=True)
    parser.add_argument("--output-dir", required=True)
    parser.add_argument("--temp-dir", required=True)
    parser.add_argument("--cargo-home", required=True)
    parser.add_argument("--accounting-root", action="append", default=[],
                        help="additional retained experiment root included in cumulative disk accounting")
    parser.add_argument("--memory-bytes", type=int, default=4 * GIB)
    parser.add_argument("--disk-stop-bytes", type=int, default=DISK_STOP_BYTES)
    parser.add_argument("--output-stop-bytes", type=int, default=0,
                        help="sampled early-stop threshold for new files in this invocation's output directory")
    parser.add_argument("--elapsed-total-seconds", type=int, default=5400)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command and args.command[0] == "--" else args.command
    if not command:
        parser.error("provide a child command after --")
    ledger = Path(args.ledger)
    target_root = Path(args.target_dir)
    output_root = Path(args.output_dir)
    temp_root = Path(args.temp_dir)
    cargo_root = Path(args.cargo_home)
    # The pre-existing Cargo cache is read-only for this flight's `--offline --locked`
    # executions. Avoid rescanning its 57K-file / 1.7GB tree every second; target, temp,
    # output, the campaign source tree, and predecessor evidence remain in sampled accounting.
    roots = [target_root, output_root, temp_root, *[Path(p) for p in args.accounting_root]]
    for root in roots:
        root.mkdir(parents=True, exist_ok=True)
    canonical = [root.resolve() for root in roots]
    roots = [root for i, root in enumerate(canonical)
             if not any(i != j and root.is_relative_to(parent) for j, parent in enumerate(canonical))]
    elapsed_before, campaign_disk_baseline, previous_disk_peak = ledger_state(ledger, roots)
    remaining = args.elapsed_total_seconds - elapsed_before
    if remaining <= 0:
        raise SystemExit("cumulative supervised execution budget exhausted")
    disk_before = disk_bytes(roots)
    output_bytes_before = disk_bytes([output_root])
    env = os.environ.copy()
    env["TEMP"] = str(temp_root.resolve())
    env["TMP"] = str(temp_root.resolve())
    env["CARGO_TARGET_DIR"] = str(roots[0])
    env["CARGO_HOME"] = str(cargo_root.resolve())
    env["CARGO_BUILD_JOBS"] = "1"
    executable = shutil.which(command[0]) or command[0]
    command_line = subprocess.list2cmdline([executable, *command[1:]])
    startup = STARTUPINFO()
    startup.cb = ctypes.sizeof(STARTUPINFO)
    proc = PROCESS_INFORMATION()
    job = kernel32.CreateJobObjectW(None, None)
    wincheck(bool(job), "CreateJobObjectW")
    try:
        limits = EXTENDED_LIMIT()
        required_flags = JOB_OBJECT_LIMIT_JOB_MEMORY | JOB_OBJECT_LIMIT_PROCESS_MEMORY | JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        limits.BasicLimitInformation.LimitFlags = required_flags
        limits.ProcessMemoryLimit = args.memory_bytes
        limits.JobMemoryLimit = args.memory_bytes
        wincheck(bool(kernel32.SetInformationJobObject(
            job, JOB_OBJECT_EXTENDED_LIMIT_INFORMATION, ctypes.byref(limits), ctypes.sizeof(limits))),
            "SetInformationJobObject(JobMemoryLimit)")
        readback = EXTENDED_LIMIT()
        wincheck(bool(kernel32.QueryInformationJobObject(
            job, JOB_OBJECT_EXTENDED_LIMIT_INFORMATION, ctypes.byref(readback), ctypes.sizeof(readback), None)),
            "QueryInformationJobObject(verify limits)")
        if readback.BasicLimitInformation.LimitFlags & required_flags != required_flags or int(readback.JobMemoryLimit) != args.memory_bytes or int(readback.ProcessMemoryLimit) != args.memory_bytes:
            raise RuntimeError("Windows did not retain the requested process and job memory limits")
        env_block = "\0".join(f"{k}={v}" for k, v in sorted(env.items(), key=lambda x: x[0].casefold())) + "\0\0"
        env_buffer = ctypes.create_unicode_buffer(env_block)
        wincheck(bool(kernel32.CreateProcessW(
            executable, ctypes.create_unicode_buffer(command_line), None, None, False,
            CREATE_SUSPENDED | 0x00000400, ctypes.cast(env_buffer, ctypes.c_void_p),
            os.getcwd(), ctypes.byref(startup), ctypes.byref(proc))), "CreateProcessW(suspended)")
        wincheck(bool(kernel32.AssignProcessToJobObject(job, proc.hProcess)), "AssignProcessToJobObject")
        wincheck(kernel32.ResumeThread(proc.hThread) != 0xFFFFFFFF, "ResumeThread")
        kernel32.CloseHandle(proc.hThread)
        started = time.monotonic()
        peak_job_bytes = 0
        peak_disk_growth = max(previous_disk_peak, max(0, disk_before - campaign_disk_baseline))
        peak_active_processes = 0
        last_disk_sample = 0.0
        current_disk_growth = max(0, disk_before - campaign_disk_baseline)
        current_output_growth = 0
        stop_reason = None
        while True:
            elapsed = time.monotonic() - started
            info = EXTENDED_LIMIT()
            if kernel32.QueryInformationJobObject(
                job, JOB_OBJECT_EXTENDED_LIMIT_INFORMATION, ctypes.byref(info), ctypes.sizeof(info), None):
                peak_job_bytes = max(peak_job_bytes, int(info.PeakJobMemoryUsed))
            accounting = BASIC_ACCOUNTING()
            wincheck(bool(kernel32.QueryInformationJobObject(
                job, 1, ctypes.byref(accounting), ctypes.sizeof(accounting), None)),
                "QueryInformationJobObject(BasicAccounting)")
            peak_active_processes = max(peak_active_processes, int(accounting.ActiveProcesses))
            if elapsed - last_disk_sample >= DISK_POLL_SECONDS:
                current_disk_growth = max(0, disk_bytes(roots) - campaign_disk_baseline)
                current_output_growth = max(0, disk_bytes([output_root]) - output_bytes_before)
                peak_disk_growth = max(peak_disk_growth, current_disk_growth)
                last_disk_sample = elapsed
            exit_code = wintypes.DWORD()
            wincheck(bool(kernel32.GetExitCodeProcess(proc.hProcess, ctypes.byref(exit_code))), "GetExitCodeProcess")
            if exit_code.value != STILL_ACTIVE:
                break
            if elapsed >= remaining:
                stop_reason = "cumulative_elapsed_limit"
            elif current_disk_growth >= args.disk_stop_bytes:
                stop_reason = "sampled_disk_growth_stop_threshold"
            elif args.output_stop_bytes > 0 and current_output_growth >= args.output_stop_bytes:
                stop_reason = "sampled_output_growth_stop_threshold"
            if stop_reason:
                kernel32.TerminateJobObject(job, 124)
                kernel32.WaitForSingleObject(proc.hProcess, 10_000)
                exit_code = wintypes.DWORD(124)
                break
            time.sleep(POLL_SECONDS)
        wall = time.monotonic() - started
        current_disk_growth = max(0, disk_bytes(roots) - campaign_disk_baseline)
        current_output_growth = max(0, disk_bytes([output_root]) - output_bytes_before)
        peak_disk_growth = max(peak_disk_growth, current_disk_growth)
        if current_disk_growth >= args.disk_stop_bytes and stop_reason is None:
            stop_reason = "disk_growth_threshold_observed_at_exit"
            if exit_code.value == 0:
                exit_code = wintypes.DWORD(124)
        record = {
            "schema": "genesis.ig02a.resource-run/v1",
            "command": command,
            "root_pid": int(proc.dwProcessId),
            "exit_code": int(exit_code.value),
            "wall_seconds": wall,
            "cumulative_seconds_before": elapsed_before,
            "cumulative_seconds_after": elapsed_before + wall,
            "job_memory_limit_bytes": args.memory_bytes,
            "process_memory_limit_bytes": args.memory_bytes,
            "job_limit_flags_readback": int(readback.BasicLimitInformation.LimitFlags),
            "job_memory_limit_readback_bytes": int(readback.JobMemoryLimit),
            "job_peak_commit_bytes": peak_job_bytes,
            "job_peak_active_process_count": peak_active_processes,
            "disk_roots": [str(x) for x in roots],
            "disk_bytes_before": disk_before,
            "campaign_disk_baseline_bytes": campaign_disk_baseline,
            "output_bytes_before": output_bytes_before,
            "output_growth_peak_sampled_bytes": current_output_growth,
            "output_stop_threshold_bytes": args.output_stop_bytes,
            "disk_growth_peak_sampled_bytes": peak_disk_growth,
            "disk_stop_threshold_bytes": args.disk_stop_bytes,
            "disk_monitor_interval_seconds": DISK_POLL_SECONDS,
            "stop_reason": stop_reason,
            "disk_limit_semantics": "sampled disk/output stops are early-stop safeguards, not hard quotas; D: target/output/temp, campaign files, and predecessor evidence are monitored; existing C: Cargo cache is excluded from repeated scans and must remain unchanged under offline locked commands",
            "cargo_cache_path_excluded_from_disk_sampling": str(cargo_root.resolve()),
            "child_process_group": "Windows Job Object; suspended launch assigned before resume; descendants inherit job",
        }
        ledger.parent.mkdir(parents=True, exist_ok=True)
        with ledger.open("a", encoding="utf-8", newline="\n") as out:
            out.write(json.dumps(record, separators=(",", ":")) + "\n")
            out.flush()
            os.fsync(out.fileno())
        print(json.dumps(record, indent=2))
        return int(exit_code.value)
    finally:
        if proc.hProcess:
            exit_code = wintypes.DWORD()
            if kernel32.GetExitCodeProcess(proc.hProcess, ctypes.byref(exit_code)) and exit_code.value == STILL_ACTIVE:
                kernel32.TerminateJobObject(job, 125)
                kernel32.WaitForSingleObject(proc.hProcess, 10_000)
            kernel32.CloseHandle(proc.hProcess)
        kernel32.CloseHandle(job)


if __name__ == "__main__":
    if os.name != "nt":
        raise SystemExit("Windows Job Objects are required")
    raise SystemExit(main())
