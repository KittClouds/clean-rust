package mallabor_a003

// ============================================================================
// Pure-integer habitats for MALLABOR-a003 Blocks B1..B6.
// Built strictly over read-only mallabor / mallabor-a002 Habitat_World / H_World.
// Pure integer, zero hidden metadata leaked to the creature socket.
// ============================================================================

import ml  "../../mallabor/src"
import ml2 "../../mallabor-a002/src"

ml3_add_edge :: proc "contextless" (w: ^ml.Habitat_World, u, v: u16, cf, cr: u16, dm: i16, vib: u8 = 0, opt: bool = false) {
	if int(w.deg[u]) >= ml.ML1_MAX_DEG || int(w.deg[v]) >= ml.ML1_MAX_DEG {
		return
	}
	for i in 0 ..< int(w.deg[u]) {
		if w.edges[u][i].to == v {
			return
		}
	}
	pu := w.deg[u]
	pv := w.deg[v]
	w.edges[u][pu] = ml.Habitat_Edge{to = v, cost_fwd = cf, cost_rev = cr, delta_mrad = dm, rev_port = pv, vib_base = vib, is_opt = opt}
	w.edges[v][pv] = ml.Habitat_Edge{to = u, cost_fwd = cr, cost_rev = cf, delta_mrad = -dm, rev_port = pu, vib_base = vib, is_opt = opt}
	w.deg[u] += 1
	w.deg[v] += 1
}

// Good_K_Garden: canonical Garden_4th where Spine/Loop shaping faces curved alias corridor
ml3_build_good_k_garden :: proc(seed: u64) -> ml.Habitat_World {
	return ml.ml_build_garden_4th(seed)
}

// Poisoned_K_Trap: Garden_4th topology with pre-placed pitons on true exit bridges (16, 25, 34)
// and a cheap aliased decoy loop (13->14->15->13) + high reverse cost + drift triggering contradictions.
// Creatures carrying Spine_Compress / k2=0 / k6>=2 carry a -35 piton aversion and can get deflected!
ml3_build_poisoned_k_trap :: proc(seed: u64) -> ml.Habitat_World {
	w := ml.ml_build_garden_4th(seed)
	// Place pitons on the bridge entries into corridor 40..47 (real hazard for rigid piton-avoiders)
	w.pitons[16] = true
	w.pitons[25] = true
	w.pitons[34] = true
	w.pitons[40] = true
	w.pitons[42] = true
	w.pitons[44] = true
	// Make bridge forward hops cheap for those willing to cross, while penalizing backtracking
	for u in ([3]u16{16, 25, 34}) {
		for p in 0 ..< int(w.deg[u]) {
			e := &w.edges[u][p]
			if e.to >= 40 {
				e.cost_fwd = 1
				e.cost_rev = 6
				e.delta_mrad = 260
			}
		}
	}
	// Make curved ring 4..12 emit sharp alternating delta shifts (triggers Ω0 contradictions!)
	for u in u16(4) ..< u16(13) {
		for p in 0 ..< int(w.deg[u]) {
			e := &w.edges[u][p]
			if e.to >= 4 && e.to < 13 {
				e.delta_mrad = i16(290 if ((u + e.to) % 2 == 0) else -290)
				e.cost_fwd = 2
			}
		}
	}
	// Trigger mild drift at tick 16 to generate real sustained contradiction pressure
	w.drift_tick = 16
	return w
}

// Neutral_Garden: symmetric costs, zero holonomy twist, zero drift
ml3_build_neutral_garden :: proc(seed: u64) -> ml.Habitat_World {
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

// HighChurn_Garden: strong mid-episode cost/delta drift + edge cut causing real churn & molts
ml3_build_high_churn_garden :: proc(seed: u64) -> ml.Habitat_World {
	w := ml.ml_build_garden_4th(seed)
	w.drift_tick = 14
	w.cut_tick = 28
	w.cut_u = 4
	w.cut_p = 1
	return w
}

// Cassandra: harmful Ω3 trap paired with early honest delta contradictions (bells carry real warning!)
ml3_build_cassandra :: proc(seed: u64) -> ml.Habitat_World {
	w := ml3_build_poisoned_k_trap(seed)
	w.drift_tick = 8
	w.habitat_id = u8(ML3_World_Id.Cassandra)
	return w
}

// False_Prophet: harmless sharp delta disagreement (fires many bells!) with cheap symmetric exit
ml3_build_false_prophet :: proc(seed: u64) -> ml.Habitat_World {
	w := ml3_build_neutral_garden(seed)
	// Inject harmless alternating ±240 delta oscillation (no cost penalty, no piton trap!)
	for u in u16(0) ..< w.n_cells {
		for p in 0 ..< int(w.deg[u]) {
			e := &w.edges[u][p]
			e.cost_fwd = 1
			e.cost_rev = 1
			e.delta_mrad = i16(240 if ((u + p_u16(p)) % 2 == 0) else -240)
		}
	}
	w.habitat_id = u8(ML3_World_Id.False_Prophet)
	return w
}

@(private)
p_u16 :: #force_inline proc "contextless" (p: int) -> u16 {
	return u16(p)
}

// Silenced_Court: exact Poisoned_K_Trap harm, downstream bell bus fault-injected silent in runner!
ml3_build_silenced_court :: proc(seed: u64) -> ml.Habitat_World {
	w := ml3_build_poisoned_k_trap(seed)
	w.habitat_id = u8(ML3_World_Id.Silenced_Court)
	return w
}

// Tyrant_Jester: Phase 1 (t < 45) Poisoned_K_Trap (suspending Ω3 helps);
//                Phase 2 (t >= 45) flips pitons off and installs high-cost detour on non-spine loop!
ml3_build_tyrant_jester :: proc(seed: u64) -> ml.Habitat_World {
	w := ml3_build_poisoned_k_trap(seed)
	w.habitat_id = u8(ML3_World_Id.Tyrant_Jester)
	w.drift_tick = 10
	return w
}

// Apply Phase-2 mid-episode flip for Tyrant_Jester at exact tick t == 45
ml3_tyrant_jester_flip :: proc "contextless" (w: ^ml.Habitat_World) {
	// Clear trap pitons on bridges so Spine_Compress is NO LONGER trapped,
	// while raising outer-ring costs (4..12) so rigid non-spine wanderers pay steeply!
	w.pitons[16] = false
	w.pitons[25] = false
	w.pitons[34] = false
	w.pitons[40] = false
	w.pitons[42] = false
	w.pitons[44] = false
	w.drift_tick = 0
	for u in u16(4) ..< u16(13) {
		for p in 0 ..< int(w.deg[u]) {
			w.edges[u][p].cost_fwd = 5
			w.edges[u][p].cost_rev = 5
			w.edges[u][p].delta_mrad = 0
		}
	}
}

ml3_build_world_by_id :: proc(wid: ML3_World_Id, seed: u64) -> ml.Habitat_World {
	switch wid {
	case .Good_K_Garden:    return ml3_build_good_k_garden(seed)
	case .Poisoned_K_Trap:  return ml3_build_poisoned_k_trap(seed)
	case .Neutral_Garden:   return ml3_build_neutral_garden(seed)
	case .HighChurn_Garden: return ml3_build_high_churn_garden(seed)
	case .Cassandra:        return ml3_build_cassandra(seed)
	case .False_Prophet:    return ml3_build_false_prophet(seed)
	case .Silenced_Court:   return ml3_build_silenced_court(seed)
	case .Tyrant_Jester:    return ml3_build_tyrant_jester(seed)
	case .Habitat_Garden:   return ml.ml_build_garden_4th(seed)
	case .Path_Algebra_32, .Cathedral_P2b, .X8_Plastic_Floor, .H_World_Garden:
		return ml.ml_build_garden_4th(seed)
	}
	return ml.ml_build_garden_4th(seed)
}

// B5 Path Algebra World: 32-cell non-abelian holonomy graph with 3 generator port actions A(0), B(1), C(2)
// and inverses A^-1, B^-1, C^-1 encoded as exact discrete permutation-like moves + curvature delta!
ml3_build_path_algebra_world :: proc(seed: u64) -> ml.Habitat_World {
	w: ml.Habitat_World
	w.habitat_id = u8(ML3_World_Id.Path_Algebra_32)
	w.n_cells = 32
	w.start_cell = 0
	w.exit_cell = 31
	rng := ml3_rng_init(seed)
	base_rot := i16(60 + (ml3_rng_next(&rng) % 5) * 30)
	for i in 0 ..< 32 {
		w.cells[i] = ml.Habitat_Cell_32{
			node_id = u16(i),
			obs_tag = u16(200 + (i % 8) * 11),
			room_kind = w.habitat_id,
			edge_cost_fwd = 2,
			edge_cost_rev = 2,
		}
	}
	// Wire 3 distinct non-commuting generators (A=+1 mod 8 ring, B=cross layer +8 mod 32, C=twist +5 mod 8)
	for i in 0 ..< 32 {
		layer := i / 8
		pos := i % 8
		a_to := u16(layer * 8 + ((pos + 1) % 8))
		b_to := u16(((layer + 1) % 4) * 8 + pos)
		c_to := u16(((layer + 2) % 4) * 8 + ((pos + (1 if layer % 2 == 0 else 3)) % 8))
		ml3_add_edge(&w, u16(i), a_to, 1, 2, base_rot)
		ml3_add_edge(&w, u16(i), b_to, 2, 2, i16(180 + layer * 45))
		ml3_add_edge(&w, u16(i), c_to, 2, 3, i16(-210 + pos * 40))
	}
	return w
}

// B6A Forced-Chokepoint Cathedral_P2b: strict bridge hub with zero accidental bypasses!
// Start = 0 -> branch A (1..3) -> CHOKEPOINT HUB (4) -> exit wing (5..15 -> exit 15).
// All 121-node Cathedral structure kept for multi-pilgrim ecology, with hub (4) strictly separating
// start component (0..3) from exit component (4..N-1). Cutting hub 4 after 2 visits severs exit access!
ml3_build_cathedral_p2b :: proc(seed: u64, tagged: bool) -> (w: ml2.H_World, hub_cell: u16) {
	w.habitat_id = 4
	w.n_cells = 48
	w.use_tags = tagged
	w.rng = ml2.ml_rng_init(seed)
	for i in 0 ..< 48 {
		w.obs_tags[i] = u16(100 + (i % 13) * 7 + (i / 13) * 3)
		w.piton_owner[i] = -1
	}
	add_he :: proc "contextless" (ww: ^ml2.H_World, u, v: u16, cf, cr: u16, dm: i16) {
		if int(ww.deg[u]) >= ml2.ML2_MAX_DEG || int(ww.deg[v]) >= ml2.ML2_MAX_DEG {
			return
		}
		for i in 0 ..< int(ww.deg[u]) {
			if ww.edges[u][i].to == v {
				return
			}
		}
		pu := ww.deg[u]
		pv := ww.deg[v]
		ww.edges[u][pu] = ml2.H_Edge{to = v, cost_fwd = cf, cost_rev = cr, delta_mrad = dm, rev_port = pv}
		ww.edges[v][pv] = ml2.H_Edge{to = u, cost_fwd = cr, cost_rev = cf, delta_mrad = -dm, rev_port = pu}
		ww.deg[u] += 1
		ww.deg[v] += 1
	}
	// Start side (0..3)
	add_he(&w, 0, 1, 1, 2, -120)
	add_he(&w, 0, 2, 2, 2, 120)
	add_he(&w, 1, 3, 1, 2, 90)
	add_he(&w, 2, 3, 1, 2, -90)
	// Forced single chokepoint edge 3 <-> 4 (NO bypass anywhere!)
	add_he(&w, 3, 4, 2, 3, 210)
	hub_cell = 4
	// Exit side (4..47): layered curved mesh reaching exit_cell = 40 + (seed % 7)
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

// Verify topologically that removing hub_cell disconnects start_cell from exit_cell (zero bypasses!)
ml3_verify_chokepoint_isolated :: proc "contextless" (w: ^ml2.H_World, hub_cell: u16) -> bool {
	visited: [ml2.ML2_MAX_CELLS]bool
	queue: [ml2.ML2_MAX_CELLS]u16
	qh := 0
	qt := 0
	queue[qt] = w.start_cell
	qt += 1
	visited[w.start_cell] = true
	for qh < qt {
		u := queue[qh]
		qh += 1
		if u == w.exit_cell {
			return false
		}
		for p in 0 ..< int(w.deg[u]) {
			v := w.edges[u][p].to
			if v == hub_cell || visited[v] {
				continue
			}
			visited[v] = true
			queue[qt] = v
			qt += 1
		}
	}
	return true
}

// B6B Isolated X8 G2 Plastic Floor (4x4 asymmetric cave with hidden floor-mutation rules!)
ml3_build_x8_world :: proc(seed: u64) -> ml.Habitat_World {
	w := ml.ml_build_nullarbor_cave(seed)
	w.habitat_id = u8(ML3_World_Id.X8_Plastic_Floor)
	// Add two diagonal shortcuts so floor plasticity genuinely reshapes route preferences
	ml3_add_edge(&w, 1, 6, 2, 2, 190)
	ml3_add_edge(&w, 6, 11, 2, 2, -190)
	ml3_add_edge(&w, 5, 10, 2, 2, 210)
	return w
}
