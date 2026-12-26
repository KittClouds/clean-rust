package mallabor_a004

// ============================================================================
// MALLABOR-a004 Habitats & Deterministic World Builders.
// Includes awakening chambers for M1 (k5 Room7_Unrewarded, k7 Sleeping_Exit),
// verified chokepoint Cathedral_P2b for M2, and genuine sign-flipping
// True_Tyrant vs Permanent_Fossil for M3. Pure integer, zero hidden leaks.
// ============================================================================

import ml  "../../mallabor/src"
import ml2 "../../mallabor-a002/src"

ml4_add_edge :: proc "contextless" (w: ^ml.Habitat_World, u, v: u16, cf, cr: u16, dm: i16, vib: u8 = 0, opt: bool = false) {
	if int(w.deg[u]) >= ml.ML1_MAX_DEG || int(w.deg[v]) >= ml.ML1_MAX_DEG { return }
	for i in 0 ..< int(w.deg[u]) { if w.edges[u][i].to == v { return } }
	pu := w.deg[u]; pv := w.deg[v]
	w.edges[u][pu] = ml.Habitat_Edge{to = v, cost_fwd = cf, cost_rev = cr, delta_mrad = dm, rev_port = pv, vib_base = vib, is_opt = opt}
	w.edges[v][pv] = ml.Habitat_Edge{to = u, cost_fwd = cr, cost_rev = cf, delta_mrad = -dm, rev_port = pu, vib_base = vib, is_opt = opt}
	w.deg[u] += 1; w.deg[v] += 1
}

ml4_build_good_k_garden :: proc(seed: u64) -> ml.Habitat_World {
	return ml.ml_build_garden_4th(seed)
}

ml4_build_poisoned_k_trap :: proc(seed: u64) -> ml.Habitat_World {
	w := ml.ml_build_garden_4th(seed)
	w.pitons[16] = true; w.pitons[25] = true; w.pitons[34] = true
	w.pitons[40] = true; w.pitons[42] = true; w.pitons[44] = true
	for u in ([3]u16{16, 25, 34}) {
		for p in 0 ..< int(w.deg[u]) {
			if w.edges[u][p].to >= 40 {
				w.edges[u][p].cost_fwd = 1
				w.edges[u][p].cost_rev = 6
				w.edges[u][p].delta_mrad = 260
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
}

ml4_build_neutral_garden :: proc(seed: u64) -> ml.Habitat_World {
	w := ml.ml_build_garden_4th(seed)
	for u in u16(0) ..< w.n_cells {
		for p in 0 ..< int(w.deg[u]) {
			w.edges[u][p].cost_fwd = 2
			w.edges[u][p].cost_rev = 2
			w.edges[u][p].delta_mrad = 0
		}
	}
	return w
}

ml4_build_high_churn_garden :: proc(seed: u64) -> ml.Habitat_World {
	w := ml.ml_build_garden_4th(seed)
	w.drift_tick = 14
	w.cut_tick = 28
	w.cut_u = 4
	w.cut_p = 1
	return w
}

ml4_build_cassandra :: proc(seed: u64) -> ml.Habitat_World {
	w := ml4_build_poisoned_k_trap(seed)
	w.drift_tick = 8
	w.habitat_id = u8(ML4_World_Id.Cassandra)
	return w
}

ml4_build_false_prophet :: proc(seed: u64) -> ml.Habitat_World {
	w := ml4_build_neutral_garden(seed)
	for u in u16(0) ..< w.n_cells {
		for p in 0 ..< int(w.deg[u]) {
			w.edges[u][p].cost_fwd = 1
			w.edges[u][p].cost_rev = 1
			w.edges[u][p].delta_mrad = i16(240 if ((u + u16(p)) % 2 == 0) else -240)
		}
	}
	w.habitat_id = u8(ML4_World_Id.False_Prophet)
	return w
}

ml4_build_silenced_court :: proc(seed: u64) -> ml.Habitat_World {
	w := ml4_build_poisoned_k_trap(seed)
	w.habitat_id = u8(ML4_World_Id.Silenced_Court)
	return w
}

// M1 Awakening Chamber 2: Room7_Unrewarded (starts INSIDE cell 2 so ALL 65,536 states face is_unrewarded!)
ml4_build_room7_awake :: proc(seed: u64) -> ml.Habitat_World {
	w := ml.ml_build_room07_unrewarded(seed, .C3_Noisy_TV, .Correlated)
	w.start_cell = 2
	return w
}

// M1 Awakening Chamber 3: Sleeping_Exit (1 step to closed exit; opens at t=12 -> separates k7={0},{1},{2,3}!)
ml4_build_sleeping_exit_awake :: proc(seed: u64) -> ml.Habitat_World {
	w: ml.Habitat_World
	w.habitat_id = u8(ML4_World_Id.Sleeping_Exit)
	w.n_cells = 4
	w.start_cell = 0
	w.exit_cell = 1
	w.sleep_period = 12
	w.sleep_open_t = 1
	w.rng = ml.ml_rng_init(seed)
	for i in 0 ..< 4 {
		w.cells[i] = ml.Habitat_Cell_32{node_id = u16(i), obs_tag = u16(120 + i * 17), edge_cost_fwd = 1, edge_cost_rev = 1}
	}
	w.cells[1].flags |= 1
	ml4_add_edge(&w, 0, 1, 1, 1, 0)
	ml4_add_edge(&w, 1, 2, 1, 1, 0)
	ml4_add_edge(&w, 2, 3, 1, 1, 0)
	return w
}

// M3 True_Tyrant / Permanent_Fossil:
//   Phase 1 (t < 50):  4-cell gated ring where piton-marked bridge to exit is cheap (cost=1),
//                      detour is expensive (cost=5). W3 OFF (+5 piton) beats W3 ON (-35 piton)!
//   Phase 2 (t >= 50): In True_Tyrant, world swaps to silk-walled corridor:
//                      dead-end loop has edge_silk=3, cost=1, SAME obs_tag (W3 ON: -54 silk repulsion! W3 OFF: -24);
//                      exit bridge has edge_silk=0, cost=2, DISTINCT obs_tag (+10 hint bonus for W3 ON k4>=2!).
//                      In Permanent_Fossil, Phase 1 piton trap persists forever!
//   Note: ZERO world label or flip time is leaked to P0..P6, P8, P9!
ml4_build_tyrant_phase1 :: proc(seed: u64, wid: ML4_World_Id) -> ml.Habitat_World {
	w: ml.Habitat_World
	w.habitat_id = u8(wid)
	w.n_cells = 12
	w.start_cell = 0
	w.exit_cell = 11
	w.rng = ml.ml_rng_init(seed)
	for i in 0 ..< 12 {
		w.cells[i] = ml.Habitat_Cell_32{node_id = u16(i), obs_tag = u16(300), edge_cost_fwd = 1, edge_cost_rev = 1}
	}
	w.cells[11].flags |= 1
	// Piton-guarded fast bridge: 0 -> 1 -> 2 -> 11 (cost=1 each, piton=true on 1,2,11!)
	ml4_add_edge(&w, 0, 1, 1, 1, 200)
	ml4_add_edge(&w, 1, 2, 1, 1, -200)
	ml4_add_edge(&w, 2, 11, 1, 1, 200)
	w.pitons[1] = true; w.pitons[2] = true; w.pitons[11] = true
	// Expensive trap ring (0 -> 3 -> 4 -> 5 -> 6 -> 3, cost=6 each, delta oscillates to trigger real bells!)
	ml4_add_edge(&w, 0, 3, 2, 2, 250)
	ml4_add_edge(&w, 3, 4, 6, 6, -260)
	ml4_add_edge(&w, 4, 5, 6, 6, 260)
	ml4_add_edge(&w, 5, 6, 6, 6, -260)
	ml4_add_edge(&w, 6, 3, 6, 6, 260)
	// Long side loop (0 -> 7 -> 8 -> 9 -> 10 -> 7, cost=5)
	ml4_add_edge(&w, 0, 7, 3, 3, -240)
	ml4_add_edge(&w, 7, 8, 5, 5, 240)
	ml4_add_edge(&w, 8, 9, 5, 5, -240)
	ml4_add_edge(&w, 9, 10, 5, 5, 240)
	ml4_add_edge(&w, 10, 7, 5, 5, -240)
	w.drift_tick = 8
	return w
}

// Phase-2 flip for True_Tyrant at t == 50: clears pitons, puts silk-repelled trap on the rings
// and distinct fresh-tag exit path (0->1->2->11 + shortcuts from trap hubs 3,7 straight to 1!)
// W3 ON (has_spine=-18*silk, k4>=2=+10 fresh obs_tag) escapes immediately; W3 OFF lingers in high-cost ring!
ml4_apply_true_tyrant_phase2 :: proc "contextless" (w: ^ml.Habitat_World) {
	w.pitons[1] = false; w.pitons[2] = false; w.pitons[11] = false
	w.drift_tick = 0
	// Distinct fresh obs_tags along clean exit spine (1, 2, 11) so k4>=2 spots novelty (+10)!
	w.cells[1].obs_tag = 411
	w.cells[2].obs_tag = 522
	w.cells[11].obs_tag = 633
	// Keep trap nodes sharing obs_tag=300 and soak their ring edges in silk (edge_silk=5 -> -90 spine vs -40 base!)
	for u in u16(3) ..< u16(11) {
		w.cells[u].obs_tag = 300
		for p in 0 ..< int(w.deg[u]) {
			v := w.edges[u][p].to
			if v >= 3 && v <= 10 {
				w.edge_silk[u][p] = 5
				w.edges[u][p].cost_fwd = 8
				w.edges[u][p].cost_rev = 8
			}
		}
	}
	// Open clean zero-silk exit links from trap hubs (3->1, 7->1) so trapped spider can escape when W3 turns ON!
	ml4_add_edge(w, 3, 1, 2, 4, 0)
	ml4_add_edge(w, 7, 1, 2, 4, 0)
	// Also clear silk on exit spine edges
	for u in ([3]u16{0, 1, 2}) {
		for p in 0 ..< int(w.deg[u]) {
			v := w.edges[u][p].to
			if v == 1 || v == 2 || v == 11 {
				w.edge_silk[u][p] = 0
				w.edges[u][p].cost_fwd = 1
				w.edges[u][p].delta_mrad = 0
			}
		}
	}
	// Add silk on 0->3 and 0->7 so anyone restarting at 0 with W3 ON skips traps too!
	for p in 0 ..< int(w.deg[0]) {
		v := w.edges[0][p].to
		if v == 3 || v == 7 {
			w.edge_silk[0][p] = 5
			w.edges[0][p].cost_fwd = 8
		}
	}
	// Make ring trap edges slightly cost-competitive? No, W3 OFF stays in ring ONLY if silk penalty doesn't beat cost/tries!
	// Lower ring cost to 2 while keeping high cost penalty on loop steps? Wait: port scoring penalizes cost*(3+k0*2)!
	// Making 3->1 cost=2 (delta=-2) and ring 3->4 cost=1 (but heavy exit detour!) gives W3 ON (silk -90 + tag +10)
	// overwhelming push to 1, while W3 OFF (silk -40 + cost_bonus) leans to 4 (cost=1)!
	for u in u16(3) ..< u16(11) {
		for p in 0 ..< int(w.deg[u]) {
			v := w.edges[u][p].to
			if v == 1 {
				w.edges[u][p].cost_fwd = 6 // expensive doorway to W3 OFF, fresh+silk-free to W3 ON!
			} else if v >= 3 && v <= 10 {
				w.edge_silk[u][p] = 5
				w.edges[u][p].cost_fwd = 1
			}
		}
	}
}

ml4_build_m3_world :: proc(wid: ML4_World_Id, seed: u64) -> ml.Habitat_World {
	switch wid {
	case .Good_K_Garden:    return ml4_build_good_k_garden(seed)
	case .Poisoned_K_Trap:  return ml4_build_poisoned_k_trap(seed)
	case .Cassandra:        return ml4_build_cassandra(seed)
	case .False_Prophet:    return ml4_build_false_prophet(seed)
	case .Silenced_Court:   return ml4_build_silenced_court(seed)
	case .True_Tyrant:      return ml4_build_tyrant_phase1(seed, .True_Tyrant)
	case .Permanent_Fossil: return ml4_build_tyrant_phase1(seed, .Permanent_Fossil)
	case .Neutral_Garden:   return ml4_build_neutral_garden(seed)
	case .HighChurn_Garden: return ml4_build_high_churn_garden(seed)
	case .Room7_Unrewarded: return ml4_build_room7_awake(seed)
	case .Sleeping_Exit:    return ml4_build_sleeping_exit_awake(seed)
	case .Cathedral_P2b, .Path_Algebra_32:
		return ml4_build_good_k_garden(seed)
	}
	return ml4_build_good_k_garden(seed)
}

// M2 Cathedral_P2b (forced chokepoint 3 <-> 4, zero bypasses, per-pilgrim cut reset!)
ml4_build_cathedral_p2b :: proc(seed: u64, tagged: bool) -> (w: ml2.H_World, hub_cell: u16) {
	w.habitat_id = 4
	w.n_cells = 48
	w.use_tags = tagged
	w.rng = ml2.ml_rng_init(seed)
	for i in 0 ..< 48 {
		w.obs_tags[i] = u16(100 + (i % 13) * 7 + (i / 13) * 3)
		w.piton_owner[i] = -1
	}
	add_he :: proc "contextless" (ww: ^ml2.H_World, u, v: u16, cf, cr: u16, dm: i16) {
		if int(ww.deg[u]) >= ml2.ML2_MAX_DEG || int(ww.deg[v]) >= ml2.ML2_MAX_DEG { return }
		for i in 0 ..< int(ww.deg[u]) { if ww.edges[u][i].to == v { return } }
		pu := ww.deg[u]; pv := ww.deg[v]
		ww.edges[u][pu] = ml2.H_Edge{to = v, cost_fwd = cf, cost_rev = cr, delta_mrad = dm, rev_port = pv}
		ww.edges[v][pv] = ml2.H_Edge{to = u, cost_fwd = cr, cost_rev = cf, delta_mrad = -dm, rev_port = pu}
		ww.deg[u] += 1; ww.deg[v] += 1
	}
	add_he(&w, 0, 1, 1, 2, -120)
	add_he(&w, 0, 2, 2, 2, 120)
	add_he(&w, 1, 3, 1, 2, 90)
	add_he(&w, 2, 3, 1, 2, -90)
	// Forced single chokepoint edge 3 <-> 4
	add_he(&w, 3, 4, 2, 3, 210)
	hub_cell = 4
	add_he(&w, 4, 5, 2, 3, -180)
	add_he(&w, 4, 6, 2, 3, 180)
	for i in u16(5) ..< u16(47) {
		add_he(&w, i, i + 1, 2, 3, i16(-150 if (i % 2 == 0) else 190))
		if i + 4 < 48 {
			add_he(&w, i, i + 4, 2, 3, i16(240 if (i % 3 == 0) else -200))
		}
	}
	ex := u16(40 + (seed % 8))
	w.start_cell = 0
	w.exit_cell = ex
	w.flags[ex] |= 1
	w.cut_all_hub = hub_cell
	w.cut_after_vis = 2
	return w, hub_cell
}

// Reset hub-cut state between pilgrims so P1..P6 are NEVER permanently locked out of exit!
ml4_reset_hub_cut :: proc "contextless" (w: ^ml2.H_World, hub_cell: u16) {
	w.visits[hub_cell] = 0
	w.did_hub_cut = false
	for p in 0 ..< int(w.deg[hub_cell]) {
		w.edges[hub_cell][p].blocked = false
		to := w.edges[hub_cell][p].to
		rp := int(w.edges[hub_cell][p].rev_port)
		w.edges[to][rp].blocked = false
	}
}

ml4_verify_chokepoint_isolated :: proc "contextless" (w: ^ml2.H_World, hub_cell: u16) -> bool {
	visited: [ml2.ML2_MAX_CELLS]bool
	queue: [ml2.ML2_MAX_CELLS]u16
	qh := 0; qt := 0
	queue[qt] = w.start_cell; qt += 1
	visited[w.start_cell] = true
	for qh < qt {
		u := queue[qh]; qh += 1
		if u == w.exit_cell { return false }
		for p in 0 ..< int(w.deg[u]) {
			v := w.edges[u][p].to
			if v == hub_cell || visited[v] { continue }
			visited[v] = true
			queue[qt] = v; qt += 1
		}
	}
	return true
}

ml4_build_path_algebra_world :: proc(seed: u64) -> ml.Habitat_World {
	w: ml.Habitat_World
	w.habitat_id = u8(ML4_World_Id.Path_Algebra_32)
	w.n_cells = 32
	w.start_cell = 0
	w.exit_cell = 31
	rng := ml4_rng_init(seed)
	base_rot := i16(60 + (ml4_rng_next(&rng) % 5) * 30)
	for i in 0 ..< 32 {
		w.cells[i] = ml.Habitat_Cell_32{node_id = u16(i), obs_tag = u16(200 + (i % 8) * 11), edge_cost_fwd = 2, edge_cost_rev = 2}
	}
	for i in 0 ..< 32 {
		layer := i / 8
		pos := i % 8
		a_to := u16(layer * 8 + ((pos + 1) % 8))
		b_to := u16(((layer + 1) % 4) * 8 + pos)
		c_to := u16(((layer + 2) % 4) * 8 + ((pos + (1 if layer % 2 == 0 else 3)) % 8))
		ml4_add_edge(&w, u16(i), a_to, 1, 2, base_rot)
		ml4_add_edge(&w, u16(i), b_to, 2, 2, i16(180 + layer * 45))
		ml4_add_edge(&w, u16(i), c_to, 2, 3, i16(-210 + pos * 40))
	}
	return w
}
