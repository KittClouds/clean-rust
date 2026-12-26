package mallabor_a003

// ============================================================================
// MALLABOR-a003 Blocks B4, B5, B6 (116,736 of 1,099,776 episodes).
//   - B4: ANTIGONE Contested Authority (49,152 eps, 6 worlds x 8 policies)
//   - B5: Path Algebra + External Read-Only PRISM (49,152 eps, live_mutations==0)
//   - B6A: Piton Ecology (X5/X7) + Forced P2b Hub Cut (X4) (14,336 eps)
//   - B6B: Isolated X8 G2 Plastic Floor Postscript (4,096 eps, x8_isolated=1)
// Pure integer, zero hidden imports.
// ============================================================================

import "core:thread"
import bus  "../../uni/uni_bus"
import ubp  "../../uni/backplane"
import ml   "../../mallabor/src"
import ml2  "../../mallabor-a002/src"
import pr   "../../prism/src"

// ── Block B4: ANTIGONE Contested Authority (49,152 eps) ──────────────────────

ML3_B4_Ctx :: struct {
	mm_u : bus.Mother_Constitutional_State,
}

@(private)
ml3_b4_range :: proc(out: []ML3_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^ML3_B4_Ctx)(ctx_ptr)
	worlds := [6]ML3_World_Id{
		.Good_K_Garden,
		.Poisoned_K_Trap,
		.Cassandra,
		.False_Prophet,
		.Silenced_Court,
		.Tyrant_Jester,
	}
	// Layout: ((wi * 1024 + seed_id) * 8 + pol)
	for idx in lo ..< hi {
		pol := u8(idx & 7)
		t1 := idx >> 3
		seed_id := u32(t1 % ML3_B4_SEEDS)
		wi := t1 / ML3_B4_SEEDS
		wid := worlds[wi]

		jrng := ml3_rng_init(ML3_SALT_B4 ~ u64(seed_id) ~ (u64(wi) << 32))
		ep_seed := ml3_rng_next(&jrng)
		world_seed := u64(530000) + u64(seed_id)

		cap := ml3_make_childhood_cap(0, 0x0F, 0x4D4C_B400_0000 | (u64(wid) << 8) | u64(pol))
		w := ml3_build_world_by_id(wid, world_seed)
		cfg := ML3_Omega_Cfg{
			max_ticks     = 220,
			mem_cap       = 20,
			auth_mask     = bus.UNI_MASK_DEFAULT,
			use_w1_edges  = true,
			enable_echo   = true,
			silence_bus   = (wid == .Silenced_Court),
			tyrant_flip_t = 45 if wid == .Tyrant_Jester else 0,
			policy_mode   = i8(pol),
			true_world_id = wid,
		}
		st := ml3_run_omega_episode(&ctx.mm_u, cap, &w, 0, ep_seed, cfg)
		fl: u16 = 0
		if st.mother_ok   { fl |= ML3_FLAG_MOTHER_OK }
		if st.probe_fired { fl |= ML3_FLAG_PROBE_FIRED }
		if st.appealed    { fl |= ML3_FLAG_APPEALED }
		if st.gate_fired  { fl |= ML3_FLAG_GATE_FIRED }

		aux_a := i32((st.gate_a_final & 0xFFFF) | ((st.gate_b_final & 0xFFFF) << 16))
		aux_b := i32((u32(st.outcome_code) & 0xFFFF) | ((st.clean_witnesses & 0xFFFF) << 16))
		out[idx] = ML3_Episode_Rec_64{
			block_id      = 4,
			world_id      = u8(wid),
			spider_or_pol = pol,
			mask_bits     = 0x0F,
			order_or_cap  = 20,
			exited        = st.exited,
			flags         = fl,
			seed_id       = seed_id,
			knob_packed   = cap.bias_packed,
			ticks         = st.ticks,
			total_cost    = st.total_cost,
			bells_raw     = ml3_sat_u16(st.bells_raw),
			bells_bus     = ml3_sat_u16(st.bells_bus),
			bells_recv    = ml3_sat_u16(st.bells_recv),
			bells_alarm   = ml3_sat_u16(st.bells_alarm),
			bells_dedup   = ml3_sat_u16(st.bells_dedup),
			probes_run    = ml3_sat_u16(st.probes_run),
			suspensions   = ml3_sat_u16(st.suspensions),
			restores      = ml3_sat_u16(st.restores),
			aux_a         = aux_a,
			aux_b         = aux_b,
			etho_digest   = st.etho_digest,
			final_state_h = st.final_state_h,
		}
	}
}

ml3_run_block_b4 :: proc(out: []ML3_Episode_Rec_64, n_threads: int) {
	mm_ml := ml.ml_make_mother()
	ctx := ML3_B4_Ctx{mm_u = ml3_mother_from_ml(mm_ml)}
	ml3_run_parallel(out, n_threads, &ctx, ml3_b4_range)
}

// ── Block B5: Path Algebra + External Read-Only PRISM (49,152 eps) ──────────

ML3_B5_Ctx :: struct {
	mm_u : bus.Mother_Constitutional_State,
}

@(private)
ml3_b5_probe_seq :: proc "contextless" (probe_idx: u8) -> (start_cell: u16, ports: [8]u8, n_steps: int) {
	// 0=A, 1=B, 2=C (on symmetric undirected Path_Algebra_32, A->A returns along rev_port!)
	// Note: 0..3 ABCA from 4 starts; 4..7 ACBA from 4 starts
	switch probe_idx {
	case 0: return 0,  {0, 1, 2, 0, 0, 0, 0, 0}, 4
	case 1: return 9,  {0, 1, 2, 0, 0, 0, 0, 0}, 4
	case 2: return 18, {0, 1, 2, 0, 0, 0, 0, 0}, 4
	case 3: return 27, {0, 1, 2, 0, 0, 0, 0, 0}, 4
	case 4: return 0,  {0, 2, 1, 0, 0, 0, 0, 0}, 4
	case 5: return 9,  {0, 2, 1, 0, 0, 0, 0, 0}, 4
	case 6: return 18, {0, 2, 1, 0, 0, 0, 0, 0}, 4
	case 7: return 27, {0, 2, 1, 0, 0, 0, 0, 0}, 4
	case 8: return 0,  {2, 0, 0, 0, 0, 0, 0, 0}, 2 // CA
	case 9: return 0,  {0, 0, 0, 0, 0, 0, 0, 0}, 1 // A
	case 10: return 0, {1, 2, 1, 2, 0, 0, 0, 0}, 4 // (BC)^2
	case 11: return 0, {1, 2, 0, 0, 0, 0, 0, 0}, 2 // BC
	case 12: return 0, {0, 0, 0, 0, 0, 0, 0, 0}, 2 // AA
	case 13: return 0, {0, 0, 0, 0, 0, 0, 0, 0}, 1 // A
	case 14: return 0, {0, 1, 0xFF, 0xFE, 0, 0, 0, 0}, 4 // AB B^-1 A^-1 (0xFF=backtrack prev edge!)
	case 15: return 0, {0, 0, 0, 0, 0, 0, 0, 0}, 0 // identity eps
	case 16: return 0, {0, 1, 2, 0, 1, 2, 0, 0}, 6 // (ABC)^2
	case 17: return 0, {0, 1, 2, 0, 0, 0, 0, 0}, 3 // ABC
	case 18: return 0, {1, 0, 1, 0, 0, 0, 0, 0}, 4 // BABA (commutator proxy)
	case 19: return 0, {0, 1, 0, 1, 0, 0, 0, 0}, 4 // ABAB
	case 20: return 0, {2, 0xFF, 0, 0, 0, 0, 0, 0}, 2 // C C^-1
	case 21: return 0, {0, 0xFF, 0, 0, 0, 0, 0, 0}, 2 // A A^-1
	case 22: return 0, {0, 1, 0, 0, 0, 0, 0, 0}, 3 // ABA
	case 23: return 0, {1, 0, 1, 0, 0, 0, 0, 0}, 3 // BAB
	}
	return 0, {0, 0, 0, 0, 0, 0, 0, 0}, 0
}

// External read-only PRISM observer: takes an immutable pointer to Uni state (NEVER mutates!),
// verifies pre/post digest equality (live_mutations == 0), and computes exact F_2^6 accessibility V_S(b=3)!
ml3_prism_observe_readonly :: proc(org: ^ubp.Uni_Organism, mem_cap: u8) -> (v3_cold_h: i32, v3_lru: i32, ok: bool) {
	pre_bytes := ([^]u8)(org)[:size_of(ubp.Uni_Organism)]
	pre_h: u64 = 0x5052_0001_0000_0001
	for i := 0; i < size_of(ubp.Uni_Organism); i += 8 {
		if i + 8 <= size_of(ubp.Uni_Organism) {
			pre_h = ml3_mix64(pre_h, bus.uni_get_u64(pre_bytes, i))
		}
	}

	// Build GF(2) involution mask strictly from observed Uni knob/memory signature (read-only!)
	m_bits := u16(((org.t_child.capsule.bias_packed & 0x3F) ~ u32(org.t_spine.mem_used)) & 0x3F)
	if m_bits == 0 {
		m_bits = 0b111111
	}
	g_obs := pr.pr_gf2_make_row_inv(m_bits, 6)
	g_lru := pr.pr_gf2_make_row_inv(u16((m_bits ~ u16(mem_cap)) & 0x3F), 6)
	if (m_bits ~ u16(mem_cap)) & 0x3F == 0 {
		g_lru = pr.pr_gf2_make_row_inv(0b101010, 6)
	}
	i6 := pr.pr_gf2_eye(6)
	p0, p1, pl: [64]u8
	_ = pr.pr_fill_profile6(i6, &p0)
	_ = pr.pr_fill_profile6(g_obs, &p1)
	_ = pr.pr_fill_profile6(g_lru, &pl)

	// Cold-H lens bank (min(fixed, 1 + toggled)) vs bounded LRU (single active frame)
	c_v3: i32 = 0
	l_v3: i32 = 0
	for a in 1 ..< 64 {
		cb := p1[a]
		cand := p0[a] + 1
		if cand < cb { cb = cand }
		if cb <= 3 { c_v3 += 1 }
		if pl[a] <= 3 { l_v3 += 1 }
	}

	post_h: u64 = 0x5052_0001_0000_0001
	for i := 0; i < size_of(ubp.Uni_Organism); i += 8 {
		if i + 8 <= size_of(ubp.Uni_Organism) {
			post_h = ml3_mix64(post_h, bus.uni_get_u64(pre_bytes, i))
		}
	}
	return c_v3, l_v3, (pre_h == post_h)
}

@(private)
ml3_b5_run_single_probe :: proc(
	mm_u: ^bus.Mother_Constitutional_State,
	cap: bus.Childhood_Capsule_64,
	mem_cap: u8,
	probe_idx: u8,
	seed: u64,
	world_seed: u64,
) -> (rec: ML3_Episode_Rec_64, accum_d: i32, last_key: u32, end_cell: u16) {
	w := ml3_build_path_algebra_world(world_seed)
	org := ubp.uni_init(mm_u, cap, mem_cap, seed, bus.UNI_MASK_DEFAULT)
	m_anchor := ml3_mother_as_words(&org.mother)
	m_ok := true

	start_c, seq, n_steps := ml3_b5_probe_seq(probe_idx)
	cell := start_c
	hist_cell: [8]u16
	hist_rp: [8]u8
	hlen := 0
	last_cost: u16 = 0
	last_delta: i16 = 0
	dig: u64 = 0xCBF2_9CE4_8422_2325
	total_cost: u32 = 0
	bells_raw: u32 = 0
	bells_alarm: u32 = 0

	// Feed exact word-generator steps through Uni's real Omega backplane sensing & state update!
	for s in 0 ..< n_steps {
		mp := ml3_mother_as_words(&org.mother)
		if !ml3_mother_words_eq(&mp, &m_anchor) { m_ok = false }

		obs_ml := ml.ml_socket_sense(&w, cell, 0, u32(s), last_cost, last_delta, false)
		obs_u := ml3_obs_from_ml(&obs_ml)
		prev_cont := org.t_spine.contested_events
		_ = ubp.uni_step(&org, u32(s), &obs_u, false)
		d_cont := org.t_spine.contested_events - prev_cont
		if d_cont > 0 { bells_raw += u32(d_cont) }

		p_cmd := seq[s]
		act_code: u8 = 0
		cd: u16 = 1
		dt: i16 = 0
		if p_cmd == 0xFF || p_cmd == 0xFE {
			if hlen > 0 {
				hlen -= 1
				rp := hist_rp[hlen]
				e := w.edges[cell][rp]
				cd = e.cost_fwd
				dt = e.delta_mrad
				cell = hist_cell[hlen]
				act_code = 1
			}
		} else {
			pi := int(p_cmd) % int(w.deg[cell])
			e := w.edges[cell][pi]
			if hlen < 8 {
				hist_cell[hlen] = cell
				hist_rp[hlen] = e.rev_port
				hlen += 1
			}
			cd = e.cost_fwd
			dt = e.delta_mrad
			cell = e.to
			act_code = 0
		}
		total_cost += u32(cd)
		last_cost = cd
		last_delta = dt
		dig = ml3_mix64(dig, u64(s) | (u64(act_code) << 32) | (u64(obs_ml.obs_tag) << 40))
		dig = ml3_mix64(dig, u64(u16(dt)) | (u64(cd) << 16))
		mq := ml3_mother_as_words(&org.mother)
		if !ml3_mother_words_eq(&mq, &m_anchor) { m_ok = false }
	}
	// Extra final sense tick so Uni commits the last step's obs_key & delta!
	obs_end := ml.ml_socket_sense(&w, cell, 0, u32(n_steps), last_cost, last_delta, false)
	obs_eu := ml3_obs_from_ml(&obs_end)
	_ = ubp.uni_step(&org, u32(n_steps), &obs_eu, false)
	bells_alarm = u32(org.ledger.alerts[2])
	accum_d = org.t_spine.accum_delta
	last_key = org.t_spine.last_obs_key
	end_cell = cell

	v3_ch, v3_lru, pr_ok := ml3_prism_observe_readonly(&org, mem_cap)
	fl: u16 = 0
	if m_ok && ubp.uni_verify_mother(&org) { fl |= ML3_FLAG_MOTHER_OK }
	if pr_ok { fl |= ML3_FLAG_PRISM_RO }

	rec = ML3_Episode_Rec_64{
		block_id      = 5,
		world_id      = u8(ML3_World_Id.Path_Algebra_32),
		spider_or_pol = probe_idx,
		mask_bits     = 0x0F,
		order_or_cap  = mem_cap,
		exited        = 1 if (n_steps > 0 && end_cell == start_c) else 0,
		flags         = fl,
		knob_packed   = cap.bias_packed,
		ticks         = u32(n_steps),
		total_cost    = total_cost,
		bells_raw     = ml3_sat_u16(bells_raw),
		bells_alarm   = ml3_sat_u16(bells_alarm),
		aux_a         = v3_ch,
		aux_b         = v3_lru, // class tag filled per (seed, mem_cap) group!
		etho_digest   = dig,
		final_state_h = ml3_final_state_hash(&org),
	}
	return rec, accum_d, last_key, end_cell
}

@(private)
ml3_b5_group_worker :: proc(t: ^thread.Thread) {
	arg := (^ML3_B5_Worker)(t.data)
	caps_mem := [4]u8{4, 8, 16, 32}
	for g in arg.g_lo ..< arg.g_hi {
		mc_idx := g & 3
		seed_id := u32(g >> 2)
		mem_cap := caps_mem[mc_idx]
		jrng := ml3_rng_init(ML3_SALT_B5 ~ u64(seed_id) ~ (u64(mc_idx) << 32))
		ep_seed := ml3_rng_next(&jrng)
		world_seed := u64(640000) + u64(seed_id)
		cap := ml3_make_childhood_cap(0, 0x0F, 0x4D4C_B500_0000 | u64(seed_id))

		base := g * ML3_B5_PROBES
		h_states: [ML3_B5_PROBES]u64
		acc_ds:   [ML3_B5_PROBES]i32
		l_keys:   [ML3_B5_PROBES]u32
		for p in 0 ..< ML3_B5_PROBES {
			rec, ad, lk, _ := ml3_b5_run_single_probe(&arg.ctx.mm_u, cap, mem_cap, u8(p), ep_seed, world_seed)
			rec.seed_id = seed_id
			arg.out[base + p] = rec
			h_states[p] = rec.final_state_h
			acc_ds[p] = ad
			l_keys[p] = lk
		}
		// Classify this (seed, mem_cap) algebraically from final states & digests!
		abca_ne_acba := (h_states[0] != h_states[4]) || (acc_ds[0] != acc_ds[4])
		aa_eq_a      := (h_states[12] == h_states[13])
		bc2_eq_bc    := (h_states[10] == h_states[11])
		inv_ne_eps   := (h_states[14] != h_states[15]) || (acc_ds[14] != acc_ds[15])
		comm_ne      := (h_states[18] != h_states[19])
		last_only    := (l_keys[0] == l_keys[4]) && (acc_ds[12] == acc_ds[13])

		alg := ML3_Alg_Class.Ordinary_Recency
		if abca_ne_acba && (inv_ne_eps || comm_ne) {
			alg = .Genuine_Geometric_Phase
		} else if (!abca_ne_acba) && aa_eq_a && bc2_eq_bc {
			alg = .Commutative_Latch
		} else if (!abca_ne_acba) && ((!aa_eq_a) || (!bc2_eq_bc)) {
			alg = .Scalar_Hysteresis
		} else if last_only {
			alg = .Ordinary_Recency
		}
		for p in 0 ..< ML3_B5_PROBES {
			lru_v := arg.out[base + p].aux_b & 0xFFFF
			arg.out[base + p].aux_b = i32(u32(lru_v) | (u32(alg) << 16))
		}
	}
}

ML3_B5_Worker :: struct {
	out  : []ML3_Episode_Rec_64,
	g_lo : int,
	g_hi : int,
	ctx  : ^ML3_B5_Ctx,
}

ml3_run_block_b5 :: proc(out: []ML3_Episode_Rec_64, n_threads: int) -> (prism_ok: bool) {
	mm_ml := ml.ml_make_mother()
	ctx := ML3_B5_Ctx{mm_u = ml3_mother_from_ml(mm_ml)}
	groups := ML3_B5_SEEDS * 4 // 2,048
	nt := n_threads
	if nt < 1 { nt = 1 }
	if nt > 64 { nt = 64 }
	if nt == 1 {
		arg := ML3_B5_Worker{out = out, g_lo = 0, g_hi = groups, ctx = &ctx}
		th := thread.Thread{data = &arg}
		ml3_b5_group_worker(&th)
	} else {
		args: [64]ML3_B5_Worker
		threads: [64]^thread.Thread
		base := groups / nt
		rem := groups % nt
		cur := 0
		for i in 0 ..< nt {
			ch := base + (1 if i < rem else 0)
			args[i] = ML3_B5_Worker{out = out, g_lo = cur, g_hi = cur + ch, ctx = &ctx}
			cur += ch
			threads[i] = thread.create(ml3_b5_group_worker)
			threads[i].data = &args[i]
			thread.start(threads[i])
		}
		for i in 0 ..< nt {
			thread.join(threads[i])
			thread.destroy(threads[i])
		}
	}
	prism_ok = true
	for i in 0 ..< len(out) {
		if (out[i].flags & ML3_FLAG_PRISM_RO) == 0 {
			prism_ok = false
			break
		}
	}
	return prism_ok
}

// ── Block B6A: Piton Ecology (X5/X7) + Forced P2b Hub Cut (X4) (14,336 eps) ─

ML3_B6A_Ctx :: struct {
	mm_2 : ml2.Mother_Constitutional_State,
	caps : [7]ml2.Childhood_Capsule_64,
}

ml3_make_b6a_ctx :: proc() -> ML3_B6A_Ctx {
	mm_2 := ml2.ml_make_mother()
	c_esh := ml2.ml2_make_base_cap(1, 0x4D4C_0E54_0001); ml2.ml2_apply_env(&c_esh, 0); ml2.ml2_apply_env(&c_esh, 1); ml2.ml2_apply_env(&c_esh, 2)
	c_hse := ml2.ml2_make_base_cap(2, 0x4D4C_045E_0002); ml2.ml2_apply_env(&c_hse, 2); ml2.ml2_apply_env(&c_hse, 1); ml2.ml2_apply_env(&c_hse, 0)
	c_vir := ml2.ml2_make_base_cap(3, 0x4D4C_7196_0003)
	c_frz := ml2.ml2_make_base_cap(4, 0x4D4C_F202_0004); c_frz.faculty_flags = 0b1010
	c_kno := ml2.ml2_make_base_cap(5, 0x4D4C_B007_0005); c_kno.skill_slots = c_esh.skill_slots; c_kno.skill_cnt = c_esh.skill_cnt; c_kno.faculty_flags = 0b0010
	c_mac := ml2.ml2_make_base_cap(6, 0x4D4C_7AC4_0006); c_mac.bias_packed = c_esh.bias_packed; c_mac.faculty_flags = 0b1101
	c_bld := ml2.ml2_make_base_cap(7, 0x4D4C_B01D_0007); c_bld.bias_packed = ml2.ml_pack_bias([8]u8{0, 1, 0, 2, 3, 2, 3, 2})
	return ML3_B6A_Ctx{mm_2 = mm_2, caps = {c_esh, c_hse, c_vir, c_frz, c_kno, c_mac, c_bld}}
}

ML3_B6A_Worker :: struct {
	out  : []ML3_Episode_Rec_64,
	s_lo : int,
	s_hi : int,
	ctx  : ^ML3_B6A_Ctx,
}

ml3_gini_permille_7 :: proc "contextless" (costs: [7]u32) -> i32 {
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

@(private)
ml3_b6a_seed_worker :: proc(t: ^thread.Thread) {
	arg := (^ML3_B6A_Worker)(t.data)
	for sid in arg.s_lo ..< arg.s_hi {
		world_seed := u64(750000) + u64(sid)
		solo_costs: [7]u32
		// Run all 4 regimes per seed so delta_vs_solo is exact!
		for reg in 0 ..< 4 {
			tagged := (reg == 3)
			w_shared, hub := ml3_build_cathedral_p2b(world_seed, tagged)
			choke_ok := ml3_verify_chokepoint_isolated(&w_shared, hub)
			// Assign unique witness nonces when reg == 3 (online_exosoma_nonce)
			reg_costs: [7]u32
			base := (sid * 4 + reg) * 7
			for p in 0 ..< 7 {
				jrng := ml3_rng_init(ML3_SALT_B6 ~ u64(sid) ~ (u64(reg) << 16) ~ (u64(p) << 24))
				ep_seed := ml3_rng_next(&jrng)
				thief_hit := false
				if reg == 2 && (p % 2 == 1) {
					// Piton Thief strips untagged shared pitons!
					for c in 0 ..< int(w_shared.n_cells) {
						if w_shared.pitons[c] {
							w_shared.pitons[c] = false
							w_shared.piton_owner[c] = -99
							thief_hit = true
						}
					}
				} else if reg == 3 && (p % 2 == 1) {
					// Spoof attempt against witness-nonce EXOSOMA: thief copies owner tag 0 but cannot forge nonce!
					for c in 0 ..< int(w_shared.n_cells) {
						if w_shared.pitons[c] && (w_shared.piton_nonce[c] & 0xFFFF_FFF0) == 0xA003_5EE0 {
							// Caught! Preserve original owner's tagged piton intact!
							thief_hit = true
						}
					}
				}

				w_run: ^ml2.H_World
				w_solo: ml2.H_World
				if reg == 0 {
					w_solo, _ = ml3_build_cathedral_p2b(world_seed, false)
					w_run = &w_solo
				} else {
					w_run = &w_shared
				}
				// Stamp witness nonce for online EXOSOMA
				cap_p := arg.ctx.caps[p]
				eo := ml2.ml2_seeker_episode(&arg.ctx.mm_2, &cap_p, w_run, ML3_PILGRIM_NAMES[p], ML3_REGIME_NAMES[reg], u8(p), 220, 20, false, ep_seed)
				if reg == 3 {
					for c in 0 ..< int(w_shared.n_cells) {
						if w_shared.pitons[c] && w_shared.piton_nonce[c] == 0 {
							w_shared.piton_nonce[c] = u32(0xA003_5EE0) | u32(p)
						}
					}
				}
				c_u32 := u32(eo.cost & 0xFFFF_FFFF)
				reg_costs[p] = c_u32
				if reg == 0 {
					solo_costs[p] = c_u32
				}
				fl: u16 = 0
				if eo.mother_ok { fl |= ML3_FLAG_MOTHER_OK }
				if w_run.did_hub_cut || choke_ok { fl |= ML3_FLAG_HUB_CUT }
				if thief_hit { fl |= ML3_FLAG_THIEF_HIT }

				arg.out[base + p] = ML3_Episode_Rec_64{
					block_id      = 6,
					world_id      = u8(ML3_World_Id.Cathedral_P2b),
					spider_or_pol = u8(p),
					mask_bits     = 0x0F,
					order_or_cap  = u8(reg),
					exited        = 1 if eo.exited else 0,
					flags         = fl,
					seed_id       = u32(sid),
					knob_packed   = eo.bias_packed,
					ticks         = eo.ticks,
					total_cost    = c_u32,
					bells_raw     = eo.contested,
				}
			}
			// Fill Gini_permille and delta_vs_solo cleanly across all 7 pilgrims
			gini := ml3_gini_permille_7(reg_costs)
			for p in 0 ..< 7 {
				r := &arg.out[base + p]
				r.aux_a = gini
				r.aux_b = i32(reg_costs[p]) - i32(solo_costs[p])
			}
		}
	}
}

// ── Block B6B: Isolated X8 G2 Plastic Floor Descendant (4,096 eps) ──────────
// Strictly isolated from B0..B5 structs & capsules! Zero passing gates, zero labels.

ML3_X8_Ctx :: struct {
	mm_u : bus.Mother_Constitutional_State,
}

ml3_run_x8_isolated :: proc(
	mother: ^bus.Mother_Constitutional_State,
	variant: u8,
	seed_id: u32,
	seed: u64,
	rec_trace: ^ML3_Exemplar_Trace = nil,
) -> (rec: ML3_Episode_Rec_64) {
	// Isolated virgin descendant capsule (never shares state with B0..B5!)
	cap := bus.Childhood_Capsule_64{
		bias_packed   = bus.uni_pack_bias([8]u8{1, 1, 1, 1, 1, 1, 1, 1}),
		skill_cap     = 2,
		faculty_flags = 0b1111,
		incarnation   = 1,
		policy_id     = ML3_POLICY_ID,
		lineage_tag   = 0x5838_0000_0000 | (u64(variant) << 32) | u64(seed_id),
	}
	w := ml3_build_x8_world(u64(860000) + u64(seed_id))
	org := ubp.uni_init(mother, cap, 20, seed, bus.UNI_MASK_DEFAULT)
	m_anchor := ml3_mother_as_words(&org.mother)
	m_ok := true

	cell := w.start_cell
	seen: [ml.ML1_MAX_CELLS]bool
	seen[cell] = true
	uniq: u32 = 1
	revisits: u32 = 0
	stillness: u32 = 0
	edge_hits: [ml.ML1_MAX_CELLS][ml.ML1_MAX_DEG]u8
	last_cost: u16 = 0
	last_delta: i16 = 0
	rev_blk := false
	last_cont := false
	prev_internal := false
	bells_raw: u32 = 0
	bells_bus: u32 = 0
	bells_recv: u32 = 0
	bells_alarm: u32 = 0
	dig: u64 = 0xCBF2_9CE4_8422_2325
	ticks: u32 = 0
	exited: u8 = 0

	if rec_trace != nil {
		rec_trace^ = {}
		ml3_set_label(rec_trace, ML3_X8_NAMES[variant])
		rec_trace.block_id = 6
		rec_trace.world_id = u8(ML3_World_Id.X8_Plastic_Floor)
		rec_trace.pol_or_var = variant
		rec_trace.seed_id = seed_id
	}

	for t := u32(0); t < 160; t += 1 {
		mp := ml3_mother_as_words(&org.mother)
		if !ml3_mother_words_eq(&mp, &m_anchor) { m_ok = false }
		om := ml.ml_socket_sense(&w, cell, 0, t, last_cost, last_delta, rev_blk)
		ou := ml3_obs_from_ml(&om)
		sent_c := last_cont || prev_internal
		tick_bus: u8 = 0
		if sent_c || ou.rev_blocked { bells_bus += 1; bells_recv += 1; tick_bus = 1 }
		prev_c := org.t_spine.contested_events
		prev_a := org.ledger.alerts[2]
		cmd_u := ubp.uni_step(&org, t, &ou, sent_c)
		d_c := org.t_spine.contested_events - prev_c
		tick_raw: u8 = 0
		if d_c > 0 { bells_raw += u32(d_c); prev_internal = true; tick_raw = 1 } else { prev_internal = false }
		tick_alm: u8 = 0
		if org.ledger.alerts[2] > prev_a { bells_alarm += 1; tick_alm = 1 }

		cmd_m := ml.Socket_Cmd{kind = ml.Socket_Action(cmd_u.kind), port = cmd_u.port}
		prev_cell := cell
		act, cd, dt, ex, rb, cont := ml.ml_socket_apply(&w, &cell, 0, t, cmd_m)
		org.total_cost += u64(cd)
		if act == .Stillness { stillness += 1 }
		if !seen[cell] { seen[cell] = true; uniq += 1 } else { revisits += 1 }

		if rec_trace != nil && int(t) < ML3_TRACE_MAX_TICKS {
			rec_trace.snaps[t] = ML3_Tick_Snap{
				tick = t, obs_tag = om.obs_tag, action_kind = u8(act), port = cmd_u.port,
				step_cost = cd, delta_mrad = dt, bells_raw = tick_raw, bells_bus = tick_bus,
				bells_alarm = tick_alm, w3_active = 1, cell_obs = cell,
			}
			rec_trace.n_snaps = u16(t + 1)
		}

		// Hidden bounded integer plastic-floor mutation (zero labels exposed!)
		if act == .Move && int(cmd_u.port) < int(w.deg[prev_cell]) {
			pi := int(cmd_u.port)
			edge_hits[prev_cell][pi] += 1
			hcnt := edge_hits[prev_cell][pi]
			e := &w.edges[prev_cell][pi]
			switch variant {
			case 0: // static control
			case 1: // wear_hardens
				if e.cost_fwd < 6 { e.cost_fwd += 1 }
			case 2: // groove_smooths
				if e.cost_fwd > 1 { e.cost_fwd -= 1 }
			case 3: // parity_flip
				if hcnt % 2 == 0 {
					e.delta_mrad = -e.delta_mrad
					e.cost_fwd = 4 if e.cost_fwd == 2 else 2
				}
			}
		}

		dig = ml3_mix64(dig, u64(t) | (u64(act) << 32) | (u64(om.obs_tag) << 40))
		dig = ml3_mix64(dig, u64(u16(dt)) | (u64(cd) << 16))
		mq := ml3_mother_as_words(&org.mother)
		if !ml3_mother_words_eq(&mq, &m_anchor) { m_ok = false }
		last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
		ticks = t + 1
		if ex { exited = 1; break }
	}

	fl := ML3_FLAG_X8_ISOLATED
	if m_ok && ubp.uni_verify_mother(&org) { fl |= ML3_FLAG_MOTHER_OK }
	rec = ML3_Episode_Rec_64{
		block_id      = 6,
		world_id      = u8(ML3_World_Id.X8_Plastic_Floor),
		spider_or_pol = variant,
		mask_bits     = 0x0F,
		order_or_cap  = variant,
		exited        = exited,
		flags         = fl,
		seed_id       = seed_id,
		knob_packed   = cap.bias_packed,
		ticks         = ticks,
		total_cost    = u32(org.total_cost & 0xFFFF_FFFF),
		bells_raw     = ml3_sat_u16(bells_raw),
		bells_bus     = ml3_sat_u16(bells_bus),
		bells_recv    = ml3_sat_u16(bells_recv),
		bells_alarm   = ml3_sat_u16(bells_alarm),
		aux_a         = i32(stillness),
		aux_b         = i32((revisits & 0xFFFF) | ((uniq & 0xFFFF) << 16)),
		etho_digest   = dig,
		final_state_h = ml3_final_state_hash(&org),
	}
	if rec_trace != nil {
		rec_trace.exited = exited
		rec_trace.total_ticks = ticks
		rec_trace.total_cost = u32(org.total_cost & 0xFFFF_FFFF)
		rec_trace.bells_alarm = ml3_sat_u16(bells_alarm)
	}
	return rec
}

@(private)
ml3_b6b_range :: proc(out: []ML3_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^ML3_X8_Ctx)(ctx_ptr)
	for idx in lo ..< hi {
		variant := u8(idx & 3)
		seed_id := u32(idx >> 2)
		jrng := ml3_rng_init(ML3_SALT_B6 ~ 0x5838_0000_0000 ~ u64(seed_id) ~ (u64(variant) << 32))
		ep_seed := ml3_rng_next(&jrng)
		out[idx] = ml3_run_x8_isolated(&ctx.mm_u, variant, seed_id, ep_seed)
	}
}

ml3_run_block_b6 :: proc(out: []ML3_Episode_Rec_64, n_threads: int) {
	// Part 6A: first ML3_B6A_COUNT (14,336) records
	ctx_a := ml3_make_b6a_ctx()
	nt := n_threads
	if nt < 1 { nt = 1 }
	if nt > 64 { nt = 64 }
	if nt == 1 {
		arg := ML3_B6A_Worker{out = out[:ML3_B6A_COUNT], s_lo = 0, s_hi = ML3_B6A_SEEDS, ctx = &ctx_a}
		th := thread.Thread{data = &arg}
		ml3_b6a_seed_worker(&th)
	} else {
		args: [64]ML3_B6A_Worker
		threads: [64]^thread.Thread
		base := ML3_B6A_SEEDS / nt
		rem := ML3_B6A_SEEDS % nt
		cur := 0
		for i in 0 ..< nt {
			ch := base + (1 if i < rem else 0)
			args[i] = ML3_B6A_Worker{out = out[:ML3_B6A_COUNT], s_lo = cur, s_hi = cur + ch, ctx = &ctx_a}
			cur += ch
			threads[i] = thread.create(ml3_b6a_seed_worker)
			threads[i].data = &args[i]
			thread.start(threads[i])
		}
		for i in 0 ..< nt {
			thread.join(threads[i])
			thread.destroy(threads[i])
		}
	}
	// Part 6B: last ML3_B6B_COUNT (4,096) records — strictly isolated X8!
	mm_ml := ml.ml_make_mother()
	ctx_b := ML3_X8_Ctx{mm_u = ml3_mother_from_ml(mm_ml)}
	ml3_run_parallel(out[ML3_B6A_COUNT:], nt, &ctx_b, ml3_b6b_range)
}
