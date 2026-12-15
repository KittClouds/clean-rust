#!/usr/bin/env python3
"""Shared contract, generator, teacher, stability, stats, and resource helpers for FIREFLY XV-R / SBP-13R."""

from __future__ import annotations

import ctypes
import gzip
import hashlib
import json
import math
import os
import threading
import time
from ctypes import wintypes
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple

import numpy as np

CAMPAIGN = "sbp-13r-adaptive-potential-probe-v01"
SRC_DIR = Path(__file__).resolve().parent
EXP_ROOT = SRC_DIR.parent
REPO_ROOT = EXP_ROOT.parent.parent
XV_ROOT = REPO_ROOT / "experiments" / "sbp-13-memory-of-learning-v01"

DEV_SEEDS: Tuple[int, ...] = (5111, 5222, 5333)
DEV_EPISODES_PER_SEED_FAM = 4  # 3 seeds * 4 eps * 5 families = 60 DEV episodes

EVAL_FAMILIES: Tuple[Tuple[str, int], ...] = (
    ("F1", 47101),
    ("F2", 48202),
    ("F3", 49303),
    ("F4", 50404),
    ("F5", 51505),
)
EVAL_EPISODES_PER_FAM = 24  # 5 families * 24 = 120 EVAL episodes per cell

D_Z = 8
WIDTH_H = 16
TEACHER_WIDTH = 4
INPUT_NORM_BOUND = 2.0 * math.sqrt(D_Z)  # 2*sqrt(8) = 5.656854249492381

LEARNER_PERSIST_CAP = 16384
LEARNER_PEAK_CAP = 32768

STABILITY_MAX_VALUE = 1e4  # Max allowed MSE and max allowed param L2 norm
T_CRIT_TWO_SIDED_DF4 = 2.776445
T_CRIT_ONE_SIDED_DF4 = 2.131847
MAX_JSON_BYTES = 2 * 1024 * 1024  # <= 2 MiB for Kammi Library indexing


def sha256_seed(split: str, family: str, seed: int, episode: int, world: str, stream: str) -> int:
    """First 8 unsigned big-endian bytes of SHA-256 over canonical compact JSON."""
    payload = json.dumps(
        [CAMPAIGN, str(split), str(family), int(seed), int(episode), str(world), str(stream)],
        separators=(",", ":"),
        ensure_ascii=True,
    ).encode("utf-8")
    return int.from_bytes(hashlib.sha256(payload).digest()[:8], "big")


def file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


# ---------------------------------------------------------------------------
# Strict physical + metadata AllocationLedger (16 KiB / 32 KiB)
# ---------------------------------------------------------------------------

class AllocationCapError(RuntimeError):
    """Raised before allocation if persistent or peak limit would be exceeded."""


class AllocationLedger:
    def __init__(self, persist_cap: int = LEARNER_PERSIST_CAP, peak_cap: int = LEARNER_PEAK_CAP) -> None:
        self.persist_cap = int(persist_cap)
        self.peak_cap = int(peak_cap)
        self.persist_items: Dict[str, Tuple[int, int]] = {}
        self.temp_items: Dict[str, Tuple[int, int]] = {}
        self.peak_persist_bytes: int = 0
        self.peak_bytes: int = 0
        self.violations: int = 0
        self.preflight_rejects: int = 0

    def current_persist(self) -> int:
        return sum(p + o for p, o in self.persist_items.values())

    def current_total(self) -> int:
        return self.current_persist() + sum(p + o for p, o in self.temp_items.values())

    def set_persist(self, name: str, payload_bytes: int, overhead_bytes: int = 0) -> None:
        proj = dict(self.persist_items)
        if payload_bytes + overhead_bytes <= 0:
            proj.pop(name, None)
        else:
            proj[name] = (int(payload_bytes), int(overhead_bytes))
        pers = sum(p + o for p, o in proj.values())
        tot = pers + sum(p + o for p, o in self.temp_items.values())
        if pers > self.persist_cap or tot > self.peak_cap:
            self.preflight_rejects += 1
            raise AllocationCapError(f"Persist exceeded on {name}: {pers}/{tot} > {self.persist_cap}/{self.peak_cap}")
        self.persist_items = proj
        self._sample()

    def set_temp(self, name: str, payload_bytes: int, overhead_bytes: int = 0) -> None:
        proj = dict(self.temp_items)
        if payload_bytes + overhead_bytes <= 0:
            proj.pop(name, None)
        else:
            proj[name] = (int(payload_bytes), int(overhead_bytes))
        tot = self.current_persist() + sum(p + o for p, o in proj.values())
        if tot > self.peak_cap:
            self.preflight_rejects += 1
            raise AllocationCapError(f"Temp exceeded on {name}: {tot} > {self.peak_cap}")
        self.temp_items = proj
        self._sample()

    def clear_temp(self) -> None:
        self.temp_items.clear()

    def _sample(self) -> None:
        pers = self.current_persist()
        tot = self.current_total()
        if pers > self.peak_persist_bytes:
            self.peak_persist_bytes = pers
        if tot > self.peak_bytes:
            self.peak_bytes = tot
        if pers > self.persist_cap or tot > self.peak_cap:
            self.violations += 1

    def summary(self) -> Dict[str, Any]:
        return {
            "persist_cap": self.persist_cap,
            "peak_cap": self.peak_cap,
            "persist_bytes": self.current_persist(),
            "peak_persist_bytes": self.peak_persist_bytes,
            "peak_bytes": self.peak_bytes,
            "preflight_rejects": self.preflight_rejects,
            "violations": self.violations,
        }


# ---------------------------------------------------------------------------
# CPU / Memory / Priority Governance
# ---------------------------------------------------------------------------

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


def enforce_cpu_priority_and_limits() -> Dict[str, Any]:
    os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
    for k in ("OMP_NUM_THREADS", "MKL_NUM_THREADS", "OPENBLAS_NUM_THREADS", "NUMEXPR_NUM_THREADS"):
        os.environ[k] = "2"
    prio_hex = "0x4000"
    if os.name == "nt":
        try:
            k32 = ctypes.windll.kernel32
            h = k32.GetCurrentProcess()
            k32.SetPriorityClass(h, 0x4000)
        except Exception:
            prio_hex = "unknown"
    return {
        "cuda_visible_devices": os.environ.get("CUDA_VISIBLE_DEVICES", ""),
        "omp_threads": os.environ.get("OMP_NUM_THREADS", ""),
        "priority_class": prio_hex,
    }


def current_memory_telemetry() -> Dict[str, float]:
    rss_mib = 0.0
    peak_rss_mib = 0.0
    avail_gib = 4.0
    if os.name == "nt":
        try:
            k32 = ctypes.windll.kernel32
            psapi = ctypes.windll.psapi
            pmc = PROCESS_MEMORY_COUNTERS()
            pmc.cb = ctypes.sizeof(PROCESS_MEMORY_COUNTERS)
            if psapi.GetProcessMemoryInfo(k32.GetCurrentProcess(), ctypes.byref(pmc), pmc.cb):
                rss_mib = round(pmc.WorkingSetSize / (1024.0 * 1024.0), 2)
                peak_rss_mib = round(pmc.PeakWorkingSetSize / (1024.0 * 1024.0), 2)
            ms = MEMORYSTATUSEX()
            ms.dwLength = ctypes.sizeof(MEMORYSTATUSEX)
            if k32.GlobalMemoryStatusEx(ctypes.byref(ms)):
                avail_gib = round(ms.ullAvailPhys / (1024.0 ** 3), 3)
        except Exception:
            pass
    return {"rss_mib": rss_mib, "peak_rss_mib": peak_rss_mib, "host_avail_gib": avail_gib}


class ResourceMonitor:
    def __init__(self, stage_name: str) -> None:
        self.stage_name = stage_name
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)
        self.samples = 0
        self.max_rss_mib = 0.0
        self.min_avail_gib = 999.0
        self.breach: Optional[str] = None

    def start(self) -> "ResourceMonitor":
        self._thread.start()
        return self

    def _run(self) -> None:
        while not self._stop.is_set():
            t = current_memory_telemetry()
            self.samples += 1
            self.max_rss_mib = max(self.max_rss_mib, t["peak_rss_mib"])
            self.min_avail_gib = min(self.min_avail_gib, t["host_avail_gib"])
            if t["peak_rss_mib"] > 2048.0 or t["host_avail_gib"] < 2.0:
                self.breach = f"RSS={t['peak_rss_mib']} MiB, avail={t['host_avail_gib']} GiB"
                break
            self._stop.wait(1.0)

    def stop(self) -> Dict[str, Any]:
        self._stop.set()
        self._thread.join(timeout=2.0)
        return {
            "samples": self.samples,
            "max_rss_mib": self.max_rss_mib,
            "min_avail_gib": round(self.min_avail_gib, 3),
            "breach": self.breach,
        }


def utc_now() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def write_json_checked(path: Path, payload: Any) -> int:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(payload, indent=2, sort_keys=True) + "\n"
    raw = text.encode("utf-8")
    if len(raw) > MAX_JSON_BYTES:
        raise ValueError(f"{path} exceeds 2 MiB limit ({len(raw)} bytes)")
    path.write_bytes(raw)
    return len(raw)


def append_jsonl(path: Path, entry: Dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(entry, sort_keys=True) + "\n")


def write_jsonl(path: Path, rows: Iterable[Dict[str, Any]]) -> int:
    path.parent.mkdir(parents=True, exist_ok=True)
    n = 0
    with path.open("w", encoding="utf-8") as fh:
        for r in rows:
            fh.write(json.dumps(r, sort_keys=True) + "\n")
            n += 1
    return n


def write_jsonl_gz(path: Path, rows: Iterable[Dict[str, Any]]) -> int:
    path.parent.mkdir(parents=True, exist_ok=True)
    n = 0
    with gzip.open(path, "wt", encoding="utf-8") as fh:
        for r in rows:
            fh.write(json.dumps(r, sort_keys=True) + "\n")
            n += 1
    return n


def append_resource_ledger(stage: str, elapsed_s: float, mon: Dict[str, Any], details: Optional[Dict[str, Any]] = None) -> None:
    append_jsonl(
        EXP_ROOT / "RESOURCE-LEDGER.jsonl",
        {"ts_utc": utc_now(), "stage": stage, "elapsed_s": round(elapsed_s, 4), **current_memory_telemetry(), "monitor": mon, "details": details or {}},
    )


def append_exposure_ledger(stage: str, kind: str, split: str, seeds: Sequence[int], note: str) -> None:
    append_jsonl(
        EXP_ROOT / "EXPOSURE-LEDGER.jsonl",
        {"ts_utc": utc_now(), "stage": stage, "kind": kind, "split": split, "seeds": [int(s) for s in seeds], "note": note},
    )


def update_results_section(section: str, data: Any) -> None:
    p = EXP_ROOT / "RESULTS.json"
    cur = json.loads(p.read_text(encoding="utf-8")) if p.exists() else {"campaign": CAMPAIGN, "qualification": "HOLD"}
    cur[section] = data
    write_json_checked(p, cur)


# ---------------------------------------------------------------------------
# R1.3 Shared Bounded Structural Input Generator (DEV & EVAL identical entrypoint!)
# ---------------------------------------------------------------------------

_HADAMARD_CACHE: Dict[int, np.ndarray] = {}


def _hadamard(d: int) -> np.ndarray:
    if d not in _HADAMARD_CACHE:
        H = np.array([[1.0]], dtype=np.float64)
        n = 1
        while n < d:
            H = np.block([[H, H], [H, -H]])
            n *= 2
        _HADAMARD_CACHE[d] = H / math.sqrt(d)
    return _HADAMARD_CACHE[d]


def apply_radial_bound(Z: np.ndarray, bound: float = INPUT_NORM_BOUND) -> np.ndarray:
    norms = np.linalg.norm(Z, axis=1, keepdims=True)
    scales = np.minimum(1.0, bound / np.maximum(norms, 1e-12))
    return Z * scales


def sample_bounded_inputs(
    K: int, family: str, split: str, seed: int, episode: int, world: str, stream: str, d: int = D_Z,
) -> np.ndarray:
    """Single shared public support generator across DEV and EVAL with F1..F5 structural families + radial bound."""
    rng = np.random.default_rng(sha256_seed(split, family, seed, episode, world, stream))
    if family == "F1":
        X = rng.standard_normal((K, d))
    elif family == "F2":
        # Geometrically spaced eigenvalues 0.25 .. 1.0 normalized to trace d (=8)
        raw = np.geomspace(0.25, 1.0, d, dtype=np.float64)
        raw *= d / np.sum(raw)
        X = rng.standard_normal((K, d)) * np.sqrt(raw)[None, :]
    elif family == "F3":
        # Spiked covariance: 2 eigenvalues = 4, 6 = 1, trace d (=8), sign-corrected QR rotation
        raw = np.ones(d, dtype=np.float64)
        raw[:2] = 4.0
        raw *= d / np.sum(raw)
        G = rng.standard_normal((d, d))
        Q, R = np.linalg.qr(G)
        Q = Q * np.where(np.diag(R) >= 0.0, 1.0, -1.0)
        X = (rng.standard_normal((K, d)) * np.sqrt(raw)[None, :]) @ Q.T
    elif family == "F4":
        # Alternating coordinate excitation: two disjoint blocks of size 4, active scaled sqrt(2), per-task counter reset
        bs = 4
        start_parity = int(rng.integers(0, 2))
        X = np.zeros((K, d), dtype=np.float64)
        sc = math.sqrt(2.0)
        for t in range(K):
            blk = (start_parity + t) % 2
            sl = slice(blk * bs, (blk + 1) * bs)
            X[t, sl] = rng.standard_normal(bs) * sc
    elif family == "F5":
        # Alternating eigenvalues 4 and 1, trace d (=8), signed normalized Hadamard rotation
        raw = np.array([4.0 if (j % 2 == 0) else 1.0 for j in range(d)], dtype=np.float64)
        raw *= d / np.sum(raw)
        H = _hadamard(d)
        sl = rng.choice([-1.0, 1.0], size=d)
        sr = rng.choice([-1.0, 1.0], size=d)
        Q = (sl[:, None] * H) * sr[None, :]
        X = (rng.standard_normal((K, d)) * np.sqrt(raw)[None, :]) @ Q.T
    else:
        raise ValueError(f"Unknown family {family}")
    return apply_radial_bound(X)


def sample_bounded_queries(K: int, family: str, split: str, seed: int, episode: int, world: str, stream: str, d: int = D_Z) -> np.ndarray:
    """Bounded independent isotropic Gaussian held-out queries / evaluator normalization bank."""
    rng = np.random.default_rng(sha256_seed(split, family, seed, episode, world, stream))
    return apply_radial_bound(rng.standard_normal((K, d)))


# ---------------------------------------------------------------------------
# R1.2 Centered Tanh Teacher & Normalization Bank
# ---------------------------------------------------------------------------

def build_normalization_bank() -> np.ndarray:
    """Independent 4,096 bounded isotropic Gaussian evaluator bank."""
    return sample_bounded_queries(4096, "NORM_BANK", "INTERNAL", 99991, 0, "norm_bank", "z")


def draw_normalized_teacher(Z_bank: np.ndarray, split: str, family: str, seed: int, episode: int, task_tag: str) -> Tuple[np.ndarray, np.ndarray, np.ndarray, float]:
    """Centered width-4 tanh teacher normalized so RMS on evaluator bank == 1.0 (min scale >= 1e-6)."""
    attempt = 0
    while True:
        rng = np.random.default_rng(sha256_seed(split, family, seed, episode, "teacher", f"{task_tag}_a{attempt}"))
        Wt = rng.standard_normal((TEACHER_WIDTH, D_Z)) / math.sqrt(D_Z)
        vt = rng.standard_normal(TEACHER_WIDTH) * 0.5
        bt = rng.standard_normal(TEACHER_WIDTH) * 0.25
        raw = (np.tanh(Z_bank @ Wt.T + bt[None, :]) - np.tanh(bt)[None, :]) @ vt
        rms = float(np.sqrt(np.mean(raw * raw)))
        if math.isfinite(rms) and rms >= 1e-6:
            return Wt, vt, bt, 1.0 / rms
        attempt += 1
        if attempt > 64:
            raise RuntimeError(f"Teacher normalization failed after 64 draws for {task_tag}")


def eval_teacher(Z: np.ndarray, Wt: np.ndarray, vt: np.ndarray, bt: np.ndarray, inv_scale: float) -> np.ndarray:
    return ((np.tanh(Z @ Wt.T + bt[None, :]) - np.tanh(bt)[None, :]) @ vt) * inv_scale


# ---------------------------------------------------------------------------
# Statistics (df=4 equal-weight family means + two/one-sided paired t intervals)
# ---------------------------------------------------------------------------

def paired_family_stats(
    diffs: Sequence[float],
    episodes_per_fam: int = EVAL_EPISODES_PER_FAM,
    n_fams: int = 5,
    seed: int = 5111,
) -> Dict[str, Any]:
    arr = np.asarray(diffs, dtype=np.float64)
    if len(arr) != episodes_per_fam * n_fams:
        raise ValueError(f"Expected {episodes_per_fam * n_fams} values, got {len(arr)}")
    fams = arr.reshape(n_fams, episodes_per_fam)
    fam_means = np.mean(fams, axis=1)
    grand = float(np.mean(fam_means))
    sd = float(np.std(fam_means, ddof=1)) if n_fams > 1 else 0.0
    se = sd / math.sqrt(float(n_fams))
    hw2 = T_CRIT_TWO_SIDED_DF4 * se
    hw1 = T_CRIT_ONE_SIDED_DF4 * se
    return {
        "mean": round(grand, 6),
        "family_means": [round(float(x), 6) for x in fam_means],
        "family_min": round(float(np.min(fam_means)), 6),
        "family_max": round(float(np.max(fam_means)), 6),
        "family_t_ci_low": round(grand - hw2, 6),
        "family_t_ci_high": round(grand + hw2, 6),
        "family_one_sided_upper": round(grand + hw1, 6),
        "family_one_sided_lower": round(grand - hw1, 6),
        "n_episodes": int(len(arr)),
        "n_families": int(n_fams),
    }
