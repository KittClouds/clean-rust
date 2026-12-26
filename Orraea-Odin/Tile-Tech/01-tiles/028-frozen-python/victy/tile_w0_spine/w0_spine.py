# Tile Omega-0 · Fang_of_Victory Spine (ZERO sibling tile imports — imports ONLY victy_bus!)
from __future__ import annotations

from dataclasses import dataclass, field

from ..victy_bus import bus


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
    mem_slots: list[W0_Mem_Slot] = field(default_factory=lambda: [W0_Mem_Slot() for _ in range(bus.VICTY_MAX_MEM)])
    mem_cap: int = 0
    mem_used: int = 0
    spine_len: int = 0
    spine_cap: int = 0
    use_path_hist: bool = False
    last_action_port: int = 0
    prev_step_valid: bool = False
    noise_streak: int = 0
    spine_ports: list[int] = field(default_factory=lambda: [0] * 64)
    spine_keys: list[int] = field(default_factory=lambda: [0] * 64)
    accum_delta: int = 0
    last_obs_key: int = 0
    wait_streak: int = 0
    stillness_ticks: int = 0
    silk_drops: int = 0
    piton_drops: int = 0
    contested_events: int = 0
    evictions: int = 0
    molts: int = 0
    local_step_hist: int = 0
    rng_state: int = 0


def w0_init(mem_cap: int, use_path_hist: bool, seed: int) -> W0_Spine_State:
    st = W0_Spine_State()
    st.mem_cap = mem_cap if mem_cap <= bus.VICTY_MAX_MEM else bus.VICTY_MAX_MEM
    st.spine_cap = 64
    st.use_path_hist = use_path_hist
    st.rng_state = (seed ^ 0xA11A_B021_2026_0001) & bus.U64_MASK
    return st


def w0_propose(
    st: W0_Spine_State,
    frame: bus.Omega_Seam_Frame_64,
    obs: bus.Victy_Obs,
    eff_bias: int,
    eff_skills: list[int],
    eff_cnt: int,
    eff_fac: int,
    last_cont: bool,
) -> bus.Omega_Tile_Proposal_64:
    prop = bus.Omega_Tile_Proposal_64(
        src_tile_id=bus.TILE_W0_SPINE,
        warp_gen=frame.warp_gen,
        cost_billed=1,
        flags=bus.VICTY_PROP_HAS_CMD,
    )

    h = (obs.obs_tag * 0x9E37_79B9_7F4A_7C15) & bus.U64_MASK
    h = bus.victy_mix64(h, obs.n_ports)
    if (not bus.victy_has_skill_raw(eff_skills, eff_cnt, bus.SKILL_WARDROBE_NORM)) and (eff_fac & (1 << 3)) == 0:
        h = bus.victy_mix64(h, bus.trunc_div(obs.last_delta, 90) & bus.U64_MASK)
    if st.use_path_hist:
        h = bus.victy_mix64(h, st.local_step_hist)
    key = h & bus.U32_MASK
    prop.obs_key_out = key
    st.last_obs_key = key

    delta16 = bus.i16(obs.last_delta)
    mi = -1
    for i in range(st.mem_used):
        if (st.mem_slots[i].status_flags & 1) != 0 and st.mem_slots[i].obs_key == key:
            mi = i
            break
    if mi >= 0:
        if st.mem_slots[mi].visit_cnt < 65000:
            st.mem_slots[mi].visit_cnt += 1
        if last_cont or (st.mem_slots[mi].est_delta != 0 and bus.victy_iabs32(bus.i32(bus.i16(delta16 - st.mem_slots[mi].est_delta))) > 160):
            st.mem_slots[mi].status_flags |= 2
            st.contested_events += 1
            prop.flags |= bus.VICTY_PROP_CONTRAD_ECHO
        st.mem_slots[mi].est_delta = delta16
        st.mem_slots[mi].est_cost = obs.last_cost
    else:
        if st.mem_used < st.mem_cap:
            mi = st.mem_used
            st.mem_used += 1
        else:
            mi = 0
            bv = 65535
            for i in range(st.mem_used):
                if (st.mem_slots[i].status_flags & 8) != 0:
                    continue
                if st.mem_slots[i].visit_cnt < bv:
                    bv = st.mem_slots[i].visit_cnt
                    mi = i
            st.evictions += 1
        st.mem_slots[mi] = W0_Mem_Slot(obs_key=key, visit_cnt=1, status_flags=1, est_delta=delta16, est_cost=obs.last_cost)

    k0 = bus.victy_get_knob(eff_bias, 0)
    k2 = bus.victy_get_knob(eff_bias, 2)
    k4 = bus.victy_get_knob(eff_bias, 4)
    k6 = bus.victy_get_knob(eff_bias, 6)
    has_learn = (eff_fac & 1) != 0
    has_spine = bus.victy_has_skill_raw(eff_skills, eff_cnt, bus.SKILL_SPINE_COMPRESS) or k6 >= 2 or k2 == 0

    if obs.is_exit:
        prop.action_kind = bus.ACT_EXIT
        return prop
    if st.mem_slots[mi].visit_cnt == 2 and has_spine and (not obs.has_piton) and st.piton_drops < 16:
        st.mem_slots[mi].status_flags |= 8
        st.piton_drops += 1
        if has_learn and st.piton_drops == 2:
            prop.skill_push = bus.SKILL_SPINE_COMPRESS
            prop.flags |= bus.VICTY_PROP_HAS_SKILL
        prop.action_kind = bus.ACT_PITON_DROP
        return prop
    if st.mem_slots[mi].visit_cnt == 1 and obs.has_silk == 0 and k2 >= 1 and st.silk_drops < 12 and (frame.tick % 5 == 0):
        st.silk_drops += 1
        prop.action_kind = bus.ACT_SILK_MARK
        return prop

    if obs.rev_blocked and st.spine_len > 0:
        st.spine_len -= 1
        st.molts += 1
        if has_learn:
            prop.flags |= bus.VICTY_PROP_INC_MOLT

    rng = bus.Victy_Rng(state=st.rng_state)
    best_p = -1
    best_sc = -1_000_000
    for p in range(obs.n_ports):
        if ((obs.adm_mask >> p) & 1) == 0:
            continue
        sc = 100
        sc -= st.mem_slots[mi].port_tries[p % 4] * 45
        sc -= obs.port_silk[p] * (18 if has_spine else 8)
        if obs.port_piton[p]:
            pit_match = (not obs.use_tags) or (obs.port_pit_own[p] == obs.actor_id)
            if pit_match:
                sc += -35 if has_spine else 5
        sc -= obs.port_costs[p] * (3 + k0 * 2)
        if k4 >= 2 and obs.port_obs[p] != obs.obs_tag:
            sc += 10
        sc += bus.victy_rng_range(rng, 17)
        if sc > best_sc:
            best_sc = sc
            best_p = p
    st.rng_state = rng.state
    if best_p < 0:
        st.stillness_ticks += 1
        prop.action_kind = bus.ACT_STILLNESS
        return prop
    bp = best_p
    if st.mem_slots[mi].port_tries[bp % 4] < 250:
        st.mem_slots[mi].port_tries[bp % 4] += 1
    st.local_step_hist = (st.local_step_hist * 7 + (bp + 1)) & 0xFFFF
    prop.action_kind = bus.ACT_MOVE
    prop.port = bp
    return prop
