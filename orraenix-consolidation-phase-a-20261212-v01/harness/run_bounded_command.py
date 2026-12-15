import ctypes
import hashlib
import json
import os
import subprocess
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


def check(ok, name):
    if not ok:
        raise OSError(ctypes.get_last_error(), f"{name} failed")


def main():
    if len(sys.argv) < 2:
        raise SystemExit("usage: run_bounded_command.py PROGRAM [ARG ...]")
    root = Path(__file__).resolve().parents[1]
    receipt_dir = root / "receipts"
    receipt_dir.mkdir(parents=True, exist_ok=True)
    run_id = os.environ.get("BOUND_RUN_ID", "V01")
    task_name = os.environ.get("BOUND_TASK_NAME", "WILD02-AUDIT-BUILD")
    log_path = receipt_dir / f"{task_name}-{run_id}.log"
    receipt_path = receipt_dir / f"{task_name}-{run_id}.json"
    cap = 16 * 1024**3
    output_cap = 2 * 1024**3
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateJobObjectW.restype = ctypes.c_void_p
    kernel.CreateJobObjectW.argtypes = [ctypes.c_void_p, ctypes.c_wchar_p]
    kernel.SetInformationJobObject.restype = ctypes.c_bool
    kernel.SetInformationJobObject.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p, ctypes.c_ulong]
    kernel.AssignProcessToJobObject.restype = ctypes.c_bool
    kernel.AssignProcessToJobObject.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    kernel.QueryInformationJobObject.restype = ctypes.c_bool
    kernel.QueryInformationJobObject.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p, ctypes.c_ulong, ctypes.c_void_p]
    kernel.CloseHandle.argtypes = [ctypes.c_void_p]

    job = kernel.CreateJobObjectW(None, None)
    if not job:
        check(False, "CreateJobObjectW")
    info = ExtendedLimit()
    info.BasicLimitInformation.LimitFlags = 0x00000200 | 0x00002000
    info.JobMemoryLimit = cap
    try:
        check(kernel.SetInformationJobObject(job, 9, ctypes.byref(info), ctypes.sizeof(info)), "SetInformationJobObject")
        started = datetime.now(timezone.utc).isoformat()
        start_clock = time.perf_counter()
        env = os.environ.copy()
        env["CARGO_BUILD_JOBS"] = "1"
        process = subprocess.Popen(
            sys.argv[1:], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace",
            bufsize=1, env=env, creationflags=subprocess.CREATE_NO_WINDOW,
        )
        try:
            check(kernel.AssignProcessToJobObject(job, ctypes.c_void_p(int(process._handle))), "AssignProcessToJobObject")
        except Exception:
            process.terminate()
            process.wait(timeout=15)
            raise
        captured = 0
        exceeded_output = False
        with log_path.open("w", encoding="utf-8", newline="") as log:
            for line in process.stdout:
                encoded = line.encode("utf-8", errors="replace")
                captured += len(encoded)
                if captured > output_cap:
                    exceeded_output = True
                    process.terminate()
                    break
                log.write(line)
                log.flush()
            code = process.wait()
        elapsed = time.perf_counter() - start_clock
        final = ExtendedLimit()
        check(kernel.QueryInformationJobObject(job, 9, ctypes.byref(final), ctypes.sizeof(final), None), "QueryInformationJobObject")
        digest = hashlib.sha256(log_path.read_bytes()).hexdigest()
        receipt = {
            "status": "OUTPUT_LIMIT" if exceeded_output else ("PASS" if code == 0 else "FAIL"),
            "argv": sys.argv[1:],
            "runner_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
            "started_at_utc": started,
            "duration_seconds": elapsed,
            "exit_code": code,
            "job_object_hard_commit_cap_bytes": int(final.JobMemoryLimit),
            "job_object_peak_commit_bytes": int(final.PeakJobMemoryUsed),
            "diagnostic_output_cap_bytes": output_cap,
            "diagnostic_output_bytes": log_path.stat().st_size,
            "diagnostic_output_sha256": digest,
            "diagnostic_log": str(log_path),
            "receipt_generated_at_utc": datetime.now(timezone.utc).isoformat(),
        }
        receipt_path.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(receipt, indent=2))
        return 0 if code == 0 and not exceeded_output else 1
    finally:
        kernel.CloseHandle(job)


if __name__ == "__main__":
    raise SystemExit(main())
