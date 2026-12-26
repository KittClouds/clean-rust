# Frozen pure-Python mirror of Orraea-Odin/mallabor/src/ml_types.odin (MALLABOR-a001).
# Strictly zero-float, deterministic SplitMix64, byte-identical 64 B Mother & Capsule ABIs.
from __future__ import annotations

import hashlib
import struct
from dataclasses import dataclass, field

ML1_POLICY_ID = 0x4D4C_0001
ML1_MAX_CELLS = 160
ML1_MAX_DEG = 8
ML1_MAX_MEM = 32
U64_MASK = 0xFFFF_FFFF_FFFF_FFFF
U32_MASK = 0xFFFF_FFFF
U16_MASK = 0xFFFF
U8_MASK = 0xFF

# Geom_Tag
GEOM_DISK_D2 = 0
GEOM_SPHERE_S2 = 1
GEOM_BALL_B3 = 2
GEOM_HYPERBOLIC_H3 = 3
GEOM_HYPERSPHERE_S3 = 4
GEOM_WARDROBE_TWIN = 5
GEOM_UNREWARDED_R7 = 6
GEOM_GARDEN_4TH = 7

# Action_Kind (logged in Ethogram_Event_32)
ACT_MOVE = 0
ACT_BACKTRACK = 1
ACT_STILLNESS = 2
ACT_SPUR_PROBE = 3
ACT_LOOP_PROBE = 4
ACT_SILK_MARK = 5
ACT_PITON_DROP = 6
ACT_MOLT = 7
ACT_QUOTIENT_MERGE = 8
ACT_EXIT = 9

# Socket_Action (Seeker command)
CMD_MOVE_PORT = 0
CMD_BACKTRACK = 1
CMD_WAIT_STILL = 2
CMD_SPUR_PROBE = 3
CMD_LOOP_PROBE = 4
CMD_DROP_SILK = 5
CMD_DROP_PITON = 6
CMD_ENTER_EXIT = 7

# Skill_Id
SKILL_NONE = 0
SKILL_FLAT_SHORTCUT = 1
SKILL_LOOP_CLOSURE = 2
SKILL_SPINE_COMPRESS = 3
SKILL_WARDROBE_NORM = 4
SKILL_NOISE_TAG = 5
SKILL_WAIT_CYCLE = 6
SKILL_PITON_BRIDGE = 7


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


def iabs32(x: int) -> int:
    v = i32(x)
    return -v if v < 0 else v


@dataclass
class ML_Rng:
    state: int = 0


def ml_rng_init(seed: int) -> ML_Rng:
    return ML_Rng(state=(seed ^ 0x9E37_79B9_7F4A_7C15) & U64_MASK)


def ml_rng_next(r: ML_Rng) -> int:
    r.state = (r.state + 0x9E37_79B9_7F4A_7C15) & U64_MASK
    z = r.state
    z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & U64_MASK
    z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & U64_MASK
    return (z ^ (z >> 31)) & U64_MASK


def ml_rng_range(r: ML_Rng, n: int) -> int:
    if n <= 1:
        return 0
    return ml_rng_next(r) % n


def ml_mix64(h: int, x: int) -> int:
    h &= U64_MASK
    x &= U64_MASK
    z = (h ^ ((x + 0x9E37_79B9_7F4A_7C15 + ((h << 6) & U64_MASK) + (h >> 2)) & U64_MASK)) & U64_MASK
    z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & U64_MASK
    z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & U64_MASK
    return (z ^ (z >> 31)) & U64_MASK


def ml_pack_bias(knobs: list[int]) -> int:
    v = 0
    for i in range(8):
        v |= (knobs[i] & 3) << (2 * i)
    return v & U32_MASK


def ml_get_knob(packed: int, idx: int) -> int:
    return (packed >> (2 * idx)) & 3


def ml_set_knob(packed: int, idx: int, val: int) -> int:
    c = 3 if val > 3 else (0 if val < 0 else val)
    mask = 3 << (2 * idx)
    return ((packed & ~mask) | (c << (2 * idx))) & U32_MASK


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


def ml_make_mother() -> Mother_Constitutional_State:
    return Mother_Constitutional_State(
        policy_id=ML1_POLICY_ID,
        mother_baseline_th=ml_pack_bias([1, 1, 1, 1, 1, 1, 1, 1]),
        constitutional_salt=0x5EED_4D4C_CA11_2026,
        belay_locked=1,
        belnap_non_cancel=1,
        cold_h_integrity=1,
        mother_immutable=1,
    )


def ml_sha256_bytes(data: bytes) -> bytes:
    return hashlib.sha256(data).digest()


def ml_mother_sha256(m: Mother_Constitutional_State) -> bytes:
    return ml_sha256_bytes(m.to_bytes())


def ml_capsule_digest(c: Childhood_Capsule_64) -> bytes:
    return ml_sha256_bytes(c.to_bytes())


def ml_has_skill(cap: Childhood_Capsule_64, s: int) -> bool:
    n = min(4, cap.skill_cnt)
    for i in range(n):
        if cap.skill_slots[i] == s:
            return True
    return False


def ml_push_skill(cap: Childhood_Capsule_64, s: int) -> None:
    if (cap.faculty_flags & 1) == 0:
        return
    lim = cap.skill_cap
    if lim <= 0:
        return
    if lim > 4:
        lim = 4
    n = min(lim, cap.skill_cnt)
    pos = -1
    for i in range(n):
        if cap.skill_slots[i] == s:
            pos = i
            break
    if pos >= 0:
        for i in range(pos, n - 1):
            cap.skill_slots[i] = cap.skill_slots[i + 1]
        cap.skill_slots[n - 1] = s
        return
    if n < lim:
        cap.skill_slots[n] = s
        cap.skill_cnt = n + 1
    else:
        for i in range(lim - 1):
            cap.skill_slots[i] = cap.skill_slots[i + 1]
        cap.skill_slots[lim - 1] = s
        cap.skill_cnt = lim


@dataclass
class Socket_Obs:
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
    port_costs: list[int] = field(default_factory=lambda: [0] * ML1_MAX_DEG)
    port_silk: list[int] = field(default_factory=lambda: [0] * ML1_MAX_DEG)
    port_piton: list[bool] = field(default_factory=lambda: [False] * ML1_MAX_DEG)
    port_obs_hint: list[int] = field(default_factory=lambda: [0] * ML1_MAX_DEG)
    env_tick_phase: int = 0
    rev_blocked: bool = False


@dataclass
class Socket_Cmd:
    kind: int = 0
    port: int = 0


@dataclass
class Seeker_Mem_Slot:
    obs_key: int = 0
    visit_cnt: int = 0
    last_port: int = 0
    status_flags: int = 0
    est_delta: int = 0
    est_cost: int = 0
    back_port: int = 0
    pad_u8: int = 0
    port_tries: list[int] = field(default_factory=lambda: [0, 0, 0, 0])


@dataclass
class Mallabor_Core_State:
    mother: Mother_Constitutional_State = field(default_factory=Mother_Constitutional_State)
    mother_sha_pre: bytes = b""
    mother_sha_post: bytes = b""
    capsule: Childhood_Capsule_64 = field(default_factory=Childhood_Capsule_64)
    mem_slots: list[Seeker_Mem_Slot] = field(default_factory=lambda: [Seeker_Mem_Slot() for _ in range(ML1_MAX_MEM)])
    mem_cap: int = 0
    mem_used: int = 0
    spine_len: int = 0
    spine_cap: int = 0
    spine_ports: list[int] = field(default_factory=lambda: [0] * 64)
    spine_keys: list[int] = field(default_factory=lambda: [0] * 64)
    accum_delta: int = 0
    last_obs_key: int = 0
    last_action_port: int = 0
    prev_step_valid: bool = False
    noise_streak: int = 0
    wait_streak: int = 0
    probe_phase: int = 0
    probe_first_val: int = 0
    probe_second_val: int = 0
    curiosity_budget: int = 0
    stillness_ticks: int = 0
    total_cost: int = 0
    ticks: int = 0
    loop_probes: int = 0
    spur_probes: int = 0
    silk_drops: int = 0
    piton_drops: int = 0
    contested_events: int = 0
    noise_tags: int = 0
    evictions: int = 0
    molts: int = 0
    rng_state: int = 0
