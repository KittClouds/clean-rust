package mallabor_a004

// ============================================================================
// MALLABOR-a004 Blocks M1..M5 (794,112 episodes total -> 48.47 MiB .bin).
//   M1: Museum of Unawakened Gods (262,144 eps, Spine_Compress UNSEEDED)
//   M2: Clean Cathedral_P2b & Piton Commons (17,920 eps, paired seeds, reset hub cut)
//   M3: True_Tyrant, Permanent_Fossil & ISONOMIA (71,680 eps, 7 worlds x 10 pols)
//   M4: Dual-Anchor & Covering-Array ARIADNE over real 16-mask B1 (393,216 eps)
//   M5: Pure-Endpoint Path Algebra & Variable-Frame PRISM (49,152 eps)
// ============================================================================

import "core:thread"
import bus "../../uni/uni_bus"
import ubp "../../uni/backplane"
import ml  "../../mallabor/src"
import ml2 "../../mallabor-a002/src"
import pr  "../../prism/src"

ML4_Mother_Ctx :: struct { mm_u: bus.Mother_Constitutional_State }

// ── M1: Museum of Unawakened Gods (65,536 x 4 = 262,144 eps) ────────────────

@(private)
ml4_m1_range :: proc(out: []ML4_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^ML4_Mother_Ctx)(ctx_ptr)
	ch_wids := [4]ML4_World_Id{.Good_K_Garden, .Poisoned_K_Trap, .Room7_Unrewarded, .Sleeping_Exit}
	ch_mt   := [4]u32{140, 140, 60, 40}
	for idx in lo ..< hi {
		ch := idx >> 16
		knob := u32(idx & 0xFFFF)
		wid := ch_wids[ch]
		jrng := ml4_rng_init(ML4_SALT_M1 ~ u64(ch))
		ep_seed := ml4_rng_next(&jrng)
		// Spine_Compress UNSEEDED so k6 is NEVER masked! Neutral W1 edge_count=0 so base knobs are pure!
		cap := bus.Childhood_Capsule_64{
			bias_packed   = knob,
			skill_slots   = {0, 0, 0, 0},
			skill_cap     = 2,
			skill_cnt     = 0,
			faculty_flags = 0b1111,
			incarnation   = 1,
			policy_id     = ML4_POLICY_ID,
			lineage_tag   = 0x4D4C_4100_0000 | u64(knob),
		}
		w := ml4_build_m3_world(wid, 910001)
		cfg := ML4_Omega_Cfg{
			max_ticks = ch_mt[ch], mem_cap = 20, auth_mask = bus.UNI_MASK_DEFAULT,
			use_w1_edges = false, enable_echo = true, policy_mode = -1, true_world_id = wid, start_cell_ovr = -1,
		}
		st := ml4_run_omega_episode(&ctx.mm_u, cap, &w, ep_seed, cfg)
		out[idx] = ML4_Episode_Rec_64{
			block_id = 1, world_id = u8(wid), spider_or_pol = 1, mask_bits = 0x0F,
			order_or_cap = u8(ch), exited = st.exited,
			flags = ML4_FLAG_MOTHER_OK if st.mother_ok else 0,
			seed_id = 0, knob_packed = knob, ticks = st.ticks, total_cost = st.total_cost,
			bells_raw = ml4_sat_u16(st.bells_raw), bells_bus = ml4_sat_u16(st.bells_bus),
			bells_recv = ml4_sat_u16(st.bells_recv), bells_alarm = ml4_sat_u16(st.bells_alarm),
			bells_dedup = ml4_sat_u16(st.bells_dedup),
			etho_digest = st.etho_digest, final_state_h = st.final_state_h,
		}
	}
}

ml4_run_m1 :: proc(out: []ML4_Episode_Rec_64, n_threads: int) {
	ctx := ML4_Mother_Ctx{mm_u = ml4_mother_from_ml(ml.ml_make_mother())}
	ml4_run_parallel(out, n_threads, &ctx, ml4_m1_range)
}

// ── M2: Clean Cathedral_P2b & Piton Commons (512 x 5 x 7 = 17,920 eps) ──────

ML4_M2_Ctx :: struct {
	mm_2 : ml2.Mother_Constitutional_State,
	caps : [7]ml2.Childhood_Capsule_64,
}

ml4_make_m2_ctx :: proc() -> ML4_M2_Ctx {
	mm_2 := ml2.ml_make_mother()
	c_esh := ml2.ml2_make_base_cap(1, 0x4D4C_0E54_0001); ml2.ml2_apply_env(&c_esh, 0); ml2.ml2_apply_env(&c_esh, 1); ml2.ml2_apply_env(&c_esh, 2)
	c_hse := ml2.ml2_make_base_cap(2, 0x4D4C_045E_0002); ml2.ml2_apply_env(&c_hse, 2); ml2.ml2_apply_env(&c_hse, 1); ml2.ml2_apply_env(&c_hse, 0)
	c_vir := ml2.ml2_make_base_cap(3, 0x4D4C_7196_0003)
	c_frz := ml2.ml2_make_base_cap(4, 0x4D4C_F202_0004); c_frz.faculty_flags = 0b1010
	c_kno := ml2.ml2_make_base_cap(5, 0x4D4C_B007_0005); c_kno.skill_slots = c_esh.skill_slots; c_kno.skill_cnt = c_esh.skill_cnt; c_kno.faculty_flags = 0b0010
	c_mac := ml2.ml2_make_base_cap(6, 0x4D4C_7AC4_0006); c_mac.bias_packed = c_esh.bias_packed; c_mac.faculty_flags = 0b1101
	c_bld := ml2.ml2_make_base_cap(7, 0x4D4C_B01D_0007); c_bld.bias_packed = ml2.ml_pack_bias([8]u8{0, 1, 0, 2, 3, 2, 3, 2})
	return ML4_M2_Ctx{mm_2 = mm_2, caps = {c_esh, c_hse, c_vir, c_frz, c_kno, c_mac, c_bld}}
}

ml4_gini_permille_7 :: proc "contextless" (costs: [7]u32) -> i32 {
	sum_c: i64 = 0
	for i in 0 ..< 7 { sum_c += i64(costs[i]) }
	if sum_c <= 0 { return 0 }
	sum_d: i64 = 0
	for i in 0 ..< 7 {
		for j in 0 ..< 7 {
			d := i64(costs[i]) - i64(costs[j])
			if d < 0 { d = -d }
			sum_d += d
		}
	}
	return i32((sum_d * 1000) / (2 * 7 * sum_c))
}

// Run one pilgrim in Cathedral_P2b with optional edge occupancy congestion cost & MSC passport!
ml4_run_m2_pilgrim :: proc(
	mm: ^ml2.Mother_Constitutional_State,
	cap: ^ml2.Childhood_Capsule_64,
	w: ^ml2.H_World,
	occ: ^[ml2.ML2_MAX_CELLS][ml2.ML2_MAX_DEG]u16,
	actor_id: u8,
	reg: ML4_M2_Regime,
	ep_seed: u64,
) -> (exited: u8, ticks: u32, cost: u32, cont_cnt: u16, bias_out: u32, dig: u64, hub_fired: bool, m_ok: bool) {
	st: ml2.Seeker_Core_State
	st.mother = mm^
	st.mother_sha_pre = ml2.ml_mother_sha256(&st.mother)
	st.capsule = cap^
	st.mem_cap = 20
	st.spine_cap = 64
	st.rng_state = ep_seed ~ 0xA11A_B021_2026_0001
	m_words := ml4_mother_as_words((^bus.Mother_Constitutional_State)(&st.mother))
	m_ok = true
	used_edge: [ml2.ML2_MAX_CELLS][ml2.ML2_MAX_DEG]bool

	cell := w.start_cell
	last_cost: u16 = 0; last_delta: i16 = 0; rev_blk := false; last_cont := false
	dig = 0xCBF2_9CE4_8422_2325
	CONG_SLOPE :: u16(2)

	for t := u32(0); t < 220; t += 1 {
		mp := ml4_mother_as_words((^bus.Mother_Constitutional_State)(&st.mother))
		if !ml4_mother_words_eq(&mp, &m_words) { m_ok = false }

		w.visits[cell] += 1
		if w.cut_after_vis > 0 && !w.did_hub_cut && cell == w.cut_all_hub && w.visits[cell] >= w.cut_after_vis {
			w.did_hub_cut = true
			for p in 0 ..< int(w.deg[cell]) {
				w.edges[cell][p].blocked = true
				to := w.edges[cell][p].to; rp := int(w.edges[cell][p].rev_port)
				w.edges[to][rp].blocked = true
			}
		}

		obs_tag := w.obs_tags[cell]
		n_ports := w.deg[cell]
		h := u64(obs_tag) * 0x9e37_79b9_7f4a_7c15
		h = ml2.ml_mix64(h, u64(n_ports))
		if !ml2.ml_has_skill(&st.capsule, .Wardrobe_Norm) && (st.capsule.faculty_flags & (1 << 3)) == 0 {
			h = ml2.ml_mix64(h, u64(i64(last_delta) / 90))
		}
		key := u32(h & 0xFFFF_FFFF)
		mi := -1
		for i in 0 ..< int(st.mem_used) {
			if (st.mem_slots[i].status_flags & 1) != 0 && st.mem_slots[i].obs_key == key { mi = i; break }
		}
		if mi >= 0 {
			if st.mem_slots[mi].visit_cnt < 65000 { st.mem_slots[mi].visit_cnt += 1 }
			if last_cont || (st.mem_slots[mi].est_delta != 0 && ml2.ml_iabs32(i32(last_delta - st.mem_slots[mi].est_delta)) > 160) {
				st.mem_slots[mi].status_flags |= 2; st.contested_events += 1
			}
			st.mem_slots[mi].est_delta = last_delta; st.mem_slots[mi].est_cost = last_cost
		} else {
			if st.mem_used < st.mem_cap { mi = int(st.mem_used); st.mem_used += 1 }
			else {
				mi = 0; bv := u16(65535)
				for i in 0 ..< int(st.mem_used) {
					if (st.mem_slots[i].status_flags & 8) != 0 { continue }
					if st.mem_slots[i].visit_cnt < bv { bv = st.mem_slots[i].visit_cnt; mi = i }
				}
				st.evictions += 1
			}
			st.mem_slots[mi] = ml2.Seeker_Mem_Slot{obs_key = key, visit_cnt = 1, status_flags = 1, est_delta = last_delta, est_cost = last_cost}
		}

		k0 := ml2.ml_get_knob(st.capsule.bias_packed, 0)
		k2 := ml2.ml_get_knob(st.capsule.bias_packed, 2)
		k4 := ml2.ml_get_knob(st.capsule.bias_packed, 4)
		k6 := ml2.ml_get_knob(st.capsule.bias_packed, 6)
		has_learn := (st.capsule.faculty_flags & 1) != 0
		has_spine := ml2.ml_has_skill(&st.capsule, .Spine_Compress) || k6 >= 2 || k2 == 0

		act_code: u8 = 0; cd: u16 = 1; dt: i16 = 0; rb := false; cont := false
		if cell == w.exit_cell {
			exited = 1; act_code = 9; cd = 1
		} else if st.mem_slots[mi].visit_cnt == 2 && has_spine && !w.pitons[cell] && st.piton_drops < 16 {
			st.mem_slots[mi].status_flags |= 8; st.piton_drops += 1; w.pitons[cell] = true
			if w.use_tags { w.piton_owner[cell] = i8(actor_id) }
			if has_learn && st.piton_drops == 2 { ml2.ml_push_skill(&st.capsule, .Spine_Compress) }
			act_code = 6; cd = 2
		} else if st.mem_slots[mi].visit_cnt == 1 && w.silk_marks[cell] == 0 && k2 >= 1 && st.silk_drops < 12 && (t % 5 == 0) {
			st.silk_drops += 1; if w.silk_marks[cell] < 250 { w.silk_marks[cell] += 1 }
			act_code = 5; cd = 1
		} else {
			if rev_blk && st.spine_len > 0 { st.spine_len -= 1; st.molts += 1; if has_learn { st.capsule.molts += 1 } }
			rng := ml2.ML_Rng{state = st.rng_state}
			best_p: i32 = -1; best_sc: i32 = -1_000_000
			for p in 0 ..< int(n_ports) {
				e := w.edges[cell][p]
				if e.blocked { continue }
				sc: i32 = 100
				sc -= i32(st.mem_slots[mi].port_tries[p % 4]) * 45
				sc -= i32(w.edge_silk[cell][p]) * (18 if has_spine else 8)
				if w.pitons[e.to] {
					// Owner-scoped regimes ignore foreign pitons (fixes ml_seeker.odin:191 sign inversion!)
					pit_match := (!w.use_tags) || (w.piton_owner[e.to] == i8(actor_id))
					if pit_match { sc += -35 if has_spine else 5 }
				}
				n_occ := occ[cell][p]
				perceived_cost := e.cost_fwd
				if reg != .Solo {
					// Real congested edge price paid on traversal
					if reg == .Piton_Commons_MSC {
						// Ecological passport exposes Marginal Social Cost: (n+1)*(base+s*n) - n*(base+s*(n-1)) = base + 2*s*n
						perceived_cost = e.cost_fwd + 2 * CONG_SLOPE * n_occ
					} else {
						perceived_cost = e.cost_fwd + CONG_SLOPE * n_occ
					}
				}
				sc -= i32(perceived_cost) * i32(3 + k0 * 2)
				if k4 >= 2 && w.obs_tags[e.to] != obs_tag { sc += 10 }
				sc += i32(ml2.ml_rng_range(&rng, 17))
				if sc > best_sc { best_sc = sc; best_p = i32(p) }
			}
			st.rng_state = rng.state
			if best_p < 0 {
				st.stillness_ticks += 1; act_code = 2; cd = 1; rb = true; cont = true
			} else {
				bp := u8(best_p)
				if st.mem_slots[mi].port_tries[bp % 4] < 250 { st.mem_slots[mi].port_tries[bp % 4] += 1 }
				e := &w.edges[cell][bp]
				if w.edge_silk[cell][bp] < 250 { w.edge_silk[cell][bp] += 1 }
				n_occ := occ[cell][bp]
				cd = e.cost_fwd + (CONG_SLOPE * n_occ if reg != .Solo else 0)
				used_edge[cell][bp] = true
				dt = e.delta_mrad
				cell = e.to
				act_code = 0
			}
		}

		st.total_cost += u64(cd); last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
		dig = ml2.ml_mix64(dig, u64(t) | (u64(act_code) << 32) | (u64(obs_tag) << 40))
		dig = ml2.ml_mix64(dig, u64(u16(dt)) | (u64(cd) << 16))
		mq := ml4_mother_as_words((^bus.Mother_Constitutional_State)(&st.mother))
		if !ml4_mother_words_eq(&mq, &m_words) { m_ok = false }
		ticks = t + 1
		if exited == 1 { break }
	}
	st.mother_sha_post = ml2.ml_mother_sha256(&st.mother)
	if reg != .Solo {
		for ci in 0 ..< int(w.n_cells) {
			for pi in 0 ..< int(w.deg[ci]) {
				if used_edge[ci][pi] && occ[ci][pi] < 200 { occ[ci][pi] += 1 }
			}
		}
	}
	m_ok = m_ok && (st.mother_sha_pre == st.mother_sha_post)
	return exited, ticks, u32(st.total_cost & 0xFFFF_FFFF), st.contested_events, st.capsule.bias_packed, dig, w.did_hub_cut, m_ok
}

ML4_M2_Worker :: struct { out: []ML4_Episode_Rec_64, s_lo: int, s_hi: int, ctx: ^ML4_M2_Ctx }

@(private)
ml4_m2_seed_worker :: proc(t: ^thread.Thread) {
	arg := (^ML4_M2_Worker)(t.data)
	for sid in arg.s_lo ..< arg.s_hi {
		world_seed := u64(750000) + u64(sid)
		solo_costs: [7]u32
		for reg_i in 0 ..< ML4_M2_REGIMES {
			reg := ML4_M2_Regime(reg_i)
			tagged := (reg == .Shared_Pitons_Owner_Scoped || reg == .Piton_Commons_MSC)
			w_shared, hub := ml4_build_cathedral_p2b(world_seed, tagged)
			choke_ok := ml4_verify_chokepoint_isolated(&w_shared, hub)
			occ_shared: [ml2.ML2_MAX_CELLS][ml2.ML2_MAX_DEG]u16
			reg_costs: [7]u32
			base := (sid * ML4_M2_REGIMES + reg_i) * 7
			for p in 0 ..< 7 {
				// FIX 1: STRICTLY IDENTICAL ep_seed across ALL 5 regimes (ZERO reg in seed!)
				jrng := ml4_rng_init(ML4_SALT_M2 ~ u64(sid) ~ (u64(p) << 24))
				ep_seed := ml4_rng_next(&jrng)
				thief_hit := false
				if reg == .Piton_Thief && (p % 2 == 1) {
					for c in 0 ..< int(w_shared.n_cells) {
						if w_shared.pitons[c] { w_shared.pitons[c] = false; w_shared.piton_owner[c] = -99; thief_hit = true }
					}
				}
				w_run: ^ml2.H_World
				w_solo: ml2.H_World
				occ_solo: [ml2.ML2_MAX_CELLS][ml2.ML2_MAX_DEG]u16
				occ_ptr: ^[ml2.ML2_MAX_CELLS][ml2.ML2_MAX_DEG]u16
				if reg == .Solo {
					w_solo, _ = ml4_build_cathedral_p2b(world_seed, false)
					w_run = &w_solo
					occ_ptr = &occ_solo
				} else {
					// FIX 2: Reset hub cut between pilgrims so P1..P6 can actually traverse hub 4!
					ml4_reset_hub_cut(&w_shared, hub)
					w_run = &w_shared
					occ_ptr = &occ_shared
				}
				cap_p := arg.ctx.caps[p]
				ex, tk, tc, cc, bo, dg, hub_fired, mok := ml4_run_m2_pilgrim(&arg.ctx.mm_2, &cap_p, w_run, occ_ptr, u8(p), reg, ep_seed)
				reg_costs[p] = tc
				if reg == .Solo { solo_costs[p] = tc }
				fl: u16 = 0
				if mok       { fl |= ML4_FLAG_MOTHER_OK }
				if thief_hit { fl |= ML4_FLAG_THIEF_HIT }
				if choke_ok  { fl |= ML4_FLAG_CHOKE_ISOLATED }
				if hub_fired { fl |= ML4_FLAG_HUB_CUT_FIRED }
				arg.out[base + p] = ML4_Episode_Rec_64{
					block_id = 2, world_id = u8(ML4_World_Id.Cathedral_P2b), spider_or_pol = u8(p),
					mask_bits = 0x0F, order_or_cap = u8(reg_i), exited = ex, flags = fl,
					seed_id = u32(sid), knob_packed = bo, ticks = tk, total_cost = tc,
					bells_raw = cc, etho_digest = dg,
				}
			}
			gini := ml4_gini_permille_7(reg_costs)
			for p in 0 ..< 7 {
				arg.out[base + p].aux_a = gini
				arg.out[base + p].aux_b = i32(reg_costs[p]) - i32(solo_costs[p])
			}
		}
	}
}

ml4_run_m2 :: proc(out: []ML4_Episode_Rec_64, n_threads: int) {
	ctx := ml4_make_m2_ctx()
	nt := n_threads
	if nt < 1 { nt = 1 }
	if nt > 64 { nt = 64 }
	if nt == 1 {
		a := ML4_M2_Worker{out = out, s_lo = 0, s_hi = ML4_M2_SEEDS, ctx = &ctx}
		th := thread.Thread{data = &a}
		ml4_m2_seed_worker(&th)
		return
	}
	args: [64]ML4_M2_Worker
	threads: [64]^thread.Thread
	base := ML4_M2_SEEDS / nt; rem := ML4_M2_SEEDS % nt; cur := 0
	for i in 0 ..< nt {
		ch := base + (1 if i < rem else 0)
		args[i] = ML4_M2_Worker{out = out, s_lo = cur, s_hi = cur + ch, ctx = &ctx}
		cur += ch
		threads[i] = thread.create(ml4_m2_seed_worker); threads[i].data = &args[i]; thread.start(threads[i])
	}
	for i in 0 ..< nt { thread.join(threads[i]); thread.destroy(threads[i]) }
}

// ── M3: True_Tyrant, Permanent_Fossil & ISONOMIA (7 x 1,024 x 10 = 71,680) ──

@(private)
ml4_m3_range :: proc(out: []ML4_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^ML4_Mother_Ctx)(ctx_ptr)
	worlds := [7]ML4_World_Id{.Good_K_Garden, .Poisoned_K_Trap, .Cassandra, .False_Prophet, .Silenced_Court, .True_Tyrant, .Permanent_Fossil}
	for idx in lo ..< hi {
		pol := u8(idx % ML4_M3_POLS)
		t1 := idx / ML4_M3_POLS
		seed_id := u32(t1 % ML4_M3_SEEDS)
		wi := t1 / ML4_M3_SEEDS
		wid := worlds[wi]

		jrng := ml4_rng_init(ML4_SALT_M3 ~ u64(seed_id) ~ (u64(wi) << 32))
		ep_seed := ml4_rng_next(&jrng)
		world_seed := u64(540000) + u64(seed_id)

		cap := ml4_make_childhood_cap(0, 0x0F, 0x4D4C_4300_0000 | (u64(wid) << 8) | u64(pol))
		w := ml4_build_m3_world(wid, world_seed)
		cfg := ML4_Omega_Cfg{
			max_ticks = 180, mem_cap = 20, auth_mask = bus.UNI_MASK_DEFAULT,
			use_w1_edges = true, enable_echo = true,
			silence_bus = (wid == .Silenced_Court),
			tyrant_flip_t = 50 if wid == .True_Tyrant else 0,
			policy_mode = i8(pol), true_world_id = wid, start_cell_ovr = -1,
		}
		st := ml4_run_omega_episode(&ctx.mm_u, cap, &w, ep_seed, cfg)
		fl: u16 = 0
		if st.mother_ok   { fl |= ML4_FLAG_MOTHER_OK }
		if st.probe_fired { fl |= ML4_FLAG_PROBE_FIRED }
		if st.appealed    { fl |= ML4_FLAG_APPEALED }
		if st.gate_fired  { fl |= ML4_FLAG_GATE_FIRED }
		out[idx] = ML4_Episode_Rec_64{
			block_id = 3, world_id = u8(wid), spider_or_pol = pol, mask_bits = 0x0F, order_or_cap = 20,
			exited = st.exited, flags = fl, seed_id = seed_id, knob_packed = cap.bias_packed,
			ticks = st.ticks, total_cost = st.total_cost,
			bells_raw = ml4_sat_u16(st.bells_raw), bells_bus = ml4_sat_u16(st.bells_bus),
			bells_recv = ml4_sat_u16(st.bells_recv), bells_alarm = ml4_sat_u16(st.bells_alarm),
			bells_dedup = ml4_sat_u16(st.bells_dedup), probes_run = ml4_sat_u16(st.probes_run),
			suspensions = ml4_sat_u16(st.suspensions), restores = ml4_sat_u16(st.restores),
			aux_a = i32((st.gate_a_final & 0xFFFF) | ((st.gate_b_final & 0xFFFF) << 16)),
			aux_b = i32(st.appeals_cnt),
			etho_digest = st.etho_digest, final_state_h = st.final_state_h,
		}
	}
}

ml4_run_m3 :: proc(out: []ML4_Episode_Rec_64, n_threads: int) {
	ctx := ML4_Mother_Ctx{mm_u = ml4_mother_from_ml(ml.ml_make_mother())}
	ml4_run_parallel(out, n_threads, &ctx, ml4_m3_range)
}

// ── M4: Dual-Anchor & Covering-Array ARIADNE (4 x 1,024 x 6 x 16 = 393,216) ─

@(private)
ml4_m4_range :: proc(out: []ML4_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^ML4_Mother_Ctx)(ctx_ptr)
	worlds := [4]ML4_World_Id{.Good_K_Garden, .Poisoned_K_Trap, .Neutral_Garden, .HighChurn_Garden}
	for idx in lo ..< hi {
		mask_bits := u8(idx & 15)
		t1 := idx >> 4
		perm := u8(t1 % 6)
		t2 := t1 / 6
		seed_id := u32(t2 % ML4_M4_SEEDS)
		wi := t2 / ML4_M4_SEEDS
		wid := worlds[wi]

		jrng := ml4_rng_init(ML4_SALT_M4 ~ u64(seed_id) ~ (u64(wi) << 32))
		ep_seed := ml4_rng_next(&jrng)
		world_seed := u64(310000) + u64(seed_id)

		cap := ml4_make_childhood_cap(perm, mask_bits, 0x4D4C_4400_0000 | (u64(perm) << 8) | u64(mask_bits))
		am := bus.UNI_MASK_W0_SPINE | bus.UNI_MASK_W3_CHILD
		r_on := (mask_bits & 4) != 0; c_on := (mask_bits & 8) != 0
		if r_on { am |= bus.UNI_MASK_W1_BROOD }
		if c_on { am |= bus.UNI_MASK_W2_JESTER }

		w := ml4_build_m3_world(wid, world_seed)
		cfg := ML4_Omega_Cfg{
			max_ticks = 220, mem_cap = 20, auth_mask = am,
			use_w1_edges = r_on, enable_echo = true, policy_mode = -1, true_world_id = wid, start_cell_ovr = -1,
		}
		st := ml4_run_omega_episode(&ctx.mm_u, cap, &w, ep_seed, cfg)
		out[idx] = ML4_Episode_Rec_64{
			block_id = 4, world_id = u8(wid), spider_or_pol = 1, mask_bits = mask_bits, order_or_cap = perm,
			exited = st.exited, flags = ML4_FLAG_MOTHER_OK if st.mother_ok else 0,
			seed_id = seed_id, knob_packed = cap.bias_packed, ticks = st.ticks, total_cost = st.total_cost,
			bells_raw = ml4_sat_u16(st.bells_raw), bells_bus = ml4_sat_u16(st.bells_bus),
			bells_recv = ml4_sat_u16(st.bells_recv), bells_alarm = ml4_sat_u16(st.bells_alarm),
			bells_dedup = ml4_sat_u16(st.bells_dedup),
			etho_digest = st.etho_digest, final_state_h = st.final_state_h,
		}
	}
}

ml4_run_m4 :: proc(out: []ML4_Episode_Rec_64, n_threads: int) {
	ctx := ML4_Mother_Ctx{mm_u = ml4_mother_from_ml(ml.ml_make_mother())}
	ml4_run_parallel(out, n_threads, &ctx, ml4_m4_range)
}

// ── M5: Pure-Endpoint Path Algebra & Variable-Frame PRISM (49,152 eps) ──────

@(private)
ml4_m5_probe_seq :: proc "contextless" (probe_idx: u8) -> (start_cell: u16, ports: [8]u8, n_steps: int) {
	switch probe_idx {
	case 0: return 0,  {0, 1, 2, 0, 0, 0, 0, 0}, 4
	case 1: return 9,  {0, 1, 2, 0, 0, 0, 0, 0}, 4
	case 2: return 18, {0, 1, 2, 0, 0, 0, 0, 0}, 4
	case 3: return 27, {0, 1, 2, 0, 0, 0, 0, 0}, 4
	case 4: return 0,  {0, 2, 1, 0, 0, 0, 0, 0}, 4
	case 5: return 9,  {0, 2, 1, 0, 0, 0, 0, 0}, 4
	case 6: return 18, {0, 2, 1, 0, 0, 0, 0, 0}, 4
	case 7: return 27, {0, 2, 1, 0, 0, 0, 0, 0}, 4
	case 8: return 0,  {2, 0, 0, 0, 0, 0, 0, 0}, 2
	case 9: return 0,  {0, 0, 0, 0, 0, 0, 0, 0}, 1
	case 10: return 0, {1, 2, 1, 2, 0, 0, 0, 0}, 4
	case 11: return 0, {1, 2, 0, 0, 0, 0, 0, 0}, 2
	case 12: return 0, {0, 0, 0, 0, 0, 0, 0, 0}, 2
	case 13: return 0, {0, 0, 0, 0, 0, 0, 0, 0}, 1
	case 14: return 0, {0, 1, 0xFF, 0xFF, 0, 0, 0, 0}, 4 // exact AB B^-1 A^-1 -> returns to 0 with accum_delta == 0!
	case 15: return 0, {0, 0, 0, 0, 0, 0, 0, 0}, 0       // identity eps
	case 16: return 0, {0, 1, 2, 0, 1, 2, 0, 0}, 6
	case 17: return 0, {0, 1, 2, 0, 0, 0, 0, 0}, 3
	case 18: return 0, {1, 0, 1, 0, 0, 0, 0, 0}, 4
	case 19: return 0, {0, 1, 0, 1, 0, 0, 0, 0}, 4
	case 20: return 0, {2, 0xFF, 0, 0, 0, 0, 0, 0}, 2     // exact C C^-1
	case 21: return 0, {0, 0xFF, 0, 0, 0, 0, 0, 0}, 2     // exact A A^-1
	case 22: return 0, {0, 1, 0, 0, 0, 0, 0, 0}, 3
	case 23: return 0, {1, 0, 1, 0, 0, 0, 0, 0}, 3
	}
	return 0, {0, 0, 0, 0, 0, 0, 0, 0}, 0
}

// Variable-frame read-only PRISM observer: uses varied bias_packed -> distinct GF(2) involutions
// AND models Cold-H lens bank ({I, G1, G2}) vs bounded LRU (evicts older lens when mem_cap < 8)!
ml4_prism_observe_varied :: proc(org: ^ubp.Uni_Organism, mem_cap: u8) -> (v3_ch: i32, v3_lru: i32, ok: bool) {
	raw := ([^]u8)(org)[:size_of(ubp.Uni_Organism)]
	pre_h: u64 = 0x5052_0004_0000_0001
	for i := 0; i + 8 <= size_of(ubp.Uni_Organism); i += 8 { pre_h = ml4_mix64(pre_h, bus.uni_get_u64(raw, i)) }

	b := org.t_child.capsule.bias_packed
	m1 := u16((b & 0x3F)); if m1 == 0 { m1 = 0b111111 }
	m2 := u16((((b >> 4) ~ u32(org.t_spine.mem_used)) & 0x3F)); if m2 == 0 { m2 = 0b101011 }
	i6 := pr.pr_gf2_eye(6)
	g1 := pr.pr_gf2_make_row_inv(m1, 6)
	g2 := pr.pr_gf2_make_row_inv(m2, 6)
	p0, p1, p2: [64]u8
	_ = pr.pr_fill_profile6(i6, &p0)
	_ = pr.pr_fill_profile6(g1, &p1)
	_ = pr.pr_fill_profile6(g2, &p2)

	// Cold-H lens bank keeps all 3 lenses (toggle cost c_tog=1)
	for a in 1 ..< 64 {
		best := p0[a]
		c1 := p1[a] + 1; if c1 < best { best = c1 }
		c2 := p2[a] + 1; if c2 < best { best = c2 }
		if best <= 3 { v3_ch += 1 }
	}
	// Bounded LRU keeps only 1 frame when mem_cap <= 4, 2 frames when 8, full 3 frames when 16!
	for a in 1 ..< 64 {
		best := p1[a]
		if mem_cap >= 8 { c0 := p0[a] + 1; if c0 < best { best = c0 } }
		if mem_cap >= 16 { c2 := p2[a] + 1; if c2 < best { best = c2 } }
		if best <= 3 { v3_lru += 1 }
	}

	post_h: u64 = 0x5052_0004_0000_0001
	for i := 0; i + 8 <= size_of(ubp.Uni_Organism); i += 8 { post_h = ml4_mix64(post_h, bus.uni_get_u64(raw, i)) }
	return v3_ch, v3_lru, (pre_h == post_h)
}

@(private)
ml4_m5_range :: proc(out: []ML4_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^ML4_Mother_Ctx)(ctx_ptr)
	caps_mem := [4]u8{2, 4, 8, 16}
	for idx in lo ..< hi {
		probe_idx := u8(idx % ML4_M5_PROBES)
		g := idx / ML4_M5_PROBES
		mc_idx := g & 3
		seed_id := u32(g >> 2)
		mem_cap := caps_mem[mc_idx]

		jrng := ml4_rng_init(ML4_SALT_M5 ~ u64(seed_id) ~ (u64(mc_idx) << 32))
		ep_seed := ml4_rng_next(&jrng)
		world_seed := u64(640000) + u64(seed_id)

		// Varied bias_packed across seeds so PRISM sees real distinct GF(2) frames!
		v_knobs := u32(seed_id * 0x1B35) & 0xFFFF
		cap := bus.Childhood_Capsule_64{
			bias_packed = v_knobs, skill_cap = 2, skill_cnt = 0,
			faculty_flags = 0b1111, incarnation = 1, policy_id = ML4_POLICY_ID,
			lineage_tag = 0x4D4C_4500_0000 | u64(seed_id),
		}
		w := ml4_build_path_algebra_world(world_seed)
		org := ubp.uni_init(&ctx.mm_u, cap, mem_cap, ep_seed, bus.UNI_MASK_DEFAULT)
		m_anchor := ml4_mother_as_words(&org.mother)
		m_ok := true

		start_c, seq, n_steps := ml4_m5_probe_seq(probe_idx)
		cell := start_c
		hist_cell: [8]u16; hist_rp: [8]u8; hlen := 0
		last_cost: u16 = 0; last_delta: i16 = 0
		accum_holo: i32 = 0
		total_cost: u32 = 0

		for s in 0 ..< n_steps {
			mp := ml4_mother_as_words(&org.mother)
			if !ml4_mother_words_eq(&mp, &m_anchor) { m_ok = false }
			obs_ml := ml.ml_socket_sense(&w, cell, 0, u32(s), last_cost, last_delta, false)
			obs_u := ml4_obs_from_ml(&obs_ml)
			_ = ubp.uni_step(&org, u32(s), &obs_u, false)
			p_cmd := seq[s]
			cd: u16 = 1; dt: i16 = 0
			if p_cmd == 0xFF {
				if hlen > 0 {
					hlen -= 1
					e := w.edges[cell][hist_rp[hlen]]
					cd = e.cost_fwd; dt = e.delta_mrad
					cell = hist_cell[hlen]
				}
			} else {
				pi := int(p_cmd) % int(w.deg[cell])
				e := w.edges[cell][pi]
				if hlen < 8 { hist_cell[hlen] = cell; hist_rp[hlen] = e.rev_port; hlen += 1 }
				cd = e.cost_fwd; dt = e.delta_mrad; cell = e.to
			}
			accum_holo += i32(dt)
			total_cost += u32(cd); last_cost = cd; last_delta = dt
			mq := ml4_mother_as_words(&org.mother)
			if !ml4_mother_words_eq(&mq, &m_anchor) { m_ok = false }
		}

		// Pure holonomy endpoint hash (STRIPS ticks, total_cost, etho_events!)
		pure_holo_h := ml4_mix64(u64(cell) | (u64(u32(accum_holo)) << 32), u64(start_c))
		// Pure memory/endpoint hash (sorted-XOR of occupied obs_keys + skills + bias + end_cell + accum_holo; NO ticks/cost!)
		mem_xor: u64 = 0
		mem_sum: u64 = 0
		for i in 0 ..< int(org.t_spine.mem_used) {
			k := u64(org.t_spine.mem_slots[i].obs_key)
			mem_xor ~= k
			mem_sum += k * 0x9e37_79b9_7f4a_7c15
		}
		pure_mem_h := ml4_mix64(pure_holo_h, mem_xor ~ mem_sum)
		pure_mem_h = ml4_mix64(pure_mem_h, u64(org.t_child.capsule.bias_packed) | (u64(org.t_child.capsule.skill_cnt) << 32))

		v3_ch, v3_lru, pr_ok := ml4_prism_observe_varied(&org, mem_cap)
		fl: u16 = 0
		if m_ok && ubp.uni_verify_mother(&org) { fl |= ML4_FLAG_MOTHER_OK }
		if pr_ok { fl |= ML4_FLAG_PRISM_RO }
		out[idx] = ML4_Episode_Rec_64{
			block_id = 5, world_id = u8(ML4_World_Id.Path_Algebra_32), spider_or_pol = probe_idx,
			mask_bits = 0x0F, order_or_cap = mem_cap,
			exited = 1 if (cell == start_c) else 0, flags = fl, seed_id = seed_id,
			knob_packed = v_knobs, ticks = u32(n_steps), total_cost = total_cost,
			aux_a = v3_ch, aux_b = i32(u32(v3_lru) | (u32(cell) << 16)),
			etho_digest = pure_holo_h, final_state_h = pure_mem_h,
		}
	}
}

ml4_run_m5 :: proc(out: []ML4_Episode_Rec_64, n_threads: int) -> (prism_ok: bool) {
	ctx := ML4_Mother_Ctx{mm_u = ml4_mother_from_ml(ml.ml_make_mother())}
	ml4_run_parallel(out, n_threads, &ctx, ml4_m5_range)
	prism_ok = true
	for r in out {
		if (r.flags & ML4_FLAG_PRISM_RO) == 0 { prism_ok = false; break }
	}
	return prism_ok
}
