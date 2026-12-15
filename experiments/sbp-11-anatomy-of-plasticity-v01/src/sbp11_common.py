"""Shared infrastructure for FIREFLY XIII / SBP-11: deterministic SHA-256 JSON seeds, strict ABI, AllocationLedger, Moore+BFS, and df=4 cluster inference."""
from __future__ import annotations

import ctypes
import hashlib
import json
import math
import os
import sys
import threading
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

CAMPAIGN = "sbp-11-anatomy-of-plasticity-v01"
EXP_ROOT = Path(__file__).resolve().parent.parent
REPO_ROOT = EXP_ROOT.parent.parent

DEV_SEEDS: List[int] = [1101, 1202, 1303]
DEV_EPISODES_PER_SEED: int = 8  # 3 * 8 = 24
EVAL_FAMILIES: List[Tuple[str, int]] = [("F1", 17101), ("F2", 18202), ("F3", 19303), ("F4", 20404), ("F5", 21505)]
EVAL_EPISODES_PER_FAM: int = 24  # 5 * 24 = 120

PERSIST_CAP_BYTES: int = 16384
PEAK_CAP_BYTES: int = 32768
MAX_JSON_BYTES: int = 2 * 1024 * 1024
CUMULATIVE_LIMIT_S: float = 120.0 * 60.0
CAMPAIGN_START_MONOTONIC: float = time.perf_counter()

# Student-t critical values for df = 4 (5 independent families)
T_CRIT_TWO_SIDED_DF4: float = 2.776445
T_CRIT_ONE_SIDED_DF4: float = 2.131847

FORBIDDEN_LATENT_FIELDS: Tuple[str, ...] = (
    "true_w",
    "true_target_func",
    "true_regime",
    "true_old_w",
    "true_new_w",
    "oracle_direction",
    "oracle_update_delta",
    "clean_unflagged_label",
    "future_support",
    "query_label",
    "evaluator_errors",
    "hidden_twin_index",
    "true_order_flag",
    "true_covariance",
)


def sha256_seed(split: str, family: str, seed: int, episode: int, world: str, stream: str) -> int:
    """Deterministic seed from first 8 big-endian bytes of SHA-256 over canonical compact JSON [campaign, split, family, seed, episode, world, stream]."""
    payload = json.dumps([CAMPAIGN, str(split), str(family), int(seed), int(episode), str(world), str(stream)], separators=(",", ":"), ensure_ascii=True).encode("utf-8")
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
        return 48 + len(self.x_vec) * 8 + len(self.op_type.encode("utf-8")) + len(extra)


class AllocationLedger:
    """Exact byte-level resource tracker distinguishing numeric array payloads and container object overhead."""

    def __init__(self, persist_cap: int = PERSIST_CAP_BYTES, peak_cap: int = PEAK_CAP_BYTES) -> None:
        self.persist_cap = int(persist_cap)
        self.peak_cap = int(peak_cap)
        self.persist_items: Dict[str, int] = {}
        self.temp_items: Dict[str, int] = {}
        self.peak_bytes: int = 0
        self.violations: int = 0

    def set_persist(self, name: str, payload_bytes: int, overhead_bytes: int = 0) -> None:
        self.persist_items[name] = int(payload_bytes) + int(overhead_bytes)
        self._sample()

    def set_temp(self, name: str, payload_bytes: int, overhead_bytes: int = 0) -> None:
        if payload_bytes + overhead_bytes <= 0:
            self.temp_items.pop(name, None)
        else:
            self.temp_items[name] = int(payload_bytes) + int(overhead_bytes)
        self._sample()

    def clear_temp(self, name: str) -> None:
        self.temp_items.pop(name, None)

    def current_persist(self) -> int:
        return sum(self.persist_items.values())

    def current_total(self) -> int:
        return sum(self.persist_items.values()) + sum(self.temp_items.values())

    def _sample(self) -> None:
        pers = self.current_persist()
        tot = self.current_total()
        if tot > self.peak_bytes:
            self.peak_bytes = tot
        if pers > self.persist_cap or tot > self.peak_cap:
            self.violations += 1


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
    """1-second background telemetry watcher issuing stop receipt on RSS/free-RAM/time limit breach."""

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


def file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_abi_guards() -> Dict[str, Any]:
    obs = PublicLearningObs(1, 1, "SUPPORT", 0, (1.0, 0.0), "SUPPORT_EX", {"sig_ok": True, "scope_ok": True, "version_gen": 1}, {"target_event_id": 1, "value": 1.0, "delivered_gen": 1, "valid_flag": True})
    probes: Dict[str, bool] = {}
    for f in FORBIDDEN_LATENT_FIELDS:
        blocked = False
        try:
            getattr(obs, f)
        except AttributeError:
            blocked = True
        probes[f] = blocked
    return {"all_forbidden_blocked": all(probes.values()), "forbidden_count": len(FORBIDDEN_LATENT_FIELDS), "sample_obs_nbytes": obs.measured_nbytes(), "probes": probes}


def _reachable_states(initial_states: Sequence[Any], alphabet: Sequence[Any], transition_fn: Callable[[Any, Any], Optional[Any]]) -> List[Any]:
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
    return {"reachable_count": len(reach), "reachable_states": reach, "class_count": len(blocks), "blocks": blocks, "class_of": class_of, "quotient_violations": violations, "all_states_live": live_states == len(reach) and len(reach) > 0}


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
                full_edges.append({"state": repr(s), "class_id": class_of[s], "action": repr(u), "next_state": None if ns is None else repr(ns), "next_class": None if ns is None else class_of[ns], "output": repr(readout_fn(s, u))})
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
        "sample_witnesses": [{"pair": list(k), "witness": [repr(u) for u in v]} for k, v in list(b["witnesses"].items())[:25]],
    }


def balanced_accuracy_binary(preds: Sequence[Optional[int]], truths: Sequence[int]) -> float:
    """Binary balanced accuracy; abstentions (None) count strictly incorrect under unconditional BA per Section 10/11."""
    pos_tot = 0
    pos_ok = 0
    neg_tot = 0
    neg_ok = 0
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
        # Should not happen when both classes exist; explicit fallback
        tot = pos_tot + neg_tot
        return (pos_ok + neg_ok) / max(1, tot)
    return 0.5 * ((pos_ok / pos_tot) + (neg_ok / neg_tot))


def paired_family_stats(diffs: Sequence[float], episodes_per_fam: int = EVAL_EPISODES_PER_FAM, seed: int = 1101, n_boot: int = 2000) -> Dict[str, Any]:
    """Primary family-level (n=5, df=4, t_two=2.776445, t_one=2.131847) paired contrasts + supplementary episode-level stats."""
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
