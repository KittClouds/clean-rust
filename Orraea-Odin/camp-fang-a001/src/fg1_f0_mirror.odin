package camp_fang_a001

// ============================================================================
// Block F0 · Matched-World Victy Mirror & Frozen-Python Parity (16,384 eps).
// 1,024 seeds x 4 worlds (Good_K, Poisoned_K, True_Tyrant, X8_G2_PlasticFloor)
//             x 4 authority masks (W0, W0+W3, W0+W2+W3, W0+W1+W2+W3).
// Includes explicit k5/k7 zero-sensitivity verification against Victy W0.
// ============================================================================

import bus "../../victy/victy_bus"
import vbp "../../victy/backplane"
import ml  "../../mallabor/src"

FG1_F0_Ctx :: struct {
	mm_v : bus.Mother_Constitutional_State,
}

fg1_f0_add_edge :: proc "contextless" (w: ^ml.Habitat_World, u, v: u16, cf, cr: u16, dm: i16) {
	if int(w.deg[u]) >= ml.ML1_MAX_DEG || int(w.deg[v]) >= ml.ML1_MAX_DEG { return }
	for i in 0 ..< int(w.deg[u]) { if w.edges[u][i].to == v { return } }
	pu := w.deg[u]; pv := w.deg[v]
	w.edges[u][pu] = ml.Habitat_Edge{to = v, cost_fwd = cf, cost_rev = cr, delta_mrad = dm, rev_port = pv}
	w.edges[v][pv] = ml.Habitat_Edge{to = u, cost_fwd = cr, cost_rev = cf, delta_mrad = -dm, rev_port = pu}
	w.deg[u] += 1; w.deg[v] += 1
}

fg1_f0_build_world :: proc(wid: u8, seed_id: u32) -> ml.Habitat_World {
	ws := u64(900000) + u64(seed_id)
	switch wid {
	case 0: // Good_K_Garden
		return ml.ml_build_garden_4th(ws)
	case 1: // Poisoned_K_Trap (exact a004 match)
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
				if w.edges[u][p].to >= 4 && w.edges[u][p].to < 13 {
					w.edges[u][p].delta_mrad = i16(290 if ((u + w.edges[u][p].to) % 2 == 0) else -290)
					w.edges[u][p].cost_fwd = 2
				}
			}
		}
		w.drift_tick = 16
		return w
	case 2: // True_Tyrant (exact a004 Phase-1 + Phase-2 flip at t=50)
		w: ml.Habitat_World
		w.habitat_id = 2; w.n_cells = 12; w.start_cell = 0; w.exit_cell = 11
		w.rng = ml.ml_rng_init(ws)
		for i in 0 ..< 12 {
			w.cells[i] = ml.Habitat_Cell_32{node_id = u16(i), obs_tag = 300, edge_cost_fwd = 1, edge_cost_rev = 1}
		}
		w.cells[11].flags |= 1
		fg1_f0_add_edge(&w, 0, 1, 1, 1, 200)
		fg1_f0_add_edge(&w, 1, 2, 1, 1, -200)
		fg1_f0_add_edge(&w, 2, 11, 1, 1, 200)
		w.pitons[1] = true; w.pitons[2] = true; w.pitons[11] = true
		fg1_f0_add_edge(&w, 0, 3, 2, 2, 250)
		fg1_f0_add_edge(&w, 3, 4, 6, 6, -260)
		fg1_f0_add_edge(&w, 4, 5, 6, 6, 260)
		fg1_f0_add_edge(&w, 5, 6, 6, 6, -260)
		fg1_f0_add_edge(&w, 6, 3, 6, 6, 260)
		fg1_f0_add_edge(&w, 0, 7, 3, 3, -240)
		fg1_f0_add_edge(&w, 7, 8, 5, 5, 240)
		fg1_f0_add_edge(&w, 8, 9, 5, 5, -240)
		fg1_f0_add_edge(&w, 9, 10, 5, 5, 240)
		fg1_f0_add_edge(&w, 10, 7, 5, 5, -240)
		w.drift_tick = 8
		return w
	}
	// wid == 3: X8_G2_PlasticFloor (wear_hardens exact a003 B6B match)
	w := ml.ml_build_nullarbor_cave(ws)
	w.habitat_id = 3
	fg1_f0_add_edge(&w, 1, 6, 2, 2, 190)
	fg1_f0_add_edge(&w, 6, 11, 2, 2, -190)
	fg1_f0_add_edge(&w, 5, 10, 2, 2, 210)
	return w
}

fg1_f0_tyrant_flip :: proc "contextless" (w: ^ml.Habitat_World) {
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
	fg1_f0_add_edge(w, 3, 1, 2, 4, 0)
	fg1_f0_add_edge(w, 7, 1, 2, 4, 0)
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

fg1_f0_make_obs :: proc "contextless" (w: ^ml.Habitat_World, cell: u16, last_cost: u16, last_delta: i16, rev_blk: bool) -> bus.Victy_Obs {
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

fg1_f0_run_one :: proc(
	mm: ^bus.Mother_Constitutional_State,
	wid: u8,
	cfg_idx: u8,
	seed_id: u32,
	bias_ovr: u32 = 0,
	use_ovr: bool = false,
) -> (exited: u8, ticks: u32, cost: u32, alerts: i32, cont_cnt: i32, dig: u64, fsh: u64, m_ok: bool) {
	masks := [4]u16{
		bus.VICTY_MASK_W0_SPINE,
		bus.VICTY_MASK_W0_SPINE | bus.VICTY_MASK_W3_CHILD,
		bus.VICTY_MASK_W0_SPINE | bus.VICTY_MASK_W2_JESTER | bus.VICTY_MASK_W3_CHILD,
		bus.VICTY_MASK_DEFAULT,
	}
	auth_mask := masks[cfg_idx & 3]
	jrng := fg1_rng_init(FG1_SALT_F0 ~ u64(seed_id) ~ (u64(wid) << 32))
	ep_seed := fg1_rng_next(&jrng)
	// Fixed deterministic capsule so Odin and frozen-python match bit-for-bit
	cap := bus.Childhood_Capsule_64{
		bias_packed = bias_ovr if use_ovr else u32(0x1659), // k0=1,k1=1,k2=1,k3=2,k4=1,k5=1,k6=1,k7=0
		skill_cap = 2, skill_cnt = 0, faculty_flags = 0b1111, incarnation = 1,
		policy_id = FG1_POLICY_ID, lineage_tag = 0x4630_0000_0000 | (u64(wid) << 16) | u64(seed_id),
	}
	w := fg1_f0_build_world(wid, seed_id)
	org := vbp.victy_init(mm, cap, 20, false, ep_seed, auth_mask)
	m_anchor := fg1_mother_words(&org.mother)
	m_ok = true

	cell := w.start_cell
	edge_hits: [ml.ML1_MAX_CELLS][ml.ML1_MAX_DEG]u8
	last_cost: u16 = 0; last_delta: i16 = 0; rev_blk := false; last_cont := false
	dig = 0xCBF2_9CE4_8422_2325

	for t := u32(0); t < 160; t += 1 {
		mp := fg1_mother_words(&org.mother)
		if !fg1_mother_eq(&mp, &m_anchor) { m_ok = false }
		if wid == 2 && t == 50 { fg1_f0_tyrant_flip(&w) }
		if w.drift_tick > 0 && t > 0 && (t % w.drift_tick) == 0 && wid != 2 {
			// Deterministic drift mirrored verbatim in verify_f0_parity.py
			for u in u16(0) ..< w.n_cells {
				for p in 0 ..< int(w.deg[u]) {
					w.edges[u][p].delta_mrad = -w.edges[u][p].delta_mrad
				}
			}
		}
		obs := fg1_f0_make_obs(&w, cell, last_cost, last_delta, rev_blk)
		cmd := vbp.victy_step(&org, t, &obs, last_cont)
		act_code := u8(cmd.kind); cd: u16 = 1; dt: i16 = 0; rb := false; cont := false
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
			cd = e.cost_fwd; dt = e.delta_mrad
			prev_c := cell
			cell = e.to
			act_code = 0
			if wid == 3 {
				edge_hits[prev_c][pi] += 1
				if e.cost_fwd < 6 { e.cost_fwd += 1 } // wear_hardens
			}
		}
		org.total_cost += u64(cd); last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
		dig = fg1_mix64(dig, u64(t) | (u64(act_code) << 32) | (u64(obs.obs_tag) << 40))
		dig = fg1_mix64(dig, u64(u16(dt)) | (u64(cd) << 16))
		mq := fg1_mother_words(&org.mother)
		if !fg1_mother_eq(&mq, &m_anchor) { m_ok = false }
		ticks = t + 1
		if exited == 1 { break }
	}
	m_ok = m_ok && vbp.victy_verify_mother(&org)
	cost = u32(org.total_cost & 0xFFFF_FFFF)
	alerts = i32(org.ledger.alerts[2])
	cont_cnt = i32(org.t_spine.contested_events)
	fsh = fg1_mix64(u64(org.t_child.capsule.bias_packed) | (u64(org.t_child.capsule.skill_cnt) << 32),
		u64(org.t_spine.mem_used) | (u64(org.t_spine.piton_drops) << 16) | (u64(org.t_spine.silk_drops) << 32))
	fsh = fg1_mix64(fsh, u64(cell) | (u64(org.t_child.capsule.molts) << 16) | (u64(org.t_spine.contested_events) << 32))
	return
}

// Verify k5/k7 zero-sensitivity in Victy W0 (audit note from MALLABOR-a004)
fg1_f0_check_k5_k7_zero :: proc(mm: ^bus.Mother_Constitutional_State, seed_id: u32) -> (k5_zero: bool, k7_zero: bool) {
	base_b := u32(0x1659)
	_, tk0, tc0, _, _, dg0, _, _ := fg1_f0_run_one(mm, 0, 3, seed_id, base_b, true)
	k5_zero = true; k7_zero = true
	for v in u32(0) ..< 4 {
		b5 := (base_b & ~(u32(3) << 10)) | (v << 10)
		_, tk, tc, _, _, dg, _, _ := fg1_f0_run_one(mm, 0, 3, seed_id, b5, true)
		if tk != tk0 || tc != tc0 || dg != dg0 { k5_zero = false }
		b7 := (base_b & ~(u32(3) << 14)) | (v << 14)
		_, tk, tc, _, _, dg, _, _ = fg1_f0_run_one(mm, 0, 3, seed_id, b7, true)
		if tk != tk0 || tc != tc0 || dg != dg0 { k7_zero = false }
	}
	return k5_zero, k7_zero
}

@(private)
fg1_f0_range :: proc(out: []FG1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^FG1_F0_Ctx)(ctx_ptr)
	for idx in lo ..< hi {
		cfg_idx := u8(idx & 3)
		t1 := idx >> 2
		wid := u8(t1 & 3)
		seed_id := u32(t1 >> 2)
		ex, tk, tc, al, cc, dg, fsh, mok := fg1_f0_run_one(&ctx.mm_v, wid, cfg_idx, seed_id)
		fl: u16 = 0
		if mok { fl |= FG1_FLAG_MOTHER_OK }
		// Check k5/k7 zero-sensitivity on first 64 seeds (full sweep stays fast)
		if seed_id < 64 && cfg_idx == 3 && wid == 0 {
			k5z, k7z := fg1_f0_check_k5_k7_zero(&ctx.mm_v, seed_id)
			if k5z { fl |= FG1_FLAG_K5_ZERO }
			if k7z { fl |= FG1_FLAG_K7_ZERO }
		}
		out[idx] = FG1_Episode_Rec_64{
			block_id = 0, world_or_arch = wid, policy_or_stage = cfg_idx, aux_tag = 0,
			status_code = ex, stolen_rule_id = 0, flags = fl, seed_id = seed_id,
			ticks_or_steps = tk, evals_or_cost = tc,
			metric_a_q10 = i32(tc), metric_b_q10 = i32(tk),
			metric_c_i32 = al, metric_d_i32 = cc,
			capsule_digest = 0, etho_digest = dg, final_state_h = fsh,
		}
	}
}

fg1_run_f0 :: proc(out: []FG1_Episode_Rec_64, n_threads: int) {
	ctx := FG1_F0_Ctx{mm_v = fg1_mother_from_ml(ml.ml_make_mother())}
	fg1_run_parallel(out, n_threads, &ctx, fg1_f0_range)
}
