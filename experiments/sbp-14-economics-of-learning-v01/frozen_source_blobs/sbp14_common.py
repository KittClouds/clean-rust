#!/usr/bin/env python3
"""Shared constants, XVI bounded generators, lifetime allocation ledger, stats, and resource monitor."""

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

CAMPAIGN = "sbp-14-economics-of-learning-v01"
SRC_DIR = Path(__file__).resolve().parent
EXP_ROOT = SRC_DIR.parent
REPO_ROOT = EXP_ROOT.parent.parent

DEV_SEEDS: Tuple[int, ...] = (6111, 6222, 6333)
DEV_EPS_PER_SEED_FAM = 4  # 3 * 4 * 5 = 60 DEV episodes

EVAL_FAMILIES: Tuple[Tuple[str, int], ...] = (
    ("F1", 57101),
    ("F2", 58202),
    ("F3", 59303),
    ("F4", 60404),
    ("F5", 61505),
)
EVAL_EPISODES_PER_FAM = 24  # 5 * 24 = 120 EVAL episodes per cell

REAL_PERSIST_CAP = 16384
REAL_PEAK_CAP = 32768
STABILITY_MAX = 1e4
EXACT_F64_TOL = 1e-10
PROT_LIN_TOL = 1e-8
FP32_TOL = 1e-5

T_CRIT_TWO_DF4 = 2.776445
T_CRIT_ONE_DF4 = 2.131847
MAX_JSON_BYTES = 2 * 1024 * 1024

FORBIDDEN_ABI_FIELDS = (
    "hidden_target_coeff",
    "future_context_requests",
    "future_feedback",
    "hidden_regime_id",
    "oracle_action_value",
    "query_label",
    "future_authority_ops",
    "unavailable_cold_history",
)


def sha256_seed(split: str, family: str, seed: int, episode: int, world: str, stream: str) -> int:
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


class SupportEvent:
    __slots__ = ("event_id", "context_id", "generation", "x_val", "observed_at")

    def __init__(self, event_id: int, context_id: str, generation: int, x_val: Any, observed_at: int) -> None:
        self.event_id = int(event_id)
        self.context_id = str(context_id)
        self.generation = int(generation)
        self.x_val = x_val
        self.observed_at = int(observed_at)


class FeedbackEvent:
    __slots__ = ("feedback_id", "origin_event_id", "target", "delivered_at", "generation")

    def __init__(self, feedback_id: int, origin_event_id: int, target: Any, delivered_at: int, generation: int) -> None:
        self.feedback_id = int(feedback_id)
        self.origin_event_id = int(origin_event_id)
        self.target = target
        self.delivered_at = int(delivered_at)
        self.generation = int(generation)


class AuthorityEvent:
    __slots__ = ("authority_event_id", "op_kind", "context_id", "generation", "target_id", "authority_seq")

    def __init__(self, authority_event_id: int, op_kind: str, context_id: str, generation: int, target_id: Optional[int], authority_seq: int) -> None:
        self.authority_event_id = int(authority_event_id)
        self.op_kind = str(op_kind)
        self.context_id = str(context_id)
        self.generation = int(generation)
        self.target_id = target_id
        self.authority_seq = int(authority_seq)


def verify_abi_guards() -> Dict[str, Any]:
    s = SupportEvent(1, "C1", 1, 0, 0)
    f = FeedbackEvent(1, 1, 0, 0, 1)
    a = AuthorityEvent(1, "NOOP", "C1", 1, None, 1)
    blocked = {}
    for k in FORBIDDEN_ABI_FIELDS:
        ok = True
        for o in (s, f, a):
            try:
                getattr(o, k)
                ok = False
            except AttributeError:
                pass
            try:
                setattr(o, k, 1)
                ok = False
            except AttributeError:
                pass
        blocked[k] = ok
    return {"all_forbidden_blocked": all(blocked.values()), "fields": blocked}


class AllocationCapError(RuntimeError):
    """Raised before allocation when hard persistent or peak limits would be exceeded."""


class LifetimeAllocationLedger:
    """Tracks physical array nbytes + mechanism overhead + lifetime alloc/free events."""

    def __init__(self, persist_cap: int = REAL_PERSIST_CAP, peak_cap: int = REAL_PEAK_CAP, record_events: bool = False) -> None:
        self.persist_cap = int(persist_cap)
        self.peak_cap = int(peak_cap)
        self.record_events = bool(record_events)
        self.persist: Dict[str, Tuple[int, int]] = {}  # name -> (actual_buffer_bytes, obj_overhead_bytes)
        self.temp: Dict[str, Tuple[int, int]] = {}
        self.peak_persist_bytes = 0
        self.peak_bytes = 0
        self.preflight_rejects = 0
        self.violations = 0
        self.events: List[Dict[str, Any]] = []

    def current_persist(self) -> int:
        return sum(p + o for p, o in self.persist.values())

    def current_persist_payload(self) -> int:
        return sum(p for p, _ in self.persist.values())

    def current_total(self) -> int:
        return self.current_persist() + sum(p + o for p, o in self.temp.values())

    def set_persist(self, name: str, buf_bytes: int, overhead_bytes: int = 0) -> None:
        proj = dict(self.persist)
        if buf_bytes + overhead_bytes <= 0:
            proj.pop(name, None)
        else:
            proj[name] = (int(buf_bytes), int(overhead_bytes))
        pers = sum(p + o for p, o in proj.values())
        tot = pers + sum(p + o for p, o in self.temp.values())
        if pers > self.persist_cap or tot > self.peak_cap:
            self.preflight_rejects += 1
            if self.record_events:
                self.events.append({"op": "REJECT_PERSIST", "name": name, "req_pers": pers, "req_tot": tot})
            raise AllocationCapError(f"Persist exceeded on {name}: {pers}/{tot} > {self.persist_cap}/{self.peak_cap}")
        self.persist = proj
        if self.record_events:
            self.events.append({"op": "SET_PERSIST", "name": name, "buf": buf_bytes, "ovh": overhead_bytes, "total_pers": pers, "total": tot})
        self._sample()

    def set_temp(self, name: str, buf_bytes: int, overhead_bytes: int = 0) -> None:
        proj = dict(self.temp)
        if buf_bytes + overhead_bytes <= 0:
            proj.pop(name, None)
        else:
            proj[name] = (int(buf_bytes), int(overhead_bytes))
        tot = self.current_persist() + sum(p + o for p, o in proj.values())
        if tot > self.peak_cap:
            self.preflight_rejects += 1
            if self.record_events:
                self.events.append({"op": "REJECT_TEMP", "name": name, "req_tot": tot})
            raise AllocationCapError(f"Temp exceeded on {name}: {tot} > {self.peak_cap}")
        self.temp = proj
        if self.record_events:
            self.events.append({"op": "SET_TEMP", "name": name, "buf": buf_bytes, "ovh": overhead_bytes, "total": tot})
        self._sample()

    def clear_temp(self) -> None:
        if self.temp and self.record_events:
            self.events.append({"op": "CLEAR_TEMP", "released": sum(p + o for p, o in self.temp.values())})
        self.temp.clear()

    def _sample(self) -> None:
        p = self.current_persist()
        t = self.current_total()
        if p > self.peak_persist_bytes:
            self.peak_persist_bytes = p
        if t > self.peak_bytes:
            self.peak_bytes = t
        if p > self.persist_cap or t > self.peak_cap:
            self.violations += 1

    def summary(self) -> Dict[str, Any]:
        return {
            "persist_cap": self.persist_cap,
            "peak_cap": self.peak_cap,
            "persist_bytes": self.current_persist(),
            "persist_payload_bytes": self.current_persist_payload(),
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
        ("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD),
        ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
    ]


class MEMORYSTATUSEX(ctypes.Structure):
    _fields_ = [
        ("dwLength", wintypes.DWORD), ("dwMemoryLoad", wintypes.DWORD),
        ("ullTotalPhys", ctypes.c_uint64), ("ullAvailPhys", ctypes.c_uint64),
        ("ullTotalPageFile", ctypes.c_uint64), ("ullAvailPageFile", ctypes.c_uint64),
        ("ullTotalVirtual", ctypes.c_uint64), ("ullAvailVirtual", ctypes.c_uint64),
        ("ullAvailExtendedVirtual", ctypes.c_uint64),
    ]


def enforce_cpu_priority_and_limits() -> Dict[str, Any]:
    os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
    for k in ("OMP_NUM_THREADS", "MKL_NUM_THREADS", "OPENBLAS_NUM_THREADS", "NUMEXPR_NUM_THREADS"):
        os.environ[k] = "2"
    prio = "0x4000"
    if os.name == "nt":
        try:
            ctypes.windll.kernel32.SetPriorityClass(ctypes.windll.kernel32.GetCurrentProcess(), 0x4000)
        except Exception:
            prio = "unknown"
    return {"cuda": "-1", "threads": "2", "priority": prio}


def current_memory_telemetry() -> Dict[str, float]:
    rss, peak, avail = 0.0, 0.0, 4.0
    if os.name == "nt":
        try:
            k32 = ctypes.windll.kernel32
            psapi = ctypes.windll.psapi
            pmc = PROCESS_MEMORY_COUNTERS()
            pmc.cb = ctypes.sizeof(PROCESS_MEMORY_COUNTERS)
            if psapi.GetProcessMemoryInfo(k32.GetCurrentProcess(), ctypes.byref(pmc), pmc.cb):
                rss = round(pmc.WorkingSetSize / (1024.0 * 1024.0), 2)
                peak = round(pmc.PeakWorkingSetSize / (1024.0 * 1024.0), 2)
            ms = MEMORYSTATUSEX()
            ms.dwLength = ctypes.sizeof(MEMORYSTATUSEX)
            if k32.GlobalMemoryStatusEx(ctypes.byref(ms)):
                avail = round(ms.ullAvailPhys / (1024.0 ** 3), 3)
        except Exception:
            pass
    return {"rss_mib": rss, "peak_rss_mib": peak, "host_avail_gib": avail}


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
        return {"samples": self.samples, "max_rss_mib": self.max_rss_mib, "min_avail_gib": round(self.min_avail_gib, 3), "breach": self.breach}


def utc_now() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def write_json_checked(path: Path, payload: Any) -> int:
    path.parent.mkdir(parents=True, exist_ok=True)
    raw = (json.dumps(payload, indent=2, sort_keys=True) + "\n").encode("utf-8")
    if len(raw) > MAX_JSON_BYTES:
        raise ValueError(f"{path} exceeds 2 MiB ({len(raw)} bytes)")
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
    append_jsonl(EXP_ROOT / "RESOURCE-LEDGER.jsonl", {"ts_utc": utc_now(), "stage": stage, "elapsed_s": round(elapsed_s, 4), **current_memory_telemetry(), "monitor": mon, "details": details or {}})


def append_exposure_ledger(stage: str, kind: str, split: str, seeds: Sequence[int], note: str) -> None:
    append_jsonl(EXP_ROOT / "EXPOSURE-LEDGER.jsonl", {"ts_utc": utc_now(), "stage": stage, "kind": kind, "split": split, "seeds": [int(s) for s in seeds], "note": note})


def append_dev_iteration(stage: str, change: str, outcome: str) -> None:
    append_jsonl(EXP_ROOT / "DEVELOPMENT-ITERATIONS.jsonl", {"ts_utc": utc_now(), "stage": stage, "change": change, "outcome": outcome})


def update_results_section(section: str, data: Any) -> None:
    p = EXP_ROOT / "RESULTS.json"
    cur = json.loads(p.read_text(encoding="utf-8")) if p.exists() else {"campaign": CAMPAIGN, "qualification": "HOLD"}
    cur[section] = data
    write_json_checked(p, cur)


# ---------------------------------------------------------------------------
# 5.4 Bounded Structural Inputs (d in {8, 16}) & Evaluator Bank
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


def apply_radial_bound(X: np.ndarray, d: int) -> np.ndarray:
    bound = 2.0 * math.sqrt(float(d))
    norms = np.linalg.norm(X, axis=1, keepdims=True)
    return X * np.minimum(1.0, bound / np.maximum(norms, 1e-12))


def sample_bounded_inputs(K: int, d: int, family: str, split: str, seed: int, episode: int, world: str, stream: str) -> np.ndarray:
    """Identical bounded structural generator across DEV and EVAL."""
    rng = np.random.default_rng(sha256_seed(split, family, seed, episode, world, stream))
    if family == "F1":
        X = rng.standard_normal((K, d))
    elif family == "F2":
        raw = np.geomspace(0.25, 1.0, d, dtype=np.float64)
        raw *= d / np.sum(raw)
        X = rng.standard_normal((K, d)) * np.sqrt(raw)[None, :]
    elif family == "F3":
        raw = np.ones(d, dtype=np.float64)
        raw[: max(1, d // 4)] = 4.0
        raw *= d / np.sum(raw)
        G = rng.standard_normal((d, d))
        Q, R = np.linalg.qr(G)
        Q = Q * np.where(np.diag(R) >= 0.0, 1.0, -1.0)
        X = (rng.standard_normal((K, d)) * np.sqrt(raw)[None, :]) @ Q.T
    elif family == "F4":
        half = d // 2
        start_half = int(rng.integers(0, 2))
        X = np.zeros((K, d), dtype=np.float64)
        sc = math.sqrt(2.0)
        for t in range(K):
            blk = (start_half + t) % 2
            sl = slice(blk * half, (blk + 1) * half)
            X[t, sl] = rng.standard_normal(half) * sc
    elif family == "F5":
        raw = np.array([4.0 if (j % 2 == 0) else 1.0 for j in range(d)], dtype=np.float64)
        raw *= d / np.sum(raw)
        H = _hadamard(d)
        sl = rng.choice([-1.0, 1.0], size=d)
        sr = rng.choice([-1.0, 1.0], size=d)
        Q = (sl[:, None] * H) * sr[None, :]
        X = (rng.standard_normal((K, d)) * np.sqrt(raw)[None, :]) @ Q.T
    else:
        raise ValueError(f"Unknown family {family}")
    return apply_radial_bound(X, d)


def sample_bounded_queries(K: int, d: int, family: str, split: str, seed: int, episode: int, world: str, stream: str) -> np.ndarray:
    rng = np.random.default_rng(sha256_seed(split, family, seed, episode, world, stream))
    return apply_radial_bound(rng.standard_normal((K, d)), d)


def build_normalization_bank(d: int) -> np.ndarray:
    return sample_bounded_queries(4096, d, "NORM_BANK", "INTERNAL", 99992, 0, f"bank_d{d}", "z")


def paired_family_stats(diffs: Sequence[float], episodes_per_fam: int = EVAL_EPISODES_PER_FAM, n_fams: int = 5) -> Dict[str, Any]:
    arr = np.asarray(diffs, dtype=np.float64)
    if len(arr) != episodes_per_fam * n_fams:
        raise ValueError(f"Expected {episodes_per_fam * n_fams}, got {len(arr)}")
    fams = arr.reshape(n_fams, episodes_per_fam)
    fm = np.mean(fams, axis=1)
    grand = float(np.mean(fm))
    sd = float(np.std(fm, ddof=1)) if n_fams > 1 else 0.0
    se = sd / math.sqrt(float(n_fams))
    hw2 = T_CRIT_TWO_DF4 * se
    hw1 = T_CRIT_ONE_DF4 * se
    return {
        "mean": round(grand, 6),
        "family_means": [round(float(v), 6) for v in fm],
        "family_min": round(float(np.min(fm)), 6),
        "family_max": round(float(np.max(fm)), 6),
        "family_t_ci_low": round(grand - hw2, 6),
        "family_t_ci_high": round(grand + hw2, 6),
        "family_one_sided_upper": round(grand + hw1, 6),
        "family_one_sided_lower": round(grand - hw1, 6),
        "n_episodes": int(len(arr)),
    }
