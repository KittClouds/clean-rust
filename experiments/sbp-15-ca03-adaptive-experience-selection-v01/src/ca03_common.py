"""CA-3 Common Utilities: Win32 Priority & RSS Monitor, Keyed PCG64 RNG, GF(2) Linear Algebra,
Continuous Geometry, Statistical Estimators, Exposure Ledger, and Checked Serialization.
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
import gzip
import hashlib
import json
import math
import pathlib
import threading
import time
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple

import mpmath
import numpy as np

mpmath.mp.dps = 50

CAMPAIGN_ID = "sbp-15-ca03-adaptive-experience-selection-v01"
FAMILIES = ["F1", "F2", "F3", "F4", "F5"]
CA3_DEV_SEEDS = [13111, 13222, 13333]
CA3_EVAL_SEEDS = {"F1": 127101, "F2": 128202, "F3": 129303, "F4": 130404, "F5": 131505}

TOPOLOGY_ADJACENT = "ADJACENT_FACTOR"
TOPOLOGY_CUMULATIVE = "CUMULATIVE_PRODUCT"
TOPOLOGY_ADDRESS_BASIS = "ADDRESS_BASIS"
VALID_TOPOLOGIES = {TOPOLOGY_ADJACENT, TOPOLOGY_CUMULATIVE, TOPOLOGY_ADDRESS_BASIS}

BELOW_NORMAL_PRIORITY_CLASS = 0x00004000
TWO_MIB = 2 * 1024 * 1024
CLEAN_TOL = 1e-7
RCOND_FIXED = 1e-12


class _PROCESS_MEMORY_COUNTERS(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.c_ulong),
        ("PageFaultCount", ctypes.c_ulong),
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
        ("dwLength", ctypes.c_ulong),
        ("dwMemoryLoad", ctypes.c_ulong),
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
    k32 = ctypes.windll.kernel32
    k32.GetCurrentProcess.restype = ctypes.c_void_p
    k32.GetPriorityClass.argtypes = [ctypes.c_void_p]
    k32.GetPriorityClass.restype = ctypes.c_ulong
    k32.SetPriorityClass.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
    k32.SetPriorityClass.restype = ctypes.c_int
    k32.K32GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(_PROCESS_MEMORY_COUNTERS), ctypes.c_ulong]
    k32.K32GetProcessMemoryInfo.restype = ctypes.c_int
    k32.GlobalMemoryStatusEx.argtypes = [ctypes.POINTER(_MEMORYSTATUSEX)]
    k32.GlobalMemoryStatusEx.restype = ctypes.c_int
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
    """Tracks physical RSS <= 0.8s, child OS high-water peaks, and algorithmic buffer lifetimes."""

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

        self._thread = threading.Thread(target=_loop, daemon=True, name="ca03-rss-sampler")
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
            "measurement_class": "sampled_physical",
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


def canonical_json_bytes(obj: Any) -> bytes:
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), allow_nan=False).encode("utf-8")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()


def make_pcg64(
    split: str,
    family: str,
    seed: int,
    episode: int,
    world: str,
    stream: str,
    campaign: str = CAMPAIGN_ID,
) -> np.random.Generator:
    key_obj = {
        "campaign": str(campaign),
        "split": str(split),
        "family": str(family),
        "seed": int(seed),
        "episode": int(episode),
        "world": str(world),
        "stream": str(stream),
    }
    digest = hashlib.sha256(canonical_json_bytes(key_obj)).digest()
    seed_int = int.from_bytes(digest[:8], "big", signed=False)
    return np.random.Generator(np.random.PCG64(seed_int))


def append_exposure_event(
    ledger_path: pathlib.Path,
    split: str,
    stage: str,
    cell: str,
    world: str,
    count: int,
    details: Optional[Dict[str, Any]] = None,
) -> None:
    prev_hash = ""
    if ledger_path.exists():
        lines = ledger_path.read_text(encoding="utf-8").splitlines()
        if lines:
            prev_hash = json.loads(lines[-1])["entry_sha256"]
    rec = {
        "ts_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "campaign": CAMPAIGN_ID,
        "split": split,
        "stage": stage,
        "cell": cell,
        "world": world,
        "count": int(count),
        "details": details or {},
        "prev_sha256": prev_hash,
    }
    rec["entry_sha256"] = sha256_bytes(canonical_json_bytes(rec))
    ledger_path.parent.mkdir(parents=True, exist_ok=True)
    with ledger_path.open("a", encoding="utf-8") as f:
        f.write(json.dumps(rec, separators=(",", ":")) + "\n")


def write_json_checked(path: pathlib.Path, obj: Any, max_bytes: int = TWO_MIB) -> Dict[str, Any]:
    raw = json.dumps(obj, indent=2, allow_nan=False).encode("utf-8")
    if len(raw) > max_bytes:
        raise ValueError(f"JSON file {path} exceeds {max_bytes} bytes ({len(raw)} bytes)")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(raw)
    return {"path": str(path), "bytes": len(raw), "sha256": sha256_bytes(raw)}


def write_jsonl(path: pathlib.Path, records: Iterable[Dict[str, Any]], max_bytes: int = 16 * TWO_MIB) -> Dict[str, Any]:
    raw = "".join(json.dumps(r, separators=(",", ":"), allow_nan=False) + "\n" for r in records).encode("utf-8")
    if len(raw) > max_bytes:
        raise ValueError(f"JSONL file {path} exceeds {max_bytes} bytes ({len(raw)} bytes)")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(raw)
    return {"path": str(path), "bytes": len(raw), "sha256": sha256_bytes(raw)}


# ---------------------------------------------------------------------------
# Exact GF(2) Linear Algebra & Basis Helpers (Bitmask & uint8 matrix ops)
# ---------------------------------------------------------------------------

def vec_to_int_gf2(v: Sequence[int]) -> int:
    m = 0
    for j, bit in enumerate(v):
        if int(bit) & 1:
            m |= (1 << j)
    return m


def int_to_vec_gf2(mask: int, d: int) -> np.ndarray:
    return np.array([(mask >> j) & 1 for j in range(d)], dtype=np.uint8)


def gf2_rank_int_list(vecs: Sequence[int]) -> int:
    basis: List[int] = []
    for x in vecs:
        v = int(x)
        for b in basis:
            msb = b.bit_length() - 1
            if (v >> msb) & 1:
                v ^= b
        if v:
            basis.append(v)
            basis.sort(reverse=True)
    return len(basis)


def gf2_rref_rows(M: np.ndarray) -> Tuple[np.ndarray, int]:
    """Computes row-reduced echelon form over GF(2) and rank for uint8 matrix."""
    A = (np.asarray(M, dtype=np.uint8) & 1).copy()
    m, n = A.shape
    r = 0
    for c in range(n):
        piv = -1
        for i in range(r, m):
            if A[i, c]:
                piv = i
                break
        if piv == -1:
            continue
        if piv != r:
            A[[r, piv]] = A[[piv, r]]
        for i in range(m):
            if i != r and A[i, c]:
                A[i] ^= A[r]
        r += 1
        if r == m:
            break
    return A, r


def gf2_inv(W: np.ndarray) -> Optional[np.ndarray]:
    """Exact inverse of d x d binary matrix over GF(2), returns None if singular."""
    W = np.asarray(W, dtype=np.uint8) & 1
    d = W.shape[0]
    aug = np.hstack([W, np.eye(d, dtype=np.uint8)])
    rref, r = gf2_rref_rows(aug)
    if r < d or not np.array_equal(rref[:, :d], np.eye(d, dtype=np.uint8)):
        return None
    return (rref[:, d:] & 1).copy()


def gf2_solve_right(X: np.ndarray, Y: np.ndarray) -> Tuple[Optional[np.ndarray], bool]:
    """Solves W @ X = Y (mod 2) i.e. X^T @ W^T = Y^T. Returns (W_hat, unique_full_rank)."""
    X = np.asarray(X, dtype=np.uint8) & 1
    Y = np.asarray(Y, dtype=np.uint8) & 1
    d, n = X.shape
    if n < d:
        return None, False
    # X^T (n x d) @ W^T (d x d) = Y^T (n x d)
    aug = np.hstack([X.T, Y.T])
    rref, r = gf2_rref_rows(aug)
    if r < d or not np.array_equal(rref[:d, :d], np.eye(d, dtype=np.uint8)):
        return None, False
    # Check consistency if overdetermined
    if np.any(rref[d:, d:]):
        return None, False
    WT = (rref[:d, d:] & 1)
    return WT.T.copy(), True


def sample_gl_gf2(rng: np.random.Generator, d: int) -> np.ndarray:
    """Uniform random invertible matrix in GL(d, 2) by independent uniform row rejection."""
    rows: List[int] = []
    basis: List[int] = []
    full = 1 << d
    while len(rows) < d:
        r_int = int(rng.integers(1, full))
        v = r_int
        for b in basis:
            msb = b.bit_length() - 1
            if (v >> msb) & 1:
                v ^= b
        if v != 0:
            rows.append(r_int)
            basis.append(v)
            basis.sort(reverse=True)
    return np.vstack([int_to_vec_gf2(r, d) for r in rows]).astype(np.uint8)


def gf2_span_complement_basis(h_vec: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    """Deterministic RREF basis of hyperplane S = {x: h^T x = 0 mod 2} (`d x (d-1)`) and one witness outside S."""
    h = (np.asarray(h_vec, dtype=np.uint8) & 1).reshape(-1)
    d = len(h)
    piv = int(np.argmax(h))  # first index where h[piv] == 1
    cols: List[np.ndarray] = []
    for j in range(d):
        if j == piv:
            continue
        col = np.zeros(d, dtype=np.uint8)
        col[j] = 1
        col[piv] = h[j]
        cols.append(col)
    S_basis = np.column_stack(cols).astype(np.uint8)
    out = np.zeros(d, dtype=np.uint8)
    out[piv] = 1
    return S_basis, out


# ---------------------------------------------------------------------------
# Continuous Geometry, Solvers, Statistical Helpers
# ---------------------------------------------------------------------------

def sign_corrected_qr(G: np.ndarray) -> np.ndarray:
    Q, R = np.linalg.qr(G)
    s = np.sign(np.diag(R))
    s[s == 0.0] = 1.0
    return Q * s[None, :]


def spectrum_vector(d: int, cond: float) -> np.ndarray:
    if cond <= 1.0:
        return np.ones(d, dtype=np.float64)
    return np.geomspace(1.0, 1.0 / float(cond), d).astype(np.float64)


def chi2_ppf(q: float, df: int) -> float:
    p = mpmath.mpf(q)
    a = mpmath.mpf(df) / 2
    target = mpmath.gamma(a) * p
    lo = mpmath.mpf(0.0)
    hi = mpmath.mpf(df) + 20.0 * mpmath.sqrt(df) + 100.0
    while mpmath.gammainc(a, 0, hi) < target:
        hi *= 2
    for _ in range(90):
        mid = (lo + hi) / 2
        if mpmath.gammainc(a, 0, mid) < target:
            lo = mid
        else:
            hi = mid
    return float(hi)


def svd_solve_right(A: np.ndarray, Y: np.ndarray, rcond: float = RCOND_FIXED) -> Tuple[Optional[np.ndarray], bool, Dict[str, Any]]:
    if A.size == 0 or A.shape[1] < A.shape[0]:
        return None, False, {"reason": "underdetermined", "smin": 0.0, "cond": float("inf")}
    sv = np.linalg.svd(A, compute_uv=False)
    smax = float(sv[0]) if len(sv) else 0.0
    smin = float(sv[-1]) if len(sv) else 0.0
    if smax <= 0.0 or smin <= rcond * smax:
        return None, False, {"reason": "rank_deficient", "smax": smax, "smin": smin, "cond": float("inf")}
    H_T, *_ = np.linalg.lstsq(A.T, Y.T, rcond=None)
    return H_T.T.astype(np.float64), True, {"reason": "ok", "smax": smax, "smin": smin, "cond": float(smax / max(smin, 1e-15))}


def weak_direction_deterministic_tie(A: np.ndarray) -> Tuple[np.ndarray, Dict[str, Any]]:
    U, s, _ = np.linalg.svd(A, full_matrices=True)
    d = A.shape[0]
    s_eff = np.zeros(d, dtype=np.float64)
    s_eff[: len(s)] = s
    smin = float(s_eff[-1])
    smax = float(s_eff[0]) if d else 0.0
    v = U[:, -1].copy()
    idx = int(np.argmax(np.abs(v)))
    if v[idx] < 0.0:
        v = -v
    v /= max(float(np.linalg.norm(v)), 1e-15)
    return v.astype(np.float64), {"smin": smin, "cond": float(smax / max(smin, 1e-15))}


def eval_map_metrics(
    H_hat: Optional[np.ndarray],
    M_true: np.ndarray,
    Z_query: Optional[np.ndarray] = None,
    deferred: bool = False,
    lawful_evidence: bool = True,
    complete_domain: bool = True,
) -> Dict[str, Any]:
    if deferred or H_hat is None or not np.all(np.isfinite(H_hat)):
        return {
            "deferred": True, "relF": 1.0, "rel_op": 1.0, "bounded_loss": 1.0,
            "full_competent": False, "clean_competent": False,
            "lawful_evidence": lawful_evidence, "complete_domain": complete_domain,
        }
    err = H_hat - M_true
    norm_m = float(np.linalg.norm(M_true, ord="fro"))
    op_m = float(np.linalg.norm(M_true, ord=2))
    relF = float(np.linalg.norm(err, ord="fro") / max(norm_m, 1e-15))
    rel_op = float(np.linalg.norm(err, ord=2) / max(op_m, 1e-15))
    out_rel = None
    if Z_query is not None:
        out_rel = float(np.linalg.norm(err @ Z_query, ord="fro") / max(float(np.linalg.norm(M_true @ Z_query, ord="fro")), 1e-15))
    bounded = min(relF * relF, 1.0)
    full_comp = bool(relF <= 0.1 and rel_op <= 0.1 and lawful_evidence and complete_domain)
    clean_comp = bool(relF <= CLEAN_TOL and rel_op <= CLEAN_TOL and lawful_evidence and complete_domain)
    return {
        "deferred": False, "relF": relF, "rel_op": rel_op, "out_rel": out_rel,
        "bounded_loss": bounded, "full_competent": full_comp, "clean_competent": clean_comp,
        "lawful_evidence": lawful_evidence, "complete_domain": complete_domain,
    }


def wilson_ci(k: int, n: int, z: float = 1.959963984540054) -> Tuple[float, float, float]:
    if n <= 0:
        return 0.0, 0.0, 0.0
    p = k / n
    denom = 1.0 + (z * z) / n
    center = (p + (z * z) / (2.0 * n)) / denom
    half = (z * math.sqrt((p * (1.0 - p) + (z * z) / (4.0 * n)) / n)) / denom
    return p, max(0.0, center - half), min(1.0, center + half)


def stratified_bootstrap_paired(vals_a: Dict[str, List[float]], vals_b: Dict[str, List[float]], tag: str, n_boot: int = 2000) -> Dict[str, Any]:
    rng = make_pcg64("BOOT", "ALL", 20261203, 0, tag, "bootstrap")
    diffs: List[float] = []
    fams_present = [f for f in FAMILIES if vals_a.get(f) and vals_b.get(f)]
    if not fams_present:
        return {"mean_diff": 0.0, "ci95": [0.0, 0.0], "n_boot": 0}
    arr_a = {f: np.asarray(vals_a[f], dtype=np.float64) for f in fams_present}
    arr_b = {f: np.asarray(vals_b[f], dtype=np.float64) for f in fams_present}
    for _ in range(n_boot):
        boot_vals = []
        for f in fams_present:
            nf = len(arr_a[f])
            idx = rng.integers(0, nf, size=nf)
            boot_vals.append(float(np.mean(arr_a[f][idx] - arr_b[f][idx])))
        diffs.append(float(np.mean(boot_vals)))
    all_a = np.concatenate([arr_a[f] for f in fams_present])
    all_b = np.concatenate([arr_b[f] for f in fams_present])
    return {
        "mean_diff": float(np.mean(all_a - all_b)),
        "ci95": [float(np.percentile(diffs, 2.5)), float(np.percentile(diffs, 97.5))],
        "n_boot": n_boot,
    }


def quantile_summary(vals: Sequence[float]) -> Dict[str, Any]:
    a = np.asarray(list(vals), dtype=np.float64)
    if len(a) == 0:
        return {"n": 0, "mean": None, "median": None, "iqr": None, "p90": None, "p95": None}
    return {
        "n": int(len(a)),
        "mean": float(np.mean(a)),
        "median": float(np.median(a)),
        "iqr": float(np.percentile(a, 75) - np.percentile(a, 25)),
        "p90": float(np.percentile(a, 90)),
        "p95": float(np.percentile(a, 95)),
    }


def generate_ca3_adjacent_world(
    split: str, family: str, fseed: int, ep_idx: int,
    d: int, K: int, n: int, kappa_M: float, kappa_X: float, sigma: float,
) -> Dict[str, Any]:
    """Generates fresh CA-3 paired ADJACENT_FACTOR chains with distinct CA-3 SHA-256 keys."""
    rng_M = make_pcg64(split, family, fseed, ep_idx, f"adj_d{d}_k{kappa_M}", "M_factors")
    Ms: List[np.ndarray] = []
    for _ in range(K):
        U = sign_corrected_qr(rng_M.standard_normal((d, d)))
        V = sign_corrected_qr(rng_M.standard_normal((d, d)))
        Ms.append((U * spectrum_vector(d, kappa_M)[None, :]) @ V.T)

    rng_X = make_pcg64(split, family, fseed, ep_idx, f"adj_d{d}_kx{kappa_X}", "support_X")
    sv_x = spectrum_vector(d, kappa_X)
    Xs: List[np.ndarray] = []
    for _ in range(K):
        Q = sign_corrected_qr(rng_X.standard_normal((d, d)))
        R = np.column_stack([sign_corrected_qr(rng_X.standard_normal((d, d))) for _ in range((n + d - 1) // d)])[:, :n]
        X = Q @ np.diag(sv_x) @ R
        Xs.append(X.astype(np.float64))

    rng_N = make_pcg64(split, family, fseed, ep_idx, f"adj_s{sigma}", "support_noise")
    Ys_adj: List[np.ndarray] = []
    Zs: List[np.ndarray] = []
    rng_Z = make_pcg64(split, family, fseed, ep_idx, "eval_Z", "eval_queries")
    for i in range(K):
        if i == 0:
            Y0 = Ms[0] @ Xs[0] + sigma * rng_N.standard_normal((d, n))
            Ys_adj.append(Y0)
        else:
            C_i = Ms[i] @ Ms[i - 1]
            Ys_adj.append(C_i @ Xs[i] + sigma * rng_N.standard_normal((d, n)))
        Z = rng_Z.standard_normal((d, 16))
        Z /= np.maximum(np.linalg.norm(Z, axis=0, keepdims=True), 1e-15)
        Zs.append(Z.astype(np.float64))

    return {"Ms": Ms, "Xs": Xs, "Ys_adj": Ys_adj, "Zs": Zs}


def sample_ca3_audit_slot_noise(split: str, family: str, fseed: int, ep_idx: int, stage: int, slot: int, d: int, sigma: float) -> np.ndarray:
    rng = make_pcg64(split, family, fseed, ep_idx, f"adj_s{stage}_slot{slot}", "audit_slot_noise")
    return (sigma * rng.standard_normal(d)).astype(np.float64)


def sample_ca3_random_unit_dir(split: str, family: str, fseed: int, ep_idx: int, stage: int, slot: int, d: int) -> np.ndarray:
    rng = make_pcg64(split, family, fseed, ep_idx, f"adj_s{stage}_slot{slot}", "random_audit_dir")
    v = rng.standard_normal(d)
    return (v / max(float(np.linalg.norm(v)), 1e-15)).astype(np.float64)
