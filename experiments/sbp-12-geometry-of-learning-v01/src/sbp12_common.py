"""Shared infrastructure for FIREFLY XIV / SBP-12: deterministic SHA-256 JSON seeds, strict ABI, preflight AllocationLedger, F1-F5 orthogonal transforms, CPU telemetry, and df=4 inference."""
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

CAMPAIGN: str = "sbp-12-geometry-of-learning-v01"
EXP_ROOT: Path = Path(__file__).resolve().parent.parent
SRC_DIR: Path = Path(__file__).resolve().parent
REPO_ROOT: Path = EXP_ROOT.parent.parent

DEV_SEEDS: List[int] = [3111, 3222, 3333]
DEV_EPISODES_PER_SEED: int = 8  # 3 * 8 = 24
EVAL_FAMILIES: List[Tuple[str, int]] = [
    ("F1", 27101),
    ("F2", 28202),
    ("F3", 29303),
    ("F4", 30404),
    ("F5", 31505),
]
EVAL_EPISODES_PER_FAM: int = 24  # 5 * 24 = 120

RESOURCE_TIERS: List[Tuple[str, int, int]] = [
    ("T4K", 4096, 8192),
    ("T8K", 8192, 16384),
    ("T16K", 16384, 32768),
    ("T32K", 32768, 65536),
    ("T64K", 65536, 131072),
]
PRIMARY_PERSIST_CAP: int = 8192
PRIMARY_PEAK_CAP: int = 16384
MAX_JSON_BYTES: int = 2 * 1024 * 1024
CUMULATIVE_LIMIT_S: float = 120.0 * 60.0
EXACT_F64_TOL: float = 1e-10
NUMERICAL_EPS: float = 1e-8

# Student-t critical values for df = 4 (5 fixed structural families)
T_CRIT_TWO_SIDED_DF4: float = 2.776445
T_CRIT_ONE_SIDED_DF4: float = 2.131847

FORBIDDEN_LATENT_FIELDS: Tuple[str, ...] = (
    "true_w",
    "true_Q",
    "true_rot",
    "true_target_func",
    "true_regime",
    "true_old_w",
    "true_new_w",
    "oracle_direction",
    "oracle_update_delta",
    "clean_unflagged_label",
    "corruption_flag",
    "is_corrupt",
    "future_support",
    "query_label",
    "evaluator_errors",
    "hidden_twin_index",
    "true_order_flag",
    "true_covariance",
)


def sha256_seed(split: str, family: str, seed: int, episode: int, world: str, stream: str) -> int:
    """Deterministic seed from first 8 big-endian bytes of SHA-256 over canonical compact JSON."""
    payload = json.dumps(
        [CAMPAIGN, str(split), str(family), int(seed), int(episode), str(world), str(stream)],
        separators=(",", ":"),
        ensure_ascii=True,
    ).encode("utf-8")
    return int.from_bytes(hashlib.sha256(payload).digest()[:8], "big")


class PublicLearningObs:
    """Strict public observation container with __slots__ blocking any privileged truth fields."""

    __slots__ = (
        "tick",
        "event_id",
        "phase",
        "context_id",
        "x_vec",
        "op_type",
        "authority_claim",
        "feedback",
        "probe_budget_ok",
    )

    def __init__(
        self,
        tick: int,
        event_id: int,
        phase: str,
        context_id: int,
        x_vec: Sequence[float],
        op_type: str,
        authority_claim: Optional[Dict[str, Any]] = None,
        feedback: Optional[Dict[str, Any]] = None,
        probe_budget_ok: bool = True,
    ) -> None:
        self.tick = int(tick)
        self.event_id = int(event_id)
        self.phase = str(phase)
        self.context_id = int(context_id)
        self.x_vec = tuple(float(v) for v in x_vec)
        self.op_type = str(op_type)
        self.authority_claim = dict(authority_claim or {})
        self.feedback = None if feedback is None else dict(feedback)
        self.probe_budget_ok = bool(probe_budget_ok)

    def measured_nbytes(self) -> int:
        extra = json.dumps({"a": self.authority_claim, "f": self.feedback}, sort_keys=True, separators=(",", ":")).encode("utf-8")
        return sys.getsizeof(self.x_vec) + len(self.op_type.encode("utf-8")) + len(extra) + 64


class AllocationCapError(RuntimeError):
    """Raised on preflight allocation exceed when strict enforcement is requested."""


class AllocationLedger:
    """Exact byte-level resource tracker with preflight reject-before-exceed checks."""

    def __init__(self, persist_cap: int = PRIMARY_PERSIST_CAP, peak_cap: int = PRIMARY_PEAK_CAP, strict_preflight: bool = True) -> None:
        self.persist_cap = int(persist_cap)
        self.peak_cap = int(peak_cap)
        self.strict_preflight = bool(strict_preflight)
        self.persist_items: Dict[str, Tuple[int, int]] = {}  # name -> (payload_bytes, overhead_bytes)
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
            raise AllocationCapError(f"Persist preflight cap exceeded on {name}: +{payload_bytes}+{overhead_bytes} > {self.persist_cap}/{self.peak_cap}")
        if payload_bytes + overhead_bytes <= 0:
            self.persist_items.pop(name, None)
        else:
            self.persist_items[name] = (int(payload_bytes), int(overhead_bytes))
        self._sample()

    def set_temp(self, name: str, payload_bytes: int, overhead_bytes: int = 0) -> None:
        if payload_bytes + overhead_bytes <= 0:
            self.temp_items.pop(name, None)
            self._sample()
            return
        if self.strict_preflight and not self.can_fit_temp({name: (payload_bytes, overhead_bytes)}):
            self.preflight_rejects += 1
            raise AllocationCapError(f"Temp preflight cap exceeded on {name}: +{payload_bytes}+{overhead_bytes} > peak {self.peak_cap}")
        self.temp_items[name] = (int(payload_bytes), int(overhead_bytes))
        self._sample()

    def clear_temp(self, name: str) -> None:
        self.temp_items.pop(name, None)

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
    obs = PublicLearningObs(
        1, 1, "SUPPORT", 0, (1.0, 0.0), "SUPPORT_EX",
        {"sig_ok": True, "scope_ok": True, "version_gen": 1, "norm_cap": 1.0, "op_id": 1},
        {"origin_event_id": 1, "value": 1.0, "delivered_tick": 1, "delivered_gen": 1, "valid_flag": True},
    )
    probes: Dict[str, bool] = {}
    for f in FORBIDDEN_LATENT_FIELDS:
        blocked_get = False
        blocked_set = False
        try:
            getattr(obs, f)
        except AttributeError:
            blocked_get = True
        try:
            setattr(obs, f, 123)
        except AttributeError:
            blocked_set = True
        probes[f] = bool(blocked_get and blocked_set)
    return {
        "all_forbidden_blocked": all(probes.values()),
        "forbidden_count": len(FORBIDDEN_LATENT_FIELDS),
        "sample_obs_nbytes": obs.measured_nbytes(),
        "probes": probes,
    }


def _hadamard_matrix(d: int) -> np.ndarray:
    assert d >= 1 and (d & (d - 1)) == 0, f"Hadamard requires power of 2, got {d}"
    H = np.array([[1.0]], dtype=np.float64)
    n = 1
    while n < d:
        H = np.block([[H, H], [H, -H]])
        n *= 2
    return H / math.sqrt(d)


def rotation_matrix(d: int, split: str, family: str, seed: int, ep: int, world: str) -> np.ndarray:
    """Construct structurally distinct orthogonal matrices across DEV seeds and EVAL F1..F5 families."""
    rng = np.random.default_rng(sha256_seed(split, family, seed, ep, world, "rot_Q"))
    if split == "DEV":
        if seed == 3111:
            # Block-2 random Givens rotations
            Q = np.eye(d, dtype=np.float64)
            for j in range(0, d - 1, 2):
                th = float(rng.uniform(0.0, 2.0 * math.pi))
                c, s = math.cos(th), math.sin(th)
                Q[j : j + 2, j : j + 2] = np.array([[c, -s], [s, c]], dtype=np.float64)
            return Q
        if seed == 3222:
            # Signed coordinate permutation
            perm = rng.permutation(d)
            signs = rng.choice([-1.0, 1.0], size=d)
            Q = np.zeros((d, d), dtype=np.float64)
            Q[np.arange(d), perm] = signs
            return Q
        # 3333 or fallback: block-8 QR
        b = min(8, d)
        Q = np.zeros((d, d), dtype=np.float64)
        for st in range(0, d, b):
            G = rng.standard_normal((b, b))
            qb, rb = np.linalg.qr(G)
            sgn = np.where(np.diag(rb) >= 0.0, 1.0, -1.0)
            Q[st : st + b, st : st + b] = qb * sgn
        return Q

    # EVAL families F1..F5
    if family == "F1":
        # Full Haar QR sign-corrected
        G = rng.standard_normal((d, d))
        Q, R = np.linalg.qr(G)
        sgn = np.where(np.diag(R) >= 0.0, 1.0, -1.0)
        return Q * sgn
    if family == "F2":
        # Signed normalized Walsh-Hadamard
        H = _hadamard_matrix(d)
        s_l = rng.choice([-1.0, 1.0], size=d)
        s_r = rng.choice([-1.0, 1.0], size=d)
        return (s_l[:, None] * H) * s_r[None, :]
    if family == "F3":
        # Random permuted 2-layer butterfly Givens pi/4
        Q = np.eye(d, dtype=np.float64)
        c = 1.0 / math.sqrt(2.0)
        for _layer in range(2):
            perm = rng.permutation(d)
            B = np.eye(d, dtype=np.float64)
            for k in range(0, d - 1, 2):
                i, j = int(perm[k]), int(perm[k + 1])
                sgn = float(rng.choice([-1.0, 1.0]))
                s = sgn * c
                B[i, i] = c
                B[i, j] = -s
                B[j, i] = s
                B[j, j] = c
            Q = B @ Q
        perm_f = rng.permutation(d)
        return Q[perm_f, :]
    if family == "F4":
        # Block-16 Haar (block-8 if d=8) with random permutations
        b = 8 if d == 8 else min(16, d)
        Q_blk = np.zeros((d, d), dtype=np.float64)
        for st in range(0, d, b):
            G = rng.standard_normal((b, b))
            qb, rb = np.linalg.qr(G)
            sgn = np.where(np.diag(rb) >= 0.0, 1.0, -1.0)
            Q_blk[st : st + b, st : st + b] = qb * sgn
        p1 = rng.permutation(d)
        p2 = rng.permutation(d)
        return Q_blk[p1, :][:, p2]
    if family == "F5":
        # 8 random Householder reflections with independent unit vectors
        Q = np.eye(d, dtype=np.float64)
        for _ in range(8):
            v = rng.standard_normal(d)
            nv = float(np.linalg.norm(v))
            if nv > 1e-12:
                v = v / nv
                Q = Q - 2.0 * np.outer(v, v @ Q)
        return Q
    raise ValueError(f"Unknown family {family}")


def build_spectrum(d: int, kappa: float, mode: str) -> np.ndarray:
    """Construct eigenvalues with trace equal to d."""
    if kappa <= 1.0 + 1e-12:
        return np.ones(d, dtype=np.float64)
    if mode == "spiked":
        k_top = max(1, d // 16)
        raw = np.ones(d, dtype=np.float64)
        raw[:k_top] = float(kappa)
    elif mode == "geometric":
        raw = np.array([float(kappa) ** (-j / max(1, d - 1)) for j in range(d)], dtype=np.float64)
    else:
        raise ValueError(f"Unknown spectrum mode {mode}")
    return raw * (float(d) / float(np.sum(raw)))


def balanced_accuracy_binary(preds: Sequence[Optional[int]], truths: Sequence[int]) -> float:
    """Binary balanced accuracy; abstentions (None) count strictly incorrect."""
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
    """Relative error reduction (baseline - candidate) / baseline; returns None if baseline <= eps."""
    if abs(float(baseline)) <= eps:
        return None
    return float((baseline - candidate) / baseline)


def paired_family_stats(
    diffs: Sequence[float],
    episodes_per_fam: int = EVAL_EPISODES_PER_FAM,
    seed: int = 3111,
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
