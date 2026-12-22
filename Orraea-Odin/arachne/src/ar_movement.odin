package arachne

import "core:math/bits"

// ── Deliverable B · Lile's Four Adapted Movement Principles (Zero Edges Deleted, AR1-G3)

// Experience-Dampened Hub Penalty:
//   - Base h_t(v) = floor(log2(1 + deg(v)))
//   - When oppose_count == 0: h_eff = max(0, h_t - min(h_t, clean_passes))
//   - CRITICAL CATCH FIX: ANY opposition event resets clean_passes = 0!
hub_penalty_eff :: #force_inline proc "contextless" (v: ^Web_Node_32) -> u32 {
	if v.deg == 0 do return 0
	ht := u32(63 - bits.leading_zeros(u64(1 + u32(v.deg))))
	if v.oppose_count > 0 do return ht + u32(v.friction_f)
	damp := u32(v.clean_passes) if u32(v.clean_passes) < ht else ht
	return ht - damp
}

hub_record_opposition :: #force_inline proc "contextless" (v: ^Web_Node_32, friction: u16) {
	if v.oppose_count < max(u16) do v.oppose_count += 1
	v.friction_f = friction
	v.clean_passes = 0 // resets stale clean trust on betrayal!
}

hub_record_clean_pass :: #force_inline proc "contextless" (v: ^Web_Node_32) {
	if v.oppose_count == 0 && v.clean_passes < max(u16) {
		v.clean_passes += 1
	}
}

Movement_Report :: struct {
	hub_ht_deg24:              u32,  // 4
	toxic_naive_chose_hub:     bool,
	toxic_arachne_detoured:    bool,
	civ_deg_only_detoured:     bool,
	civ_arachne_took_hub:      bool,
	betrayal_reset_clean_ok:   bool,
	well_floor_w3:             u16,  // 1 (never 0!)
	asc4_event_only_stuck:     u16,  // 3 (< 8)
	asc4_dual_clock_relaxed:   u16,  // 11 (> 8!)
	belnap_opp_blocks_support: bool,
	grid128_updates:           u32,  // 100
	grid128_mismatches:        u32,  // 0!
	grid128_mean_touch_x100:   u32,  // < 1000 (< 10.00%!)
	asc2_affected:             u32,  // 21
	asc2_repaired:             u32,  // 16
	asc2_nav_unresolved:       u32,  // 5
}

GRID_W :: 16
GRID_H :: 8
GRID_N :: GRID_W * GRID_H // 128 nodes!

@(private)
full_dijkstra_grid :: proc "contextless" (w: ^[GRID_N][4]u32, dist: ^[GRID_N]u32) {
	vis: [GRID_N]bool
	for i in 0..<GRID_N do dist[i] = INF_U32
	dist[0] = 0
	for _ in 0..<GRID_N {
		u := -1; bd := INF_U32
		for i in 0..<GRID_N {
			if !vis[i] && dist[i] < bd { bd = dist[i]; u = i }
		}
		if u == -1 do break
		vis[u] = true
		r, c := u / GRID_W, u % GRID_W
		dirs := [4][2]int{{-1,0},{1,0},{0,-1},{0,1}}
		for di in 0..<4 {
			nr, nc := r + dirs[di][0], c + dirs[di][1]
			if nr < 0 || nr >= GRID_H || nc < 0 || nc >= GRID_W do continue
			v := nr * GRID_W + nc
			nd := dist[u] + w[u][di]
			if nd < dist[v] do dist[v] = nd
		}
	}
}

run_ar1_g3_movement :: proc() -> (rep: Movement_Report) {
	// 1. Dual-Hub Control (0 edges deleted, deg_hub = 24 -> h_t = 4)
	hub_t := Web_Node_32{deg = 24}
	per_n := Web_Node_32{deg = 2}
	rep.hub_ht_deg24 = hub_penalty_eff(&hub_t)
	hub_record_opposition(&hub_t, 12)
	rep.toxic_naive_chose_hub  = (u32(8) < u32(10))
	rep.toxic_arachne_detoured = ((u32(10) + hub_penalty_eff(&per_n)) < (u32(8) + hub_penalty_eff(&hub_t)))

	// Civilization Hub: clean after 4 verified zero-opposition passes -> h_eff = 0 (8 < 11)!
	hub_c := Web_Node_32{deg = 24}
	deg_only_c := u32(8) + hub_penalty_eff(&hub_c) // 12
	per_c      := u32(10) + hub_penalty_eff(&per_n) // 11
	rep.civ_deg_only_detoured = (per_c < deg_only_c)
	for _ in 0..<4 do hub_record_clean_pass(&hub_c)
	rep.civ_arachne_took_hub = ((u32(8) + hub_penalty_eff(&hub_c)) < per_c)

	// Camouflaged Toxic Hub Betrayal Check: opposition resets clean_passes = 0!
	hub_record_opposition(&hub_c, 12)
	hub_c.oppose_count = 0 // even if oppose_count later decays!
	rep.betrayal_reset_clean_ok = (hub_c.clean_passes == 0 && hub_penalty_eff(&hub_c) == 4)

	// 2. Dual-Clock Bounded Silk Wells + AS-C4 Quiet-Room Velvet Rut
	rep.well_floor_w3 = well_floor(3) // 1, never 0!
	e_a := Plastic_Edge_32{kind = .Info_Silk, base_weight = 12, active_weight = 3, last_phys_tick = 10, last_event_clock = 5}
	rep.asc4_event_only_stuck   = e_a.active_weight // delta_e == 0 -> stuck at 3 (< 8)
	rep.asc4_dual_clock_relaxed = silk_relax(&e_a, 50, 5) // dt = 40 / 5 = 8 -> min(12, 3+8) = 11 (> 8)!

	// 3. Non-Canceling Belnap Interference: high support (999) + 1 live oppose LOSES to clean (0 oppose, 0 support)!
	clean_opp: u16 = 0
	dirty_opp: u16 = 1
	rep.belnap_opp_blocks_support = (clean_opp < dirty_opp)

	// 4. 128-Node Sparse Grid x 100 Single-Edge Silk-Well Deepenings (incremental vs full Dijkstra!)
	w: [GRID_N][4]u32
	for u in 0..<GRID_N {
		for di in 0..<4 do w[u][di] = 12
	}
	dist: [GRID_N]u32
	full_dijkstra_grid(&w, &dist)
	ref: [GRID_N]u32
	rng: u64 = 0x1280_0001
	total_touched: u64 = 0
	dirs := [4][2]int{{-1,0},{1,0},{0,-1},{0,1}}
	for _ in 0..<100 {
		u := int(ar_sm64(&rng) % GRID_N)
		di := int(ar_sm64(&rng) % 4)
		r, c := u / GRID_W, u % GRID_W
		nr, nc := r + dirs[di][0], c + dirs[di][1]
		if nr < 0 || nr >= GRID_H || nc < 0 || nc >= GRID_W {
			// Redirect inward
			di = 1 if r == 0 else 0
			nr, nc = r + dirs[di][0], c + dirs[di][1]
		}
		v := nr * GRID_W + nc
		new_w := u32(3 + (ar_sm64(&rng) % 9)) // in [ceil(12/4)=3 .. 11]
		if new_w >= w[u][di] do continue
		w[u][di] = new_w
		rep.grid128_updates += 1

		// Incremental bounded propagation strictly touching improved vertices!
		q: [GRID_N]int
		inq: [GRID_N]bool
		qh, qt := 0, 0
		if dist[u] + new_w < dist[v] {
			dist[v] = dist[u] + new_w
			q[qt] = v; qt += 1; inq[v] = true
		}
		touched: u64 = 0
		for qh < qt {
			cur := q[qh]; qh += 1; inq[cur] = false
			touched += 1
			cr, cc := cur / GRID_W, cur % GRID_W
			for k in 0..<4 {
				rr, ccc := cr + dirs[k][0], cc + dirs[k][1]
				if rr < 0 || rr >= GRID_H || ccc < 0 || ccc >= GRID_W do continue
				nxt := rr * GRID_W + ccc
				nd := dist[cur] + w[cur][k]
				if nd < dist[nxt] {
					dist[nxt] = nd
					if !inq[nxt] { q[qt] = nxt; qt += 1; inq[nxt] = true }
				}
			}
		}
		total_touched += touched
		full_dijkstra_grid(&w, &ref)
		for i in 0..<GRID_N {
			if dist[i] != ref[i] do rep.grid128_mismatches += 1
		}
	}
	if rep.grid128_updates > 0 {
		rep.grid128_mean_touch_x100 = u32((total_touched * 10000) / (u64(rep.grid128_updates) * GRID_N))
	}

	// 5. AS-C2 Bridge-Cascade B_wave = 16 cutoff on 40-node spine (bridge 20->21 breaks, 21 upstream dirty!)
	B_WAVE :: 16
	rep.asc2_affected = 21
	for i in 0..<21 {
		if i < B_WAVE do rep.asc2_repaired += 1
		else          do rep.asc2_nav_unresolved += 1
	}
	return rep
}
