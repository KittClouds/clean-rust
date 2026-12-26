# Frozen pure-Python mirror of Orraea-Odin/uni/uni_bus/bus.odin.
# Exact 64 B Mother/Capsule/Omega_Seam_Frame_64/Omega_Tile_Proposal_64 ABIs, zero float.
from __future__ import annotations

import hashlib
import struct
from dataclasses import dataclass, field

UNI_POLICY_ID = 0x4D4C_0001
UNI_MAX_DEG = 8
UNI_MAX_MEM = 32
U64_MASK = 0xFFFF_FFFF_FFFF_FFFF
U32_MASK = 0xFFFF_FFFF
U16_MASK = 0xFFFF
U8_MASK = 0xFF

UNI_MASK_W0_SPINE = 1 << 0
UNI_MASK_W1_BROOD = 1 << 1
UNI_MASK_W2_JESTER = 1 << 2
UNI_MASK_W3_CHILD = 1 << 3
UNI_MASK_W4_WARPER = 1 << 4
UNI_MASK_DEFAULT = UNI_MASK_W0_SPINE | UNI_MASK_W1_BROOD | UNI_MASK_W2_JESTER | UNI_MASK_W3_CHILD

TILE_BACKPLANE = 255
TILE_W0_SPINE = 0
TILE_W1_BROOD = 1
TILE_W2_JESTER = 2
TILE_W3_CHILD = 3
TILE_W4_WARPER = 4

ACT_MOVE_PORT = 0
ACT_BACKTRACK = 1
ACT_WAIT_STILL = 2
ACT_SPUR_PROBE = 3
ACT_LOOP_PROBE = 4
ACT_DROP_SILK = 5
ACT_DROP_PITON = 6
ACT_ENTER_EXIT = 7

SKILL_NONE = 0
SKILL_FLAT_SHORTCUT = 1
SKILL_LOOP_CLOSURE = 2
SKILL_SPINE_COMPRESS = 3
SKILL_WARDROBE_NORM = 4
SKILL_NOISE_TAG = 5
SKILL_WAIT_CYCLE = 6
SKILL_PITON_BRIDGE = 7

UNI_PROP_HAS_CMD = 1 << 0
UNI_PROP_HAS_BIAS = 1 << 1
UNI_PROP_HAS_SKILL = 1 << 2
UNI_PROP_INC_MOLT = 1 << 3
UNI_PROP_SEED_ALERT = 1 << 4
UNI_PROP_HAS_CAPS = 1 << 5


def i16(x: int) -> int:
    v = x & U16_MASK
    return v - 0x10000 if v >= 0x8000 else v


def i32(x: int) -> int:
    v = x & U32_MASK
    return v - 0x100000000 if v >= 0x80000000 else v


def trunc_div(a: int, b: int) -> int:
    if a < 0:
        return -((-a) // b)
    return a // b


def uni_iabs32(x: int) -> int:
    v = i32(x)
    return -v if v < 0 else v


@dataclass
class Uni_Cmd:
    kind: int = 0
    port: int = 0


@dataclass
class Uni_Obs:
    obs_tag: int = 0
    n_ports: int = 0
    admissible_mask: int = 0
    last_step_cost: int = 0
    last_delta_tag: int = 0
    is_exit_here: bool = False
    is_exit_open: bool = False
    is_unrewarded: bool = False
    has_silk_mark: int = 0
    has_piton: bool = False
    other_actor_cnt: int = 0
    corridor_vib: int = 0
    port_costs: list[int] = field(default_factory=lambda: [0] * UNI_MAX_DEG)
    port_silk: list[int] = field(default_factory=lambda: [0] * UNI_MAX_DEG)
    port_piton: list[bool] = field(default_factory=lambda: [False] * UNI_MAX_DEG)
    port_obs_hint: list[int] = field(default_factory=lambda: [0] * UNI_MAX_DEG)
    env_tick_phase: int = 0
    rev_blocked: bool = False


@dataclass
class Mother_Constitutional_State:
    policy_id: int = 0
    mother_baseline_th: int = 0
    constitutional_salt: int = 0
    belay_locked: int = 0
    belnap_non_cancel: int = 0
    cold_h_integrity: int = 0
    mother_immutable: int = 0
    reserved: bytes = b"\x00" * 44

    def to_bytes(self) -> bytes:
        return struct.pack(
            "<IIQBBBB44s",
            self.policy_id & U32_MASK,
            self.mother_baseline_th & U32_MASK,
            self.constitutional_salt & U64_MASK,
            self.belay_locked & U8_MASK,
            self.belnap_non_cancel & U8_MASK,
            self.cold_h_integrity & U8_MASK,
            self.mother_immutable & U8_MASK,
            self.reserved,
        )

    @classmethod
    def from_bytes(cls, raw: bytes) -> Mother_Constitutional_State:
        assert len(raw) == 64
        pol, base, salt, bel, beln, cold, imm, res = struct.unpack("<IIQBBBB44s", raw)
        return cls(pol, base, salt, bel, beln, cold, imm, res)

    def copy(self) -> Mother_Constitutional_State:
        return Mother_Constitutional_State.from_bytes(self.to_bytes())


@dataclass
class Childhood_Capsule_64:
    bias_packed: int = 0
    skill_slots: list[int] = field(default_factory=lambda: [0, 0, 0, 0])
    skill_cap: int = 0
    skill_cnt: int = 0
    faculty_flags: int = 0
    incarnation: int = 0
    policy_id: int = 0
    molts: int = 0
    ticks_trained: int = 0
    etho_events: int = 0
    lineage_tag: int = 0
    childhood_seq: int = 0
    pad_u32: int = 0
    env_history_mask: int = 0
    reserved: bytes = b"\x00" * 8

    def to_bytes(self) -> bytes:
        return struct.pack(
            "<I4sBBHIIIIIQIIQ8s",
            self.bias_packed & U32_MASK,
            bytes(x & U8_MASK for x in self.skill_slots),
            self.skill_cap & U8_MASK,
            self.skill_cnt & U8_MASK,
            self.faculty_flags & U16_MASK,
            self.incarnation & U32_MASK,
            self.policy_id & U32_MASK,
            self.molts & U32_MASK,
            self.ticks_trained & U32_MASK,
            self.etho_events & U32_MASK,
            self.lineage_tag & U64_MASK,
            self.childhood_seq & U32_MASK,
            self.pad_u32 & U32_MASK,
            self.env_history_mask & U64_MASK,
            self.reserved,
        )

    @classmethod
    def from_bytes(cls, raw: bytes) -> Childhood_Capsule_64:
        assert len(raw) == 64
        bp, ss, scap, scnt, ff, inc, pol, molts, tt, ee, lt, cseq, pad32, ehm, res = struct.unpack(
            "<I4sBBHIIIIIQIIQ8s", raw
        )
        return cls(bp, list(ss), scap, scnt, ff, inc, pol, molts, tt, ee, lt, cseq, pad32, ehm, res)

    def copy(self) -> Childhood_Capsule_64:
        return Childhood_Capsule_64.from_bytes(self.to_bytes())


@dataclass
class Omega_Seam_Frame_64:
    tick: int = 0
    warp_gen: int = 0
    obs_key: int = 0
    signal_word: int = 0
    mask_bits: int = 0
    obs_tag: int = 0
    ledger_cost: int = 0
    last_cost: int = 0
    last_delta: int = 0
    flags: int = 0
    payload: bytes = b"\x00" * 32


@dataclass
class Omega_Tile_Proposal_64:
    src_tile_id: int = 0
    action_kind: int = 0
    port: int = 0
    skill_push: int = 0
    flags: int = 0
    warp_gen: int = 0
    cost_billed: int = 0
    bias_packed: int = 0
    faculty_flags: int = 0
    skill_cnt: int = 0
    molt_slot: int = -1
    skill_slots: list[int] = field(default_factory=lambda: [0, 0, 0, 0])
    obs_key_out: int = 0
    payload: bytes = b"\x00" * 32


@dataclass
class Uni_Rng:
    state: int = 0


def uni_rng_next(r: Uni_Rng) -> int:
    r.state = (r.state + 0x9E37_79B9_7F4A_7C15) & U64_MASK
    z = r.state
    z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & U64_MASK
    z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & U64_MASK
    return (z ^ (z >> 31)) & U64_MASK


def uni_rng_range(r: Uni_Rng, n: int) -> int:
    if n <= 1:
        return 0
    return uni_rng_next(r) % n


def uni_mix64(h: int, x: int) -> int:
    h &= U64_MASK
    x &= U64_MASK
    z = (h ^ ((x + 0x9E37_79B9_7F4A_7C15 + ((h << 6) & U64_MASK) + (h >> 2)) & U64_MASK)) & U64_MASK
    z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & U64_MASK
    z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & U64_MASK
    return (z ^ (z >> 31)) & U64_MASK


def uni_pack_bias(knobs: list[int]) -> int:
    v = 0
    for i in range(8):
        v |= (knobs[i] & 3) << (2 * i)
    return v & U32_MASK


def uni_get_knob(packed: int, idx: int) -> int:
    return (packed >> (2 * idx)) & 3


def uni_has_skill_raw(slots: list[int], cnt: int, s: int) -> bool:
    n = min(4, cnt)
    for i in range(n):
        if slots[i] == s:
            return True
    return False


def uni_sha256_bytes(data: bytes) -> bytes:
    return hashlib.sha256(data).digest()


def uni_mother_sha256(m: Mother_Constitutional_State) -> bytes:
    return uni_sha256_bytes(m.to_bytes())


def uni_capsule_digest(c: Childhood_Capsule_64) -> bytes:
    return uni_sha256_bytes(c.to_bytes())


def uni_make_mother() -> Mother_Constitutional_State:
    return Mother_Constitutional_State(
        policy_id=UNI_POLICY_ID,
        mother_baseline_th=uni_pack_bias([1, 1, 1, 1, 1, 1, 1, 1]),
        constitutional_salt=0x5EED_4D4C_CA11_2026,
        belay_locked=1,
        belnap_non_cancel=1,
        cold_h_integrity=1,
        mother_immutable=1,
    )
