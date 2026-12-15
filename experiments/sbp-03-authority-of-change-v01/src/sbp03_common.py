"""Shared CPU-only runtime, ABI dataclasses, isolation guards, metric helpers & telemetry for SBP-03."""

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
from dataclasses import asdict, dataclass, field
import datetime as _dt
import hashlib
import json
import pathlib
import time
from typing import Any

import numpy as np

ROOT_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-03-authority-of-change-v01")
SBP00_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-00-selective-bounded-propagation-v01")
SBP01_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-01-imperfect-coordinates-v01")
SBP02_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-02-atlas-selective-change-v01")
SBP02R_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\sbp-02r-robust-selective-change-v01")

RESOURCE_LEDGER_PATH = ROOT_DIR / "RESOURCE-LEDGER.jsonl"
EXPOSURE_LEDGER_PATH = ROOT_DIR / "EXPOSURE-LEDGER.jsonl"
ITERATIONS_LEDGER_PATH = ROOT_DIR / "DEVELOPMENT-ITERATIONS.jsonl"

BELOW_NORMAL_PRIORITY_CLASS = 0x00004000
FROZEN_SEEDS = [611, 722, 833, 944, 1055]
EPISODES_PER_SEED = 24  # 120 independent episodes per stochastic regime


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
    assert host_free is None or host_free >= 2.0, f"Host free RAM below 2 GiB: {host_free}"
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


def log_exposure(stage: str, counts: dict[str, int], overlap: int = 0, details: dict[str, Any] | None = None) -> None:
    rec: dict[str, Any] = {
        "ts_utc": utc_now_iso(),
        "stage": stage,
        "counts": counts,
        "train_dev_overlap": overlap,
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


# ---------------------------------------------------------------------------
# Strict Section 7 Public Evidence ABI vs Hidden Oracle Segregation
# ---------------------------------------------------------------------------

VALID_DECISIONS = ("COMMIT", "NO_OP", "DEFER", "REJECT", "REQUEST_EVIDENCE", "HISTORICAL_ONLY")


@dataclass(frozen=True, slots=True)
class PublicObservation:
    """Strict ordinary public observation: contains ZERO oracle/hidden fields."""

    event_id: str
    obs_id_sig: np.ndarray
    obs_role_sig: np.ndarray
    rel_feat: np.ndarray
    payload_val: np.ndarray | None
    op_type: str  # ASSERT | CORRECT | RETRACT | REINSTATE | QUERY
    field_evidence_refs: dict[str, str]
    reported_event_time: int | None
    valid_interval: tuple[int | None, int | None]
    arrival_time: int
    source_id: str | None
    public_parent_refs: tuple[str, ...]
    version_ref: tuple[int | None, int | None]  # (claimed_ver, supersedes_ver)
    reliability_feats: dict[str, float]
    missing_fields: tuple[str, ...]
    verified_public_meta: dict[str, Any]
    supplied_public_target_id: int | None = None  # ONLY populated in Stage A1 clean-target diagnostic!


@dataclass(frozen=True, slots=True)
class HiddenTruth:
    """Strictly segregated evaluator/oracle truth — NEVER passed to ordinary arms."""

    true_target_idx: int
    true_identity_valid: bool
    true_relation_valid: bool
    true_authority_valid: bool
    true_dep_cluster: int
    true_is_duplicate: bool
    true_is_historical_only: bool
    true_reassigned: bool


@dataclass(frozen=True, slots=True)
class Proposal:
    target_candidates: tuple[int, ...]
    proposed_deltas: dict[int, Any]
    requested_action: str
    epistemic_conf: float
    reason_codes: tuple[str, ...]
    evidence_refs: tuple[str, ...]
    expected_version_preconditions: dict[int, int]
    feasibility_disposition: str
    estimated_bytes: int


def atomic_commit_if_valid(
    state: dict[int, dict[str, Any]],
    proposal: Proposal,
    active_retractions: set[int],
    feasibility_ok: bool,
) -> tuple[str, dict[int, dict[str, Any]]]:
    """Verify state/version preconditions atomically before mutating a copy/live state."""
    if proposal.requested_action not in ("COMMIT",):
        return proposal.requested_action, state
    if not feasibility_ok:
        return "REJECT", state
    for tid, exp_ver in proposal.expected_version_preconditions.items():
        if tid in active_retractions:
            return "DEFER", state
        cur_ver = state.get(tid, {}).get("version", 0)
        if cur_ver != exp_ver:
            return "DEFER", state  # Stale TOCTOU precondition invalidated!
    # Apply valid deltas cleanly
    for tid, delta in proposal.proposed_deltas.items():
        rec = state.setdefault(tid, {"version": 0, "val": None, "history": []})
        if rec["val"] is not None:
            rec["history"].append((rec["version"], rec["val"]))
        rec["version"] = rec["version"] + 1
        rec["val"] = copy.deepcopy(delta)
    return "COMMIT", state


# ---------------------------------------------------------------------------
# Stage 0 Metric Integrity & Episode-Clustered Statistical Helpers
# ---------------------------------------------------------------------------


def conditional_risk(harm_count: int, commit_count: int) -> float | None:
    """Explicitly undefined (None) when commit coverage == 0."""
    if commit_count <= 0:
        return None
    return float(harm_count) / float(commit_count)


def safe_sparse_decode(slot_map: dict[int, tuple[np.ndarray, np.ndarray]], query: np.ndarray, cos_thresh: float = 0.70) -> tuple[str, np.ndarray | None]:
    """Explicitly return ('UNKNOWN', None) instead of zeros(d) to prevent argmax(zeros)==0 tiebreak."""
    if not slot_map:
        return "UNKNOWN", None
    best_s = max(slot_map.values(), key=lambda it: float(np.dot(it[0], query)))
    if float(np.dot(best_s[0], query)) <= cos_thresh:
        return "UNKNOWN", None
    return "HIT", best_s[1].copy()


def paired_summary(values: list[float] | np.ndarray, seed: int = 20261203) -> dict[str, float]:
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


def harm_gate_check(cand_harm: np.ndarray, base_harm: np.ndarray, cand_cov: float, base_cov: float, cand_eff: float, base_eff: float, seed: int = 20261203) -> dict[str, Any]:
    diff = np.asarray(cand_harm, dtype=np.float64) - np.asarray(base_harm, dtype=np.float64)
    ci = paired_summary(diff, seed=seed)
    b_m = float(np.mean(base_harm))
    c_m = float(np.mean(cand_harm))
    if b_m >= 0.005:
        red = (b_m - c_m) / b_m
        harm_ok = bool(red >= 0.20 and ci["ci95_high"] < 0.0)
        mode = "relative_20pct"
    else:
        red = None
        harm_ok = bool(c_m - b_m <= 0.005)
        mode = "abs_noninferiority_0.005"
    cov_ok = bool(cand_cov >= base_cov - 0.02)
    eff_ok = bool(cand_eff >= base_eff - 0.02)
    return {
        "mode": mode,
        "base_harm_mean": round(b_m, 6),
        "cand_harm_mean": round(c_m, 6),
        "rel_harm_reduction": round(float(red), 4) if red is not None else None,
        "paired_diff_ci95": [ci["ci95_low"], ci["ci95_high"]],
        "cov_diff": round(cand_cov - base_cov, 4),
        "eff_diff": round(cand_eff - base_eff, 4),
        "passes_gate": bool(harm_ok and cov_ok and eff_ok),
    }


def hash_episode_stream(events: list[PublicObservation]) -> str:
    """Deterministic SHA-256 over immutable public observation fields."""
    parts = []
    for e in events:
        parts.append({
            "event_id": e.event_id,
            "obs_id": np.round(e.obs_id_sig, 8).tolist(),
            "op": e.op_type,
            "arr": e.arrival_time,
            "rep_t": e.reported_event_time,
            "val_int": e.valid_interval,
            "src": e.source_id,
            "ver": e.version_ref,
        })
    return sha256_bytes(json.dumps(parts, sort_keys=True).encode("utf-8"))


def verify_parent_anchors() -> dict[str, Any]:
    targets = [
        SBP00_DIR / "MECHANISM-REGISTRY.json",
        SBP01_DIR / "ADDRESS-AND-REVISION-ABI.md",
        SBP02_DIR / "REPRODUCTION-RECEIPTS.json",
        SBP02R_DIR / "RESULTS.json",
        SBP02R_DIR / "REPRODUCTION-RECEIPTS.json",
        SBP02R_DIR / "STAGE-A-DISPOSITION.json",
    ]
    return {str(p): sha256_file(p) for p in targets}


class RunTimer:
    def __init__(self) -> None:
        self.t0 = time.perf_counter()

    def elapsed(self) -> float:
        return time.perf_counter() - self.t0
