"""ATLAS-I aggregate-accounting Windows Job Object supervisor, v2 (ATLAS-00 V03).

v1 is preserved at scripts/archive/atlas_supervisor_v1.py. v2 fixes three defects found in v1:

1. Nested accounting roots. Roots are canonicalised (realpath, case-folded). Identical roots are
   deduplicated; any root nested inside another is refused (exit 4) because it would be counted twice.
   The ledger file may not live inside an accounting root, since its own growth would be charged.
2. Write-then-delete between samples. Two meters are kept separate:
   * cumulative bytes written by the job, read from the Job Object I/O counter (information class 8).
     This counter is monotonic, so deleting a file cannot reduce it. It covers every write by every
     process in the job, including build artifacts outside the output root, so it is an upper bound on
     diagnostic writes, not a measurement of them. It is sampled every POLL_SECONDS, so overshoot is
     bounded by the write rate times the poll interval, and that overshoot is recorded.
   * retained output growth, from a directory walk sampled every SAMPLE_SECONDS. A file written and
     deleted between two samples is invisible to this meter. The difference
     (job bytes written minus retained growth) is recorded as write-delete exposure. It is not a
     measurement of deleted diagnostic output.
   The retained-output ceiling is therefore a SAMPLED SAFEGUARD, not a complete accounting of writes.
   Faster polling does not remove the limitation. Diagnostic writers should be append-only where
   possible, so that retained growth and written bytes coincide.
3. Crash without a ledger entry. An invocation_start row is appended and fsynced before the child is
   created. On the next run, every start without a matching completion row is reconciled as a charged
   invocation: wall time is charged from its start time to reconciliation (an upper bound, since the
   Job Object's KILL_ON_JOB_CLOSE stops the child no later than the supervisor), and write volume is
   recorded as unknown. A lock file serialises supervisors on one ledger, so a second supervisor cannot
   mistake a live invocation for a crashed one.

Other properties retained from v1: one campaign-wide output baseline fixed in the ledger header;
high-water marks so deleted output stays charged; failed, stopped and refused invocations are all
recorded; expected digests are recomputed from bytes before launch (64 lowercase hex); the commit
limit is a hard Job Object limit whose readback is verified.

Exit codes: child exit code on normal completion; 124 when stopped by the supervisor; 3 admission
refused (no child launched); 4 binding, ledger-header or configuration refusal (no child launched);
1 supervisor error.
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

SUPERVISOR_VERSION = "atlas-supervisor/v2"
LEDGER_SCHEMA = "genesis.atlas.supervisor-ledger/v1"
SUPERVISOR_SHA256 = hashlib.sha256(Path(__file__).read_bytes()).hexdigest() if "__file__" in globals() else ""

GIB = 1024 ** 3
JOB_OBJECT_EXTENDED_LIMIT_INFORMATION = 9
JOB_OBJECT_BASIC_AND_IO_ACCOUNTING_INFORMATION = 8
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


class BASIC_AND_IO_ACCOUNTING(ctypes.Structure):
    _fields_ = [("Basic", BASIC_ACCOUNTING), ("Io", IO_COUNTERS)]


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
    """Pre-launch refusal. ``record`` says whether a ledger row is appended for it."""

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


def canonical_root(text: str) -> Path:
    """Resolve symlinks and junctions and case-fold, so that equal roots compare equal."""
    return Path(os.path.normcase(os.path.realpath(text)))


def is_within(child: Path, parent: Path) -> bool:
    return child == parent or parent in child.parents


def canonicalize_roots(output_root: Path, extra: list[str], ledger: Path) -> list[Path]:
    roots: list[Path] = []
    for candidate in [output_root, *[canonical_root(p) for p in extra]]:
        if candidate not in roots:
            roots.append(candidate)
    for outer in roots:
        for inner in roots:
            if outer != inner and is_within(inner, outer):
                raise RefusedError(EXIT_BINDING_REFUSED,
                                   f"accounting roots overlap: {inner} is inside {outer}; "
                                   "nested roots would be charged twice", record=False)
    if is_within(ledger, output_root) or any(is_within(ledger, r) for r in roots):
        raise RefusedError(EXIT_BINDING_REFUSED,
                           f"ledger {ledger} lies inside an accounting root; its own growth would be charged",
                           record=False)
    return roots


def dir_bytes(root: Path) -> int:
    """Total bytes of regular files under root (retained size, sampled). Missing root counts as zero."""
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


class LedgerRefusal(Exception):
    pass


def load_ledger(path: Path) -> tuple[dict | None, list[dict]]:
    """Return (header, all rows). Refuses a torn or invalid line rather than guessing at it."""
    if not path.exists():
        return None, []
    rows = []
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        if not line.strip():
            continue
        try:
            rows.append(json.loads(line))
        except json.JSONDecodeError as exc:
            raise LedgerRefusal(f"ledger line {number} is not valid JSON ({exc}); a torn append is not "
                                "auto-repaired. Inspect the ledger and the lock before continuing.")
    headers = [row for row in rows if row.get("record_type") == "campaign_header"]
    if len(headers) > 1:
        raise LedgerRefusal("ledger contains more than one campaign header")
    header = headers[0] if headers else None
    if rows and header is not None and rows[0].get("record_type") != "campaign_header":
        raise LedgerRefusal("campaign header must be the first ledger row")
    if header is None and any(r.get("record_type") in ("invocation", "invocation_start") for r in rows):
        raise LedgerRefusal("ledger has invocation rows but no campaign header")
    return header, rows


def append_row(path: Path, row: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8", newline="\n") as out:
        out.write(json.dumps(row, separators=(",", ":")) + "\n")
        out.flush()
        os.fsync(out.fileno())


def invocations_of(rows: list[dict]) -> list[dict]:
    return [r for r in rows if r.get("record_type") == "invocation"]


def reconcile_incomplete(ledger: Path, rows: list[dict], header: dict, output_root: Path,
                         roots: list[Path]) -> list[dict]:
    """Charge every invocation_start that has no completion row (crash between start and completion).

    Wall time is charged from the start time to now. This is an upper bound: the child cannot outlive the
    supervisor because the Job Object kills it on close. Write volume is recorded as unknown.
    """
    starts = {int(r["invocation_index"]): r for r in rows if r.get("record_type") == "invocation_start"}
    done = {int(r["invocation_index"]) for r in rows if r.get("record_type") == "invocation"}
    appended = []
    for index in sorted(set(starts) - done):
        start = starts[index]
        started_at = datetime.fromisoformat(start["utc_start"])
        elapsed = max(0.0, (datetime.now(timezone.utc) - started_at).total_seconds())
        output_now = max(0, dir_bytes(output_root) - int(header["output_baseline_bytes"]))
        disk_now = max(0, roots_bytes(roots) - int(header["disk_baseline_bytes"]))
        row = dict(start, record_type="invocation", refused=False, child_launched="assumed_launched",
                   reconciled=True, exit_code=EXIT_SUPERVISOR_ERROR,
                   stop_reason="reconciled_incomplete_invocation: supervisor ended before recording completion",
                   wall_seconds=elapsed, output_high_water_bytes=output_now,
                   output_bytes_after_cumulative=output_now,
                   disk_growth_high_water_bytes=disk_now, disk_growth_after_bytes=disk_now,
                   write_transfer_bytes=None, write_transfer_high_water_bytes=None,
                   cumulative_seconds_after=None, utc_end=utc_now(), supervisor_sha256=SUPERVISOR_SHA256,
                   supervisor_version=SUPERVISOR_VERSION)
        append_row(ledger, row)
        appended.append(row)
    return appended


def campaign_state(header: dict, invocations: list[dict], output_root: Path, roots: list[Path]) -> dict:
    output_now = max(0, dir_bytes(output_root) - int(header["output_baseline_bytes"]))
    output_high = max([int(r.get("output_high_water_bytes") or 0) for r in invocations] or [0])
    disk_high = max([int(r.get("disk_growth_high_water_bytes") or 0) for r in invocations] or [0])
    disk_now = max(0, roots_bytes(roots) - int(header["disk_baseline_bytes"]))
    known_write = [int(r["write_transfer_bytes"]) for r in invocations if r.get("write_transfer_bytes") is not None]
    return {
        "cumulative_seconds": sum(float(r.get("wall_seconds") or 0.0) for r in invocations),
        "output_bytes_cumulative": max(output_high, output_now),
        "disk_growth_cumulative": max(disk_high, disk_now),
        "invocation_count": len(invocations),
        "write_transfer_known_cumulative": sum(known_write),
        "write_transfer_unknown_invocations": sum(1 for r in invocations if r.get("write_transfer_bytes") is None),
    }


def read_job_accounting(job) -> BASIC_AND_IO_ACCOUNTING | None:
    info = BASIC_AND_IO_ACCOUNTING()
    if kernel32.QueryInformationJobObject(job, JOB_OBJECT_BASIC_AND_IO_ACCOUNTING_INFORMATION,
                                          ctypes.byref(info), ctypes.sizeof(info), None):
        return info
    return None


def launch_and_supervise(command: list[str], output_root: Path, roots: list[Path],
                         header: dict, state: dict, args, progress: dict) -> dict:
    """Run the child inside a Job Object. ``progress`` is updated so a fault can be charged correctly."""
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
        progress["root_pid"] = int(proc.dwProcessId)
        wincheck(bool(kernel32.AssignProcessToJobObject(job, proc.hProcess)), "AssignProcessToJobObject")
        wincheck(kernel32.ResumeThread(proc.hThread) != 0xFFFFFFFF, "ResumeThread")
        progress["launched"] = True
        kernel32.CloseHandle(proc.hThread)

        remaining = args.cumulative_seconds - state["cumulative_seconds"]
        output_baseline = int(header["output_baseline_bytes"])
        disk_baseline = int(header["disk_baseline_bytes"])
        output_high = state["output_bytes_cumulative"]
        disk_high = state["disk_growth_cumulative"]
        started = time.monotonic()
        progress["monotonic_start"] = started
        last_sample = -SAMPLE_SECONDS
        peak_job_commit = 0
        peak_active = 0
        write_high = 0
        stop_reason = None
        exit_code = None
        while True:
            elapsed = time.monotonic() - started
            info = EXTENDED_LIMIT()
            if kernel32.QueryInformationJobObject(
                    job, JOB_OBJECT_EXTENDED_LIMIT_INFORMATION, ctypes.byref(info), ctypes.sizeof(info), None):
                peak_job_commit = max(peak_job_commit, int(info.PeakJobMemoryUsed))
            accounting = read_job_accounting(job)
            if accounting is not None:
                peak_active = max(peak_active, int(accounting.Basic.ActiveProcesses))
                write_high = max(write_high, int(accounting.Io.WriteTransferCount))
            code = wintypes.DWORD()
            wincheck(bool(kernel32.GetExitCodeProcess(proc.hProcess, ctypes.byref(code))), "GetExitCodeProcess")
            if code.value != STILL_ACTIVE:
                exit_code = int(code.value)
                break
            if elapsed - last_sample >= SAMPLE_SECONDS:
                last_sample = elapsed
                output_now = max(0, dir_bytes(output_root) - output_baseline)
                output_high = max(output_high, output_now)
                disk_now = max(0, roots_bytes(roots) - disk_baseline)
                disk_high = max(disk_high, disk_now)
                if elapsed >= remaining:
                    stop_reason = "cumulative_elapsed_limit"
                elif output_high >= args.output_ceiling:
                    stop_reason = "cumulative_output_ceiling"
                elif disk_high >= args.disk_growth_limit:
                    stop_reason = "disk_growth_limit"
            if stop_reason is None and args.write_transfer_limit and write_high >= args.write_transfer_limit:
                stop_reason = "write_transfer_limit"
            if stop_reason:
                kernel32.TerminateJobObject(job, EXIT_STOPPED)
                kernel32.WaitForSingleObject(proc.hProcess, 10_000)
                exit_code = EXIT_STOPPED
                break
            time.sleep(POLL_SECONDS)
        wall = time.monotonic() - started

        final_accounting = read_job_accounting(job)
        if final_accounting is not None:
            write_high = max(write_high, int(final_accounting.Io.WriteTransferCount))
        output_after = max(0, dir_bytes(output_root) - output_baseline)
        output_high = max(output_high, output_after)
        disk_after = max(0, roots_bytes(roots) - disk_baseline)
        disk_high = max(disk_high, disk_after)
        if stop_reason is None and output_high >= args.output_ceiling:
            stop_reason = "output_ceiling_crossed_at_exit"
        return {
            "root_pid": int(proc.dwProcessId),
            "exit_code": exit_code,
            "stop_reason": stop_reason,
            "wall_seconds": wall,
            "output_bytes_after_cumulative": output_high,
            "output_high_water_bytes": output_high,
            "output_ceiling_crossed": output_high >= args.output_ceiling,
            "output_overshoot_bytes": max(0, output_high - args.output_ceiling),
            "retained_sample_seconds": SAMPLE_SECONDS,
            "disk_growth_after_bytes": disk_after,
            "disk_growth_high_water_bytes": disk_high,
            "write_transfer_bytes": write_high,
            "write_transfer_high_water_bytes": write_high,
            "write_transfer_limit_bytes": args.write_transfer_limit,
            "write_delete_exposure_bytes": max(0, write_high - output_high),
            "write_delete_exposure_note": (
                "job bytes written minus retained output growth; includes writes outside the output root, "
                "so it is an upper-bound indicator and not a measurement of deleted diagnostic output"),
            "job_peak_commit_bytes": peak_job_commit,
            "job_peak_active_process_count": peak_active,
            "job_limit_flags_readback": int(readback.BasicLimitInformation.LimitFlags),
            "job_commit_limit_readback_bytes": int(readback.JobMemoryLimit),
        }
    finally:
        if proc.hProcess:
            code = wintypes.DWORD()
            if kernel32.GetExitCodeProcess(proc.hProcess, ctypes.byref(code)) and code.value == STILL_ACTIVE:
                kernel32.TerminateJobObject(job, 125)
                kernel32.WaitForSingleObject(proc.hProcess, 10_000)
            kernel32.CloseHandle(proc.hProcess)
        kernel32.CloseHandle(job)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="ATLAS-I aggregate-accounting supervisor (v2)")
    parser.add_argument("--ledger", required=True)
    parser.add_argument("--output-root", required=True,
                        help="campaign-wide diagnostic output root; fixed by the ledger header on first use")
    parser.add_argument("--accounting-root", action="append", default=[],
                        help="additional root included in retained-growth accounting; nested roots are refused")
    parser.add_argument("--expect-sha256", action="append", default=[],
                        help="PATH=HEX64 binding checked before launch; repeatable")
    parser.add_argument("--output-ceiling", type=int, default=DEFAULT_OUTPUT_CEILING,
                        help="retained output ceiling; a SAMPLED safeguard, see module docstring")
    parser.add_argument("--commit-limit", type=int, default=DEFAULT_COMMIT_LIMIT)
    parser.add_argument("--disk-growth-limit", type=int, default=DEFAULT_DISK_GROWTH_LIMIT)
    parser.add_argument("--cumulative-seconds", type=int, default=DEFAULT_CUMULATIVE_SECONDS)
    parser.add_argument("--write-transfer-limit", type=int, default=0,
                        help="per-invocation job write-transfer limit in bytes; 0 disables it")
    parser.add_argument("command", nargs=argparse.REMAINDER)
    return parser


def run(args) -> int:
    command = args.command[1:] if args.command and args.command[0] == "--" else args.command
    if not command:
        raise SystemExit("provide a child command after --")
    ledger_path = canonical_root(args.ledger)
    output_root = canonical_root(args.output_root)
    try:
        roots = canonicalize_roots(output_root, args.accounting_root, ledger_path)
    except RefusedError as refusal:
        print(f"REFUSED: {refusal.reason}", file=sys.stderr)
        return refusal.exit_code

    ledger_path.parent.mkdir(parents=True, exist_ok=True)
    lock_path = Path(str(ledger_path) + ".lock")
    try:
        lock_fd = os.open(str(lock_path), os.O_CREAT | os.O_EXCL | os.O_WRONLY)
    except FileExistsError:
        print(f"REFUSED: ledger lock {lock_path} exists. Another supervisor may be live. Confirm none is running "
              "before removing it; a live invocation would otherwise be reconciled as crashed.", file=sys.stderr)
        return EXIT_BINDING_REFUSED
    os.write(lock_fd, f"pid={os.getpid()} utc={utc_now()}\n".encode("utf-8"))
    os.close(lock_fd)
    try:
        return run_locked(args, command, ledger_path, output_root, roots)
    finally:
        try:
            os.remove(lock_path)
        except OSError:
            pass


def run_locked(args, command, ledger_path: Path, output_root: Path, roots: list[Path]) -> int:
    try:
        header, rows = load_ledger(ledger_path)
    except LedgerRefusal as refusal:
        print(f"REFUSED: {refusal}", file=sys.stderr)
        return EXIT_BINDING_REFUSED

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
            "accounting_roots": [str(p) for p in roots],
            "disk_baseline_bytes": roots_bytes(roots),
            "created_utc": utc_now(),
        }
        append_row(ledger_path, header)
        rows = [header]
    else:
        if header["output_root"].lower() != str(output_root).lower():
            print(f"REFUSED: output root {output_root} differs from ledger header {header['output_root']}",
                  file=sys.stderr)
            return EXIT_BINDING_REFUSED
        if [s.lower() for s in header["accounting_roots"]] != [str(p).lower() for p in roots]:
            print("REFUSED: accounting roots differ from ledger header", file=sys.stderr)
            return EXIT_BINDING_REFUSED

    # Crash recovery: charge any invocation that was started but never completed, before admission.
    reconciled = reconcile_incomplete(ledger_path, rows, header, output_root, roots)
    if reconciled:
        rows.extend(reconciled)
        print(f"reconciled {len(reconciled)} incomplete invocation(s) from an earlier run", file=sys.stderr)

    invocations = invocations_of(rows)
    seen_indices = [int(r["invocation_index"]) for r in rows
                    if r.get("record_type") in ("invocation", "invocation_start")]
    state = campaign_state(header, invocations, output_root, roots)
    base_row = {
        "record_type": "invocation",
        "schema": LEDGER_SCHEMA,
        "supervisor_version": SUPERVISOR_VERSION,
        "supervisor_sha256": SUPERVISOR_SHA256,
        "invocation_index": (max(seen_indices) if seen_indices else 0) + 1,
        "command": command,
        "output_root": str(output_root),
        "output_ceiling_bytes": args.output_ceiling,
        "disk_growth_limit_bytes": args.disk_growth_limit,
        "commit_limit_bytes": args.commit_limit,
        "cumulative_seconds_limit": args.cumulative_seconds,
        "write_transfer_limit_bytes": args.write_transfer_limit,
        "output_bytes_before_cumulative": state["output_bytes_cumulative"],
        "disk_growth_before_cumulative_bytes": state["disk_growth_cumulative"],
        "cumulative_seconds_before": state["cumulative_seconds"],
        "write_transfer_known_before_cumulative": state["write_transfer_known_cumulative"],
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

    # Persist the start receipt BEFORE any child exists. If this append fails, nothing is launched.
    start_row = dict(base_row, record_type="invocation_start", binding_checks=checks)
    append_row(ledger_path, start_row)

    progress: dict = {"launched": False, "root_pid": None, "monotonic_start": None}
    try:
        measured = launch_and_supervise(command, output_root, roots, header, state, args, progress)
        row = dict(base_row, **measured, refused=False, child_launched=True,
                   cumulative_seconds_after=state["cumulative_seconds"] + measured["wall_seconds"],
                   binding_checks=checks, utc_end=utc_now(), reconciled=False)
        append_row(ledger_path, row)
        print(json.dumps(row, indent=2))
        return int(measured["exit_code"])
    except Exception as exc:  # supervisor fault: charge what can be bounded, record the fault
        if progress["monotonic_start"] is not None:
            wall = time.monotonic() - progress["monotonic_start"]
        else:
            wall = 0.0
        row = dict(base_row, record_type="invocation", child_launched=bool(progress["launched"]),
                   refused=False, exit_code=EXIT_SUPERVISOR_ERROR,
                   stop_reason=f"supervisor_error: {type(exc).__name__}: {exc}",
                   wall_seconds=wall, root_pid=progress["root_pid"],
                   output_high_water_bytes=max(dir_bytes(output_root) - int(header["output_baseline_bytes"]),
                                               state["output_bytes_cumulative"]),
                   disk_growth_high_water_bytes=max(
                       max(0, roots_bytes(roots) - int(header["disk_baseline_bytes"])),
                       state["disk_growth_cumulative"]),
                   write_transfer_bytes=None, cumulative_seconds_after=state["cumulative_seconds"] + wall,
                   binding_checks=checks, utc_end=utc_now(), reconciled=False)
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
