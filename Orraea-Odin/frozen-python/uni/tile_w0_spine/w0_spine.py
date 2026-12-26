# Tile Omega-0 · Spine & Embodiment (ZERO sibling tile imports — imports ONLY uni_bus!)
from __future__ import annotations

from dataclasses import dataclass, field

from ..uni_bus import bus


@dataclass
class W0_Mem_Slot:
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
class W0_Spine_State:
    mem_slots: list[W0_Mem_Slot] = field(default_factory=lambda: [W0_Mem_Slot() for _ in range(bus.UNI_MAX_MEM)])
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
    wait_streak: int = 0
    probe_phase: int = 0
    probe_first_val: int = 0
    probe_second_val: int = 0
    curiosity_budget: int = 0
    stillness_ticks: int = 0
    loop_probes: int = 0
    spur_probes: int = 0
    silk_drops: int = 0
    piton_drops: int = 0
    contested_events: int = 0
    noise_tags: int = 0
    evictions: int = 0
    molts: int = 0
    rng_state: int = 0


def w0_init(bias_packed: int, skills: list[int], skill_cnt: int, mem_cap: int, seed: int) -> W0_Spine_State:
    st = W0_Spine_State()
    st.mem_cap = mem_cap if mem_cap <= bus.UNI_MAX_MEM else bus.UNI_MAX_MEM
    st.spine_cap = 64
    st.rng_state = (seed ^ 0xA11A_B021_2026_0001) & bus.U64_MASK
    k4 = bus.uni_get_knob(bias_packed, 4)
    st.curiosity_budget = 8 + k4 * 10
    if bus.uni_has_skill_raw(skills, skill_cnt, bus.SKILL_LOOP_CLOSURE):
        st.curiosity_budget += 8
    return st


def _w0_obs_key(skills: list[int], skill_cnt: int, faculty_flags: int, obs: bus.Uni_Obs) -> int:
    h = (obs.obs_tag * 0x9E37_79B9_7F4A_7C15) & bus.U64_MASK
    h = bus.uni_mix64(h, obs.n_ports)
    if (not bus.uni_has_skill_raw(skills, skill_cnt, bus.SKILL_WARDROBE_NORM)) and (faculty_flags & (1 << 3)) == 0:
        h = bus.uni_mix64(h, bus.trunc_div(obs.last_delta_tag, 90) & bus.U64_MASK)
    return h & bus.U32_MASK


def _w0_mem_find(st: W0_Spine_State, key: int) -> int:
    for i in range(st.mem_used):
        if (st.mem_slots[i].status_flags & 1) != 0 and st.mem_slots[i].obs_key == key:
            return i
    return -1


def _w0_mem_touch(st: W0_Spine_State, key: int, delta: int, cost: int, contested: bool) -> int:
    delta16 = bus.i16(delta)
    idx = _w0_mem_find(st, key)
    if idx >= 0:
        s = st.mem_slots[idx]
        if s.visit_cnt < 65000:
            s.visit_cnt += 1
        if contested or (s.est_delta != 0 and bus.uni_iabs32(bus.i32(bus.i16(delta16 - s.est_delta))) > 160):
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
    st.mem_slots[idx] = W0_Mem_Slot(
        obs_key=key,
        visit_cnt=1,
        status_flags=1 | (2 if contested else 0),
        est_delta=delta16,
        est_cost=cost,
    )
    return idx


def w0_propose(
    st: W0_Spine_State,
    frame: bus.Omega_Seam_Frame_64,
    obs: bus.Uni_Obs,
    eff_bias: int,
    eff_skills: list[int],
    eff_skill_cnt: int,
    eff_faculty: int,
    last_contested: bool,
) -> bus.Omega_Tile_Proposal_64:
    prop = bus.Omega_Tile_Proposal_64(src_tile_id=bus.TILE_W0_SPINE, warp_gen=frame.warp_gen, cost_billed=1)

    k0 = bus.uni_get_knob(eff_bias, 0)
    k2 = bus.uni_get_knob(eff_bias, 2)
    k4 = bus.uni_get_knob(eff_bias, 4)
    k5 = bus.uni_get_knob(eff_bias, 5)
    k6 = bus.uni_get_knob(eff_bias, 6)
    k7 = bus.uni_get_knob(eff_bias, 7)

    has_learn = (eff_faculty & 1) != 0
    has_spine = bus.uni_has_skill_raw(eff_skills, eff_skill_cnt, bus.SKILL_SPINE_COMPRESS) or k6 >= 2 or k2 == 0
    has_noise = bus.uni_has_skill_raw(eff_skills, eff_skill_cnt, bus.SKILL_NOISE_TAG)
    has_wait = bus.uni_has_skill_raw(eff_skills, eff_skill_cnt, bus.SKILL_WAIT_CYCLE) or k7 >= 2
    has_loop = bus.uni_has_skill_raw(eff_skills, eff_skill_cnt, bus.SKILL_LOOP_CLOSURE)

    key = _w0_obs_key(eff_skills, eff_skill_cnt, eff_faculty, obs)
    mi = _w0_mem_touch(st, key, obs.last_delta_tag, obs.last_step_cost, last_contested)
    st.last_obs_key = key
    st.accum_delta = bus.i32(st.accum_delta + obs.last_delta_tag)
    prop.obs_key_out = key
    prop.flags |= bus.UNI_PROP_HAS_CMD

    if obs.is_exit_here:
        if obs.is_exit_open:
            st.wait_streak = 0
            prop.action_kind = bus.ACT_ENTER_EXIT
            return prop
        if has_wait or st.wait_streak < 2 + k7 * 2:
            st.wait_streak += 1
            st.stillness_ticks += 1
            if has_learn and st.wait_streak >= 3:
                prop.skill_push = bus.SKILL_WAIT_CYCLE
                prop.flags |= bus.UNI_PROP_HAS_SKILL
            prop.action_kind = bus.ACT_WAIT_STILL
            return prop
        st.wait_streak = 0

    if obs.is_unrewarded and st.curiosity_budget > 0:
        if st.probe_phase == 0 and (k5 >= 1 or has_loop or has_noise):
            st.probe_phase = 1
            st.spur_probes += 1
            prop.action_kind = bus.ACT_SPUR_PROBE
            return prop
        if st.probe_phase == 1:
            st.probe_first_val = obs.last_delta_tag
            st.probe_phase = 2
            st.spur_probes += 1
            prop.action_kind = bus.ACT_SPUR_PROBE
            return prop
        if st.probe_phase == 2:
            st.probe_second_val = obs.last_delta_tag
            st.probe_phase = 0
            if st.probe_first_val != st.probe_second_val:
                st.mem_slots[mi].status_flags |= 1 << 2
                st.noise_tags += 1
                st.curiosity_budget = 0
                if has_learn:
                    prop.skill_push = bus.SKILL_NOISE_TAG
                    prop.flags |= bus.UNI_PROP_HAS_SKILL
                prop.action_kind = bus.ACT_MOVE_PORT
                return prop
            else:
                st.curiosity_budget = st.curiosity_budget - 4 if st.curiosity_budget >= 4 else 0
                st.loop_probes += 1
                if has_learn and obs.last_delta_tag != 0:
                    prop.skill_push = bus.SKILL_LOOP_CLOSURE
                    prop.flags |= bus.UNI_PROP_HAS_SKILL
                prop.action_kind = bus.ACT_LOOP_PROBE
                return prop

    if obs.n_ports >= 2 and (k4 >= 2 or (has_loop and frame.tick < 6)) and st.curiosity_budget > 0 and frame.tick < 20:
        for p in range(obs.n_ports):
            if ((obs.admissible_mask >> p) & 1) == 0:
                continue
            if obs.port_obs_hint[p] != obs.obs_tag and st.mem_slots[mi].port_tries[p % 4] == 0 and obs.corridor_vib != 0:
                st.curiosity_budget = st.curiosity_budget - 1 if st.curiosity_budget > 0 else 0
                st.mem_slots[mi].port_tries[p % 4] += 1
                prop.action_kind = bus.ACT_MOVE_PORT
                prop.port = p
                return prop

    if st.mem_slots[mi].visit_cnt == 2 and has_spine and (not obs.has_piton) and st.piton_drops < 16:
        st.mem_slots[mi].status_flags |= 1 << 3
        st.piton_drops += 1
        if has_learn and st.piton_drops == 2:
            prop.skill_push = bus.SKILL_SPINE_COMPRESS
            prop.flags |= bus.UNI_PROP_HAS_SKILL
        prop.action_kind = bus.ACT_DROP_PITON
        return prop
    if st.mem_slots[mi].visit_cnt == 1 and obs.has_silk_mark == 0 and k2 >= 1 and st.silk_drops < 12 and (frame.tick % 5 == 0):
        st.silk_drops += 1
        prop.action_kind = bus.ACT_DROP_SILK
        return prop

    if obs.rev_blocked and st.spine_len > 0:
        st.spine_len -= 1
        st.molts += 1
        if has_learn:
            prop.flags |= bus.UNI_PROP_INC_MOLT

    rng = bus.Uni_Rng(state=st.rng_state)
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
        sc += bus.uni_rng_range(rng, 17)
        if sc > best_score:
            best_score = sc
            best_p = p
    st.rng_state = rng.state

    if best_p < 0:
        st.stillness_ticks += 1
        prop.action_kind = bus.ACT_WAIT_STILL
        return prop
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
    prop.action_kind = bus.ACT_MOVE_PORT
    prop.port = bp
    return prop
