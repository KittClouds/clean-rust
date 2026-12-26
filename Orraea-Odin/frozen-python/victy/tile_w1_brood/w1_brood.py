# Tile Omega-1 · Broodmother Regulatory (ZERO sibling tile imports — imports ONLY victy_bus!)
from __future__ import annotations

from dataclasses import dataclass, field

from ..victy_bus import bus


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
            flags=2,
            lineage_digest=lineage_digest,
        )
    )


def w1_propose(st: W1_Brood_State, frame: bus.Omega_Seam_Frame_64, base_bias: int) -> bus.Omega_Tile_Proposal_64:
    st.genome.bias_packed = base_bias
    st.live_signals = [
        frame.signal_word & 0xFF,
        (frame.signal_word >> 8) & 0xFF,
        (frame.signal_word >> 16) & 0xFF,
        (frame.signal_word >> 24) & 0xFF,
    ]
    return bus.Omega_Tile_Proposal_64(
        src_tile_id=bus.TILE_W1_BROOD,
        warp_gen=frame.warp_gen,
        bias_packed=base_bias,
        flags=bus.VICTY_PROP_HAS_BIAS,
        cost_billed=0,
    )
