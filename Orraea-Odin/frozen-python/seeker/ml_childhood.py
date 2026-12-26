# Frozen pure-Python mirror of Orraea-Odin/mallabor/src/ml_childhood.odin (episode runner + Garden + Cold-H).
from __future__ import annotations

from dataclasses import dataclass, field

from .cold_h import read_and_verify_cold_pair, write_cold_pair
from .ml_embodiment import ml_socket_apply, ml_socket_sense
from .ml_seeker import ml_seeker_decide, ml_seeker_init, ml_seeker_verify_mother
from .ml_types import (
    ML1_MAX_CELLS,
    ML1_POLICY_ID,
    SKILL_FLAT_SHORTCUT,
    SKILL_LOOP_CLOSURE,
    SKILL_SPINE_COMPRESS,
    Childhood_Capsule_64,
    Mother_Constitutional_State,
    U64_MASK,
    ml_capsule_digest,
    ml_get_knob,
    ml_mix64,
    ml_mother_sha256,
    ml_pack_bias,
    ml_push_skill,
    ml_set_knob,
)
from .ml_world import Habitat_World


@dataclass
class Tick_Trace:
    tick: int
    obs_tag: int
    cmd_kind: int
    cmd_port: int
    act_logged: int
    cost_delta: int
    delta_tag: int
    flags: int
    obs_key: int
    rng_state: int
    bias_packed: int
    skill_slots: list[int]
    skill_cnt: int
    etho_digest: int


@dataclass
class Episode_Summary:
    exited: bool
    censored: bool
    ticks: int
    total_cost: int
    unique_chambers: int
    stillness_ticks: int
    spur_probes: int
    loop_probes: int
    silk_drops: int
    piton_drops: int
    contested_events: int
    noise_tags: int
    evictions: int
    molts: int
    accum_delta: int
    mem_used: int
    bias_packed: int
    skill_slots: list[int]
    skill_cnt: int
    mother_ok: bool
    etho_digest: int
    trace: list[Tick_Trace] = field(default_factory=list)


def ml_make_base_capsule(seq: int, tag: int) -> Childhood_Capsule_64:
    return Childhood_Capsule_64(
        bias_packed=ml_pack_bias([1, 1, 1, 1, 1, 1, 1, 1]),
        skill_cap=2,
        skill_cnt=0,
        faculty_flags=0b1111,
        incarnation=1,
        policy_id=ML1_POLICY_ID,
        lineage_tag=tag & U64_MASK,
        childhood_seq=seq,
    )


def ml_apply_childhood_env(cap: Childhood_Capsule_64, env_kind: int) -> None:
    if (cap.faculty_flags & 1) == 0:
        return
    b = cap.bias_packed
    if env_kind == 0:
        k4 = ml_get_knob(b, 4)
        if k4 > 0:
            b = ml_set_knob(b, 4, k4 - 1)
        k2 = ml_get_knob(b, 2)
        if k2 < 3:
            b = ml_set_knob(b, 2, k2 + 1)
        ml_push_skill(cap, SKILL_FLAT_SHORTCUT)
        cap.env_history_mask = ((cap.env_history_mask << 4) | 1) & U64_MASK
    elif env_kind == 1:
        k4 = min(3, ml_get_knob(b, 4) + 2)
        b = ml_set_knob(b, 4, k4)
        k5 = min(3, ml_get_knob(b, 5) + 1)
        b = ml_set_knob(b, 5, k5)
        ml_push_skill(cap, SKILL_LOOP_CLOSURE)
        cap.env_history_mask = ((cap.env_history_mask << 4) | 2) & U64_MASK
    elif env_kind == 2:
        k2 = ml_get_knob(b, 2)
        b = ml_set_knob(b, 2, k2 - 2 if k2 >= 2 else 0)
        k6 = min(3, ml_get_knob(b, 6) + 2)
        b = ml_set_knob(b, 6, k6)
        ml_push_skill(cap, SKILL_SPINE_COMPRESS)
        cap.env_history_mask = ((cap.env_history_mask << 4) | 3) & U64_MASK
    cap.bias_packed = b


def ml_run_episode(
    mother: Mother_Constitutional_State,
    cap: Childhood_Capsule_64,
    w: Habitat_World,
    actor_id: int,
    max_ticks: int,
    mem_cap: int,
    seed: int,
    record_trace: bool = False,
) -> tuple[Episode_Summary, Childhood_Capsule_64]:
    st = ml_seeker_init(mother, cap, mem_cap, seed)
    cell = w.start_cell
    w.actor_pos[actor_id] = cell
    w.actor_active[actor_id] = True
    seen = [False] * ML1_MAX_CELLS
    seen[cell] = True
    uniq = 1
    last_cost = 0
    last_delta = 0
    rev_blocked = False
    last_contested = False
    digest = 0xCBF2_9CE4_8422_2325
    exited = False
    trace: list[Tick_Trace] = []

    for t in range(max_ticks):
        st.ticks = t
        obs = ml_socket_sense(w, cell, actor_id, t, last_cost, last_delta, rev_blocked)
        cmd = ml_seeker_decide(st, obs, last_contested)
        cell, act, cd, dt, ex, rb, cont = ml_socket_apply(w, cell, actor_id, t, cmd)
        st.total_cost = (st.total_cost + cd) & U64_MASK
        last_cost = cd
        last_delta = dt
        rev_blocked = rb
        last_contested = cont
        if not seen[cell]:
            seen[cell] = True
            uniq += 1
        flags = (
            (1 if obs.is_exit_open else 0)
            | (2 if obs.has_silk_mark > 0 else 0)
            | (4 if obs.has_piton else 0)
            | (8 if cont else 0)
            | (16 if obs.other_actor_cnt > 0 else 0)
        )
        digest = ml_mix64(digest, t | (act << 32) | (obs.obs_tag << 40))
        digest = ml_mix64(digest, (dt & 0xFFFF) | (cd << 16) | (flags << 32))
        st.capsule.etho_events += 1
        st.capsule.ticks_trained += 1
        if record_trace:
            trace.append(
                Tick_Trace(
                    tick=t,
                    obs_tag=obs.obs_tag,
                    cmd_kind=cmd.kind,
                    cmd_port=cmd.port,
                    act_logged=act,
                    cost_delta=cd,
                    delta_tag=dt,
                    flags=flags,
                    obs_key=st.last_obs_key,
                    rng_state=st.rng_state,
                    bias_packed=st.capsule.bias_packed,
                    skill_slots=list(st.capsule.skill_slots),
                    skill_cnt=st.capsule.skill_cnt,
                    etho_digest=digest,
                )
            )
        st.ticks = t + 1
        if ex:
            exited = True
            break

    w.actor_active[actor_id] = False
    mother_ok = ml_seeker_verify_mother(st)
    return (
        Episode_Summary(
            exited=exited,
            censored=not exited,
            ticks=st.ticks,
            total_cost=st.total_cost,
            unique_chambers=uniq,
            stillness_ticks=st.stillness_ticks,
            spur_probes=st.spur_probes,
            loop_probes=st.loop_probes,
            silk_drops=st.silk_drops,
            piton_drops=st.piton_drops,
            contested_events=st.contested_events,
            noise_tags=st.noise_tags,
            evictions=st.evictions,
            molts=st.molts,
            accum_delta=st.accum_delta,
            mem_used=st.mem_used,
            bias_packed=st.capsule.bias_packed,
            skill_slots=list(st.capsule.skill_slots),
            skill_cnt=st.capsule.skill_cnt,
            mother_ok=mother_ok,
            etho_digest=digest,
            trace=trace,
        ),
        st.capsule.copy(),
    )


def ml_cold_write(directory: str, mother: Mother_Constitutional_State, cap: Childhood_Capsule_64) -> tuple[bytes, bytes, int, str]:
    built, man, abi = write_cold_pair(directory, cap.to_bytes(), mother.to_bytes())
    return built, man, abi, ml_capsule_digest(cap).hex()


def ml_cold_verify(directory: str, expected_mother: Mother_Constitutional_State) -> tuple[bool, bool, str, str, int, int, int, int]:
    lr = read_and_verify_cold_pair(directory)
    mm = Mother_Constitutional_State.from_bytes(lr.mother_raw64)
    cc = Childhood_Capsule_64.from_bytes(lr.capsule_raw64)
    mother_ok = ml_mother_sha256(mm) == ml_mother_sha256(expected_mother)
    ok = lr.ok and mother_ok and cc.policy_id == ML1_POLICY_ID
    return (
        ok,
        mother_ok,
        ml_mother_sha256(mm).hex(),
        ml_capsule_digest(cc).hex(),
        lr.envelope_abi,
        lr.reopen_payload_bytes,
        lr.reopen_payload_sha_checks,
        lr.max_live_handles,
    )
