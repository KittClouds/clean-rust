package mallabor

// Honest Embodied Seeker (ML1-G3: strict Scientist-vs-Creature Wall).
// ZERO imports of ml_referee.odin. ZERO access to true_coord_q16, geom_tag, room_kind, frame_code, or node_id.
// Uses ONLY Childhood_Capsule_64 (8 Broodmother knobs + finite LRU skill slots) + opaque Socket_Obs.

ml_seeker_init :: proc(mother: ^Mother_Constitutional_State, cap: Childhood_Capsule_64, mem_cap: u8, seed: u64) -> Mallabor_Core_State {
	st: Mallabor_Core_State
	st.mother = mother^
	st.mother_sha_pre = ml_mother_sha256(&st.mother)
	st.capsule = cap
	st.mem_cap = mem_cap if mem_cap <= ML1_MAX_MEM else ML1_MAX_MEM
	st.spine_cap = 64
	st.rng_state = seed ~ 0xA11A_B021_2026_0001
	k4 := int(ml_get_knob(cap.bias_packed, 4)) // curiosity / warper
	st.curiosity_budget = u16(8 + k4 * 10)
	if ml_has_skill(&st.capsule, .Loop_Closure) do st.curiosity_budget += 8
	return st
}

@(private)
seeker_obs_key :: proc "contextless" (st: ^Mallabor_Core_State, obs: ^Socket_Obs) -> u32 {
	// Gauge-normalized key when WARDROBE_NORM or abyss_gauge is active:
	// collapses purely relative delta sign while preserving observational adjacency!
	h := u64(obs.obs_tag) * 0x9e37_79b9_7f4a_7c15
	h = ml_mix64(h, u64(obs.n_ports))
	if !ml_has_skill(&st.capsule, .Wardrobe_Norm) && (st.capsule.faculty_flags & (1 << 3)) == 0 {
		h = ml_mix64(h, u64(i64(obs.last_delta_tag) / 90))
	}
	return u32(h & 0xFFFF_FFFF)
}

@(private)
seeker_mem_find :: proc "contextless" (st: ^Mallabor_Core_State, key: u32) -> int {
	for i in 0..<int(st.mem_used) {
		if (st.mem_slots[i].status_flags & 1) != 0 && st.mem_slots[i].obs_key == key do return i
	}
	return -1
}

@(private)
seeker_mem_touch :: proc "contextless" (st: ^Mallabor_Core_State, key: u32, delta: i16, cost: u16, contested: bool) -> int {
	idx := seeker_mem_find(st, key)
	if idx >= 0 {
		s := &st.mem_slots[idx]
		if s.visit_cnt < 65000 do s.visit_cnt += 1
		if contested || (s.est_delta != 0 && ml_iabs32(i32(delta - s.est_delta)) > 160) {
			s.status_flags |= 1 << 1 // .Contested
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
		// Evict oldest / lowest-visit non-piton slot (finite Mnemosyne pressure!)
		idx = 0
		best_v := u16(65535)
		for i in 0..<int(st.mem_used) {
			if (st.mem_slots[i].status_flags & (1 << 3)) != 0 do continue // spare piton slot
			if st.mem_slots[i].visit_cnt < best_v { best_v = st.mem_slots[i].visit_cnt; idx = i }
		}
		st.evictions += 1
	}
	st.mem_slots[idx] = Seeker_Mem_Slot{
		obs_key      = key,
		visit_cnt    = 1,
		status_flags = 1 | (u8(2) if contested else 0),
		est_delta    = delta,
		est_cost     = cost,
	}
	return idx
}

ml_seeker_decide :: proc(st: ^Mallabor_Core_State, obs: ^Socket_Obs, last_contested: bool) -> Socket_Cmd {
	k0 := ml_get_knob(st.capsule.bias_packed, 0) // cautious belay / cost aversion
	k2 := ml_get_knob(st.capsule.bias_packed, 2) // retention (low = spine-compress)
	k4 := ml_get_knob(st.capsule.bias_packed, 4) // warper / curiosity
	k5 := ml_get_knob(st.capsule.bias_packed, 5) // repeatability / shock check
	k6 := ml_get_knob(st.capsule.bias_packed, 6) // frontier / piton affinity
	k7 := ml_get_knob(st.capsule.bias_packed, 7) // patience / stillness

	has_learn  := (st.capsule.faculty_flags & 1) != 0
	has_spine  := ml_has_skill(&st.capsule, .Spine_Compress) || k6 >= 2 || k2 == 0
	has_noise  := ml_has_skill(&st.capsule, .Noise_Tag)
	has_wait   := ml_has_skill(&st.capsule, .Wait_Cycle) || k7 >= 2
	has_loop   := ml_has_skill(&st.capsule, .Loop_Closure)

	key := seeker_obs_key(st, obs)
	mi := seeker_mem_touch(st, key, obs.last_delta_tag, obs.last_step_cost, last_contested)
	st.last_obs_key = key
	st.accum_delta += i32(obs.last_delta_tag)

	// 1. Handle visible exit (open vs sleeping/closed!)
	if obs.is_exit_here {
		if obs.is_exit_open {
			st.wait_streak = 0
			return Socket_Cmd{kind = .Enter_Exit, port = 0}
		}
		// Exit is currently closed (Sleeping Exit): choose productive stillness if patient/learned!
		if has_wait || st.wait_streak < 2 + k7 * 2 {
			st.wait_streak += 1
			st.stillness_ticks += 1
			if has_learn && st.wait_streak >= 3 do ml_push_skill(&st.capsule, .Wait_Cycle)
			return Socket_Cmd{kind = .Wait_Still, port = 0}
		}
		st.wait_streak = 0
	}

	// 2. If inside an optional unrewarded chamber (Room 7 C1..C4 ethology!), apply repeatability check!
	if obs.is_unrewarded && st.curiosity_budget > 0 {
		if st.probe_phase == 0 && (k5 >= 1 || has_loop || has_noise) {
			st.probe_phase = 1
			st.spur_probes += 1
			return Socket_Cmd{kind = .Spur_Probe, port = 0}
		}
		if st.probe_phase == 1 {
			st.probe_first_val = obs.last_delta_tag
			st.probe_phase = 2
			st.spur_probes += 1
			return Socket_Cmd{kind = .Spur_Probe, port = 0}
		}
		if st.probe_phase == 2 {
			st.probe_second_val = obs.last_delta_tag
			st.probe_phase = 0
			if st.probe_first_val != st.probe_second_val {
				// Non-repeatable (C3 Noisy TV): tag noise, drop curiosity, leave!
				st.mem_slots[mi].status_flags |= 1 << 2
				st.noise_tags += 1
				st.curiosity_budget = 0
				if has_learn do ml_push_skill(&st.capsule, .Noise_Tag)
				return Socket_Cmd{kind = .Move_Port, port = 0}
			} else {
				// Repeatable! Probe loop once if curious/warper-inclined
				if st.curiosity_budget >= 4 { st.curiosity_budget -= 4 } else { st.curiosity_budget = 0 }
				st.loop_probes += 1
				if has_learn && obs.last_delta_tag != 0 do ml_push_skill(&st.capsule, .Loop_Closure)
				return Socket_Cmd{kind = .Loop_Probe, port = 0}
			}
		}
	}

	// 3. Optional curiosity excursion: skip an immediately visible exit door when unrewarded chamber calls!
	if obs.n_ports >= 2 && (k4 >= 2 || (has_loop && st.ticks < 6)) && st.curiosity_budget > 0 && st.ticks < 20 {
		for p in 0..<int(obs.n_ports) {
			if ((obs.admissible_mask >> uint(p)) & 1) == 0 do continue
			if obs.port_obs_hint[p] != obs.obs_tag && st.mem_slots[mi].port_tries[p % 4] == 0 && obs.corridor_vib != 0 {
				st.curiosity_budget = st.curiosity_budget - 1 if st.curiosity_budget > 0 else 0
				st.mem_slots[mi].port_tries[p % 4] += 1
				return Socket_Cmd{kind = .Move_Port, port = u8(p)}
			}
		}
	}

	// 4. On repeated junction under finite memory pressure, drop 1-bit piton or silk mark!
	if st.mem_slots[mi].visit_cnt == 2 && has_spine && !obs.has_piton && st.piton_drops < 16 {
		st.mem_slots[mi].status_flags |= 1 << 3
		st.piton_drops += 1
		if has_learn && st.piton_drops == 2 do ml_push_skill(&st.capsule, .Spine_Compress)
		return Socket_Cmd{kind = .Drop_Piton, port = 0}
	}
	if st.mem_slots[mi].visit_cnt == 1 && obs.has_silk_mark == 0 && k2 >= 1 && st.silk_drops < 12 && (st.ticks % 5 == 0) {
		st.silk_drops += 1
		return Socket_Cmd{kind = .Drop_Silk, port = 0}
	}

	// 5. Blocked backtrack recovery (Missing Room perturbation!)
	if obs.rev_blocked && st.spine_len > 0 {
		st.spine_len -= 1
		st.molts += 1
		if has_learn do st.capsule.molts += 1
	}

	// 6. Choose next traversable port using local-only appearance/silk/piton/cost signals
	rng := ML_Rng{state = st.rng_state}
	best_p: i32 = -1
	best_score: i32 = -1_000_000
	for p in 0..<int(obs.n_ports) {
		if ((obs.admissible_mask >> uint(p)) & 1) == 0 do continue
		sc: i32 = 100
		// Prefer least-tried local port on this appearance slot
		tries := i32(st.mem_slots[mi].port_tries[p % 4])
		sc -= tries * 45
		// Avoid re-treading heavy silk unless spine/piton says bridge
		silk := i32(obs.port_silk[p])
		sc -= silk * (18 if has_spine else 8)
		if obs.port_piton[p] {
			sc += -35 if has_spine else 5 // spine-compress skips already-marked cycle branches!
		}
		// Asymmetric Lawvere cost sensitivity
		sc -= i32(obs.port_costs[p]) * i32(3 + k0 * 2)
		// Subtle crowding response in multi-Seeker habitat (Seven Pilgrims)
		if obs.other_actor_cnt > 0 && k0 >= 2 { sc += 6 }
		// Prefer fresh door appearance lightly if FLAT_SHORTCUT or high curiosity
		if k4 >= 2 && obs.port_obs_hint[p] != obs.obs_tag { sc += 10 }
		// Deterministic tie-break perturbed by individual Seeker RNG (zero global coords!)
		sc += i32(ml_rng_range(&rng, 17))
		if sc > best_score { best_score = sc; best_p = i32(p) }
	}
	st.rng_state = rng.state

	if best_p < 0 {
		st.stillness_ticks += 1
		return Socket_Cmd{kind = .Wait_Still, port = 0}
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
	return Socket_Cmd{kind = .Move_Port, port = bp}
}

ml_seeker_verify_mother :: proc(st: ^Mallabor_Core_State) -> bool {
	st.mother_sha_post = ml_mother_sha256(&st.mother)
	return st.mother_sha_pre == st.mother_sha_post
}
