# Tile Omega-1 · Broodmother Regulatory (ZERO sibling tile imports — imports ONLY uni_bus!)
from __future__ import annotations

from dataclasses import dataclass, field

from ..uni_bus import bus


@dataclass
class Reg_Edge_4:
    knob_idx: int = 0
    sig_idx: int = 0
    coeff: int = 0
    op_kind: int = 0


@dataclass
class Genome_State_64:
    bias_packed: int = 0
    active_knobs: int = 8
    edge_count: int = 0
    flags: int = 2
    edges: list[Reg_Edge_4] = field(default_factory=lambda: [Reg_Edge_4() for _ in range(12)])
    lineage_digest: int = 0


@dataclass
class W1_Brood_State:
    genome: Genome_State_64 = field(default_factory=Genome_State_64)
    interaction_bits: list[int] = field(default_factory=lambda: [0] * 16)
    live_signals: list[int] = field(default_factory=lambda: [0, 0, 0, 0])
    reg_tax_paid: int = 0


def w1_init(base_bias: int, lineage_digest: int) -> W1_Brood_State:
    return W1_Brood_State(
        genome=Genome_State_64(
            bias_packed=base_bias,
            active_knobs=8,
            edge_count=0,
            flags=1 << 1,
            lineage_digest=lineage_digest,
        )
    )


def _clamp_stage(v: int) -> int:
    return 0 if v < 0 else (3 if v > 3 else v)


def w1_propose(st: W1_Brood_State, frame: bus.Omega_Seam_Frame_64, base_bias: int) -> bus.Omega_Tile_Proposal_64:
    prop = bus.Omega_Tile_Proposal_64(src_tile_id=bus.TILE_W1_BROOD, warp_gen=frame.warp_gen)
    st.genome.bias_packed = base_bias
    s0 = frame.signal_word & 0xFF
    s1 = (frame.signal_word >> 8) & 0xFF
    s2 = (frame.signal_word >> 16) & 0xFF
    s3 = (frame.signal_word >> 24) & 0xFF
    st.live_signals = [s0, s1, s2, s3]

    ec = st.genome.edge_count
    if ec == 0:
        prop.bias_packed = base_bias
        prop.flags = bus.UNI_PROP_HAS_BIAS
        prop.cost_billed = 0
        return prop
    ec = min(12, ec)
    or_pos = [0] * 16
    or_neg = [0] * 16
    add_d = [0] * 16
    n = min(16, st.genome.active_knobs)
    for ei in range(ec):
        e = st.genome.edges[ei]
        if e.knob_idx >= n or e.sig_idx >= 3 or e.coeff == 0:
            continue
        sv = st.live_signals[e.sig_idx]
        if e.op_kind == 1:
            if e.coeff > 0 and sv > or_pos[e.knob_idx]:
                or_pos[e.knob_idx] = sv
            elif e.coeff < 0 and sv > or_neg[e.knob_idx]:
                or_neg[e.knob_idx] = sv
        else:
            add_d[e.knob_idx] += e.coeff * sv
    packed = 0
    for ki in range(n):
        base = (base_bias >> (2 * ki)) & 3
        packed |= _clamp_stage(base + add_d[ki] + or_pos[ki] - or_neg[ki]) << (2 * ki)
    st.reg_tax_paid += ec
    prop.bias_packed = packed & bus.U32_MASK
    prop.flags = bus.UNI_PROP_HAS_BIAS
    prop.cost_billed = ec
    return prop
