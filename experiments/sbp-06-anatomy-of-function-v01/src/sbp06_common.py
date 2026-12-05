"""Shared infrastructure, dual exact behavioral analyzers, ABI guards & telemetry for SBP-06."""
from __future__ import annotations

import ctypes
import hashlib
import json
import math
import os
import sys
import time
from collections import deque
from ctypes import wintypes
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable, Dict, Iterable, List, Optional, Sequence, Set, Tuple

sys.dont_write_bytecode = True
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["OPENBLAS_NUM_THREADS"] = "2"
os.environ["NUMEXPR_NUM_THREADS"] = "2"

import numpy as np

CAMPAIGN = "sbp-06-anatomy-of-function-v01"
EXP_ROOT = Path(__file__).resolve().parent.parent
REPO_ROOT = EXP_ROOT.parent.parent
DATA_DIR = EXP_ROOT / "data"
DEV_CAL_FAM = [2601, 2602, 2603]
EVAL_SEEDS = [2701, 2802, 2903, 3004, 3105]
EPISODES_PER_SEED = 24  # 5 * 24 = 120 paired episodes per cell
MAX_JSON_BYTES = 2 * 1024 * 1024

FORBIDDEN_LATENT_FIELDS: Tuple[str, ...] = (
    "latent_bit",
    "true_state",
    "hidden_epoch",
    "latent_flag_a",
    "oracle_quotient",
    "oracle_reward",
    "K_clean",
    "M_full",
    "future_queries",
    "superseded_oracle_mask",
)


class PublicObs:
    """Strictly public, fixed-field runtime observation exposed to ordinary mechanisms."""

    __slots__ = (
        "tick",
        "action",
        "obs_symbol",
        "public_ver",
        "valid_flag",
        "update_delta",
        "query_vec",
        "metadata",
    )

    def __init__(
        self,
        tick: int,
        action: str,
        obs_symbol: Any,
        public_ver: int = 0,
        valid_flag: bool = True,
        update_delta: Optional[np.ndarray] = None,
        query_vec: Optional[np.ndarray] = None,
        metadata: Optional[Dict[str, Any]] = None,
    ) -> None:
        self.tick = int(tick)
        self.action = str(action)
        self.obs_symbol = obs_symbol
        self.public_ver = int(public_ver)
        self.valid_flag = bool(valid_flag)
        self.update_delta = update_delta
        self.query_vec = query_vec
        self.metadata = metadata or {}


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
    BELOW_NORMAL_PRIORITY_CLASS = 0x00004000
    k32, psapi, hproc = _win32_handles()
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
        raise RuntimeError(f"Host availPhys {avail_gib:.2f} GiB < 2.0 GiB")
    if peak_mib > 2048.0:
        raise RuntimeError(f"Process tree peak RSS {peak_mib:.1f} MiB > 2048 MiB")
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
    k32, psapi, hproc = _win32_handles()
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
    """EVAL generator family: Haar orthonormal rows via QR."""
    if n_vecs <= dim:
        q, r = np.linalg.qr(rng.standard_normal((dim, n_vecs)))
        d = np.sign(np.diag(r))
        d[d == 0] = 1.0
        return (q * d).T.astype(np.float64)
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
    """DEV_CAL_FAM generator family: sparse Rademacher directions."""
    raw = rng.choice([-1.0, 0.0, 1.0], size=(n_vecs, dim), p=[0.25, 0.50, 0.25]).astype(np.float64)
    for i in range(n_vecs):
        if np.linalg.norm(raw[i]) < 1e-8:
            raw[i, i % dim] = 1.0
    raw /= np.linalg.norm(raw, axis=1, keepdims=True)
    return raw


def assert_order_invariance(
    fn_make_arms: Callable[[], Dict[str, Any]],
    run_one: Callable[[Any], Dict[str, float]],
    metric_keys: Sequence[str],
    tol: float = 1e-12,
) -> Dict[str, Any]:
    fwd = fn_make_arms()
    rev_keys = list(reversed(list(fwd.keys())))
    fwd_res = {k: run_one(a) for k, a in fwd.items()}
    rev = fn_make_arms()
    rev_res = {k: run_one(rev[k]) for k in rev_keys}
    max_diff = 0.0
    for k in fwd_res:
        for mk in metric_keys:
            d = abs(float(fwd_res[k][mk]) - float(rev_res[k][mk]))
            if d > max_diff:
                max_diff = d
    return {"arms_checked": len(fwd_res), "max_abs_diff": max_diff, "passed": max_diff <= tol}


# ==============================================================================
# TWO INDEPENDENT EXACT BEHAVIORAL EQUIVALENCE ANALYZERS (Finite Mealy Worlds)
# ==============================================================================
@dataclass(frozen=True)
class FiniteMealyWorld:
    name: str
    states: Tuple[Any, ...]
    initial_states: Tuple[Any, ...]
    all_actions: Tuple[str, ...]
    step_fn: Callable[[Any, str], Tuple[Any, Any]]  # (state, action) -> (next_state, output)

    def reachable_states(self, allowed_actions: Sequence[str]) -> Tuple[Any, ...]:
        seen: Set[Any] = set(self.initial_states)
        q: deque = deque(self.initial_states)
        while q:
            s = q.popleft()
            for a in allowed_actions:
                ns, _ = self.step_fn(s, a)
                if ns not in seen:
                    seen.add(ns)
                    q.append(ns)
        # Preserve canonical declaration order from self.states where possible
        order_idx = {st: i for i, st in enumerate(self.states)}
        return tuple(sorted(seen, key=lambda x: (order_idx.get(x, 10**9), repr(x))))


def moore_partition_refinement(
    world: FiniteMealyWorld,
    allowed_actions: Sequence[str],
    state_space: Optional[Sequence[Any]] = None,
) -> Dict[str, Any]:
    """Method 1: Iterative Moore partition refinement for right-congruence quotient."""
    states = tuple(state_space) if state_space is not None else world.reachable_states(allowed_actions)
    actions = tuple(allowed_actions)
    idx_of = {s: i for i, s in enumerate(states)}

    # Step 0: Partition by immediate 1-step output signature over all allowed actions
    sig0: Dict[Tuple[Any, ...], int] = {}
    labels = [0] * len(states)
    for i, s in enumerate(states):
        out_vec = tuple(world.step_fn(s, a)[1] for a in actions)
        if out_vec not in sig0:
            sig0[out_vec] = len(sig0)
        labels[i] = sig0[out_vec]

    iterations = 0
    while True:
        iterations += 1
        sig_next: Dict[Tuple[Any, ...], int] = {}
        new_labels = [0] * len(states)
        for i, s in enumerate(states):
            nxt_classes = tuple(labels[idx_of[world.step_fn(s, a)[0]]] for a in actions)
            key = (labels[i], nxt_classes)
            if key not in sig_next:
                sig_next[key] = len(sig_next)
            new_labels[i] = sig_next[key]
        if new_labels == labels:
            break
        labels = new_labels

    # Canonical class re-indexing by lowest member index
    remap: Dict[int, int] = {}
    canon = [0] * len(states)
    for i, lb in enumerate(labels):
        if lb not in remap:
            remap[lb] = len(remap)
        canon[i] = remap[lb]

    n_cls = len(remap)
    classes: List[List[Any]] = [[] for _ in range(n_cls)]
    for i, cid in enumerate(canon):
        classes[cid].append(states[i])

    # Verify exact transition closure across every class!
    closure_violations = 0
    for cid, members in enumerate(classes):
        ref_s = members[0]
        for m in members[1:]:
            for a in actions:
                ns_ref, o_ref = world.step_fn(ref_s, a)
                ns_m, o_m = world.step_fn(m, a)
                if o_ref != o_m or canon[idx_of[ns_ref]] != canon[idx_of[ns_m]]:
                    closure_violations += 1

    bits_bound = 0 if n_cls <= 1 else int(math.ceil(math.log2(n_cls)))
    return {
        "method": "moore_partition_refinement",
        "reachable_count": len(states),
        "class_count": n_cls,
        "min_state_bits_bound": bits_bound,
        "refinement_iters": iterations,
        "closure_violations": closure_violations,
        "state_to_class": {repr(states[i]): canon[i] for i in range(len(states))},
        "classes": [[repr(s) for s in cl] for cl in classes],
        "equiv_pairs": sorted((i, j) for i in range(len(states)) for j in range(i + 1, len(states)) if canon[i] == canon[j]),
    }


def pairwise_distinguishing_bfs(
    world: FiniteMealyWorld,
    allowed_actions: Sequence[str],
    state_space: Optional[Sequence[Any]] = None,
) -> Dict[str, Any]:
    """Method 2 (Independent): Exhaustive pairwise distinguishing-sequence BFS from (s1, s2)."""
    states = tuple(state_space) if state_space is not None else world.reachable_states(allowed_actions)
    actions = tuple(allowed_actions)
    n = len(states)
    idx_of = {s: i for i, s in enumerate(states)}

    witnesses: Dict[str, Tuple[str, ...]] = {}
    equiv_pairs: List[Tuple[int, int]] = []

    for i in range(n):
        for j in range(i + 1, n):
            q: deque = deque([(i, j, ())])
            visited_pairs: Set[Tuple[int, int]] = {(i, j)}
            found: Optional[Tuple[str, ...]] = None
            while q:
                a_i, b_i, path = q.popleft()
                si, sj = states[a_i], states[b_i]
                for act in actions:
                    ns_i, o_i = world.step_fn(si, act)
                    ns_j, o_j = world.step_fn(sj, act)
                    if o_i != o_j:
                        found = path + (act,)
                        break
                    ni, nj = idx_of[ns_i], idx_of[ns_j]
                    if ni != nj:
                        pair = (ni, nj) if ni < nj else (nj, ni)
                        if pair not in visited_pairs:
                            visited_pairs.add(pair)
                            q.append((ni, nj, path + (act,)))
                if found is not None:
                    break
            if found is not None:
                witnesses[f"{repr(states[i])} vs {repr(states[j])}"] = found
            else:
                equiv_pairs.append((i, j))

    # Build classes via union-find over indistinguishable pairs
    parent = list(range(n))

    def find(x: int) -> int:
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    for u, v in equiv_pairs:
        ru, rv = find(u), find(v)
        if ru != rv:
            if ru < rv:
                parent[rv] = ru
            else:
                parent[ru] = rv

    remap: Dict[int, int] = {}
    classes: List[List[str]] = []
    for i in range(n):
        r = find(i)
        if r not in remap:
            remap[r] = len(classes)
            classes.append([])
        classes[remap[r]].append(repr(states[i]))

    return {
        "method": "pairwise_distinguishing_bfs",
        "reachable_count": n,
        "class_count": len(classes),
        "min_state_bits_bound": 0 if len(classes) <= 1 else int(math.ceil(math.log2(len(classes)))),
        "distinct_pairs_count": len(witnesses),
        "witnesses": witnesses,
        "equiv_pairs": sorted(equiv_pairs),
        "classes": classes,
    }


def _rollout_outputs(world: FiniteMealyWorld, state: Any, seq: Sequence[str]) -> Tuple[Any, ...]:
    cur = state
    outs: List[Any] = []
    for act in seq:
        cur, out = world.step_fn(cur, act)
        outs.append(out)
    return tuple(outs)


def verify_dual_exact_agreement(
    world: FiniteMealyWorld,
    allowed_actions: Sequence[str],
    state_space: Optional[Sequence[Any]] = None,
) -> Dict[str, Any]:
    """Run BOTH independent exact analyzers and cross-validate witnesses & partitions."""
    states = tuple(state_space) if state_space is not None else world.reachable_states(allowed_actions)
    m1 = moore_partition_refinement(world, allowed_actions, states)
    m2 = pairwise_distinguishing_bfs(world, allowed_actions, states)

    # Validate every claimed witness by direct rollout execution
    witness_failures = 0
    for i in range(len(states)):
        for j in range(i + 1, len(states)):
            key = f"{repr(states[i])} vs {repr(states[j])}"
            if key in m2["witnesses"]:
                w = m2["witnesses"][key]
                if _rollout_outputs(world, states[i], w) == _rollout_outputs(world, states[j], w):
                    witness_failures += 1

    agreement = (
        m1["class_count"] == m2["class_count"]
        and m1["equiv_pairs"] == m2["equiv_pairs"]
        and m1["classes"] == m2["classes"]
        and m1["closure_violations"] == 0
        and witness_failures == 0
    )
    if not agreement:
        raise AssertionError(f"Dual analyzer mismatch on {world.name} ({allowed_actions})")
    return {
        "world": world.name,
        "actions": list(allowed_actions),
        "reachable_states": len(states),
        "class_count": m1["class_count"],
        "min_state_bits_bound": m1["min_state_bits_bound"],
        "closure_violations": m1["closure_violations"],
        "witness_failures": witness_failures,
        "dual_agreement_exact": agreement,
        "distinct_pairs_witnessed": m2["distinct_pairs_count"],
        "classes": m1["classes"],
        "sample_witnesses": dict(list(m2["witnesses"].items())[:24]),
        "all_witnesses": m2["witnesses"],
    }
