package victy_w0_spine

// Tile Omega-0 · Fang_of_Victory Spine (ZERO sibling imports — imports ONLY victy_bus!)
// Exact ml2_seeker_episode semantics + use_path_hist (X3) + piton_owner tags + internal contradiction echo!

import bus "../victy_bus"

W0_Mem_Slot :: struct {
	obs_key:      u32,
	visit_cnt:    u16,
	last_port:    u8,
	status_flags: u8,
	est_delta:    i16,
	est_cost:     u16,
	back_port:    u8,
	pad_u8:       u8,
	port_tries:   [4]u8,
}

W0_Spine_State :: struct #align(64) {
	mem_slots:        [bus.VICTY_MAX_MEM]W0_Mem_Slot,
	mem_cap:          u8,
	mem_used:         u8,
	spine_len:        u8,
	spine_cap:        u8,
	use_path_hist:    bool,
	last_action_port: u8,
	prev_step_valid:  bool,
	noise_streak:     u8,
	spine_ports:      [64]u8,
	spine_keys:       [64]u32,
	accum_delta:      i32,
	last_obs_key:     u32,
	wait_streak:      u8,
	pad_u8:           u8,
	stillness_ticks:  u32,
	silk_drops:       u16,
	piton_drops:      u16,
	contested_events: u16,
	evictions:        u16,
	molts:            u16,
	local_step_hist:  u32,
	rng_state:        u64,
}
#assert(size_of(W0_Spine_State) <= 2048)

w0_init :: proc "contextless" (mem_cap: u8, use_path_hist: bool, seed: u64) -> W0_Spine_State {
	st: W0_Spine_State
	st.mem_cap = mem_cap if mem_cap <= bus.VICTY_MAX_MEM else bus.VICTY_MAX_MEM
	st.spine_cap = 64
	st.use_path_hist = use_path_hist
	st.rng_state = seed ~ 0xA11A_B021_2026_0001
	return st
}

w0_propose :: proc "contextless" (
	st: ^W0_Spine_State,
	frame: ^bus.Omega_Seam_Frame_64,
	obs: ^bus.Victy_Obs,
	eff_bias: u32,
	eff_skills: [4]u8,
	eff_cnt: u8,
	eff_fac: u16,
	last_cont: bool,
) -> (prop: bus.Omega_Tile_Proposal_64) {
	prop.src_tile_id = u8(bus.Victy_Tile_Id.W0_Spine)
	prop.warp_gen = frame.warp_gen
	prop.cost_billed = 1
	prop.flags |= bus.VICTY_PROP_HAS_CMD

	h := u64(obs.obs_tag) * 0x9e37_79b9_7f4a_7c15
	h = bus.victy_mix64(h, u64(obs.n_ports))
	if !bus.victy_has_skill_raw(eff_skills, eff_cnt, .Wardrobe_Norm) && (eff_fac & (1 << 3)) == 0 {
		h = bus.victy_mix64(h, u64(i64(obs.last_delta) / 90))
	}
	if st.use_path_hist {
		h = bus.victy_mix64(h, u64(st.local_step_hist))
	}
	key := u32(h & 0xFFFF_FFFF)
	prop.obs_key_out = key
	st.last_obs_key = key

	mi := -1
	for i in 0 ..< int(st.mem_used) {
		if (st.mem_slots[i].status_flags & 1) != 0 && st.mem_slots[i].obs_key == key { mi = i; break }
	}
	if mi >= 0 {
		if st.mem_slots[mi].visit_cnt < 65000 { st.mem_slots[mi].visit_cnt += 1 }
		if last_cont || (st.mem_slots[mi].est_delta != 0 && bus.victy_iabs32(i32(obs.last_delta - st.mem_slots[mi].est_delta)) > 160) {
			st.mem_slots[mi].status_flags |= 2
			st.contested_events += 1
			prop.flags |= bus.VICTY_PROP_CONTRAD_ECHO // Echoes internal contradiction back to W2 Jester next tick!
		}
		st.mem_slots[mi].est_delta = obs.last_delta
		st.mem_slots[mi].est_cost = obs.last_cost
	} else {
		if st.mem_used < st.mem_cap {
			mi = int(st.mem_used); st.mem_used += 1
		} else {
			mi = 0; bv := u16(65535)
			for i in 0 ..< int(st.mem_used) {
				if (st.mem_slots[i].status_flags & 8) != 0 { continue }
				if st.mem_slots[i].visit_cnt < bv { bv = st.mem_slots[i].visit_cnt; mi = i }
			}
			st.evictions += 1
		}
		st.mem_slots[mi] = W0_Mem_Slot{obs_key = key, visit_cnt = 1, status_flags = 1, est_delta = obs.last_delta, est_cost = obs.last_cost}
	}

	k0 := bus.victy_get_knob(eff_bias, 0)
	k2 := bus.victy_get_knob(eff_bias, 2)
	k4 := bus.victy_get_knob(eff_bias, 4)
	k6 := bus.victy_get_knob(eff_bias, 6)
	has_learn := (eff_fac & 1) != 0
	has_spine := bus.victy_has_skill_raw(eff_skills, eff_cnt, .Spine_Compress) || k6 >= 2 || k2 == 0

	if obs.is_exit {
		prop.action_kind = u8(bus.Victy_Action.Exit)
		return prop
	}
	if st.mem_slots[mi].visit_cnt == 2 && has_spine && !obs.has_piton && st.piton_drops < 16 {
		st.mem_slots[mi].status_flags |= 8
		st.piton_drops += 1
		if has_learn && st.piton_drops == 2 {
			prop.skill_push = u8(bus.Victy_Skill_Id.Spine_Compress)
			prop.flags |= bus.VICTY_PROP_HAS_SKILL
		}
		prop.action_kind = u8(bus.Victy_Action.Piton_Drop)
		return prop
	}
	if st.mem_slots[mi].visit_cnt == 1 && obs.has_silk == 0 && k2 >= 1 && st.silk_drops < 12 && (frame.tick % 5 == 0) {
		st.silk_drops += 1
		prop.action_kind = u8(bus.Victy_Action.Silk_Mark)
		return prop
	}

	if obs.rev_blocked && st.spine_len > 0 {
		st.spine_len -= 1
		st.molts += 1
		if has_learn { prop.flags |= bus.VICTY_PROP_INC_MOLT }
	}
	rng := bus.Victy_Rng{state = st.rng_state}
	best_p: i32 = -1; best_sc: i32 = -1_000_000
	for p in 0 ..< int(obs.n_ports) {
		if ((obs.adm_mask >> uint(p)) & 1) == 0 { continue }
		sc: i32 = 100
		sc -= i32(st.mem_slots[mi].port_tries[p % 4]) * 45
		sc -= i32(obs.port_silk[p]) * (18 if has_spine else 8)
		if obs.port_piton[p] {
			pit_match := (!obs.use_tags) || (obs.port_pit_own[p] == i8(obs.actor_id))
			if pit_match { sc += -35 if has_spine else 5 }
		}
		sc -= i32(obs.port_costs[p]) * i32(3 + k0 * 2)
		if k4 >= 2 && obs.port_obs[p] != obs.obs_tag { sc += 10 }
		sc += i32(bus.victy_rng_range(&rng, 17))
		if sc > best_sc { best_sc = sc; best_p = i32(p) }
	}
	st.rng_state = rng.state
	if best_p < 0 {
		st.stillness_ticks += 1
		prop.action_kind = u8(bus.Victy_Action.Stillness)
		return prop
	}
	bp := u8(best_p)
	if st.mem_slots[mi].port_tries[bp % 4] < 250 { st.mem_slots[mi].port_tries[bp % 4] += 1 }
	st.local_step_hist = (st.local_step_hist * 7 + u32(bp + 1)) & 0xFFFF
	prop.action_kind = u8(bus.Victy_Action.Move)
	prop.port = bp
	return prop
}
