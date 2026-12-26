# Victy Omega Backplane — Strict Two-Phase Deterministic Tick (W3 -> W1 -> W2 -> W0) + Internal Contradiction Echo!
from __future__ import annotations

from dataclasses import dataclass, field

from ..tile_w0_spine import w0_spine as w0
from ..tile_w1_brood import w1_brood as w1
from ..tile_w2_jester import w2_jester as w2
from ..tile_w3_child import w3_child as w3
from ..victy_bus import bus


@dataclass
class Victy_Golden_Ledger:
    cost_billed: list[int] = field(default_factory=lambda: [0, 0, 0, 0, 0])
    calls: list[int] = field(default_factory=lambda: [0, 0, 0, 0, 0])
    alerts: list[int] = field(default_factory=lambda: [0, 0, 0, 0, 0])


@dataclass
class Victy_Organism:
    mother: bus.Mother_Constitutional_State
    mother_sha_pre: bytes
    mother_sha_post: bytes
    tile_authority_mask: int
    warp_gen: int
    total_cost: int
    ticks: int
    prev_internal_contra: bool
    ledger: Victy_Golden_Ledger
    t_spine: w0.W0_Spine_State
    t_brood: w1.W1_Brood_State
    t_jester: w2.W2_Jester_State
    t_child: w3.W3_Child_State


def victy_init(
    mother: bus.Mother_Constitutional_State,
    cap: bus.Childhood_Capsule_64,
    mem_cap: int,
    use_path_hist: bool,
    seed: int,
    auth_mask: int = bus.VICTY_MASK_DEFAULT,
) -> Victy_Organism:
    m_copy = mother.copy()
    return Victy_Organism(
        mother=m_copy,
        mother_sha_pre=bus.victy_mother_sha256(m_copy),
        mother_sha_post=b"",
        tile_authority_mask=auth_mask & bus.U16_MASK,
        warp_gen=0,
        total_cost=0,
        ticks=0,
        prev_internal_contra=False,
        ledger=Victy_Golden_Ledger(),
        t_spine=w0.w0_init(mem_cap, use_path_hist, seed),
        t_brood=w1.w1_init(cap.bias_packed, cap.lineage_tag),
        t_jester=w2.w2_init(cap.lineage_tag & bus.U32_MASK),
        t_child=w3.w3_init(cap),
    )


def victy_step(org: Victy_Organism, tick: int, obs: bus.Victy_Obs, last_cont: bool) -> bus.Victy_Cmd:
    org.ticks = tick
    sig_contrad = 1 if (last_cont or org.prev_internal_contra) else 0
    sig_word = (
        (sig_contrad & 0xFF)
        | ((org.t_spine.mem_used & 0xFF) << 8)
        | ((org.t_spine.wait_streak & 0xFF) << 16)
        | (((1 if obs.rev_blocked else 0) & 0xFF) << 24)
    )
    frame = bus.Omega_Seam_Frame_64(
        tick=tick,
        warp_gen=org.warp_gen,
        obs_key=org.t_spine.last_obs_key,
        signal_word=sig_word,
        mask_bits=org.tile_authority_mask,
        obs_tag=obs.obs_tag,
        ledger_cost=org.total_cost & bus.U32_MASK,
        last_cost=obs.last_cost,
        last_delta=obs.last_delta,
    )

    eff_bias = org.mother.mother_baseline_th
    eff_skills = [0, 0, 0, 0]
    eff_cnt = 0
    eff_faculty = 0

    if (org.tile_authority_mask & bus.VICTY_MASK_W3_CHILD) != 0:
        p3 = w3.w3_propose(org.t_child, frame)
        org.ledger.calls[3] += 1
        org.ledger.cost_billed[3] += p3.cost_billed
        if (p3.flags & bus.VICTY_PROP_HAS_CAPS) != 0:
            eff_bias = p3.bias_packed
            eff_skills = p3.skill_slots
            eff_cnt = p3.skill_cnt
            eff_faculty = p3.faculty_flags
    if (org.tile_authority_mask & bus.VICTY_MASK_W1_BROOD) != 0:
        p1 = w1.w1_propose(org.t_brood, frame, eff_bias)
        org.ledger.calls[1] += 1
        org.ledger.cost_billed[1] += p1.cost_billed
        if (p1.flags & bus.VICTY_PROP_HAS_BIAS) != 0:
            eff_bias = p1.bias_packed
    else:
        eff_bias = org.mother.mother_baseline_th
    if (org.tile_authority_mask & bus.VICTY_MASK_W2_JESTER) != 0:
        p2 = w2.w2_propose(org.t_jester, frame)
        org.ledger.calls[2] += 1
        org.ledger.cost_billed[2] += p2.cost_billed
        if (p2.flags & bus.VICTY_PROP_SEED_ALERT) != 0:
            org.ledger.alerts[2] += 1
    cmd = bus.Victy_Cmd(kind=bus.ACT_STILLNESS, port=0)
    org.prev_internal_contra = False
    if (org.tile_authority_mask & bus.VICTY_MASK_W0_SPINE) != 0:
        p0 = w0.w0_propose(org.t_spine, frame, obs, eff_bias, eff_skills, eff_cnt, eff_faculty, last_cont)
        org.ledger.calls[0] += 1
        org.ledger.cost_billed[0] += p0.cost_billed
        if (p0.flags & bus.VICTY_PROP_HAS_CMD) != 0:
            cmd = bus.Victy_Cmd(kind=p0.action_kind, port=p0.port)
        org.prev_internal_contra = (p0.flags & bus.VICTY_PROP_CONTRAD_ECHO) != 0
        if (org.tile_authority_mask & bus.VICTY_MASK_W3_CHILD) != 0:
            w3.w3_commit_feedback(org.t_child, p0.skill_push, (p0.flags & bus.VICTY_PROP_INC_MOLT) != 0)
    else:
        org.t_spine.stillness_ticks += 1
        if (org.tile_authority_mask & bus.VICTY_MASK_W3_CHILD) != 0:
            w3.w3_commit_feedback(org.t_child, 0, False)
    return cmd


def victy_verify_mother(org: Victy_Organism) -> bool:
    org.mother_sha_post = bus.victy_mother_sha256(org.mother)
    return org.mother_sha_pre == org.mother_sha_post
