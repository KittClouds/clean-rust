"""Shared infrastructure for FIREFLY XV / SBP-13: deterministic SHA-256 seeds, strict Continuity ABI, preflight AllocationLedger, F1-F5 real & GF(2) structural generators, CPU limits, and df=4 inference."""
from __future__ import annotations

import ctypes
import gzip
import hashlib
import json
import math
import os
import sys
import threading
import time
from ctypes import wintypes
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

CAMPAIGN: str = "sbp-13-memory-of-learning-v01"
EXP_ROOT: Path = Path(__file__).resolve().parent.parent
SRC_DIR: Path = Path(__file__).resolve().parent
REPO_ROOT: Path = EXP_ROOT.parent.parent

DEV_SEEDS: List[int] = [4111, 4222, 4333]
DEV_EPISODES_PER_SEED: int = 8  # 3 * 8 = 24
EVAL_FAMILIES: List[Tuple[str, int]] = [
    ("F1", 37101),
    ("F2", 38202),
    ("F3", 39303),
    ("F4", 40404),
    ("F5", 41505),
]
EVAL_EPISODES_PER_FAM: int = 24  # 5 * 24 = 120

RESOURCE_TIERS: List[Tuple[str, int, int]] = [
    ("T2K", 2048, 4096),
    ("T4K", 4096, 8192),
    ("T8K", 8192, 16384),
    ("T16K", 16384, 32768),
    ("T32K", 32768, 65536),
]
PRIMARY_VAULT_PERSIST: int = 4096
PRIMARY_VAULT_PEAK: int = 8192
STRESS_VAULT_PERSIST: int = 2048
STRESS_VAULT_PEAK: int = 4096
NEURAL_PERSIST_CAP: int = 16384
NEURAL_PEAK_CAP: int = 32768

MAX_JSON_BYTES: int = 2 * 1024 * 1024
CUMULATIVE_LIMIT_S: float = 120.0 * 60.0
EXACT_F64_TOL: float = 1e-10
ANCHOR_F64_TOL: float = 1e-8
FP32_RESPONSE_TOL: float = 1e-5

# Student-t critical values for df = 4 (5 fixed structural families)
T_CRIT_TWO_SIDED_DF4: float = 2.776445
T_CRIT_ONE_SIDED_DF4: float = 2.131847

FORBIDDEN_LATENT_FIELDS: Tuple[str, ...] = (
    "true_w",
    "future_goal",
    "future_context",
    "future_schedule",
    "hidden_context",
    "corruption_flag",
    "is_corrupt",
    "oracle_gradient",
    "oracle_state",
    "query_label",
    "future_resource_demand",
    "evaluator_restoration_state",
    "hidden_twin_index",
    "true_regime",
)


def sha256_seed(split: str, family: str, seed: int, episode: int, world: str, stream: str) -> int:
    """First 8 unsigned big-endian bytes of SHA-256 over canonical compact JSON [campaign, split, family, seed, episode, world, stream]."""
    payload = json.dumps(
        [CAMPAIGN, str(split), str(family), int(seed), int(episode), str(world), str(stream)],
        separators=(",", ":"),
        ensure_ascii=True,
    ).encode("utf-8")
    return int.from_bytes(hashlib.sha256(payload).digest()[:8], "big")


class SupportEvent:
    __slots__ = ("event_id", "context_id", "generation", "x_vec", "observed_at", "permitted_provenance")

    def __init__(self, event_id: int, context_id: int, generation: int, x_vec: Sequence[float], observed_at: int, permitted_provenance: Optional[Dict[str, Any]] = None) -> None:
        self.event_id = int(event_id)
        self.context_id = str(context_id)
        self.generation = int(generation)
        self.x_vec = tuple(float(v) for v in x_vec)
        self.observed_at = int(observed_at)
        self.permitted_provenance = dict(permitted_provenance or {})


class FeedbackEvent:
    __slots__ = ("feedback_id", "origin_event_id", "delivered_target", "delivered_at", "generation", "public_status")

    def __init__(self, feedback_id: int, origin_event_id: int, delivered_target: float, delivered_at: int, generation: int, public_status: Optional[Dict[str, Any]] = None) -> None:
        self.feedback_id = int(feedback_id)
        self.origin_event_id = int(origin_event_id)
        self.delivered_target = float(delivered_target)
        self.delivered_at = int(delivered_at)
        self.generation = int(generation)
        self.public_status = dict(public_status or {})


class AuthorityEvent:
    __slots__ = ("authority_event_id", "op_kind", "context_id", "generation", "scope", "target_id", "authority_seq")

    def __init__(self, authority_event_id: int, op_kind: str, context_id: str, generation: int, scope: str, target_id: Optional[int], authority_seq: int) -> None:
        self.authority_event_id = int(authority_event_id)
        self.op_kind = str(op_kind)
        self.context_id = str(context_id)
        self.generation = int(generation)
        self.scope = str(scope)
        self.target_id = None if target_id is None else int(target_id)
        self.authority_seq = int(authority_seq)


class AllocationCapError(RuntimeError):
    """Raised on preflight allocation exceed when strict enforcement is active."""


class AllocationLedger:
    """Strict byte-level allocation ledger checking persistent and peak limits BEFORE allocation."""

    def __init__(self, persist_cap: int = PRIMARY_VAULT_PERSIST, peak_cap: int = PRIMARY_VAULT_PEAK, strict_preflight: bool = True) -> None:
        self.persist_cap = int(persist_cap)
        self.peak_cap = int(peak_cap)
        self.strict_preflight = bool(strict_preflight)
        self.persist_items: Dict[str, Tuple[int, int]] = {}
        self.temp_items: Dict[str, Tuple[int, int]] = {}
        self.peak_bytes: int = 0
        self.peak_persist_bytes: int = 0
        self.preflight_rejects: int = 0
        self.violations: int = 0

    def can_fit_persist(self, additions: Dict[str, Tuple[int, int]]) -> bool:
        proj = dict(self.persist_items)
        for k, (p, o) in additions.items():
            if int(p) + int(o) <= 0:
                proj.pop(k, None)
            else:
                proj[k] = (int(p), int(o))
        pers = sum(p + o for p, o in proj.values())
        tot = pers + sum(p + o for p, o in self.temp_items.values())
        return pers <= self.persist_cap and tot <= self.peak_cap

    def can_fit_temp(self, additions: Dict[str, Tuple[int, int]]) -> bool:
        proj = dict(self.temp_items)
        for k, (p, o) in additions.items():
            if int(p) + int(o) <= 0:
                proj.pop(k, None)
            else:
                proj[k] = (int(p), int(o))
        tot = self.current_persist() + sum(p + o for p, o in proj.values())
        return tot <= self.peak_cap

    def set_persist(self, name: str, payload_bytes: int, overhead_bytes: int = 0) -> None:
        if self.strict_preflight and not self.can_fit_persist({name: (payload_bytes, overhead_bytes)}):
            self.preflight_rejects += 1
            raise AllocationCapError(f"Persist preflight exceeded on {name}: +{payload_bytes}+{overhead_bytes} > {self.persist_cap}/{self.peak_cap}")
        if payload_bytes + overhead_bytes <= 0:
            self.persist_items.pop(name, None)
        else:
            self.persist_items[name] = (int(payload_bytes), int(overhead_bytes))
        self._sample()

    def remove_persist(self, name: str) -> None:
        self.persist_items.pop(name, None)

    def set_temp(self, name: str, payload_bytes: int, overhead_bytes: int = 0) -> None:
        if payload_bytes + overhead_bytes <= 0:
            self.temp_items.pop(name, None)
            self._sample()
            return
        if self.strict_preflight and not self.can_fit_temp({name: (payload_bytes, overhead_bytes)}):
            self.preflight_rejects += 1
            raise AllocationCapError(f"Temp preflight exceeded on {name}: +{payload_bytes}+{overhead_bytes} > peak {self.peak_cap}")
        self.temp_items[name] = (int(payload_bytes), int(overhead_bytes))
        self._sample()

    def clear_all_temp(self) -> None:
        self.temp_items.clear()

    def current_persist(self) -> int:
        return sum(p + o for p, o in self.persist_items.values())

    def current_persist_payload(self) -> int:
        return sum(p for p, _ in self.persist_items.values())

    def current_total(self) -> int:
        return self.current_persist() + sum(p + o for p, o in self.temp_items.values())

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
            "persist_payload_bytes": self.current_persist_payload(),
            "peak_persist_bytes": self.peak_persist_bytes,
            "peak_bytes": self.peak_bytes,
            "preflight_rejects": self.preflight_rejects,
            "violations": self.violations,
            "feasible": self.preflight_rejects == 0 and self.violations == 0 and self.peak_persist_bytes <= self.persist_cap and self.peak_bytes <= self.peak_cap,
        }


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


def _win32_handles() -> Tuple[Any, Any, wintypes.HANDLE]:
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    k32.GetCurrentProcess.restype = wintypes.HANDLE
    k32.SetPriorityClass.argtypes = [wintypes.HANDLE, wintypes.DWORD]
    k32.SetPriorityClass.restype = wintypes.BOOL
    k32.GetPriorityClass.argtypes = [wintypes.HANDLE]
    k32.GetPriorityClass.restype = wintypes.DWORD
    psapi.GetProcessMemoryInfo.argtypes = [wintypes.HANDLE, ctypes.POINTER(PROCESS_MEMORY_COUNTERS), wintypes.DWORD]
    psapi.GetProcessMemoryInfo.restype = wintypes.BOOL
    k32.GlobalMemoryStatusEx.argtypes = [ctypes.POINTER(MEMORYSTATUSEX)]
    k32.GlobalMemoryStatusEx.restype = wintypes.BOOL
    return k32, psapi, k32.GetCurrentProcess()


def current_memory_telemetry() -> Dict[str, Any]:
    k32, psapi, hproc = _win32_handles()
    pmc = PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(pmc)
    psapi.GetProcessMemoryInfo(hproc, ctypes.byref(pmc), pmc.cb)
    ms = MEMORYSTATUSEX()
    ms.dwLength = ctypes.sizeof(ms)
    k32.GlobalMemoryStatusEx(ctypes.byref(ms))
    return {
        "priority_class_hex": hex(int(k32.GetPriorityClass(hproc))),
        "rss_mib": round(pmc.WorkingSetSize / (1024.0 ** 2), 2),
        "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024.0 ** 2), 2),
        "host_avail_phys_gib": round(ms.ullAvailPhys / (1024.0 ** 3), 3),
        "host_total_phys_gib": round(ms.ullTotalPhys / (1024.0 ** 3), 3),
    }


def enforce_cpu_priority_and_limits() -> Dict[str, Any]:
    BELOW_NORMAL_PRIORITY_CLASS = 0x00004000
    k32, _psapi, hproc = _win32_handles()
    if not k32.SetPriorityClass(hproc, BELOW_NORMAL_PRIORITY_CLASS):
        raise ctypes.WinError(ctypes.get_last_error())
    tel = current_memory_telemetry()
    if int(k32.GetPriorityClass(hproc)) != BELOW_NORMAL_PRIORITY_CLASS:
        raise RuntimeError(f"Expected 0x4000 priority, got {tel['priority_class_hex']}")
    if tel["host_avail_phys_gib"] < 2.0:
        raise RuntimeError(f"Host availPhys {tel['host_avail_phys_gib']} GiB < 2.0 GiB")
    if tel["peak_rss_mib"] > 2048.0:
        raise RuntimeError(f"Peak RSS {tel['peak_rss_mib']} MiB > 2048 MiB")
    tel["cuda_visible_devices"] = os.environ.get("CUDA_VISIBLE_DEVICES", "")
    tel["omp_threads"] = os.environ.get("OMP_NUM_THREADS", "")
    return tel


class ResourceMonitor:
    """1-second background telemetry watcher issuing stop receipt on RSS/free-RAM limit breach."""

    def __init__(self, stage_name: str) -> None:
        self.stage_name = stage_name
        self._stop = threading.Event()
        self.samples: int = 0
        self.max_rss_mib: float = 0.0
        self.min_avail_gib: float = 999.0
        self.breach: Optional[str] = None
        self._thread = threading.Thread(target=self._run, daemon=True)

    def start(self) -> "ResourceMonitor":
        self._thread.start()
        return self

    def _run(self) -> None:
        while not self._stop.is_set():
            tel = current_memory_telemetry()
            self.samples += 1
            self.max_rss_mib = max(self.max_rss_mib, tel["peak_rss_mib"])
            self.min_avail_gib = min(self.min_avail_gib, tel["host_avail_phys_gib"])
            if tel["peak_rss_mib"] > 2048.0 or tel["host_avail_phys_gib"] < 2.0:
                self.breach = f"RSS={tel['peak_rss_mib']} MiB, avail={tel['host_avail_phys_gib']} GiB"
                write_json_checked(EXP_ROOT / f"STOP-RECEIPT-{self.stage_name}.json", {"stage": self.stage_name, "breach": self.breach, **tel})
                break
            self._stop.wait(1.0)

    def stop(self) -> Dict[str, Any]:
        self._stop.set()
        self._thread.join(timeout=2.0)
        return {"samples": self.samples, "max_rss_mib": self.max_rss_mib, "min_avail_gib": round(self.min_avail_gib, 3), "breach": self.breach}


def utc_now() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def append_jsonl(path: Path, entry: Dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(entry, sort_keys=True) + "\n")


def write_jsonl(path: Path, rows: Iterable[Dict[str, Any]]) -> int:
    path.parent.mkdir(parents=True, exist_ok=True)
    count = 0
    with path.open("w", encoding="utf-8") as fh:
        for row in rows:
            fh.write(json.dumps(row, sort_keys=True) + "\n")
            count += 1
    return count


def write_jsonl_gz(path: Path, rows: Iterable[Dict[str, Any]]) -> int:
    path.parent.mkdir(parents=True, exist_ok=True)
    count = 0
    with gzip.open(path, "wt", encoding="utf-8") as fh:
        for row in rows:
            fh.write(json.dumps(row, sort_keys=True) + "\n")
            count += 1
    return count


def append_resource_ledger(stage: str, elapsed_s: float, monitor_info: Optional[Dict[str, Any]] = None, details: Optional[Dict[str, Any]] = None) -> None:
    tel = current_memory_telemetry()
    append_jsonl(
        EXP_ROOT / "RESOURCE-LEDGER.jsonl",
        {"ts_utc": utc_now(), "stage": stage, "elapsed_s": round(float(elapsed_s), 4), "pid": os.getpid(), **tel, "monitor": monitor_info or {}, "details": details or {}},
    )


def append_exposure_ledger(stage: str, kind: str, seeds: Sequence[int], split: str, note: str = "") -> None:
    append_jsonl(
        EXP_ROOT / "EXPOSURE-LEDGER.jsonl",
        {"ts_utc": utc_now(), "stage": stage, "kind": kind, "split": split, "seeds": [int(s) for s in seeds], "note": note},
    )


def append_dev_iteration(stage: str, change: str, outcome: str) -> None:
    append_jsonl(
        EXP_ROOT / "DEVELOPMENT-ITERATIONS.jsonl",
        {"ts_utc": utc_now(), "stage": stage, "change": change, "outcome": outcome},
    )


def write_json_checked(path: Path, payload: Any) -> int:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(payload, indent=2, sort_keys=True) + "\n"
    raw = text.encode("utf-8")
    if len(raw) > MAX_JSON_BYTES:
        raise ValueError(f"{path} exceeds 2 MiB limit ({len(raw)} bytes)")
    path.write_bytes(raw)
    return len(raw)


def update_results_section(section: str, data: Any) -> None:
    p = EXP_ROOT / "RESULTS.json"
    if p.exists():
        cur = json.loads(p.read_text(encoding="utf-8"))
    else:
        cur = {"campaign": CAMPAIGN, "qualification": "HOLD"}
    cur[section] = data
    write_json_checked(p, cur)


def file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_abi_guards() -> Dict[str, Any]:
    s_ev = SupportEvent(1, "A", 1, (1.0, 0.0), 1, {"op_type": "SUPPORT_EX"})
    f_ev = FeedbackEvent(1, 1, 1.0, 1, 1, {"valid_flag": True})
    a_ev = AuthorityEvent(1, "ACQUIRE", "A", 1, "CURRENT", 1, 1)
    probes: Dict[str, bool] = {}
    for field in FORBIDDEN_LATENT_FIELDS:
        all_ok = True
        for obj in (s_ev, f_ev, a_ev):
            got_err = False
            set_err = False
            try:
                getattr(obj, field)
            except AttributeError:
                got_err = True
            try:
                setattr(obj, field, 123)
            except AttributeError:
                set_err = True
            all_ok = all_ok and got_err and set_err
        probes[field] = all_ok
    return {"all_forbidden_blocked": all(probes.values()), "forbidden_count": len(FORBIDDEN_LATENT_FIELDS), "probes": probes}


def _hadamard(d: int) -> np.ndarray:
    H = np.array([[1.0]], dtype=np.float64)
    n = 1
    while n < d:
        H = np.block([[H, H], [H, -H]])
        n *= 2
    return H / math.sqrt(d)


def sample_real_inputs(
    K: int, d: int, split: str, family: str, seed: int, ep: int, world: str, stream: str, ensure_full_rank: bool = True,
) -> np.ndarray:
    """SBP-13 Section 5.4 distinct structural input families (EVAL F1..F5 and DEV 4111..4333)."""
    rng = np.random.default_rng(sha256_seed(split, family, seed, ep, world, stream))
    if split == "DEV":
        if seed == 4111:
            # Uniform sphere scaled to expected squared norm d
            Z = rng.standard_normal((K, d))
            nrm = np.maximum(1e-12, np.linalg.norm(Z, axis=1, keepdims=True))
            X = (Z / nrm) * math.sqrt(d)
        elif seed == 4222:
            # Block-two Givens rotations with anisotropy 2 (trace d)
            var = np.array([4.0 / 3.0 if (j % 2 == 0) else 2.0 / 3.0 for j in range(d)], dtype=np.float64)
            Q = np.eye(d, dtype=np.float64)
            for j in range(0, d - 1, 2):
                th = float(rng.uniform(0.0, 2.0 * math.pi))
                c, s = math.cos(th), math.sin(th)
                Q[j : j + 2, j : j + 2] = [[c, -s], [s, c]]
            X = (rng.standard_normal((K, d)) * np.sqrt(var)[None, :]) @ Q.T
        else:
            # Randomly permuted diagonal variance progression 1..2 normalized to trace d
            raw = np.linspace(1.0, 2.0, d, dtype=np.float64)
            raw *= d / np.sum(raw)
            var = raw[rng.permutation(d)]
            X = rng.standard_normal((K, d)) * np.sqrt(var)[None, :]
    else:
        if family == "F1":
            # Isotropic Gaussian
            X = rng.standard_normal((K, d))
        elif family == "F2":
            # Diagonal geometric covariance spectrum 4^(-j/(d-1)) normalized to trace d
            raw = np.array([4.0 ** (-j / max(1, d - 1)) for j in range(d)], dtype=np.float64)
            raw *= d / np.sum(raw)
            X = rng.standard_normal((K, d)) * np.sqrt(raw)[None, :]
        elif family == "F3":
            # Orthogonally rotated spiked covariance (top quarter = 4, rest = 1, trace d) using sign-corrected QR
            raw = np.ones(d, dtype=np.float64)
            raw[: max(1, d // 4)] = 4.0
            raw *= d / np.sum(raw)
            G = rng.standard_normal((d, d))
            Q, R = np.linalg.qr(G)
            Q = Q * np.where(np.diag(R) >= 0.0, 1.0, -1.0)
            X = (rng.standard_normal((K, d)) * np.sqrt(raw)[None, :]) @ Q.T
        elif family == "F4":
            # Cyclically alternating coordinate-block excitation scaled sqrt(d/blocksize)
            bs = max(2, d // 4)
            n_blk = d // bs
            X = np.zeros((K, d), dtype=np.float64)
            sc = math.sqrt(d / float(bs))
            for t in range(K):
                bidx = t % n_blk
                sl = slice(bidx * bs, (bidx + 1) * bs)
                X[t, sl] = rng.standard_normal(bs) * sc
        elif family == "F5":
            # Signed normalized Hadamard rotation of alternating coordinate variances trace d
            raw = np.array([2.0 if (j % 2 == 0) else 0.5 for j in range(d)], dtype=np.float64)
            raw *= d / np.sum(raw)
            H = _hadamard(d)
            sl = rng.choice([-1.0, 1.0], size=d)
            sr = rng.choice([-1.0, 1.0], size=d)
            Q = (sl[:, None] * H) * sr[None, :]
            X = (rng.standard_normal((K, d)) * np.sqrt(raw)[None, :]) @ Q.T
        else:
            raise ValueError(f"Unknown family {family}")

    if ensure_full_rank and K >= d:
        r = np.linalg.matrix_rank(X)
        if r < d:
            # Blend minimal orthogonal jitter to break accidental singularity cleanly
            X = X + 1e-3 * rng.standard_normal((K, d))
    return X


def order_gf2_pool(d: int, split: str, family: str, seed: int, ep: int, world: str) -> List[np.ndarray]:
    """SBP-13 Section 5.4 deterministic priority orderings of distinct nonzero GF(2)^d vectors."""
    all_nz = [np.array([(m >> i) & 1 for i in range(d)], dtype=np.int64) for m in range(1, 1 << d)]
    rng = np.random.default_rng(sha256_seed(split, family, seed, ep, world, "gf2_order"))
    tie = rng.permutation(len(all_nz))
    indexed = list(enumerate(all_nz))
    if split == "DEV":
        if seed == 4111:
            return [all_nz[i] for i in tie]
        if seed == 4222:
            return all_nz  # Lexicographic
        # Alternating parity priority
        indexed.sort(key=lambda iv: (int(np.sum(iv[1])) % 2, int(tie[iv[0]])))
        return [iv[1] for iv in indexed]

    if family == "F1":
        return [all_nz[i] for i in tie]
    if family == "F2":
        indexed.sort(key=lambda iv: (int(np.sum(iv[1])), int(tie[iv[0]])))
    elif family == "F3":
        indexed.sort(key=lambda iv: (-int(np.sum(iv[1])), int(tie[iv[0]])))
    elif family == "F4":
        indexed.sort(key=lambda iv: (int(np.sum(iv[1])) % 2, int(tie[iv[0]])))
    elif family == "F5":
        half = d // 2
        indexed.sort(key=lambda iv: (int(np.sum(iv[1][:half])), int(np.sum(iv[1])), int(tie[iv[0]])))
    else:
        raise ValueError(f"Unknown GF2 family {family}")
    return [iv[1] for iv in indexed]


def balanced_accuracy_binary(preds: Sequence[Optional[int]], truths: Sequence[int]) -> float:
    pos_tot = pos_ok = neg_tot = neg_ok = 0
    for p, y in zip(preds, truths):
        if y == 1:
            pos_tot += 1
            if p == 1:
                pos_ok += 1
        else:
            neg_tot += 1
            if p == 0:
                neg_ok += 1
    if pos_tot == 0 or neg_tot == 0:
        return (pos_ok + neg_ok) / max(1, pos_tot + neg_tot)
    return 0.5 * ((pos_ok / pos_tot) + (neg_ok / neg_tot))


def safe_rel_gain(baseline: float, candidate: float, eps: float = 1e-12) -> Optional[float]:
    if abs(float(baseline)) <= eps:
        return None
    return float((baseline - candidate) / baseline)


def paired_family_stats(
    diffs: Sequence[float],
    episodes_per_fam: int = EVAL_EPISODES_PER_FAM,
    seed: int = 4111,
    n_boot: int = 2000,
) -> Dict[str, Any]:
    """Primary family-level (n=5, df=4, t_two=2.776445, t_one=2.131847) paired contrasts + episode CI."""
    arr = np.asarray(diffs, dtype=np.float64)
    n = len(arr)
    mean = float(np.mean(arr)) if n > 0 else 0.0
    if n <= 1 or np.allclose(arr, arr[0]):
        ep_lo = ep_hi = mean
    else:
        rng = np.random.default_rng(seed)
        idx = rng.integers(0, n, size=(n_boot, n))
        boots = np.mean(arr[idx], axis=1)
        ep_lo, ep_hi = [float(x) for x in np.percentile(boots, [2.5, 97.5])]

    n_fams = n // episodes_per_fam if (episodes_per_fam > 0 and n % episodes_per_fam == 0) else 0
    if n_fams >= 2:
        fam_means = np.mean(arr.reshape(n_fams, episodes_per_fam), axis=1)
        fam_mean = float(np.mean(fam_means))
        fam_se = float(np.std(fam_means, ddof=1) / math.sqrt(n_fams))
        fam_lo = fam_mean - T_CRIT_TWO_SIDED_DF4 * fam_se
        fam_hi = fam_mean + T_CRIT_TWO_SIDED_DF4 * fam_se
        fam_one_upper = fam_mean + T_CRIT_ONE_SIDED_DF4 * fam_se
        fam_one_lower = fam_mean - T_CRIT_ONE_SIDED_DF4 * fam_se
        fam_min, fam_max = float(np.min(fam_means)), float(np.max(fam_means))
    else:
        fam_means = arr
        fam_mean = mean
        fam_lo = fam_hi = fam_one_upper = fam_one_lower = fam_min = fam_max = mean

    return {
        "mean": round(fam_mean, 6),
        "family_means": [round(float(x), 6) for x in fam_means],
        "family_min": round(fam_min, 6),
        "family_max": round(fam_max, 6),
        "family_t_ci_low": round(fam_lo, 6),
        "family_t_ci_high": round(fam_hi, 6),
        "family_one_sided_upper": round(fam_one_upper, 6),
        "family_one_sided_lower": round(fam_one_lower, 6),
        "ep_ci_low": round(ep_lo, 6),
        "ep_ci_high": round(ep_hi, 6),
        "n_episodes": n,
        "n_families": n_fams,
    }
