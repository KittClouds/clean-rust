"""Shared CPU-only runtime, all-in byte accounting, frozen public ABI, CI stats & telemetry for SBP-04 FF-Mosaic."""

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

import copy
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

ROOT_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-04-ff-mosaic-memory-frontiers-v01")
SBP00_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-00-selective-bounded-propagation-v01")
SBP01_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-01-imperfect-coordinates-v01")
SBP02_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-02-atlas-selective-change-v01")
SBP02R_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-02r-robust-selective-change-v01")
SBP03_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-03-authority-of-change-v01")

RESOURCE_LEDGER_PATH = ROOT_DIR / "RESOURCE-LEDGER.jsonl"
EXPOSURE_LEDGER_PATH = ROOT_DIR / "EXPOSURE-LEDGER.jsonl"
ITERATIONS_LEDGER_PATH = ROOT_DIR / "DEVELOPMENT-ITERATIONS.jsonl"

BELOW_NORMAL_PRIORITY_CLASS = 0x00004000
DEV_TUNE_SEEDS = [1001, 1002, 1003]
EVAL_SEEDS = [1101, 1202, 1303, 1404, 1505]
EPISODES_PER_SEED = 24  # 120 paired episodes per primary regime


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
class AllInMemoryFootprint:
    """Complete Stage A/B/C/D resource breakdown charging ALL persistent responsibilities against budget B."""

    payload_repr_bytes: int = 0
    address_repr_bytes: int = 0
    identity_table_bytes: int = 0
    codebook_decoder_bytes: int = 0
    authority_meta_bytes: int = 0
    cache_bytes: int = 0
    indexing_bytes: int = 0
    padding_alignment_bytes: int = 0
    anchor_bytes: int = 0
    temp_solver_bytes: int = 0  # tracked SEPARATELY from persistent B!

    @property
    def persistent_total_bytes(self) -> int:
        return (
            self.payload_repr_bytes
            + self.address_repr_bytes
            + self.identity_table_bytes
            + self.codebook_decoder_bytes
            + self.authority_meta_bytes
            + self.cache_bytes
            + self.indexing_bytes
            + self.padding_alignment_bytes
            + self.anchor_bytes
        )

    @property
    def peak_working_bytes(self) -> int:
        return self.persistent_total_bytes + self.temp_solver_bytes

    def to_dict(self) -> dict[str, int]:
        d = asdict(self)
        d["persistent_total_bytes"] = self.persistent_total_bytes
        d["peak_working_bytes"] = self.peak_working_bytes
        return d


@dataclass(frozen=True, slots=True)
class PublicMemoryEvent:
    """Strict ordinary public event: contains ZERO hidden canonical keys, indices, or supersession truth."""

    event_id: str
    op_type: str  # WRITE | QUERY | SUPERSEDE | RETRACT | REISSUE | MIGRATE | HIST_QUERY
    key_obs: np.ndarray
    val_payload: np.ndarray | None
    tick: int
    version_claimed: int | None
    public_key_idx: int | None = None  # populated ONLY when task contract fixes known public slot IDs!
    cat_label: int | None = None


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


def configure_cpu_runtime(num_threads: int = 2) -> dict[str, Any]:
    assert os.environ.get("CUDA_VISIBLE_DEVICES") == "-1"
    prio_ok, prio_hex = set_below_normal_priority()
    assert prio_ok and prio_hex == "0x4000", f"Failed BELOW_NORMAL priority: {prio_ok} {prio_hex}"
    host_free = get_host_free_ram_gib()
    assert host_free is None or host_free >= 2.0, f"Host free RAM < 2.0 GiB: {host_free}"
    rss = get_process_rss_mib() or {}
    return {
        "python_version": sys.version.split()[0],
        "numpy_version": np.__version__,
        "float_dtype": "float64",
        "cuda_visible_devices": "-1",
        "num_threads_cap": int(num_threads),
        "priority_below_normal": prio_ok,
        "priority_class_hex": prio_hex,
        "pid": os.getpid(),
        "rss_mib": rss.get("working_set_mib"),
        "peak_rss_mib": rss.get("peak_working_set_mib"),
        "host_free_ram_gib": host_free,
    }


def utc_now_iso() -> str:
    return _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def append_jsonl(path: pathlib.Path, record: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(record, ensure_ascii=False) + "\n")


def log_resource(stage: str, wall_s: float, extra: dict[str, Any] | None = None) -> None:
    rss = get_process_rss_mib() or {}
    rec: dict[str, Any] = {
        "ts_utc": utc_now_iso(),
        "stage": stage,
        "wall_seconds": round(wall_s, 4),
        "rss_mib": rss.get("working_set_mib"),
        "peak_rss_mib": rss.get("peak_working_set_mib"),
        "host_free_ram_gib": get_host_free_ram_gib(),
        "priority_class_hex": set_below_normal_priority()[1],
    }
    if extra:
        rec.update(extra)
    append_jsonl(RESOURCE_LEDGER_PATH, rec)


def log_exposure(stage: str, counts: dict[str, Any], overlap: int = 0, details: dict[str, Any] | None = None) -> None:
    rec: dict[str, Any] = {
        "ts_utc": utc_now_iso(),
        "stage": stage,
        "counts": counts,
        "train_eval_overlap": overlap,
    }
    if details:
        rec.update(details)
    append_jsonl(EXPOSURE_LEDGER_PATH, rec)


def log_iteration(iteration: str, failure_observed: str, modification: str, outcome: str, metrics: dict[str, Any] | None = None) -> None:
    rec: dict[str, Any] = {
        "ts_utc": utc_now_iso(),
        "iteration": iteration,
        "failure_observed": failure_observed,
        "modification": modification,
        "outcome": outcome,
    }
    if metrics:
        rec["metrics"] = metrics
    append_jsonl(ITERATIONS_LEDGER_PATH, rec)


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for ch in iter(lambda: fh.read(65536), b""):
            h.update(ch)
    return h.hexdigest()


def write_json_compact(path: pathlib.Path, obj: dict[str, Any], max_bytes: int = 2_000_000) -> str:
    payload = json.dumps(obj, indent=2, ensure_ascii=False)
    raw = payload.encode("utf-8")
    if len(raw) > max_bytes:
        raise ValueError(f"{path} exceeds size cap ({len(raw)} > {max_bytes})")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(raw)
    return sha256_bytes(raw)


def normalize(v: np.ndarray) -> np.ndarray:
    return v / (float(np.linalg.norm(v)) + 1e-15)


def perturb_rel(rng: np.random.Generator, k: np.ndarray, sigma: float) -> np.ndarray:
    if sigma <= 0.0:
        return k.copy()
    d = len(k)
    return normalize(k + sigma * rng.normal(0.0, 1.0 / np.sqrt(d), size=d))


def hash_events(events: list[PublicMemoryEvent]) -> str:
    rows = []
    for e in events:
        rows.append({
            "id": e.event_id,
            "op": e.op_type,
            "k": np.round(e.key_obs, 8).tolist(),
            "v": np.round(e.val_payload, 8).tolist() if e.val_payload is not None else None,
            "t": e.tick,
            "ver": e.version_claimed,
            "pk": e.public_key_idx,
            "cat": e.cat_label,
        })
    return sha256_bytes(json.dumps(rows, sort_keys=True).encode("utf-8"))


def paired_summary(values: list[float] | np.ndarray, seed: int = 20261204) -> dict[str, float]:
    arr = np.asarray(values, dtype=np.float64)
    n = len(arr)
    if n == 0:
        return {"n": 0, "mean": 0.0, "std": 0.0, "ci95_low": 0.0, "ci95_high": 0.0, "p90": 0.0, "max": 0.0}
    mean = float(np.mean(arr))
    std = float(np.std(arr, ddof=1)) if n > 1 else 0.0
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, n, size=(400, n))
    boot = np.mean(arr[idx], axis=1)
    lo, hi = np.percentile(boot, [2.5, 97.5])
    return {
        "n": int(n),
        "mean": round(mean, 6),
        "std": round(std, 6),
        "ci95_low": round(float(lo), 6),
        "ci95_high": round(float(hi), 6),
        "p90": round(float(np.percentile(arr, 90)), 6),
        "max": round(float(np.max(arr)), 6),
    }


def frontier_gate_check(cand_cov: np.ndarray, base_cov: np.ndarray, cand_bytes: int, base_bytes: int, stale_zero: bool, id_diff: float, seed: int = 20261204) -> dict[str, Any]:
    diff = np.asarray(cand_cov, dtype=np.float64) - np.asarray(base_cov, dtype=np.float64)
    ci = paired_summary(diff, seed=seed)
    ok = bool(ci["mean"] >= 0.05 and ci["ci95_low"] > 0.0 and cand_bytes <= base_bytes and stale_zero and id_diff >= -0.02)
    return {
        "cand_cov_mean": round(float(np.mean(cand_cov)), 6),
        "base_cov_mean": round(float(np.mean(base_cov)), 6),
        "paired_cov_gain": ci["mean"],
        "paired_cov_gain_ci95": [ci["ci95_low"], ci["ci95_high"]],
        "bytes_equal_or_smaller": bool(cand_bytes <= base_bytes),
        "deterministic_stale_zero": stale_zero,
        "id_diff": round(id_diff, 4),
        "passes_frontier_gate": ok,
    }


def verify_parent_anchors() -> dict[str, str]:
    targets = [
        SBP00_DIR / "MECHANISM-REGISTRY.json",
        SBP01_DIR / "ADDRESS-AND-REVISION-ABI.md",
        SBP02_DIR / "REPRODUCTION-RECEIPTS.json",
        SBP02R_DIR / "REPRODUCTION-RECEIPTS.json",
        SBP03_DIR / "RESULTS.json",
        SBP03_DIR / "REPRODUCTION-RECEIPTS.json",
        SBP03_DIR / "SCIENTIST-HANDOFF.md",
    ]
    return {str(p): sha256_file(p) for p in targets}


class RunTimer:
    def __init__(self) -> None:
        self.t0 = time.perf_counter()

    def elapsed(self) -> float:
        return time.perf_counter() - self.t0
