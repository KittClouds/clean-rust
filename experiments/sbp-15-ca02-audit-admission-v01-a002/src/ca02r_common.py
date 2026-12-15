"""CA-2R shared utilities: single-process-thread CPU caps, Win32 priority/memory monitor,
real AllocationLifetimeLedger, monotone ExposureLedger, deterministic PCG64 paired streams,
exact chi2 quantiles, SVD/Ridge/TSVD solvers, and centered/cluster bootstrap stats.
"""
from __future__ import annotations

import os
import sys

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
for _env_k in (
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
    "VECLIB_MAXIMUM_THREADS",
):
    os.environ[_env_k] = "1"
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

CAMPAIGN_ID = "sbp-15-ca02-audit-admission-v01"
ATTEMPT_ID = "a002"
INHERITED_RNG_NAMESPACE = "sbp-15-ca02-acquired-geometry-v02"
SHARED_WORLD_KEY = "ca2r_paired_topology_v02"
PARENT_CA2_V01_RUN_KEY = "research:run:sbp-15-ca02-acquired-geometry-v01:firefly17-ca02-20261203t1416z:a001"
PARENT_CA2R_A001_RUN_KEY = "research:run:sbp-15-ca02-acquired-geometry-v02:firefly17-ca02r-20261203t1445z:a001"
PARENT_STAGE_P_A001_RUN_KEY = "research:run:sbp-15-ca02-audit-admission-v01:firefly17-stagep-20261203t2120z:a001"
RCOND_FIXED = 1e-12
TWO_MIB = 2 * 1024 * 1024

TOPOLOGY_ADJACENT = "ADJACENT_FACTOR"
TOPOLOGY_CUMULATIVE = "CUMULATIVE_PRODUCT"
VALID_TOPOLOGIES = {TOPOLOGY_ADJACENT, TOPOLOGY_CUMULATIVE}

DEV_SEEDS = [10111, 10222, 10333]
EVAL_FAMILY_SEEDS = {
    "F1": 107101,
    "F2": 108202,
    "F3": 109303,
    "F4": 110404,
    "F5": 111505,
}
FAMILIES = ["F1", "F2", "F3", "F4", "F5"]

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
        return {"platform": os.name, "priority_verified": False, "priority_class_hex": None}
    h = k32.GetCurrentProcess()
    ok = bool(k32.SetPriorityClass(h, BELOW_NORMAL_PRIORITY_CLASS))
    actual = int(k32.GetPriorityClass(h))
    return {
        "platform": "windows",
        "set_ok": ok,
        "priority_class_hex": hex(actual),
        "priority_verified": (actual == BELOW_NORMAL_PRIORITY_CLASS),
        "env_thread_caps": {
            "CUDA_VISIBLE_DEVICES": os.environ.get("CUDA_VISIBLE_DEVICES"),
            "OMP_NUM_THREADS": os.environ.get("OMP_NUM_THREADS"),
            "MKL_NUM_THREADS": os.environ.get("MKL_NUM_THREADS"),
            "OPENBLAS_NUM_THREADS": os.environ.get("OPENBLAS_NUM_THREADS"),
            "NUMEXPR_NUM_THREADS": os.environ.get("NUMEXPR_NUM_THREADS"),
        },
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
    """Monitors RSS <= 1s, OS high-water peaks across child IPC processes, and actual owned allocations."""

    def __init__(self, sample_interval_s: float = 0.5) -> None:
        self.sample_interval_s = float(sample_interval_s)
        self.priority_info = enforce_below_normal_priority()
        self.host_startup = query_host_memory()
        if self.host_startup.get("ok") and not self.host_startup.get("avail_ge_2gib", True):
            raise RuntimeError(f"Host available RAM below 2 GiB safety floor: {self.host_startup}")
        self.samples: List[Dict[str, Any]] = []
        self.child_peaks: List[Dict[str, Any]] = []
        self.stage_events: List[Dict[str, Any]] = []
        self.allocations: List[Dict[str, Any]] = []
        self._active_allocs: Dict[str, int] = {}
        self._live_bytes = 0
        self._peak_live_bytes = 0
        self._max_live_count = 0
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

        self._thread = threading.Thread(target=_loop, daemon=True, name="ca02r-rss-sampler")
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
            "measurement_class": "sampled",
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
                "measurement_class": "os_process_high_water",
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

    def alloc_acquire(self, alloc_id: str, owner: str, byte_est: int) -> None:
        now = time.perf_counter() - self.t0_wall
        with self._lock:
            self._active_allocs[alloc_id] = int(byte_est)
            self._live_bytes += int(byte_est)
            if self._live_bytes > self._peak_live_bytes:
                self._peak_live_bytes = self._live_bytes
            if len(self._active_allocs) > self._max_live_count:
                self._max_live_count = len(self._active_allocs)
            self.allocations.append({
                "alloc_id": alloc_id,
                "owner": owner,
                "action": "acquire",
                "t_wall_s": round(now, 6),
                "bytes": int(byte_est),
                "live_bytes_after": self._live_bytes,
                "measurement_class": "tracked_algorithmic_allocation",
            })

    def alloc_release(self, alloc_id: str, owner: str) -> None:
        now = time.perf_counter() - self.t0_wall
        with self._lock:
            b = self._active_allocs.pop(alloc_id, 0)
            self._live_bytes = max(0, self._live_bytes - b)
            self.allocations.append({
                "alloc_id": alloc_id,
                "owner": owner,
                "action": "release",
                "t_wall_s": round(now, 6),
                "bytes": int(b),
                "live_bytes_after": self._live_bytes,
                "measurement_class": "tracked_algorithmic_allocation",
            })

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
                "allocation_stats": {
                    "event_count": len(self.allocations),
                    "max_concurrent_allocations": self._max_live_count,
                    "peak_tracked_bytes": self._peak_live_bytes,
                    "unreleased_live_bytes": self._live_bytes,
                    "unreleased_ids": sorted(self._active_allocs.keys()),
                },
                "measurement_taxonomy": {
                    "periodic_samples": "sampled_physical",
                    "parent_os_peak_wss_bytes": "os_process_high_water",
                    "child_processes": "os_process_high_water",
                    "conservative_process_tree_peak_bytes": "conservative_process_tree_bound",
                    "allocation_stats": "tracked_algorithmic_allocation",
                },
                "stages": list(self.stage_events),
            }


def append_exposure_event(
    ledger_path: pathlib.Path,
    split: str,
    stage: str,
    cell_id: str,
    topology: str,
    n_episodes: int,
    seed_population: Optional[Any] = None,
) -> None:
    """Monotone append-only exposure ledger. Never reset or truncated."""
    ledger_path.parent.mkdir(parents=True, exist_ok=True)
    rec = {
        "ts_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "campaign": CAMPAIGN_ID,
        "attempt": ATTEMPT_ID,
        "rng_generator_namespace": INHERITED_RNG_NAMESPACE,
        "split": split,
        "stage": stage,
        "cell_id": cell_id,
        "topology": topology,
        "n_episodes": int(n_episodes),
        "seed_population": seed_population,
    }
    line = json.dumps(rec, separators=(",", ":"), sort_keys=True, ensure_ascii=True) + "\n"
    with open(ledger_path, "a", encoding="utf-8") as fh:
        fh.write(line)


# ---------------------------------------------------------------------------
# Canonical JSON, Hashing, File Writers & Deterministic PCG64 Streams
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
    campaign: str = INHERITED_RNG_NAMESPACE,
) -> np.random.Generator:
    payload = [campaign, str(split), str(family), int(seed_val), int(episode), str(world), str(stream)]
    digest = hashlib.sha256(canonical_json_bytes(payload)).digest()
    seed_u64 = int.from_bytes(digest[:8], "big", signed=False)
    return np.random.Generator(np.random.PCG64(seed_u64))


def write_json_checked(path: pathlib.Path, obj: Any, max_bytes: int = TWO_MIB) -> Dict[str, Any]:
    raw = json.dumps(obj, indent=2, sort_keys=True, ensure_ascii=True).encode("utf-8")
    if len(raw) > max_bytes:
        raw_compact = json.dumps(obj, separators=(",", ":"), sort_keys=True, ensure_ascii=True).encode("utf-8")
        if len(raw_compact) > max_bytes:
            raise ValueError(f"JSON {path} exceeds 2 MiB: {len(raw_compact)} bytes")
        raw = raw_compact
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(raw)
    return {"path": str(path), "bytes": len(raw), "sha256": sha256_bytes(raw)}


def write_jsonl(path: pathlib.Path, records: Iterable[Dict[str, Any]], max_bytes: int = 8 * TWO_MIB) -> Dict[str, Any]:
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
    return {"path": str(path), "compressed_bytes": path.stat().st_size, "rows": len(lines), "sha256": sha256_file(path)}


# ---------------------------------------------------------------------------
# Exogenous Target, Support, Noise, and Dual-Topology Builders
# ---------------------------------------------------------------------------


def sign_corrected_qr(G: np.ndarray) -> np.ndarray:
    Q, R = np.linalg.qr(G, mode="reduced")
    signs = np.where(np.diag(R) >= 0.0, 1.0, -1.0)
    return (Q * signs[None, :]).astype(np.float64)


def spectrum_vector(d: int, cond: float) -> np.ndarray:
    if d == 1:
        return np.array([1.0], dtype=np.float64)
    j = np.arange(d, dtype=np.float64)
    s = float(cond) ** (-j / float(d - 1))
    return (s * (math.sqrt(float(d)) / float(np.linalg.norm(s)))).astype(np.float64)


def sylvester_hadamard_normalized(d: int) -> np.ndarray:
    H = np.array([[1.0]], dtype=np.float64)
    while H.shape[0] < d:
        H = np.block([[H, H], [H, -H]])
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
        return sign_corrected_qr(rng.standard_normal((d, d)))
    raise ValueError(f"Unknown family {family}")


def build_support_X(Q: np.ndarray, d: int, m: int, kx: float, family: str) -> np.ndarray:
    t = spectrum_vector(d, kx)
    X = np.tile(Q * t[None, :], (1, m)).astype(np.float64)
    if family == "F2":
        X = X[:, ::-1].copy()
    return X


def sample_factors_M(
    split: str,
    family: str,
    family_seed: int,
    episode: int,
    d: int,
    K: int,
    kappa: float,
    world: str = SHARED_WORLD_KEY,
    singular_rank_m0: Optional[int] = None,
) -> List[np.ndarray]:
    """Draws exogenous M_0..M_{K-1} independent of topology."""
    s_base = spectrum_vector(d, kappa)
    Ms: List[np.ndarray] = []
    for i in range(K):
        rng_u = make_pcg64(split, family, family_seed, episode, world, f"factor_U_s{i}_d{d}")
        rng_v = make_pcg64(split, family, family_seed, episode, world, f"factor_V_s{i}_d{d}")
        U = sign_corrected_qr(rng_u.standard_normal((d, d)))
        V = sign_corrected_qr(rng_v.standard_normal((d, d)))
        s_i = s_base.copy()
        if i == 0 and singular_rank_m0 is not None and singular_rank_m0 < d:
            s_i[singular_rank_m0:] = 0.0
            nrm = float(np.linalg.norm(s_i))
            if nrm > 0.0:
                s_i = s_i * (math.sqrt(float(d)) / nrm)
        Ms.append(((U * s_i[None, :]) @ V.T).astype(np.float64))
    return Ms


def build_adjacent_products(Ms: List[np.ndarray]) -> List[np.ndarray]:
    """P[0] = M[0], P[i] = M[i] @ M[i-1] (CA-2R primary ADJACENT_FACTOR topology)."""
    Ps = [Ms[0].copy()]
    for i in range(1, len(Ms)):
        Ps.append((Ms[i] @ Ms[i - 1]).astype(np.float64))
    return Ps


def build_cumulative_products(Ms: List[np.ndarray]) -> List[np.ndarray]:
    """C[0] = M[0], C[i] = M[i] @ C[i-1] (paired CUMULATIVE_PRODUCT comparator topology)."""
    Cs = [Ms[0].copy()]
    for i in range(1, len(Ms)):
        Cs.append((Ms[i] @ Cs[-1]).astype(np.float64))
    return Cs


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
    rng = make_pcg64(split, family, family_seed, episode, world, f"noise_std_s{stage_idx}_d{d}")
    return (float(sigma) * rng.standard_normal((d, 4 * d))[:, :n]).astype(np.float64)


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
    return (v / max(nrm, 1e-15)).astype(np.float64)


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
    return sign_corrected_qr(rng.standard_normal((d, d))), sign_corrected_qr(rng.standard_normal((d, d)))


# ---------------------------------------------------------------------------
# Chi2 Exact Quantile + Solvers + Metrics + Centered/Cluster Bootstrap
# ---------------------------------------------------------------------------

_CHI2_CACHE: Dict[Tuple[float, int], float] = {}


def chi2_ppf(q: float, df: int) -> float:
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


def svd_solve_right(A: np.ndarray, Y: np.ndarray, rcond: float = RCOND_FIXED) -> Tuple[Optional[np.ndarray], bool, Dict[str, Any]]:
    if not (np.all(np.isfinite(A)) and np.all(np.isfinite(Y))):
        return None, False, {"reason": "nonfinite_input"}
    d = A.shape[0]
    U, sv, Vt = np.linalg.svd(A, full_matrices=False)
    if sv.size < d or sv[0] <= 0.0 or sv[-1] <= rcond * sv[0]:
        return None, False, {
            "reason": "rank_deficient",
            "smax": float(sv[0]) if sv.size else 0.0,
            "smin": float(sv[-1]) if sv.size else 0.0,
            "sv": [float(v) for v in sv],
        }
    pinv_A = (Vt.T * (1.0 / sv)[None, :]) @ U.T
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
        B_hat = np.linalg.solve(reg, A @ Y.T).T.astype(np.float64)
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
    B_hat = (Y @ Vt_r.T @ ((1.0 / sv_r)[:, None] * U_r.T)).astype(np.float64)
    return B_hat, r, U_r, {
        "reason": "ok" if r == d else "partial_rank",
        "kept_rank": r,
        "coverage_frac": float(r) / float(d),
        "smax": float(sv[0]),
        "smin_kept": float(sv_r[-1]),
        "sv": [float(v) for v in sv],
    }


def norm_project_sqrt_d(H: Optional[np.ndarray]) -> Optional[np.ndarray]:
    if H is None or not np.all(np.isfinite(H)):
        return None
    frob = float(np.linalg.norm(H, ord="fro"))
    if frob <= 1e-15:
        return None
    return (H * (math.sqrt(float(H.shape[0])) / frob)).astype(np.float64)


def eval_map_metrics(
    H: Optional[np.ndarray],
    M_true: np.ndarray,
    Z_queries: Optional[np.ndarray] = None,
    deferred: bool = False,
    norm_denom: Optional[float] = None,
    lawful_evidence: bool = True,
    complete_domain: bool = True,
) -> Dict[str, Any]:
    d = M_true.shape[0]
    denom = math.sqrt(float(d)) if norm_denom is None else max(float(norm_denom), 1e-15)
    if deferred or H is None or not np.all(np.isfinite(H)):
        return {
            "finite": False,
            "deferred": bool(deferred),
            "lawful_evidence": bool(lawful_evidence),
            "complete_domain": bool(complete_domain),
            "relF": None,
            "nMSE": None,
            "op_err": None,
            "bounded_loss": 1.0,
            "exec_qualified": False,
            "full_competent": False,
            "query_rel_rms": None,
        }
    diff = H - M_true
    relF = float(np.linalg.norm(diff, ord="fro") / denom)
    op_err = float(np.linalg.norm(diff, ord=2))
    nmse = float(relF * relF)
    res = {
        "finite": True,
        "deferred": False,
        "lawful_evidence": bool(lawful_evidence),
        "complete_domain": bool(complete_domain),
        "relF": relF,
        "nMSE": nmse,
        "op_err": op_err,
        "bounded_loss": float(min(nmse, 1.0)),
        "exec_qualified": bool(relF <= 0.10 and complete_domain and lawful_evidence),
        "full_competent": bool(relF <= 0.10 and op_err <= 0.10 and complete_domain and lawful_evidence),
    }
    if Z_queries is not None:
        pred_q = H @ Z_queries
        true_q = M_true @ Z_queries
        qden = max(float(np.linalg.norm(true_q, ord="fro")), 1e-15)
        res["query_rel_rms"] = float(np.linalg.norm(pred_q - true_q, ord="fro") / qden)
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
    """Paired stratified bootstrap across family blocks with properly CENTERED two-sided bootstrap p."""
    rng = make_pcg64("STAT", "ALL", 0, 0, "stat_bootstrap_ca2r", f"boot_{contrast_id}")
    fams = [f for f in FAMILIES if f in a_by_fam and len(a_by_fam[f]) > 0]
    diffs_by_fam = {
        f: np.asarray(a_by_fam[f], dtype=np.float64) - np.asarray(b_by_fam[f], dtype=np.float64)
        for f in fams
    }
    all_diffs = np.concatenate([diffs_by_fam[f] for f in fams])
    obs_mean = float(np.mean(all_diffs))
    obs_median = float(np.median(all_diffs))

    boot_means = np.empty(n_boot, dtype=np.float64)
    for b_idx in range(n_boot):
        parts = [diffs_by_fam[f][rng.integers(0, diffs_by_fam[f].size, size=diffs_by_fam[f].size)] for f in fams]
        boot_means[b_idx] = float(np.mean(np.concatenate(parts)))

    ci_lo = float(np.quantile(boot_means, 0.025))
    ci_hi = float(np.quantile(boot_means, 0.975))
    centered_null = np.abs(boot_means - obs_mean)
    p_centered = float((np.sum(centered_null >= abs(obs_mean) - 1e-18) + 1.0) / (n_boot + 1.0)) if abs(obs_mean) > 0 else 1.0
    return {
        "contrast_id": contrast_id,
        "n_episodes": int(all_diffs.size),
        "n_boot": n_boot,
        "mean_diff_A_minus_B": obs_mean,
        "median_diff_A_minus_B": obs_median,
        "mean_A": float(np.mean(np.concatenate([np.asarray(a_by_fam[f]) for f in fams]))),
        "mean_B": float(np.mean(np.concatenate([np.asarray(b_by_fam[f]) for f in fams]))),
        "ci95_low": ci_lo,
        "ci95_high": ci_hi,
        "centered_boot_p": p_centered,
        "win_frac_A_lt_B": float(np.mean(all_diffs < 0.0)),
        "family_mean_diffs": {f: float(np.mean(diffs_by_fam[f])) for f in fams},
    }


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


def weak_direction_deterministic_tie(A: np.ndarray) -> Tuple[np.ndarray, Dict[str, Any]]:
    """Selects weakest left singular vector with deterministic canonical tie-break when subspace nearly degenerate."""
    U, sv, _ = np.linalg.svd(A, full_matrices=False)
    d = A.shape[0]
    if sv.size < d:
        # Missing row space -> pick canonical e_j maximizing norm of projection onto nullspace (I - U U^T)
        P_null = np.eye(d, dtype=np.float64) - U @ U.T
        norms = np.linalg.norm(P_null, axis=0)
        j = int(np.argmax(norms))
        v = P_null[:, j] / max(float(norms[j]), 1e-15)
        return v.astype(np.float64), {"degenerate_tie": True, "canon_idx": j}
    # Check near-tie between smallest singular values
    smin = float(sv[-1])
    tied = sv <= smin * (1.0 + 1e-12) + 1e-15
    if int(np.sum(tied)) > 1:
        U_sub = U[:, tied]
        P_sub = U_sub @ U_sub.T
        norms = np.linalg.norm(P_sub, axis=0)
        j = int(np.argmax(norms))
        v = P_sub[:, j] / max(float(norms[j]), 1e-15)
        return v.astype(np.float64), {"degenerate_tie": True, "tied_count": int(np.sum(tied)), "canon_idx": j}
    return U[:, -1].copy().astype(np.float64), {"degenerate_tie": False, "smin": smin}
