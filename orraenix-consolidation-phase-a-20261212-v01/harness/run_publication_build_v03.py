import argparse
import ctypes
import hashlib
import json
import os
import subprocess
import threading
import time
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(r"D:\orraenix-consolidation-phase-a-20261212-v01")
BASE_STORE = ROOT / "copy/LocalAppData/KammiHybridRuntime/fob01-operational"
BUILDER = ROOT / "target/release/kammi-hybrid-runtime.exe"
BASE_GENERATION = "live-20261212T200455489Z"


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


class MemoryCounters(ctypes.Structure):
    _fields_ = [("cb", ctypes.c_ulong), ("PageFaultCount", ctypes.c_ulong)] + [
        (name, ctypes.c_size_t) for name in (
            "PeakWorkingSetSize", "WorkingSetSize", "QuotaPeakPagedPoolUsage",
            "QuotaPagedPoolUsage", "QuotaPeakNonPagedPoolUsage", "QuotaNonPagedPoolUsage",
            "PagefileUsage", "PeakPagefileUsage", "PrivateUsage")
    ]


class IoCounters(ctypes.Structure):
    _fields_ = [(name, ctypes.c_ulonglong) for name in (
        "ReadOperationCount", "WriteOperationCount", "OtherOperationCount",
        "ReadTransferCount", "WriteTransferCount", "OtherTransferCount")]


class FileTime(ctypes.Structure):
    _fields_ = [("low", ctypes.c_ulong), ("high", ctypes.c_ulong)]


class JobBasicLimitInformation(ctypes.Structure):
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


class JobIoCounters(ctypes.Structure):
    _fields_ = [(name, ctypes.c_ulonglong) for name in (
        "ReadOperationCount", "WriteOperationCount", "OtherOperationCount",
        "ReadTransferCount", "WriteTransferCount", "OtherTransferCount")]


class JobExtendedLimitInformation(ctypes.Structure):
    _fields_ = [
        ("BasicLimitInformation", JobBasicLimitInformation),
        ("IoInfo", JobIoCounters),
        ("ProcessMemoryLimit", ctypes.c_size_t),
        ("JobMemoryLimit", ctypes.c_size_t),
        ("PeakProcessMemoryUsed", ctypes.c_size_t),
        ("PeakJobMemoryUsed", ctypes.c_size_t),
    ]


def assign_memory_job(process, limit_bytes):
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateJobObjectW.restype = ctypes.c_void_p
    kernel.CreateJobObjectW.argtypes = [ctypes.c_void_p, ctypes.c_wchar_p]
    kernel.SetInformationJobObject.restype = ctypes.c_bool
    kernel.SetInformationJobObject.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p, ctypes.c_ulong]
    kernel.AssignProcessToJobObject.restype = ctypes.c_bool
    kernel.AssignProcessToJobObject.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    kernel.CloseHandle.argtypes = [ctypes.c_void_p]
    job = kernel.CreateJobObjectW(None, None)
    if not job:
        raise OSError(ctypes.get_last_error(), "CreateJobObjectW failed")
    info = JobExtendedLimitInformation()
    info.BasicLimitInformation.LimitFlags = 0x00000200 | 0x00002000  # JOB_MEMORY_LIMIT | KILL_ON_JOB_CLOSE
    info.JobMemoryLimit = limit_bytes
    if not kernel.SetInformationJobObject(job, 9, ctypes.byref(info), ctypes.sizeof(info)):
        error = ctypes.get_last_error()
        kernel.CloseHandle(job)
        raise OSError(error, "SetInformationJobObject failed")
    if not kernel.AssignProcessToJobObject(job, ctypes.c_void_p(int(process._handle))):
        error = ctypes.get_last_error()
        kernel.CloseHandle(job)
        raise OSError(error, "AssignProcessToJobObject failed")
    return kernel, job


def filetime_value(value):
    return (int(value.high) << 32) | int(value.low)


def sample_process(pid, stop, data):
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    kernel.OpenProcess.restype = ctypes.c_void_p
    kernel.OpenProcess.argtypes = [ctypes.c_ulong, ctypes.c_bool, ctypes.c_ulong]
    kernel.CloseHandle.argtypes = [ctypes.c_void_p]
    psapi.GetProcessMemoryInfo.restype = ctypes.c_bool
    psapi.GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(MemoryCounters), ctypes.c_ulong]
    handle = kernel.OpenProcess(0x0400, False, pid)
    if not handle:
        data["sampling_error"] = "OpenProcess failed"
        return
    try:
        counters = MemoryCounters()
        counters.cb = ctypes.sizeof(counters)
        while not stop.is_set():
            if psapi.GetProcessMemoryInfo(handle, ctypes.byref(counters), counters.cb):
                data["private_bytes_peak_sampled"] = max(data.get("private_bytes_peak_sampled", 0), int(counters.PrivateUsage))
                data["working_set_peak_sampled"] = max(data.get("working_set_peak_sampled", 0), int(counters.WorkingSetSize))
                data["os_peak_working_set_bytes"] = int(counters.PeakWorkingSetSize)
            time.sleep(0.1)
        data["os_peak_working_set_bytes"] = max(data.get("os_peak_working_set_bytes", 0), int(counters.PeakWorkingSetSize))
        io = IoCounters()
        kernel.GetProcessIoCounters.restype = ctypes.c_bool
        kernel.GetProcessIoCounters.argtypes = [ctypes.c_void_p, ctypes.POINTER(IoCounters)]
        if kernel.GetProcessIoCounters(handle, ctypes.byref(io)):
            data["logical_read_bytes"] = int(io.ReadTransferCount)
            data["logical_write_bytes"] = int(io.WriteTransferCount)
            data["read_operations"] = int(io.ReadOperationCount)
            data["write_operations"] = int(io.WriteOperationCount)
        created, exited, kernel_time, user_time = FileTime(), FileTime(), FileTime(), FileTime()
        kernel.GetProcessTimes.restype = ctypes.c_bool
        kernel.GetProcessTimes.argtypes = [ctypes.c_void_p, ctypes.POINTER(FileTime), ctypes.POINTER(FileTime), ctypes.POINTER(FileTime), ctypes.POINTER(FileTime)]
        if kernel.GetProcessTimes(handle, ctypes.byref(created), ctypes.byref(exited), ctypes.byref(kernel_time), ctypes.byref(user_time)):
            data["cpu_kernel_ms"] = filetime_value(kernel_time) / 10000
            data["cpu_user_ms"] = filetime_value(user_time) / 10000
    finally:
        kernel.CloseHandle(handle)


def extract_builder_payload(stdout, expected_generation):
    text = stdout.decode("utf-8-sig", errors="replace")
    decoder = json.JSONDecoder()
    for index, char in enumerate(text):
        if char != "{":
            continue
        try:
            value, _ = decoder.raw_decode(text, index)
        except json.JSONDecodeError:
            continue
        if isinstance(value, dict) and value.get("generation_id") == expected_generation and value.get("status") == "OPS_GENERATION_PUBLISHED":
            return value
    return None


parser = argparse.ArgumentParser()
parser.add_argument("--case", required=True)
parser.add_argument("--generation", required=True)
parser.add_argument("--expected-spans", type=int, required=True)
args = parser.parse_args()
case_root = ROOT / "publication" / args.case
local_data = case_root / "LocalAppData"
store = local_data / "KammiHybridRuntime/fob01-operational"
base_pointer_hash = sha256(BASE_STORE / "CURRENT.json")
base_manifest_path = BASE_STORE / "generations" / BASE_GENERATION / "manifest.json"
base_manifest_hash = sha256(base_manifest_path)
base_manifest = json.loads(base_manifest_path.read_text(encoding="utf-8"))
base_span_count = int(base_manifest["span_count"])
env = os.environ.copy()
env["LOCALAPPDATA"] = str(local_data)
stop = threading.Event()
metrics = {}
start = time.perf_counter()
p = subprocess.Popen([str(BUILDER), "publish-ops-generation", args.generation], env=env,
                     stdout=subprocess.PIPE, stderr=subprocess.PIPE, creationflags=subprocess.CREATE_NO_WINDOW)
job_limit_bytes = 16 * 1024 * 1024 * 1024
try:
    job_kernel, job_handle = assign_memory_job(p, job_limit_bytes)
except Exception:
    if p.poll() is None:
        p.terminate()
        p.wait(timeout=10)
    raise
thread = threading.Thread(target=sample_process, args=(p.pid, stop, metrics), daemon=True)
thread.start()
stdout, stderr = p.communicate()
wall_ms = (time.perf_counter() - start) * 1000
stop.set()
thread.join(timeout=3)
job_kernel.CloseHandle(job_handle)
payload = extract_builder_payload(stdout, args.generation) if p.returncode == 0 else None
generation_dir = store / "generations" / args.generation
files = []
if generation_dir.is_dir():
    for path in sorted(generation_dir.iterdir()):
        if path.is_file():
            files.append({"name": path.name, "bytes": path.stat().st_size, "sha256": sha256(path)})
pointer_path = store / "CURRENT.json"
pointer = json.loads(pointer_path.read_text(encoding="utf-8")) if pointer_path.is_file() else {}
manifest_path = generation_dir / "manifest.json"
manifest = json.loads(manifest_path.read_text(encoding="utf-8")) if manifest_path.is_file() else {}
manifest_hash = sha256(manifest_path) if manifest_path.is_file() else None
source_unchanged = base_pointer_hash == sha256(BASE_STORE / "CURRENT.json") and base_manifest_hash == sha256(base_manifest_path)
span_delta = int(manifest.get("span_count", 0)) - base_span_count
receipt = {
    "schema": "orraenix-consolidation/publication-build-v2",
    "captured_utc": datetime.now(timezone.utc).isoformat(),
    "case": args.case,
    "requested_generation": args.generation,
    "requested_new_spans": args.expected_spans,
    "builder": {"path": str(BUILDER), "sha256": sha256(BUILDER), "exit_code": p.returncode,
                "stdout_sha256": hashlib.sha256(stdout).hexdigest(), "stdout_bytes": len(stdout),
                "stderr_sha256": hashlib.sha256(stderr).hexdigest(), "stderr_empty": not bool(stderr.strip())},
    "resource_containment": {"mechanism": "Windows Job Object", "assigned": True,
                             "hard_job_commit_limit_bytes": job_limit_bytes,
                             "kill_on_job_close": True,
                             "assignment_boundary": "immediately after process creation; before corpus scan/build stages"},
    "wall_ms": round(wall_ms, 3),
    "process_resource_counters": metrics,
    "population": {"base_generation": BASE_GENERATION, "base_span_count": base_span_count,
                   "new_generation": args.generation, "observed_span_count": manifest.get("span_count"),
                   "observed_new_span_delta": span_delta, "expected_new_spans": args.expected_spans,
                   "span_count_exact": span_delta == args.expected_spans},
    "generation": {"current_pointer_generation": pointer.get("generation_id"),
                   "pointer_manifest_sha256": pointer.get("manifest_sha256"),
                   "observed_manifest_sha256": manifest_hash,
                   "manifest_digest_matches_pointer": pointer.get("manifest_sha256") == manifest_hash,
                   "corpus_snapshot_sha256": manifest.get("corpus_snapshot_sha256"),
                   "document_count": manifest.get("document_count"), "section_count": manifest.get("section_count"),
                   "span_count": manifest.get("span_count"), "embed_lifecycle": manifest.get("embed_lifecycle"),
                   "derived_metrics": manifest.get("derived_metrics"),
                   "logical_file_bytes_including_manifest": sum(item["bytes"] for item in files),
                   "files": files},
    "base_isolation_check": {"base_current_pointer_sha256": base_pointer_hash,
                              "base_manifest_sha256": base_manifest_hash, "source_unchanged": source_unchanged},
    "builder_payload_present": payload is not None,
    "builder_payload_summary": ({key: payload.get(key) for key in (
        "status", "generation_id", "document_count", "section_count", "span_count", "corpus_snapshot_sha256", "manifest_sha256")}
        if payload else None),
    "qualification": "PASS" if p.returncode == 0 and source_unchanged and span_delta == args.expected_spans and pointer.get("generation_id") == args.generation and pointer.get("manifest_sha256") == manifest_hash else "PARTIAL",
    "limitations": ["Logical process I/O counters are not physical disk I/O.",
                    "The copied base store pointer is checked independently; each case copy advances its own CURRENT pointer."]
}
receipt_path = ROOT / "receipts" / f"PUB-V02-{args.generation}.json"
receipt_path.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"receipt": str(receipt_path), "qualification": receipt["qualification"],
                  "wall_ms": receipt["wall_ms"], "span_delta": span_delta,
                  "generation_bytes": receipt["generation"]["logical_file_bytes_including_manifest"],
                  "private_peak": metrics.get("private_bytes_peak_sampled"),
                  "stdout_payload_present": payload is not None}, indent=2))
