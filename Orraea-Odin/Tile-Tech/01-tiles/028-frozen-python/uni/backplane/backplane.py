# Uni Omega Backplane — Strict Two-Phase Deterministic Tick (W3 -> W1 -> W2 -> W0) + Immutable Mother Anchor.
from __future__ import annotations

from dataclasses import dataclass, field

from ..tile_w0_spine import w0_spine as w0
from ..tile_w1_brood import w1_brood as w1
from ..tile_w2_jester import w2_jester as w2
from ..tile_w3_child import w3_child as w3
from ..uni_bus import bus


@dataclass
class Uni_Golden_Ledger:
    cost_billed: list[int] = field(default_factory=lambda: [0, 0, 0, 0, 0])
    calls: list[int] = field(default_factory=lambda: [0, 0, 0, 0, 0])
    alerts: list[int] = field(default_factory=lambda: [0, 0, 0, 0, 0])


@dataclass
class Uni_Organism:
    mother: bus.Mother_Constitutional_State
    mother_sha_pre: bytes
    mother_sha_post: bytes
    tile_authority_mask: int
    warp_gen: int
    total_cost: int
    ticks: int
    ledger: Uni_Golden_Ledger
    t_spine: w0.W0_Spine_State
    t_brood: w1.W1_Brood_State
    t_jester: w2.W2_Jester_State
    t_child: w3.W3_Child_State


def uni_init(
    mother: bus.Mother_Constitutional_State,
    cap: bus.Childhood_Capsule_64,
    mem_cap: int,
    seed: int,
    auth_mask: int = bus.UNI_MASK_DEFAULT,
) -> Uni_Organism:
    m_copy = mother.copy()
    return Uni_Organism(
        mother=m_copy,
        mother_sha_pre=bus.uni_mother_sha256(m_copy),
        mother_sha_post=b"",
        tile_authority_mask=auth_mask & bus.U16_MASK,
        warp_gen=0,
        total_cost=0,
        ticks=0,
        ledger=Uni_Golden_Ledger(),
        t_spine=w0.w0_init(cap.bias_packed, cap.skill_slots, cap.skill_cnt, mem_cap, seed),
        t_brood=w1.w1_init(cap.bias_packed, cap.lineage_tag),
        t_jester=w2.w2_init(cap.lineage_tag & bus.U32_MASK),
        t_child=w3.w3_init(cap),
    )


def uni_step(org: Uni_Organism, tick: int, obs: bus.Uni_Obs, last_contested: bool) -> bus.Uni_Cmd:
    org.ticks = tick
    sig_contrad = 1 if last_contested else 0
    sig_mem = org.t_spine.mem_used
    sig_yield = org.t_spine.wait_streak
    sig_rev = 1 if obs.rev_blocked else 0
    sig_word = (sig_contrad & 0xFF) | ((sig_mem & 0xFF) << 8) | ((sig_yield & 0xFF) << 16) | ((sig_rev & 0xFF) << 24)
    frame_flags = (
        (1 if obs.is_exit_here else 0)
        | (2 if obs.is_exit_open else 0)
        | (4 if obs.is_unrewarded else 0)
        | (8 if obs.has_piton else 0)
        | (16 if last_contested else 0)
    )
    frame = bus.Omega_Seam_Frame_64(
        tick=tick,
        warp_gen=org.warp_gen,
        obs_key=org.t_spine.last_obs_key,
        signal_word=sig_word,
        mask_bits=org.tile_authority_mask,
        obs_tag=obs.obs_tag,
        ledger_cost=org.total_cost & bus.U32_MASK,
        last_cost=obs.last_step_cost,
        last_delta=obs.last_delta_tag,
        flags=frame_flags,
    )

    eff_bias = org.mother.mother_baseline_th
    eff_skills = [0, 0, 0, 0]
    eff_cnt = 0
    eff_faculty = 0

    if (org.tile_authority_mask & bus.UNI_MASK_W3_CHILD) != 0:
        p3 = w3.w3_propose(org.t_child, frame)
        org.ledger.calls[3] += 1
        org.ledger.cost_billed[3] += p3.cost_billed
        if (p3.flags & bus.UNI_PROP_HAS_CAPS) != 0:
            eff_bias = p3.bias_packed
            eff_skills = p3.skill_slots
            eff_cnt = p3.skill_cnt
            eff_faculty = p3.faculty_flags

    if (org.tile_authority_mask & bus.UNI_MASK_W1_BROOD) != 0:
        p1 = w1.w1_propose(org.t_brood, frame, eff_bias)
        org.ledger.calls[1] += 1
        org.ledger.cost_billed[1] += p1.cost_billed
        if (p1.flags & bus.UNI_PROP_HAS_BIAS) != 0:
            eff_bias = p1.bias_packed
    else:
        eff_bias = org.mother.mother_baseline_th

    if (org.tile_authority_mask & bus.UNI_MASK_W2_JESTER) != 0:
        p2 = w2.w2_propose(org.t_jester, frame)
        org.ledger.calls[2] += 1
        org.ledger.cost_billed[2] += p2.cost_billed
        if (p2.flags & bus.UNI_PROP_SEED_ALERT) != 0:
            org.ledger.alerts[2] += 1

    cmd = bus.Uni_Cmd(kind=bus.ACT_WAIT_STILL, port=0)
    if (org.tile_authority_mask & bus.UNI_MASK_W0_SPINE) != 0:
        p0 = w0.w0_propose(org.t_spine, frame, obs, eff_bias, eff_skills, eff_cnt, eff_faculty, last_contested)
        org.ledger.calls[0] += 1
        org.ledger.cost_billed[0] += p0.cost_billed
        if (p0.flags & bus.UNI_PROP_HAS_CMD) != 0:
            cmd = bus.Uni_Cmd(kind=p0.action_kind, port=p0.port)
        if (org.tile_authority_mask & bus.UNI_MASK_W3_CHILD) != 0:
            w3.w3_commit_feedback(org.t_child, p0.skill_push, (p0.flags & bus.UNI_PROP_INC_MOLT) != 0)
    else:
        org.t_spine.stillness_ticks += 1
        if (org.tile_authority_mask & bus.UNI_MASK_W3_CHILD) != 0:
            w3.w3_commit_feedback(org.t_child, 0, False)
    return cmd


def uni_verify_mother(org: Uni_Organism) -> bool:
    org.mother_sha_post = bus.uni_mother_sha256(org.mother)
    return org.mother_sha_pre == org.mother_sha_post
