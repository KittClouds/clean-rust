"""ATLAS-I aggregate-accounting Windows Job Object supervisor (ATLAS-00).

Replaces the per-invocation output check in
experiments/genesis-gen-04/camp-iv-monolith-convergence-20261205/scripts/supervise_convergence.py,
which compared output growth against the start of each child rather than the
campaign. Differences from that predecessor:

* One campaign-wide output baseline, fixed in a ledger header on first use.
  A header/output-root mismatch is refused, so a relocated output directory or a
  restarted runner cannot reset accounting.
* Cumulative output = max(ledger high-water mark, current bytes - baseline).
  The high-water mark means deleted output is still charged.
* Failed, stopped and refused invocations are charged and appended to the ledger.
  A supervisor exception still appends a row (finally block).
* Admission is refused before launch when the output ceiling is already reached,
  the cumulative time budget is exhausted, or disk growth is already at its limit.
* Expected digests are validated (64 lowercase hex) and recomputed from file
  bytes before any child starts (protocol binding).
* The output ceiling is a sampled early-stop safeguard, not a hard quota. Overshoot
  is measured and recorded. The commit limit is a hard Job Object limit, and its
  readback is verified.

Exit codes: child exit code on normal completion; 124 when stopped by the supervisor;
3 admission refused (no child launched); 4 binding or ledger-header refusal
(no child launched); 1 supervisor error.
"""
from __future__ import annotations

import argparse
import ctypes
from ctypes import wintypes
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
from datetime import datetime, timezone

SUPERVISOR_VERSION = "atlas-supervisor/v1"
LEDGER_SCHEMA = "genesis.atlas.supervisor-ledger/v1"

GIB = 1024 ** 3
JOB_OBJECT_EXTENDED_LIMIT_INFORMATION = 9
JOB_OBJECT_BASIC_ACCOUNTING_INFORMATION = 1
JOB_OBJECT_LIMIT_JOB_MEMORY = 0x00000200
JOB_OBJECT_LIMIT_PROCESS_MEMORY = 0x00000100
JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x00002000
CREATE_SUSPENDED = 0x00000004
CREATE_UNICODE_ENVIRONMENT = 0x00000400
STILL_ACTIVE = 259

DEFAULT_OUTPUT_CEILING = 1 * GIB
DEFAULT_COMMIT_LIMIT = 4 * GIB
DEFAULT_DISK_GROWTH_LIMIT = 8 * GIB
DEFAULT_CUMULATIVE_SECONDS = 5400
POLL_SECONDS = 0.10
SAMPLE_SECONDS = 1.0

EXIT_STOPPED = 124
EXIT_ADMISSION_REFUSED = 3
EXIT_BINDING_REFUSED = 4
EXIT_SUPERVISOR_ERROR = 1

HEX64 = re.compile(r"^[0-9a-f]{64}$")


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


kernel32 = ctypes.WinDLL("kernel32", use_last_error=True) if os.name == "nt" else None
if kernel32 is not None:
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


class RefusedError(Exception):
    """Pre-launch refusal. ``exit_code`` is the supervisor exit code; ``record`` says whether a ledger row is appended."""

    def __init__(self, exit_code: int, reason: str, record: bool):
        super().__init__(reason)
        self.exit_code = exit_code
        self.reason = reason
        self.record = record


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def wincheck(ok: bool, operation: str) -> None:
    if not ok:
        raise ctypes.WinError(ctypes.get_last_error(), operation)


def dir_bytes(root: Path) -> int:
    """Total bytes of regular files under root. Missing root counts as zero."""
    if not root.exists():
        return 0
    total = 0
    for dirpath, _dirnames, filenames in os.walk(root):
        for name in filenames:
            try:
                total += os.path.getsize(os.path.join(dirpath, name))
            except OSError:
                continue
    return total


def roots_bytes(roots: list[Path]) -> int:
    return sum(dir_bytes(root) for root in roots)


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def parse_expectations(items: list[str]) -> list[tuple[Path, str]]:
    """Parse ``path=sha256`` pairs. Malformed digests are a binding refusal, not a warning."""
    parsed = []
    for item in items:
        if "=" not in item:
            raise RefusedError(EXIT_BINDING_REFUSED, f"expect-sha256 must be PATH=HEX64, got {item!r}", record=False)
        path_text, expected = item.rsplit("=", 1)
        expected = expected.strip().lower()
        if not HEX64.match(expected):
            raise RefusedError(
                EXIT_BINDING_REFUSED,
                f"expected digest for {path_text} is not 64 lowercase hex characters (length {len(expected)})",
                record=True)
        parsed.append((Path(path_text), expected))
    return parsed


def verify_expectations(expectations: list[tuple[Path, str]]) -> list[dict]:
    checks = []
    for path, expected in expectations:
        if not path.exists():
            raise RefusedError(EXIT_BINDING_REFUSED, f"bound file missing: {path}", record=True)
        observed = sha256_file(path)
        checks.append({"path": str(path), "expected_sha256": expected,
                       "observed_sha256": observed, "match": observed == expected})
        if observed != expected:
            raise RefusedError(EXIT_BINDING_REFUSED,
                               f"digest mismatch for {path}: expected {expected}, observed {observed}",
                               record=True)
    return checks


def load_ledger(path: Path) -> tuple[dict | None, list[dict]]:
    if not path.exists():
        return None, []
    rows = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]
    headers = [row for row in rows if row.get("record_type") == "campaign_header"]
    if len(headers) > 1:
        raise RuntimeError("ledger contains more than one campaign header")
    header = headers[0] if headers else None
    invocations = [row for row in rows if row.get("record_type") == "invocation"]
    if invocations and header is None:
        raise RuntimeError("ledger has invocations but no campaign header")
    if header is not None and rows and rows[0].get("record_type") != "campaign_header":
        raise RuntimeError("campaign header must be the first ledger row")
    return header, invocations


def append_row(path: Path, row: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8", newline="\n") as out:
        out.write(json.dumps(row, separators=(",", ":")) + "\n")
        out.flush()
        os.fsync(out.fileno())


def campaign_state(header: dict, invocations: list[dict], output_root: Path, accounting_roots: list[Path]) -> dict:
    output_now = max(0, dir_bytes(output_root) - int(header["output_baseline_bytes"]))
    output_high = max([int(r.get("output_high_water_bytes", 0)) for r in invocations] or [0])
    disk_high = max([int(r.get("disk_growth_high_water_bytes", 0)) for r in invocations] or [0])
    disk_now = max(0, roots_bytes(accounting_roots) - int(header["disk_baseline_bytes"]))
    return {
        "cumulative_seconds": sum(float(r.get("wall_seconds", 0.0)) for r in invocations),
        "output_bytes_cumulative": max(output_high, output_now),
        "disk_growth_cumulative": max(disk_high, disk_now),
        "invocation_count": len(invocations),
    }


def launch_and_supervise(command: list[str], output_root: Path, accounting_roots: list[Path],
                         header: dict, state: dict, args) -> dict:
    """Run the child inside a Job Object. Returns the measured invocation fields."""
    if os.name != "nt":
        raise RuntimeError("Windows Job Objects are required")
    executable = shutil.which(command[0]) or command[0]
    command_line = subprocess.list2cmdline([executable, *command[1:]])
    env = os.environ.copy()
    env_block = "\0".join(f"{k}={v}" for k, v in sorted(env.items(), key=lambda x: x[0].casefold())) + "\0\0"
    env_buffer = ctypes.create_unicode_buffer(env_block)

    startup = STARTUPINFO()
    startup.cb = ctypes.sizeof(STARTUPINFO)
    proc = PROCESS_INFORMATION()
    job = kernel32.CreateJobObjectW(None, None)
    wincheck(bool(job), "CreateJobObjectW")
    result: dict = {}
    try:
        limits = EXTENDED_LIMIT()
        required_flags = JOB_OBJECT_LIMIT_JOB_MEMORY | JOB_OBJECT_LIMIT_PROCESS_MEMORY | JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        limits.BasicLimitInformation.LimitFlags = required_flags
        limits.ProcessMemoryLimit = args.commit_limit
        limits.JobMemoryLimit = args.commit_limit
        wincheck(bool(kernel32.SetInformationJobObject(
            job, JOB_OBJECT_EXTENDED_LIMIT_INFORMATION, ctypes.byref(limits), ctypes.sizeof(limits))),
            "SetInformationJobObject(commit limit)")
        readback = EXTENDED_LIMIT()
        wincheck(bool(kernel32.QueryInformationJobObject(
            job, JOB_OBJECT_EXTENDED_LIMIT_INFORMATION, ctypes.byref(readback), ctypes.sizeof(readback), None)),
            "QueryInformationJobObject(verify limits)")
        if (readback.BasicLimitInformation.LimitFlags & required_flags != required_flags
                or int(readback.JobMemoryLimit) != args.commit_limit
                or int(readback.ProcessMemoryLimit) != args.commit_limit):
            raise RuntimeError("Windows did not retain the requested process and job commit limits")

        wincheck(bool(kernel32.CreateProcessW(
            executable, ctypes.create_unicode_buffer(command_line), None, None, False,
            CREATE_SUSPENDED | CREATE_UNICODE_ENVIRONMENT, ctypes.cast(env_buffer, ctypes.c_void_p),
            os.getcwd(), ctypes.byref(startup), ctypes.byref(proc))), "CreateProcessW(suspended)")
        wincheck(bool(kernel32.AssignProcessToJobObject(job, proc.hProcess)), "AssignProcessToJobObject")
        wincheck(kernel32.ResumeThread(proc.hThread) != 0xFFFFFFFF, "ResumeThread")
        kernel32.CloseHandle(proc.hThread)

        remaining = args.cumulative_seconds - state["cumulative_seconds"]
        output_baseline = int(header["output_baseline_bytes"])
        disk_baseline = int(header["disk_baseline_bytes"])
        output_high = state["output_bytes_cumulative"]
        disk_high = state["disk_growth_cumulative"]
        started = time.monotonic()
        last_sample = -SAMPLE_SECONDS
        peak_job_commit = 0
        peak_active = 0
        stop_reason = None
        exit_code = None
        while True:
            elapsed = time.monotonic() - started
            info = EXTENDED_LIMIT()
            if kernel32.QueryInformationJobObject(
                    job, JOB_OBJECT_EXTENDED_LIMIT_INFORMATION, ctypes.byref(info), ctypes.sizeof(info), None):
                peak_job_commit = max(peak_job_commit, int(info.PeakJobMemoryUsed))
            accounting = BASIC_ACCOUNTING()
            if kernel32.QueryInformationJobObject(
                    job, JOB_OBJECT_BASIC_ACCOUNTING_INFORMATION, ctypes.byref(accounting),
                    ctypes.sizeof(accounting), None):
                peak_active = max(peak_active, int(accounting.ActiveProcesses))
            code = wintypes.DWORD()
            wincheck(bool(kernel32.GetExitCodeProcess(proc.hProcess, ctypes.byref(code))), "GetExitCodeProcess")
            if code.value != STILL_ACTIVE:
                exit_code = int(code.value)
                break
            if elapsed - last_sample >= SAMPLE_SECONDS:
                last_sample = elapsed
                output_now = max(0, dir_bytes(output_root) - output_baseline)
                output_high = max(output_high, output_now)
                disk_now = max(0, roots_bytes(accounting_roots) - disk_baseline)
                disk_high = max(disk_high, disk_now)
                if elapsed >= remaining:
                    stop_reason = "cumulative_elapsed_limit"
                elif output_high >= args.output_ceiling:
                    stop_reason = "cumulative_output_ceiling"
                elif disk_high >= args.disk_growth_limit:
                    stop_reason = "disk_growth_limit"
            if stop_reason:
                kernel32.TerminateJobObject(job, EXIT_STOPPED)
                kernel32.WaitForSingleObject(proc.hProcess, 10_000)
                exit_code = EXIT_STOPPED
                break
            time.sleep(POLL_SECONDS)
        wall = time.monotonic() - started

        output_after = max(0, dir_bytes(output_root) - output_baseline)
        output_high = max(output_high, output_after)
        disk_after = max(0, roots_bytes(accounting_roots) - disk_baseline)
        disk_high = max(disk_high, disk_after)
        if stop_reason is None and output_high >= args.output_ceiling:
            stop_reason = "output_ceiling_crossed_at_exit"
        result = {
            "child_launched": True,
            "root_pid": int(proc.dwProcessId),
            "exit_code": exit_code,
            "stop_reason": stop_reason,
            "wall_seconds": wall,
            "output_bytes_after_cumulative": output_high,
            "output_high_water_bytes": output_high,
            "output_ceiling_crossed": output_high >= args.output_ceiling,
            "output_overshoot_bytes": max(0, output_high - args.output_ceiling),
            "disk_growth_after_bytes": disk_after,
            "disk_growth_high_water_bytes": disk_high,
            "job_peak_commit_bytes": peak_job_commit,
            "job_peak_active_process_count": peak_active,
            "job_limit_flags_readback": int(readback.BasicLimitInformation.LimitFlags),
            "job_commit_limit_readback_bytes": int(readback.JobMemoryLimit),
        }
        return result
    finally:
        if proc.hProcess:
            code = wintypes.DWORD()
            if kernel32.GetExitCodeProcess(proc.hProcess, ctypes.byref(code)) and code.value == STILL_ACTIVE:
                kernel32.TerminateJobObject(job, 125)
                kernel32.WaitForSingleObject(proc.hProcess, 10_000)
            kernel32.CloseHandle(proc.hProcess)
        kernel32.CloseHandle(job)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="ATLAS-I aggregate-accounting supervisor")
    parser.add_argument("--ledger", required=True)
    parser.add_argument("--output-root", required=True,
                        help="campaign-wide diagnostic output root; fixed by the ledger header on first use")
    parser.add_argument("--accounting-root", action="append", default=[],
                        help="additional root included in disk-growth accounting (output root is always included)")
    parser.add_argument("--expect-sha256", action="append", default=[],
                        help="PATH=HEX64 binding checked before launch; repeatable")
    parser.add_argument("--output-ceiling", type=int, default=DEFAULT_OUTPUT_CEILING)
    parser.add_argument("--commit-limit", type=int, default=DEFAULT_COMMIT_LIMIT)
    parser.add_argument("--disk-growth-limit", type=int, default=DEFAULT_DISK_GROWTH_LIMIT)
    parser.add_argument("--cumulative-seconds", type=int, default=DEFAULT_CUMULATIVE_SECONDS)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    return parser


def run(args) -> int:
    command = args.command[1:] if args.command and args.command[0] == "--" else args.command
    if not command:
        raise SystemExit("provide a child command after --")
    ledger_path = Path(args.ledger).resolve()
    output_root = Path(args.output_root).resolve()
    accounting_roots = []
    for candidate in [output_root, *[Path(p).resolve() for p in args.accounting_root]]:
        if candidate not in accounting_roots:
            accounting_roots.append(candidate)

    header, invocations = load_ledger(ledger_path)
    if header is None:
        baseline = dir_bytes(output_root)
        if baseline != 0:
            print(f"REFUSED: output root is not empty at ledger creation ({baseline} bytes)", file=sys.stderr)
            return EXIT_BINDING_REFUSED
        header = {
            "record_type": "campaign_header",
            "schema": LEDGER_SCHEMA,
            "supervisor_version": SUPERVISOR_VERSION,
            "output_root": str(output_root),
            "output_baseline_bytes": 0,
            "accounting_roots": [str(p) for p in accounting_roots],
            "disk_baseline_bytes": roots_bytes(accounting_roots),
            "created_utc": utc_now(),
        }
        append_row(ledger_path, header)
    else:
        if header["output_root"].lower() != str(output_root).lower():
            print(f"REFUSED: output root {output_root} differs from ledger header {header['output_root']}",
                  file=sys.stderr)
            return EXIT_BINDING_REFUSED
        if [s.lower() for s in header["accounting_roots"]] != [str(p).lower() for p in accounting_roots]:
            print("REFUSED: accounting roots differ from ledger header", file=sys.stderr)
            return EXIT_BINDING_REFUSED

    state = campaign_state(header, invocations, output_root, accounting_roots)
    base_row = {
        "record_type": "invocation",
        "schema": LEDGER_SCHEMA,
        "supervisor_version": SUPERVISOR_VERSION,
        "invocation_index": len(invocations) + 1,
        "command": command,
        "output_root": str(output_root),
        "output_ceiling_bytes": args.output_ceiling,
        "disk_growth_limit_bytes": args.disk_growth_limit,
        "commit_limit_bytes": args.commit_limit,
        "cumulative_seconds_limit": args.cumulative_seconds,
        "output_bytes_before_cumulative": state["output_bytes_cumulative"],
        "disk_growth_before_cumulative_bytes": state["disk_growth_cumulative"],
        "cumulative_seconds_before": state["cumulative_seconds"],
        "utc_start": utc_now(),
    }

    def refuse(refusal: RefusedError) -> int:
        row = dict(base_row, refused=True, child_launched=False, exit_code=refusal.exit_code,
                   stop_reason=f"admission_refused: {refusal.reason}", wall_seconds=0.0,
                   output_high_water_bytes=state["output_bytes_cumulative"],
                   disk_growth_high_water_bytes=state["disk_growth_cumulative"],
                   cumulative_seconds_after=state["cumulative_seconds"], utc_end=utc_now())
        if refusal.record:
            append_row(ledger_path, row)
        print(f"REFUSED: {refusal.reason}", file=sys.stderr)
        return refusal.exit_code

    try:
        if state["output_bytes_cumulative"] >= args.output_ceiling:
            raise RefusedError(EXIT_ADMISSION_REFUSED,
                               f"output ceiling already reached ({state['output_bytes_cumulative']} >= {args.output_ceiling})",
                               record=True)
        if state["disk_growth_cumulative"] >= args.disk_growth_limit:
            raise RefusedError(EXIT_ADMISSION_REFUSED, "disk growth limit already reached", record=True)
        if state["cumulative_seconds"] >= args.cumulative_seconds:
            raise RefusedError(EXIT_ADMISSION_REFUSED, "cumulative supervised execution budget exhausted", record=True)
        checks = verify_expectations(parse_expectations(args.expect_sha256))
    except RefusedError as refusal:
        return refuse(refusal)

    try:
        measured = launch_and_supervise(command, output_root, accounting_roots, header, state, args)
        row = dict(base_row, **measured, refused=False,
                   cumulative_seconds_after=state["cumulative_seconds"] + measured["wall_seconds"],
                   binding_checks=checks, utc_end=utc_now())
        append_row(ledger_path, row)
        print(json.dumps(row, indent=2))
        return int(measured["exit_code"])
    except RefusedError:
        raise
    except Exception as exc:  # supervisor fault: still charge whatever was consumed
        row = dict(base_row, child_launched=True, refused=False, exit_code=EXIT_SUPERVISOR_ERROR,
                   stop_reason=f"supervisor_error: {type(exc).__name__}: {exc}",
                   wall_seconds=0.0, output_high_water_bytes=dir_bytes(output_root),
                   disk_growth_high_water_bytes=state["disk_growth_cumulative"],
                   cumulative_seconds_after=state["cumulative_seconds"], utc_end=utc_now())
        row["output_high_water_bytes"] = max(row["output_high_water_bytes"], state["output_bytes_cumulative"])
        append_row(ledger_path, row)
        print(f"SUPERVISOR ERROR: {exc}", file=sys.stderr)
        return EXIT_SUPERVISOR_ERROR


def main(argv=None) -> int:
    args = build_parser().parse_args(argv)
    return run(args)


if __name__ == "__main__":
    if os.name != "nt":
        raise SystemExit("Windows Job Objects are required")
    raise SystemExit(main())
