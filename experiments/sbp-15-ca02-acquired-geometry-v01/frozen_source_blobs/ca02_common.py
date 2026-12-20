"""CA-2 shared utilities: Win32 priority/memory ledger, deterministic PCG64 streams,
linear algebra primitives, chi2 quantiles, and paired bootstrap/Holm stats.
"""
from __future__ import annotations

import os
import sys

for _env_k in (
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
    "VECLIB_MAXIMUM_THREADS",
):
    os.environ.setdefault(_env_k, "1")
sys.dont_write_bytecode = True

import ctypes
from ctypes import wintypes
import gzip
import hashlib
import json
import math
import pathlib
import threading
import time
from typing import Any, Callable, Dict, Iterable, List, Optional, Sequence, Tuple

import mpmath as mp
import numpy as np

CAMPAIGN_ID = "sbp-15-ca02-acquired-geometry-v01"
SHARED_WORLD_KEY = "ca2_base_v01"
PARENT_RUN_KEY = "research:run:sbp-15-ca01-anchored-acquisition-v02:firefly17-ca01r-20261203t1320z:a001"
RCOND_FIXED = 1e-12
TWO_MIB = 2 * 1024 * 1024

DEV_SEEDS = [9111, 9222, 9333]
EVAL_FAMILY_SEEDS = {
    "F1": 87101,
    "F2": 88202,
    "F3": 89303,
    "F4": 90404,
    "F5": 91505,
}
FAMILIES = ["F1", "F2", "F3", "F4", "F5"]


# ---------------------------------------------------------------------------
# Win32 priority (0x4000) & Process-Tree OS High-Water / Sampled RSS Monitor
# ---------------------------------------------------------------------------

BELOW_NORMAL_PRIORITY_CLASS = 0x00004000


class _PROCESS_MEMORY_COUNTERS(ctypes.Structure):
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


class _MEMORYSTATUSEX(ctypes.Structure):
    _fields_ = [
        ("dwLength", wintypes.DWORD),
        ("dwMemoryLoad", wintypes.DWORD),
        ("ullTotalPhys", ctypes.c_ulonglong),
        ("ullAvailPhys", ctypes.c_ulonglong),
        ("ullTotalPageFile", ctypes.c_ulonglong),
        ("ullAvailPageFile", ctypes.c_ulonglong),
        ("ullTotalVirtual", ctypes.c_ulonglong),
        ("ullAvailVirtual", ctypes.c_ulonglong),
        ("ullAvailExtendedVirtual", ctypes.c_ulonglong),
    ]


def _win32_apis():
    if os.name != "nt":
        return None
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.GetCurrentProcess.restype = wintypes.HANDLE
    k32.GetCurrentProcess.argtypes = []
    k32.SetPriorityClass.restype = wintypes.BOOL
    k32.SetPriorityClass.argtypes = [wintypes.HANDLE, wintypes.DWORD]
    k32.GetPriorityClass.restype = wintypes.DWORD
    k32.GetPriorityClass.argtypes = [wintypes.HANDLE]
    k32.K32GetProcessMemoryInfo.restype = wintypes.BOOL
    k32.K32GetProcessMemoryInfo.argtypes = [
        wintypes.HANDLE,
        ctypes.POINTER(_PROCESS_MEMORY_COUNTERS),
        wintypes.DWORD,
    ]
    k32.GlobalMemoryStatusEx.restype = wintypes.BOOL
    k32.GlobalMemoryStatusEx.argtypes = [ctypes.POINTER(_MEMORYSTATUSEX)]
    return k32


def enforce_below_normal_priority() -> Dict[str, Any]:
    k32 = _win32_apis()
    if k32 is None:
        return {"platform": os.name, "priority_verified": False, "priority_class": None}
    h = k32.GetCurrentProcess()
    ok = bool(k32.SetPriorityClass(h, BELOW_NORMAL_PRIORITY_CLASS))
    actual = int(k32.GetPriorityClass(h))
    return {
        "platform": "windows",
        "set_ok": ok,
        "priority_class_hex": hex(actual),
        "priority_verified": (actual == BELOW_NORMAL_PRIORITY_CLASS),
    }


def query_host_memory() -> Dict[str, Any]:
    k32 = _win32_apis()
    if k32 is None:
        return {"avail_phys_bytes": None, "total_phys_bytes": None}
    ms = _MEMORYSTATUSEX()
    ms.dwLength = ctypes.sizeof(_MEMORYSTATUSEX)
    ok = bool(k32.GlobalMemoryStatusEx(ctypes.byref(ms)))
    return {
        "ok": ok,
        "total_phys_bytes": int(ms.ullTotalPhys),
        "avail_phys_bytes": int(ms.ullAvailPhys),
        "avail_phys_gib": round(ms.ullAvailPhys / (1024**3), 4),
        "avail_ge_2gib": bool(ms.ullAvailPhys >= 2 * (1024**3)),
    }


def query_process_memory() -> Dict[str, int]:
    k32 = _win32_apis()
    if k32 is None:
        return {"rss_bytes": 0, "os_peak_wss_bytes": 0}
    pmc = _PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(_PROCESS_MEMORY_COUNTERS)
    h = k32.GetCurrentProcess()
    ok = bool(k32.K32GetProcessMemoryInfo(h, ctypes.byref(pmc), pmc.cb))
    if not ok:
        return {"rss_bytes": 0, "os_peak_wss_bytes": 0}
    return {
        "rss_bytes": int(pmc.WorkingSetSize),
        "os_peak_wss_bytes": int(pmc.PeakWorkingSetSize),
    }


class ResourceLedgerMonitor:
    """Samples RSS <= 1s, records OS PeakWorkingSetSize, child peaks, and allocation lifetimes."""

    def __init__(self, sample_interval_s: float = 0.5) -> None:
        self.sample_interval_s = float(sample_interval_s)
        self.priority_info = enforce_below_normal_priority()
        self.host_startup = query_host_memory()
        self.samples: List[Dict[str, Any]] = []
        self.child_peaks: List[Dict[str, Any]] = []
        self.stage_events: List[Dict[str, Any]] = []
        self.allocations: Dict[str, Dict[str, Any]] = {}
        self._live_allocs = 0
        self._max_live_allocs = 0
        self._lock = threading.Lock()
        self._stop = threading.Event()
        self._thread: Optional[threading.Thread] = None
        self.t0_wall = time.perf_counter()
        self.t0_cpu = time.process_time()
        self.record_sample("startup")

    def start_background_sampler(self) -> None:
        if self._thread is not None:
            return

        def _loop() -> None:
            while not self._stop.wait(self.sample_interval_s):
                self.record_sample("periodic")

        self._thread = threading.Thread(target=_loop, daemon=True, name="ca02-rss-sampler")
        self._thread.start()

    def stop_background_sampler(self) -> None:
        self._stop.set()
        if self._thread is not None:
            self._thread.join(timeout=2.0)
            self._thread = None
        self.record_sample("shutdown")

    def record_sample(self, tag: str) -> Dict[str, Any]:
        pm = query_process_memory()
        entry = {
            "tag": tag,
            "t_wall_s": round(time.perf_counter() - self.t0_wall, 4),
            "rss_bytes": pm["rss_bytes"],
            "os_peak_wss_bytes": pm["os_peak_wss_bytes"],
        }
        with self._lock:
            self.samples.append(entry)
        return entry

    def record_child_peak(self, label: str, pid: int, os_peak_wss_bytes: int, wall_s: float) -> None:
        with self._lock:
            self.child_peaks.append({
                "label": label,
                "pid": int(pid),
                "os_peak_wss_bytes": int(os_peak_wss_bytes),
                "wall_s": round(float(wall_s), 6),
                "measurement_class": "certified_os_high_water",
            })

    def record_stage(self, stage: str, wall_s: float, cpu_s: float, details: Optional[Dict[str, Any]] = None) -> None:
        pm = query_process_memory()
        with self._lock:
            self.stage_events.append({
                "stage": stage,
                "wall_s": round(float(wall_s), 6),
                "cpu_s": round(float(cpu_s), 6),
                "rss_bytes": pm["rss_bytes"],
                "os_peak_wss_bytes": pm["os_peak_wss_bytes"],
                "details": details or {},
            })

    def track_allocation_create(self, name: str, byte_est: int) -> None:
        with self._lock:
            self._live_allocs += 1
            if self._live_allocs > self._max_live_allocs:
                self._max_live_allocs = self._live_allocs
            self.allocations[name] = {
                "name": name,
                "created_at_s": round(time.perf_counter() - self.t0_wall, 6),
                "byte_estimate": int(byte_est),
                "released": False,
                "released_at_s": None,
            }

    def track_allocation_release(self, name: str) -> None:
        with self._lock:
            rec = self.allocations.get(name)
            if rec is not None and not rec["released"]:
                rec["released"] = True
                rec["released_at_s"] = round(time.perf_counter() - self.t0_wall, 6)
                self._live_allocs = max(0, self._live_allocs - 1)

    def snapshot_summary(self) -> Dict[str, Any]:
        pm = query_process_memory()
        host_now = query_host_memory()
        with self._lock:
            sampled_peak = max((s["rss_bytes"] for s in self.samples), default=pm["rss_bytes"])
            parent_os_peak = max(pm["os_peak_wss_bytes"], *(s["os_peak_wss_bytes"] for s in self.samples))
            child_sum_peak = sum(c["os_peak_wss_bytes"] for c in self.child_peaks)
            tree_conservative_peak = int(parent_os_peak + child_sum_peak)
            return {
                "priority_info": self.priority_info,
                "host_startup": self.host_startup,
                "host_end": host_now,
                "total_wall_s": round(time.perf_counter() - self.t0_wall, 6),
                "total_cpu_s": round(time.process_time() - self.t0_cpu, 6),
                "sample_count": len(self.samples),
                "sample_interval_s": self.sample_interval_s,
                "sampled_rss_peak_bytes": int(sampled_peak),
                "sampled_rss_peak_mib": round(sampled_peak / (1024**2), 3),
                "parent_os_peak_wss_bytes": int(parent_os_peak),
                "child_processes": list(self.child_peaks),
                "conservative_process_tree_peak_bytes": tree_conservative_peak,
                "conservative_process_tree_peak_mib": round(tree_conservative_peak / (1024**2), 3),
                "tree_peak_under_2gib": bool(tree_conservative_peak <= 2 * (1024**3)),
                "measurement_labels": {
                    "periodic_samples": "sampled",
                    "parent_os_peak_wss_bytes": "certified_os_high_water",
                    "child_processes": "certified_os_high_water",
                    "conservative_process_tree_peak_bytes": "certified_conservative_sum",
                },
                "stages": list(self.stage_events),
                "allocation_lifetime_summary": {
                    "tracked_count": len(self.allocations),
                    "max_concurrent_live": self._max_live_allocs,
                    "still_live_at_snapshot": self._live_allocs,
                    "entries": list(self.allocations.values()),
                },
            }


# ---------------------------------------------------------------------------
# Canonical JSON, Hashing, and Deterministic PCG64 Streams
# ---------------------------------------------------------------------------


def canonical_json_bytes(obj: Any) -> bytes:
    return json.dumps(obj, separators=(",", ":"), sort_keys=True, ensure_ascii=True).encode("utf-8")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def make_pcg64(
    split: str,
    family: str,
    seed_val: int,
    episode: int,
    world: str,
    stream: str,
    campaign: str = CAMPAIGN_ID,
) -> np.random.Generator:
    """SHA-256 first 8 bytes big-endian uint64 of [campaign, split, family, seed, episode, world, stream]."""
    payload = [campaign, str(split), str(family), int(seed_val), int(episode), str(world), str(stream)]
    digest = hashlib.sha256(canonical_json_bytes(payload)).digest()
    seed_u64 = int.from_bytes(digest[:8], "big", signed=False)
    return np.random.Generator(np.random.PCG64(seed_u64))


def write_json_checked(path: pathlib.Path, obj: Any, max_bytes: int = TWO_MIB) -> Dict[str, Any]:
    raw = json.dumps(obj, indent=2, sort_keys=True, ensure_ascii=True).encode("utf-8")
    if len(raw) > max_bytes:
        raw_compact = json.dumps(obj, separators=(",", ":"), sort_keys=True, ensure_ascii=True).encode("utf-8")
        if len(raw_compact) > max_bytes:
            raise ValueError(f"JSON file {path} exceeds 2 MiB ceiling: {len(raw_compact)} bytes")
        raw = raw_compact
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(raw)
    return {"path": str(path), "bytes": len(raw), "sha256": sha256_bytes(raw)}


def write_jsonl(path: pathlib.Path, records: Iterable[Dict[str, Any]]) -> Dict[str, Any]:
    path.parent.mkdir(parents=True, exist_ok=True)
    lines = [json.dumps(r, separators=(",", ":"), sort_keys=True, ensure_ascii=True) for r in records]
    raw = ("\n".join(lines) + ("\n" if lines else "")).encode("utf-8")
    path.write_bytes(raw)
    return {"path": str(path), "bytes": len(raw), "rows": len(lines), "sha256": sha256_bytes(raw)}


def write_jsonl_gz(path: pathlib.Path, records: Iterable[Dict[str, Any]]) -> Dict[str, Any]:
    path.parent.mkdir(parents=True, exist_ok=True)
    lines = [json.dumps(r, separators=(",", ":"), sort_keys=True, ensure_ascii=True) for r in records]
    raw = ("\n".join(lines) + ("\n" if lines else "")).encode("utf-8")
    with gzip.open(path, "wb", compresslevel=6) as gz:
        gz.write(raw)
    return {
        "path": str(path),
        "compressed_bytes": path.stat().st_size,
        "uncompressed_bytes": len(raw),
        "rows": len(lines),
        "sha256": sha256_file(path),
    }


# ---------------------------------------------------------------------------
# World / Support / Target Generation (Exogenous, Paired, Zero Arm Leakage)
# ---------------------------------------------------------------------------


def sign_corrected_qr(G: np.ndarray) -> np.ndarray:
    Q, R = np.linalg.qr(G, mode="reduced")
    diag_r = np.diag(R)
    signs = np.where(diag_r >= 0.0, 1.0, -1.0)
    return (Q * signs[None, :]).astype(np.float64)


def spectrum_vector(d: int, cond: float) -> np.ndarray:
    if d == 1:
        return np.array([1.0], dtype=np.float64)
    j = np.arange(d, dtype=np.float64)
    s = float(cond) ** (-j / float(d - 1))
    norm_s = float(np.linalg.norm(s))
    return (s * (math.sqrt(float(d)) / norm_s)).astype(np.float64)


def sylvester_hadamard_normalized(d: int) -> np.ndarray:
    H = np.array([[1.0]], dtype=np.float64)
    while H.shape[0] < d:
        H = np.block([[H, H], [H, -H]])
    if H.shape[0] != d:
        raise ValueError(f"Hadamard size {d} must be power of 2")
    return (H / math.sqrt(float(d))).astype(np.float64)


def sample_support_Q(
    split: str,
    family: str,
    family_seed: int,
    episode: int,
    stage_idx: int,
    d: int,
    world: str = SHARED_WORLD_KEY,
) -> np.ndarray:
    if family in ("F1", "F2"):
        return np.eye(d, dtype=np.float64)
    if family == "F4":
        return sylvester_hadamard_normalized(d)
    rng = make_pcg64(split, family, family_seed, episode, world, f"support_Q_s{stage_idx}_d{d}")
    if family == "F3":
        perm = rng.permutation(d)
        signs = rng.choice([-1.0, 1.0], size=d)
        Q = np.zeros((d, d), dtype=np.float64)
        for col_idx in range(d):
            Q[perm[col_idx], col_idx] = signs[col_idx]
        return Q
    if family == "F5":
        G = rng.standard_normal((d, d))
        return sign_corrected_qr(G)
    raise ValueError(f"Unknown family {family}")


def build_support_X(Q: np.ndarray, d: int, m: int, kx: float, family: str) -> np.ndarray:
    t = spectrum_vector(d, kx)
    base_block = Q * t[None, :]  # Q @ diag(t)
    X = np.tile(base_block, (1, m)).astype(np.float64)
    if family == "F2":
        X = X[:, ::-1].copy()
    return X


def sample_target_factors(
    split: str,
    family: str,
    family_seed: int,
    episode: int,
    d: int,
    K: int,
    kappa: float,
    world: str = SHARED_WORLD_KEY,
    singular_last_zero: bool = False,
) -> Tuple[List[np.ndarray], List[np.ndarray]]:
    """Returns ([M_0..M_{K-1}], [P_0..P_{K-1}]) with exogenous U_i, V_i (no k/sigma/arm leakage)."""
    s = spectrum_vector(d, kappa)
    if singular_last_zero:
        s = s.copy()
        s[-1] = 0.0
    Ms: List[np.ndarray] = []
    Ps: List[np.ndarray] = []
    for i in range(K):
        rng_u = make_pcg64(split, family, family_seed, episode, world, f"factor_U_s{i}_d{d}")
        rng_v = make_pcg64(split, family, family_seed, episode, world, f"factor_V_s{i}_d{d}")
        U = sign_corrected_qr(rng_u.standard_normal((d, d)))
        V = sign_corrected_qr(rng_v.standard_normal((d, d)))
        M_i = (U * s[None, :]) @ V.T
        Ms.append(M_i.astype(np.float64))
        Ps.append(M_i.copy() if i == 0 else (M_i @ Ps[-1]).astype(np.float64))
    return Ms, Ps


def sample_noise_prefix(
    split: str,
    family: str,
    family_seed: int,
    episode: int,
    stage_idx: int,
    d: int,
    n: int,
    sigma: float,
    world: str = SHARED_WORLD_KEY,
) -> np.ndarray:
    """Draws standard Gaussian prefix from fixed (d x 4d) tape so smaller n shares prefix."""
    rng = make_pcg64(split, family, family_seed, episode, world, f"noise_std_s{stage_idx}_d{d}")
    full = rng.standard_normal((d, 4 * d))
    return (float(sigma) * full[:, :n]).astype(np.float64)


def sample_query_vectors(
    split: str,
    family: str,
    family_seed: int,
    episode: int,
    stage_idx: int,
    d: int,
    n_queries: int = 64,
    world: str = SHARED_WORLD_KEY,
) -> np.ndarray:
    rng = make_pcg64(split, family, family_seed, episode, world, f"query_bank_s{stage_idx}_d{d}")
    return rng.standard_normal((d, n_queries)).astype(np.float64)


def sample_audit_slot_noise(
    split: str,
    family: str,
    family_seed: int,
    episode: int,
    stage_idx: int,
    slot_idx: int,
    d: int,
    sigma: float,
    world: str = SHARED_WORLD_KEY,
) -> np.ndarray:
    rng = make_pcg64(split, family, family_seed, episode, world, f"audit_noise_s{stage_idx}_slot{slot_idx}_d{d}")
    return (float(sigma) * rng.standard_normal(d)).astype(np.float64)


def sample_random_unit_direction(
    split: str,
    family: str,
    family_seed: int,
    episode: int,
    stage_idx: int,
    slot_idx: int,
    d: int,
    world: str = SHARED_WORLD_KEY,
) -> np.ndarray:
    rng = make_pcg64(split, family, family_seed, episode, world, f"audit_dir_s{stage_idx}_slot{slot_idx}_d{d}")
    v = rng.standard_normal(d)
    nrm = float(np.linalg.norm(v))
    if nrm <= 1e-15:
        v = np.eye(d)[0]
        nrm = 1.0
    return (v / nrm).astype(np.float64)


def sample_sham_unitaries(
    split: str,
    family: str,
    family_seed: int,
    episode: int,
    stage_idx: int,
    d: int,
    world: str = SHARED_WORLD_KEY,
) -> Tuple[np.ndarray, np.ndarray]:
    rng = make_pcg64(split, family, family_seed, episode, world, f"sham_UV_s{stage_idx}_d{d}")
    Us = sign_corrected_qr(rng.standard_normal((d, d)))
    Vs = sign_corrected_qr(rng.standard_normal((d, d)))
    return Us, Vs


# ---------------------------------------------------------------------------
# Chi2 Exact Quantile (via mpmath incomplete gamma) + Solvers & Metrics
# ---------------------------------------------------------------------------

_CHI2_CACHE: Dict[Tuple[float, int], float] = {}


def chi2_ppf(q: float, df: int) -> float:
    """Exact chi-square quantile matching scipy.stats.chi2.ppf(q, df) via mpmath."""
    key = (round(float(q), 15), int(df))
    if key in _CHI2_CACHE:
        return _CHI2_CACHE[key]
    if q <= 0.0:
        return 0.0
    mp.mp.dps = 30
    half_df = mp.mpf(df) / 2
    target = mp.mpf(q)
    lo = mp.mpf(0.0)
    hi = mp.mpf(max(10.0, float(df) * 6.0))
    while mp.gammainc(half_df, 0, hi / 2, regularized=True) < target:
        hi *= 2
    for _ in range(110):
        mid = (lo + hi) * mp.mpf("0.5")
        if mp.gammainc(half_df, 0, mid / 2, regularized=True) < target:
            lo = mid
        else:
            hi = mid
    val = float((lo + hi) * mp.mpf("0.5"))
    _CHI2_CACHE[key] = val
    return val


def check_full_rank(A: np.ndarray, rcond: float = RCOND_FIXED) -> Tuple[bool, np.ndarray, float]:
    """SVD singular values & public full-row-rank check for right-solve B A = Y."""
    sv = np.linalg.svd(A, compute_uv=False)
    d = A.shape[0]
    if sv.size < d or sv[0] <= 0.0:
        return False, sv, 0.0
    smin = float(sv[-1])
    ok = bool(smin > rcond * float(sv[0]))
    cond = float(sv[0] / smin) if smin > 1e-300 else float("inf")
    return ok, sv, cond


def svd_solve_right(
    A: np.ndarray,
    Y: np.ndarray,
    rcond: float = RCOND_FIXED,
) -> Tuple[Optional[np.ndarray], bool, Dict[str, Any]]:
    """Solves B @ A = Y via stable SVD pseudoinverse when public full-row-rank holds."""
    if not (np.all(np.isfinite(A)) and np.all(np.isfinite(Y))):
        return None, False, {"reason": "nonfinite_input"}
    d = A.shape[0]
    U, sv, Vt = np.linalg.svd(A, full_matrices=False)
    if sv.size < d or sv[0] <= 0.0 or sv[-1] <= rcond * sv[0]:
        smax = float(sv[0]) if sv.size > 0 else 0.0
        smin = float(sv[-1]) if sv.size > 0 else 0.0
        return None, False, {"reason": "rank_deficient", "smax": smax, "smin": smin}
    inv_sv = 1.0 / sv
    pinv_A = (Vt.T * inv_sv[None, :]) @ U.T
    B_hat = (Y @ pinv_A).astype(np.float64)
    if not np.all(np.isfinite(B_hat)):
        return None, False, {"reason": "nonfinite_output"}
    return B_hat, True, {
        "reason": "ok",
        "smax": float(sv[0]),
        "smin": float(sv[-1]),
        "cond": float(sv[0] / sv[-1]),
        "sv": [float(v) for v in sv],
    }


def ridge_solve_right(A: np.ndarray, Y: np.ndarray, alpha_mult: float) -> Tuple[Optional[np.ndarray], bool, Dict[str, Any]]:
    d = A.shape[0]
    gram = A @ A.T
    alpha = float(alpha_mult) * float(np.trace(gram)) / float(d)
    reg = gram + alpha * np.eye(d, dtype=np.float64)
    try:
        B_T = np.linalg.solve(reg, A @ Y.T)
        B_hat = B_T.T.astype(np.float64)
    except np.linalg.LinAlgError:
        return None, False, {"reason": "singular_ridge", "alpha": alpha}
    if not np.all(np.isfinite(B_hat)):
        return None, False, {"reason": "nonfinite_output", "alpha": alpha}
    sv = np.linalg.svd(A, compute_uv=False)
    return B_hat, True, {"reason": "ok", "alpha": alpha, "smin_A": float(sv[-1]) if sv.size else 0.0}


def tsvd_solve_right(
    A: np.ndarray,
    Y: np.ndarray,
    rel_cutoff: float,
) -> Tuple[Optional[np.ndarray], int, np.ndarray, Dict[str, Any]]:
    """Truncated SVD solve keeping sv >= rel_cutoff * sv[0]. Returns (B_hat, kept_rank, U_kept, info)."""
    d = A.shape[0]
    U, sv, Vt = np.linalg.svd(A, full_matrices=False)
    if sv.size == 0 or sv[0] <= 0.0:
        return None, 0, np.zeros((d, 0)), {"reason": "zero_design"}
    keep = sv >= max(float(rel_cutoff), RCOND_FIXED) * float(sv[0])
    r = int(np.sum(keep))
    if r == 0:
        return None, 0, np.zeros((d, 0)), {"reason": "zero_kept_rank"}
    U_r = U[:, keep]
    sv_r = sv[keep]
    Vt_r = Vt[keep, :]
    B_hat = (Y @ Vt_r.T @ (np.diag(1.0 / sv_r) @ U_r.T)).astype(np.float64)
    return B_hat, r, U_r, {
        "reason": "ok" if r == d else "truncated_partial_scope",
        "kept_rank": r,
        "coverage_frac": float(r) / float(d),
        "smax": float(sv[0]),
        "smin_kept": float(sv_r[-1]),
    }


def norm_project_sqrt_d(H: Optional[np.ndarray]) -> Optional[np.ndarray]:
    if H is None or not np.all(np.isfinite(H)):
        return None
    d = H.shape[0]
    frob = float(np.linalg.norm(H, ord="fro"))
    if frob <= 1e-15:
        return None
    return (H * (math.sqrt(float(d)) / frob)).astype(np.float64)


# ---------------------------------------------------------------------------
# Metrics, Bootstrap, Holm Adjustment, Wilson CI
# ---------------------------------------------------------------------------


def eval_map_metrics(
    H: Optional[np.ndarray],
    M_true: np.ndarray,
    Z_queries: Optional[np.ndarray] = None,
    deferred: bool = False,
) -> Dict[str, Any]:
    d = M_true.shape[0]
    if deferred or H is None or not np.all(np.isfinite(H)):
        return {
            "finite": False,
            "deferred": bool(deferred),
            "relF": None,
            "nMSE": None,
            "op_err": None,
            "bounded_loss": 1.0,
            "exec_qualified": False,
            "full_competent": False,
            "query_rel_rms": None,
        }
    diff = H - M_true
    relF = float(np.linalg.norm(diff, ord="fro") / math.sqrt(float(d)))
    op_err = float(np.linalg.norm(diff, ord=2))
    nmse = float(relF * relF)
    bloss = float(min(nmse, 1.0))
    res = {
        "finite": True,
        "deferred": False,
        "relF": relF,
        "nMSE": nmse,
        "op_err": op_err,
        "bounded_loss": bloss,
        "exec_qualified": bool(relF <= 0.10),
        "full_competent": bool(relF <= 0.10 and op_err <= 0.10),
    }
    if Z_queries is not None:
        pred_q = H @ Z_queries
        true_q = M_true @ Z_queries
        denom = max(float(np.linalg.norm(true_q, ord="fro")), 1e-15)
        res["query_rel_rms"] = float(np.linalg.norm(pred_q - true_q, ord="fro") / denom)
    return res


def wilson_ci(k: int, n: int, z: float = 1.959963984540054) -> Tuple[float, float, float]:
    if n <= 0:
        return 0.0, 0.0, 0.0
    p = float(k) / float(n)
    z2 = z * z
    denom = 1.0 + z2 / float(n)
    center = (p + z2 / (2.0 * float(n))) / denom
    half = (z * math.sqrt((p * (1.0 - p) + z2 / (4.0 * float(n))) / float(n))) / denom
    return p, max(0.0, center - half), min(1.0, center + half)


def stratified_bootstrap_paired(
    a_by_fam: Dict[str, List[float]],
    b_by_fam: Dict[str, List[float]],
    contrast_id: str,
    n_boot: int = 2000,
) -> Dict[str, Any]:
    """Paired stratified bootstrap across F1..F5 whole-episode differences (A - B)."""
    rng = make_pcg64("STAT", "ALL", 0, 0, "stat_bootstrap", f"boot_{contrast_id}")
    fams = [f for f in FAMILIES if f in a_by_fam and len(a_by_fam[f]) > 0]
    diffs_by_fam = {
        f: np.asarray(a_by_fam[f], dtype=np.float64) - np.asarray(b_by_fam[f], dtype=np.float64)
        for f in fams
    }
    all_diffs = np.concatenate([diffs_by_fam[f] for f in fams])
    obs_mean = float(np.mean(all_diffs))
    obs_median = float(np.median(all_diffs))
    tot_n = int(all_diffs.size)

    boot_means = np.empty(n_boot, dtype=np.float64)
    for b_idx in range(n_boot):
        parts = []
        for f in fams:
            arr = diffs_by_fam[f]
            idx = rng.integers(0, arr.size, size=arr.size)
            parts.append(arr[idx])
        boot_means[b_idx] = float(np.mean(np.concatenate(parts)))

    ci_lo = float(np.quantile(boot_means, 0.025))
    ci_hi = float(np.quantile(boot_means, 0.975))
    # Two-sided bootstrap p-value (centered) + sign proportion
    p_le0 = float((np.sum(boot_means <= 0.0) + 1.0) / (n_boot + 1.0))
    p_ge0 = float((np.sum(boot_means >= 0.0) + 1.0) / (n_boot + 1.0))
    p_two_sided = float(min(1.0, 2.0 * min(p_le0, p_ge0)))
    return {
        "contrast_id": contrast_id,
        "n_episodes": tot_n,
        "n_boot": n_boot,
        "mean_diff_A_minus_B": obs_mean,
        "median_diff_A_minus_B": obs_median,
        "mean_A": float(np.mean(np.concatenate([np.asarray(a_by_fam[f]) for f in fams]))),
        "mean_B": float(np.mean(np.concatenate([np.asarray(b_by_fam[f]) for f in fams]))),
        "ci95_low": ci_lo,
        "ci95_high": ci_hi,
        "boot_p_two_sided": p_two_sided,
        "win_frac_A_lt_B": float(np.mean(all_diffs < 0.0)),
        "family_mean_diffs": {f: float(np.mean(diffs_by_fam[f])) for f in fams},
    }


def holm_adjust(pvals: Sequence[float]) -> List[float]:
    m = len(pvals)
    if m == 0:
        return []
    indexed = sorted(enumerate(pvals), key=lambda x: x[1])
    adjusted = [0.0] * m
    running_max = 0.0
    for rank, (orig_idx, p) in enumerate(indexed):
        val = min(1.0, float(p) * float(m - rank))
        running_max = max(running_max, val)
        adjusted[orig_idx] = running_max
    return adjusted


def quantile_summary(vals: Sequence[float]) -> Dict[str, Any]:
    arr = np.asarray(vals, dtype=np.float64)
    if arr.size == 0:
        return {"n": 0, "mean": None, "median": None, "p95": None, "min": None, "max": None}
    return {
        "n": int(arr.size),
        "mean": float(np.mean(arr)),
        "median": float(np.median(arr)),
        "p95": float(np.quantile(arr, 0.95)),
        "min": float(np.min(arr)),
        "max": float(np.max(arr)),
    }
