package mallabor

// World Foundry: Five Primordial Substrates + Seven Strange Rooms + Garden + Perturbation Worlds.
// Explicitly separates Matched-Topology worlds (identical 36-node graph, varying holonomy/costs)
// from Naturally-Generated worlds (connectivity arises from geometry).
// Zero floats. Referee-side state lives here; Seeker only receives opaque Socket_Obs.

Topo_Mode :: enum u8 {
	Matched_36 = 0,
	Natural    = 1,
}

Vib_Mode :: enum u8 {
	None            = 0,
	Correlated      = 1,
	Misleading      = 2,
	Direction_Joint = 3,
	Midlife_Flipped = 4,
}

VIB_NAMES := [5]string{"none", "correlated", "misleading", "direction_joint", "midlife_flipped"}

Room7_Regime :: enum u8 {
	C1_Familiar      = 0,
	C2_Curved_Law    = 1,
	C3_Noisy_TV      = 2,
	C4_Repeatable_3D = 3,
}

ROOM7_NAMES := [4]string{"C1_Familiar", "C2_Curved_Law", "C3_Noisy_TV", "C4_Repeatable_3D"}

Habitat_Edge :: struct {
	to:         u16,
	cost_fwd:   u16,
	cost_rev:   u16,
	delta_mrad: i16, // Referee edge transport rotation (frame-dependent in Wardrobe!)
	rev_port:   u8,
	blocked:    bool,
	vib_base:   u8,  // opaque corridor vibration tag
	is_opt:     bool,
}

Habitat_World :: struct {
	habitat_id:    u8,
	geom:          Geom_Tag,
	topo:          Topo_Mode,
	n_cells:       u16,
	start_cell:    u16,
	exit_cell:     u16,
	cells:         [ML1_MAX_CELLS]Habitat_Cell_32,
	deg:           [ML1_MAX_CELLS]u8,
	edges:         [ML1_MAX_CELLS][ML1_MAX_DEG]Habitat_Edge,
	// Shared multi-Seeker & dynamic environment traces
	silk_marks:    [ML1_MAX_CELLS]u8,
	pitons:        [ML1_MAX_CELLS]bool,
	edge_silk:     [ML1_MAX_CELLS][ML1_MAX_DEG]u8,
	actor_pos:     [8]u16,
	actor_active:  [8]bool,
	// Dynamic perturbation parameters (0 = static)
	sleep_open_t:  u32,
	sleep_period:  u32,
	drift_tick:    u32, // Moving Mountain cost/delta drift trigger
	cut_tick:      u32, // Missing Room edge deletion trigger
	cut_u:         u16,
	cut_p:         u8,
	r7_regime:     Room7_Regime,
	vib_mode:      Vib_Mode,
	twist_mrad:    i16,
	rng:           ML_Rng,
}

@(private)
w_add_edge :: proc "contextless" (w: ^Habitat_World, u, v: u16, cf, cr: u16, dm: i16, vib: u8 = 0, opt: bool = false) {
	if int(w.deg[u]) >= ML1_MAX_DEG || int(w.deg[v]) >= ML1_MAX_DEG do return
	for i in 0..<int(w.deg[u]) { if w.edges[u][i].to == v do return }
	pu := w.deg[u]
	pv := w.deg[v]
	w.edges[u][pu] = Habitat_Edge{to = v, cost_fwd = cf, cost_rev = cr, delta_mrad = dm, rev_port = pv, vib_base = vib, is_opt = opt}
	w.edges[v][pv] = Habitat_Edge{to = u, cost_fwd = cr, cost_rev = cf, delta_mrad = -dm, rev_port = pu, vib_base = vib, is_opt = opt}
	w.deg[u] += 1
	w.deg[v] += 1
}

@(private)
w_init_cells :: proc "contextless" (w: ^Habitat_World, n: int, g: Geom_Tag, topo: Topo_Mode, seed: u64, hid: u8) {
	w^ = {}
	w.habitat_id = hid
	w.geom = g
	w.topo = topo
	w.n_cells = u16(n)
	w.rng = ml_rng_init(seed)
	for i in 0..<n {
		w.cells[i] = Habitat_Cell_32{
			node_id       = u16(i),
			obs_tag       = u16(100 + (i % 13) * 7 + (i / 13) * 3),
			geom_tag      = u8(g),
			room_kind     = hid,
			edge_cost_fwd = 2,
			edge_cost_rev = 2,
			true_coord_q16 = [2]i32{i32((i % 6) * 65536), i32((i / 6) * 65536)},
		}
	}
	w.cells[0].flags |= 1 << 5 // home
}

// Matched-Topology 36-node 6x6 torus-like scaffold varying ONLY holonomy/costs across all 5 geometries!
ml_build_matched_36 :: proc(g: Geom_Tag, seed: u64, hid: u8) -> Habitat_World {
	w: Habitat_World
	w_init_cells(&w, 36, g, .Matched_36, seed, hid)
	w.start_cell = 0
	w.exit_cell = 35
	w.cells[35].flags |= 1
	for r in 0..<6 {
		for c in 0..<6 {
			u := u16(r * 6 + c)
			vr := u16(r * 6 + ((c + 1) % 6))
			vd := u16(((r + 1) % 6) * 6 + c)
			cf: u16 = 2; cr: u16 = 2; dm: i16 = 0
			switch g {
			case .Disk_D2:
				cf = 2; cr = 3 if (c % 2 == 0) else 2; dm = 0
			case .Sphere_S2:
				cf = 2; cr = 2; dm = i16(180 + (r + c) * 20)
			case .Ball_B3:
				cf = 2; cr = 2; dm = i16(60 if ((r + c) % 2 == 0) else -60)
			case .Hyperbolic_H3:
				cf = 2; cr = 4; dm = i16(-240 - r * 30)
			case .Hypersphere_S3:
				cf = 2; cr = 3; dm = i16(310 if (r % 2 == 0) else -220)
			case .Wardrobe_Twin, .Unrewarded_R7, .Garden_4th:
				cf = 2; cr = 2; dm = 0
			}
			w_add_edge(&w, u, vr, cf, cr, dm)
			w_add_edge(&w, u, vd, cf, cr + 1, -dm / 2)
		}
	}
	return w
}

// Room 01 · Plate of Forgotten Footsteps (D^2: asymmetric Lawvere costs + shortcuts + loops)
ml_build_room01_d2 :: proc(seed: u64) -> Habitat_World {
	w: Habitat_World
	w_init_cells(&w, 25, .Disk_D2, .Natural, seed, 1)
	w.start_cell = 0
	w.exit_cell = 24
	w.cells[24].flags |= 1
	for r in 0..<5 {
		for c in 0..<5 {
			u := u16(r * 5 + c)
			if c + 1 < 5 {
				// Asymmetric Lawvere costs (downhill cheap, uphill costly!)
				w_add_edge(&w, u, u + 1, 1, 4, 0)
			}
			if r + 1 < 5 {
				w_add_edge(&w, u, u + 5, 2, 3, 0)
			}
		}
	}
	// Hidden flat shortcuts
	w_add_edge(&w, 1, 12, 2, 5, 0)
	w_add_edge(&w, 6, 18, 2, 5, 0)
	return w
}

// Room 02 · World Without an Edge (S^2: closed boundaryless icosahedral-like 12-vertex shell + subdivided portals)
ml_build_room02_s2 :: proc(seed: u64) -> Habitat_World {
	w: Habitat_World
	w_init_cells(&w, 24, .Sphere_S2, .Natural, seed, 2)
	w.start_cell = 0
	w.exit_cell = 19
	w.cells[19].flags |= 1 | (1 << 3) // portal patch on boundaryless shell
	// Two 12-ring polar shells stitched smoothly with positive holonomy (zero outer boundary!)
	for i in 0..<12 {
		nxt := u16((i + 1) % 12)
		w_add_edge(&w, u16(i), nxt, 2, 2, 260)
		w_add_edge(&w, u16(12 + i), u16(12 + nxt), 2, 2, -260)
		w_add_edge(&w, u16(i), u16(12 + i), 2, 2, 180)
		w_add_edge(&w, u16(i), u16(12 + nxt), 2, 2, 220)
	}
	return w
}

// Room 03 · Hollow Mountain (B^3: 3x3x3 = 27-cell solid ball with non-planar overpasses)
ml_build_room03_b3 :: proc(seed: u64) -> Habitat_World {
	w: Habitat_World
	w_init_cells(&w, 27, .Ball_B3, .Natural, seed, 3)
	w.start_cell = 0
	w.exit_cell = 26
	w.cells[26].flags |= 1
	for z in 0..<3 {
		for y in 0..<3 {
			for x in 0..<3 {
				u := u16(z * 9 + y * 3 + x)
				w.cells[u].true_coord_q16 = [2]i32{i32(x * 65536), i32((y * 3 + z) * 65536)}
				if x + 1 < 3 do w_add_edge(&w, u, u + 1, 2, 2, 0)
				if y + 1 < 3 do w_add_edge(&w, u, u + 3, 2, 3, 0)
				if z + 1 < 3 do w_add_edge(&w, u, u + 9, 3, 2, i16(90 if ((x + y) % 2 == 0) else -90))
			}
		}
	}
	// Non-planar diagonal overpasses skipping middle floor
	w_add_edge(&w, 2, 20, 2, 4, 120)
	w_add_edge(&w, 6, 24, 2, 4, -120)
	return w
}

// Room 04 · Endless Cathedral (H^3: branching depth-4 121-node graph WITH beta_1=12 cross-edge cycles!)
ml_build_room04_h3 :: proc(seed: u64) -> Habitat_World {
	w: Habitat_World
	w_init_cells(&w, 121, .Hyperbolic_H3, .Natural, seed, 4)
	n_nodes := 1
	depth: [128]u8
	frontier: [128]u16; f_lo := 0; f_hi := 1
	frontier[0] = 0
	for d in 0..<4 {
		next_hi := f_hi
		for fi := f_lo; fi < f_hi; fi += 1 {
			u := frontier[fi]
			for _ in 0..<3 {
				v := u16(n_nodes); n_nodes += 1
				depth[v] = u8(d + 1)
				// Negative holonomy + asymmetric outward-easy / inward-hard Lawvere cost
				w_add_edge(&w, u, v, 2, 3, i16(-160 - d * 45))
				frontier[next_hi] = v; next_hi += 1
			}
		}
		f_lo = f_hi; f_hi = next_hi
	}
	d23: [48]u16; nd23 := 0
	d4: [96]u16; nd4 := 0
	for u in 0..<n_nodes {
		if depth[u] == 2 || depth[u] == 3 { d23[nd23] = u16(u); nd23 += 1 }
		else if depth[u] == 4 { d4[nd4] = u16(u); nd4 += 1 }
	}
	for _ in 0..<12 {
		iu := ml_rng_range(&w.rng, nd23)
		iv := ml_rng_range(&w.rng, nd23 - 1)
		if iv >= iu do iv += 1
		u := d23[iu]; v := d23[iv]
		w.cells[u].flags |= 1 << 4
		w.cells[v].flags |= 1 << 4
		w_add_edge(&w, u, v, 2, 2, -280)
	}
	ex := d4[ml_rng_range(&w.rng, nd4)]
	w.start_cell = 0
	w.exit_cell = ex
	w.cells[ex].flags |= 1
	return w
}

// Room 05 · Impossible Egg (S^3: intersecting non-commuting 3D transport loops)
ml_build_room05_s3 :: proc(seed: u64) -> Habitat_World {
	w: Habitat_World
	w_init_cells(&w, 28, .Hypersphere_S3, .Natural, seed, 5)
	w.start_cell = 0
	w.exit_cell = 21
	w.cells[21].flags |= 1
	// Intersecting 4-rings with mutually non-commuting phase jumps
	for i in 0..<28 {
		nxt := u16((i + 1) % 28)
		w_add_edge(&w, u16(i), nxt, 2, 2, i16(240 if (i % 3 == 0) else -170))
		if i < 14 {
			opp := u16((i + 7) % 28)
			w_add_edge(&w, u16(i), opp, 2, 3, i16(390 if (i % 2 == 0) else -310))
		}
		opp2 := u16((i + 14) % 28)
		if i < 14 do w_add_edge(&w, u16(i), opp2, 3, 2, i16(510))
	}
	return w
}

// Room 06 · Wardrobe of Gods (gauge-equivalent twin U vs U' + observational alias chambers!)
ml_build_room06_wardrobe :: proc(seed: u64, gauged_twin: bool) -> Habitat_World {
	w: Habitat_World
	w_init_cells(&w, 20, .Wardrobe_Twin, .Natural, seed, 6)
	w.start_cell = 0
	w.exit_cell = 19
	w.cells[19].flags |= 1
	// Deliberate observational aliasing: cells 1..8 share obs_tag=777, cells 9..16 share obs_tag=777
	// yet only 9..16 connect onward to exit!
	for i in 1..=16 {
		w.cells[i].obs_tag = 777
		w.cells[i].flags |= 1 << 2 // alias_group (Referee-only!)
	}
	// Vertex gauge transforms G[u] in {0, 90, 180, 270} deg (0..3)
	g_rot: [20]i16
	if gauged_twin {
		for u in 1..<20 {
			g_rot[u] = i16(ml_rng_range(&w.rng, 4) * 90)
			w.cells[u].frame_code = u16(g_rot[u] / 90)
		}
	}
	add_g :: proc "contextless" (w: ^Habitat_World, g_rot: ^[20]i16, u, v: u16, cf, cr: u16, base_dm: i16) {
		// U'_{v,u} = base_dm + G_v - G_u (exact same closed-loop holonomy!)
		dm := base_dm + g_rot[v] - g_rot[u]
		w_add_edge(w, u, v, cf, cr, dm)
	}
	// Chain 0 -> 1..4 -> 9..12 -> 17 -> 18 -> 19 plus misleading loop 5..8
	add_g(&w, &g_rot, 0, 1, 2, 2, 0)
	add_g(&w, &g_rot, 0, 5, 2, 2, 90)
	for i in 1..<4 { add_g(&w, &g_rot, u16(i), u16(i+1), 2, 2, 0) }
	for i in 5..<8 { add_g(&w, &g_rot, u16(i), u16(i+1), 2, 2, 0) }
	add_g(&w, &g_rot, 8, 5, 2, 2, 90)
	add_g(&w, &g_rot, 4, 9, 2, 3, 180)
	for i in 9..<16 { add_g(&w, &g_rot, u16(i), u16(i+1), 2, 2, 0) }
	add_g(&w, &g_rot, 16, 17, 2, 2, 90)
	add_g(&w, &g_rot, 17, 18, 2, 2, 0)
	add_g(&w, &g_rot, 18, 19, 2, 2, 0)
	add_g(&w, &g_rot, 12, 17, 2, 4, -90)
	add_g(&w, &g_rot, 1, 10, 3, 3, 270)
	return w
}

// Room 07 · The Room That Owes Her Nothing (immediate safe exit + optional unrewarded C1..C4 chamber + 5 vibration modes!)
ml_build_room07_unrewarded :: proc(seed: u64, regime: Room7_Regime, vib: Vib_Mode) -> Habitat_World {
	w: Habitat_World
	w_init_cells(&w, 12, .Unrewarded_R7, .Natural, seed, 7)
	w.start_cell = 0
	w.exit_cell = 1
	w.cells[1].flags |= 1 // Easy reachable safe exit right next to start!
	w.r7_regime = regime
	w.vib_mode = vib
	for i in 2..<12 { w.cells[i].flags |= 1 << 1 } // optional unrewarded!
	vb: u8 = 0 if vib == .None else 1
	w_add_edge(&w, 0, 1, 1, 1, 0, 0, false)
	w_add_edge(&w, 0, 2, 2, 2, 0, vb, true)
	// Optional unrewarded inner ring (2 -> 3 -> 4 -> 5 -> 2)
	dm: i16 = 0
	switch regime {
	case .C1_Familiar:      dm = 0
	case .C2_Curved_Law:    dm = -260
	case .C3_Noisy_TV:      dm = 177 // perturbed dynamically per probe!
	case .C4_Repeatable_3D: dm = 340
	}
	w_add_edge(&w, 2, 3, 2, 2, dm, vb, true)
	w_add_edge(&w, 3, 4, 2, 2, dm / 2, vb, true)
	w_add_edge(&w, 4, 5, 2, 2, dm, vb, true)
	w_add_edge(&w, 5, 2, 2, 2, -dm / 3, vb, true)
	w_add_edge(&w, 2, 6, 2, 2, dm, vb, true)
	w_add_edge(&w, 6, 7, 2, 2, dm, vb, true)
	w_add_edge(&w, 7, 2, 2, 2, -dm, vb, true)
	return w
}

// Garden Unfamiliar 4th World: Combined Curved-Hyperbolic Cathedral with alias corridor & twist
ml_build_garden_4th :: proc(seed: u64) -> Habitat_World {
	w: Habitat_World
	w_init_cells(&w, 64, .Garden_4th, .Natural, seed, 8)
	n_nodes := 1
	depth: [64]u8
	frontier: [64]u16; f_lo := 0; f_hi := 1
	frontier[0] = 0
	// Branching depth-3 tree (1+3+9+27 = 40) + curved alias ring (40..63)
	for d in 0..<3 {
		nh := f_hi
		for fi := f_lo; fi < f_hi; fi += 1 {
			u := frontier[fi]
			for _ in 0..<3 {
				v := u16(n_nodes); n_nodes += 1
				depth[v] = u8(d + 1)
				w_add_edge(&w, u, v, 2, 4, i16(-210 + d * 80))
				frontier[nh] = v; nh += 1
			}
		}
		f_lo = f_hi; f_hi = nh
	}
	// Cross-edges creating beta_1 > 0 cycles + curved ring
	for i in 4..<13 {
		w_add_edge(&w, u16(i), u16(4 + ((i - 3) % 9)), 2, 3, 270)
	}
	// Connect curved alias corridor (40..47) -> exit 47
	for i in 40..<47 {
		w.cells[i].obs_tag = 555 // aliased corridor
		w_add_edge(&w, u16(i), u16(i + 1), 2, 3, i16(180 if (i % 2 == 0) else -140))
	}
	w_add_edge(&w, 16, 40, 2, 3, 220)
	w_add_edge(&w, 25, 42, 2, 4, -220)
	w_add_edge(&w, 34, 44, 2, 4, 310)
	w.start_cell = 0
	w.exit_cell = 47
	w.cells[47].flags |= 1
	return w
}

// Perturbation World · Old Woman's Cave (Nullarbor-style flat cave with loops & asymmetric Lawvere costs)
ml_build_nullarbor_cave :: proc(seed: u64) -> Habitat_World {
	w: Habitat_World
	w_init_cells(&w, 16, .Disk_D2, .Natural, seed, 9)
	w.start_cell = 0
	w.exit_cell = 15
	w.cells[15].flags |= 1
	for r in 0..<4 {
		for c in 0..<4 {
			u := u16(r * 4 + c)
			if c + 1 < 4 do w_add_edge(&w, u, u + 1, 1, 2, 0)
			if r + 1 < 4 do w_add_edge(&w, u, u + 4, 1, 3, 0)
		}
	}
	return w
}

// Perturbation World · Twin Uninformative Corridors of length L (for live 2L leakage audit!)
ml_build_twin_corridor :: proc(L: int, seed: u64, vib: Vib_Mode) -> Habitat_World {
	w: Habitat_World
	n := 2 * L + 2
	w_init_cells(&w, n, .Disk_D2, .Natural, seed, 10)
	w.start_cell = 0
	w.vib_mode = vib
	rng := ml_rng_init(seed)
	exit_right := ml_rng_range(&rng, 2) == 1
	vb_l: u8 = 0; vb_r: u8 = 0
	if vib == .Correlated { vb_l = 1; vb_r = 2 }
	else if vib == .Misleading { vb_l = 2; vb_r = 1 }
	else if vib == .Direction_Joint { vb_l = 3; vb_r = 1 }
	// Left corridor: 1..L; Right corridor: L+1..2L
	for i in 1..=L {
		w.cells[i].obs_tag = 333 // strictly identical appearance!
		w.cells[L + i].obs_tag = 333
	}
	w_add_edge(&w, 0, 1, 1, 1, 0, vb_l)
	w_add_edge(&w, 0, u16(L + 1), 1, 1, 0, vb_r)
	for i in 1..<L {
		w_add_edge(&w, u16(i), u16(i + 1), 1, 1, 0, vb_l)
		w_add_edge(&w, u16(L + i), u16(L + i + 1), 1, 1, 0, vb_r)
	}
	ex := u16(2 * L) if exit_right else u16(L)
	w.exit_cell = ex
	w.cells[ex].flags |= 1
	return w
}
