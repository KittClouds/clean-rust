package uni_w0_spine

// Tile Omega-0 · Spine & Embodiment (ZERO sibling tile imports — imports ONLY uni_bus!)
// Owns Seeker_Mem_Slot[32], spine_ports[64], spine_keys[64], accum_delta, probe phase, RNG.

import bus "../uni_bus"

W0_Mem_Slot :: struct {
	obs_key:      u32,
	visit_cnt:    u16,
	last_port:    u8,
	status_flags: u8, // bit0=valid, bit1=contested, bit2=noisy_tagged, bit3=piton_marked
	est_delta:    i16,
	est_cost:     u16,
	back_port:    u8,
	pad_u8:       u8,
	port_tries:   [4]u8,
}

W0_Spine_State :: struct #align(64) {
	mem_slots:        [bus.UNI_MAX_MEM]W0_Mem_Slot,
	mem_cap:          u8,
	mem_used:         u8,
	spine_len:        u8,
	spine_cap:        u8,
	spine_ports:      [64]u8,
	spine_keys:       [64]u32,
	accum_delta:      i32,
	last_obs_key:     u32,
	last_action_port: u8,
	prev_step_valid:  bool,
	wait_streak:      u8,
	probe_phase:      u8,
	probe_first_val:  i16,
	probe_second_val: i16,
	curiosity_budget: u16,
	stillness_ticks:  u32,
	loop_probes:      u16,
	spur_probes:      u16,
	silk_drops:       u16,
	piton_drops:      u16,
	contested_events: u16,
	noise_tags:       u16,
	evictions:        u16,
	molts:            u16,
	rng_state:        u64,
}
#assert(size_of(W0_Spine_State) <= 2048)

w0_init :: proc "contextless" (bias_packed: u32, skills: [4]u8, skill_cnt: u8, mem_cap: u8, seed: u64) -> W0_Spine_State {
	st: W0_Spine_State
	st.mem_cap = mem_cap if mem_cap <= bus.UNI_MAX_MEM else bus.UNI_MAX_MEM
	st.spine_cap = 64
	st.rng_state = seed ~ 0xA11A_B021_2026_0001
	k4 := int(bus.uni_get_knob(bias_packed, 4))
	st.curiosity_budget = u16(8 + k4 * 10)
	if bus.uni_has_skill_raw(skills, skill_cnt, .Loop_Closure) {
		st.curiosity_budget += 8
	}
	return st
}

@(private)
w0_obs_key :: proc "contextless" (skills: [4]u8, skill_cnt: u8, faculty_flags: u16, obs: ^bus.Uni_Obs) -> u32 {
	h := u64(obs.obs_tag) * 0x9e37_79b9_7f4a_7c15
	h = bus.uni_mix64(h, u64(obs.n_ports))
	if !bus.uni_has_skill_raw(skills, skill_cnt, .Wardrobe_Norm) && (faculty_flags & (1 << 3)) == 0 {
		h = bus.uni_mix64(h, u64(i64(obs.last_delta_tag) / 90))
	}
	return u32(h & 0xFFFF_FFFF)
}

@(private)
w0_mem_find :: proc "contextless" (st: ^W0_Spine_State, key: u32) -> int {
	for i in 0 ..< int(st.mem_used) {
		if (st.mem_slots[i].status_flags & 1) != 0 && st.mem_slots[i].obs_key == key { return i }
	}
	return -1
}

@(private)
w0_mem_touch :: proc "contextless" (st: ^W0_Spine_State, key: u32, delta: i16, cost: u16, contested: bool) -> int {
	idx := w0_mem_find(st, key)
	if idx >= 0 {
		s := &st.mem_slots[idx]
		if s.visit_cnt < 65000 { s.visit_cnt += 1 }
		if contested || (s.est_delta != 0 && bus.uni_iabs32(i32(delta - s.est_delta)) > 160) {
			s.status_flags |= 1 << 1
			st.contested_events += 1
		}
		s.est_delta = delta
		s.est_cost = cost
		return idx
	}
	if st.mem_used < st.mem_cap {
		idx = int(st.mem_used)
		st.mem_used += 1
	} else {
		idx = 0
		best_v := u16(65535)
		for i in 0 ..< int(st.mem_used) {
			if (st.mem_slots[i].status_flags & (1 << 3)) != 0 { continue }
			if st.mem_slots[i].visit_cnt < best_v { best_v = st.mem_slots[i].visit_cnt; idx = i }
		}
		st.evictions += 1
	}
	st.mem_slots[idx] = W0_Mem_Slot{
		obs_key      = key,
		visit_cnt    = 1,
		status_flags = 1 | (u8(2) if contested else 0),
		est_delta    = delta,
		est_cost     = cost,
	}
	return idx
}

w0_propose :: proc "contextless" (
	st: ^W0_Spine_State,
	frame: ^bus.Omega_Seam_Frame_64,
	obs: ^bus.Uni_Obs,
	eff_bias: u32,
	eff_skills: [4]u8,
	eff_skill_cnt: u8,
	eff_faculty: u16,
	last_contested: bool,
) -> (prop: bus.Omega_Tile_Proposal_64) {
	prop.src_tile_id = u8(bus.Uni_Tile_Id.W0_Spine)
	prop.warp_gen = frame.warp_gen
	prop.cost_billed = 1 // Spine decision rent (Golden Ledger!)

	k0 := bus.uni_get_knob(eff_bias, 0)
	k2 := bus.uni_get_knob(eff_bias, 2)
	k4 := bus.uni_get_knob(eff_bias, 4)
	k5 := bus.uni_get_knob(eff_bias, 5)
	k6 := bus.uni_get_knob(eff_bias, 6)
	k7 := bus.uni_get_knob(eff_bias, 7)

	has_learn := (eff_faculty & 1) != 0
	has_spine := bus.uni_has_skill_raw(eff_skills, eff_skill_cnt, .Spine_Compress) || k6 >= 2 || k2 == 0
	has_noise := bus.uni_has_skill_raw(eff_skills, eff_skill_cnt, .Noise_Tag)
	has_wait  := bus.uni_has_skill_raw(eff_skills, eff_skill_cnt, .Wait_Cycle) || k7 >= 2
	has_loop  := bus.uni_has_skill_raw(eff_skills, eff_skill_cnt, .Loop_Closure)

	key := w0_obs_key(eff_skills, eff_skill_cnt, eff_faculty, obs)
	mi := w0_mem_touch(st, key, obs.last_delta_tag, obs.last_step_cost, last_contested)
	st.last_obs_key = key
	st.accum_delta += i32(obs.last_delta_tag)
	prop.obs_key_out = key
	prop.flags |= bus.UNI_PROP_HAS_CMD

	// 1. Visible exit
	if obs.is_exit_here {
		if obs.is_exit_open {
			st.wait_streak = 0
			prop.action_kind = u8(bus.Uni_Action.Enter_Exit)
			return prop
		}
		if has_wait || st.wait_streak < 2 + k7 * 2 {
			st.wait_streak += 1
			st.stillness_ticks += 1
			if has_learn && st.wait_streak >= 3 {
				prop.skill_push = u8(bus.Uni_Skill_Id.Wait_Cycle)
				prop.flags |= bus.UNI_PROP_HAS_SKILL
			}
			prop.action_kind = u8(bus.Uni_Action.Wait_Still)
			return prop
		}
		st.wait_streak = 0
	}

	// 2. Unrewarded chamber repeatability check
	if obs.is_unrewarded && st.curiosity_budget > 0 {
		if st.probe_phase == 0 && (k5 >= 1 || has_loop || has_noise) {
			st.probe_phase = 1
			st.spur_probes += 1
			prop.action_kind = u8(bus.Uni_Action.Spur_Probe)
			return prop
		}
		if st.probe_phase == 1 {
			st.probe_first_val = obs.last_delta_tag
			st.probe_phase = 2
			st.spur_probes += 1
			prop.action_kind = u8(bus.Uni_Action.Spur_Probe)
			return prop
		}
		if st.probe_phase == 2 {
			st.probe_second_val = obs.last_delta_tag
			st.probe_phase = 0
			if st.probe_first_val != st.probe_second_val {
				st.mem_slots[mi].status_flags |= 1 << 2
				st.noise_tags += 1
				st.curiosity_budget = 0
				if has_learn {
					prop.skill_push = u8(bus.Uni_Skill_Id.Noise_Tag)
					prop.flags |= bus.UNI_PROP_HAS_SKILL
				}
				prop.action_kind = u8(bus.Uni_Action.Move_Port)
				return prop
			} else {
				if st.curiosity_budget >= 4 { st.curiosity_budget -= 4 } else { st.curiosity_budget = 0 }
				st.loop_probes += 1
				if has_learn && obs.last_delta_tag != 0 {
					prop.skill_push = u8(bus.Uni_Skill_Id.Loop_Closure)
					prop.flags |= bus.UNI_PROP_HAS_SKILL
				}
				prop.action_kind = u8(bus.Uni_Action.Loop_Probe)
				return prop
			}
		}
	}

	// 3. Optional curiosity excursion
	if obs.n_ports >= 2 && (k4 >= 2 || (has_loop && frame.tick < 6)) && st.curiosity_budget > 0 && frame.tick < 20 {
		for p in 0 ..< int(obs.n_ports) {
			if ((obs.admissible_mask >> uint(p)) & 1) == 0 { continue }
			if obs.port_obs_hint[p] != obs.obs_tag && st.mem_slots[mi].port_tries[p % 4] == 0 && obs.corridor_vib != 0 {
				st.curiosity_budget = st.curiosity_budget - 1 if st.curiosity_budget > 0 else 0
				st.mem_slots[mi].port_tries[p % 4] += 1
				prop.action_kind = u8(bus.Uni_Action.Move_Port)
				prop.port = u8(p)
				return prop
			}
		}
	}

	// 4. Piton or silk mark under finite memory pressure
	if st.mem_slots[mi].visit_cnt == 2 && has_spine && !obs.has_piton && st.piton_drops < 16 {
		st.mem_slots[mi].status_flags |= 1 << 3
		st.piton_drops += 1
		if has_learn && st.piton_drops == 2 {
			prop.skill_push = u8(bus.Uni_Skill_Id.Spine_Compress)
			prop.flags |= bus.UNI_PROP_HAS_SKILL
		}
		prop.action_kind = u8(bus.Uni_Action.Drop_Piton)
		return prop
	}
	if st.mem_slots[mi].visit_cnt == 1 && obs.has_silk_mark == 0 && k2 >= 1 && st.silk_drops < 12 && (frame.tick % 5 == 0) {
		st.silk_drops += 1
		prop.action_kind = u8(bus.Uni_Action.Drop_Silk)
		return prop
	}

	// 5. Blocked backtrack recovery
	if obs.rev_blocked && st.spine_len > 0 {
		st.spine_len -= 1
		st.molts += 1
		if has_learn { prop.flags |= bus.UNI_PROP_INC_MOLT }
	}

	// 6. Local-only port choice
	rng := bus.Uni_Rng{state = st.rng_state}
	best_p: i32 = -1
	best_score: i32 = -1_000_000
	for p in 0 ..< int(obs.n_ports) {
		if ((obs.admissible_mask >> uint(p)) & 1) == 0 { continue }
		sc: i32 = 100
		tries := i32(st.mem_slots[mi].port_tries[p % 4])
		sc -= tries * 45
		silk := i32(obs.port_silk[p])
		sc -= silk * (18 if has_spine else 8)
		if obs.port_piton[p] {
			sc += -35 if has_spine else 5
		}
		sc -= i32(obs.port_costs[p]) * i32(3 + k0 * 2)
		if obs.other_actor_cnt > 0 && k0 >= 2 { sc += 6 }
		if k4 >= 2 && obs.port_obs_hint[p] != obs.obs_tag { sc += 10 }
		sc += i32(bus.uni_rng_range(&rng, 17))
		if sc > best_score { best_score = sc; best_p = i32(p) }
	}
	st.rng_state = rng.state

	if best_p < 0 {
		st.stillness_ticks += 1
		prop.action_kind = u8(bus.Uni_Action.Wait_Still)
		return prop
	}
	bp := u8(best_p)
	if st.mem_slots[mi].port_tries[bp % 4] < 250 { st.mem_slots[mi].port_tries[bp % 4] += 1 }
	st.mem_slots[mi].last_port = bp
	if has_spine && int(st.spine_len) < int(st.spine_cap) {
		st.spine_ports[st.spine_len] = bp
		st.spine_keys[st.spine_len] = key
		st.spine_len += 1
	}
	st.last_action_port = bp
	st.prev_step_valid = true
	prop.action_kind = u8(bus.Uni_Action.Move_Port)
	prop.port = bp
	return prop
}
