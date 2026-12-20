"""CA-4 shared infrastructure: CPU/RSS governance, keyed RNG, GF(2)/PD linear math, stats & chunked export."""
from __future__ import annotations

import os

for _var in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "NUMEXPR_NUM_THREADS", "VECLIB_MAXIMUM_THREADS"):
    os.environ[_var] = "1"
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"

import ctypes
import hashlib
import json
import math
import pathlib
import sys
import threading
import time
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

sys.dont_write_bytecode = True

CA4_CAMPAIGN_ID = "sbp-15-ca04-learning-to-teach-v01"
CA4_DEV_SEEDS = [101, 202, 303]
CA4_EVAL_SEEDS = [404, 505, 606]

BELOW_NORMAL_PRIORITY_CLASS = 0x00004000
MAX_COMPANION_BYTES = int(1.75 * 1024 * 1024)


def enforce_below_normal_priority() -> Dict[str, Any]:
    """Sets current Windows process priority to BELOW_NORMAL (0x4000) and verifies it."""
    if os.name != "nt":
        return {"platform": os.name, "priority_class": None, "enforced": False}
    from ctypes import wintypes
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.GetCurrentProcess.restype = wintypes.HANDLE
    k32.SetPriorityClass.argtypes = [wintypes.HANDLE, wintypes.DWORD]
    k32.SetPriorityClass.restype = wintypes.BOOL
    k32.GetPriorityClass.argtypes = [wintypes.HANDLE]
    k32.GetPriorityClass.restype = wintypes.DWORD

    handle = k32.GetCurrentProcess()
    ok = bool(k32.SetPriorityClass(handle, BELOW_NORMAL_PRIORITY_CLASS))
    actual = int(k32.GetPriorityClass(handle))
    return {
        "platform": "nt",
        "requested_hex": hex(BELOW_NORMAL_PRIORITY_CLASS),
        "actual_hex": hex(actual),
        "enforced": bool(ok and actual == BELOW_NORMAL_PRIORITY_CLASS),
    }


def _query_process_and_host_memory_bytes() -> Tuple[int, int]:
    """Returns (process_working_set_bytes, host_avail_phys_bytes) on Windows via ctypes."""
    if os.name != "nt":
        return 0, 0
    from ctypes import wintypes
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    k32.GetCurrentProcess.restype = wintypes.HANDLE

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
            ("ullTotalPhys", ctypes.c_ulonglong),
            ("ullAvailPhys", ctypes.c_ulonglong),
            ("ullTotalPageFile", ctypes.c_ulonglong),
            ("ullAvailPageFile", ctypes.c_ulonglong),
            ("ullTotalVirtual", ctypes.c_ulonglong),
            ("ullAvailVirtual", ctypes.c_ulonglong),
            ("ullAvailExtendedVirtual", ctypes.c_ulonglong),
        ]

    psapi.GetProcessMemoryInfo.argtypes = [wintypes.HANDLE, ctypes.POINTER(PROCESS_MEMORY_COUNTERS), wintypes.DWORD]
    psapi.GetProcessMemoryInfo.restype = wintypes.BOOL
    k32.GlobalMemoryStatusEx.argtypes = [ctypes.POINTER(MEMORYSTATUSEX)]
    k32.GlobalMemoryStatusEx.restype = wintypes.BOOL

    pmc = PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(pmc)
    proc_rss = 0
    if psapi.GetProcessMemoryInfo(k32.GetCurrentProcess(), ctypes.byref(pmc), pmc.cb):
        proc_rss = int(pmc.WorkingSetSize)
    ms = MEMORYSTATUSEX()
    ms.dwLength = ctypes.sizeof(ms)
    avail = 0
    if k32.GlobalMemoryStatusEx(ctypes.byref(ms)):
        avail = int(ms.ullAvailPhys)
    return proc_rss, avail


class ResourceLedgerMonitor:
    """Monitors RSS, host available RAM, child peaks, and allocation lifetimes at <= 0.8s."""

    def __init__(self, sample_interval_s: float = 0.8) -> None:
        self.sample_interval_s = float(sample_interval_s)
        self._lock = threading.Lock()
        self._stop = threading.Event()
        self._thread: Optional[threading.Thread] = None
        self.t0_wall = time.perf_counter()
        self.t0_cpu = time.process_time()
        self.peak_self_rss_bytes = 0
        self.peak_child_rss_bytes = 0
        self.peak_tree_rss_bytes = 0
        self.min_host_avail_bytes: Optional[int] = None
        self.samples: List[Dict[str, Any]] = []
        self.stages: List[Dict[str, Any]] = []
        self.allocs: Dict[str, Dict[str, Any]] = {}

    def _sample_once(self) -> None:
        rss, avail = _query_process_and_host_memory_bytes()
        with self._lock:
            self.peak_self_rss_bytes = max(self.peak_self_rss_bytes, rss)
            tree = rss + self.peak_child_rss_bytes
            self.peak_tree_rss_bytes = max(self.peak_tree_rss_bytes, tree)
            if avail > 0:
                if self.min_host_avail_bytes is None or avail < self.min_host_avail_bytes:
                    self.min_host_avail_bytes = avail
            if len(self.samples) < 2000:
                self.samples.append({
                    "t_s": round(time.perf_counter() - self.t0_wall, 3),
                    "self_rss_mib": round(rss / (1024 * 1024), 3),
                    "tree_peak_mib": round(self.peak_tree_rss_bytes / (1024 * 1024), 3),
                    "host_avail_gib": round(avail / (1024 ** 3), 3),
                })

    def start_background_sampler(self) -> None:
        self._sample_once()
        if self._thread is not None:
            return

        def _loop() -> None:
            while not self._stop.wait(self.sample_interval_s):
                self._sample_once()

        self._thread = threading.Thread(target=_loop, daemon=True, name="ca04-rss-monitor")
        self._thread.start()

    def stop_background_sampler(self) -> None:
        self._stop.set()
        if self._thread is not None:
            self._thread.join(timeout=2.0)
            self._thread = None
        self._sample_once()

    def record_child_peak(self, child_peak_bytes: int) -> None:
        with self._lock:
            self.peak_child_rss_bytes = max(self.peak_child_rss_bytes, int(child_peak_bytes))
            self.peak_tree_rss_bytes = max(
                self.peak_tree_rss_bytes,
                self.peak_self_rss_bytes + self.peak_child_rss_bytes,
            )

    def alloc_acquire(self, alloc_id: str, owner: str, est_bytes: int) -> None:
        with self._lock:
            self.allocs[alloc_id] = {
                "owner": owner,
                "est_bytes": int(est_bytes),
                "t_start": round(time.perf_counter() - self.t0_wall, 4),
                "released": False,
            }

    def alloc_release(self, alloc_id: str) -> None:
        with self._lock:
            if alloc_id in self.allocs:
                self.allocs[alloc_id]["t_end"] = round(time.perf_counter() - self.t0_wall, 4)
                self.allocs[alloc_id]["released"] = True

    def record_stage(self, name: str, wall_s: float, cpu_s: float, extra: Optional[Dict[str, Any]] = None) -> None:
        self._sample_once()
        with self._lock:
            row = {
                "stage": name,
                "wall_s": round(float(wall_s), 4),
                "cpu_s": round(float(cpu_s), 4),
                "peak_tree_mib": round(self.peak_tree_rss_bytes / (1024 * 1024), 3),
            }
            if extra:
                row.update(extra)
            self.stages.append(row)

    def snapshot_summary(self) -> Dict[str, Any]:
        self._sample_once()
        with self._lock:
            return {
                "total_wall_s": round(time.perf_counter() - self.t0_wall, 3),
                "total_cpu_s": round(time.process_time() - self.t0_cpu, 3),
                "peak_self_rss_mib": round(self.peak_self_rss_bytes / (1024 * 1024), 3),
                "peak_child_rss_mib": round(self.peak_child_rss_bytes / (1024 * 1024), 3),
                "peak_tree_rss_mib": round(self.peak_tree_rss_bytes / (1024 * 1024), 3),
                "min_host_avail_gib": (
                    round(self.min_host_avail_bytes / (1024 ** 3), 3)
                    if self.min_host_avail_bytes is not None
                    else None
                ),
                "sample_count": len(self.samples),
                "sample_interval_s": self.sample_interval_s,
                "active_unreleased_allocs": [k for k, v in self.allocs.items() if not v["released"]],
                "stages": list(self.stages),
            }


def make_pcg64(*tokens: Any) -> np.random.Generator:
    """Deterministic keyed PCG64 RNG stream from arbitrary path/seed tokens."""
    joined = "|".join(str(t) for t in tokens)
    digest = hashlib.sha256(joined.encode("utf-8")).digest()
    seed_int = int.from_bytes(digest[:16], "little")
    return np.random.Generator(np.random.PCG64(seed_int))


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        while True:
            chunk = fh.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def canonical_json_bytes(obj: Any) -> bytes:
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def write_json_checked(path: pathlib.Path, obj: Any) -> Dict[str, Any]:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(obj, indent=2, ensure_ascii=False)
    path.write_text(text + "\n", encoding="utf-8")
    return {"path": str(path), "bytes": path.stat().st_size, "sha256": sha256_file(path)}


def write_jsonl(path: pathlib.Path, rows: Sequence[Dict[str, Any]]) -> Dict[str, Any]:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8") as fh:
        for r in rows:
            fh.write(json.dumps(r, ensure_ascii=False) + "\n")
    return {"path": str(path), "bytes": path.stat().st_size, "sha256": sha256_file(path), "rows": len(rows)}


def write_text_checked(path: pathlib.Path, content: str) -> Dict[str, Any]:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")
    return {"path": str(path), "bytes": path.stat().st_size, "sha256": sha256_file(path)}


def export_lossless_text_companions(
    source_path: pathlib.Path,
    companion_dir: pathlib.Path,
    prefix: str,
    max_chunk_bytes: int = MAX_COMPANION_BYTES,
) -> List[Dict[str, Any]]:
    """Exports source text cleanly into <= 1.75 MiB .txt chunks for Kammi live-library indexing."""
    companion_dir.mkdir(parents=True, exist_ok=True)
    raw = source_path.read_text(encoding="utf-8")
    raw_bytes = raw.encode("utf-8")
    src_sha = sha256_bytes(raw_bytes)
    if len(raw_bytes) <= max_chunk_bytes:
        out_path = companion_dir / f"{prefix}.txt"
        out_path.write_text(raw, encoding="utf-8")
        return [{
            "path": str(out_path),
            "source_path": str(source_path),
            "chunk_index": 0,
            "chunk_total": 1,
            "bytes": out_path.stat().st_size,
            "sha256": sha256_file(out_path),
            "source_sha256": src_sha,
        }]
    lines = raw.splitlines(keepends=True)
    chunks: List[str] = []
    cur: List[str] = []
    cur_b = 0
    for ln in lines:
        lb = len(ln.encode("utf-8"))
        if cur and cur_b + lb > max_chunk_bytes:
            chunks.append("".join(cur))
            cur = [ln]
            cur_b = lb
        else:
            cur.append(ln)
            cur_b += lb
    if cur:
        chunks.append("".join(cur))
    receipts: List[Dict[str, Any]] = []
    total = len(chunks)
    for idx, ch in enumerate(chunks):
        out_path = companion_dir / f"{prefix}_part{idx+1:03d}of{total:03d}.txt"
        out_path.write_text(ch, encoding="utf-8")
        receipts.append({
            "path": str(out_path),
            "source_path": str(source_path),
            "chunk_index": idx,
            "chunk_total": total,
            "bytes": out_path.stat().st_size,
            "sha256": sha256_file(out_path),
            "source_sha256": src_sha,
        })
    return receipts


def append_exposure_event(
    ledger_path: pathlib.Path,
    split: str,
    phase: str,
    cell_id: str,
    n_instances: int,
    seed_list: Sequence[int],
    manifest_sha256: Optional[str] = None,
) -> None:
    ledger_path.parent.mkdir(parents=True, exist_ok=True)
    ev = {
        "ts_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "split": split,
        "phase": phase,
        "cell_id": cell_id,
        "n_instances": int(n_instances),
        "seeds": [int(s) for s in seed_list],
        "manifest_sha256": manifest_sha256,
    }
    with ledger_path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(ev, ensure_ascii=False) + "\n")


# --- Exact GF(2) Linear Algebra ---

def int_to_vec_gf2(mask: int, d: int) -> np.ndarray:
    return np.array([(mask >> i) & 1 for i in range(d)], dtype=np.uint8)


def vec_to_int_gf2(vec: np.ndarray) -> int:
    m = 0
    for i, b in enumerate(vec.tolist()):
        if int(b) & 1:
            m |= (1 << i)
    return m


def gf2_rank_int_list(masks: Sequence[int]) -> int:
    basis: List[int] = []
    for x in masks:
        v = int(x)
        for b in basis:
            lsb = b & -b
            if v & lsb:
                v ^= b
        if v:
            basis.append(v)
    return len(basis)


def gf2_inv(A: np.ndarray) -> Optional[np.ndarray]:
    d = A.shape[0]
    aug = np.hstack([A.copy().astype(np.uint8) & 1, np.eye(d, dtype=np.uint8)])
    for col in range(d):
        piv = None
        for r in range(col, d):
            if aug[r, col]:
                piv = r
                break
        if piv is None:
            return None
        if piv != col:
            aug[[col, piv]] = aug[[piv, col]]
        for r in range(d):
            if r != col and aug[r, col]:
                aug[r] ^= aug[col]
    return aug[:, d:].astype(np.uint8)


def gf2_solve_right(X: np.ndarray, Y: np.ndarray) -> Tuple[Optional[np.ndarray], bool]:
    """Solves W @ X = Y over GF(2), i.e., X^T W^T = Y^T. Requires invertible d x d X."""
    X_inv = gf2_inv(X)
    if X_inv is None:
        return None, False
    W_hat = (Y.astype(np.uint8) @ X_inv.astype(np.uint8)) & 1
    return W_hat.astype(np.uint8), True


def gf2_span_complement_basis(h: np.ndarray) -> Tuple[np.ndarray, int]:
    """Returns S_basis (d x (d-1)) spanning h^perp = {x in GF(2)^d : h^T x = 0}."""
    d = len(h)
    nonzero_piv = None
    for i in range(d):
        if int(h[i]) & 1:
            nonzero_piv = i
            break
    assert nonzero_piv is not None, "h must be nonzero"
    cols: List[np.ndarray] = []
    for j in range(d):
        if j == nonzero_piv:
            continue
        v = np.zeros(d, dtype=np.uint8)
        v[j] = 1
        if int(h[j]) & 1:
            v[nonzero_piv] = 1
        cols.append(v)
    return np.column_stack(cols).astype(np.uint8), nonzero_piv


def sample_gl_gf2(rng: np.random.Generator, d: int) -> np.ndarray:
    while True:
        M = rng.integers(0, 2, size=(d, d), dtype=np.uint8)
        if gf2_inv(M) is not None:
            return M


# --- PD / Orthogonal Geometry & Paired Statistics ---

def sample_haar_orthogonal(rng: np.random.Generator, d: int) -> np.ndarray:
    """Sign-corrected QR orthogonal matrix uniform with respect to Haar measure on O(d)."""
    Z = rng.normal(size=(d, d))
    Q, R = np.linalg.qr(Z)
    diag_r = np.diag(R)
    signs = np.where(diag_r >= 0.0, 1.0, -1.0)
    return (Q * signs[np.newaxis, :]).astype(np.float64)


def make_spd_from_spectrum(Q: np.ndarray, eigs: Sequence[float]) -> np.ndarray:
    lam = np.asarray(eigs, dtype=np.float64)
    P = (Q * lam[np.newaxis, :]) @ Q.T
    return 0.5 * (P + P.T)


def wilson_ci(k: int, n: int, z: float = 1.959963984540054) -> Tuple[float, float]:
    if n <= 0:
        return (0.0, 1.0)
    p = k / n
    denom = 1.0 + (z * z) / n
    center = (p + (z * z) / (2.0 * n)) / denom
    half = (z * math.sqrt((p * (1.0 - p) + (z * z) / (4.0 * n)) / n)) / denom
    return (max(0.0, center - half), min(1.0, center + half))


def paired_summary(
    a_vals: Sequence[float],
    b_vals: Sequence[float],
    seed_ids: Optional[Sequence[int]] = None,
    n_boot: int = 2000,
    boot_seed: int = 20261204,
) -> Dict[str, Any]:
    """Recipient-level paired summary (b - a, and a - b improvement) with stratified bootstrap 95% CI."""
    a = np.asarray(a_vals, dtype=np.float64)
    b = np.asarray(b_vals, dtype=np.float64)
    assert len(a) == len(b) and len(a) > 0
    diff_a_minus_b = a - b  # positive when b has lower error than a
    n = len(a)
    rng = np.random.Generator(np.random.PCG64(boot_seed))

    if seed_ids is None:
        idx_groups = [np.arange(n)]
    else:
        sarr = np.asarray(seed_ids)
        idx_groups = [np.where(sarr == s)[0] for s in np.unique(sarr)]

    boot_means = np.empty(n_boot, dtype=np.float64)
    for bi in range(n_boot):
        chosen = []
        for g in idx_groups:
            chosen.append(g[rng.integers(0, len(g), size=len(g))])
        flat = np.concatenate(chosen)
        boot_means[bi] = float(np.mean(diff_a_minus_b[flat]))

    mean_a = float(np.mean(a))
    mean_b = float(np.mean(b))
    mean_diff = float(np.mean(diff_a_minus_b))
    ci_lo = float(np.quantile(boot_means, 0.025))
    ci_hi = float(np.quantile(boot_means, 0.975))
    rel_red = (mean_diff / mean_a) if mean_a > 1e-15 else 0.0
    frac_b_better = float(np.mean(b < a - 1e-12))
    frac_b_worse = float(np.mean(b > a + 1e-12))
    frac_tie = float(1.0 - frac_b_better - frac_b_worse)
    return {
        "n_units": int(n),
        "mean_baseline": mean_a,
        "mean_treatment": mean_b,
        "mean_reduction": mean_diff,
        "rel_reduction": float(rel_red),
        "ci95_reduction": [ci_lo, ci_hi],
        "frac_improved": frac_b_better,
        "frac_harmed": frac_b_worse,
        "frac_tied": frac_tie,
        "worst_baseline": float(np.max(a)),
        "worst_treatment": float(np.max(b)),
    }
