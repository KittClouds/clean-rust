"""Shared CPU-only runtime, verified Windows 64-bit telemetry, CI stats & parent audit helpers for SBP-02R."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["OPENBLAS_NUM_THREADS"] = "2"
os.environ["NUMEXPR_NUM_THREADS"] = "2"

import ctypes
import ctypes.wintypes as wt
from dataclasses import asdict, dataclass
import datetime as _dt
import hashlib
import json
import pathlib
import time
from typing import Any

import numpy as np

ROOT_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-02r-robust-selective-change-v01")
SBP00_ROOT_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-00-selective-bounded-propagation-v01")
SBP01_ROOT_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-01-imperfect-coordinates-v01")
SBP02_ROOT_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-02-atlas-selective-change-v01")

RESOURCE_LEDGER_PATH = ROOT_DIR / "RESOURCE-LEDGER.jsonl"
EXPOSURE_LEDGER_PATH = ROOT_DIR / "EXPOSURE-LEDGER.jsonl"
ITERATIONS_LEDGER_PATH = ROOT_DIR / "DEVELOPMENT-ITERATIONS.jsonl"

BELOW_NORMAL_PRIORITY_CLASS = 0x00004000


class _PROCESS_MEMORY_COUNTERS_EX(ctypes.Structure):
    _fields_ = [
        ("cb", wt.DWORD),
        ("PageFaultCount", wt.DWORD),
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


class _MEMORYSTATUSEX(ctypes.Structure):
    _fields_ = [
        ("dwLength", wt.DWORD),
        ("dwMemoryLoad", wt.DWORD),
        ("ullTotalPhys", ctypes.c_ulonglong),
        ("ullAvailPhys", ctypes.c_ulonglong),
        ("ullTotalPageFile", ctypes.c_ulonglong),
        ("ullAvailPageFile", ctypes.c_ulonglong),
        ("ullTotalVirtual", ctypes.c_ulonglong),
        ("ullAvailVirtual", ctypes.c_ulonglong),
        ("ullAvailExtendedVirtual", ctypes.c_ulonglong),
    ]


@dataclass
class FullResourceFootprint:
    """Full algorithm-managed + shared resource footprint in bytes."""

    persistent_repr_bytes: int = 0
    param_bytes: int = 0
    address_vectors_bytes: int = 0
    address_table_bytes: int = 0
    provenance_collision_meta_bytes: int = 0
    cached_obs_bytes: int = 0
    temp_solver_alloc_bytes: int = 0
    optimizer_bytes: int = 0
    shared_codebook_bytes: int = 0

    @property
    def algorithm_managed_bytes(self) -> int:
        return (
            self.persistent_repr_bytes
            + self.param_bytes
            + self.address_vectors_bytes
            + self.address_table_bytes
            + self.provenance_collision_meta_bytes
            + self.cached_obs_bytes
            + self.optimizer_bytes
        )

    @property
    def total_with_shared_codebook_bytes(self) -> int:
        return self.algorithm_managed_bytes + self.shared_codebook_bytes

    @property
    def peak_bytes_including_temp(self) -> int:
        return self.total_with_shared_codebook_bytes + self.temp_solver_alloc_bytes

    def to_dict(self) -> dict[str, int]:
        d = asdict(self)
        d["algorithm_managed_bytes"] = self.algorithm_managed_bytes
        d["total_with_shared_codebook_bytes"] = self.total_with_shared_codebook_bytes
        d["peak_bytes_including_temp"] = self.peak_bytes_including_temp
        return d


def utc_now_iso() -> str:
    return _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _win32_handles() -> tuple[Any, Any, int] | None:
    if sys.platform != "win32":
        return None
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    kernel32.GetCurrentProcess.restype = wt.HANDLE
    kernel32.SetPriorityClass.argtypes = [wt.HANDLE, wt.DWORD]
    kernel32.SetPriorityClass.restype = wt.BOOL
    kernel32.GetPriorityClass.argtypes = [wt.HANDLE]
    kernel32.GetPriorityClass.restype = wt.DWORD
    psapi.GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(_PROCESS_MEMORY_COUNTERS_EX), wt.DWORD]
    psapi.GetProcessMemoryInfo.restype = wt.BOOL
    kernel32.GlobalMemoryStatusEx.argtypes = [ctypes.POINTER(_MEMORYSTATUSEX)]
    kernel32.GlobalMemoryStatusEx.restype = wt.BOOL
    return kernel32, psapi, kernel32.GetCurrentProcess()


def set_below_normal_priority() -> tuple[bool, str]:
    info = _win32_handles()
    if info is None:
        return False, "unavailable"
    kernel32, _, proc = info
    kernel32.SetPriorityClass(proc, BELOW_NORMAL_PRIORITY_CLASS)
    prio = int(kernel32.GetPriorityClass(proc))
    return prio == BELOW_NORMAL_PRIORITY_CLASS, hex(prio)


def get_process_rss_mib() -> dict[str, float] | None:
    info = _win32_handles()
    if info is None:
        return None
    _, psapi, proc = info
    pmc = _PROCESS_MEMORY_COUNTERS_EX()
    pmc.cb = ctypes.sizeof(_PROCESS_MEMORY_COUNTERS_EX)
    if psapi.GetProcessMemoryInfo(proc, ctypes.byref(pmc), pmc.cb):
        return {
            "working_set_mib": round(pmc.WorkingSetSize / (1024.0 * 1024.0), 3),
            "peak_working_set_mib": round(pmc.PeakWorkingSetSize / (1024.0 * 1024.0), 3),
        }
    return None


def get_host_free_ram_gib() -> float | None:
    info = _win32_handles()
    if info is None:
        return None
    kernel32, _, _ = info
    stat = _MEMORYSTATUSEX()
    stat.dwLength = ctypes.sizeof(_MEMORYSTATUSEX)
    if kernel32.GlobalMemoryStatusEx(ctypes.byref(stat)):
        return round(stat.ullAvailPhys / (1024.0**3), 3)
    return None


def configure_cpu_runtime(num_threads: int = 2, require_torch: bool = False) -> dict[str, Any]:
    assert os.environ.get("CUDA_VISIBLE_DEVICES") == "-1"
    prio_ok, prio_hex = set_below_normal_priority()
    assert prio_ok and prio_hex == "0x4000", f"Failed BELOW_NORMAL priority: {prio_ok} {prio_hex}"
    host_free = get_host_free_ram_gib()
    assert host_free is None or host_free >= 2.0, f"Host free RAM below 2 GiB safety floor: {host_free}"

    rss = get_process_rss_mib() or {}
    info: dict[str, Any] = {
        "python_version": sys.version.split()[0],
        "numpy_version": np.__version__,
        "float_dtype_reference": "float64",
        "cuda_visible_devices": os.environ.get("CUDA_VISIBLE_DEVICES"),
        "omp_num_threads": os.environ.get("OMP_NUM_THREADS"),
        "priority_below_normal": prio_ok,
        "priority_class_hex": prio_hex,
        "pid": os.getpid(),
        "rss_mib": rss.get("working_set_mib"),
        "peak_rss_mib": rss.get("peak_working_set_mib"),
        "host_free_ram_gib": host_free,
        "torch_imported": False,
        "cuda_available": False,
        "num_threads_cap": int(num_threads),
    }
    if require_torch:
        import torch

        assert not torch.cuda.is_available()
        assert torch.cuda.device_count() == 0
        torch.set_num_threads(num_threads)
        try:
            torch.set_num_interop_threads(1)
        except RuntimeError:
            pass
        info["torch_imported"] = True
        info["torch_version"] = torch.__version__
        info["cuda_available"] = bool(torch.cuda.is_available())
        info["torch_num_threads"] = int(torch.get_num_threads())
    return info


def append_jsonl(path: pathlib.Path, record: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(record, ensure_ascii=False) + "\n")


def log_resource(experiment: str, wall_seconds: float, extra: dict[str, Any] | None = None) -> None:
    rss = get_process_rss_mib() or {}
    rec: dict[str, Any] = {
        "ts_utc": utc_now_iso(),
        "experiment": experiment,
        "wall_seconds": round(wall_seconds, 4),
        "rss_mib": rss.get("working_set_mib"),
        "peak_rss_mib": rss.get("peak_working_set_mib"),
        "host_free_ram_gib": get_host_free_ram_gib(),
        "priority_class_hex": set_below_normal_priority()[1],
    }
    if extra:
        rec.update(extra)
    append_jsonl(RESOURCE_LEDGER_PATH, rec)


def log_exposure(experiment: str, split_counts: dict[str, int], overlap_count: int, details: dict[str, Any] | None = None) -> None:
    rec: dict[str, Any] = {
        "ts_utc": utc_now_iso(),
        "experiment": experiment,
        "split_counts": split_counts,
        "train_dev_overlap": overlap_count,
    }
    if details:
        rec.update(details)
    append_jsonl(EXPOSURE_LEDGER_PATH, rec)


def log_iteration(iteration: str, phase: str, status: str, summary: str, metrics: dict[str, Any] | None = None) -> None:
    rec: dict[str, Any] = {
        "ts_utc": utc_now_iso(),
        "iteration": iteration,
        "phase": phase,
        "status": status,
        "summary": summary,
    }
    if metrics:
        rec["metrics"] = metrics
    append_jsonl(ITERATIONS_LEDGER_PATH, rec)


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def write_json_compact(path: pathlib.Path, obj: dict[str, Any], max_bytes: int = 2_000_000) -> str:
    payload = json.dumps(obj, indent=2, ensure_ascii=False)
    raw = payload.encode("utf-8")
    if len(raw) > max_bytes:
        raise ValueError(f"{path} exceeds size cap ({len(raw)} > {max_bytes} bytes)")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(raw)
    return sha256_bytes(raw)


def paired_summary(values: list[float] | np.ndarray, bootstrap_seed: int = 202612) -> dict[str, float]:
    """Return mean, std, SE, normal 95% CI, deterministic bootstrap 95% CI, p90, max."""
    arr = np.asarray(values, dtype=np.float64)
    n = len(arr)
    if n == 0:
        return {"n": 0, "mean": 0.0, "std": 0.0, "ci95_low": 0.0, "ci95_high": 0.0, "p90": 0.0, "max": 0.0}
    mean = float(np.mean(arr))
    std = float(np.std(arr, ddof=1)) if n > 1 else 0.0
    se = std / np.sqrt(max(1, n))
    rng = np.random.default_rng(bootstrap_seed)
    idx = rng.integers(0, n, size=(400, n))
    boot = np.mean(arr[idx], axis=1)
    b_lo, b_hi = np.percentile(boot, [2.5, 97.5])
    return {
        "n": int(n),
        "mean": round(mean, 6),
        "std": round(std, 6),
        "se": round(float(se), 6),
        "ci95_low": round(float(b_lo), 6),
        "ci95_high": round(float(b_hi), 6),
        "p90": round(float(np.percentile(arr, 90)), 6),
        "max": round(float(np.max(arr)), 6),
    }


def safe_reduction_summary(robust_vals: np.ndarray, base_vals: np.ndarray, seed: int = 202612) -> dict[str, Any]:
    """Compute paired signed delta (robust - base) and safe relative reduction without zero division."""
    diff = np.asarray(robust_vals, dtype=np.float64) - np.asarray(base_vals, dtype=np.float64)
    base_mean = float(np.mean(base_vals))
    rob_mean = float(np.mean(robust_vals))
    ci = paired_summary(diff, bootstrap_seed=seed)
    if base_mean >= 1e-4:
        rel_red = (base_mean - rob_mean) / base_mean
        return {
            "mode": "relative_reduction",
            "base_mean": round(base_mean, 6),
            "robust_mean": round(rob_mean, 6),
            "paired_diff_mean": ci["mean"],
            "paired_diff_ci95": [ci["ci95_low"], ci["ci95_high"]],
            "relative_reduction": round(float(rel_red), 6),
            "gate_0_20_met": bool(rel_red >= 0.20 and ci["ci95_high"] < 0.0),
        }
    return {
        "mode": "absolute_zero_baseline_margin",
        "base_mean": round(base_mean, 6),
        "robust_mean": round(rob_mean, 6),
        "paired_diff_mean": ci["mean"],
        "paired_diff_ci95": [ci["ci95_low"], ci["ci95_high"]],
        "relative_reduction": None,
        "gate_abs_0_005_met": bool(ci["mean"] <= 0.005),
    }


def verify_parent_integrity() -> dict[str, Any]:
    """Snapshot read-only SHA-256 checksums of key parent files across SBP-00, SBP-01, SBP-02."""
    targets = [
        SBP00_ROOT_DIR / "ANCESTRY-AND-PROVENANCE.md",
        SBP00_ROOT_DIR / "MECHANISM-REGISTRY.json",
        SBP01_ROOT_DIR / "ANCESTRY-AND-PROVENANCE.md",
        SBP01_ROOT_DIR / "CAPABILITY-REPORT.md",
        SBP02_ROOT_DIR / "REPRODUCTION-RECEIPTS.json",
        SBP02_ROOT_DIR / "RESULTS.json",
        SBP02_ROOT_DIR / "src" / "exp01_worlds_ab.py",
        SBP02_ROOT_DIR / "src" / "exp01_worlds_cd.py",
        SBP02_ROOT_DIR / "src" / "exp01_counterexamples_and_hillclimb.py",
    ]
    hashes: dict[str, str] = {}
    for p in targets:
        if not p.exists():
            raise FileNotFoundError(f"Missing parent anchor file: {p}")
        hashes[str(p)] = sha256_file(p)
    return {"checked_at_utc": utc_now_iso(), "count": len(hashes), "hashes": hashes}


class RunTimer:
    def __init__(self) -> None:
        self.t0 = time.perf_counter()

    def elapsed(self) -> float:
        return time.perf_counter() - self.t0
