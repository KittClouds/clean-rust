# Frozen pure-Python mirror of Orraea-Odin/mallabor/src/ml_seeker.odin.
# Strict Scientist-vs-Creature Wall: zero global coordinates/geom/node_id access.
from __future__ import annotations

from .ml_types import (
    CMD_DROP_PITON,
    CMD_DROP_SILK,
    CMD_ENTER_EXIT,
    CMD_LOOP_PROBE,
    CMD_MOVE_PORT,
    CMD_SPUR_PROBE,
    CMD_WAIT_STILL,
    ML1_MAX_MEM,
    ML_Rng,
    SKILL_LOOP_CLOSURE,
    SKILL_NOISE_TAG,
    SKILL_SPINE_COMPRESS,
    SKILL_WAIT_CYCLE,
    SKILL_WARDROBE_NORM,
    Childhood_Capsule_64,
    Mallabor_Core_State,
    Mother_Constitutional_State,
    Seeker_Mem_Slot,
    Socket_Cmd,
    Socket_Obs,
    U32_MASK,
    U64_MASK,
    i16,
    i32,
    iabs32,
    ml_get_knob,
    ml_has_skill,
    ml_mix64,
    ml_mother_sha256,
    ml_push_skill,
    ml_rng_range,
    trunc_div,
)


def ml_seeker_init(
    mother: Mother_Constitutional_State,
    cap: Childhood_Capsule_64,
    mem_cap: int,
    seed: int,
) -> Mallabor_Core_State:
    st = Mallabor_Core_State()
    st.mother = mother.copy()
    st.mother_sha_pre = ml_mother_sha256(st.mother)
    st.capsule = cap.copy()
    st.mem_cap = mem_cap if mem_cap <= ML1_MAX_MEM else ML1_MAX_MEM
    st.spine_cap = 64
    st.rng_state = (seed ^ 0xA11A_B021_2026_0001) & U64_MASK
    k4 = ml_get_knob(cap.bias_packed, 4)
    st.curiosity_budget = 8 + k4 * 10
    if ml_has_skill(st.capsule, SKILL_LOOP_CLOSURE):
        st.curiosity_budget += 8
    return st


def _seeker_obs_key(st: Mallabor_Core_State, obs: Socket_Obs) -> int:
    h = (obs.obs_tag * 0x9E37_79B9_7F4A_7C15) & U64_MASK
    h = ml_mix64(h, obs.n_ports)
    if (not ml_has_skill(st.capsule, SKILL_WARDROBE_NORM)) and (st.capsule.faculty_flags & (1 << 3)) == 0:
        h = ml_mix64(h, trunc_div(obs.last_delta_tag, 90) & U64_MASK)
    return h & U32_MASK


def _seeker_mem_find(st: Mallabor_Core_State, key: int) -> int:
    for i in range(st.mem_used):
        if (st.mem_slots[i].status_flags & 1) != 0 and st.mem_slots[i].obs_key == key:
            return i
    return -1


def _seeker_mem_touch(st: Mallabor_Core_State, key: int, delta: int, cost: int, contested: bool) -> int:
    delta16 = i16(delta)
    idx = _seeker_mem_find(st, key)
    if idx >= 0:
        s = st.mem_slots[idx]
        if s.visit_cnt < 65000:
            s.visit_cnt += 1
        if contested or (s.est_delta != 0 and iabs32(i32(i16(delta16 - s.est_delta))) > 160):
            s.status_flags |= 1 << 1
            st.contested_events += 1
        s.est_delta = delta16
        s.est_cost = cost
        return idx
    if st.mem_used < st.mem_cap:
        idx = st.mem_used
        st.mem_used += 1
    else:
        idx = 0
        best_v = 65535
        for i in range(st.mem_used):
            if (st.mem_slots[i].status_flags & (1 << 3)) != 0:
                continue
            if st.mem_slots[i].visit_cnt < best_v:
                best_v = st.mem_slots[i].visit_cnt
                idx = i
        st.evictions += 1
    st.mem_slots[idx] = Seeker_Mem_Slot(
        obs_key=key,
        visit_cnt=1,
        status_flags=1 | (2 if contested else 0),
        est_delta=delta16,
        est_cost=cost,
    )
    return idx


def ml_seeker_decide(st: Mallabor_Core_State, obs: Socket_Obs, last_contested: bool) -> Socket_Cmd:
    k0 = ml_get_knob(st.capsule.bias_packed, 0)
    k2 = ml_get_knob(st.capsule.bias_packed, 2)
    k4 = ml_get_knob(st.capsule.bias_packed, 4)
    k5 = ml_get_knob(st.capsule.bias_packed, 5)
    k6 = ml_get_knob(st.capsule.bias_packed, 6)
    k7 = ml_get_knob(st.capsule.bias_packed, 7)

    has_learn = (st.capsule.faculty_flags & 1) != 0
    has_spine = ml_has_skill(st.capsule, SKILL_SPINE_COMPRESS) or k6 >= 2 or k2 == 0
    has_noise = ml_has_skill(st.capsule, SKILL_NOISE_TAG)
    has_wait = ml_has_skill(st.capsule, SKILL_WAIT_CYCLE) or k7 >= 2
    has_loop = ml_has_skill(st.capsule, SKILL_LOOP_CLOSURE)

    key = _seeker_obs_key(st, obs)
    mi = _seeker_mem_touch(st, key, obs.last_delta_tag, obs.last_step_cost, last_contested)
    st.last_obs_key = key
    st.accum_delta = i32(st.accum_delta + obs.last_delta_tag)

    if obs.is_exit_here:
        if obs.is_exit_open:
            st.wait_streak = 0
            return Socket_Cmd(CMD_ENTER_EXIT, 0)
        if has_wait or st.wait_streak < 2 + k7 * 2:
            st.wait_streak += 1
            st.stillness_ticks += 1
            if has_learn and st.wait_streak >= 3:
                ml_push_skill(st.capsule, SKILL_WAIT_CYCLE)
            return Socket_Cmd(CMD_WAIT_STILL, 0)
        st.wait_streak = 0

    if obs.is_unrewarded and st.curiosity_budget > 0:
        if st.probe_phase == 0 and (k5 >= 1 or has_loop or has_noise):
            st.probe_phase = 1
            st.spur_probes += 1
            return Socket_Cmd(CMD_SPUR_PROBE, 0)
        if st.probe_phase == 1:
            st.probe_first_val = obs.last_delta_tag
            st.probe_phase = 2
            st.spur_probes += 1
            return Socket_Cmd(CMD_SPUR_PROBE, 0)
        if st.probe_phase == 2:
            st.probe_second_val = obs.last_delta_tag
            st.probe_phase = 0
            if st.probe_first_val != st.probe_second_val:
                st.mem_slots[mi].status_flags |= 1 << 2
                st.noise_tags += 1
                st.curiosity_budget = 0
                if has_learn:
                    ml_push_skill(st.capsule, SKILL_NOISE_TAG)
                return Socket_Cmd(CMD_MOVE_PORT, 0)
            else:
                st.curiosity_budget = st.curiosity_budget - 4 if st.curiosity_budget >= 4 else 0
                st.loop_probes += 1
                if has_learn and obs.last_delta_tag != 0:
                    ml_push_skill(st.capsule, SKILL_LOOP_CLOSURE)
                return Socket_Cmd(CMD_LOOP_PROBE, 0)

    if obs.n_ports >= 2 and (k4 >= 2 or (has_loop and st.ticks < 6)) and st.curiosity_budget > 0 and st.ticks < 20:
        for p in range(obs.n_ports):
            if ((obs.admissible_mask >> p) & 1) == 0:
                continue
            if obs.port_obs_hint[p] != obs.obs_tag and st.mem_slots[mi].port_tries[p % 4] == 0 and obs.corridor_vib != 0:
                st.curiosity_budget = st.curiosity_budget - 1 if st.curiosity_budget > 0 else 0
                st.mem_slots[mi].port_tries[p % 4] += 1
                return Socket_Cmd(CMD_MOVE_PORT, p)

    if st.mem_slots[mi].visit_cnt == 2 and has_spine and (not obs.has_piton) and st.piton_drops < 16:
        st.mem_slots[mi].status_flags |= 1 << 3
        st.piton_drops += 1
        if has_learn and st.piton_drops == 2:
            ml_push_skill(st.capsule, SKILL_SPINE_COMPRESS)
        return Socket_Cmd(CMD_DROP_PITON, 0)
    if st.mem_slots[mi].visit_cnt == 1 and obs.has_silk_mark == 0 and k2 >= 1 and st.silk_drops < 12 and (st.ticks % 5 == 0):
        st.silk_drops += 1
        return Socket_Cmd(CMD_DROP_SILK, 0)

    if obs.rev_blocked and st.spine_len > 0:
        st.spine_len -= 1
        st.molts += 1
        if has_learn:
            st.capsule.molts += 1

    rng = ML_Rng(state=st.rng_state)
    best_p = -1
    best_score = -1_000_000
    for p in range(obs.n_ports):
        if ((obs.admissible_mask >> p) & 1) == 0:
            continue
        sc = 100
        sc -= st.mem_slots[mi].port_tries[p % 4] * 45
        sc -= obs.port_silk[p] * (18 if has_spine else 8)
        if obs.port_piton[p]:
            sc += -35 if has_spine else 5
        sc -= obs.port_costs[p] * (3 + k0 * 2)
        if obs.other_actor_cnt > 0 and k0 >= 2:
            sc += 6
        if k4 >= 2 and obs.port_obs_hint[p] != obs.obs_tag:
            sc += 10
        sc += ml_rng_range(rng, 17)
        if sc > best_score:
            best_score = sc
            best_p = p
    st.rng_state = rng.state

    if best_p < 0:
        st.stillness_ticks += 1
        return Socket_Cmd(CMD_WAIT_STILL, 0)
    bp = best_p
    if st.mem_slots[mi].port_tries[bp % 4] < 250:
        st.mem_slots[mi].port_tries[bp % 4] += 1
    st.mem_slots[mi].last_port = bp
    if has_spine and st.spine_len < st.spine_cap:
        st.spine_ports[st.spine_len] = bp
        st.spine_keys[st.spine_len] = key
        st.spine_len += 1
    st.last_action_port = bp
    st.prev_step_valid = True
    return Socket_Cmd(CMD_MOVE_PORT, bp)


def ml_seeker_verify_mother(st: Mallabor_Core_State) -> bool:
    st.mother_sha_post = ml_mother_sha256(st.mother)
    return st.mother_sha_pre == st.mother_sha_post
