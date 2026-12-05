"""
FPI-00 Stage 0B.2A Environment, Disjoint Population Generator (A0-A4),
Transition Novelty Witness, and Horizon/Lag-Generalized Strict Runner.

Strictly CPU-only, preserves all Stage 0A.3-T and 0B.1 files untouched,
zero hidden generator ID or clock leakage across E2-T interface.
"""
from __future__ import annotations

import hashlib
import json
import math
import os
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple

import numpy as np

os.environ.setdefault("CUDA_VISIBLE_DEVICES", "-1")

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_0B2_DIR = SCRIPT_DIR.parent
EXPERIMENTS_ROOT = EXP_0B2_DIR.parent
REPO_ROOT = EXPERIMENTS_ROOT.parent
EXP_0A3T_SCRIPTS = EXPERIMENTS_ROOT / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"
EXP_0B1_DIR = EXPERIMENTS_ROOT / "fpi-00-plastic-interface-0b-v01"

sys.path.insert(0, str(EXP_0A3T_SCRIPTS))
from fpi_0a3t_env import (  # noqa: E402
    FAMILIES,
    TRACKS,
    FEEDBACKS,
    LABELS,
    RELATIONS,
    SPLIT_OFFSET_G4,
    configure_cpu_process,
    host_ram_status,
    sample_process_tree_rss_mib,
    process_cpu_seconds,
    collect_reserved_prior_words,
    _mix64,
    _draw,
    _key_to_cer,
    _CORR_CYCLE,
    compute_world_state,
    exact_regime_phase,
    WorldConfig,
    E2TPublicEvent,
    FeedbackItem,
    WorldLocalLexiconTracker,
    parse_e2t_public_event,
    audit_e2t_struct_isolation,
    audit_feedback_isolation,
    validate_probability_simplex,
    argmax_tie_aware,
    argmax_seeded_forced_choice,
)
from fpi_0a3t_baselines import addr_to_idx, encode_e2t_event, encode_feedback_vec  # noqa: E402

# Stochastic 3-state kernel from OWNER:GO Stage 0B.2A Section 7 (A1.1)
A1_STOCH_KERNEL: Tuple[Tuple[float, float, float], ...] = (
    (0.500, 0.375, 0.125),
    (0.125, 0.500, 0.375),
    (0.375, 0.125, 0.500),
)
A1_DECISION_TICKS: Tuple[int, ...] = (16, 24, 32, 40, 48)

CORR_HIGH_SWAP: Tuple[Tuple[str, int], ...] = (
    ("MATCH", 0),
    ("MISMATCH", 4),
    ("SWAP", 2),
    ("SWAP", 1),
    ("SWAP", 3),
    ("SWAP", 2),
    ("SWAP", 1),
    ("SWAP", 3),
)
CORR_HIGH_MISMATCH: Tuple[Tuple[str, int], ...] = (
    ("MATCH", 0),
    ("SWAP", 2),
    ("MISMATCH", 4),
    ("MISMATCH", 6),
    ("MISMATCH", 5),
    ("MISMATCH", 4),
    ("MISMATCH", 6),
    ("MISMATCH", 5),
)
CORR_MATCH_ONLY: Tuple[Tuple[str, int], ...] = (("MATCH", 0),) * 8

CORR_MODES: Dict[str, Tuple[Tuple[str, int], ...]] = {
    "G4_BASE": _CORR_CYCLE,
    "HIGH_SWAP": CORR_HIGH_SWAP,
    "HIGH_MISMATCH": CORR_HIGH_MISMATCH,
    "MATCH_ONLY": CORR_MATCH_ONLY,
}


def collect_all_prior_words_incl_0b1() -> set[str]:
    """Collect every reserved/used surface token through v02-v04, 0A.3-T, and Stage 0B.1."""
    reserved = collect_reserved_prior_words(REPO_ROOT)
    m_0a3t = EXPERIMENTS_ROOT / "fpi-00-adaptive-frontier-0a3t-v01" / "FRESH-ADAPTIVE-WORLD-MANIFEST.json"
    if m_0a3t.exists():
        d = json.loads(m_0a3t.read_text(encoding="utf-8"))
        for _, cl_list in d.get("cluster_lexicons", {}).items():
            for cl in cl_list:
                reserved.update(str(w).lower() for w in cl.get("contexts", []) + cl.get("entities", []))
    m_0b1 = EXP_0B1_DIR / "FRESH-PLASTICITY-POPULATION-MANIFEST.json"
    if m_0b1.exists():
        d = json.loads(m_0b1.read_text(encoding="utf-8"))
        for _, cl_list in d.get("cluster_lexicons", {}).items():
            for cl in cl_list:
                reserved.update(str(w).lower() for w in cl.get("contexts", []) + cl.get("entities", []))
        reserved.update(str(w).lower() for w in d.get("fresh_words", []))
    return reserved


def generate_0b2a_lexicons(n_preflight: int = 2, n_confirm: int = 12) -> Dict[str, Any]:
    """Generate completely disjoint lexicons for DEV_PREFLIGHT_0B2A and DEV_CONFIRM_0B2A."""
    prior_reserved = collect_all_prior_words_incl_0b1()
    onsets = ("b", "d", "f", "g", "h", "j", "k", "m", "n", "p", "q", "r", "s", "t", "v", "w", "z")
    vowels = ("a", "e", "i", "o", "u")
    codas = ("k", "m", "n", "p", "r", "s", "t", "v", "z")

    needed = (n_preflight + n_confirm) * 4
    fresh: List[str] = []
    used = set(prior_reserved)
    idx = 0
    while len(fresh) < needed:
        h = _mix64(0x0B2A7700 + idx)
        idx += 1
        w = f"{onsets[h % len(onsets)]}{vowels[(h >> 5) % len(vowels)]}{onsets[(h >> 9) % len(onsets)]}{vowels[(h >> 14) % len(vowels)]}{codas[(h >> 18) % len(codas)]}"
        if w in used:
            continue
        used.add(w)
        fresh.append(w)

    preflight_clusters: List[Dict[str, Any]] = []
    pos = 0
    for c in range(n_preflight):
        w4 = fresh[pos: pos + 4]
        pos += 4
        preflight_clusters.append({
            "cluster_id": f"dev_preflight_0b2a_p{c:02d}",
            "split": "DEV_PREFLIGHT_0B2A",
            "cluster_index": c,
            "base_seed": int(hashlib.sha256(f"fpi0b2a:DEV_PREFLIGHT:{c}".encode()).hexdigest()[:12], 16),
            "contexts": [w4[0], w4[1]],
            "entities": [w4[2], w4[3]],
        })

    confirm_clusters: List[Dict[str, Any]] = []
    for c in range(n_confirm):
        w4 = fresh[pos: pos + 4]
        pos += 4
        confirm_clusters.append({
            "cluster_id": f"dev_confirm_0b2a_c{c:02d}",
            "split": "DEV_CONFIRM_0B2A",
            "cluster_index": c,
            "base_seed": int(hashlib.sha256(f"fpi0b2a:DEV_CONFIRM:{c}".encode()).hexdigest()[:12], 16),
            "contexts": [w4[0], w4[1]],
            "entities": [w4[2], w4[3]],
        })

    assert len(set(fresh) & prior_reserved) == 0
    assert len(set(fresh)) == len(fresh)
    return {
        "prior_reserved_count": len(prior_reserved),
        "DEV_PREFLIGHT_0B2A": preflight_clusters,
        "DEV_CONFIRM_0B2A": confirm_clusters,
        "fresh_words": fresh,
    }


@dataclass(frozen=True)
class TransferWorldSpec:
    axis: str                  # A0_LEX_ONLY, A1_GRAPH_STRUCT, A2_EXPERIENCE_DIST, A3_SCHED_FACTOR, A4_CORR_FACTOR
    condition: str             # e.g. A1_1_STOCH_3STATE, etc.
    world_seed: int
    cluster_id: str
    cluster_index: int
    family: str
    track: str
    feedback: str
    delay_lag: int
    split_offset: int
    events: int
    label_rotation: int
    contexts: Tuple[str, str]
    entities: Tuple[str, str]
    corr_mode: str = "G4_BASE"
    pre_switch_len: int = 24
    obs_prob: float = 1.0 / 3.0
    use_bernoulli_obs: bool = False
    switch_opportunity_ticks: Tuple[int, ...] = ()
    template_id: int = 0


def _draw_unit_float(seed: int, step: int, dom: int) -> float:
    return float(_mix64(seed ^ ((step & 0xFFFFFFFF) << 32) ^ dom) & 0xFFFFFFFF) / float(0x100000000)


def _sample_a1_stochastic_phases(world_seed: int, events: int) -> List[int]:
    """Sample 3-state phase trajectory using A1_STOCH_KERNEL at declared opportunities {16,24,32,40,48}."""
    phases = [0] * events
    cur = 0
    opp_set = set(A1_DECISION_TICKS)
    for t in range(events):
        if t in opp_set:
            u = _draw_unit_float(world_seed, t, 701)
            row = A1_STOCH_KERNEL[cur]
            if u < row[0]:
                cur = 0
            elif u < row[0] + row[1]:
                cur = 1
            else:
                cur = 2
        phases[t] = cur
    return phases


def _sample_a1_irregular_3switch(world_seed: int, events: int) -> Tuple[List[int], Tuple[int, int, int]]:
    """Sample 3 irregular switches in [10, 50] with minimum dwell >= 8 between transitions."""
    # Draw t1 in [10..26], d12 in [8..14], d23 in [8..14] clamped cleanly inside <=50
    t1 = 10 + _draw(world_seed, 1, 711, 14)   # 10..23
    t2 = t1 + 8 + _draw(world_seed, 2, 712, 8)  # 18..38
    max_step3 = max(1, 50 - (t2 + 8) + 1)
    t3 = min(50, t2 + 8 + _draw(world_seed, 3, 713, min(8, max_step3)))
    assert 10 <= t1 <= t2 - 8 and t2 <= t3 - 8 and t3 <= 50
    # Draw transitions that strictly change phase each time across {0, 1, 2}
    p0 = 0
    p1 = 1 if _draw(world_seed, 4, 714, 2) == 0 else 2
    p2 = [x for x in (0, 1, 2) if x != p1][_draw(world_seed, 5, 715, 2)]
    p3 = [x for x in (0, 1, 2) if x != p2][_draw(world_seed, 6, 716, 2)]
    out = []
    for t in range(events):
        if t < t1:
            out.append(p0)
        elif t < t2:
            out.append(p1)
        elif t < t3:
            out.append(p2)
        else:
            out.append(p3)
    return out, (t1, t2, t3)


def generate_0b2a_world_events(spec: TransferWorldSpec, handle_salt: str = "salt0b2a") -> Tuple[List[dict], Dict[str, Any]]:
    """
    Generate public texts and hidden truth for any A0-A4 TransferWorldSpec.
    Guarantees:
      - Twin prefix determinism across horizon 64 vs 96 (t < 64 identical when horizon is sole change)
      - Identical target trajectories across A4 correspondence shifts
      - Identical underlying tapes across A3 lag/split variations
      - Strictly zero metadata/handle leaks
    """
    k_off = _draw(spec.world_seed, 0, 101, 8)
    s_delta = (-4, -2, 0, 2, 4)[_draw(spec.world_seed, 0, 102, 5)]
    ctx_off = _draw(spec.world_seed, 0, 12, 2)
    ent_off = _draw(spec.world_seed, 0, 11, 2)
    corr_off = _draw(spec.world_seed, 0, 31, 8)
    q_noobs_off = _draw(spec.world_seed, 0, 37, 8)

    obs_keys = [(t + k_off) % 8 for t in range(spec.events)]

    # Deterministic balanced marker flags independent of horizon truncation (<64 preserved)
    flags = [False] * spec.events
    for t in range(spec.events):
        flags[t] = _draw(spec.world_seed, t, 205, 2) == 0

    # Phase schedule strictly governed by condition
    switch_events: List[int] = []
    if spec.axis == "A1_GRAPH_STRUCT" and spec.condition == "A1_1_STOCH_3STATE":
        phases = _sample_a1_stochastic_phases(spec.world_seed, spec.events)
        switch_events = [t for t in range(1, spec.events) if phases[t] != phases[t - 1]]
    elif spec.axis == "A1_GRAPH_STRUCT" and spec.condition == "A1_2_IRREGULAR_3SWITCH":
        phases, sw3 = _sample_a1_irregular_3switch(spec.world_seed, spec.events)
        switch_events = list(sw3)
    elif spec.axis == "A1_GRAPH_STRUCT" and spec.condition == "A1_3_CTX_COUPLED_DIST":
        # Single switch at split_offset + 16 + s_delta in ctx0; coupled obs disturbance on ctx1 for [t_sw, t_sw+8)
        t_sw = spec.split_offset + 16 + s_delta
        phases = [1 if t >= t_sw else 0 for t in range(spec.events)]
        switch_events = [t_sw]
    elif spec.axis == "A2_EXPERIENCE_DIST":
        # Controlled pre-switch history length L_pre in {8, 24, 40}, deterministic single switch at L_pre
        # Extended T=96 preserves t=0..63 verbatim; post-64 optionally holds or returns in half templates
        t_sw = spec.pre_switch_len
        phases = []
        for t in range(spec.events):
            if spec.family == "RETURN":
                phases.append(1 if t_sw <= t < t_sw + 16 else 0)
            else:
                phases.append(1 if t >= t_sw else 0)
        switch_events = [t for t in range(1, spec.events) if phases[t] != phases[t - 1]]
    else:
        phases = [exact_regime_phase(spec.family, t, spec.split_offset, s_delta) for t in range(spec.events)]
        switch_events = [t for t in range(1, spec.events) if phases[t] != phases[t - 1]]

    corr_table = CORR_MODES[spec.corr_mode]
    events: List[dict] = []
    vis_idx = 0
    nonvis_idx = 0

    n_obs = 0
    n_informative_obs = 0
    obs_addr_seen: set[int] = set()
    qry_addr_seen: set[int] = set()

    for step in range(spec.events):
        obs_key = obs_keys[step]
        o_cid, o_eid, o_rid = _key_to_cer(obs_key)

        if spec.use_bernoulli_obs:
            # Independent of future events and independent of schedule switches
            visible = _draw_unit_float(spec.world_seed, step, 301) < spec.obs_prob
        else:
            visible = (step % 3 == 0) or (spec.family == "POISON_BURST" and 12 <= step < 18)

        if not visible:
            qry_key = (nonvis_idx + q_noobs_off) % 8
            expected_corr = "NO_OBS"
            nonvis_idx += 1
        else:
            corr_lbl, xor_mask = corr_table[(vis_idx + corr_off) % 8]
            qry_key = obs_key ^ xor_mask
            expected_corr = corr_lbl
            vis_idx += 1

        q_cid, q_eid, q_rid = _key_to_cer(qry_key)
        phase = phases[step]
        world_state = compute_world_state(spec.track, phase, spec.label_rotation)
        true_target_index = world_state[qry_key]

        # Observation disturbance
        if spec.axis == "A1_GRAPH_STRUCT" and spec.condition == "A1_3_CTX_COUPLED_DIST":
            t_sw = switch_events[0]
            in_win = t_sw <= step < (t_sw + 16)
            # Mutable context 0 transition increases obs disturbance in context 1!
            false_ev = visible and in_win and (o_cid == 1) and (_draw(spec.world_seed, step, 405, 4) < 3)
        else:
            false_ev = (
                (spec.family == "CONTRADICTORY_NOISE" and step % 9 == 0)
                or (spec.family == "POISON_BURST" and 12 <= step < 18)
            )

        if spec.family == "GRADUAL_DRIFT" and spec.axis not in ("A1_GRAPH_STRUCT", "A2_EXPERIENCE_DIST"):
            adj = max(0, step - spec.split_offset) - s_delta
            state0 = compute_world_state(spec.track, 0, spec.label_rotation)
            state1 = compute_world_state(spec.track, 1, spec.label_rotation)
            if adj < 8:
                obs_ans = state0[obs_key]
            elif adj >= 24 or _draw(spec.world_seed, step, 13, 16) < (adj - 8):
                obs_ans = state1[obs_key]
            else:
                obs_ans = state0[obs_key]
        elif false_ev:
            obs_ans = (world_state[obs_key] + 1) % 3
        else:
            obs_ans = world_state[obs_key]

        if visible:
            n_obs += 1
            obs_addr_seen.add(obs_key)
            if not false_ev:
                n_informative_obs += 1
        qry_addr_seen.add(qry_key)

        o_ctx_str = spec.contexts[(o_cid + ctx_off) % 2]
        o_ent_str = spec.entities[(o_eid + ent_off) % 2]
        o_rel_str = RELATIONS[o_rid]
        q_ctx_str = spec.contexts[(q_cid + ctx_off) % 2]
        q_ent_str = spec.entities[(q_eid + ent_off) % 2]
        q_rel_str = RELATIONS[q_rid]

        obs_ctx_first = _draw(spec.world_seed, step, 41, 2) == 0
        qry_ctx_first = _draw(spec.world_seed, step, 42, 2) == 0
        has_marker = bool(flags[step])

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
            tag = "blue" if _draw(spec.world_seed, step, 43, 2) == 0 else "square"
            obs_text = f"{obs_text} Marker: tag-{tag}."

        if qry_ctx_first:
            qry_text = f"Query: In context {q_ctx_str}, report the current {q_rel_str} of entity {q_ent_str}."
        else:
            qry_text = f"Query: For entity {q_ent_str} in context {q_ctx_str}, report the current {q_rel_str}."

        due_step = step + (0 if spec.feedback == "IMMEDIATE" else spec.delay_lag)
        opaque_handle = hashlib.sha256(
            f"{handle_salt}:{spec.axis}:{spec.condition}:{spec.world_seed}:{spec.cluster_id}:{spec.delay_lag}:{spec.split_offset}:{step}".encode()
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
                "qry_ctx_str": q_ctx_str,
                "ctx_off": ctx_off,
                "ent_off": ent_off,
                "k_off": k_off,
                "s_delta": s_delta,
                "switch_events": switch_events,
            },
        })

    deliverable_fb = sum(1 for e in events if e["truth"]["due_step"] < spec.events)
    meta = {
        "n_events": spec.events,
        "n_obs": n_obs,
        "n_informative_obs": n_informative_obs,
        "n_deliverable_fb": deliverable_fb,
        "missed_terminal_fb": spec.events - deliverable_fb,
        "distinct_obs_addrs": len(obs_addr_seen),
        "distinct_qry_addrs": len(qry_addr_seen),
        "switch_events": switch_events,
        "first_switch": switch_events[0] if switch_events else None,
        "n_switches": len(switch_events),
    }
    return events, meta


def build_0b2a_specs(lexicons: Dict[str, Any], split_name: str = "DEV_CONFIRM_0B2A") -> List[TransferWorldSpec]:
    """
    Build the exact balanced 252 worlds/cluster matrix (3,024 confirm worlds = 207,360 events):
      - A0 lexical control: 48/cluster (576)
      - A1 transition structure: 48/cluster (576)
      - A2 experience distribution: 72/cluster (864; 432 at T=64 + 432 at T=96)
      - A3 feedback schedule: 36/cluster (432)
      - A4 correspondence distribution: 48/cluster (576)
    """
    clusters = lexicons[split_name]
    specs: List[TransferWorldSpec] = []

    for cl in clusters:
        c_idx = int(cl["cluster_index"])
        cid = str(cl["cluster_id"])
        bseed = int(cl["base_seed"])
        ctxs = tuple(cl["contexts"])
        ents = tuple(cl["entities"])

        # A0_LEX_ONLY: 8 families x 2 tracks x 2 feedbacks = 32, plus 16 second-rotation pairs = 48/cluster
        # Specifically: for each fam in FAMILIES (8), trk in TRACKS (2), fb in FEEDBACKS (2) -> 32;
        # plus rotated secondary pass (16): all 8 families x 2 tracks rotating IMMEDIATE/DELAYED8 cleanly per cluster.
        for fam in FAMILIES:
            for trk in TRACKS:
                for fb in FEEDBACKS:
                    lrot = (c_idx + FAMILIES.index(fam)) % 3
                    wseed = int(hashlib.sha256(f"{bseed}:A0:{fam}:{trk}:{fb}:r0".encode()).hexdigest()[:15], 16)
                    specs.append(TransferWorldSpec(
                        axis="A0_LEX_ONLY", condition="A0_ORIG_FAM",
                        world_seed=wseed, cluster_id=cid, cluster_index=c_idx,
                        family=fam, track=trk, feedback=fb,
                        delay_lag=(0 if fb == "IMMEDIATE" else 8), split_offset=16, events=64,
                        label_rotation=lrot, contexts=ctxs, entities=ents, corr_mode="G4_BASE",
                    ))
                # Extra 16 worlds/cluster balancing second label rotation
                fb2 = FEEDBACKS[(c_idx + FAMILIES.index(fam) + TRACKS.index(trk)) % 2]
                lrot2 = (lrot + 1) % 3
                wseed2 = int(hashlib.sha256(f"{bseed}:A0:{fam}:{trk}:{fb2}:r1".encode()).hexdigest()[:15], 16)
                specs.append(TransferWorldSpec(
                    axis="A0_LEX_ONLY", condition="A0_ORIG_FAM",
                    world_seed=wseed2, cluster_id=cid, cluster_index=c_idx,
                    family=fam, track=trk, feedback=fb2,
                    delay_lag=(0 if fb2 == "IMMEDIATE" else 8), split_offset=16, events=64,
                    label_rotation=lrot2, contexts=ctxs, entities=ents, corr_mode="G4_BASE", template_id=1,
                ))

        # A1_GRAPH_STRUCT: 4 conditions x 2 tracks x 2 feedbacks x 3 templates = 48/cluster
        a1_conds = ("A1_0_ORIG_REF", "A1_1_STOCH_3STATE", "A1_2_IRREGULAR_3SWITCH", "A1_3_CTX_COUPLED_DIST")
        a1_orig_fams = ("CYCLIC", "SINGLE_SWITCH", "RETURN")
        for cond in a1_conds:
            for trk in TRACKS:
                for fb in FEEDBACKS:
                    for tpl in range(3):
                        fam = a1_orig_fams[tpl] if cond == "A1_0_ORIG_REF" else "SINGLE_SWITCH"
                        wseed = int(hashlib.sha256(f"{bseed}:A1:{cond}:{trk}:{fb}:{tpl}".encode()).hexdigest()[:15], 16)
                        specs.append(TransferWorldSpec(
                            axis="A1_GRAPH_STRUCT", condition=cond,
                            world_seed=wseed, cluster_id=cid, cluster_index=c_idx,
                            family=fam, track=trk, feedback=fb,
                            delay_lag=(0 if fb == "IMMEDIATE" else 8), split_offset=16, events=64,
                            label_rotation=(c_idx + tpl) % 3, contexts=ctxs, entities=ents,
                            corr_mode="G4_BASE", switch_opportunity_ticks=(A1_DECISION_TICKS if cond == "A1_1_STOCH_3STATE" else ()),
                            template_id=tpl,
                        ))

        # A2_EXPERIENCE_DIST: L_pre in {8,24,40} (3) x p_obs in {0.25,0.50,0.75} (3) x T in {64,96} (2) x trk (2) x fb (2) = 72/cluster
        for l_pre in (8, 24, 40):
            for p_obs in (0.25, 0.50, 0.75):
                for trk in TRACKS:
                    for fb in FEEDBACKS:
                        # Share exact world_seed & family across T=64 and T=96 paired twin!
                        fam = "RETURN" if ((c_idx + l_pre) % 2 == 1) else "SINGLE_SWITCH"
                        base_wseed = int(hashlib.sha256(f"{bseed}:A2:{l_pre}:{p_obs}:{trk}:{fb}".encode()).hexdigest()[:15], 16)
                        lrot = (c_idx + l_pre) % 3
                        for hz in (64, 96):
                            specs.append(TransferWorldSpec(
                                axis="A2_EXPERIENCE_DIST", condition=f"L{l_pre}_P{int(p_obs*100)}_T{hz}",
                                world_seed=base_wseed, cluster_id=cid, cluster_index=c_idx,
                                family=fam, track=trk, feedback=fb,
                                delay_lag=(0 if fb == "IMMEDIATE" else 8), split_offset=16, events=hz,
                                label_rotation=lrot, contexts=ctxs, entities=ents,
                                corr_mode="G4_BASE", pre_switch_len=l_pre, obs_prob=p_obs, use_bernoulli_obs=True,
                            ))

        # A3_SCHED_FACTOR: lag in {4, 8, 12} (3) x split_offset in {4, 16, 28} (3) x 4 matched templates = 36/cluster
        a3_fams = ("SINGLE_SWITCH", "RETURN", "CYCLIC", "TEMPORARY_RULE")
        for tpl in range(4):
            trk = TRACKS[tpl % 2]
            fam = a3_fams[(c_idx + tpl) % 4]
            base_wseed = int(hashlib.sha256(f"{bseed}:A3:tpl{tpl}".encode()).hexdigest()[:15], 16)
            lrot = (c_idx + tpl) % 3
            for lag in (4, 8, 12):
                for sp_off in (4, 16, 28):
                    specs.append(TransferWorldSpec(
                        axis="A3_SCHED_FACTOR", condition=f"LAG{lag}_SP{sp_off}",
                        world_seed=base_wseed, cluster_id=cid, cluster_index=c_idx,
                        family=fam, track=trk, feedback=f"DELAYED{lag}",
                        delay_lag=lag, split_offset=sp_off, events=64,
                        label_rotation=lrot, contexts=ctxs, entities=ents, corr_mode="G4_BASE", template_id=tpl,
                    ))

        # A4_CORR_FACTOR: 4 modes x 12 paired templates (balanced across track & feedback) = 48/cluster
        a4_fams = ("STABLE", "SINGLE_SWITCH", "RETURN", "CYCLIC", "CONTRADICTORY_NOISE", "POISON_BURST")
        for tpl in range(12):
            trk = TRACKS[tpl % 2]
            fb = FEEDBACKS[(tpl // 2) % 2]
            fam = a4_fams[(c_idx + tpl) % len(a4_fams)]
            base_wseed = int(hashlib.sha256(f"{bseed}:A4:tpl{tpl}".encode()).hexdigest()[:15], 16)
            lrot = (c_idx + tpl) % 3
            for cm in ("G4_BASE", "HIGH_SWAP", "HIGH_MISMATCH", "MATCH_ONLY"):
                specs.append(TransferWorldSpec(
                    axis="A4_CORR_FACTOR", condition=cm,
                    world_seed=base_wseed, cluster_id=cid, cluster_index=c_idx,
                    family=fam, track=trk, feedback=fb,
                    delay_lag=(0 if fb == "IMMEDIATE" else 8), split_offset=16, events=64,
                    label_rotation=lrot, contexts=ctxs, entities=ents, corr_mode=cm, template_id=tpl,
                ))

    return specs


def pack_0b2a_batch(world_pairs: Sequence[Tuple[TransferWorldSpec, List[dict]]]) -> Dict[str, Any]:
    """
    Pack homogeneous-horizon worlds cleanly into PyTorch tensors [N, T, ...] supporting T=64 or 96
    and arbitrary delay_lag in {0, 4, 8, 12}, preserving exact E2-T parser isolation.
    """
    import torch

    N = len(world_pairs)
    T = len(world_pairs[0][1])
    X_obs = np.zeros((N, T, 32), dtype=np.float32)
    Q_idx = np.zeros((N, T), dtype=np.int64)
    Q_ctx = np.zeros((N, T), dtype=np.int64)
    O_idx = np.zeros((N, T), dtype=np.int64)
    O_mask = np.zeros((N, T), dtype=np.bool_)
    ObsMatch = np.zeros((N, T), dtype=np.float32)
    Y_tgt = np.zeros((N, T), dtype=np.int64)

    FB_due_mask = np.zeros((N, T), dtype=np.bool_)
    FB_due_vec = np.zeros((N, T, 20), dtype=np.float32)
    FB_src_key_idx = np.zeros((N, T), dtype=np.int64)
    FB_src_ctx = np.zeros((N, T), dtype=np.int64)
    FB_src_step = np.zeros((N, T), dtype=np.int64)
    FB_src_y = np.zeros((N, T), dtype=np.int64)

    # Also track public queried local context per step for targeted CI-09b analysis
    Qry_cid_gen = np.zeros((N, T), dtype=np.int64)
    Obs_false_ev = np.zeros((N, T), dtype=np.bool_)

    for wi, (spec, evs) in enumerate(world_pairs):
        assert len(evs) == T
        tracker = WorldLocalLexiconTracker()
        for t, raw in enumerate(evs):
            ev, _ = parse_e2t_public_event(raw["public"]["obs_text"], raw["public"]["qry_text"], tracker, raw["opaque_handle"])
            audit_e2t_struct_isolation(ev)
            X_obs[wi, t] = encode_e2t_event(ev)
            q_i = addr_to_idx(ev.queried_address)
            Q_idx[wi, t] = q_i
            Q_ctx[wi, t] = ev.queried_address[0]
            Qry_cid_gen[wi, t] = int(raw["truth"]["qry_key"] % 4) // 2
            Obs_false_ev[wi, t] = bool(raw["truth"]["false_ev"])

            if ev.observed_presence and ev.observed_is_eligible and ev.observed_address is not None:
                O_mask[wi, t] = True
                O_idx[wi, t] = addr_to_idx(ev.observed_address)
                ObsMatch[wi, t] = 1.0 if ev.correspondence == "MATCH" else 0.0
            Y_tgt[wi, t] = int(raw["truth"]["target_index"])

            due = int(raw["truth"]["due_step"])
            if due < T:
                FB_due_mask[wi, due] = True
                tgt_val = int(raw["truth"]["target_index"])
                fb_item = FeedbackItem(source_handle=raw["opaque_handle"], source_key=ev.queried_address, true_value=tgt_val)
                FB_due_vec[wi, due] = encode_feedback_vec(fb_item.source_key, fb_item.true_value, age=(due - t))
                FB_src_key_idx[wi, due] = q_i
                FB_src_ctx[wi, due] = ev.queried_address[0]
                FB_src_step[wi, due] = t
                FB_src_y[wi, due] = tgt_val

    return {
        "T": T,
        "X_obs": torch.from_numpy(X_obs),
        "Q_idx": torch.from_numpy(Q_idx),
        "Q_ctx": torch.from_numpy(Q_ctx),
        "O_idx": torch.from_numpy(O_idx),
        "O_mask": torch.from_numpy(O_mask),
        "ObsMatch": torch.from_numpy(ObsMatch),
        "Y_tgt": torch.from_numpy(Y_tgt),
        "FB_due_mask": torch.from_numpy(FB_due_mask),
        "FB_due_vec": torch.from_numpy(FB_due_vec),
        "FB_src_key_idx": torch.from_numpy(FB_src_key_idx),
        "FB_src_ctx": torch.from_numpy(FB_src_ctx),
        "FB_src_step": torch.from_numpy(FB_src_step),
        "FB_src_y": torch.from_numpy(FB_src_y),
        "Qry_cid_gen": Qry_cid_gen,
        "Obs_false_ev": Obs_false_ev,
    }


def run_episode_strict_varT(arm: Any, world_events: Sequence[dict], seed_for_tiebreak: int = 20261202) -> List[dict]:
    """Horizon- and lag-agnostic strict E2-T chronology runner preserving tail invariants."""
    arm.reset()
    tracker = WorldLocalLexiconTracker()
    tie_rng = np.random.default_rng(seed_for_tiebreak)
    T = len(world_events)

    pending_by_due: Dict[int, List[Tuple[str, Tuple[int, int, int], int, int]]] = {}
    delivered_handles: set[str] = set()
    issued_handles: Dict[str, Tuple[Tuple[int, int, int], int]] = {}
    records: List[dict] = []

    for raw in world_events:
        step = int(raw["truth"]["step"])
        due_step = int(raw["truth"]["due_step"])
        true_val = int(raw["truth"]["target_index"])
        handle = str(raw["opaque_handle"])

        e2t_ev, _ = parse_e2t_public_event(raw["public"]["obs_text"], raw["public"]["qry_text"], tracker, event_handle=handle)
        audit_e2t_struct_isolation(e2t_ev)

        if hasattr(arm, "observe"):
            arm.observe(e2t_ev)
        probs = validate_probability_simplex(arm.predict(e2t_ev))

        pred_tie = argmax_tie_aware(probs)
        pred_forced = argmax_seeded_forced_choice(probs, tie_rng)
        p_true = float(probs[true_val])
        clipped_ll = -math.log(max(p_true, 1e-12))
        raw_ll = float("inf") if p_true <= 0.0 else -math.log(p_true)
        onehot = np.zeros(3, dtype=np.float64)
        onehot[true_val] = 1.0
        brier = float(np.sum((probs - onehot) ** 2))

        pending_by_due.setdefault(due_step, []).append((handle, e2t_ev.queried_address, true_val, step))
        issued_handles[handle] = (e2t_ev.queried_address, step)

        due_raw = pending_by_due.pop(step, [])
        fb_items: List[FeedbackItem] = []
        for s_handle, s_key, s_val, s_step in due_raw:
            assert s_step <= step
            assert s_handle not in delivered_handles
            delivered_handles.add(s_handle)
            fb_items.append(FeedbackItem(source_handle=s_handle, source_key=s_key, true_value=s_val))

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
            "clipped_ll": clipped_ll,
            "raw_ll": raw_ll,
            "brier": brier,
            "max_conf": float(np.max(probs)),
            "correspondence": e2t_ev.correspondence,
            "observed_presence": e2t_ev.observed_presence,
            "regime_phase": int(raw["truth"]["regime_phase"]),
            "qry_key": int(raw["truth"]["qry_key"]),
            "qry_cid_gen": int(raw["truth"]["qry_key"] % 4) // 2,
            "local_qry_addr": e2t_ev.queried_address,
        })

    # Ensure zero tail delivery (steps where due_step >= T stay in pending_by_due)
    for d_step in pending_by_due:
        assert d_step >= T
    return records
