"""AXON Living Bus · Zero-Float Wire ABI Spec & Twin_Tile_Bus_64 Mapping.

Pure-integer Python reference model (zero floating-point math, deterministic
SplitMix64 PRNG matching chronospindle/src/cs_types.odin).
Does NOT modify any frozen Odin package or allocate ocellus_abi_v2 slots.
Authority: proposed / Qualification: HOLD / Review: ai_only.
"""

# Exact bindings verified read-only from Orraea-Odin/chronospindle/src/cs_types.odin
CS_BUS_MAGIC = 0x4353_0001
CS_TWIN_TILE_BUS_BYTES = 64

EXISTING_TILE_IDS = {
    0: "GLASSWING",
    1: "CHRONOSPINDLE",
    2: "OCELLUS_SEAM",
    3: "REALITY_SIGMA",   # cited in phantomwing/src/pw_types.odin:23
    4: "PHANTOMWING",     # phantomwing/src/pw_types.odin:23
}

# Existing Twin_Tile_Bus_64 message kinds (0..6) -> AXON signal mapping
CS_MSG_MAP = {
    "PULSE":    0,   # CS_MSG_PREDICT
    "RESIDUAL": 1,   # CS_MSG_CONTRADICT
    "GRAFT_P":  2,   # CS_MSG_PROPOSE_HINGE
    "GRAFT":    3,   # CS_MSG_COMMIT_HINGE
    "QUIESCE":  4,   # CS_MSG_SHELTER
    "WAKE":     5,   # CS_MSG_WAKE
    "WITNESS":  6,   # CS_MSG_AUDIT
}

# Proposed AXON-only control-plane extensions (NOT allocated in cs_types.odin!)
AXON_EXT_SIGNALS = {
    "QUERY":   0x10,
    "RETRACT": 0x11,
    "DETACH":  0x12,
    "CREDIT":  0x13,
    "ACK":     0x14,
    "FENCE":   0x15,
}

# Virtual channels for deadlock-free, starvation-free credit flow control
VC_DATA = 0    # PULSE, RESIDUAL, WITNESS (bounded credit, droppable only in neg ctrl)
VC_CTRL = 1    # CREDIT, ACK, WAKE, QUIESCE, FENCE, RETRACT (reserved credits)
VC_ESC  = 2    # GRAFT, DETACH, QUERY, GAP_SKIP escape plane (cycle-breaking)

# Belnap 4-valued truth / evidence tags (non-cancelling)
BELNAP_UNKNOWN   = 0
BELNAP_TRUE      = 1
BELNAP_FALSE     = 2
BELNAP_CONTESTED = 3


class SplitMix64:
    """Deterministic 64-bit integer PRNG (matches cs_types.odin cs_rng_*)."""

    __slots__ = ("s",)

    def __init__(self, seed: int):
        self.s = ((seed * 0x9E37_79B9_7F4A_7C15) + 0xBF58_476D_1CE4_E5B9) & 0xFFFF_FFFF_FFFF_FFFF

    def u64(self) -> int:
        self.s = (self.s + 0x9E37_79B9_7F4A_7C15) & 0xFFFF_FFFF_FFFF_FFFF
        z = self.s
        z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & 0xFFFF_FFFF_FFFF_FFFF
        z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & 0xFFFF_FFFF_FFFF_FFFF
        return (z ^ (z >> 31)) & 0xFFFF_FFFF_FFFF_FFFF

    def randrange(self, n: int) -> int:
        return self.u64() % n

    def choice(self, seq):
        return seq[self.randrange(len(seq))]

    def sample(self, seq, k: int):
        pool = list(seq)
        out = []
        for _ in range(k):
            idx = self.randrange(len(pool))
            out.append(pool.pop(idx))
        return out

    def shuffle(self, seq):
        for i in range(len(seq) - 1, 0, -1):
            j = self.randrange(i + 1)
            seq[i], seq[j] = seq[j], seq[i]


def mix64(h: int, x: int) -> int:
    z = (h ^ ((x + 0x9E37_79B9_7F4A_7C15 + ((h << 6) & 0xFFFF_FFFF_FFFF_FFFF) + (h >> 2)) & 0xFFFF_FFFF_FFFF_FFFF)) & 0xFFFF_FFFF_FFFF_FFFF
    z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & 0xFFFF_FFFF_FFFF_FFFF
    z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & 0xFFFF_FFFF_FFFF_FFFF
    return (z ^ (z >> 31)) & 0xFFFF_FFFF_FFFF_FFFF


def audit_struct(name: str, fields: list, expected_size: int, expected_align: int) -> dict:
    off = 0
    max_al = 1
    pads = []
    layout = []
    for fname, fsz, fal in fields:
        if fal > max_al:
            max_al = fal
        if off % fal != 0:
            pad = fal - (off % fal)
            pads.append((fname, pad, off, off + pad))
            off += pad
        layout.append({"field": fname, "offset": off, "size": fsz, "align": fal})
        off += fsz
    final_al = max(max_al, expected_align)
    tail_pad = 0
    if off % final_al != 0:
        tail_pad = final_al - (off % final_al)
        off += tail_pad
    return {
        "name": name,
        "bytes": off,
        "expected_bytes": expected_size,
        "align": final_al,
        "expected_align": expected_align,
        "internal_pads": pads,
        "tail_pad": tail_pad,
        "zero_padding": (len(pads) == 0 and tail_pad == 0 and off == expected_size and final_al == expected_align),
        "layout": layout,
    }


def run_abi_audit() -> list:
    return [
        # Existing read-only reference: Twin_Tile_Bus_64
        audit_struct("Twin_Tile_Bus_64_REF", [
            ("magic_ver", 4, 4), ("msg_kind", 1, 1), ("src_tile", 1, 1),
            ("dst_tile", 1, 1), ("belnap", 1, 1), ("tick_t", 8, 8),
            ("event_e", 4, 4), ("trans_tau", 4, 4), ("input_x", 8, 8),
            ("prev_x", 8, 8), ("state_bits", 2, 2), ("state_valid_mask", 2, 2),
            ("obs_y", 2, 2), ("pred_y", 2, 2), ("ref_id", 2, 2),
            ("delta_rent", 2, 2), ("aux_u32", 4, 4), ("custody_tag", 8, 8),
        ], 64, 64),
        # Proposed AXON shared immutable event (matches 64 B cache line!)
        audit_struct("Axon_Event_64_PROPOSED", [
            ("magic_ver", 4, 4), ("signal", 1, 1), ("vc_and_flags", 1, 1),
            ("src_tile", 1, 1), ("belnap", 1, 1), ("seq_u32", 4, 4),
            ("src_gen_u32", 4, 4), ("tick_t", 8, 8), ("payload_a", 8, 8),
            ("payload_b", 8, 8), ("lineage_mask", 8, 8),
            ("lineage_epoch", 4, 4), ("lineage_flags", 2, 2),
            ("ref_count", 2, 2), ("custody_tag", 8, 8),
        ], 64, 64),
        # Proposed AXON per-recipient route descriptor (8 B exact!)
        audit_struct("Axon_Route_8_PROPOSED", [
            ("dst_tile", 1, 1), ("vc_prio", 1, 1), ("dst_gen_u16", 2, 2),
            ("event_slot", 2, 2), ("flags", 2, 2),
        ], 8, 8),
        # Proposed AXON bounded replay frontier per channel (16 B exact, 64-bit word!)
        audit_struct("Axon_Window_16_PROPOSED", [
            ("base_seq_u32", 4, 4), ("gap_age_u16", 2, 2),
            ("gap_skips_u16", 2, 2), ("bitmap_u64", 8, 8),
        ], 16, 16),
        # Proposed AXON credit / anti-starvation ledger per channel (8 B exact!)
        audit_struct("Axon_Credit_8_PROPOSED", [
            ("vc0_avail", 2, 2), ("vc1_avail", 1, 1), ("vc2_avail", 1, 1),
            ("wait_age", 2, 2), ("flags", 2, 2),
        ], 8, 8),
        # Proposed AXON causal lineage summary word (16 B exact!)
        audit_struct("Axon_Lineage_16_PROPOSED", [
            ("root_mask_u64", 8, 8), ("epoch_u32", 4, 4),
            ("flags", 2, 2), ("hop_count", 2, 2),
        ], 16, 16),
    ]


def bp_x100(num: int, den: int) -> int:
    """Exact integer basis-point helper (num * 10000 // den)."""
    if den == 0:
        return 0
    return (num * 10000) // den


def ratio_x100(num: int, den: int) -> int:
    """Exact integer x100 ratio helper (num * 100 // den)."""
    if den == 0:
        return 0
    return (num * 100) // den


if __name__ == "__main__":
    import json
    res = run_abi_audit()
    assert all(r["zero_padding"] for r in res), f"ABI pad failure: {res}"
    print(json.dumps(res, indent=2))
