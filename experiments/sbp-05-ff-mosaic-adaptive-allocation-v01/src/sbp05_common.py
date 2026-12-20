"""Shared infrastructure, telemetry, access gates, and math helpers for SBP-05."""
from __future__ import annotations

import ctypes
import hashlib
import json
import os
import subprocess
import sys
import time
from ctypes import wintypes
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable, Dict, Iterable, List, Optional, Sequence, Tuple

sys.dont_write_bytecode = True
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["OPENBLAS_NUM_THREADS"] = "2"
os.environ["NUMEXPR_NUM_THREADS"] = "2"

import numpy as np

CAMPAIGN = "sbp-05-ff-mosaic-adaptive-allocation-v01"
EXP_ROOT = Path(__file__).resolve().parent.parent
REPO_ROOT = EXP_ROOT.parent.parent
DATA_DIR = EXP_ROOT / "data"
DEV_CAL_FAM = [1601, 1602, 1603]
EVAL_SEEDS = [1701, 1802, 1903, 2004, 2105]
EPISODES_PER_SEED = 24  # 5 * 24 = 120 paired episodes per cell
MAX_JSON_BYTES = 2 * 1024 * 1024

FORBIDDEN_ORACLE_FIELDS: Tuple[str, ...] = (
    "true_target_idx",
    "K_clean",
    "true_sup_mask",
    "future_phases",
    "eval_loss_reward",
    "oracle_alloc",
    "true_alias_map",
    "hidden_epoch",
    "oracle_next_regime",
    "hidden_revocation_set",
)


class PublicQueryEvent:
    """Strictly public, fixed-field runtime observation exposed to ordinary policies."""

    __slots__ = (
        "tick",
        "op_type",
        "key_obs",
        "val_payload",
        "cat_idx",
        "public_ver",
        "alias_hint",
        "protected_flag",
        "delayed_feedback",
        "proxy_cost",
    )

    def __init__(
        self,
        tick: int,
        op_type: str,
        key_obs: np.ndarray,
        val_payload: Optional[np.ndarray],
        cat_idx: Optional[int],
        public_ver: int,
        alias_hint: Optional[int],
        protected_flag: bool,
        delayed_feedback: Optional[Dict[str, Any]],
        proxy_cost: float,
    ) -> None:
        self.tick = int(tick)
        self.op_type = str(op_type)
        self.key_obs = key_obs
        self.val_payload = val_payload
        self.cat_idx = cat_idx
        self.public_ver = int(public_ver)
        self.alias_hint = alias_hint
        self.protected_flag = bool(protected_flag)
        self.delayed_feedback = delayed_feedback
        self.proxy_cost = float(proxy_cost)


class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
    _fields_ = [
        ("cb", wintypes.DWORD),
        ("PageFaultCount", wintypes.DWORD),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
    ]


class MEMORYSTATUSEX(ctypes.Structure):
    _fields_ = [
        ("dwLength", wintypes.DWORD),
        ("dwMemoryLoad", wintypes.DWORD),
        ("ullTotalPhys", ctypes.c_uint64),
        ("ullAvailPhys", ctypes.c_uint64),
        ("ullTotalPageFile", ctypes.c_uint64),
        ("ullAvailPageFile", ctypes.c_uint64),
        ("ullTotalVirtual", ctypes.c_uint64),
        ("ullAvailVirtual", ctypes.c_uint64),
        ("ullAvailExtendedVirtual", ctypes.c_uint64),
    ]


def _configure_win32_kernel_psapi() -> Tuple[Any, Any, wintypes.HANDLE]:
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    k32.GetCurrentProcess.restype = wintypes.HANDLE
    k32.SetPriorityClass.argtypes = [wintypes.HANDLE, wintypes.DWORD]
    k32.SetPriorityClass.restype = wintypes.BOOL
    k32.GetPriorityClass.argtypes = [wintypes.HANDLE]
    k32.GetPriorityClass.restype = wintypes.DWORD
    psapi.GetProcessMemoryInfo.argtypes = [
        wintypes.HANDLE,
        ctypes.POINTER(PROCESS_MEMORY_COUNTERS),
        wintypes.DWORD,
    ]
    psapi.GetProcessMemoryInfo.restype = wintypes.BOOL
    k32.GlobalMemoryStatusEx.argtypes = [ctypes.POINTER(MEMORYSTATUSEX)]
    k32.GlobalMemoryStatusEx.restype = wintypes.BOOL
    return k32, psapi, k32.GetCurrentProcess()


def enforce_cpu_priority_and_limits() -> Dict[str, Any]:
    """Set BELOW_NORMAL_PRIORITY_CLASS (0x4000) on Windows and verify free host RAM."""
    BELOW_NORMAL_PRIORITY_CLASS = 0x00004000
    k32, psapi, hproc = _configure_win32_kernel_psapi()
    if not k32.SetPriorityClass(hproc, BELOW_NORMAL_PRIORITY_CLASS):
        raise ctypes.WinError(ctypes.get_last_error())
    prio = int(k32.GetPriorityClass(hproc))
    pmc = PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(pmc)
    if not psapi.GetProcessMemoryInfo(hproc, ctypes.byref(pmc), pmc.cb):
        raise ctypes.WinError(ctypes.get_last_error())
    ms = MEMORYSTATUSEX()
    ms.dwLength = ctypes.sizeof(ms)
    if not k32.GlobalMemoryStatusEx(ctypes.byref(ms)):
        raise ctypes.WinError(ctypes.get_last_error())
    avail_gib = ms.ullAvailPhys / (1024.0 ** 3)
    rss_mib = pmc.WorkingSetSize / (1024.0 ** 2)
    peak_mib = pmc.PeakWorkingSetSize / (1024.0 ** 2)
    if prio != BELOW_NORMAL_PRIORITY_CLASS:
        raise RuntimeError(f"Expected priority 0x4000, got {hex(prio)}")
    if avail_gib < 2.0:
        raise RuntimeError(f"Insufficient free RAM: {avail_gib:.2f} GiB < 2.0 GiB")
    return {
        "priority_class_hex": hex(prio),
        "cuda_visible_devices": os.environ.get("CUDA_VISIBLE_DEVICES", ""),
        "omp_threads": os.environ.get("OMP_NUM_THREADS", ""),
        "rss_mib": round(rss_mib, 2),
        "peak_rss_mib": round(peak_mib, 2),
        "host_avail_phys_gib": round(avail_gib, 3),
        "host_total_phys_gib": round(ms.ullTotalPhys / (1024.0 ** 3), 3),
    }


def current_memory_telemetry() -> Dict[str, Any]:
    k32, psapi, hproc = _configure_win32_kernel_psapi()
    pmc = PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(pmc)
    psapi.GetProcessMemoryInfo(hproc, ctypes.byref(pmc), pmc.cb)
    ms = MEMORYSTATUSEX()
    ms.dwLength = ctypes.sizeof(ms)
    k32.GlobalMemoryStatusEx(ctypes.byref(ms))
    return {
        "rss_mib": round(pmc.WorkingSetSize / (1024.0 ** 2), 2),
        "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024.0 ** 2), 2),
        "host_avail_phys_gib": round(ms.ullAvailPhys / (1024.0 ** 3), 3),
    }


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_array_bytes(arrays: Dict[str, np.ndarray], declared_bytes: Dict[str, int]) -> Dict[str, Any]:
    """Verify exact numpy .nbytes and dtype against declared footprint accounting."""
    details: Dict[str, Any] = {}
    ok = True
    for name, arr in arrays.items():
        actual = int(arr.nbytes)
        expected = int(declared_bytes[name])
        match = actual == expected
        if not match:
            ok = False
        details[name] = {
            "dtype": str(arr.dtype),
            "shape": list(arr.shape),
            "actual_nbytes": actual,
            "declared_nbytes": expected,
            "exact_match": match,
        }
    return {"all_matched": ok, "arrays": details}


def append_jsonl(filename: str, record: Dict[str, Any]) -> None:
    p = EXP_ROOT / filename
    with p.open("a", encoding="utf-8") as f:
        f.write(json.dumps(record, sort_keys=False) + "\n")


def log_resource(stage: str, status: str, wall_s: float, extra: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
    mem = current_memory_telemetry()
    rec = {
        "ts_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "campaign": CAMPAIGN,
        "stage": stage,
        "status": status,
        "wall_s": round(wall_s, 3),
        **mem,
        **(extra or {}),
    }
    append_jsonl("RESOURCE-LEDGER.jsonl", rec)
    return rec


def log_exposure(stage: str, seed_family: str, seeds: Sequence[int], ep_count: int, note: str) -> None:
    rec = {
        "ts_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "stage": stage,
        "seed_family": seed_family,
        "seeds": list(seeds),
        "episodes": int(ep_count),
        "note": note,
    }
    append_jsonl("EXPOSURE-LEDGER.jsonl", rec)


def log_dev_iteration(stage: str, event: str, detail: Dict[str, Any]) -> None:
    rec = {
        "ts_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "stage": stage,
        "event": event,
        "detail": detail,
    }
    append_jsonl("DEVELOPMENT-ITERATIONS.jsonl", rec)


def write_json_checked(path: Path, payload: Any) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(payload, indent=2)
    raw = text.encode("utf-8")
    if len(raw) > MAX_JSON_BYTES:
        raise ValueError(f"JSON {path} exceeds 2 MiB limit: {len(raw)} bytes")
    path.write_bytes(raw)
    return path


def summarize_paired(vals: Sequence[float], seed_boot: int = 9901, n_boot: int = 300) -> Dict[str, Any]:
    arr = np.asarray(vals, dtype=np.float64)
    if arr.size == 0:
        return {"n": 0, "mean": None, "std": None, "ci95_low": None, "ci95_high": None, "p90": None, "max": None}
    mean = float(np.mean(arr))
    std = float(np.std(arr))
    if np.all(arr == arr[0]):
        ci_lo = ci_hi = mean
    else:
        rng = np.random.default_rng(seed_boot)
        idx = rng.integers(0, arr.size, size=(n_boot, arr.size))
        boots = np.mean(arr[idx], axis=1)
        ci_lo = float(np.percentile(boots, 2.5))
        ci_hi = float(np.percentile(boots, 97.5))
    return {
        "n": int(arr.size),
        "mean": round(mean, 6),
        "std": round(std, 6),
        "ci95_low": round(ci_lo, 6),
        "ci95_high": round(ci_hi, 6),
        "p90": round(float(np.percentile(arr, 90)), 6),
        "max": round(float(np.max(arr)), 6),
    }


def make_haar_basis(rng: np.random.Generator, n_vecs: int, dim: int) -> np.ndarray:
    """EVAL generator family: Haar-like orthonormal rows via QR."""
    if n_vecs <= dim:
        q, r = np.linalg.qr(rng.standard_normal((dim, n_vecs)))
        d = np.sign(np.diag(r))
        d[d == 0] = 1.0
        return (q * d).T.astype(np.float64)
    # Build orthonormal blocks stacked to n_vecs x dim
    blocks: List[np.ndarray] = []
    rem = n_vecs
    while rem > 0:
        k = min(dim, rem)
        q, r = np.linalg.qr(rng.standard_normal((dim, k)))
        d = np.sign(np.diag(r))
        d[d == 0] = 1.0
        blocks.append((q * d).T)
        rem -= k
    out = np.vstack(blocks)[:n_vecs].astype(np.float64)
    out /= np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-12)
    return out


def make_rademacher_basis(rng: np.random.Generator, n_vecs: int, dim: int) -> np.ndarray:
    """DEV_CAL_FAM generator family: structurally distinct sparse Rademacher directions."""
    raw = rng.choice([-1.0, 0.0, 1.0], size=(n_vecs, dim), p=[0.25, 0.50, 0.25]).astype(np.float64)
    for i in range(n_vecs):
        if np.linalg.norm(raw[i]) < 1e-8:
            raw[i, i % dim] = 1.0
    raw /= np.linalg.norm(raw, axis=1, keepdims=True)
    return raw


def check_parent_anchors() -> Dict[str, Any]:
    """Read-only hash audit of SBP-00..SBP-04 primary anchors."""
    anchors = {
        "SBP-00": REPO_ROOT / "experiments" / "sbp-00-selective-bounded-propagation-v01" / "RESULTS.json",
        "SBP-01": REPO_ROOT / "experiments" / "sbp-01-imperfect-coordinates-v01" / "RESULTS.json",
        "SBP-02": REPO_ROOT / "experiments" / "sbp-02-atlas-selective-change-v01" / "RESULTS.json",
        "SBP-02R": REPO_ROOT / "experiments" / "sbp-02r-robust-selective-change-v01" / "RESULTS.json",
        "SBP-03": REPO_ROOT / "experiments" / "sbp-03-authority-of-change-v01" / "RESULTS.json",
        "SBP-04": REPO_ROOT / "experiments" / "sbp-04-ff-mosaic-memory-frontiers-v01" / "RESULTS.json",
    }
    out: Dict[str, Any] = {}
    all_ok = True
    for name, p in anchors.items():
        exists = p.is_file()
        if not exists:
            all_ok = False
        out[name] = {
            "path": str(p),
            "exists": exists,
            "size_bytes": p.stat().st_size if exists else 0,
            "sha256": sha256_file(p) if exists else None,
        }
    return {"all_present": all_ok, "anchors": out}


def assert_order_invariance(
    fn_make_policies: Callable[[], Dict[str, Any]],
    run_one: Callable[[Any], Dict[str, float]],
    metric_keys: Sequence[str],
    tol: float = 1e-12,
) -> Dict[str, Any]:
    """Run policies in forward and reversed order on identical state and verify parity."""
    fwd_pol = fn_make_policies()
    rev_names = list(reversed(list(fwd_pol.keys())))
    fwd_res = {k: run_one(p) for k, p in fwd_pol.items()}
    rev_pol = fn_make_policies()
    rev_res = {k: run_one(rev_pol[k]) for k in rev_names}
    max_diff = 0.0
    for k in fwd_res:
        for mk in metric_keys:
            d = abs(float(fwd_res[k][mk]) - float(rev_res[k][mk]))
            if d > max_diff:
                max_diff = d
    return {"policies_checked": len(fwd_res), "max_abs_diff": max_diff, "passed": max_diff <= tol}
