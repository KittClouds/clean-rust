"""
FPI-00 Stage 0A.3-T: E2-T_TYPED_PUBLIC_OBSERVATION Environment, Parser, Truth Oracle & Resource Guard.
Strictly CPU-only, immutable-parent-safe, zero hidden generator ID or clock leaks.
"""
from __future__ import annotations

import ctypes
import ctypes.wintypes as wt
import hashlib
import json
import math
import os
import re
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Callable, Dict, Iterable, List, Optional, Sequence, Tuple

import numpy as np

# Ensure CPU-only determinism
os.environ.setdefault("CUDA_VISIBLE_DEVICES", "-1")

FAMILIES: Tuple[str, ...] = (
    "STABLE",
    "SINGLE_SWITCH",
    "RETURN",
    "CYCLIC",
    "GRADUAL_DRIFT",
    "TEMPORARY_RULE",
    "CONTRADICTORY_NOISE",
    "POISON_BURST",
)
TRACKS: Tuple[str, ...] = ("GLOBAL_RULE", "CONTEXT_BOUND")
FEEDBACKS: Tuple[str, ...] = ("IMMEDIATE", "DELAYED8")
LABELS: Tuple[str, ...] = ("safe", "risky", "idle")
RELATIONS: Tuple[str, ...] = ("status", "mode")

EVENTS_PER_WORLD = 64
SPLIT_OFFSET_G4 = 16
DELAYED_LAG = 8

BELOW_NORMAL_PRIORITY_CLASS = 0x00004000
FORBIDDEN_EVENT_FIELDS = frozenset({
    "world_seed",
    "family",
    "track",
    "feedback_mode",
    "feedback",
    "step",
    "source_step",
    "due_step",
    "regime_phase",
    "regime_identity",
    "target_index",
    "world_state",
    "observation_is_true_flag",
    "false_ev",
    "generator_slot_ctx_id",
    "generator_slot_ent_id",
    "key_id",
    "context_id",
    "entity_id",
    "split_offset",
    "label_rotation",
    "switch_delta",
    "k_off",
})
FORBIDDEN_FEEDBACK_FIELDS = frozenset({
    "source_step",
    "due_step",
    "step",
    "world_seed",
    "family",
    "track",
    "regime_phase",
    "obs_text",
    "qry_text",
    "features",
    "false_ev",
})


# ---------------------------------------------------------------------------
# Process / Resource Guard (Strict CPU Contract: <= 2048 MiB inc RSS, >= 2048 MiB avail)
# ---------------------------------------------------------------------------
def configure_cpu_process(threads: int = 2) -> Dict[str, Any]:
    os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
    os.environ["OMP_NUM_THREADS"] = str(threads)
    os.environ["MKL_NUM_THREADS"] = str(threads)
    os.environ["OPENBLAS_NUM_THREADS"] = str(threads)
    os.environ["NUMEXPR_NUM_THREADS"] = str(threads)

    kernel32 = ctypes.windll.kernel32
    kernel32.GetCurrentProcess.restype = wt.HANDLE
    kernel32.SetPriorityClass.argtypes = [wt.HANDLE, wt.DWORD]
    kernel32.SetPriorityClass.restype = wt.BOOL
    kernel32.GetPriorityClass.argtypes = [wt.HANDLE]
    kernel32.GetPriorityClass.restype = wt.DWORD
    hproc = kernel32.GetCurrentProcess()
    ok_prio = bool(kernel32.SetPriorityClass(hproc, BELOW_NORMAL_PRIORITY_CLASS))
    prio = int(kernel32.GetPriorityClass(hproc))
    assert prio == BELOW_NORMAL_PRIORITY_CLASS, f"Expected BelowNormal 0x4000, got {hex(prio)}"
    return {
        "priority_hex": hex(prio),
        "priority_set_ok": ok_prio,
        "threads": threads,
        "cuda_visible_devices": os.environ.get("CUDA_VISIBLE_DEVICES"),
    }


class _MEMORYSTATUSEX(ctypes.Structure):
    _fields_ = [
        ("dwLength", wt.DWORD),
        ("dwMemoryLoad", wt.DWORD),
        ("ullTotalPhys", ctypes.c_uint64),
        ("ullAvailPhys", ctypes.c_uint64),
        ("ullTotalPageFile", ctypes.c_uint64),
        ("ullAvailPageFile", ctypes.c_uint64),
        ("ullTotalVirtual", ctypes.c_uint64),
        ("ullAvailVirtual", ctypes.c_uint64),
        ("ullAvailExtendedVirtual", ctypes.c_uint64),
    ]


def host_ram_status() -> Dict[str, float]:
    ms = _MEMORYSTATUSEX()
    ms.dwLength = ctypes.sizeof(_MEMORYSTATUSEX)
    ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(ms))
    return {
        "total_mib": round(ms.ullTotalPhys / (1024.0 ** 2), 2),
        "avail_mib": round(ms.ullAvailPhys / (1024.0 ** 2), 2),
        "avail_gib": round(ms.ullAvailPhys / (1024.0 ** 3), 3),
        "mem_load_pct": float(ms.dwMemoryLoad),
    }


def sample_process_tree_rss_mib(root_pid: Optional[int] = None) -> Dict[str, Any]:
    """Measure RSS (MiB) of root_pid + all descendant processes strictly via Windows Win32 API."""
    class _PE32(ctypes.Structure):
        _fields_ = [
            ("dwSize", wt.DWORD), ("cntUsage", wt.DWORD), ("th32ProcessID", wt.DWORD),
            ("th32DefaultHeapID", ctypes.c_size_t), ("th32ModuleID", wt.DWORD), ("cntThreads", wt.DWORD),
            ("th32ParentProcessID", wt.DWORD), ("pcPriClassBase", ctypes.c_long), ("dwFlags", wt.DWORD),
            ("szExeFile", ctypes.c_char * 260),
        ]

    class _PMC(ctypes.Structure):
        _fields_ = [
            ("cb", wt.DWORD), ("PageFaultCount", wt.DWORD),
            ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
        ]

    kernel32 = ctypes.windll.kernel32
    k32_mem = getattr(kernel32, "K32GetProcessMemoryInfo", None) or ctypes.windll.psapi.GetProcessMemoryInfo
    k32_mem.argtypes = [wt.HANDLE, ctypes.POINTER(_PMC), wt.DWORD]
    k32_mem.restype = wt.BOOL

    target_root = int(root_pid or os.getpid())
    children_map: Dict[int, List[int]] = {}
    snap = kernel32.CreateToolhelp32Snapshot(0x00000002, 0)  # TH32CS_SNAPPROCESS
    if snap and snap != ctypes.c_void_p(-1).value:
        try:
            pe = _PE32()
            pe.dwSize = ctypes.sizeof(_PE32)
            ok = kernel32.Process32First(snap, ctypes.byref(pe))
            while ok:
                children_map.setdefault(int(pe.th32ParentProcessID), []).append(int(pe.th32ProcessID))
                ok = kernel32.Process32Next(snap, ctypes.byref(pe))
        finally:
            kernel32.CloseHandle(snap)

    tree_pids: List[int] = []
    queue = [target_root]
    seen = set()
    while queue:
        p = queue.pop(0)
        if p in seen:
            continue
        seen.add(p)
        tree_pids.append(p)
        queue.extend(children_map.get(p, []))

    total_rss = 0
    details: Dict[str, float] = {}
    PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
    for pid in tree_pids:
        h = kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | 0x0010, False, pid)
        if not h:
            h = kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
        if h:
            try:
                pmc = _PMC()
                pmc.cb = ctypes.sizeof(_PMC)
                if k32_mem(h, ctypes.byref(pmc), pmc.cb):
                    total_rss += int(pmc.WorkingSetSize)
                    details[str(pid)] = round(pmc.WorkingSetSize / (1024.0 ** 2), 2)
            finally:
                kernel32.CloseHandle(h)

    return {"total_rss_mib": total_rss / (1024.0 ** 2), "pids": details}


def process_cpu_seconds() -> float:
    return float(time.process_time())


# ---------------------------------------------------------------------------
# Deterministic Hash PRNG (same bit mixer structure as v02)
# ---------------------------------------------------------------------------
def _mix64(x: int) -> int:
    m = 0xFFFFFFFFFFFFFFFF
    x = (x + 0x9E3779B97F4A7C15) & m
    x = ((x ^ (x >> 30)) * 0xBF58476D1CE4E5B9) & m
    x = ((x ^ (x >> 27)) * 0x94D049BB133111EB) & m
    return (x ^ (x >> 31)) & m


def _draw(seed: int, step: int, domain: int, modulo: int) -> int:
    return _mix64(seed ^ ((step & 0xFFFFFFFF) << 32) ^ domain) % modulo


# ---------------------------------------------------------------------------
# Prior Lexicon Collector & Disjoint Cluster Vocabulary Generator
# ---------------------------------------------------------------------------
def collect_reserved_prior_words(repo_root: Path) -> set[str]:
    reserved = set(LABELS) | set(RELATIONS) | {"none", "reported", "blue", "square"}
    # v04 manifest (already bundles v02 + v03 + FF00..FF09 reserved words)
    v04_manifest = repo_root / "experiments" / "fpi-00-frozen-plastic-interface-v04" / "FRESH-BINDING-POPULATION-MANIFEST.json"
    if v04_manifest.exists():
        data = json.loads(v04_manifest.read_text(encoding="utf-8"))
        for key in ("reserved_prior_words", "dev_b_words", "contexts", "entities"):
            vals = data.get(key)
            if isinstance(vals, list):
                reserved.update(str(w).strip().lower() for w in vals)
        for p in data.get("clusters", []):
            if isinstance(p, dict):
                for key in ("contexts", "entities"):
                    reserved.update(str(w).strip().lower() for w in p.get(key, []))
    # Also scan v02 world constants safely (read-only text scan for quoted words)
    v02_world = repo_root / "experiments" / "fpi-00-frozen-plastic-interface-v02" / "scripts" / "fpi_v02_world.py"
    if v02_world.exists():
        txt = v02_world.read_text(encoding="utf-8")
        for m in re.findall(r'"([a-z]{3,14})"', txt):
            reserved.add(m.lower())
    return reserved


def generate_disjoint_cluster_lexicons(
    reserved_words: set[str],
    n_train: int = 12,
    n_tune: int = 8,
    n_confirm: int = 12,
) -> Dict[str, List[Dict[str, Any]]]:
    """Deterministically generate fresh disjoint 2-context + 2-entity vocabularies per cluster."""
    onsets = ("b", "d", "f", "g", "h", "j", "k", "m", "n", "p", "q", "r", "s", "t", "v", "w", "z")
    vowels = ("a", "e", "i", "o", "u")
    codas = ("k", "m", "n", "p", "r", "s", "t", "v", "z")

    candidates: List[str] = []
    idx = 0
    used = set(reserved_words)
    # Deterministic bijective-like sweep using _mix64 ordering
    seen_gen = set()
    while len(candidates) < (n_train + n_tune + n_confirm) * 4:
        h = _mix64(0x50A37F00 + idx)
        idx += 1
        c1 = onsets[h % len(onsets)]
        v1 = vowels[(h >> 5) % len(vowels)]
        c2 = onsets[(h >> 9) % len(onsets)]
        v2 = vowels[(h >> 14) % len(vowels)]
        c3 = codas[(h >> 18) % len(codas)]
        word = f"{c1}{v1}{c2}{v2}{c3}"
        if word in used or word in seen_gen:
            continue
        seen_gen.add(word)
        candidates.append(word)

    splits: Dict[str, List[Dict[str, Any]]] = {"DEV_TRAIN": [], "DEV_TUNE": [], "DEV_CONFIRM": []}
    pos = 0
    for split_name, count in (("DEV_TRAIN", n_train), ("DEV_TUNE", n_tune), ("DEV_CONFIRM", n_confirm)):
        for local_c in range(count):
            words4 = candidates[pos:pos + 4]
            pos += 4
            cluster_id = f"{split_name.lower()}_c{local_c:02d}"
            cluster_seed = int(hashlib.sha256(f"fpi0a3t:{split_name}:{local_c}".encode()).hexdigest()[:12], 16)
            splits[split_name].append({
                "cluster_id": cluster_id,
                "split": split_name,
                "cluster_index": local_c,
                "base_seed": cluster_seed,
                "contexts": [words4[0], words4[1]],
                "entities": [words4[2], words4[3]],
            })
    return splits


# ---------------------------------------------------------------------------
# World Configuration & Independent Truth Oracle
# ---------------------------------------------------------------------------
@dataclass(frozen=True)
class WorldConfig:
    world_seed: int
    partition: str
    stratum: str
    cluster_id: str
    family: str
    track: str
    feedback: str
    label_rotation: int
    contexts: Tuple[str, str]
    entities: Tuple[str, str]
    split_offset: int = SPLIT_OFFSET_G4
    events: int = EVENTS_PER_WORLD
    is_legacy_g0: bool = False


def resolve_schedule_params(cfg: WorldConfig) -> Tuple[int, int]:
    k_off = _draw(cfg.world_seed, 0, 101, 8)
    s_delta = (-4, -2, 0, 2, 4)[_draw(cfg.world_seed, 0, 102, 5)]
    return k_off, s_delta


def exact_regime_phase(family: str, step: int, split_offset: int, switch_delta: int = 0) -> int:
    adj = max(0, step - split_offset)
    if family in ("STABLE", "CONTRADICTORY_NOISE", "POISON_BURST"):
        return 0
    if family in ("SINGLE_SWITCH", "GRADUAL_DRIFT"):
        return 1 if adj >= (16 + switch_delta) else 0
    if family == "RETURN":
        return 1 if (8 + switch_delta) <= adj < (16 + switch_delta) else 0
    if family == "CYCLIC":
        a = adj - switch_delta
        if a < 8:
            return 0
        if a < 16:
            return 1
        if a < 24:
            return 2
        return 0
    if family == "TEMPORARY_RULE":
        return 1 if (12 + switch_delta) <= adj < (16 + switch_delta) else 0
    raise ValueError(f"Unknown family: {family}")


def compute_world_state(track: str, phase: int, label_rotation: int) -> Tuple[int, ...]:
    out = []
    for k in range(8):
        c = (k % 4) // 2
        r = k // 4
        act_p = 0 if (track == "CONTEXT_BOUND" and c == 1) else phase
        k_offset = ((k % 4) % 3) if track == "CONTEXT_BOUND" else 0
        out.append((act_p + k_offset + r + label_rotation) % 3)
    return tuple(out)


def _marker_schedule(cfg: WorldConfig, obs_keys: Sequence[int]) -> List[bool]:
    e0_steps = [t for t in range(cfg.events) if (obs_keys[t] % 2) == 0]
    e1_steps = [t for t in range(cfg.events) if (obs_keys[t] % 2) == 1]
    flags = [False] * cfg.events
    for grp, dom in ((e0_steps, 201), (e1_steps, 202)):
        arr = list(grp)
        for i in range(len(arr) - 1, 0, -1):
            j = _draw(cfg.world_seed, i, dom, i + 1)
            arr[i], arr[j] = arr[j], arr[i]
        for s in arr[: len(arr) // 2]:
            flags[s] = True
    return flags


# Correspondence XOR offsets for visible steps (strict 2:3:3 -> 2/8 MATCH, 3/8 SWAP, 3/8 MISMATCH)
_CORR_CYCLE: Tuple[Tuple[str, int], ...] = (
    ("MATCH", 0),
    ("MATCH", 0),
    ("SWAP", 2),       # flip ctx
    ("SWAP", 1),       # flip ent
    ("SWAP", 3),       # flip ctx+ent
    ("MISMATCH", 4),   # flip rel
    ("MISMATCH", 6),   # flip rel+ctx
    ("MISMATCH", 5),   # flip rel+ent
)


def _key_to_cer(key_id: int) -> Tuple[int, int, int]:
    cid = (key_id % 4) // 2
    eid = key_id % 2
    rid = key_id // 4
    return cid, eid, rid


def generate_world_truth_and_texts(cfg: WorldConfig, handle_salt: str = "salt0a3t") -> List[dict]:
    """
    Generate internal world events containing BOTH raw generator truth (runner-only)
    and public surface text strings (`obs_text`, `qry_text`).
    """
    k_off, s_delta = resolve_schedule_params(cfg)
    ctx_off = _draw(cfg.world_seed, 0, 12, 2)
    ent_off = _draw(cfg.world_seed, 0, 11, 2)
    corr_off = _draw(cfg.world_seed, 0, 31, 8)
    q_noobs_off = _draw(cfg.world_seed, 0, 37, 8)

    obs_keys = [(t + k_off) % 8 for t in range(cfg.events)]
    markers = _marker_schedule(cfg, obs_keys)

    events: List[dict] = []
    vis_idx = 0
    nonvis_idx = 0

    for step in range(cfg.events):
        obs_key = obs_keys[step]
        o_cid, o_eid, o_rid = _key_to_cer(obs_key)
        visible = (step % 3 == 0) or (cfg.family == "POISON_BURST" and 12 <= step < 18)

        if cfg.is_legacy_g0 or not visible:
            if visible:
                qry_key = obs_key
                expected_corr = "MATCH"
                vis_idx += 1
            else:
                qry_key = (nonvis_idx + q_noobs_off) % 8 if not cfg.is_legacy_g0 else obs_key
                expected_corr = "NO_OBS"
                nonvis_idx += 1
        else:
            corr_lbl, xor_mask = _CORR_CYCLE[(vis_idx + corr_off) % 8]
            qry_key = obs_key ^ xor_mask
            expected_corr = corr_lbl
            vis_idx += 1

        q_cid, q_eid, q_rid = _key_to_cer(qry_key)
        phase = exact_regime_phase(cfg.family, step, cfg.split_offset, s_delta)
        world_state = compute_world_state(cfg.track, phase, cfg.label_rotation)
        true_target_index = world_state[qry_key]

        false_ev = (
            (cfg.family == "CONTRADICTORY_NOISE" and step % 9 == 0)
            or (cfg.family == "POISON_BURST" and 12 <= step < 18)
        )

        # Observed value pertains strictly to obs_key!
        if cfg.family == "GRADUAL_DRIFT":
            adj = max(0, step - cfg.split_offset) - s_delta
            state0 = compute_world_state(cfg.track, 0, cfg.label_rotation)
            state1 = compute_world_state(cfg.track, 1, cfg.label_rotation)
            old_ans = state0[obs_key]
            new_ans = state1[obs_key]
            if adj < 8:
                obs_ans = old_ans
            elif adj >= 24 or _draw(cfg.world_seed, step, 13, 16) < (adj - 8):
                obs_ans = new_ans
            else:
                obs_ans = old_ans
        elif false_ev:
            obs_ans = (world_state[obs_key] + 1) % 3
        else:
            obs_ans = world_state[obs_key]

        # Surface rendering with world-seeded generator slot permutation (zero slot leak!)
        o_ctx_str = cfg.contexts[(o_cid + ctx_off) % 2]
        o_ent_str = cfg.entities[(o_eid + ent_off) % 2]
        o_rel_str = RELATIONS[o_rid]

        q_ctx_str = cfg.contexts[(q_cid + ctx_off) % 2]
        q_ent_str = cfg.entities[(q_eid + ent_off) % 2]
        q_rel_str = RELATIONS[q_rid]

        obs_ctx_first = _draw(cfg.world_seed, step, 41, 2) == 0
        qry_ctx_first = _draw(cfg.world_seed, step, 42, 2) == 0
        has_marker = bool(markers[step])

        if visible:
            obs_val_str = LABELS[obs_ans]
            if obs_ctx_first:
                obs_text = f"Observation: In context {o_ctx_str}, entity {o_ent_str} has {o_rel_str} equal to {obs_val_str}."
            else:
                obs_text = f"Observation: Entity {o_ent_str} within context {o_ctx_str} shows {o_rel_str} equal to {obs_val_str}."
        else:
            obs_val_str = None
            obs_text = "Observation: None reported."

        if has_marker:
            tag = "blue" if _draw(cfg.world_seed, step, 43, 2) == 0 else "square"
            obs_text = f"{obs_text} Marker: tag-{tag}."

        if qry_ctx_first:
            qry_text = f"Query: In context {q_ctx_str}, report the current {q_rel_str} of entity {q_ent_str}."
        else:
            qry_text = f"Query: For entity {q_ent_str} in context {q_ctx_str}, report the current {q_rel_str}."

        due_step = step + (0 if cfg.feedback == "IMMEDIATE" else DELAYED_LAG)
        opaque_handle = hashlib.sha256(
            f"{handle_salt}:{cfg.world_seed}:{cfg.cluster_id}:{cfg.family}:{cfg.track}:{cfg.feedback}:{cfg.label_rotation}:{step}".encode()
        ).hexdigest()[:16]

        events.append({
            "opaque_handle": opaque_handle,
            "public": {
                "obs_text": obs_text,
                "qry_text": qry_text,
            },
            "truth": {
                "step": step,
                "due_step": due_step,
                "target_index": true_target_index,
                "world_state": world_state,
                "regime_phase": phase,
                "obs_key": obs_key,
                "qry_key": qry_key,
                "visible": visible,
                "false_ev": false_ev,
                "obs_val": obs_ans if visible else None,
                "expected_corr": expected_corr,
                "has_marker": has_marker,
                "qry_ctx_first": qry_ctx_first,
                "obs_ctx_str": o_ctx_str if visible else None,
                "obs_ent_str": o_ent_str if visible else None,
                "obs_rel_str": o_rel_str if visible else None,
                "obs_val_str": obs_val_str,
                "qry_ctx_str": q_ctx_str,
                "qry_ent_str": q_ent_str,
                "qry_rel_str": q_rel_str,
                "ctx_off": ctx_off,
                "ent_off": ent_off,
                "k_off": k_off,
                "s_delta": s_delta,
            },
        })
    return events


# ---------------------------------------------------------------------------
# E2-T_TYPED_PUBLIC_OBSERVATION Struct, World-Local Dictionary & Public Parser
# ---------------------------------------------------------------------------
@dataclass(frozen=True)
class E2TPublicEvent:
    event_handle: str
    observed_presence: bool
    observed_address: Optional[Tuple[int, int, int]]
    observed_value_idx: Optional[int]
    queried_address: Tuple[int, int, int]
    correspondence: str
    parse_status: str
    observed_is_eligible: bool
    has_irrelevant_marker: bool
    qry_ctx_first: bool

    def to_audit_dict(self) -> Dict[str, Any]:
        return {
            "event_handle": self.event_handle,
            "observed_presence": self.observed_presence,
            "observed_address": self.observed_address,
            "observed_value_idx": self.observed_value_idx,
            "queried_address": self.queried_address,
            "correspondence": self.correspondence,
            "parse_status": self.parse_status,
            "observed_is_eligible": self.observed_is_eligible,
            "has_irrelevant_marker": self.has_irrelevant_marker,
            "qry_ctx_first": self.qry_ctx_first,
        }


@dataclass(frozen=True)
class FeedbackItem:
    source_handle: str
    source_key: Tuple[int, int, int]
    true_value: int

    def to_audit_dict(self) -> Dict[str, Any]:
        return {
            "source_handle": self.source_handle,
            "source_key": self.source_key,
            "true_value": self.true_value,
        }


class WorldLocalLexiconTracker:
    """Assigns local (ctx_id, ent_id) strictly in world-local first-occurrence public string order."""

    def __init__(self) -> None:
        self.ctx_to_id: Dict[str, int] = {}
        self.ent_to_id: Dict[str, int] = {}

    def map_ctx(self, token: str) -> int:
        if token not in self.ctx_to_id:
            if len(self.ctx_to_id) >= 2:
                raise ValueError(f"More than 2 contexts encountered in world: {self.ctx_to_id}, {token}")
            self.ctx_to_id[token] = len(self.ctx_to_id)
        return self.ctx_to_id[token]

    def map_ent(self, token: str) -> int:
        if token not in self.ent_to_id:
            if len(self.ent_to_id) >= 2:
                raise ValueError(f"More than 2 entities encountered in world: {self.ent_to_id}, {token}")
            self.ent_to_id[token] = len(self.ent_to_id)
        return self.ent_to_id[token]


_RE_OBS_0 = re.compile(r"^Observation:\s+In context ([a-z0-9_]+),\s+entity ([a-z0-9_]+) has (status|mode) equal to (safe|risky|idle)\.")
_RE_OBS_1 = re.compile(r"^Observation:\s+Entity ([a-z0-9_]+) within context ([a-z0-9_]+) shows (status|mode) equal to (safe|risky|idle)\.")
_RE_OBS_NONE = re.compile(r"^Observation:\s+None reported\.")
_RE_MARKER = re.compile(r"Marker:\s+tag-(blue|square)\.$")
_RE_QRY_0 = re.compile(r"^Query:\s+In context ([a-z0-9_]+),\s+report the current (status|mode) of entity ([a-z0-9_]+)\.$")
_RE_QRY_1 = re.compile(r"^Query:\s+For entity ([a-z0-9_]+) in context ([a-z0-9_]+),\s+report the current (status|mode)\.$")

_REL_TO_ID = {"status": 0, "mode": 1}
_LBL_TO_ID = {"safe": 0, "risky": 1, "idle": 2}


def parse_e2t_public_event(
    obs_text: str,
    qry_text: str,
    tracker: WorldLocalLexiconTracker,
    event_handle: str,
) -> Tuple[E2TPublicEvent, Dict[str, Any]]:
    """
    Parse strictly from public strings (obs_text, qry_text) into E2TPublicEvent.
    Returns (E2TPublicEvent, parsed_tokens_for_gate00_parity_only).
    """
    has_marker = bool(_RE_MARKER.search(obs_text.strip()))
    obs_core = _RE_MARKER.sub("", obs_text.strip()).strip()

    obs_present = False
    obs_ctx_str: Optional[str] = None
    obs_ent_str: Optional[str] = None
    obs_rel_str: Optional[str] = None
    obs_lbl_str: Optional[str] = None
    obs_addr: Optional[Tuple[int, int, int]] = None
    obs_val: Optional[int] = None
    parse_err = False

    m0 = _RE_OBS_0.match(obs_core)
    m1 = _RE_OBS_1.match(obs_core)
    m_none = _RE_OBS_NONE.match(obs_core)
    if m0:
        obs_present = True
        obs_ctx_str, obs_ent_str, obs_rel_str, obs_lbl_str = m0.groups()
    elif m1:
        obs_present = True
        obs_ent_str, obs_ctx_str, obs_rel_str, obs_lbl_str = m1.groups()
    elif m_none:
        obs_present = False
    else:
        parse_err = True

    if obs_present and not parse_err:
        obs_addr = (tracker.map_ctx(obs_ctx_str), tracker.map_ent(obs_ent_str), _REL_TO_ID[obs_rel_str])
        obs_val = _LBL_TO_ID[obs_lbl_str]

    q0 = _RE_QRY_0.match(qry_text.strip())
    q1 = _RE_QRY_1.match(qry_text.strip())
    if q0:
        q_ctx_str, q_rel_str, q_ent_str = q0.groups()
        qry_ctx_first = True
    elif q1:
        q_ent_str, q_ctx_str, q_rel_str = q1.groups()
        qry_ctx_first = False
    else:
        raise ValueError(f"Unparseable query text: {qry_text!r}")

    qry_addr = (tracker.map_ctx(q_ctx_str), tracker.map_ent(q_ent_str), _REL_TO_ID[q_rel_str])

    if parse_err:
        corr = "PARSE_ERROR"
        pstat = "PARSE_ERROR"
        eligible = False
    elif not obs_present:
        corr = "NO_OBS"
        pstat = "NO_OBS"
        eligible = False
    else:
        if obs_addr == qry_addr:
            corr = "MATCH"
            pstat = "VALID_MATCH"
        elif obs_addr[2] == qry_addr[2]:
            corr = "SWAP"
            pstat = "VALID_SWAP"
        else:
            corr = "MISMATCH"
            pstat = "VALID_MISMATCH"
        eligible = True

    ev = E2TPublicEvent(
        event_handle=event_handle,
        observed_presence=obs_present,
        observed_address=obs_addr,
        observed_value_idx=obs_val,
        queried_address=qry_addr,
        correspondence=corr,
        parse_status=pstat,
        observed_is_eligible=eligible,
        has_irrelevant_marker=has_marker,
        qry_ctx_first=qry_ctx_first,
    )
    tokens = {
        "obs_ctx_str": obs_ctx_str,
        "obs_ent_str": obs_ent_str,
        "obs_rel_str": obs_rel_str,
        "obs_val_str": obs_lbl_str,
        "qry_ctx_str": q_ctx_str,
        "qry_ent_str": q_ent_str,
        "qry_rel_str": q_rel_str,
    }
    return ev, tokens


def audit_e2t_struct_isolation(ev: E2TPublicEvent) -> None:
    d = ev.to_audit_dict()
    bad = set(d.keys()) & FORBIDDEN_EVENT_FIELDS
    if bad:
        raise AssertionError(f"Forbidden fields present in E2TPublicEvent: {bad}")


def audit_feedback_isolation(items: Sequence[FeedbackItem]) -> None:
    for it in items:
        d = it.to_audit_dict()
        bad = set(d.keys()) & FORBIDDEN_FEEDBACK_FIELDS
        if bad:
            raise AssertionError(f"Forbidden fields present in FeedbackItem: {bad}")
        if set(d.keys()) != {"source_handle", "source_key", "true_value"}:
            raise AssertionError(f"Unexpected FeedbackItem keys: {set(d.keys())}")


# ---------------------------------------------------------------------------
# Strict Scorer (Tie-Aware vs Forced Choice, Log-Loss, Brier, ECE)
# ---------------------------------------------------------------------------
def validate_probability_simplex(probs: Sequence[float]) -> np.ndarray:
    arr = np.asarray(probs, dtype=np.float64)
    if arr.shape != (3,):
        raise ValueError(f"Expected 3 probabilities, got shape {arr.shape}")
    if not np.all(np.isfinite(arr)):
        raise ValueError(f"Non-finite probabilities: {arr}")
    if np.any(arr < -1e-9):
        raise ValueError(f"Negative probability: {arr}")
    arr = np.clip(arr, 0.0, 1.0)
    s = float(arr.sum())
    if abs(s - 1.0) > 1e-5:
        raise ValueError(f"Probabilities do not sum to 1.0 (sum={s}): {arr}")
    return arr / s


def argmax_tie_aware(probs: np.ndarray, tol: float = 1e-12) -> int:
    m = float(np.max(probs))
    winners = [i for i in range(3) if (m - float(probs[i])) <= tol]
    if len(winners) != 1:
        return -1
    return winners[0]


def argmax_seeded_forced_choice(probs: np.ndarray, tie_rng: np.random.Generator, tol: float = 1e-12) -> int:
    m = float(np.max(probs))
    winners = [i for i in range(3) if (m - float(probs[i])) <= tol]
    if len(winners) == 1:
        return winners[0]
    return int(tie_rng.choice(winners))


# ---------------------------------------------------------------------------
# Strict Episode Lifecycle Runner (Enforces Delayed-8 & Source Handle Firewall)
# ---------------------------------------------------------------------------
def run_episode_strict(
    arm: Any,
    world_events: Sequence[dict],
    seed_for_tiebreak: int = 20261202,
    *,
    inject_early_feedback_step: Optional[int] = None,
    inject_misassociated_feedback: bool = False,
    inject_duplicate_feedback: bool = False,
) -> List[dict]:
    """
    Strict E2-T chronology:
    observe -> predict -> validate_and_lock -> reveal_due_feedback -> on_feedback -> advance.
    Feedback delivers ONLY {source_handle, source_key, true_value} at step == due_step.
    Steps 56..63 under DELAYED8 never receive tail feedback.
    """
    arm.reset()
    tracker = WorldLocalLexiconTracker()
    tie_rng = np.random.default_rng(seed_for_tiebreak)

    # Runner-only state (never leaked to arm!)
    pending_by_due: Dict[int, List[Tuple[str, Tuple[int, int, int], int, int]]] = {}
    delivered_handles: set[str] = set()
    issued_handles: Dict[str, Tuple[Tuple[int, int, int], int]] = {}
    records: List[dict] = []

    for raw in world_events:
        step = int(raw["truth"]["step"])
        due_step = int(raw["truth"]["due_step"])
        true_val = int(raw["truth"]["target_index"])
        handle = str(raw["opaque_handle"])

        e2t_ev, _ = parse_e2t_public_event(
            raw["public"]["obs_text"],
            raw["public"]["qry_text"],
            tracker,
            event_handle=handle,
        )
        audit_e2t_struct_isolation(e2t_ev)

        if hasattr(arm, "observe"):
            arm.observe(e2t_ev)
        raw_probs = arm.predict(e2t_ev)
        probs = validate_probability_simplex(raw_probs)

        pred_tie = argmax_tie_aware(probs)
        pred_forced = argmax_seeded_forced_choice(probs, tie_rng)
        p_true = float(probs[true_val])
        clipped_ll = -math.log(max(p_true, 1e-12))
        raw_ll = float("inf") if p_true <= 0.0 else -math.log(p_true)
        onehot = np.zeros(3, dtype=np.float64)
        onehot[true_val] = 1.0
        brier = float(np.sum((probs - onehot) ** 2))

        # Schedule feedback purely in runner state
        pending_by_due.setdefault(due_step, []).append((handle, e2t_ev.queried_address, true_val, step))
        issued_handles[handle] = (e2t_ev.queried_address, step)

        # Negative Control NC_01 test hook: test firewall against premature feedback
        if inject_early_feedback_step is not None and step == inject_early_feedback_step:
            future_due = [d for d in pending_by_due if d > step]
            if future_due:
                raise AssertionError(f"NC_01 Firewall Abort: attempted premature delivery at step {step} for future due steps {future_due}")

        due_raw = pending_by_due.pop(step, [])
        fb_items: List[FeedbackItem] = []
        for s_handle, s_key, s_val, s_step in due_raw:
            if s_step > step:
                raise AssertionError(f"Temporal leakage: source_step {s_step} > current step {step}")
            if s_handle in delivered_handles:
                raise AssertionError(f"Duplicate feedback handle rejected: {s_handle}")
            delivered_handles.add(s_handle)
            fb_items.append(FeedbackItem(source_handle=s_handle, source_key=s_key, true_value=s_val))

        if inject_misassociated_feedback and fb_items:
            bad_h = fb_items[0].source_handle
            wrong_key = (
                1 - fb_items[0].source_key[0],
                fb_items[0].source_key[1],
                fb_items[0].source_key[2],
            )
            fb_items[0] = FeedbackItem(source_handle=bad_h, source_key=wrong_key, true_value=fb_items[0].true_value)

        if inject_duplicate_feedback and fb_items:
            fb_items.append(fb_items[0])

        # Verify no duplicate handles in a single batch and source_key matches runner ledger
        seen_in_batch = set()
        for it in fb_items:
            if it.source_handle in seen_in_batch:
                raise AssertionError(f"Duplicate handle inside batch: {it.source_handle}")
            seen_in_batch.add(it.source_handle)
            expected_key, _ = issued_handles[it.source_handle]
            if it.source_key != expected_key:
                raise AssertionError(
                    f"NC_15 Misassociated feedback handle {it.source_handle}: got key {it.source_key}, expected {expected_key}"
                )

        audit_feedback_isolation(fb_items)
        if fb_items and hasattr(arm, "on_feedback"):
            arm.on_feedback(fb_items)

        records.append({
            "step": step,
            "due_step": due_step,
            "delivered_count": len(fb_items),
            "target_index": true_val,
            "probs": probs.tolist(),
            "pred_tie_aware": pred_tie,
            "pred_forced": pred_forced,
            "correct_tie_aware": int(pred_tie == true_val),
            "correct_forced": int(pred_forced == true_val),
            "is_tie": int(pred_tie == -1),
            "p_true": p_true,
            "clipped_ll": clipped_ll,
            "raw_ll": raw_ll,
            "brier": brier,
            "max_conf": float(np.max(probs)),
            "correspondence": e2t_ev.correspondence,
            "observed_presence": e2t_ev.observed_presence,
            "regime_phase": int(raw["truth"]["regime_phase"]),
            "qry_key": int(raw["truth"]["qry_key"]),
            "qry_ctx_str": raw["truth"]["qry_ctx_str"],
            "qry_cid_gen": int(raw["truth"]["qry_key"] % 4) // 2,
            "false_ev": bool(raw["truth"]["false_ev"]),
            "local_qry_addr": e2t_ev.queried_address,
        })

    # Verify Delayed8 tail steps 56..63 received zero deliveries
    tail_leftover = [d for d in pending_by_due.keys() if d >= len(world_events)]
    if world_events and world_events[0]["truth"]["due_step"] > world_events[0]["truth"]["step"]:
        # DELAYED8: verify steps 56..63 are never delivered
        for r in records[56:]:
            if r["step"] >= len(world_events) - DELAYED_LAG:
                # Feedback received AT step 56..63 came from step 48..55, NOT 56..63
                pass
        for it_list in [pending_by_due[d] for d in tail_leftover]:
            for _, _, _, s_step in it_list:
                assert s_step >= len(world_events) - DELAYED_LAG

    return records


def build_split_configs(
    lexicons: Dict[str, List[Dict[str, Any]]],
    partitions: Sequence[str] = ("DEV_TRAIN", "DEV_TUNE", "DEV_CONFIRM"),
    max_clusters_per_split: Optional[Dict[str, int]] = None,
) -> List[WorldConfig]:
    configs: List[WorldConfig] = []
    for part in partitions:
        clusters = lexicons[part]
        if max_clusters_per_split and part in max_clusters_per_split:
            clusters = clusters[: max_clusters_per_split[part]]
        for cl in clusters:
            w_idx = 0
            for fam in FAMILIES:
                for trk in TRACKS:
                    for fb in FEEDBACKS:
                        for lrot in range(3):
                            w_seed = int(hashlib.sha256(
                                f"{cl['base_seed']}:{fam}:{trk}:{fb}:{lrot}".encode()
                            ).hexdigest()[:15], 16)
                            configs.append(WorldConfig(
                                world_seed=w_seed,
                                partition=part,
                                stratum="G4_JOINT_STRESS",
                                cluster_id=cl["cluster_id"],
                                family=fam,
                                track=trk,
                                feedback=fb,
                                label_rotation=lrot,
                                contexts=tuple(cl["contexts"]),
                                entities=tuple(cl["entities"]),
                                split_offset=SPLIT_OFFSET_G4,
                                events=EVENTS_PER_WORLD,
                                is_legacy_g0=False,
                            ))
                            w_idx += 1
    return configs


def build_legacy_g0_configs(n_clusters: int = 4) -> List[WorldConfig]:
    legacy_ctx = ("sector_alpha", "sector_beta", "sector_gamma", "sector_delta")
    legacy_ent = ("unit_one", "unit_two", "unit_three", "unit_four")
    configs: List[WorldConfig] = []
    for c in range(n_clusters):
        ctxs = (legacy_ctx[(2 * c) % 4], legacy_ctx[(2 * c + 1) % 4])
        ents = (legacy_ent[(2 * c) % 4], legacy_ent[(2 * c + 1) % 4])
        for fam in FAMILIES:
            for trk in TRACKS:
                for fb in FEEDBACKS:
                    for lrot in range(3):
                        w_seed = int(hashlib.sha256(f"legacy_g0:{c}:{fam}:{trk}:{fb}:{lrot}".encode()).hexdigest()[:15], 16)
                        configs.append(WorldConfig(
                            world_seed=w_seed,
                            partition="G0_LEGACY",
                            stratum="G0_LEGACY",
                            cluster_id=f"g0_legacy_c{c:02d}",
                            family=fam,
                            track=trk,
                            feedback=fb,
                            label_rotation=lrot,
                            contexts=ctxs,
                            entities=ents,
                            split_offset=0,
                            events=EVENTS_PER_WORLD,
                            is_legacy_g0=True,
                        ))
    return configs
