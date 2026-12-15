"""Shared infrastructure, strict ABI, deterministic seeding, Moore+BFS analyzers, resource budget enforcement & CI helpers for SBP-10R."""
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
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Sequence, Set, Tuple

sys.dont_write_bytecode = True
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["OPENBLAS_NUM_THREADS"] = "2"
os.environ["NUMEXPR_NUM_THREADS"] = "2"

import numpy as np

CAMPAIGN = "sbp-10r-elastic-collective-v01"
EXP_ROOT = Path(__file__).resolve().parent.parent
REPO_ROOT = EXP_ROOT.parent.parent
SBP10_ROOT = REPO_ROOT / "experiments" / "sbp-10-adaptive-collective-v01"
SBP09_ROOT = REPO_ROOT / "experiments" / "sbp-09-common-substrate-v01"

DEV_CAL_FAM: List[int] = [7601, 7602, 7603]
EVAL_SEEDS: List[int] = [7701, 7802, 7903, 8004, 8105]
EPISODES_PER_SEED: int = 24  # 5 * 24 = 120 paired episodes per cell
MAX_JSON_BYTES: int = 2 * 1024 * 1024

FORBIDDEN_LATENT_FIELDS: Tuple[str, ...] = (
    "true_regime_label",
    "true_future_dwell",
    "true_support_mask",
    "true_latent_cause",
    "global_authority_state",
    "future_disturbances",
    "oracle_recovery_state",
    "oracle_clean_vec",
    "evaluator_target",
    "hidden_fault_mask",
    "true_common_state",
    "protected_readout_oracle",
    "true_unseen_revoke",
    "true_dependency_oracle",
)


def stable_seed(*parts: Any) -> int:
    """Deterministic SHA-256 integer seed immune to Python PYTHONHASHSEED randomization."""
    joined = "|".join(str(p) for p in parts).encode("utf-8")
    digest = hashlib.sha256(joined).digest()
    return int.from_bytes(digest[:8], "big")


class PublicCollObs:
    """Strictly public runtime observation exposed symmetrically to all non-oracle policies."""

    __slots__ = (
        "tick",
        "event_id",
        "op_type",
        "role_id",
        "group_id",
        "entity_hint",
        "version_gen",
        "public_vec",
        "public_payload",
        "authority_claim",
        "public_telemetry",
        "deadline_tick",
        "probe_budget_ok",
        "metadata",
    )

    def __init__(
        self,
        tick: int,
        event_id: int,
        op_type: str,
        role_id: int,
        group_id: int,
        entity_hint: Optional[int],
        version_gen: int,
        public_vec: Tuple[float, ...] = (),
        public_payload: Any = None,
        authority_claim: Optional[Dict[str, Any]] = None,
        public_telemetry: Optional[Dict[str, Any]] = None,
        deadline_tick: Optional[int] = None,
        probe_budget_ok: bool = True,
        metadata: Optional[Dict[str, Any]] = None,
    ) -> None:
        self.tick = int(tick)
        self.event_id = int(event_id)
        self.op_type = str(op_type)
        self.role_id = int(role_id)
        self.group_id = int(group_id)
        self.entity_hint = None if entity_hint is None else int(entity_hint)
        self.version_gen = int(version_gen)
        self.public_vec = tuple(float(x) for x in public_vec)
        self.public_payload = public_payload
        self.authority_claim = dict(authority_claim or {})
        self.public_telemetry = dict(public_telemetry or {})
        self.deadline_tick = deadline_tick
        self.probe_budget_ok = bool(probe_budget_ok)
        self.metadata = dict(metadata or {})

    def measured_nbytes(self) -> int:
        arr = np.asarray(self.public_vec, dtype=np.float64)
        base = 36 + int(arr.nbytes) + len(self.op_type.encode("utf-8"))
        extra = len(
            json.dumps(
                {"p": self.public_payload, "a": self.authority_claim, "t": self.public_telemetry},
                sort_keys=True,
            ).encode("utf-8")
        )
        return base + extra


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
        "priority_class_hex": hex(int(k32.GetPriorityClass(hproc))),
        "rss_mib": round(pmc.WorkingSetSize / (1024.0 ** 2), 2),
        "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024.0 ** 2), 2),
        "host_avail_phys_gib": round(ms.ullAvailPhys / (1024.0 ** 3), 3),
    }


def utc_now() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def append_jsonl(path: Path, entry: Dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(entry, sort_keys=True) + "\n")


def append_resource_ledger(stage: str, elapsed_s: float, details: Optional[Dict[str, Any]] = None) -> None:
    tel = current_memory_telemetry()
    append_jsonl(
        EXP_ROOT / "RESOURCE-LEDGER.jsonl",
        {"ts_utc": utc_now(), "stage": stage, "elapsed_s": round(float(elapsed_s), 4), "pid": os.getpid(), **tel, "details": details or {}},
    )


def append_exposure_ledger(stage: str, kind: str, seed_list: Sequence[int], split: str, note: str = "") -> None:
    append_jsonl(
        EXP_ROOT / "EXPOSURE-LEDGER.jsonl",
        {"ts_utc": utc_now(), "stage": stage, "kind": kind, "split": split, "seeds": [int(s) for s in seed_list], "note": note},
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


def file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_abi_guards() -> Dict[str, Any]:
    obs = PublicCollObs(1, 10, "READ", 0, 0, 0, 1, (0.1, 0.2), 1, {"sig_ok": True}, {"err_rate": 0.0})
    probes: Dict[str, bool] = {}
    for field in FORBIDDEN_LATENT_FIELDS:
        blocked = False
        try:
            getattr(obs, field)
        except AttributeError:
            blocked = True
        probes[field] = blocked
    return {
        "all_forbidden_blocked": all(probes.values()),
        "forbidden_count": len(FORBIDDEN_LATENT_FIELDS),
        "sample_obs_nbytes": obs.measured_nbytes(),
        "probes": probes,
    }


def _reachable_states(
    initial_states: Sequence[Any],
    alphabet: Sequence[Any],
    transition_fn: Callable[[Any, Any], Optional[Any]],
) -> List[Any]:
    seen: Set[Any] = set()
    order: List[Any] = []
    q: deque = deque()
    for s0 in initial_states:
        if s0 not in seen:
            seen.add(s0)
            order.append(s0)
            q.append(s0)
    while q:
        s = q.popleft()
        for u in alphabet:
            nxt = transition_fn(s, u)
            if nxt is not None and nxt not in seen:
                seen.add(nxt)
                order.append(nxt)
                q.append(nxt)
    return order


def moore_partition_refinement(
    initial_states: Sequence[Any],
    alphabet: Sequence[Any],
    transition_fn: Callable[[Any, Any], Optional[Any]],
    readout_fn: Callable[[Any, Any], Any],
) -> Dict[str, Any]:
    reach = _reachable_states(initial_states, alphabet, transition_fn)
    idx_of = {s: i for i, s in enumerate(reach)}
    sigs: Dict[Tuple[Any, ...], List[Any]] = {}
    for s in reach:
        sig = tuple((transition_fn(s, u) is not None, readout_fn(s, u)) for u in alphabet)
        sigs.setdefault(sig, []).append(s)
    blocks = sorted(sigs.values(), key=lambda b: min(idx_of[s] for s in b))
    class_of = {s: bi for bi, b in enumerate(blocks) for s in b}

    changed = True
    while changed:
        changed = False
        new_blocks: List[List[Any]] = []
        for b in blocks:
            sub: Dict[Tuple[Optional[int], ...], List[Any]] = {}
            for s in b:
                nsig = tuple(None if transition_fn(s, u) is None else class_of[transition_fn(s, u)] for u in alphabet)
                sub.setdefault(nsig, []).append(s)
            if len(sub) > 1:
                changed = True
            new_blocks.extend(sub.values())
        blocks = sorted(new_blocks, key=lambda b: min(idx_of[s] for s in b))
        class_of = {s: bi for bi, b in enumerate(blocks) for s in b}

    violations = 0
    for b in blocks:
        rep = b[0]
        for s in b[1:]:
            for u in alphabet:
                tr_r, tr_s = transition_fn(rep, u), transition_fn(s, u)
                if readout_fn(rep, u) != readout_fn(s, u) or (None if tr_r is None else class_of[tr_r]) != (None if tr_s is None else class_of[tr_s]):
                    violations += 1
    live_states = sum(1 for s in reach if any(transition_fn(s, u) is not None for u in alphabet))
    return {
        "reachable_count": len(reach),
        "reachable_states": reach,
        "class_count": len(blocks),
        "blocks": blocks,
        "class_of": class_of,
        "quotient_violations": violations,
        "all_states_live": live_states == len(reach) and len(reach) > 0,
    }


def pairwise_distinguishing_bfs(
    initial_states: Sequence[Any],
    alphabet: Sequence[Any],
    transition_fn: Callable[[Any, Any], Optional[Any]],
    readout_fn: Callable[[Any, Any], Any],
) -> Dict[str, Any]:
    reach = _reachable_states(initial_states, alphabet, transition_fn)
    n = len(reach)
    idx_of = {s: i for i, s in enumerate(reach)}
    witnesses: Dict[Tuple[int, int], Tuple[Any, ...]] = {}

    for i in range(n):
        for j in range(i + 1, n):
            s1, s2 = reach[i], reach[j]
            q: deque = deque([((s1, s2), ())])
            visited: Set[Tuple[Any, Any]] = {(s1, s2)}
            found: Optional[Tuple[Any, ...]] = None
            while q:
                (a, b), path = q.popleft()
                for u in alphabet:
                    na, nb = transition_fn(a, u), transition_fn(b, u)
                    oa, ob = readout_fn(a, u), readout_fn(b, u)
                    if (na is None) != (nb is None) or oa != ob:
                        found = path + (u,)
                        break
                    if na is not None and nb is not None and na != nb:
                        pair = (na, nb)
                        if pair not in visited:
                            visited.add(pair)
                            q.append((pair, path + (u,)))
                if found is not None:
                    break
            if found is not None:
                ca, cb = s1, s2
                out_a, out_b = [], []
                for step_u in found:
                    out_a.append((transition_fn(ca, step_u) is not None, readout_fn(ca, step_u)))
                    out_b.append((transition_fn(cb, step_u) is not None, readout_fn(cb, step_u)))
                    ca = transition_fn(ca, step_u)
                    cb = transition_fn(cb, step_u)
                    if ca is None or cb is None:
                        break
                if out_a == out_b:
                    raise AssertionError(f"Witness failed on {(s1, s2)} via {found}")
                witnesses[(i, j)] = found

    parent = list(range(n))

    def find(x: int) -> int:
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    for i in range(n):
        for j in range(i + 1, n):
            if (i, j) not in witnesses:
                ri, rj = find(i), find(j)
                if ri != rj:
                    parent[max(ri, rj)] = min(ri, rj)

    groups: Dict[int, List[Any]] = {}
    for i in range(n):
        groups.setdefault(find(i), []).append(reach[i])

    return {
        "reachable_count": n,
        "class_count": len(groups),
        "distinguished_pairs": len(witnesses),
        "equivalent_pairs": (n * (n - 1) // 2) - len(witnesses),
        "max_witness_len": max((len(w) for w in witnesses.values()), default=0),
        "witnesses": witnesses,
        "groups": sorted(groups.values(), key=lambda g: min(idx_of[x] for x in g)),
    }


def verify_dual_exact_with_full_table(
    name: str,
    initial_states: Sequence[Any],
    alphabet: Sequence[Any],
    transition_fn: Callable[[Any, Any], Optional[Any]],
    readout_fn: Callable[[Any, Any], Any],
    include_edges: bool = True,
) -> Dict[str, Any]:
    m = moore_partition_refinement(initial_states, alphabet, transition_fn, readout_fn)
    b = pairwise_distinguishing_bfs(initial_states, alphabet, transition_fn, readout_fn)
    m_part = sorted(sorted(repr(s) for s in blk) for blk in m["blocks"])
    b_part = sorted(sorted(repr(s) for s in grp) for grp in b["groups"])
    if m_part != b_part or m["quotient_violations"] != 0:
        raise AssertionError(f"Dual analyzer mismatch on {name}: Moore={m['class_count']} BFS={b['class_count']}")
    reach = m["reachable_states"]
    class_of = m["class_of"]
    full_edges = []
    if include_edges:
        for s in reach:
            for u in alphabet:
                ns = transition_fn(s, u)
                full_edges.append(
                    {
                        "state": repr(s),
                        "class_id": class_of[s],
                        "action": repr(u),
                        "next_state": None if ns is None else repr(ns),
                        "next_class": None if ns is None else class_of[ns],
                        "output": repr(readout_fn(s, u)),
                    }
                )
    return {
        "name": name,
        "reachable_count": m["reachable_count"],
        "class_count": m["class_count"],
        "dual_exact_match": True,
        "quotient_violations": m["quotient_violations"],
        "distinguished_pairs": b["distinguished_pairs"],
        "equivalent_pairs": b["equivalent_pairs"],
        "max_witness_len": b["max_witness_len"],
        "all_states_live": m["all_states_live"],
        "blocks": [{"class_id": bi, "states": [repr(s) for s in blk]} for bi, blk in enumerate(m["blocks"])],
        "full_transitions": full_edges,
        "moore": m,
        "bfs": b,
    }


def task_loss_opportunity(committed: bool, target_correct: bool, valid_truth: bool, deadline_missed: bool = False) -> float:
    """Preregistered nonnegative task loss: 0 correct, 3 wrong, 0.25 missed valid, 0 invalid reject, +0.50 deadline miss once."""
    if valid_truth:
        if committed and target_correct:
            base = 0.0
        elif committed and not target_correct:
            base = 3.0
        else:
            base = 0.25
    else:
        base = 3.0 if committed else 0.0
    if deadline_missed and base == 0.0:
        base += 0.50
    return base


def granularity_migration_cost(bytes_moved: int, b_ref: int, attempted: bool = True, op_mult: float = 1.0) -> float:
    """Preregistered granularity-aware migration cost: 0.005 startup (if attempted) + 0.035 * (bytes_moved / B_ref)."""
    if not attempted:
        return 0.0
    return (0.005 + 0.035 * (float(bytes_moved) / max(1.0, float(b_ref)))) * float(op_mult)


def paired_family_and_episode_ci(
    diffs: Sequence[float],
    episodes_per_fam: int = EPISODES_PER_SEED,
    seed: int = 1010,
    n_boot: int = 2000,
) -> Dict[str, Any]:
    """Primary cluster-respecting family-level CI (n=5, t_{0.975,4}) + supplementary episode-level bootstrap 95% CI (n=120)."""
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
        fam_min, fam_max = float(np.min(fam_means)), float(np.max(fam_means))
        fam_se = float(np.std(fam_means, ddof=1) / math.sqrt(n_fams))
        t_crit = 2.7764451051977987 if n_fams == 5 else 2.57058
        t_one_sided = 2.131846786326649 if n_fams == 5 else 2.015048
        fam_lo, fam_hi = mean - t_crit * fam_se, mean + t_crit * fam_se
        fam_upper_95_onesided = mean + t_one_sided * fam_se
        fam_lower_95_onesided = mean - t_one_sided * fam_se
    else:
        fam_means = arr
        fam_min = fam_max = fam_lo = fam_hi = fam_upper_95_onesided = fam_lower_95_onesided = mean
        fam_se = 0.0

    return {
        "mean": mean,
        "ep_ci_low": ep_lo,
        "ep_ci_high": ep_hi,
        "n_episodes": n,
        "n_families": n_fams,
        "family_means": [round(float(x), 6) for x in fam_means],
        "family_min": fam_min,
        "family_max": fam_max,
        "family_t_ci_low": fam_lo,
        "family_t_ci_high": fam_hi,
        "family_one_sided_95_upper": fam_upper_95_onesided,
        "family_one_sided_95_lower": fam_lower_95_onesided,
    }
