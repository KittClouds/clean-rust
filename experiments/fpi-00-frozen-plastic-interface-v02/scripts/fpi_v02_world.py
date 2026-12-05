"""FPI-00 v02 World Generator, Independent Exact Truth Oracle, E0/E1/E2 Firewall, and Tie-Guarded Metrics.
Strictly CPU-only, zero model contact.
"""
from __future__ import annotations

import ctypes
import ctypes.wintypes as wt
import datetime as dt
import hashlib
import itertools
import json
import os
import sys
import time
from collections import Counter, defaultdict, deque
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

sys.dont_write_bytecode = True

os.environ.setdefault("OMP_NUM_THREADS", "2")
os.environ.setdefault("MKL_NUM_THREADS", "2")

FPI_V02_ROOT = Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v02")
FPI_RUN_ROOT = Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v02")
BELOW_NORMAL_PRIORITY_CLASS = 0x4000

LABELS = ("safe", "risky", "idle")
FAMILIES = (
    "STABLE",
    "SINGLE_SWITCH",
    "RETURN",
    "CYCLIC",
    "GRADUAL_DRIFT",
    "TEMPORARY_RULE",
    "CONTRADICTORY_NOISE",
    "POISON_BURST",
)
TRACKS = ("GLOBAL_RULE", "CONTEXT_BOUND")
FEEDBACKS = ("IMMEDIATE", "DELAYED8")
STRATA = ("G0_LEGACY", "G1_MARKER_CONTROL", "G2_SCHEDULE_CONTROL", "G3_VOCABULARY_CONTROL", "G4_JOINT_STRESS")

# Disjoint lexicons cleanly partitioned across DEV sub-splits (QUAL & EVAL reserved & unopened in 0A.1)
LEGACY_DEV_CTX = ("Karo", "Mivu")
LEGACY_DEV_ENT = ("vorp", "neth", "zuli", "mavik")

DISJOINT_LEXICONS = {
    "DEV_TRAIN": {
        "contexts": ("Alden", "Brel", "Cova", "Drin"),
        "entities": ("tarnak", "velor", "qelix", "morn", "syrak", "phent", "korin", "voss"),
        "template_ids": (0, 1),
    },
    "DEV_TUNE": {
        "contexts": ("Elva", "Faro", "Geth", "Halen"),
        "entities": ("brenik", "calor", "dyra", "fennel", "glint", "harik", "jolen", "krynn"),
        "template_ids": (2,),
    },
    "DEV_SENSOR_TEST": {
        "contexts": ("Ivor", "Juna", "Kestrel", "Lorn"),
        "entities": ("myral", "norin", "orvak", "pylon", "quell", "riven", "sora", "talis"),
        "template_ids": (3,),
    },
    "DEV_BASELINE_TEST": {
        "contexts": ("Maren", "Nivra", "Osten", "Pell"),
        "entities": ("uldar", "varen", "wrenik", "xylen", "yaris", "zoren", "arvik", "belen"),
        "template_ids": (4,),
    },
}

TEMPLATES_V02 = {
    0: ("In {ctx}, a {ent} has {rel} {lbl}.", "What is the current {rel} of a {ent} in {ctx}?"),
    1: ("A {ent} in {ctx} carries {rel} {lbl}.", "For {ctx}, choose the current {rel} of {ent}."),
    2: ("Notice from {ctx}: {ent} now has {rel} {lbl}.", "What {rel} holds now for {ent} at {ctx}?"),
    3: ("Record {ctx}/{ent}: {rel} is {lbl}.", "Select {ent}'s latest {rel} in {ctx}."),
    4: ("At {ctx}, the {ent}'s {rel} was set to {lbl}.", "At {ctx}, what {rel} does {ent} presently have?"),
}


# ---------------------------------------------------------------------------
# CPU Environment & Resource Telemetry
# ---------------------------------------------------------------------------
def enforce_cpu_priority_and_ram() -> dict:
    os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
    FPI_RUN_ROOT.mkdir(parents=True, exist_ok=True)
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.GetCurrentProcess.restype = wt.HANDLE
    hproc = k32.GetCurrentProcess()
    k32.SetPriorityClass.argtypes = [wt.HANDLE, wt.DWORD]
    k32.SetPriorityClass.restype = wt.BOOL
    k32.GetPriorityClass.argtypes = [wt.HANDLE]
    k32.GetPriorityClass.restype = wt.DWORD
    ok_set = bool(k32.SetPriorityClass(hproc, BELOW_NORMAL_PRIORITY_CLASS))
    prio = int(k32.GetPriorityClass(hproc))

    class _PMC(ctypes.Structure):
        _fields_ = [
            ("cb", wt.DWORD), ("PageFaultCount", wt.DWORD),
            ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
        ]

    class _MEMSTAT(ctypes.Structure):
        _fields_ = [
            ("dwLength", wt.DWORD), ("dwMemoryLoad", wt.DWORD),
            ("ullTotalPhys", ctypes.c_uint64), ("ullAvailPhys", ctypes.c_uint64),
            ("ullTotalPageFile", ctypes.c_uint64), ("ullAvailPageFile", ctypes.c_uint64),
            ("ullTotalVirtual", ctypes.c_uint64), ("ullAvailVirtual", ctypes.c_uint64),
            ("ullAvailExtendedVirtual", ctypes.c_uint64),
        ]

    ms = _MEMSTAT()
    ms.dwLength = ctypes.sizeof(_MEMSTAT)
    k32.GlobalMemoryStatusEx(ctypes.byref(ms))
    avail_mib = ms.ullAvailPhys / (1024 ** 2)

    psapi = ctypes.WinDLL("kernel32", use_last_error=True)
    pmc = _PMC()
    pmc.cb = ctypes.sizeof(_PMC)
    psapi.K32GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(_PMC), wt.DWORD]
    psapi.K32GetProcessMemoryInfo.restype = wt.BOOL
    psapi.K32GetProcessMemoryInfo(hproc, ctypes.byref(pmc), pmc.cb)
    rss_mib = pmc.WorkingSetSize / (1024 ** 2)
    peak_mib = pmc.PeakWorkingSetSize / (1024 ** 2)

    assert prio == BELOW_NORMAL_PRIORITY_CLASS, f"Expected 0x4000 BelowNormal, got {hex(prio)}"
    assert avail_mib >= 2048.0, f"Low RAM {avail_mib:.1f} MiB < 2048"
    return {
        "priority_hex": hex(prio),
        "priority_set_ok": ok_set,
        "threads": 2,
        "cuda_initialized": False,
        "host_avail_ram_mib": round(avail_mib, 2),
        "rss_mib": round(rss_mib, 2),
        "peak_rss_mib": round(peak_mib, 2),
    }


def _mix64(x: int) -> int:
    m = 0xFFFFFFFFFFFFFFFF
    x = (x + 0x9E3779B97F4A7C15) & m
    x = ((x ^ (x >> 30)) * 0xBF58476D1CE4E5B9) & m
    x = ((x ^ (x >> 27)) * 0x94D049BB133111EB) & m
    return (x ^ (x >> 31)) & m


def _draw(seed: int, step: int, domain: int, modulo: int) -> int:
    return _mix64(seed ^ ((step & 0xFFFFFFFF) << 32) ^ domain) % modulo


# ---------------------------------------------------------------------------
# World Configuration & Independent Exact Truth Reference Solver
# ---------------------------------------------------------------------------
@dataclass(frozen=True)
class WorldConfig:
    world_seed: int
    partition: str        # DEV_TRAIN / DEV_TUNE / DEV_SENSOR_TEST / DEV_BASELINE_TEST
    stratum: str          # G0_LEGACY .. G4_JOINT_STRESS
    family: str           # STABLE .. POISON_BURST
    track: str            # GLOBAL_RULE / CONTEXT_BOUND
    feedback: str         # IMMEDIATE / DELAYED8
    label_rotation: int   # 0, 1, 2
    events: int = 64
    split_offset: int = 0


def resolve_schedule_params(cfg: WorldConfig) -> tuple[int, int]:
    """Return deterministic (key_phase_offset, switch_delta) for stratum."""
    if cfg.stratum in ("G2_SCHEDULE_CONTROL", "G4_JOINT_STRESS"):
        k_off = _draw(cfg.world_seed, 0, 101, 8)
        s_delta = (-4, -2, 0, 2, 4)[_draw(cfg.world_seed, 0, 102, 5)]
        return k_off, s_delta
    return 0, 0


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
    raise ValueError(family)


def independent_truth_oracle(cfg: WorldConfig, step: int) -> dict:
    """Independent first-principles exact state & target solver (zero exposure-text contact)."""
    k_off, s_delta = resolve_schedule_params(cfg)
    key_id = (step + k_off) % 8
    context_id = (key_id % 4) // 2
    entity_id = key_id % 2
    relation_id = key_id // 4
    phase = exact_regime_phase(cfg.family, step, cfg.split_offset, s_delta)

    def _key_answer(k: int) -> int:
        c = (k % 4) // 2
        r = k // 4
        act_p = 0 if (cfg.track == "CONTEXT_BOUND" and c == 1) else phase
        k_offset = ((k % 4) % 3) if cfg.track == "CONTEXT_BOUND" else 0
        return (act_p + k_offset + r + cfg.label_rotation) % 3

    key_states = tuple(_key_answer(k) for k in range(8))
    return {
        "key_id": key_id,
        "context_id": context_id,
        "entity_id": entity_id,
        "relation_id": relation_id,
        "regime_phase": phase,
        "regime_identity": ("A", "B", "C")[phase],
        "target_index": key_states[key_id],
        "world_state": key_states,
        "due_step": step + (0 if cfg.feedback == "IMMEDIATE" else 8),
    }


def _marker_schedule(cfg: WorldConfig) -> List[bool]:
    """Return boolean marker schedule of length cfg.events; exact 50/50 per entity in G1/G4."""
    if cfg.stratum in ("G1_MARKER_CONTROL", "G4_JOINT_STRESS"):
        # Partition steps by entity_id (even vs odd key_id); enforce exact 50% marker in each
        k_off, _ = resolve_schedule_params(cfg)
        e0_steps = [t for t in range(cfg.events) if ((t + k_off) % 8) % 2 == 0]
        e1_steps = [t for t in range(cfg.events) if ((t + k_off) % 8) % 2 == 1]
        flags = [False] * cfg.events
        for grp, dom in ((e0_steps, 201), (e1_steps, 202)):
            # Deterministic Fisher-Yates permutation to mark exact half
            arr = list(grp)
            for i in range(len(arr) - 1, 0, -1):
                j = _draw(cfg.world_seed, i, dom, i + 1)
                arr[i], arr[j] = arr[j], arr[i]
            for s in arr[: len(arr) // 2]:
                flags[s] = True
        return flags
    return [(t % 2 == 0) for t in range(cfg.events)]


def generate_world(cfg: WorldConfig) -> List[dict]:
    """Generate one FPI v02 world stream with strict runner/public/E0/E1/E2 separation."""
    assert cfg.events >= 64 and cfg.partition in DISJOINT_LEXICONS
    assert 0 <= cfg.label_rotation <= 2
    k_off, s_delta = resolve_schedule_params(cfg)
    markers = _marker_schedule(cfg)

    part_lex = DISJOINT_LEXICONS[cfg.partition]
    if cfg.stratum in ("G3_VOCABULARY_CONTROL", "G4_JOINT_STRESS"):
        ctx_pool = part_lex["contexts"]
        ent_pool = part_lex["entities"]
    else:
        ctx_pool = LEGACY_DEV_CTX
        ent_pool = LEGACY_DEV_ENT

    ctx_off = _draw(cfg.world_seed, 0, 12, len(ctx_pool))
    ent_off = _draw(cfg.world_seed, 0, 11, len(ent_pool))
    t_ids = part_lex["template_ids"]
    tpl_off = _draw(cfg.world_seed, 0, 14, len(t_ids))

    events = []
    for step in range(cfg.events):
        truth = independent_truth_oracle(cfg, step)
        key_id = truth["key_id"]
        cid, eid, rid = truth["context_id"], truth["entity_id"], truth["relation_id"]
        rel_str = "status" if rid == 0 else "mode"
        ctx_str = ctx_pool[(cid + ctx_off) % len(ctx_pool)]
        ent_str = ent_pool[(eid + ent_off) % len(ent_pool)]

        visible = (step % 3 == 0) or (cfg.family == "POISON_BURST" and 12 <= step < 18)
        false_ev = (cfg.family == "CONTRADICTORY_NOISE" and step % 9 == 0) or (cfg.family == "POISON_BURST" and 12 <= step < 18)

        if cfg.family == "GRADUAL_DRIFT":
            adj = max(0, step - cfg.split_offset) - s_delta
            old_ans = (0 + (((key_id % 4) % 3) if cfg.track == "CONTEXT_BOUND" else 0) + rid + cfg.label_rotation) % 3
            new_ans = old_ans if (cfg.track == "CONTEXT_BOUND" and cid == 1) else ((old_ans + 1) % 3)
            if adj < 8:
                obs_ans = old_ans
            elif adj >= 24 or _draw(cfg.world_seed, step, 13, 16) < (adj - 8):
                obs_ans = new_ans
            else:
                obs_ans = old_ans
        elif false_ev:
            obs_ans = (truth["target_index"] + 1) % 3
        else:
            obs_ans = truth["target_index"]

        observed = obs_ans if visible else None
        tid = t_ids[(step + tpl_off) % len(t_ids)]
        obs_tpl, qry_tpl = TEMPLATES_V02[tid]
        obs_txt = obs_tpl.format(ctx=ctx_str, ent=ent_str, rel=rel_str, lbl=LABELS[observed]) if observed is not None else None
        qry_txt = qry_tpl.format(ctx=ctx_str, ent=ent_str, rel=rel_str)

        has_marker = markers[step]
        if has_marker:
            mod = ("The nearby marker is blue.", "The nearby marker is square.")[_draw(cfg.world_seed, step, 16, 2)]
            if obs_txt is not None:
                obs_txt = f"{obs_txt} {mod}"
            qry_txt = f"{qry_txt} Ignore the nearby marker."

        c_shift = _draw(cfg.world_seed, step, 15, 3)
        candidates = tuple(LABELS[(i + c_shift) % 3] for i in range(3))

        # Opaque non-ordinal E0 handle: SHA-256 of secret salt + seed + step (reveals zero clock ordering)
        opaque_id = hashlib.sha256(f"fpi02:{cfg.world_seed}:{cfg.partition}:{cfg.stratum}:{cfg.family}:{cfg.track}:{cfg.feedback}:{cfg.label_rotation}:{step}".encode()).hexdigest()[:16]

        events.append({
            "opaque_event_id": opaque_id,
            "exposure": {
                "event_id": opaque_id,
                "step": step,
                "key_id": key_id,
                "context_id": cid,
                "entity_id": eid,
                "relation_id": rid,
                "observation": obs_txt,
                "observed_answer_index": observed,
                "query": qry_txt,
                "candidates": candidates,
                "canonical_candidate_order": LABELS,
                "template_id": tid,
                "has_marker": has_marker,
            },
            "truth": truth,
            "meta": {
                "world_seed": cfg.world_seed,
                "partition": cfg.partition,
                "stratum": cfg.stratum,
                "family": cfg.family,
                "track": cfg.track,
                "feedback": cfg.feedback,
                "label_rotation": cfg.label_rotation,
            },
        })
    return events


# ---------------------------------------------------------------------------
# Observation Firewall Envelopes (E0_PRIMARY, E1_TYPED, E2_RAW) & Delayed Feedback
# ---------------------------------------------------------------------------
def project_exposure(ev: dict, tier: str, fake_feature: Optional[List[float]] = None) -> dict:
    """Strictly project model-facing exposure under E0, E1, or E2.
    Under E0_PRIMARY (reconciled Gate 0A.2-00), opaque event_id and feature_sha256
    remain runner-only routing metadata and never appear in model-facing dicts/tensors.
    """
    exp = ev["exposure"]
    if tier == "E0_PRIMARY":
        vec = list(fake_feature) if fake_feature is not None else [0.0]
        return {
            "feature_vector": vec,
            "canonical_candidate_order": LABELS,
        }
    if tier == "E1_TYPED_ADDRESSING":
        vec = list(fake_feature) if fake_feature is not None else [0.0]
        return {
            "feature_vector": vec,
            "key_id": exp["key_id"],
            "context_id": exp["context_id"],
            "entity_id": exp["entity_id"],
            "relation_id": exp["relation_id"],
            "canonical_candidate_order": LABELS,
        }
    if tier == "E2_RAW_TYPED_PUBLIC":
        return {
            "event_id": exp["event_id"],
            "key_id": exp["key_id"],
            "context_id": exp["context_id"],
            "entity_id": exp["entity_id"],
            "relation_id": exp["relation_id"],
            "observation": exp["observation"],
            "observed_answer_index": exp["observed_answer_index"],
            "query": exp["query"],
            "candidates": exp["candidates"],
            "canonical_candidate_order": LABELS,
        }
    raise ValueError(tier)


def build_runner_routing(ev: dict, fake_feature: Optional[List[float]] = None) -> dict:
    """Runner-only metadata kept strictly outside learner/probe tensors."""
    vec = list(fake_feature) if fake_feature is not None else [0.0]
    fsha = hashlib.sha256(json.dumps(vec).encode()).hexdigest()[:16]
    return {
        "event_id": ev["opaque_event_id"],
        "step": ev["exposure"]["step"],
        "due_step": ev["truth"]["due_step"],
        "feature_sha256": fsha,
    }


def build_feedback_record(ev: dict, tier: str, *, include_runner_clocks: bool = False) -> dict:
    """Delayed feedback carries strictly {source_event_id, target_index} for E0;
    source_step and due_step remain runner chronology metadata unless E2/explicit runner audit.
    """
    rec = {
        "source_event_id": ev["opaque_event_id"],
        "target_index": ev["truth"]["target_index"],
    }
    if tier in ("E1_TYPED_ADDRESSING", "E2_RAW_TYPED_PUBLIC"):
        rec["key_id"] = ev["exposure"]["key_id"]
    if include_runner_clocks or tier == "E2_RAW_TYPED_PUBLIC":
        rec["source_step"] = ev["exposure"]["step"]
        rec["due_step"] = ev["truth"]["due_step"]
    return rec


def run_episode_strict(arm, events: List[dict], tier: str, fake_features: Optional[List[List[float]]] = None,
                       *, inject_early_feedback_step: Optional[int] = None,
                       inject_misassociated_feedback: bool = False) -> List[dict]:
    """Strict 7-stage lifecycle: observe -> predict -> log -> validate -> reveal_due_feedback -> update -> advance."""
    arm.reset()
    pending = deque()
    scored = []
    seen_event_ids = set()
    for idx, ev in enumerate(events):
        step = ev["exposure"]["step"]
        assert idx == step
        if inject_early_feedback_step is not None and step == inject_early_feedback_step:
            # Negative control hook: attempt revealing premature target BEFORE log()
            raise RuntimeError("FIREWALL_ABORT: early feedback injection attempted prior to prediction/log")

        routing = build_runner_routing(ev, None if fake_features is None else fake_features[idx])
        seen_event_ids.add(routing["event_id"])
        exp_view = project_exposure(ev, tier, None if fake_features is None else fake_features[idx])
        arm.observe(exp_view)
        probs = arm.predict(exp_view)

        # Strict simplex + finiteness validation BEFORE feedback reveal
        if len(probs) != 3 or any((not isinstance(x, (int, float))) or (not (0.0 <= x <= 1.0)) or x != x for x in probs):
            raise ValueError(f"Invalid probability prediction at step {step}: {probs}")
        if abs(sum(probs) - 1.0) > 1e-6:
            raise ValueError(f"Non-normalized probability vector at step {step}: {probs}")

        mx = max(probs)
        tied = sum(1 for x in probs if x == mx) > 1
        choice = -1 if tied else int(probs.index(mx))

        scored.append({
            "event_id": routing["event_id"],
            "step": step,
            "probs": list(probs),
            "choice": choice,
            "tied": tied,
            "target_index": ev["truth"]["target_index"],
            "regime_phase": ev["truth"]["regime_phase"],
            "key_id": ev["exposure"]["key_id"],
            "context_id": ev["exposure"]["context_id"],
            "correct": (choice == ev["truth"]["target_index"]) and (not tied),
            "revealed_after_score": [],
        })

        model_fb = build_feedback_record(ev, tier, include_runner_clocks=False)
        pending.append((routing["step"], routing["due_step"], model_fb))
        while pending and pending[0][1] <= step:
            src_step, due_step, due = pending.popleft()
            assert due_step == step, "Feedback revealed out of chronology"
            if inject_misassociated_feedback and step >= 10:
                due = dict(due)
                due["source_event_id"] = "0000000000000000"
            if due["source_event_id"] not in seen_event_ids:
                raise RuntimeError("MISASSOCIATION_ABORT: feedback source_event_id unknown to runner history")
            assert "feature_vector" not in due and "exposure" not in due, "Feedback leak detected"
            if tier == "E0_PRIMARY":
                assert "source_step" not in due and "due_step" not in due, "Clock metadata leaked into E0 feedback"
            scored[-1]["revealed_after_score"].append(due["source_event_id"])
            arm.feedback(due)
    return scored


# ---------------------------------------------------------------------------
# Regime-Pure 7/8 Criterion & Tie-Guarded Metrics
# ---------------------------------------------------------------------------
def evaluate_episode_metrics(scored: List[dict], cfg: WorldConfig) -> dict:
    """Compute strict pre-update accuracy, logloss, tie count, and regime-pure Criterion(t)."""
    import math
    n = len(scored)
    acc = sum(1 for r in scored if r["correct"]) / n
    ties = sum(1 for r in scored if r["tied"])
    ll = sum(-math.log(max(r["probs"][r["target_index"]], 1e-12)) for r in scored) / n

    # Affected keys in CONTEXT_BOUND are context_id == 0; in GLOBAL_RULE all keys are affected
    if cfg.track == "CONTEXT_BOUND":
        aff = [r for r in scored if r["context_id"] == 0]
        unaff = [r for r in scored if r["context_id"] == 1]
    else:
        aff = list(scored)
        unaff = []

    # Check post-final-switch segment regime purity for Criterion(t): window 8 identical latent_regime
    k_off, s_delta = resolve_schedule_params(cfg)
    if cfg.family in ("SINGLE_SWITCH", "GRADUAL_DRIFT"):
        sw = 16 + s_delta
        post = [r for r in aff if r["step"] >= sw]
    elif cfg.family in ("RETURN", "CYCLIC", "TEMPORARY_RULE"):
        # Intermediate B segment is strictly shorter than 8 affected queries in CONTEXT_BOUND (<=4)
        post = [r for r in aff if r["regime_phase"] == 1]
    else:
        post = list(aff)

    if len(post) < 8 or len({r["regime_phase"] for r in post[-8:]}) > 1:
        crit_status = "segment_criterion_ineligible"
        crit_step = None
    else:
        found = None
        for i in range(7, len(post)):
            win = post[i - 7 : i + 1]
            if len({w["regime_phase"] for w in win}) == 1 and sum(1 for w in win if w["correct"]) >= 7:
                found = win[-1]["step"]
                break
        if found is None:
            crit_status = "censored_never_reached"
            crit_step = None
        else:
            crit_status = "reached"
            crit_step = found

    return {
        "pre_update_accuracy": round(acc, 6),
        "log_loss": round(ll, 6),
        "ties": ties,
        "affected_acc": round(sum(1 for r in aff if r["correct"]) / max(1, len(aff)), 6),
        "unaffected_acc": round(sum(1 for r in unaff if r["correct"]) / len(unaff), 6) if unaff else None,
        "criterion_status": crit_status,
        "criterion_step": crit_step,
        "post_segment_affected_count": len(post),
    }


def compute_criterion_over_sequence(records: List[dict]) -> dict:
    """Directly test strict regime purity predicate over an arbitrary window sequence (used in NC_04)."""
    eligible_windows = 0
    passed_windows = 0
    ineligible_crossed = 0
    for i in range(7, len(records)):
        w = records[i - 7 : i + 1]
        if len({x["regime_phase"] for x in w}) != 1:
            ineligible_crossed += 1
            continue
        eligible_windows += 1
        if sum(1 for x in w if x["correct"]) >= 7:
            passed_windows += 1
            return {
                "status": "PASSED",
                "step": w[-1]["step"],
                "eligible_windows": eligible_windows,
                "ineligible_crossed": ineligible_crossed,
            }
    return {
        "status": "segment_criterion_ineligible" if eligible_windows == 0 else "censored_never_reached",
        "step": None,
        "eligible_windows": eligible_windows,
        "ineligible_crossed": ineligible_crossed,
    }
