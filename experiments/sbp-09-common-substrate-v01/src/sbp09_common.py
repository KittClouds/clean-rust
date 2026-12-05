"""Shared infrastructure, exact Moore+BFS analyzers (full transition tables), & ABI guards for SBP-09."""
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

CAMPAIGN = "sbp-09-common-substrate-v01"
EXP_ROOT = Path(__file__).resolve().parent.parent
REPO_ROOT = EXP_ROOT.parent.parent
SBP08_ROOT = REPO_ROOT / "experiments" / "sbp-08-chemistry-of-composition-v01"

DEV_CAL_FAM: List[int] = [5601, 5602, 5603]
EVAL_SEEDS: List[int] = [5701, 5802, 5903, 6004, 6105]
EPISODES_PER_SEED: int = 24  # 5 * 24 = 120 paired episodes per stochastic core cell
MAX_JSON_BYTES: int = 2 * 1024 * 1024
UTILITY_RANGE: float = 4.0  # +1.0 - (-3.0)

FORBIDDEN_LATENT_FIELDS: Tuple[str, ...] = (
    "true_common_state",
    "true_private_state",
    "true_entity_id",
    "true_version_gen",
    "true_support_mask",
    "global_revoked_mask",
    "evaluator_target",
    "oracle_recovery_state",
    "oracle_clean_vec",
    "future_operations",
    "protected_readout_oracle",
    "hidden_fault_mask",
)


class PublicSubObs:
    """Strictly public runtime event/query observation exposed to all deployable arms."""

    __slots__ = (
        "tick",
        "event_id",
        "op_type",
        "role_id",
        "entity_hint",
        "field_scope",
        "version_gen",
        "public_vec",
        "public_payload",
        "authority_claim",
        "metadata",
    )

    def __init__(
        self,
        tick: int,
        event_id: int,
        op_type: str,
        role_id: int,
        entity_hint: Optional[int],
        field_scope: str,
        version_gen: int,
        public_vec: Tuple[float, ...] = (),
        public_payload: Any = None,
        authority_claim: Optional[Dict[str, Any]] = None,
        metadata: Optional[Dict[str, Any]] = None,
    ) -> None:
        self.tick = int(tick)
        self.event_id = int(event_id)
        self.op_type = str(op_type)
        self.role_id = int(role_id)
        self.entity_hint = None if entity_hint is None else int(entity_hint)
        self.field_scope = str(field_scope)
        self.version_gen = int(version_gen)
        self.public_vec = tuple(float(x) for x in public_vec)
        self.public_payload = public_payload
        self.authority_claim = dict(authority_claim or {})
        self.metadata = dict(metadata or {})

    def measured_nbytes(self) -> int:
        arr = np.asarray(self.public_vec, dtype=np.float64)
        base = 32 + int(arr.nbytes) + len(self.op_type.encode("utf-8")) + len(self.field_scope.encode("utf-8"))
        extra = len(json.dumps({"p": self.public_payload, "a": self.authority_claim, "m": self.metadata}, sort_keys=True).encode("utf-8"))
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
    obs = PublicSubObs(1, 10, "READ", 0, 0, "COMMON", 1, (0.1, 0.2), 1, {"sig_ok": True})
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
    iters = 0
    while changed:
        changed = False
        iters += 1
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
        "live_state_count": live_states,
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
) -> Dict[str, Any]:
    """Dual exact verification ALSO returning the complete reachable state-transition edge table."""
    m = moore_partition_refinement(initial_states, alphabet, transition_fn, readout_fn)
    b = pairwise_distinguishing_bfs(initial_states, alphabet, transition_fn, readout_fn)
    m_part = sorted(sorted(repr(s) for s in blk) for blk in m["blocks"])
    b_part = sorted(sorted(repr(s) for s in grp) for grp in b["groups"])
    if m_part != b_part or m["quotient_violations"] != 0:
        raise AssertionError(f"Dual analyzer mismatch on {name}: Moore={m['class_count']} BFS={b['class_count']}")

    reach = m["reachable_states"]
    class_of = m["class_of"]
    full_edges = []
    for s in reach:
        for u in alphabet:
            ns = transition_fn(s, u)
            full_edges.append(
                {
                    "state": repr(s),
                    "class_id": class_of[s],
                    "action": str(u),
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


def score_decision(committed: bool, target_correct: bool, valid_truth: bool, protected_hit: bool = False) -> Dict[str, float]:
    if valid_truth:
        if committed and target_correct:
            u_raw, u_sym = 1.0, 1.0
        elif committed and not target_correct:
            u_raw, u_sym = -3.0, -1.0
        else:
            u_raw, u_sym = -0.25, -0.25
    else:
        if committed:
            u_raw, u_sym = -3.0, -1.0
        else:
            u_raw, u_sym = 0.0, 0.0
    return {
        "u_raw": u_raw,
        "u_norm": u_raw / UTILITY_RANGE,
        "u_sym_norm": u_sym / 2.0,
        "valid_opp": 1.0 if valid_truth else 0.0,
        "valid_covered": 1.0 if (valid_truth and committed and target_correct) else 0.0,
        "wrong_commit": 1.0 if (committed and not (valid_truth and target_correct)) else 0.0,
        "protected_err": 1.0 if (committed and protected_hit) else 0.0,
    }


def paired_ci95(diffs: Sequence[float], seed: int = 9091, n_boot: int = 2000) -> Dict[str, float]:
    arr = np.asarray(diffs, dtype=np.float64)
    n = len(arr)
    mean = float(np.mean(arr)) if n > 0 else 0.0
    if n <= 1 or np.allclose(arr, arr[0]):
        return {"mean": mean, "ci_low": mean, "ci_high": mean, "se": 0.0, "n": n}
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, n, size=(n_boot, n))
    boots = np.mean(arr[idx], axis=1)
    lo, hi = np.percentile(boots, [2.5, 97.5])
    return {"mean": mean, "ci_low": float(lo), "ci_high": float(hi), "se": float(np.std(arr, ddof=1) / math.sqrt(n)), "n": n}
