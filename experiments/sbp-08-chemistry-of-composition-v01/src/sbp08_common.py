"""Shared infrastructure, dual exact analyzers, strict public ABI & resource accounting for SBP-08."""
from __future__ import annotations

import ctypes
import hashlib
import itertools
import json
import math
import os
import sys
import time
from collections import deque
from ctypes import wintypes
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

CAMPAIGN = "sbp-08-chemistry-of-composition-v01"
EXP_ROOT = Path(__file__).resolve().parent.parent
REPO_ROOT = EXP_ROOT.parent.parent
DATA_DIR = EXP_ROOT / "data"

DEV_CAL_FAM: List[int] = [4601, 4602, 4603]
EVAL_SEEDS: List[int] = [4701, 4802, 4903, 5004, 5105]
EPISODES_PER_SEED: int = 24  # 5 * 24 = 120 paired episodes per stochastic regime
MAX_JSON_BYTES: int = 2 * 1024 * 1024
UTILITY_RANGE: float = 4.0  # +1.0 - (-3.0)

FORBIDDEN_LATENT_FIELDS: Tuple[str, ...] = (
    "true_entity_id",
    "true_version_gen",
    "true_authority_state",
    "hidden_feasibility",
    "global_stale_mask",
    "future_operations",
    "evaluator_target",
    "oracle_route",
    "hidden_state_full",
    "latent_side_bit",
    "blind_key",
    "protected_label",
)


class PublicCompObs:
    """Strictly public runtime observation exposed to deployable agents."""

    __slots__ = (
        "tick",
        "event_id",
        "entity_hint",
        "noisy_vec",
        "role_obs",
        "version_gen",
        "op_type",
        "authority_claim",
        "feasibility_obs",
        "history_anchor_hint",
        "headers",
        "metadata",
    )

    def __init__(
        self,
        tick: int,
        event_id: int,
        entity_hint: Optional[int],
        noisy_vec: Tuple[float, ...],
        role_obs: str,
        version_gen: int,
        op_type: str = "PROPOSE",
        authority_claim: Optional[Dict[str, Any]] = None,
        feasibility_obs: Optional[Dict[str, Any]] = None,
        history_anchor_hint: Optional[Tuple[int, int]] = None,
        headers: Optional[Dict[str, Any]] = None,
        metadata: Optional[Dict[str, Any]] = None,
    ) -> None:
        self.tick = int(tick)
        self.event_id = int(event_id)
        self.entity_hint = None if entity_hint is None else int(entity_hint)
        self.noisy_vec = tuple(float(x) for x in noisy_vec)
        self.role_obs = str(role_obs)
        self.version_gen = int(version_gen)
        self.op_type = str(op_type)
        self.authority_claim = dict(authority_claim or {})
        self.feasibility_obs = dict(feasibility_obs or {})
        self.history_anchor_hint = history_anchor_hint
        self.headers = dict(headers or {})
        self.metadata = dict(metadata or {})

    def measured_nbytes(self) -> int:
        arr = np.asarray(self.noisy_vec, dtype=np.float64)
        base = 8 * 4 + int(arr.nbytes) + len(self.role_obs.encode("utf-8")) + len(self.op_type.encode("utf-8"))
        hdr_b = len(json.dumps(self.authority_claim, sort_keys=True).encode("utf-8"))
        feas_b = len(json.dumps(self.feasibility_obs, sort_keys=True).encode("utf-8"))
        return base + hdr_b + feas_b


class PublicCompMsg:
    """Typed message passed between cooperative responsibilities with measured byte size."""

    __slots__ = ("src_role", "dst_role", "msg_kind", "entity_id", "version_gen", "status", "payload_vec", "flags", "headers")

    def __init__(
        self,
        src_role: str,
        dst_role: str,
        msg_kind: str,
        entity_id: Optional[int],
        version_gen: int,
        status: str,
        payload_vec: Tuple[float, ...] = (),
        flags: Optional[Dict[str, Any]] = None,
        headers: Optional[Dict[str, Any]] = None,
    ) -> None:
        self.src_role = str(src_role)
        self.dst_role = str(dst_role)
        self.msg_kind = str(msg_kind)
        self.entity_id = None if entity_id is None else int(entity_id)
        self.version_gen = int(version_gen)
        self.status = str(status)
        self.payload_vec = tuple(float(x) for x in payload_vec)
        self.flags = dict(flags or {})
        self.headers = dict(headers or {})

    def measured_nbytes(self) -> int:
        vec_bytes = int(np.asarray(self.payload_vec, dtype=np.float32).nbytes) if self.payload_vec else 0
        # 4B entity_id + 4B version_gen + 2B kind/status enum + flags/headers packed JSON
        hdr_b = len(json.dumps(self.flags, sort_keys=True).encode("utf-8")) + len(json.dumps(self.headers, sort_keys=True).encode("utf-8"))
        return 10 + vec_bytes + hdr_b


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
        {
            "ts_utc": utc_now(),
            "stage": stage,
            "elapsed_s": round(float(elapsed_s), 4),
            "pid": os.getpid(),
            **tel,
            "details": details or {},
        },
    )


def append_exposure_ledger(stage: str, kind: str, seed_list: Sequence[int], split: str, note: str = "") -> None:
    append_jsonl(
        EXP_ROOT / "EXPOSURE-LEDGER.jsonl",
        {
            "ts_utc": utc_now(),
            "stage": stage,
            "kind": kind,
            "split": split,
            "seeds": [int(s) for s in seed_list],
            "note": note,
        },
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
    obs = PublicCompObs(
        tick=1,
        event_id=10,
        entity_hint=0,
        noisy_vec=(0.1, -0.2, 0.3, 0.4),
        role_obs="PROPOSER",
        version_gen=1,
        op_type="PROPOSE",
        authority_claim={"sig_ok": True},
        feasibility_obs={"norm": 0.25},
    )
    msg = PublicCompMsg(
        src_role="ID_RES",
        dst_role="AUTH_REV",
        msg_kind="PROPOSAL",
        entity_id=0,
        version_gen=1,
        status="RESOLVED",
        payload_vec=(0.1, -0.2),
    )
    probes: Dict[str, bool] = {}
    for field in FORBIDDEN_LATENT_FIELDS:
        blocked_obs = False
        blocked_msg = False
        try:
            getattr(obs, field)
        except AttributeError:
            blocked_obs = True
        try:
            getattr(msg, field)
        except AttributeError:
            blocked_msg = True
        probes[field] = blocked_obs and blocked_msg
    return {
        "all_forbidden_blocked": all(probes.values()),
        "forbidden_count": len(FORBIDDEN_LATENT_FIELDS),
        "obs_nbytes": obs.measured_nbytes(),
        "msg_nbytes": msg.measured_nbytes(),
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
    """Exact analyzer #1: Moore partition refinement on reachable Mealy machine states."""
    reach = _reachable_states(initial_states, alphabet, transition_fn)
    reach_set = set(reach)
    idx_of = {s: i for i, s in enumerate(reach)}
    # Initial partition by one-step observable readout signature across all u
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
                nsig = tuple(
                    None if transition_fn(s, u) is None else class_of[transition_fn(s, u)]
                    for u in alphabet
                )
                sub.setdefault(nsig, []).append(s)
            if len(sub) > 1:
                changed = True
            for g in sub.values():
                new_blocks.append(g)
        blocks = sorted(new_blocks, key=lambda b: min(idx_of[s] for s in b))
        class_of = {s: bi for bi, b in enumerate(blocks) for s in b}

    # Verify deterministic quotient closure directly
    violations: List[Dict[str, Any]] = []
    for bi, b in enumerate(blocks):
        rep = b[0]
        for s in b[1:]:
            for u in alphabet:
                o_r, o_s = readout_fn(rep, u), readout_fn(s, u)
                t_r, t_s = transition_fn(rep, u), transition_fn(s, u)
                c_r = None if t_r is None else class_of[t_r]
                c_s = None if t_s is None else class_of[t_s]
                if o_r != o_s or c_r != c_s:
                    violations.append({"block": bi, "rep": str(rep), "state": str(s), "u": str(u)})

    # Liveness: count reachable states with >=1 enabled observable action
    live_states = sum(1 for s in reach if any(transition_fn(s, u) is not None for u in alphabet))
    return {
        "reachable_count": len(reach),
        "reachable_states": reach,
        "class_count": len(blocks),
        "blocks": blocks,
        "class_of": class_of,
        "refinement_iters": iters,
        "quotient_violations": len(violations),
        "live_state_count": live_states,
        "all_states_live": live_states == len(reach) and len(reach) > 0,
        "reach_set_size": len(reach_set),
    }


def pairwise_distinguishing_bfs(
    initial_states: Sequence[Any],
    alphabet: Sequence[Any],
    transition_fn: Callable[[Any, Any], Optional[Any]],
    readout_fn: Callable[[Any, Any], Any],
) -> Dict[str, Any]:
    """Exact analyzer #2: independent pairwise witness-finding BFS over u* suffixes."""
    reach = _reachable_states(initial_states, alphabet, transition_fn)
    n = len(reach)
    idx_of = {s: i for i, s in enumerate(reach)}
    witnesses: Dict[Tuple[int, int], Tuple[Any, ...]] = {}

    # BFS over pairs (i < j) backwards from immediate 1-step distinctions, or forward product BFS per pair.
    # Product BFS on small exact worlds is completely independent of Moore and produces minimal-length witnesses.
    for i in range(n):
        for j in range(i + 1, n):
            s1, s2 = reach[i], reach[j]
            q: deque = deque([((s1, s2), ())])
            visited: Set[Tuple[Any, Any]] = {(s1, s2)}
            found: Optional[Tuple[Any, ...]] = None
            while q:
                (a, b), path = q.popleft()
                for u in alphabet:
                    na = transition_fn(a, u)
                    nb = transition_fn(b, u)
                    oa = readout_fn(a, u)
                    ob = readout_fn(b, u)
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
                # Validate witness by deterministic rollout from (s1, s2)
                ca, cb = s1, s2
                out_a: List[Any] = []
                out_b: List[Any] = []
                for step_u in found:
                    oa = readout_fn(ca, step_u)
                    ob = readout_fn(cb, step_u)
                    na = transition_fn(ca, step_u)
                    nb = transition_fn(cb, step_u)
                    out_a.append((na is not None, oa))
                    out_b.append((nb is not None, ob))
                    if na is None or nb is None:
                        break
                    ca, cb = na, nb
                if out_a == out_b:
                    raise AssertionError(f"Witness rollout failed to distinguish {(s1, s2)} on {found}")
                witnesses[(i, j)] = found

    # Union-Find on indistinguishable pairs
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

    max_len = max((len(w) for w in witnesses.values()), default=0)
    return {
        "reachable_count": n,
        "class_count": len(groups),
        "distinguished_pairs": len(witnesses),
        "equivalent_pairs": (n * (n - 1) // 2) - len(witnesses),
        "max_witness_len": max_len,
        "witnesses": witnesses,
        "groups": sorted(groups.values(), key=lambda g: min(idx_of[x] for x in g)),
    }


def verify_dual_exact_agreement(
    name: str,
    initial_states: Sequence[Any],
    alphabet: Sequence[Any],
    transition_fn: Callable[[Any, Any], Optional[Any]],
    readout_fn: Callable[[Any, Any], Any],
) -> Dict[str, Any]:
    m = moore_partition_refinement(initial_states, alphabet, transition_fn, readout_fn)
    b = pairwise_distinguishing_bfs(initial_states, alphabet, transition_fn, readout_fn)
    m_part = sorted(sorted(repr(s) for s in blk) for blk in m["blocks"])
    b_part = sorted(sorted(repr(s) for s in grp) for grp in b["groups"])
    exact_match = (m_part == b_part) and (m["quotient_violations"] == 0)
    if not exact_match:
        raise AssertionError(f"Dual analyzer mismatch on {name}: Moore={m['class_count']} BFS={b['class_count']}")
    return {
        "name": name,
        "reachable_count": m["reachable_count"],
        "class_count": m["class_count"],
        "moore_class_count": m["class_count"],
        "bfs_class_count": b["class_count"],
        "dual_exact_match": exact_match,
        "quotient_violations": m["quotient_violations"],
        "distinguished_pairs": b["distinguished_pairs"],
        "equivalent_pairs": b["equivalent_pairs"],
        "max_witness_len": b["max_witness_len"],
        "all_states_live": m["all_states_live"],
        "moore": m,
        "bfs": b,
    }


def score_decision(
    committed: bool,
    target_correct: bool,
    valid_truth: bool,
    protected_hit: bool = False,
) -> Dict[str, float]:
    """Preregistered normalized utility (+1 / -3 / -0.25 / 0) plus symmetric sensitivity."""
    if valid_truth:
        if committed and target_correct:
            u_raw = 1.0
            u_sym = 1.0
        elif committed and not target_correct:
            u_raw = -3.0
            u_sym = -1.0
        else:
            u_raw = -0.25
            u_sym = -0.25
    else:
        if committed:
            u_raw = -3.0
            u_sym = -1.0
        else:
            u_raw = 0.0
            u_sym = 0.0
    return {
        "u_raw": u_raw,
        "u_norm": u_raw / UTILITY_RANGE,
        "u_sym_norm": u_sym / 2.0,
        "valid_opp": 1.0 if valid_truth else 0.0,
        "valid_covered": 1.0 if (valid_truth and committed and target_correct) else 0.0,
        "wrong_commit": 1.0 if (committed and not (valid_truth and target_correct)) else 0.0,
        "missed_valid": 1.0 if (valid_truth and not committed) else 0.0,
        "protected_err": 1.0 if (committed and protected_hit) else 0.0,
    }


def paired_ci95(diffs: Sequence[float], seed: int = 8081, n_boot: int = 2000) -> Dict[str, float]:
    arr = np.asarray(diffs, dtype=np.float64)
    n = len(arr)
    mean = float(np.mean(arr)) if n > 0 else 0.0
    if n <= 1 or np.allclose(arr, arr[0]):
        return {"mean": mean, "ci_low": mean, "ci_high": mean, "se": 0.0, "n": n}
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, n, size=(n_boot, n))
    boots = np.mean(arr[idx], axis=1)
    lo, hi = np.percentile(boots, [2.5, 97.5])
    return {
        "mean": mean,
        "ci_low": float(lo),
        "ci_high": float(hi),
        "se": float(np.std(arr, ddof=1) / math.sqrt(n)),
        "n": n,
    }


def compute_prob_chain(records: Sequence[Dict[str, bool]]) -> Dict[str, Any]:
    """Verify exact chain P(I,V,F|H) vs invalid naive marginal product P(I|H)P(V|H)P(F|H)."""
    n = len(records)
    if n == 0:
        return {"n": 0}
    p_i = sum(1 for r in records if r["I"]) / n
    p_v = sum(1 for r in records if r["V"]) / n
    p_f = sum(1 for r in records if r["F"]) / n
    p_joint = sum(1 for r in records if r["I"] and r["V"] and r["F"]) / n
    naive_prod = p_i * p_v * p_f

    # Exact sequential conditional decomposition
    i_true = [r for r in records if r["I"]]
    p_v_given_i = (sum(1 for r in i_true if r["V"]) / len(i_true)) if i_true else 0.0
    iv_true = [r for r in i_true if r["V"]]
    p_f_given_iv = (sum(1 for r in iv_true if r["F"]) / len(iv_true)) if iv_true else 0.0
    exact_chain = p_i * p_v_given_i * p_f_given_iv
    return {
        "n": n,
        "P_I": p_i,
        "P_V": p_v,
        "P_F": p_f,
        "P_V_given_I": p_v_given_i,
        "P_F_given_IV": p_f_given_iv,
        "P_IVF_exact": p_joint,
        "P_IVF_chain": exact_chain,
        "chain_abs_err": abs(p_joint - exact_chain),
        "naive_marginal_product": naive_prod,
        "naive_bias": naive_prod - p_joint,
    }
