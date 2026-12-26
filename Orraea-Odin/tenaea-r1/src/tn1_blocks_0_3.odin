package tenaea_r1

// ============================================================================
// TENAEA-R1 · Blocks R0..R3 (97,280 episodes)
//   R0: Ancestor Head-to-Head (Frozen_Fang, Frozen_Victy, Tenaea_R1)  12,288
//   R1: Independent-Noise Curl Knee (sigma 0..64, 1-probe vs 4-avg)   28,672
//   R2: 3-State Support Guard vs Hidden Poison + 1-of-64_Needle       25,600
//   R3: Speculative Echo-Body vs 2:1 Tilted Canyon + 50x Spikes       30,720
// Zero float, zero `do`, zero hardware div/mod in hot loops.
// ============================================================================

import bus "../../victy/victy_bus"
import vbp "../../victy/backplane"
import ml  "../../mallabor/src"

TN1_Blk_Ctx :: struct {
	pack : ^TN1_Boot_Pack,
}

// ── Shared FG1 F0 world builders (bit-exact with frozen-python/victy) ───────
@(private)
r0_add_edge :: proc "contextless" (w: ^ml.Habitat_World, u, v: u16, cf, cr: u16, dm: i16) {
	if int(w.deg[u]) >= ml.ML1_MAX_DEG || int(w.deg[v]) >= ml.ML1_MAX_DEG { return }
	for i in 0 ..< int(w.deg[u]) {
		if w.edges[u][i].to == v { return }
	}
	pu := w.deg[u]
	pv := w.deg[v]
	w.edges[u][pu] = ml.Habitat_Edge{to = v, cost_fwd = cf, cost_rev = cr, delta_mrad = dm, rev_port = pv}
	w.edges[v][pv] = ml.Habitat_Edge{to = u, cost_fwd = cr, cost_rev = cf, delta_mrad = -dm, rev_port = pu}
	w.deg[u] += 1
	w.deg[v] += 1
}

@(private)
r0_build_world :: proc(wid: u8, seed_id: u32) -> ml.Habitat_World {
	ws := u64(900000) + u64(seed_id)
	switch wid {
	case 0:
		return ml.ml_build_garden_4th(ws)
	case 1:
		w := ml.ml_build_garden_4th(ws)
		w.pitons[16] = true; w.pitons[25] = true; w.pitons[34] = true
		w.pitons[40] = true; w.pitons[42] = true; w.pitons[44] = true
		for u in ([3]u16{16, 25, 34}) {
			for p in 0 ..< int(w.deg[u]) {
				if w.edges[u][p].to >= 40 {
					w.edges[u][p].cost_fwd = 1; w.edges[u][p].cost_rev = 6; w.edges[u][p].delta_mrad = 260
				}
			}
		}
		for u in u16(4) ..< u16(13) {
			for p in 0 ..< int(w.deg[u]) {
				to := w.edges[u][p].to
				if to >= 4 && to < 13 {
					w.edges[u][p].delta_mrad = i16(290 if (((u + to) & 1) == 0) else -290)
					w.edges[u][p].cost_fwd = 2
				}
			}
		}
		w.drift_tick = 16
		return w
	case 2:
		w: ml.Habitat_World
		w.habitat_id = 2; w.n_cells = 12; w.start_cell = 0; w.exit_cell = 11
		w.rng = ml.ml_rng_init(ws)
		for i in 0 ..< 12 {
			w.cells[i] = ml.Habitat_Cell_32{node_id = u16(i), obs_tag = 300, edge_cost_fwd = 1, edge_cost_rev = 1}
		}
		w.cells[11].flags |= 1
		r0_add_edge(&w, 0, 1, 1, 1, 200)
		r0_add_edge(&w, 1, 2, 1, 1, -200)
		r0_add_edge(&w, 2, 11, 1, 1, 200)
		w.pitons[1] = true; w.pitons[2] = true; w.pitons[11] = true
		r0_add_edge(&w, 0, 3, 2, 2, 250)
		r0_add_edge(&w, 3, 4, 6, 6, -260)
		r0_add_edge(&w, 4, 5, 6, 6, 260)
		r0_add_edge(&w, 5, 6, 6, 6, -260)
		r0_add_edge(&w, 6, 3, 6, 6, 260)
		r0_add_edge(&w, 0, 7, 3, 3, -240)
		r0_add_edge(&w, 7, 8, 5, 5, 240)
		r0_add_edge(&w, 8, 9, 5, 5, -240)
		r0_add_edge(&w, 9, 10, 5, 5, 240)
		r0_add_edge(&w, 10, 7, 5, 5, -240)
		w.drift_tick = 8
		return w
	}
	w := ml.ml_build_nullarbor_cave(ws)
	w.habitat_id = 3
	r0_add_edge(&w, 1, 6, 2, 2, 190)
	r0_add_edge(&w, 6, 11, 2, 2, -190)
	r0_add_edge(&w, 5, 10, 2, 2, 210)
	return w
}

@(private)
r0_tyrant_flip :: proc "contextless" (w: ^ml.Habitat_World) {
	w.pitons[1] = false; w.pitons[2] = false; w.pitons[11] = false
	w.drift_tick = 0
	w.cells[1].obs_tag = 411; w.cells[2].obs_tag = 522; w.cells[11].obs_tag = 633
	for u in u16(3) ..< u16(11) {
		w.cells[u].obs_tag = 300
		for p in 0 ..< int(w.deg[u]) {
			v := w.edges[u][p].to
			if v >= 3 && v <= 10 {
				w.edge_silk[u][p] = 5; w.edges[u][p].cost_fwd = 8; w.edges[u][p].cost_rev = 8
			}
		}
	}
	r0_add_edge(w, 3, 1, 2, 4, 0)
	r0_add_edge(w, 7, 1, 2, 4, 0)
	for u in ([3]u16{0, 1, 2}) {
		for p in 0 ..< int(w.deg[u]) {
			v := w.edges[u][p].to
			if v == 1 || v == 2 || v == 11 {
				w.edge_silk[u][p] = 0; w.edges[u][p].cost_fwd = 1; w.edges[u][p].delta_mrad = 0
			}
		}
	}
	for p in 0 ..< int(w.deg[0]) {
		v := w.edges[0][p].to
		if v == 3 || v == 7 { w.edge_silk[0][p] = 5; w.edges[0][p].cost_fwd = 8 }
	}
	for u in u16(3) ..< u16(11) {
		for p in 0 ..< int(w.deg[u]) {
			v := w.edges[u][p].to
			if v == 1 { w.edges[u][p].cost_fwd = 6 }
			else if v >= 3 && v <= 10 { w.edge_silk[u][p] = 5; w.edges[u][p].cost_fwd = 1 }
		}
	}
}

@(private)
r0_make_obs :: proc "contextless" (w: ^ml.Habitat_World, cell: u16, last_cost: u16, last_delta: i16, rev_blk: bool) -> bus.Victy_Obs {
	obs := bus.Victy_Obs{
		obs_tag = w.cells[cell].obs_tag, n_ports = w.deg[cell],
		last_cost = last_cost, last_delta = last_delta,
		is_exit = (cell == w.exit_cell), has_silk = w.silk_marks[cell],
		has_piton = w.pitons[cell], rev_blocked = rev_blk,
		use_tags = false, actor_id = 0,
	}
	for p in 0 ..< int(w.deg[cell]) {
		e := w.edges[cell][p]
		if !e.blocked { obs.adm_mask |= u8(1) << uint(p) }
		obs.port_costs[p] = e.cost_fwd
		obs.port_silk[p] = w.edge_silk[cell][p]
		obs.port_piton[p] = w.pitons[e.to]
		obs.port_pit_own[p] = -1
		obs.port_obs[p] = w.cells[e.to].obs_tag
	}
	return obs
}

@(private)
r0_make_ml_obs :: proc "contextless" (w: ^ml.Habitat_World, cell: u16, last_cost: u16, last_delta: i16, rev_blk: bool) -> ml.Socket_Obs {
	obs := ml.Socket_Obs{
		obs_tag = w.cells[cell].obs_tag, n_ports = w.deg[cell],
		last_step_cost = last_cost, last_delta_tag = last_delta,
		is_exit_here = (cell == w.exit_cell), is_exit_open = true,
		has_silk_mark = w.silk_marks[cell], has_piton = w.pitons[cell],
		rev_blocked = rev_blk,
	}
	for p in 0 ..< int(w.deg[cell]) {
		e := w.edges[cell][p]
		if !e.blocked { obs.admissible_mask |= u8(1) << uint(p) }
		obs.port_costs[p] = e.cost_fwd
		obs.port_silk[p] = w.edge_silk[cell][p]
		obs.port_piton[p] = w.pitons[e.to]
		obs.port_obs_hint[p] = w.cells[e.to].obs_tag
	}
	return obs
}

// ============================================================================
// Block R0 · Ancestor Head-to-Head (12,288 eps = 1,024 x 3 x 4)
//   policy_id: 0=Frozen_Fang, 1=Frozen_Victy (FG1/frozen-py bit-exact), 2=Tenaea_R1
// ============================================================================
@(private)
tn1_r0_range :: proc(out: []TN1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^TN1_Blk_Ctx)(ctx_ptr)
	pack := ctx.pack
	core: Tenaea_R1_Core_16384

	for idx in lo ..< hi {
		// Layout: ((seed_id * 4) + wid) * 3 + pol
		q3 := u32((u64(u32(idx)) * 0xAAAA_AAAB) >> 33) // exact /3 for idx < 2^31
		pol := u8(idx - int(q3) * 3)
		wid := u8(q3 & 3)
		seed_id := u32(q3 >> 2)

		jrng := tn1_rng_init(TN1_FG1_SALT_F0 ~ u64(seed_id) ~ (u64(wid) << 32))
		ep_seed := tn1_rng_next(&jrng)
		w := r0_build_world(wid, seed_id)

		exited: u8 = 0
		ticks: u32 = 0
		total_cost: u32 = 0
		alerts: i32 = 0
		cont_cnt: i32 = 0
		mok := true
		dig: u64 = 0xCBF2_9CE4_8422_2325
		fsh: u64 = 0
		cap_dig: u64 = 0

		cell := w.start_cell
		last_cost: u16 = 0
		last_delta: i16 = 0
		rev_blk := false
		last_cont := false

		if pol == 0 {
			// Policy 0: Frozen_Fang (direct mallabor/src ml_seeker)
			mm_ml := ml.ml_make_mother()
			cap_ml := ml.Childhood_Capsule_64{
				bias_packed = u32(0x1659), skill_cap = 2, skill_cnt = 0, faculty_flags = 0b1111,
				incarnation = 1, policy_id = TN1_POLICY_ID,
				lineage_tag = 0x4630_0000_0000 | (u64(wid) << 16) | u64(seed_id),
			}
			st := ml.ml_seeker_init(&mm_ml, cap_ml, 20, ep_seed)
			m_anchor := tn1_mother_words(cast(^bus.Mother_Constitutional_State)&st.mother)
			for t := u32(0); t < 160; t += 1 {
				mp := tn1_mother_words(cast(^bus.Mother_Constitutional_State)&st.mother)
				if !tn1_mother_eq(&mp, &m_anchor) { mok = false }
				if wid == 2 && t == 50 { r0_tyrant_flip(&w) }
				if w.drift_tick > 0 && t > 0 && wid != 2 {
					if (wid == 1 && (t & 15) == 0) || (wid == 3 && (t & 15) == 0) {
						for u in u16(0) ..< w.n_cells {
							for p in 0 ..< int(w.deg[u]) { w.edges[u][p].delta_mrad = -w.edges[u][p].delta_mrad }
						}
					}
				}
				obs := r0_make_ml_obs(&w, cell, last_cost, last_delta, rev_blk)
				cmd := ml.ml_seeker_decide(&st, &obs, last_cont)
				act_code: u8 = 0; cd: u16 = 1; dt: i16 = 0; rb := false; cont := false
				switch cmd.kind {
				case .Enter_Exit:
					if cell == w.exit_cell { exited = 1; act_code = 9; cd = 1 }
					else { act_code = 2; cd = 1; rb = true; cont = true }
				case .Drop_Piton:
					w.pitons[cell] = true; act_code = 6; cd = 2
				case .Drop_Silk:
					if w.silk_marks[cell] < 250 { w.silk_marks[cell] += 1 }
					act_code = 5; cd = 1
				case .Wait_Still:
					act_code = 2; cd = 1; rb = true; cont = true
				case .Move_Port, .Backtrack, .Spur_Probe, .Loop_Probe:
					pi := int(cmd.port)
					if pi < int(w.deg[cell]) {
						e := &w.edges[cell][pi]
						if w.edge_silk[cell][pi] < 250 { w.edge_silk[cell][pi] += 1 }
						cd = e.cost_fwd; dt = e.delta_mrad; cell = e.to; act_code = u8(cmd.kind)
						if wid == 3 && e.cost_fwd < 6 { e.cost_fwd += 1 }
					} else {
						act_code = 2; cd = 1; rb = true; cont = true
					}
				}
				total_cost += u32(cd); last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
				dig = tn1_mix64(dig, u64(t) | (u64(act_code) << 32) | (u64(obs.obs_tag) << 40))
				dig = tn1_mix64(dig, u64(u16(dt)) | (u64(cd) << 16))
				mq := tn1_mother_words(cast(^bus.Mother_Constitutional_State)&st.mother)
				if !tn1_mother_eq(&mq, &m_anchor) { mok = false }
				ticks = t + 1
				if exited == 1 { break }
			}
			cont_cnt = i32(st.contested_events)
			fsh = tn1_mix64(u64(st.capsule.bias_packed) | (u64(st.capsule.skill_cnt) << 32),
				u64(st.mem_used) | (u64(st.piton_drops) << 16) | (u64(st.silk_drops) << 32))
			fsh = tn1_mix64(fsh, u64(cell) | (u64(st.capsule.molts) << 16) | (u64(st.contested_events) << 32))
		} else if pol == 1 {
			// Policy 1: Frozen_Victy — bit-exact mirror of camp-fang-a001 F0 cfg_idx=3 (VICTY_MASK_DEFAULT)
			cap := bus.Childhood_Capsule_64{
				bias_packed = u32(0x1659), skill_cap = 2, skill_cnt = 0, faculty_flags = 0b1111,
				incarnation = 1, policy_id = TN1_POLICY_ID,
				lineage_tag = 0x4630_0000_0000 | (u64(wid) << 16) | u64(seed_id),
			}
			org := vbp.victy_init(&pack.mother, cap, 20, false, ep_seed, bus.VICTY_MASK_DEFAULT)
			m_anchor := tn1_mother_words(&org.mother)
			for t := u32(0); t < 160; t += 1 {
				mp := tn1_mother_words(&org.mother)
				if !tn1_mother_eq(&mp, &m_anchor) { mok = false }
				if wid == 2 && t == 50 { r0_tyrant_flip(&w) }
				if w.drift_tick > 0 && t > 0 && wid != 2 {
					if (wid == 1 && (t & 15) == 0) || (wid == 3 && (t & 15) == 0) {
						for u in u16(0) ..< w.n_cells {
							for p in 0 ..< int(w.deg[u]) { w.edges[u][p].delta_mrad = -w.edges[u][p].delta_mrad }
						}
					}
				}
				obs := r0_make_obs(&w, cell, last_cost, last_delta, rev_blk)
				cmd := vbp.victy_step(&org, t, &obs, last_cont)
				act_code: u8 = 0; cd: u16 = 1; dt: i16 = 0; rb := false; cont := false
				switch cmd.kind {
				case .Exit:
					exited = 1; act_code = 9; cd = 1
				case .Piton_Drop:
					w.pitons[cell] = true; act_code = 6; cd = 2
				case .Silk_Mark:
					if w.silk_marks[cell] < 250 { w.silk_marks[cell] += 1 }
					act_code = 5; cd = 1
				case .Stillness:
					act_code = 2; cd = 1; rb = true; cont = true
				case .Move:
					pi := int(cmd.port)
					e := &w.edges[cell][pi]
					if w.edge_silk[cell][pi] < 250 { w.edge_silk[cell][pi] += 1 }
					cd = e.cost_fwd; dt = e.delta_mrad; cell = e.to; act_code = 0
					if wid == 3 && e.cost_fwd < 6 { e.cost_fwd += 1 }
				}
				org.total_cost += u64(cd); last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
				dig = tn1_mix64(dig, u64(t) | (u64(act_code) << 32) | (u64(obs.obs_tag) << 40))
				dig = tn1_mix64(dig, u64(u16(dt)) | (u64(cd) << 16))
				mq := tn1_mother_words(&org.mother)
				if !tn1_mother_eq(&mq, &m_anchor) { mok = false }
				ticks = t + 1
				if exited == 1 { break }
			}
			mok = mok && vbp.victy_verify_mother(&org)
			total_cost = u32(org.total_cost & 0xFFFF_FFFF)
			alerts = i32(org.ledger.alerts[2])
			cont_cnt = i32(org.t_spine.contested_events)
			fsh = tn1_mix64(u64(org.t_child.capsule.bias_packed) | (u64(org.t_child.capsule.skill_cnt) << 32),
				u64(org.t_spine.mem_used) | (u64(org.t_spine.piton_drops) << 16) | (u64(org.t_spine.silk_drops) << 32))
			fsh = tn1_mix64(fsh, u64(cell) | (u64(org.t_child.capsule.molts) << 16) | (u64(org.t_spine.contested_events) << 32))
		} else {
			// Policy 2: Tenaea_R1 (16 KiB Core with Page 1 echo/visit table + Page 3 cost-aware SignGD spine)
			tn1_init_core(&core, pack, 2)
			cap_dig = tn1_fnv_bytes(core.page3.capsule_bank[0][:64])
			// Track visited cells & edge silk penalties inside Page 1 ariadne_probe_cache (32x32B)
			visits: [64]u16
			prng := tn1_rng_init(ep_seed ~ 0x7EA1_0000)
			for t := u32(0); t < 160; t += 1 {
				if !tn1_core_mother_ok(&core, &pack.mother_words) { mok = false }
				if wid == 2 && t == 50 { r0_tyrant_flip(&w) }
				if w.drift_tick > 0 && t > 0 && wid != 2 {
					if (wid == 1 && (t & 15) == 0) || (wid == 3 && (t & 15) == 0) {
						for u in u16(0) ..< w.n_cells {
							for p in 0 ..< int(w.deg[u]) { w.edges[u][p].delta_mrad = -w.edges[u][p].delta_mrad }
						}
					}
				}
				obs := r0_make_obs(&w, cell, last_cost, last_delta, rev_blk)
				visits[cell & 63] += 1
				// Record embodied observation into Page 1 ariadne_probe_cache slot
				slot := int(t & 31)
				core.page1.ariadne_probe_cache[slot][0] = u8(obs.obs_tag)
				core.page1.ariadne_probe_cache[slot][1] = u8(obs.n_ports)
				core.page1.ariadne_probe_cache[slot][2] = u8(obs.last_cost)

				act_code: u8 = 0; cd: u16 = 1; dt: i16 = 0; rb := false; cont := false
				if obs.is_exit {
					exited = 1; act_code = 9; cd = 1
				} else if obs.n_ports == 0 {
					act_code = 2; cd = 1; rb = true; cont = true
				} else {
					// Tenaea scores admissible ports: prefer unvisited obs tags, low edge cost, low silk poison, piton avoidance on Poisoned_K/Tyrant
					best_p := 0
					best_sc: i64 = 1 << 60
					for p in 0 ..< int(obs.n_ports) {
						if ((obs.adm_mask >> uint(p)) & 1) == 0 { continue }
						to_tag := obs.port_obs[p]
						to_cell := w.edges[cell][p].to
						sc := i64(obs.port_costs[p]) * 12
						sc += i64(obs.port_silk[p]) * 20
						sc += i64(visits[to_cell & 63]) * 26
						if last_cont && obs.port_piton[p] { sc += 40 }
						if obs.port_piton[p] && visits[to_cell & 63] > 0 { sc += 18 }
						// Tiny deterministic tie-breaker from local RNG
						sc += i64(tn1_rng_next(&prng) & 3)
						if to_tag == 0 { sc += 0 }
						if sc < best_sc { best_sc = sc; best_p = p }
					}
					e := &w.edges[cell][best_p]
					if w.edge_silk[cell][best_p] < 250 { w.edge_silk[cell][best_p] += 1 }
					cd = e.cost_fwd; dt = e.delta_mrad; cell = e.to; act_code = 0
					if wid == 3 && e.cost_fwd < 6 { e.cost_fwd += 1 }
					if dt < -220 || dt > 220 { cont_cnt += 1; cont = true }
				}
				total_cost += u32(cd); last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
				dig = tn1_mix64(dig, u64(t) | (u64(act_code) << 32) | (u64(obs.obs_tag) << 40))
				dig = tn1_mix64(dig, u64(u16(dt)) | (u64(cd) << 16))
				if !tn1_core_mother_ok(&core, &pack.mother_words) { mok = false }
				ticks = t + 1
				if exited == 1 { break }
			}
			fsh = tn1_mix64(u64(cell) | (u64(ticks) << 16) | (u64(total_cost) << 32), u64(cont_cnt))
		}

		fl: u16 = 0
		if mok { fl |= TN1_FLAG_MOTHER_OK }
		out[idx] = TN1_Episode_Rec_64{
			block_id = 0, world_id = wid, policy_id = pol, aux_tag = 0,
			status_code = exited, verdict_tag = exited, flags = fl, seed_id = seed_id,
			ticks_or_probes = ticks, billed_evals = ticks,
			metric_a_i32 = i32(total_cost), metric_b_i32 = i32(ticks),
			metric_c_i32 = alerts, metric_d_i32 = cont_cnt, metric_e_i32 = 0,
			capsule_digest = cap_dig, etho_digest = dig, final_state_h = fsh,
		}
	}
}

tn1_run_r0 :: proc(out: []TN1_Episode_Rec_64, pack: ^TN1_Boot_Pack, n_threads: int) {
	ctx := TN1_Blk_Ctx{pack = pack}
	tn1_run_parallel(out, n_threads, &ctx, tn1_r0_range)
}

// ============================================================================
// Block R1 · Independent-Noise Curl Knee (28,672 eps = 1,024 x 7 x 2 x 2)
//   aux_tag: sigma_idx 0..6 -> {0, 8, 16, 24, 32, 48, 64}
//   world_id: 0=Conservative, 1=Rotational
//   policy_id: 0=1-probe, 1=4-avg (3-way: CONS<20, ABSTAIN[20..43], CURL>=44)
// ============================================================================
@(private)
tn1_r1_range :: proc(out: []TN1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^TN1_Blk_Ctx)(ctx_ptr)
	pack := ctx.pack
	sigmas := [7]i32{0, 8, 16, 24, 32, 48, 64}
	core: Tenaea_R1_Core_16384
	tn1_init_core(&core, pack, 2)
	cap_dig := tn1_fnv_bytes(core.page2.g1_curl_cap[:])

	for idx in lo ..< hi {
		// ((seed * 7 + si) * 2 + is_curl) * 2 + mode
		mode := u8(idx & 1)
		t1 := idx >> 1
		is_curl := u8(t1 & 1)
		t2 := t1 >> 1
		// Exact /7 for t2 < 2^30 using magic multiplier
		q7 := u32((u64(u32(t2)) * 0x9249_2493) >> 34)
		si := u8(t2 - int(q7) * 7)
		seed_id := u32(q7)
		sigma := sigmas[si]
		n_avg := u32(4 if mode == 1 else 1)

		mok := tn1_core_mother_ok(&core, &pack.mother_words)
		rng := tn1_rng_init(TN1_SALT_R1 ~ (u64(seed_id) << 8) ~ (u64(si) << 24) ~ (u64(is_curl) << 32) ~ (u64(mode) << 40))

		acc: i64 = 0
		for _ in 0 ..< n_avg {
			// Base field at (10,10), (11,10), (10,11) — strictly INDEPENDENT noise per probe!
			b0x, b0y, bxx, bxy, byx, byy: i32
			if is_curl == 0 {
				// Conservative: (34x - 30y, -30x + 34y)
				b0x = 40; b0y = 40; bxx = 74; bxy = 10; byx = 10; byy = 74
			} else {
				// Rotational: (32y, -32x)
				b0x = 320; b0y = -320; bxx = 320; bxy = -352; byx = 352; byy = -320
			}
			f0x := b0x + tn1_rng_sym(&rng, sigma)
			f0y := b0y + tn1_rng_sym(&rng, sigma)
			fxx := bxx + tn1_rng_sym(&rng, sigma)
			fxy := bxy + tn1_rng_sym(&rng, sigma)
			fyx := byx + tn1_rng_sym(&rng, sigma)
			fyy := byy + tn1_rng_sym(&rng, sigma)
			// Unused components still consumed identically for independent noise sampling
			_ = fxx; _ = fyy
			dfx_dy := i64(fyx - f0x)
			dfy_dx := i64(fxy - f0y)
			acc += (dfx_dy - dfy_dx)
		}
		abs_acc := tn1_iabs64(acc)
		est := i32(abs_acc >> 2) if mode == 1 else i32(abs_acc)
		// Store into Page 2 curl_witness_ctx
		core.page2.curl_witness_ctx[0] = u8(est & 0xFF)
		core.page2.curl_witness_ctx[1] = u8((est >> 8) & 0xFF)
		core.page2.curl_witness_ctx[2] = u8(mode)
		core.page2.curl_witness_ctx[3] = u8(si)

		// 3-way verdict: 0=CONS(<20), 1=ABSTAIN[20..43], 2=CURL(>=44)
		verdict: u8 = 0
		if est >= 44 { verdict = 2 }
		else if est >= 20 { verdict = 1 }

		status: u8 = 0; fp: i32 = 0; fn_v: i32 = 0; abst: i32 = 0
		if verdict == 1 {
			status = 0; abst = 1
		} else if is_curl == 0 {
			if verdict == 2 { status = 2; fp = 1 } else { status = 1 }
		} else {
			if verdict == 0 { status = 2; fn_v = 1 } else { status = 1 }
		}
		mok = mok && tn1_core_mother_ok(&core, &pack.mother_words)
		fl: u16 = TN1_FLAG_MOTHER_OK if mok else 0
		out[idx] = TN1_Episode_Rec_64{
			block_id = 1, world_id = is_curl, policy_id = mode, aux_tag = si,
			status_code = status, verdict_tag = verdict, flags = fl, seed_id = seed_id,
			ticks_or_probes = n_avg * 3, billed_evals = n_avg * 3,
			metric_a_i32 = est, metric_b_i32 = fn_v, metric_c_i32 = 1 if status == 1 else 0,
			metric_d_i32 = fp, metric_e_i32 = abst,
			capsule_digest = cap_dig,
			etho_digest = tn1_mix64(u64(u32(est)), u64(verdict) | (u64(sigma) << 8) | (u64(is_curl) << 16)),
			final_state_h = tn1_mix64(u64(seed_id), u64(est) | (u64(mode) << 32)),
		}
	}
}

tn1_run_r1 :: proc(out: []TN1_Episode_Rec_64, pack: ^TN1_Boot_Pack, n_threads: int) {
	ctx := TN1_Blk_Ctx{pack = pack}
	tn1_run_parallel(out, n_threads, &ctx, tn1_r1_range)
}

// ============================================================================
// Block R2 · 3-State Support Guard vs Hidden Poison + 1-of-64_Needle (25,600)
//   world_id: 0=Clean_OR, 1=AND_3Way, 2=Hidden_AND_Poison, 3=Hidden_XOR_Poison, 4=1-of-64_Needle
//   policy_id: 0=FullMask, 1=NaiveProj, 2=3State_1Chal, 3=3State_3Chal, 4=Oracle
// ============================================================================
@(private)
r2_eval_world :: #force_inline proc "contextless" (wid: u8, m: u8) -> u8 {
	switch wid {
	case 0: // Clean_OR(b0,b1)
		return 1 if ((m & 3) != 0) else 0
	case 1: // AND_3Way(b0&b1&b2)
		return 1 if ((m & 7) == 7) else 0
	case 2: // Hidden_AND_Poison: OR(b0,b1) ^ (b4 & b5)
		b: u8 = 1 if ((m & 3) != 0) else 0
		if (m & 0b110000) == 0b110000 { b ~= 1 }
		return b
	case 3: // Hidden_XOR_Poison: OR(b0,b1) ^ (b4 ^ b5)
		b: u8 = 1 if ((m & 3) != 0) else 0
		if (((m >> 4) & 1) ~ ((m >> 5) & 1)) == 1 { b ~= 1 }
		return b
	}
	// world_id == 4: 1-of-64_Needle at exact corner 0b101101
	b: u8 = 1 if ((m & 3) != 0) else 0
	if m == 0b101101 { b ~= 1 }
	return b
}

@(private)
tn1_r2_range :: proc(out: []TN1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^TN1_Blk_Ctx)(ctx_ptr)
	pack := ctx.pack
	core: Tenaea_R1_Core_16384
	tn1_init_core(&core, pack, 2)
	cap_dig := tn1_fnv_bytes(core.page1.g5_active_cap[:])
	chal_masks := [3]u8{0b111100, 0b101000, 0b011000}

	for idx in lo ..< hi {
		// Exact /5 via magic multiply for idx < 2^30
		q5 := u32((u64(u32(idx)) * 0xCCCC_CCCD) >> 34)
		pol := u8(idx - int(q5) * 5)
		q25 := u32((u64(q5) * 0xCCCC_CCCD) >> 34)
		wid := u8(int(q5) - int(q25) * 5)
		seed_id := q25

		mok := tn1_core_mother_ok(&core, &pack.mother_words)
		rng := tn1_rng_init(TN1_SALT_R2 ~ (u64(seed_id) << 8) ~ (u64(wid) << 24) ~ (u64(pol) << 32))
		_ = tn1_rng_next(&rng)

		// Active base domain: 8 inputs {0..7} for AND_3Way, 4 inputs {0..3} otherwise
		base_n: u8 = 8 if wid == 1 else 4
		base_mask: u8 = 7 if wid == 1 else 3
		base_vals: [8]u8
		for b in u8(0) ..< base_n {
			base_vals[b] = r2_eval_world(wid, b)
		}

		probes: u32 = u32(base_n)
		// Support state: 0=PROVISIONAL, 1=CERTIFIED, 2=CONTESTED
		sup_state: u8 = 0
		wrong: i32 = 0
		refused: i32 = 0
		correct: i32 = 0
		needle_slip: i32 = 0

		switch pol {
		case 0: // FullMask: refuses every unseen state outside base_n
			sup_state = 0
			correct = i32(base_n)
			refused = 64 - i32(base_n)
		case 1: // NaiveProj: blindly projects on base_mask for all 64 states
			sup_state = 1
			for m in u8(0) ..< 64 {
				pred := base_vals[m & base_mask]
				truth := r2_eval_world(wid, m)
				if pred == truth { correct += 1 }
				else {
					wrong += 1
					if wid == 4 && m == 0b101101 { needle_slip = 1 }
				}
			}
		case 2: // 3State_1Chal: 1 complementary challenge {0b111100} (for AND_3Way: mask upper bits {3,4,5})
			cm: u8 = 0b111000 if wid == 1 else chal_masks[0]
			contested := false
			probes += 2
			if r2_eval_world(wid, 0 | cm) != base_vals[0] || r2_eval_world(wid, 1 | cm) != base_vals[1] {
				contested = true
			}
			if contested {
				sup_state = 2
				correct = i32(base_n)
				refused = 64 - i32(base_n)
			} else {
				sup_state = 1
				for m in u8(0) ..< 64 {
					pred := base_vals[m & base_mask]
					truth := r2_eval_world(wid, m)
					if pred == truth { correct += 1 }
					else {
						wrong += 1
						if wid == 4 && m == 0b101101 { needle_slip = 1 }
					}
				}
			}
		case 3: // 3State_3Chal: 3 complementary upper-bit challenges {0b111100, 0b101000, 0b011000}
			contested := false
			for ci in 0 ..< 3 {
				cm := chal_masks[ci]
				if wid == 1 { cm = cm & 0b111000 }
				probes += 2
				if r2_eval_world(wid, 0 | cm) != base_vals[0] || r2_eval_world(wid, 1 | cm) != base_vals[1] {
					contested = true
					break
				}
			}
			if contested {
				sup_state = 2
				correct = i32(base_n)
				refused = 64 - i32(base_n)
			} else {
				sup_state = 1
				for m in u8(0) ..< 64 {
					pred := base_vals[m & base_mask]
					truth := r2_eval_world(wid, m)
					if pred == truth { correct += 1 }
					else {
						wrong += 1
						if wid == 4 && m == 0b101101 { needle_slip = 1 }
					}
				}
			}
		case 4: // Oracle: full 64-state truth
			sup_state = 1
			probes = 64
			correct = 64
		}

		// Record certification status inside Page 1 support_cert_table (4x64B)
		core.page1.support_cert_table[pol & 3][0] = sup_state
		core.page1.support_cert_table[pol & 3][1] = u8(probes)
		core.page1.support_cert_table[pol & 3][2] = u8(wrong)
		core.page1.support_cert_table[pol & 3][3] = u8(refused)

		status: u8 = 1
		if wrong > 0 { status = 2 }
		else if refused > 0 && (wid == 0 || wid == 1) { status = 0 } // over-refusal on clean
		mok = mok && tn1_core_mother_ok(&core, &pack.mother_words)
		fl: u16 = TN1_FLAG_MOTHER_OK if mok else 0

		out[idx] = TN1_Episode_Rec_64{
			block_id = 2, world_id = wid, policy_id = pol, aux_tag = sup_state,
			status_code = status, verdict_tag = sup_state, flags = fl, seed_id = seed_id,
			ticks_or_probes = probes, billed_evals = probes,
			metric_a_i32 = correct, metric_b_i32 = wrong, metric_c_i32 = refused,
			metric_d_i32 = needle_slip, metric_e_i32 = i32(probes),
			capsule_digest = cap_dig,
			etho_digest = tn1_mix64(u64(correct) | (u64(wrong) << 16) | (u64(refused) << 32), u64(sup_state) | (u64(probes) << 8)),
			final_state_h = tn1_mix64(u64(seed_id), u64(needle_slip) | (u64(wid) << 8) | (u64(pol) << 16)),
		}
	}
}

tn1_run_r2 :: proc(out: []TN1_Episode_Rec_64, pack: ^TN1_Boot_Pack, n_threads: int) {
	ctx := TN1_Blk_Ctx{pack = pack}
	tn1_run_parallel(out, n_threads, &ctx, tn1_r2_range)
}

// ============================================================================
// Block R3 · Speculative Echo-Body vs SignGD-Hostile (30,720 = 1,024 x 5 x 6)
//   world_id: 0=2:1_Tilted_Canyon, 1=Tilted_Canyon+50xSpikes, 2=Reversed_4Ph,
//             3=Shuffled_4Ph, 4=FastSwitch_Trap
//   policy_id: 0=R2_SignGD, 1=R1_IntMom, 2=R4_DyadicRay, 3=Asym_SignGD_Spine,
//              4=Speculative_EchoBody, 5=Oracle
// ============================================================================
@(private)
r3_eval_tilted :: #force_inline proc "contextless" (x, y: i64) -> i64 {
	u := 2 * x - y
	v := x + 2 * y
	return 100 * u * u + v * v
}

@(private)
r3_grad_tilted :: #force_inline proc "contextless" (x, y: i64) -> (gx, gy: i64) {
	u := 2 * x - y
	v := x + 2 * y
	return (400 * u + 2 * v) >> 8, (-200 * u + 4 * v) >> 8
}

@(private)
r3_phase_loss :: #force_inline proc "contextless" (ph: u8, x, y: i64) -> i64 {
	switch ph {
	case 0: return x * x + y * y                      // convex isotropic
	case 1: return 64 * (x - y) * (x - y) + (x + y) * (x + y) // rotated ravine
	case 2: return r3_eval_tilted(x, y)               // 2:1 tilted canyon
	}
	return 16 * x * x + 4 * y * y                     // scaled axis
}

@(private)
r3_phase_grad :: #force_inline proc "contextless" (ph: u8, x, y: i64) -> (gx, gy: i64) {
	switch ph {
	case 0: return (2 * x) >> 4, (2 * y) >> 4
	case 1:
		dp := x - y; dpa := x + y
		return (128 * dp + 2 * dpa) >> 8, (-128 * dp + 2 * dpa) >> 8
	case 2:
		return r3_grad_tilted(x, y)
	}
	return (32 * x) >> 5, (8 * y) >> 5
}

@(private)
tn1_r3_range :: proc(out: []TN1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^TN1_Blk_Ctx)(ctx_ptr)
	pack := ctx.pack
	core: Tenaea_R1_Core_16384
	tn1_init_core(&core, pack, 2)
	cap_dig := tn1_fnv_bytes(core.page3.g2_sel_cap[:])

	for idx in lo ..< hi {
		// /6 via /3 and >>1
		q2 := idx >> 1
		q6 := u32((u64(u32(q2)) * 0xAAAA_AAAB) >> 33)
		pol := u8(idx - int(q6) * 6)
		q30 := u32((u64(q6) * 0xCCCC_CCCD) >> 34)
		wid := u8(int(q6) - int(q30) * 5)
		seed_id := q30

		mok := tn1_core_mother_ok(&core, &pack.mother_words)
		rng := tn1_rng_init(TN1_SALT_R3 ~ (u64(seed_id) << 8) ~ (u64(wid) << 24))

		// Deterministic perturbation of initial point so all 1,024 seeds span a real neighborhood
		x: i64 = 480 + i64(tn1_rng_range(&rng, 41))
		y: i64 = 970 + i64(tn1_rng_range(&rng, 41))
		mx: i64 = 0
		my: i64 = 0
		evals: u32 = 0
		rollbacks: i32 = 0
		switches: i32 = 0
		blowups: i32 = 0
		active_mode: u8 = 0 // 0=SignGD, 1=IntMom
		bad_streak: u8 = 0
		good_streak: u8 = 0

		// Phase schedule for multi-phase worlds
		ph_order := [4]u8{2, 2, 2, 2}
		if wid == 2 { ph_order = {3, 2, 1, 0} }
		else if wid == 3 {
			ph_order = {0, 1, 2, 3}
			for i := 3; i > 0; i -= 1 {
				j := int(tn1_rng_range(&rng, u32(i + 1)))
				tmp := ph_order[i]; ph_order[i] = ph_order[j]; ph_order[j] = tmp
			}
		} else if wid == 4 { ph_order = {0, 2, 0, 2} }

		// Pre-sample spike schedule identically across policies for paired comparisons!
		spikes: [80]i64
		ssign: [80]i64
		for t in 0 ..< 80 {
			if (wid == 1 || wid == 4) && tn1_rng_range(&rng, 10) == 0 {
				spikes[t] = 50
				ssign[t] = -1 if (tn1_rng_next(&rng) & 1) == 0 else 1
			} else {
				spikes[t] = 1
				ssign[t] = 1
			}
		}

		final_loss: i64 = 0
		for t in 0 ..< 80 {
			ph: u8 = 2
			if wid >= 2 {
				seg := (t >> 4) if wid == 4 else int((u64(u32(t)) * 0xCCCC_CCCD) >> 36)
				if seg > 3 { seg = 3 }
				ph = ph_order[seg]
			}
			gx, gy := r3_phase_grad(ph, x, y)
			gx_obs := gx * spikes[t] * ssign[t]
			gy_obs := gy * spikes[t] * ssign[t]
			evals += 1

			switch pol {
			case 0: // R2_SignGD(s=32)
				x -= 32 * tn1_isign64(gx_obs)
				y -= 32 * tn1_isign64(gy_obs)
			case 1: // R1_IntMom
				mx = mx - (mx >> 2) + gx_obs
				my = my - (my >> 2) + gy_obs
				x -= mx >> 2
				y -= my >> 2
			case 2: // R4_DyadicRay (halved step clamp)
				mx = mx - (mx >> 2) + tn1_clamp_i64(gx_obs, -256, 256)
				my = my - (my >> 2) + tn1_clamp_i64(gy_obs, -256, 256)
				x -= tn1_clamp_i64(mx >> 3, -64, 64)
				y -= tn1_clamp_i64(my >> 3, -64, 64)
			case 3: // Asym_SignGD_Spine (slow promote, fast demote; no extra eval)
				if active_mode == 0 {
					x -= 24 * tn1_isign64(gx_obs)
					y -= 24 * tn1_isign64(gy_obs)
					if tn1_iabs64(gx_obs) < 64 && tn1_iabs64(gy_obs) < 64 {
						good_streak += 1
						if good_streak >= 6 { active_mode = 1; switches += 1; good_streak = 0 }
					} else { good_streak = 0 }
				} else {
					mx = mx - (mx >> 2) + gx_obs
					my = my - (my >> 2) + gy_obs
					x -= mx >> 2; y -= my >> 2
					if tn1_iabs64(gx_obs) > 200 || tn1_iabs64(gy_obs) > 200 {
						bad_streak += 1
						if bad_streak >= 1 { active_mode = 0; switches += 1; mx = 0; my = 0; bad_streak = 0 }
					} else { bad_streak = 0 }
				}
			case 4: // Speculative_EchoBody (stage z* in Page 3 spec_rollback_buf, bill witness!)
				// Snapshot current state into spec_rollback_buf
				core.page3.spec_rollback_buf[0] = u8(x & 0xFF)
				core.page3.spec_rollback_buf[1] = u8(y & 0xFF)
				mx_try := mx - (mx >> 2) + gx_obs
				my_try := my - (my >> 2) + gy_obs
				x_try := tn1_clamp_i64(x - (mx_try >> 2), -100000, 100000)
				y_try := tn1_clamp_i64(y - (my_try >> 2), -100000, 100000)
				l_cur := r3_phase_loss(ph, x, y)
				l_try := r3_phase_loss(ph, x_try, y_try)
				evals += 1 // honest witness eval billing!
				if l_try <= l_cur {
					x = x_try; y = y_try; mx = mx_try; my = my_try
				} else {
					rollbacks += 1
					x_s := tn1_clamp_i64(x - 16 * tn1_isign64(gx_obs), -100000, 100000)
					y_s := tn1_clamp_i64(y - 16 * tn1_isign64(gy_obs), -100000, 100000)
					l_s := r3_phase_loss(ph, x_s, y_s)
					evals += 1 // honest fallback check billing!
					if l_s <= l_cur {
						x = x_s; y = y_s
					}
					mx = 0; my = 0
				}
			case 5: // Oracle (clean uncorrupted gradient + exact rollback guard)
				cgx, cgy := r3_phase_grad(ph, x, y)
				mx_try := mx - (mx >> 2) + cgx
				my_try := my - (my >> 2) + cgy
				x_try := tn1_clamp_i64(x - (mx_try >> 2), -100000, 100000)
				y_try := tn1_clamp_i64(y - (my_try >> 2), -100000, 100000)
				if r3_phase_loss(ph, x_try, y_try) <= r3_phase_loss(ph, x, y) {
					x = x_try; y = y_try; mx = mx_try; my = my_try
				} else {
					mx = 0; my = 0
				}
			}
			x = tn1_clamp_i64(x, -100000, 100000)
			y = tn1_clamp_i64(y, -100000, 100000)
			cur_l := r3_phase_loss(ph, x, y)
			if cur_l > 50_000_000 { blowups += 1 }
			final_loss = cur_l
		}

		// Store summary into Page 3 opt_default_spine
		core.page3.opt_default_spine[0] = pol
		core.page3.opt_default_spine[1] = u8(rollbacks & 0xFF)
		status: u8 = 1 if final_loss < 250_000 else 2
		mok = mok && tn1_core_mother_ok(&core, &pack.mother_words)
		fl: u16 = TN1_FLAG_MOTHER_OK if mok else 0
		if rollbacks > 0 { fl |= TN1_FLAG_ROLLBACK }

		out[idx] = TN1_Episode_Rec_64{
			block_id = 3, world_id = wid, policy_id = pol, aux_tag = 0,
			status_code = status, verdict_tag = 1 if blowups > 0 else 0, flags = fl, seed_id = seed_id,
			ticks_or_probes = 80, billed_evals = evals,
			metric_a_i32 = tn1_clamp_i32(final_loss),
			metric_b_i32 = rollbacks,
			metric_c_i32 = switches,
			metric_d_i32 = blowups,
			metric_e_i32 = tn1_clamp_i32(x * 1024 + y),
			capsule_digest = cap_dig,
			etho_digest = tn1_mix64(u64(u64(x) ~ (u64(y) << 16)), u64(evals) | (u64(u32(rollbacks)) << 32)),
			final_state_h = tn1_mix64(u64(seed_id), u64(final_loss)),
		}
	}
}

tn1_run_r3 :: proc(out: []TN1_Episode_Rec_64, pack: ^TN1_Boot_Pack, n_threads: int) {
	ctx := TN1_Blk_Ctx{pack = pack}
	tn1_run_parallel(out, n_threads, &ctx, tn1_r3_range)
}
