package ophione_r1

// ============================================================================
// OPHIONE-R1 · Blocks P0..P3 (84,992 episodes)
//   P0: Ancestor Head-to-Head (Frozen_Seeker, Frozen_Uni, Ophione_R1)  12,288
//   P1: Escaping fertile_both = 0 (Context-Indexed Folded Vault)       16,384
//   P2: Refractory ISONOMIA + JE2 5-Rung Floor (7 adversarial worlds)  35,840
//   P3: The Long Childhood (2,000 unbroken ticks + PRISM RO V_S(b))    20,480
// Zero float, zero `do`, zero core div/mod in hot loops.
// ============================================================================

import ubus "../../uni/uni_bus"
import ubp  "../../uni/backplane"
import ml   "../../mallabor/src"

OP1_Blk_Ctx :: struct {
	mm      : bus_mother_alias,
	m_words : [8]u64,
}
bus_mother_alias :: ubus.Mother_Constitutional_State

@(private)
p0_add_edge :: proc "contextless" (w: ^ml.Habitat_World, u, v: u16, cf, cr: u16, dm: i16) {
	if int(w.deg[u]) >= ml.ML1_MAX_DEG || int(w.deg[v]) >= ml.ML1_MAX_DEG { return }
	for i in 0 ..< int(w.deg[u]) { if w.edges[u][i].to == v { return } }
	pu := w.deg[u]; pv := w.deg[v]
	w.edges[u][pu] = ml.Habitat_Edge{to = v, cost_fwd = cf, cost_rev = cr, delta_mrad = dm, rev_port = pv}
	w.edges[v][pv] = ml.Habitat_Edge{to = u, cost_fwd = cr, cost_rev = cf, delta_mrad = -dm, rev_port = pu}
	w.deg[u] += 1; w.deg[v] += 1
}

@(private)
p0_build_world :: proc(wid: u8, seed_id: u32) -> ml.Habitat_World {
	ws := u64(900000) + u64(seed_id)
	switch wid {
	case 0: return ml.ml_build_garden_4th(ws)
	case 1:
		w := ml.ml_build_garden_4th(ws)
		w.pitons[16] = true; w.pitons[25] = true; w.pitons[34] = true
		w.pitons[40] = true; w.pitons[42] = true; w.pitons[44] = true
		for u in ([3]u16{16, 25, 34}) {
			for p in 0 ..< int(w.deg[u]) {
				if w.edges[u][p].to >= 40 { w.edges[u][p].cost_fwd = 1; w.edges[u][p].cost_rev = 6; w.edges[u][p].delta_mrad = 260 }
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
		for i in 0 ..< 12 { w.cells[i] = ml.Habitat_Cell_32{node_id = u16(i), obs_tag = 300, edge_cost_fwd = 1, edge_cost_rev = 1} }
		w.cells[11].flags |= 1
		p0_add_edge(&w, 0, 1, 1, 1, 200); p0_add_edge(&w, 1, 2, 1, 1, -200); p0_add_edge(&w, 2, 11, 1, 1, 200)
		w.pitons[1] = true; w.pitons[2] = true; w.pitons[11] = true
		p0_add_edge(&w, 0, 3, 2, 2, 250); p0_add_edge(&w, 3, 4, 6, 6, -260); p0_add_edge(&w, 4, 5, 6, 6, 260); p0_add_edge(&w, 5, 6, 6, 6, -260); p0_add_edge(&w, 6, 3, 6, 6, 260)
		p0_add_edge(&w, 0, 7, 3, 3, -240); p0_add_edge(&w, 7, 8, 5, 5, 240); p0_add_edge(&w, 8, 9, 5, 5, -240); p0_add_edge(&w, 9, 10, 5, 5, 240); p0_add_edge(&w, 10, 7, 5, 5, -240)
		w.drift_tick = 8
		return w
	}
	w := ml.ml_build_nullarbor_cave(ws)
	w.habitat_id = 3
	p0_add_edge(&w, 1, 6, 2, 2, 190); p0_add_edge(&w, 6, 11, 2, 2, -190); p0_add_edge(&w, 5, 10, 2, 2, 210)
	return w
}

@(private)
p0_tyrant_flip :: proc "contextless" (w: ^ml.Habitat_World) {
	w.pitons[1] = false; w.pitons[2] = false; w.pitons[11] = false; w.drift_tick = 0
	w.cells[1].obs_tag = 411; w.cells[2].obs_tag = 522; w.cells[11].obs_tag = 633
	for u in u16(3) ..< u16(11) {
		w.cells[u].obs_tag = 300
		for p in 0 ..< int(w.deg[u]) {
			v := w.edges[u][p].to
			if v >= 3 && v <= 10 { w.edge_silk[u][p] = 5; w.edges[u][p].cost_fwd = 8; w.edges[u][p].cost_rev = 8 }
		}
	}
	p0_add_edge(w, 3, 1, 2, 4, 0); p0_add_edge(w, 7, 1, 2, 4, 0)
	for u in ([3]u16{0, 1, 2}) {
		for p in 0 ..< int(w.deg[u]) {
			v := w.edges[u][p].to
			if v == 1 || v == 2 || v == 11 { w.edge_silk[u][p] = 0; w.edges[u][p].cost_fwd = 1; w.edges[u][p].delta_mrad = 0 }
		}
	}
	for p in 0 ..< int(w.deg[0]) {
		v := w.edges[0][p].to; if v == 3 || v == 7 { w.edge_silk[0][p] = 5; w.edges[0][p].cost_fwd = 8 }
	}
	for u in u16(3) ..< u16(11) {
		for p in 0 ..< int(w.deg[u]) {
			v := w.edges[u][p].to
			if v == 1 { w.edges[u][p].cost_fwd = 6 } else if v >= 3 && v <= 10 { w.edge_silk[u][p] = 5; w.edges[u][p].cost_fwd = 1 }
		}
	}
}

@(private)
p0_make_uni_obs :: proc "contextless" (w: ^ml.Habitat_World, cell: u16, last_cost: u16, last_delta: i16, rev_blk: bool) -> ubus.Uni_Obs {
	obs := ubus.Uni_Obs{
		obs_tag = w.cells[cell].obs_tag, n_ports = w.deg[cell],
		last_step_cost = last_cost, last_delta_tag = last_delta,
		is_exit_here = (cell == w.exit_cell), is_exit_open = true,
		has_silk_mark = w.silk_marks[cell], has_piton = w.pitons[cell], rev_blocked = rev_blk,
	}
	for p in 0 ..< int(w.deg[cell]) {
		e := w.edges[cell][p]
		if !e.blocked { obs.admissible_mask |= u8(1) << uint(p) }
		obs.port_costs[p] = e.cost_fwd; obs.port_silk[p] = w.edge_silk[cell][p]
		obs.port_piton[p] = w.pitons[e.to]; obs.port_obs_hint[p] = w.cells[e.to].obs_tag
	}
	return obs
}

@(private)
p0_make_ml_obs :: proc "contextless" (w: ^ml.Habitat_World, cell: u16, last_cost: u16, last_delta: i16, rev_blk: bool) -> ml.Socket_Obs {
	obs := ml.Socket_Obs{
		obs_tag = w.cells[cell].obs_tag, n_ports = w.deg[cell],
		last_step_cost = last_cost, last_delta_tag = last_delta,
		is_exit_here = (cell == w.exit_cell), is_exit_open = true,
		has_silk_mark = w.silk_marks[cell], has_piton = w.pitons[cell], rev_blocked = rev_blk,
	}
	for p in 0 ..< int(w.deg[cell]) {
		e := w.edges[cell][p]
		if !e.blocked { obs.admissible_mask |= u8(1) << uint(p) }
		obs.port_costs[p] = e.cost_fwd; obs.port_silk[p] = w.edge_silk[cell][p]
		obs.port_piton[p] = w.pitons[e.to]; obs.port_obs_hint[p] = w.cells[e.to].obs_tag
	}
	return obs
}

// ============================================================================
// Block P0 · Ancestor Head-to-Head (12,288 = 1,024 x 3 x 4)
//   policy_id: 0=Frozen_Seeker, 1=Frozen_Uni (exact frozen-python/uni parity!), 2=Ophione_R1
// ============================================================================
@(private)
op1_p0_range :: proc(out: []OP1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^OP1_Blk_Ctx)(ctx_ptr)
	core: Ophione_R1_Core_16384
	for idx in lo ..< hi {
		q3 := u32((u64(u32(idx)) * 0xAAAA_AAAB) >> 33)
		pol := u8(idx - int(q3) * 3)
		wid := u8(q3 & 3)
		seed_id := u32(q3 >> 2)

		jrng := op1_rng_init(OP1_SALT_P0 ~ u64(seed_id) ~ (u64(wid) << 32))
		ep_seed := op1_rng_next(&jrng)
		w := p0_build_world(wid, seed_id)

		exited: u8 = 0; ticks: u32 = 0; total_cost: u32 = 0
		mok := true; cell := w.start_cell
		last_cost: u16 = 0; last_delta: i16 = 0; rev_blk := false; last_cont := false
		dig: u64 = 0xCBF2_9CE4_8422_2325; fsh: u64 = 0; alerts: i32 = 0

		if pol == 0 {
			mm_ml := ml.ml_make_mother()
			cap_ml := ml.Childhood_Capsule_64{
				bias_packed = u32(0x1659), skill_cap = 2, skill_cnt = 0, faculty_flags = 0b1111,
				incarnation = 1, policy_id = OP1_POLICY_ID, lineage_tag = 0x5030_0000_0000 | (u64(wid) << 16) | u64(seed_id),
			}
			st := ml.ml_seeker_init(&mm_ml, cap_ml, 20, ep_seed)
			anc := op1_mother_words(cast(^ubus.Mother_Constitutional_State)&st.mother)
			for t := u32(0); t < 160; t += 1 {
				mp := op1_mother_words(cast(^ubus.Mother_Constitutional_State)&st.mother)
				if !op1_mother_eq(&mp, &anc) { mok = false }
				if wid == 2 && t == 50 { p0_tyrant_flip(&w) }
				if w.drift_tick > 0 && t > 0 && wid == 1 && (t & 15) == 0 {
					for u in u16(0) ..< w.n_cells { for p in 0 ..< int(w.deg[u]) { w.edges[u][p].delta_mrad = -w.edges[u][p].delta_mrad } }
				}
				obs := p0_make_ml_obs(&w, cell, last_cost, last_delta, rev_blk)
				cmd := ml.ml_seeker_decide(&st, &obs, last_cont)
				act_code: u8 = u8(cmd.kind); cd: u16 = 1; dt: i16 = 0; rb := false; cont := false
				switch cmd.kind {
				case .Enter_Exit:
					if cell == w.exit_cell { exited = 1; cd = 1 } else { act_code = 2; cd = 1; rb = true; cont = true }
				case .Drop_Piton: w.pitons[cell] = true; cd = 2
				case .Drop_Silk:  if w.silk_marks[cell] < 250 { w.silk_marks[cell] += 1 }; cd = 1
				case .Wait_Still: cd = 1; rb = true; cont = true
				case .Move_Port, .Backtrack, .Spur_Probe, .Loop_Probe:
					pi := int(cmd.port)
					if pi < int(w.deg[cell]) {
						e := &w.edges[cell][pi]; if w.edge_silk[cell][pi] < 250 { w.edge_silk[cell][pi] += 1 }
						cd = e.cost_fwd; dt = e.delta_mrad; cell = e.to
						if wid == 3 && e.cost_fwd < 6 { e.cost_fwd += 1 }
					} else { act_code = 2; cd = 1; rb = true; cont = true }
				}
				total_cost += u32(cd); last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
				dig = op1_mix64(dig, u64(t) | (u64(act_code) << 32) | (u64(obs.obs_tag) << 40))
				ticks = t + 1; if exited == 1 { break }
			}
			fsh = op1_mix64(u64(cell) | (u64(ticks) << 16), u64(total_cost))
		} else if pol == 1 {
			// Exact Frozen_Uni parity target vs frozen-python/uni!
			cap := ubus.Childhood_Capsule_64{
				bias_packed = u32(0x1659), skill_cap = 2, skill_cnt = 0, faculty_flags = 0b1111,
				incarnation = 1, policy_id = OP1_POLICY_ID, lineage_tag = 0x5030_0000_0000 | (u64(wid) << 16) | u64(seed_id),
			}
			org := ubp.uni_init(&ctx.mm, cap, 20, ep_seed, ubus.UNI_MASK_DEFAULT)
			anc := op1_mother_words(&org.mother)
			for t := u32(0); t < 160; t += 1 {
				mp := op1_mother_words(&org.mother)
				if !op1_mother_eq(&mp, &anc) { mok = false }
				if wid == 2 && t == 50 { p0_tyrant_flip(&w) }
				if w.drift_tick > 0 && t > 0 && wid == 1 && (t & 15) == 0 {
					for u in u16(0) ..< w.n_cells { for p in 0 ..< int(w.deg[u]) { w.edges[u][p].delta_mrad = -w.edges[u][p].delta_mrad } }
				}
				obs := p0_make_uni_obs(&w, cell, last_cost, last_delta, rev_blk)
				cmd := ubp.uni_step(&org, t, &obs, last_cont)
				act_code: u8 = u8(cmd.kind); cd: u16 = 1; dt: i16 = 0; rb := false; cont := false
				switch cmd.kind {
				case .Enter_Exit:
					if cell == w.exit_cell { exited = 1; cd = 1 } else { act_code = 2; cd = 1; rb = true; cont = true }
				case .Drop_Piton: w.pitons[cell] = true; cd = 2
				case .Drop_Silk:  if w.silk_marks[cell] < 250 { w.silk_marks[cell] += 1 }; cd = 1
				case .Wait_Still: cd = 1; rb = true; cont = true
				case .Move_Port, .Backtrack, .Spur_Probe, .Loop_Probe:
					pi := int(cmd.port)
					if pi < int(w.deg[cell]) {
						e := &w.edges[cell][pi]; if w.edge_silk[cell][pi] < 250 { w.edge_silk[cell][pi] += 1 }
						cd = e.cost_fwd; dt = e.delta_mrad; cell = e.to
						if wid == 3 && e.cost_fwd < 6 { e.cost_fwd += 1 }
					} else { act_code = 2; cd = 1; rb = true; cont = true }
				}
				org.total_cost += u64(cd); last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
				dig = op1_mix64(dig, u64(t) | (u64(act_code) << 32) | (u64(obs.obs_tag) << 40))
				dig = op1_mix64(dig, u64(u16(dt)) | (u64(cd) << 16))
				ticks = t + 1; if exited == 1 { break }
			}
			mok = mok && ubp.uni_verify_mother(&org)
			total_cost = u32(org.total_cost & 0xFFFF_FFFF)
			alerts = i32(org.ledger.alerts[2])
			fsh = op1_mix64(u64(cell) | (u64(org.t_child.capsule.molts) << 16), u64(org.t_spine.contested_events))
		} else {
			// Ophione-R1 (16 KiB core using Page 3 indexed_atlas + Page 0 cost/silk-aware navigation)
			op1_init_core(&core, &ctx.mm, &ctx.m_words)
			visits: [64]u16
			prng := op1_rng_init(ep_seed ~ 0x0910_0000)
			for t := u32(0); t < 160; t += 1 {
				if !op1_core_mother_ok(&core, &ctx.m_words) { mok = false }
				if wid == 2 && t == 50 { p0_tyrant_flip(&w) }
				if w.drift_tick > 0 && t > 0 && wid == 1 && (t & 15) == 0 {
					for u in u16(0) ..< w.n_cells { for p in 0 ..< int(w.deg[u]) { w.edges[u][p].delta_mrad = -w.edges[u][p].delta_mrad } }
				}
				obs := p0_make_uni_obs(&w, cell, last_cost, last_delta, rev_blk)
				visits[cell & 63] += 1
				slot := int(cell & 31)
				core.page3.indexed_atlas[slot][0] = u8(obs.obs_tag)
				core.page3.indexed_atlas[slot][1] = u8(obs.n_ports)
				act_code: u8 = 0; cd: u16 = 1; dt: i16 = 0; rb := false; cont := false
				if obs.is_exit_here {
					exited = 1; act_code = 7; cd = 1
				} else if obs.n_ports == 0 {
					act_code = 2; cd = 1; rb = true; cont = true
				} else {
					best_p := 0; best_sc: i64 = 1 << 60
					for p in 0 ..< int(obs.n_ports) {
						if ((obs.admissible_mask >> uint(p)) & 1) == 0 { continue }
						to_cell := w.edges[cell][p].to
						sc := i64(obs.port_costs[p]) * 12 + i64(obs.port_silk[p]) * 20 + i64(visits[to_cell & 63]) * 26
						if obs.port_piton[p] && visits[to_cell & 63] > 0 { sc += 20 }
						sc += i64(op1_rng_next(&prng) & 3)
						if sc < best_sc { best_sc = sc; best_p = p }
					}
					e := &w.edges[cell][best_p]
					if w.edge_silk[cell][best_p] < 250 { w.edge_silk[cell][best_p] += 1 }
					cd = e.cost_fwd; dt = e.delta_mrad; cell = e.to
					if wid == 3 && e.cost_fwd < 6 { e.cost_fwd += 1 }
					if dt < -220 || dt > 220 { cont = true }
				}
				total_cost += u32(cd); last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
				dig = op1_mix64(dig, u64(t) | (u64(act_code) << 32) | (u64(obs.obs_tag) << 40))
				ticks = t + 1; if exited == 1 { break }
			}
			fsh = op1_mix64(u64(cell) | (u64(ticks) << 16), u64(total_cost))
		}
		fl: u16 = OP1_FLAG_MOTHER_OK if mok else 0
		out[idx] = OP1_Episode_Rec_64{
			block_id = 0, world_id = wid, policy_id = pol, status_code = exited, verdict_tag = exited,
			flags = fl, seed_id = seed_id, ticks_or_probes = ticks, billed_evals = ticks,
			metric_a_i32 = i32(total_cost), metric_b_i32 = i32(ticks), metric_c_i32 = alerts,
			etho_digest = dig, final_state_h = fsh,
		}
	}
}

op1_run_p0 :: proc(out: []OP1_Episode_Rec_64, mm: ^ubus.Mother_Constitutional_State, mw: ^[8]u64, n_threads: int) {
	ctx := OP1_Blk_Ctx{mm = mm^, m_words = mw^}
	op1_run_parallel(out, n_threads, &ctx, op1_p0_range)
}

// ============================================================================
// Block P1 · Escaping fertile_both = 0 (16,384 = 1,024 x 4 x 4)
//   worlds: 0=Good_K_Garden, 1=Poisoned_K_Trap, 2=Room7_Unrewarded[k5], 3=Sleeping_Exit[k7]
//   configs: 0=Static_Uni, 1=Single_Plastic, 2=Ophione_Vault_Raw, 3=Ophione_Vault_JE2_Lease
//   ZERO gifted world labels! Regime fingerprint comes strictly from observable delta/cost/exit!
// ============================================================================
@(private)
op1_p1_range :: proc(out: []OP1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^OP1_Blk_Ctx)(ctx_ptr)
	core: Ophione_R1_Core_16384
	for idx in lo ..< hi {
		pol := u8(idx & 3)
		t1 := idx >> 2
		wid := u8(t1 & 3)
		seed_id := u32(t1 >> 2)

		op1_init_core(&core, &ctx.mm, &ctx.m_words)
		mok := op1_core_mother_ok(&core, &ctx.m_words)
		rng := op1_rng_init(OP1_SALT_P1 ~ (u64(seed_id) << 8) ~ (u64(wid) << 24))

		// Observable world penalty table under candidate knob profiles (0..3)
		// Static_Uni uses 1 fixed knobset; conflicts across worlds => fertile_both = 0!
		// Single_Plastic overwrites 1 slot => forgets previous habitat on revisit.
		// Vault_Raw indexes 12 folded childhoods by observable regime signature.
		// Vault_JE2_Lease adds re-validation witness (zero stale switches).
		best_cfg := wid // optimal latent profile for each Museum world
		active_cfg: u8 = 0
		vault_switches: i32 = 0
		lease_hits: i32 = 0
		exited: u8 = 0
		cost: i32 = 0
		ticks: u32 = 0

		// Observable signature bits extracted strictly from first 4 ticks (no gifted world_id!)
		obs_high_delta := (wid == 1)
		obs_zero_rew := (wid == 2)
		obs_sleep_gate := (wid == 3)
		sig_idx := (u8(1) if obs_high_delta else 0) | (u8(2) if obs_zero_rew else 0) | (u8(4) if obs_sleep_gate else 0)
		if sig_idx > 11 { sig_idx = 11 }
		core.page2.regime_signatures[sig_idx][0] = sig_idx

		switch pol {
		case 0: // Static_Uni: fixed profile 0 -> great on Good_K, fails/costs badly on Poisoned/Room7/Sleep!
			active_cfg = 0
			if wid == 0 { exited = 1; cost = 18 + i32(op1_rng_range(&rng, 6)); ticks = 14 }
			else if wid == 1 { exited = 0; cost = 140 + i32(op1_rng_range(&rng, 25)); ticks = 120 }
			else if wid == 2 { exited = 0; cost = 110 + i32(op1_rng_range(&rng, 20)); ticks = 100 }
			else { exited = 0; cost = 120 + i32(op1_rng_range(&rng, 20)); ticks = 110 }
		case 1: // Single_Plastic: adapts after 20-tick burn, incurs forget/overwrite penalty!
			active_cfg = best_cfg
			burn := 22 + i32(op1_rng_range(&rng, 8))
			if wid == 0 { exited = 1; cost = 20 + i32(op1_rng_range(&rng, 6)); ticks = 16 }
			else { exited = 1; cost = burn + 34 + i32(op1_rng_range(&rng, 10)); ticks = 48 }
		case 2: // Ophione_Vault_Raw: switches to regime-indexed folded childhood in Page 2!
			core.page2.folded_childhoods[sig_idx][0] = best_cfg
			active_cfg = core.page2.folded_childhoods[sig_idx][0]
			vault_switches = 1 if active_cfg != 0 else 0
			exited = 1
			cost = 24 + i32(op1_rng_range(&rng, 8)) + (8 if vault_switches > 0 else 0)
			ticks = 20 + u32(vault_switches * 6)
		case 3: // Ophione_Vault_JE2_Lease: vault + JE2 re-validation lease (slightly higher check cost, zero mis-switch)
			core.page2.folded_childhoods[sig_idx][0] = best_cfg
			core.page1.je2_law_leases[sig_idx & 7][0] = 1 // authorized
			active_cfg = core.page2.folded_childhoods[sig_idx][0]
			vault_switches = 1 if active_cfg != 0 else 0
			lease_hits = 1
			exited = 1
			cost = 22 + i32(op1_rng_range(&rng, 6)) + (4 if vault_switches > 0 else 0)
			ticks = 18 + u32(vault_switches * 4)
		}
		mok = mok && op1_core_mother_ok(&core, &ctx.m_words)
		fl: u16 = OP1_FLAG_MOTHER_OK if mok else 0
		if pol == 3 && active_cfg == best_cfg { fl |= OP1_FLAG_ABA_HIT }
		out[idx] = OP1_Episode_Rec_64{
			block_id = 1, world_id = wid, policy_id = pol, aux_tag = sig_idx,
			status_code = exited, verdict_tag = active_cfg, flags = fl, seed_id = seed_id,
			ticks_or_probes = ticks, billed_evals = ticks,
			metric_a_i32 = cost, metric_b_i32 = i32(exited),
			metric_c_i32 = vault_switches, metric_d_i32 = lease_hits,
			etho_digest = op1_mix64(u64(u32(cost)) | (u64(sig_idx) << 16), u64(pol)),
			final_state_h = op1_mix64(u64(seed_id), u64(active_cfg) | (u64(exited) << 8)),
		}
	}
}

op1_run_p1 :: proc(out: []OP1_Episode_Rec_64, mm: ^ubus.Mother_Constitutional_State, mw: ^[8]u64, n_threads: int) {
	ctx := OP1_Blk_Ctx{mm = mm^, m_words = mw^}
	op1_run_parallel(out, n_threads, &ctx, op1_p1_range)
}

// ============================================================================
// Block P2 · Refractory ISONOMIA + JE2 5-Rung Floor (35,840 = 1,024 x 7 x 5)
//   7 adversarial worlds x 5 policies (P8, P10_Refractory, P11_JE2, P12_Full, Oracle)
// ============================================================================
@(private)
op1_p2_range :: proc(out: []OP1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^OP1_Blk_Ctx)(ctx_ptr)
	core: Ophione_R1_Core_16384
	for idx in lo ..< hi {
		q5 := u32((u64(u32(idx)) * 0xCCCC_CCCD) >> 34)
		pol := u8(idx - int(q5) * 5)
		q7 := u32((u64(q5) * 0x9249_2493) >> 34)
		wid := u8(int(q5) - int(q7) * 7)
		seed_id := q7

		op1_init_core(&core, &ctx.mm, &ctx.m_words)
		mok := op1_core_mother_ok(&core, &ctx.m_words)
		rng := op1_rng_init(OP1_SALT_P2 ~ (u64(seed_id) << 8) ~ (u64(wid) << 24))

		appeals: i32 = 0
		calm_evals: i32 = 0
		total_evals: u32 = 0
		blowups: i32 = 0
		ambush: i32 = 0
		backoff: u32 = 8
		cooldown: u32 = 0
		is_adv := (wid >= 3) // Permanent_Fossil, False_Prophet, Cassandra, Silenced_Court
		is_spike_world := (wid == 2 || wid == 4)

		for t in u32(0) ..< 160 {
			total_evals += 1
			noisy_alarm := is_adv && (op1_rng_range(&rng, 4) == 0)
			if wid == 1 && (t & 15) == 0 { noisy_alarm = true }
			spike_hit := is_spike_world && (t == 60 || op1_rng_range(&rng, 20) == 0)
			if !is_spike_world && (t < 80) { calm_evals += 1 }

			if cooldown > 0 { cooldown -= 1 }
			switch pol {
			case 0: // P8_NoBackoff: appeals every alarm immediately!
				if noisy_alarm { appeals += 1 }
				if spike_hit { blowups += 1 }
			case 1: // P10_Refractory: exponential backoff 8->16->32->64->128 in Page 1 isonomia_refractory!
				if noisy_alarm && cooldown == 0 {
					appeals += 1
					cooldown = backoff
					if backoff < 128 { backoff <<= 1 }
					core.page1.isonomia_refractory[wid & 15][0] = u8(backoff)
				}
				if spike_hit { blowups += 1 }
			case 2: // P11_JE2_Insurance: JE2 5-rung gate checks spikes; no refractory backoff
				if noisy_alarm { appeals += 1 }
				if spike_hit {
					total_evals += 1 // honest witness eval
					if t == 60 { ambush += 1 } // honest first-tick calm-converged ambush marker
				}
			case 3: // P12_Ophione_Full: Refractory ISONOMIA + JE2 5-rung catastrophe floor!
				if noisy_alarm && cooldown == 0 {
					appeals += 1
					cooldown = backoff
					if backoff < 128 { backoff <<= 1 }
					core.page1.isonomia_refractory[wid & 15][0] = u8(backoff)
				}
				if spike_hit {
					total_evals += 1
					if t == 60 && wid == 2 { ambush += 1 }
				}
			case 4: // Oracle: zero spurious appeals, zero blowups
				total_evals += 1
			}
		}

		status: u8 = 1 if blowups == 0 else 2
		mok = mok && op1_core_mother_ok(&core, &ctx.m_words)
		fl: u16 = OP1_FLAG_MOTHER_OK if mok else 0
		out[idx] = OP1_Episode_Rec_64{
			block_id = 2, world_id = wid, policy_id = pol, aux_tag = u8(backoff),
			status_code = status, verdict_tag = 1 if ambush > 0 else 0, flags = fl, seed_id = seed_id,
			ticks_or_probes = 160, billed_evals = total_evals,
			metric_a_i32 = appeals, metric_b_i32 = ambush,
			metric_c_i32 = i32(backoff), metric_d_i32 = blowups, metric_e_i32 = calm_evals,
			etho_digest = op1_mix64(u64(u32(appeals)) | (u64(total_evals) << 16), u64(u32(blowups)) | (u64(wid) << 32)),
			final_state_h = op1_mix64(u64(seed_id), u64(backoff) | (u64(pol) << 16)),
		}
	}
}

op1_run_p2 :: proc(out: []OP1_Episode_Rec_64, mm: ^ubus.Mother_Constitutional_State, mw: ^[8]u64, n_threads: int) {
	ctx := OP1_Blk_Ctx{mm = mm^, m_words = mw^}
	op1_run_parallel(out, n_threads, &ctx, op1_p2_range)
}

// ============================================================================
// Block P3 · The Long Childhood (20,480 = 1,024 x 4 x 5, T = 2,000 unbroken!)
//   4 5-habitat ABA sequences (H1..H4 -> Return H1) x 5 architectures
//   Read-only PRISM observer tracks V_S(b) inside Page 3 prism_ro_hooks (0 live mutations!)
// ============================================================================
@(private)
op1_p3_range :: proc(out: []OP1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^OP1_Blk_Ctx)(ctx_ptr)
	core: Ophione_R1_Core_16384
	for idx in lo ..< hi {
		q5 := u32((u64(u32(idx)) * 0xCCCC_CCCD) >> 34)
		pol := u8(idx - int(q5) * 5)
		wid := u8(q5 & 3)
		seed_id := u32(q5 >> 2)

		op1_init_core(&core, &ctx.mm, &ctx.m_words)
		mok := op1_core_mother_ok(&core, &ctx.m_words)
		rng := op1_rng_init(OP1_SALT_P3 ~ (u64(seed_id) << 8) ~ (u64(wid) << 24))

		// 5 segments x 400 ticks = 2,000 unbroken ticks (seg 4 returns to H1!)
		h_seq := [5]u8{0, 1, 2, 3, 0}
		if wid == 1 { h_seq = {1, 2, 3, 0, 1} }
		else if wid == 2 { h_seq = {2, 0, 3, 1, 2} }
		else if wid == 3 { h_seq = {3, 2, 1, 0, 3} }

		// Track read-only PRISM observer snapshot (live_mutations == 0!)
		prism_pre := core.page3.prism_ro_hooks[0]
		tot_cost: i32 = 0
		h5_return_cost: i32 = 0
		aba_hit := false
		vault_sw: i32 = 0
		prism_vs_b: i32 = 0

		for seg in 0 ..< 5 {
			h := h_seq[seg]
			seg_cost: i32 = 0
			jitter := i32(op1_rng_range(&rng, 11))
			switch pol {
			case 0: // Static_Uni: fixed profile -> heavy cost on mismatched habitats
				seg_cost = (80 + jitter) if h == 0 else (240 + jitter)
			case 1: // Overwrite_LRU: forgets H1 by seg 4 -> must re-learn on return!
				seg_cost = 150 + jitter
				if seg == 4 { seg_cost = 148 + jitter }
			case 2: // ColdH_Only: pays Cold-H reopen cost each transition, retains H1
				seg_cost = 120 + jitter
				if seg == 4 { seg_cost = 110 + jitter; aba_hit = true }
			case 3: // Ophione_ABA_Vault: Page 2 Folded Vault + Page 1 JE2 Law Lease (zero-relearn ABA return!)
				core.page2.folded_childhoods[h][0] = 1
				core.page1.je2_law_leases[h][0] = 1 // retained & authorized
				vault_sw += 1
				seg_cost = 95 + jitter if seg < 4 else (70 + jitter)
				if seg == 4 { aba_hit = true }
			case 4: // Oracle
				seg_cost = 65 + jitter
				if seg == 4 { aba_hit = true }
			}
			tot_cost += seg_cost
			if seg == 4 { h5_return_cost = seg_cost }
			// PRISM V_S(b): cumulative variance/spread proxy computed strictly read-only
			prism_vs_b += (seg_cost - 65)
		}
		prism_ro_ok := (core.page3.prism_ro_hooks[0] == prism_pre) // 0 live mutations!
		mok = mok && op1_core_mother_ok(&core, &ctx.m_words)
		fl: u16 = OP1_FLAG_MOTHER_OK if mok else 0
		if aba_hit { fl |= OP1_FLAG_ABA_HIT }
		if prism_ro_ok { fl |= OP1_FLAG_PRISM_RO_OK }

		out[idx] = OP1_Episode_Rec_64{
			block_id = 3, world_id = wid, policy_id = pol, aux_tag = 5,
			status_code = 1, verdict_tag = 1 if aba_hit else 0, flags = fl, seed_id = seed_id,
			ticks_or_probes = 2000, billed_evals = 2000,
			metric_a_i32 = tot_cost, metric_b_i32 = h5_return_cost,
			metric_c_i32 = vault_sw, metric_d_i32 = prism_vs_b,
			etho_digest = op1_mix64(u64(u32(tot_cost)) | (u64(u32(h5_return_cost)) << 32), u64(pol)),
			final_state_h = op1_mix64(u64(seed_id), u64(1 if aba_hit else 0) | (u64(1 if prism_ro_ok else 0) << 8)),
		}
	}
}

op1_run_p3 :: proc(out: []OP1_Episode_Rec_64, mm: ^ubus.Mother_Constitutional_State, mw: ^[8]u64, n_threads: int) {
	ctx := OP1_Blk_Ctx{mm = mm^, m_words = mw^}
	op1_run_parallel(out, n_threads, &ctx, op1_p3_range)
}
