# Tile Omega-2 · Jester Court & Shock Echo (ZERO sibling tile imports — imports ONLY victy_bus!)
from __future__ import annotations

from dataclasses import dataclass, field

from ..victy_bus import bus


@dataclass
class Shock_Echo_State_32:
    last_cleared_tick: list[int] = field(default_factory=lambda: [0, 0, 0, 0])
    last_det_tick: int = 0
    last_det_dep: int = 0
    last_det_slot: int = -1
    horizon_ticks: int = 16
    osc_score: list[int] = field(default_factory=lambda: [0, 0, 0, 0])
    flags: int = 0


@dataclass
class Warper_Guard_Desc_32:
    digest_64: int = 0
    ops_billed: int = 0
    guard_id: int = 0
    popcnt_bits: int = 0
    hom_verified: int = 0
    transform_kind: int = 0
    recover_verified: int = 0
    flags: int = 0


@dataclass
class Eighth_Chair_State_256:
    roster_wins: list[int] = field(default_factory=lambda: [0] * 28)
    roster_tries: list[int] = field(default_factory=lambda: [0] * 28)
    role_wins: list[int] = field(default_factory=lambda: [0] * 7)
    role_tries: list[int] = field(default_factory=lambda: [0] * 7)
    role_comp: list[int] = field(default_factory=lambda: [0] * 7)
    sentinel_cursor: int = 0
    sentinel_audits: int = 0
    total_tasks: int = 0
    active_mask: int = 0
    flags: int = 0


@dataclass
class Question_Seed_16:
    distinction_kind: int = 0
    arity_hint: int = 0
    domain_axis: int = 0
    severity_class: int = 0
    priority_weight: int = 0
    expiry_eps: int = 0
    lineage_tag: int = 0
    flags: int = 0


@dataclass
class W2_Jester_State:
    incarnation: int = 1
    policy_id: int = 0xAE02_0001
    shock: Shock_Echo_State_32 = field(default_factory=Shock_Echo_State_32)
    warper: Warper_Guard_Desc_32 = field(default_factory=Warper_Guard_Desc_32)
    chair: Eighth_Chair_State_256 = field(default_factory=Eighth_Chair_State_256)
    seed: Question_Seed_16 = field(default_factory=Question_Seed_16)


def w2_init(lineage_tag: int) -> W2_Jester_State:
    st = W2_Jester_State()
    st.seed.lineage_tag = lineage_tag & bus.U32_MASK
    return st


def w2_propose(st: W2_Jester_State, frame: bus.Omega_Seam_Frame_64) -> bus.Omega_Tile_Proposal_64:
    prop = bus.Omega_Tile_Proposal_64(src_tile_id=bus.TILE_W2_JESTER, warp_gen=frame.warp_gen, molt_slot=-1)
    st.chair.total_tasks += 1
    contrad = (frame.signal_word & 0xFF) != 0
    rev_blk = ((frame.signal_word >> 24) & 0xFF) != 0
    if contrad or rev_blk:
        st.shock.last_det_tick = frame.tick
        slot = frame.tick & 3
        st.shock.last_det_slot = slot
        st.shock.osc_score[slot] = (st.shock.osc_score[slot] + 1) & bus.U8_MASK
        st.seed.distinction_kind = 2 if rev_blk else 1
        st.seed.severity_class = (st.seed.severity_class + 1) & bus.U8_MASK
        st.seed.priority_weight = (st.seed.priority_weight + 1) & bus.U16_MASK
        prop.molt_slot = slot
        prop.flags |= bus.VICTY_PROP_SEED_ALERT
        prop.cost_billed = 1
    return prop
