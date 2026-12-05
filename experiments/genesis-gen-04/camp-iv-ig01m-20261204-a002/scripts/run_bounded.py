"""Fail-closed Windows Job Object runner for IG-01M a002 supervised commands."""

from __future__ import annotations

import argparse
import ctypes
import hashlib
import json
import os
import pathlib
import re
import subprocess
import sys
import time
from datetime import datetime, timezone


ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-ig01m-20261204-a002")
READY = ROOT / "IG01M-A002-BOUNDED-STORAGE-READY.json"
OUTPUT = pathlib.Path("J:/output")
SCRATCH = pathlib.Path("I:/")
TARGET = pathlib.Path("I:/target")
TEMP = pathlib.Path("I:/temp")
LEDGER = OUTPUT / "supervised-ledger.jsonl"
JOB_LIMIT = 4 * 1024**3
TEMP_DISK_LIMIT = 8 * 1024**3
DIAGNOSTIC_LIMIT = 1024**3
MAX_SECONDS = 5400
MAX_CHECKS = 24
MAX_RELEASE = 8
MAX_SYNTHETIC = 256
MAX_FIXTURES = 64
ULONG_PTR = ctypes.c_size_t
SIZE_T = ctypes.c_size_t
LARGE_INTEGER = ctypes.c_longlong


class BasicLimit(ctypes.Structure):
    _fields_ = [
        ("PerProcessUserTimeLimit", LARGE_INTEGER),
        ("PerJobUserTimeLimit", LARGE_INTEGER),
        ("LimitFlags", ctypes.c_uint32),
        ("MinimumWorkingSetSize", SIZE_T),
        ("MaximumWorkingSetSize", SIZE_T),
        ("ActiveProcessLimit", ctypes.c_uint32),
        ("Affinity", ULONG_PTR),
        ("PriorityClass", ctypes.c_uint32),
        ("SchedulingClass", ctypes.c_uint32),
    ]


class IoCounters(ctypes.Structure):
    _fields_ = [(name, LARGE_INTEGER) for name in (
        "ReadOperationCount", "WriteOperationCount", "OtherOperationCount",
        "ReadTransferCount", "WriteTransferCount", "OtherTransferCount",
    )]


class ExtendedLimit(ctypes.Structure):
    _fields_ = [
        ("BasicLimitInformation", BasicLimit),
        ("IoInfo", IoCounters),
        ("ProcessMemoryLimit", SIZE_T),
        ("JobMemoryLimit", SIZE_T),
        ("PeakProcessMemoryUsed", SIZE_T),
        ("PeakJobMemoryUsed", SIZE_T),
    ]


class ProcessMemoryCountersEx(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.c_uint32), ("PageFaultCount", ctypes.c_uint32),
        ("PeakWorkingSetSize", SIZE_T), ("WorkingSetSize", SIZE_T),
        ("QuotaPeakPagedPoolUsage", SIZE_T), ("QuotaPagedPoolUsage", SIZE_T),
        ("QuotaPeakNonPagedPoolUsage", SIZE_T), ("QuotaNonPagedPoolUsage", SIZE_T),
        ("PagefileUsage", SIZE_T), ("PeakPagefileUsage", SIZE_T),
        ("PrivateUsage", SIZE_T),
    ]


def sha256_file(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def tree_bytes(path: pathlib.Path) -> int:
    if not path.exists():
        return 0
    total = 0
    for item in path.rglob("*"):
        if item.is_file():
            try:
                total += item.stat().st_size
            except OSError:
                pass
    return total


def volume_bytes(root: pathlib.Path) -> tuple[int, int]:
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.GetDiskFreeSpaceExW.argtypes = [ctypes.c_wchar_p, ctypes.POINTER(ctypes.c_ulonglong), ctypes.POINTER(ctypes.c_ulonglong), ctypes.POINTER(ctypes.c_ulonglong)]
    kernel.GetDiskFreeSpaceExW.restype = ctypes.c_int
    free = ctypes.c_ulonglong()
    total = ctypes.c_ulonglong()
    available = ctypes.c_ulonglong()
    ok = kernel.GetDiskFreeSpaceExW(
        ctypes.c_wchar_p(str(root)), ctypes.byref(available), ctypes.byref(total), ctypes.byref(free)
    )
    if not ok:
        raise ctypes.WinError(ctypes.get_last_error())
    return int(total.value), int(free.value)


def volume_label(root: str) -> str:
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.GetVolumeInformationW.argtypes = [ctypes.c_wchar_p, ctypes.c_wchar_p, ctypes.c_uint32, ctypes.POINTER(ctypes.c_uint32), ctypes.POINTER(ctypes.c_uint32), ctypes.POINTER(ctypes.c_uint32), ctypes.c_wchar_p, ctypes.c_uint32]
    kernel.GetVolumeInformationW.restype = ctypes.c_int
    label = ctypes.create_unicode_buffer(261)
    fs_name = ctypes.create_unicode_buffer(261)
    serial = ctypes.c_uint32()
    max_component = ctypes.c_uint32()
    flags = ctypes.c_uint32()
    ok = kernel.GetVolumeInformationW(
        ctypes.c_wchar_p(root), label, len(label), ctypes.byref(serial),
        ctypes.byref(max_component), ctypes.byref(flags), fs_name, len(fs_name)
    )
    if not ok:
        raise ctypes.WinError(ctypes.get_last_error())
    return label.value


def ledger_rows() -> list[dict]:
    if not LEDGER.exists():
        return []
    rows = []
    with LEDGER.open("r", encoding="utf-8") as stream:
        for number, line in enumerate(stream, 1):
            try:
                rows.append(json.loads(line))
            except json.JSONDecodeError as error:
                raise RuntimeError(f"supervised ledger line {number} is invalid") from error
    return rows


def write_ledger(row: dict) -> None:
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with LEDGER.open("ab") as stream:
        payload = (json.dumps(row, sort_keys=True, separators=(",", ":")) + "\n").encode()
        stream.write(payload)
        stream.flush()
        os.fsync(stream.fileno())


def env_for_run() -> dict[str, str]:
    keep = ("SYSTEMROOT", "WINDIR", "PATH", "USERPROFILE", "HOMEDRIVE", "HOMEPATH", "APPDATA", "LOCALAPPDATA", "PROGRAMDATA")
    env = {key: os.environ[key] for key in keep if key in os.environ}
    env.update({
        "CARGO_HOME": r"I:\cargo-home",
        "CARGO_TARGET_DIR": r"I:\target",
        "CARGO_BUILD_JOBS": "1",
        "CARGO_INCREMENTAL": "0",
        "CARGO_NET_OFFLINE": "true",
        "RUSTUP_HOME": str(pathlib.Path(os.environ["USERPROFILE"]) / ".rustup"),
        "RUSTUP_SKIP_UPDATE_CHECK": "1",
        "TEMP": r"I:\temp",
        "TMP": r"I:\temp",
        "PYTHONDONTWRITEBYTECODE": "1",
    })
    return env


def output_bytes() -> int:
    return tree_bytes(OUTPUT)


def temp_bytes(ready: dict) -> int:
    vhdx = sum(pathlib.Path(row["vhd_path"]).stat().st_size for row in (ready["scratch"], ready["diagnostic_output"]))
    # The VHDX files account for I:/J: contents; do not add their virtual files twice.
    attempt_files = 0
    for item in ROOT.rglob("*"):
        if not item.is_file() or item.suffix.casefold() == ".vhdx":
            continue
        try:
            attempt_files += item.stat().st_size
        except OSError:
            continue
    return vhdx + attempt_files


def process_private_bytes(handle) -> tuple[int, int]:
    counters = ProcessMemoryCountersEx()
    counters.cb = ctypes.sizeof(counters)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    psapi.GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(ProcessMemoryCountersEx), ctypes.c_uint32]
    psapi.GetProcessMemoryInfo.restype = ctypes.c_int
    ok = psapi.GetProcessMemoryInfo(handle, ctypes.byref(counters), counters.cb)
    if not ok:
        return 0, 0
    return int(counters.PrivateUsage), int(counters.WorkingSetSize)


def parse_test_count(path: pathlib.Path) -> int:
    count = 0
    with path.open("r", encoding="utf-8", errors="replace") as stream:
        for line in stream:
            match = re.search(r"running\s+(\d+)\s+tests?\b", line)
            if match:
                count += int(match.group(1))
    return count


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--run-id", required=True)
    parser.add_argument("--launch-kind", choices=("check", "test", "release", "golden", "control", "development", "other"), required=True)
    parser.add_argument("--control-invocations", type=int, default=0)
    parser.add_argument("--fixture-count", type=int, default=0)
    parser.add_argument("--development-queries", type=int, default=0)
    parser.add_argument("--development-constructions", type=int, default=0)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if os.name != "nt":
        raise RuntimeError("a002 supervised execution is Windows-only")
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._-]{0,100}", args.run_id):
        raise RuntimeError("run-id is not a safe receipt filename")
    command = args.command
    if command and command[0] == "--":
        command = command[1:]
    if not command:
        raise RuntimeError("a supervised command is required after --")
    if not READY.is_file():
        raise RuntimeError("a002 bounded-storage ready receipt is absent")
    ready = json.loads(READY.read_text(encoding="utf-8"))
    if ready.get("status") != "ready" or ready.get("attempt_id") != "genesis-camp-iv-ig01m-20261204-a002":
        raise RuntimeError("a002 bounded-storage receipt identity/status mismatch")
    if volume_label("I:\\") != "IG01M_A002_SCRATCH" or volume_label("J:\\") != "IG01M_A002_OUTPUT":
        raise RuntimeError("I:/J: volume labels do not match the a002 ready receipt")
    scratch_total, scratch_free = volume_bytes(SCRATCH)
    output_total, output_free = volume_bytes(OUTPUT)
    if scratch_total > 6 * 1024**3 or output_total > int(0.75 * 1024**3):
        raise RuntimeError("a002 scratch/output volume exceeded its configured capacity")
    OUTPUT.mkdir(parents=True, exist_ok=True)
    rows = ledger_rows()
    if any(row.get("run_id") == args.run_id for row in rows):
        raise RuntimeError("run-id already exists; append-only receipt key collision")
    launches = len(rows)
    checks = sum(row.get("launch_kind") in ("check", "test", "golden", "control") for row in rows)
    releases = sum(row.get("launch_kind") == "release" for row in rows)
    synthetic = sum(int(row.get("synthetic_invocations", 0)) for row in rows)
    fixtures = sum(int(row.get("fixture_count", 0)) for row in rows)
    development_queries = sum(int(row.get("development_queries", 0)) for row in rows)
    development_constructions = sum(int(row.get("development_constructions", 0)) for row in rows)
    elapsed_total = sum(float(row.get("elapsed_seconds", 0.0)) for row in rows)
    if args.launch_kind in ("check", "test", "golden", "control") and checks >= MAX_CHECKS:
        raise RuntimeError("24 check/test/verifier launch allowance exhausted")
    if args.launch_kind == "release" and releases >= MAX_RELEASE:
        raise RuntimeError("8 release-build allowance exhausted")
    if synthetic + args.control_invocations > MAX_SYNTHETIC or fixtures + args.fixture_count > MAX_FIXTURES:
        raise RuntimeError("synthetic/control invocation or fixture allowance would be exceeded")
    if development_queries + args.development_queries > 36 or development_constructions + args.development_constructions > 5:
        raise RuntimeError("developmental workload allowance would be exceeded")
    if launches >= 64 or elapsed_total >= MAX_SECONDS:
        raise RuntimeError("execution launch/time allowance exhausted")
    if output_bytes() >= DIAGNOSTIC_LIMIT or temp_bytes(ready) >= TEMP_DISK_LIMIT:
        raise RuntimeError("existing a002 data has reached a hard storage ceiling")

    stdout_path = OUTPUT / "logs" / f"{args.run_id}.stdout.log"
    stderr_path = OUTPUT / "logs" / f"{args.run_id}.stderr.log"
    receipt_path = OUTPUT / "receipts" / f"{args.run_id}.json"
    if any(path.exists() for path in (stdout_path, stderr_path, receipt_path)):
        raise RuntimeError("output path already exists; refusing overwrite")
    stdout_path.parent.mkdir(parents=True, exist_ok=True)
    receipt_path.parent.mkdir(parents=True, exist_ok=True)
    remaining = MAX_SECONDS - elapsed_total
    env = env_for_run()
    start_utc = datetime.now(timezone.utc).isoformat()
    started = time.monotonic()
    samples: list[dict] = []
    job = None
    process = None
    return_code = None
    status = "failed_to_launch"
    win32 = ctypes.WinDLL("kernel32", use_last_error=True)
    win32.CreateJobObjectW.argtypes = [ctypes.c_void_p, ctypes.c_wchar_p]
    win32.CreateJobObjectW.restype = ctypes.c_void_p
    win32.SetInformationJobObject.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p, ctypes.c_uint32]
    win32.SetInformationJobObject.restype = ctypes.c_int
    win32.QueryInformationJobObject.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p, ctypes.c_uint32, ctypes.POINTER(ctypes.c_uint32)]
    win32.QueryInformationJobObject.restype = ctypes.c_int
    win32.AssignProcessToJobObject.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    win32.AssignProcessToJobObject.restype = ctypes.c_int
    win32.TerminateJobObject.argtypes = [ctypes.c_void_p, ctypes.c_uint32]
    win32.TerminateJobObject.restype = ctypes.c_int
    win32.CloseHandle.argtypes = [ctypes.c_void_p]
    win32.CloseHandle.restype = ctypes.c_int
    ntdll = ctypes.WinDLL("ntdll")
    ntdll.NtResumeProcess.argtypes = [ctypes.c_void_p]
    ntdll.NtResumeProcess.restype = ctypes.c_long
    job = win32.CreateJobObjectW(None, None)
    if not job:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        limits = ExtendedLimit()
        limits.BasicLimitInformation.LimitFlags = 0x00000200 | 0x00002000  # JOB_MEMORY | KILL_ON_JOB_CLOSE
        limits.JobMemoryLimit = JOB_LIMIT
        if not win32.SetInformationJobObject(job, 9, ctypes.byref(limits), ctypes.sizeof(limits)):
            raise ctypes.WinError(ctypes.get_last_error())
        check = ExtendedLimit()
        returned = ctypes.c_uint32()
        if not win32.QueryInformationJobObject(job, 9, ctypes.byref(check), ctypes.sizeof(check), ctypes.byref(returned)):
            raise ctypes.WinError(ctypes.get_last_error())
        if int(check.JobMemoryLimit) != JOB_LIMIT or (int(check.BasicLimitInformation.LimitFlags) & 0x2200) != 0x2200:
            raise RuntimeError("Job Object did not retain the requested 4 GiB kill-on-close boundary")
        with stdout_path.open("xb") as stdout, stderr_path.open("xb") as stderr:
            process = subprocess.Popen(
                command, cwd=str(ROOT / "diagnostic-source"), env=env,
                stdin=subprocess.DEVNULL, stdout=stdout, stderr=stderr,
                creationflags=0x00000004, close_fds=True,
            )
            if not win32.AssignProcessToJobObject(job, ctypes.c_void_p(int(process._handle))):
                process.terminate()
                process.wait(timeout=10)
                raise ctypes.WinError(ctypes.get_last_error())
            resume_status = ntdll.NtResumeProcess(ctypes.c_void_p(int(process._handle)))
            if resume_status < 0:
                process.terminate()
                process.wait(timeout=10)
                raise RuntimeError(f"NtResumeProcess failed with NTSTATUS 0x{resume_status & 0xFFFFFFFF:08x}")
            deadline = started + min(remaining, MAX_SECONDS)
            while process.poll() is None:
                private_bytes, working_set = process_private_bytes(process._handle)
                scratch_total_now, scratch_free_now = volume_bytes(SCRATCH)
                output_total_now, output_free_now = volume_bytes(OUTPUT)
                current_temp = temp_bytes(ready)
                current_output = output_bytes()
                samples.append({
                    "elapsed_seconds": round(time.monotonic() - started, 3),
                    "private_bytes": private_bytes, "working_set_bytes": working_set,
                    "scratch_free_bytes": scratch_free_now, "output_free_bytes": output_free_now,
                    "temporary_disk_bytes": current_temp, "diagnostic_output_bytes": current_output,
                })
                if current_temp > TEMP_DISK_LIMIT or current_output > DIAGNOSTIC_LIMIT:
                    win32.TerminateJobObject(job, 0xE001)
                    status = "storage_limit_terminated"
                    break
                if time.monotonic() >= deadline:
                    win32.TerminateJobObject(job, 0xE002)
                    status = "time_limit_terminated"
                    break
                time.sleep(0.5)
            try:
                return_code = process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                win32.TerminateJobObject(job, 0xE003)
                return_code = process.wait(timeout=10)
            if status not in ("storage_limit_terminated", "time_limit_terminated"):
                status = "succeeded" if return_code == 0 else "failed"
        final_limits = ExtendedLimit()
        if not win32.QueryInformationJobObject(job, 9, ctypes.byref(final_limits), ctypes.sizeof(final_limits), ctypes.byref(returned)):
            raise ctypes.WinError(ctypes.get_last_error())
    finally:
        win32.CloseHandle(job)

    elapsed = time.monotonic() - started
    stdout_hash = sha256_file(stdout_path)
    stderr_hash = sha256_file(stderr_path)
    test_count = parse_test_count(stdout_path) if args.launch_kind in ("test", "control") else 0
    observed_synthetic = max(args.control_invocations, test_count if args.launch_kind == "control" else 0)
    if synthetic + observed_synthetic > MAX_SYNTHETIC:
        status = "allowance_breach_after_run"
    scratch_final_total, scratch_final_free = volume_bytes(SCRATCH)
    output_final_total, output_final_free = volume_bytes(OUTPUT)
    receipt = {
        "schema": "genesis.ig01m.a002.supervised-command/v1", "attempt_id": "genesis-camp-iv-ig01m-20261204-a002",
        "run_id": args.run_id, "launch_index": launches + 1, "launch_kind": args.launch_kind,
        "started_utc": start_utc, "ended_utc": datetime.now(timezone.utc).isoformat(),
        "command": command, "status": status, "exit_code": return_code,
        "elapsed_seconds": round(elapsed, 3), "cumulative_elapsed_seconds": round(elapsed_total + elapsed, 3),
        "launch_allowance_used": launches + 1, "check_test_golden_control_launches_used": checks + int(args.launch_kind in ("check", "test", "golden", "control")),
        "release_builds_used": releases + int(args.launch_kind == "release"),
        "synthetic_invocations_observed": observed_synthetic, "synthetic_invocations_used": synthetic + observed_synthetic,
        "fixture_count": args.fixture_count, "developmental_queries": args.development_queries,
        "developmental_constructions": args.development_constructions,
        "job_memory_limit_bytes": JOB_LIMIT, "job_peak_memory_bytes": int(final_limits.PeakJobMemoryUsed),
        "process_peak_memory_bytes": int(final_limits.PeakProcessMemoryUsed),
        "job_limit_flags": int(final_limits.BasicLimitInformation.LimitFlags),
        "job_kill_on_close": bool(int(final_limits.BasicLimitInformation.LimitFlags) & 0x2000),
        "stdout_path": str(stdout_path), "stdout_bytes": stdout_path.stat().st_size, "stdout_sha256": stdout_hash,
        "stderr_path": str(stderr_path), "stderr_bytes": stderr_path.stat().st_size, "stderr_sha256": stderr_hash,
        "cargo_home": env["CARGO_HOME"], "cargo_target": env["CARGO_TARGET_DIR"], "cargo_offline": True,
        "scratch_capacity_bytes": scratch_total, "scratch_free_before_bytes": scratch_free,
        "scratch_free_after_bytes": scratch_final_free, "output_capacity_bytes": output_total,
        "output_free_before_bytes": output_free, "output_free_after_bytes": output_final_free,
        "temporary_disk_bytes_after": temp_bytes(ready), "temporary_disk_cap_bytes": TEMP_DISK_LIMIT,
        "diagnostic_output_bytes_after": output_bytes(), "diagnostic_output_cap_bytes": DIAGNOSTIC_LIMIT,
        "resource_samples": samples,
    }
    with receipt_path.open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(receipt, stream, ensure_ascii=False, indent=2)
        stream.write("\n")
        stream.flush()
        os.fsync(stream.fileno())
    write_ledger(receipt)
    print(json.dumps({key: value for key, value in receipt.items() if key != "resource_samples"}, indent=2))
    return 0 if status == "succeeded" else 1


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print(f"SUPERVISOR REFUSED OR FAILED: {error}", file=sys.stderr)
        raise SystemExit(2)
