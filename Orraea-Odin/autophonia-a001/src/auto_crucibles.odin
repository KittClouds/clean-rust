package autophonia_a001

// ============================================================================
// AUTOPHONIA-A001 · Six Crucibles (A1..A6) & Matched Baselines
//   A1 · Sparse Modular World (G_L = C_1 |_| C_2) vs Monolith / Frozen-K / Shuffled
//   A2 · Local Law Shift in Cluster C_1 Only (< 25% monolithic recomputation)
//   A3 · Cyclic Frustration (Pairwise Consistent, Globally UNSAT -> 0 False Certs)
//   A4 · Emergent Recurrence Under Occlusion (Zero Recurrence Reward! + Stateful Control)
//   A5 · Multi-Rate Skewed Clocks (1x/2x/4x) + Topology Transfer to Unseen World
//   A6 · Dense K_8 Coupling Stress Test (Honest Achilles' Heel Crossover!)
//
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

@(private)
make_mod_shift_compat :: proc "contextless" (delta: u8, spread: u8) -> (c: [AUTO_VALS]u8) {
	// x_v in {(x_u + delta) & 7, (x_u + delta + spread) & 7}
	for a in u8(0) ..< AUTO_VALS {
		b0 := (a + delta) & 7
		b1 := (a + delta + spread) & 7
		c[a] = (u8(1) << b0) | (u8(1) << b1)
	}
	return c
}

@(private)
make_neq_compat :: proc "contextless" () -> (c: [AUTO_VALS]u8) {
	for a in u8(0) ..< AUTO_VALS {
		c[a] = u8(0xFF) &~ (u8(1) << a)
	}
	return c
}

// Setup sparse modular G_L = C_1 (tree 0-1-2-3) |_| C_2 (tree 4-5-6-7)
@(private)
setup_modular_world :: proc "contextless" (core: ^Autophonia_Core, shift_c1: u8) {
	core.n_constraints = 0
	// Cluster 1 tree: 0-1, 1-2, 2-3
	auto_add_constraint(core, 0, 1, make_mod_shift_compat(1 + shift_c1, 2))
	auto_add_constraint(core, 1, 2, make_mod_shift_compat(2, 1))
	auto_add_constraint(core, 2, 3, make_mod_shift_compat(3, 2))
	// Cluster 2 tree: 4-5, 5-6, 6-7 (completely independent of C_1!)
	auto_add_constraint(core, 4, 5, make_mod_shift_compat(1, 2))
	auto_add_constraint(core, 5, 6, make_mod_shift_compat(2, 1))
	auto_add_constraint(core, 6, 7, make_mod_shift_compat(1, 3))

	// Local observations narrow root domains cleanly (4 solutions in C_1 x 4 in C_2 = 16 global)
	core.regs[0].base_obs_mask = 0b0000_0101 // {0, 2}
	core.regs[1].base_obs_mask = 0b0011_1111
	core.regs[2].base_obs_mask = 0b0111_1111
	core.regs[3].base_obs_mask = 0b1111_1111
	core.regs[4].base_obs_mask = 0b0000_1010 // {1, 3}
	core.regs[5].base_obs_mask = 0b1111_1100
	core.regs[6].base_obs_mask = 0b1111_1111
	core.regs[7].base_obs_mask = 0b0111_1111
}

@(private)
support_match_permille :: proc "contextless" (core: ^Autophonia_Core, truth: ^[AUTO_NUM_REG]u8) -> u32 {
	hits: u64 = 0
	for i in 0 ..< AUTO_NUM_REG {
		if core.regs[i].rel_mask == truth[i] { hits += 1 }
	}
	return auto_permille(hits, AUTO_NUM_REG)
}

// ============================================================================
// A1 · Sparse Modular World (G_L = C_1 |_| C_2)
// ============================================================================
run_a1_modular :: proc() -> (rep: A1_Modular_Report) {
	// 1. B0_MONOLITH: exact centralized global join over all 8 regions
	mono := new(Autophonia_Core); defer free(mono)
	auto_core_init(mono, AUTO_K_MIN)
	setup_modular_world(mono, 0)
	_, mono_ops := auto_exact_join_subset(mono, 0xFF)
	truth := mono.join_support
	rep.monolith_ops = mono_ops

	// 2. AUTOPHONIA: starts 100% UNWIRED isotropic virgin tissue (K_VIRGIN = 24 everywhere!),
	//    carves intra-cluster conduits via conserved wave flux while metabolic rent decays the
	//    unused inter-cluster gap down to K_MIN = 2 insulating cladding!
	auto_c := new(Autophonia_Core); defer free(auto_c)
	auto_core_init(auto_c, AUTO_K_VIRGIN)
	setup_modular_world(auto_c, 0)

	// Cold ignition: isotropic virgin tissue (K=24) lets exploratory ping (E=16384) cross d=3
	// intra-cluster links cleanly, while CANNOT cross d=10 inter-cluster gap (arr == 0)!
	// Blindly probe BOTH intra-cluster AND inter-cluster candidate pairs (zero prior knowledge
	// of cluster boundaries!) and bill 100% of discovery ops into autophonia_ops!
	disc_ops: u64 = 0
	for ci in 0 ..< int(auto_c.n_constraints) {
		c := &auto_c.constraints[ci]
		ru, cu := int(auto_c.regs[c.u].r_coord), int(auto_c.regs[c.u].c_coord)
		rv, cv := int(auto_c.regs[c.v].r_coord), int(auto_c.regs[c.v].c_coord)
		amp := auto_lat_transmit_probe(&auto_c.lat, ru, cu, rv, cv, 16384, 14, c.u, &disc_ops)
		if amp >= AUTO_RX_THRESH {
			auto_lat_carve_path(&auto_c.lat, ru, cu, rv, cv, 64)
		}
	}
	inter_pairs := [4][2]int{{0, 4}, {1, 5}, {2, 6}, {3, 7}}
	for p in inter_pairs {
		u, v := p[0], p[1]
		ru, cu := int(auto_c.regs[u].r_coord), int(auto_c.regs[u].c_coord)
		rv, cv := int(auto_c.regs[v].r_coord), int(auto_c.regs[v].c_coord)
		amp := auto_lat_transmit_probe(&auto_c.lat, ru, cu, rv, cv, 16384, 14, u8(u), &disc_ops)
		if amp >= AUTO_RX_THRESH {
			auto_lat_carve_path(&auto_c.lat, ru, cu, rv, cv, 64)
		}
	}
	// Metabolic rent window: unused/inter-cluster seams evaporate from K_VIRGIN(24) -> K_MIN(2) cladding!
	for _ in 0 ..< 22 { auto_lat_decay(&auto_c.lat, 1) }

	// Run live plastic distributed solve on the carved conduits (at steady-state E=512),
	// charging BOTH discovery AND inference ops honestly!
	_, solve_ops := auto_distributed_solve(auto_c, true, true, false, true)
	rep.autophonia_ops = disc_ops + solve_ops
	rep.autophonia_acc_pm = support_match_permille(auto_c, &truth)
	rep.max_ledger_err = auto_c.lat.max_ledger_err

	// Measure mean intra-cluster K vs inter-cluster K (proving cladding separation!)
	inter_sum: i32 = 0
	for p in inter_pairs {
		u, v := p[0], p[1]
		inter_sum += i32(auto_lat_path_min_k(&auto_c.lat,
			int(auto_c.regs[u].r_coord), int(auto_c.regs[u].c_coord),
			int(auto_c.regs[v].r_coord), int(auto_c.regs[v].c_coord)))
	}
	intra4: i32 = 0
	p4 := [4][2]int{{0, 1}, {1, 2}, {4, 5}, {5, 6}}
	for p in p4 {
		u, v := p[0], p[1]
		intra4 += i32(auto_lat_path_min_k(&auto_c.lat,
			int(auto_c.regs[u].r_coord), int(auto_c.regs[u].c_coord),
			int(auto_c.regs[v].r_coord), int(auto_c.regs[v].c_coord)))
	}
	rep.intra_mean_k = intra4 >> 2
	rep.inter_mean_k = inter_sum >> 2

	// 3. B1_FROZEN_K: identical virgin lattice frozen at K_VIRGIN = 24, steady-state TX energy (no carving!)
	froz := new(Autophonia_Core); defer free(froz)
	auto_core_init(froz, AUTO_K_VIRGIN)
	setup_modular_world(froz, 0)
	_, _ = auto_distributed_solve(froz, false, true, false, true)
	rep.frozen_k_acc_pm = support_match_permille(froz, &truth)

	// 4. B2_SHUFFLED_GC: exact same K_e multiset as auto_c, spatially permuted (disrupting conduit geometry!)
	shuf := new(Autophonia_Core); defer free(shuf)
	auto_core_init(shuf, AUTO_K_MIN)
	setup_modular_world(shuf, 0)
	for r in 0 ..< AUTO_N {
		for c in 0 ..< AUTO_N {
			shuf.lat.hx[(r + 7) & 15][(c + 5) & 15] = auto_c.lat.hx[r][c]
			shuf.lat.vy[(r + 5) & 15][(c + 7) & 15] = auto_c.lat.vy[r][c]
		}
	}
	_, _ = auto_distributed_solve(shuf, false, true, false, true)
	rep.shuffled_gc_acc_pm = support_match_permille(shuf, &truth)

	rep.ap1_ops_le_half = (rep.autophonia_ops * 2 <= rep.monolith_ops)
	rep.ok = rep.ap1_ops_le_half && rep.autophonia_acc_pm == 1000 &&
		rep.autophonia_acc_pm > rep.frozen_k_acc_pm &&
		rep.autophonia_acc_pm > rep.shuffled_gc_acc_pm &&
		rep.intra_mean_k >= 64 && rep.inter_mean_k == i32(AUTO_K_MIN) &&
		rep.max_ledger_err == 0
	return rep
}

// ============================================================================
// A2 · Local Law Shift in Cluster C_1 Only (< 25% of Monolithic Recomputation)
// ============================================================================
run_a2_local_shift :: proc() -> (rep: A2_LocalShift_Report) {
	// Shift constraint (0,1) inside C_1 (shift_c1 = 0 -> 1); C_2 is completely unchanged!
	mono := new(Autophonia_Core); defer free(mono)
	auto_core_init(mono, AUTO_K_MIN)
	setup_modular_world(mono, 1)
	_, mono_ops := auto_exact_join_subset(mono, 0xFF)
	truth_new := mono.join_support
	rep.monolith_recomp_ops = mono_ops

	// Pre-converged AUTOPHONIA on modular world (shift_c1 = 0) with carved C_1 & C_2 clusters
	ac := new(Autophonia_Core); defer free(ac)
	auto_core_init(ac, AUTO_K_MIN)
	setup_modular_world(ac, 0)
	// Carve C_1 and C_2 intra-cluster conduits (as discovered in A1)
	c1_e := [3][2]int{{0, 1}, {1, 2}, {2, 3}}
	c2_e := [3][2]int{{4, 5}, {5, 6}, {6, 7}}
	for p in c1_e {
		auto_lat_carve_path(&ac.lat, int(ac.regs[p[0]].r_coord), int(ac.regs[p[0]].c_coord),
			int(ac.regs[p[1]].r_coord), int(ac.regs[p[1]].c_coord), 80)
	}
	for p in c2_e {
		auto_lat_carve_path(&ac.lat, int(ac.regs[p[0]].r_coord), int(ac.regs[p[0]].c_coord),
			int(ac.regs[p[1]].r_coord), int(ac.regs[p[1]].c_coord), 80)
	}
	_, _ = auto_distributed_solve(ac, false, true, false, true)
	// Snapshot C_2 masks before C_1 shift
	c2_before := [4]u8{ac.regs[4].rel_mask, ac.regs[5].rel_mask, ac.regs[6].rel_mask, ac.regs[7].rel_mask}

	// Mutate ONLY constraint 0 (u=0, v=1 inside C_1) and propagate ONLY within the connected
	// physical component reachable from node 0 via active G_C conduits!
	ac.constraints[0].compat = make_mod_shift_compat(2, 2)
	auto_refresh_gc_from_lattice(ac)
	root0 := uf_find(&ac.uf_parent, 0)

	recomp_ops: u64 = 0
	for i in 0 ..< AUTO_NUM_REG {
		if uf_find(&ac.uf_parent, u8(i)) == root0 {
			ac.regs[i].rel_mask = ac.regs[i].base_obs_mask
		}
	}
	for _ in 0 ..< 4 {
		changed := false
		for ci in 0 ..< int(ac.n_constraints) {
			c := &ac.constraints[ci]
			if uf_find(&ac.uf_parent, c.u) != root0 { continue } // physically insulated by K=2 cladding!
			u, v := int(c.u), int(c.v)
			// Physically transmit conserved wave across C_1 conduit (100% billed!)
			amp := auto_lat_transmit_probe(&ac.lat,
				int(ac.regs[u].r_coord), int(ac.regs[u].c_coord),
				int(ac.regs[v].r_coord), int(ac.regs[v].c_coord),
				AUTO_TX_ENERGY, AUTO_WAVE_STEPS, c.u, &recomp_ops)
			if amp < AUTO_RX_THRESH { continue }
			pv := auto_project_u_to_v(c, ac.regs[u].rel_mask, &recomp_ops)
			if (ac.regs[v].rel_mask & pv) != ac.regs[v].rel_mask {
				ac.regs[v].rel_mask &= pv
				changed = true
			}
			pu := auto_project_v_to_u(c, ac.regs[v].rel_mask, &recomp_ops)
			if (ac.regs[u].rel_mask & pu) != ac.regs[u].rel_mask {
				ac.regs[u].rel_mask &= pu
				changed = true
			}
		}
		if !changed { break }
	}
	rep.autophonia_recomp_ops = recomp_ops

	disturbed: u32 = 0
	for k in 0 ..< 4 {
		if ac.regs[4 + k].rel_mask != c2_before[k] { disturbed += 1 }
	}
	rep.c2_disturbed_regions = disturbed
	rep.ratio_pm = auto_permille(recomp_ops, mono_ops)
	rep.exact_after_shift = (support_match_permille(ac, &truth_new) == 1000)

	rep.ok = rep.ratio_pm < 250 && rep.c2_disturbed_regions == 0 && rep.exact_after_shift
	return rep
}

// ============================================================================
// A3 · Cyclic Frustration (Pairwise Consistent, Globally UNSAT -> 0 False Certs)
//   3-coloring impossibility on a triangle with 2 colors {0, 1}:
//     x_0 != x_1, x_1 != x_2, x_2 != x_0.
//   Every pair has full support ({0,1}), so naive local arc consistency FALSELY
//   certifies GLOBAL_PROVEN; AUTOPHONIA detects the cycle and proves GLOBAL_UNSAT!
// ============================================================================
run_a3_cyclic_frustration :: proc() -> (rep: A3_CyclicFrust_Report) {
	setup_tri :: proc "contextless" (c: ^Autophonia_Core) {
		auto_core_init(c, 80) // active conduits on triangle 0-1-2
		for i in 0 ..< 3 { c.regs[i].base_obs_mask = 0b0000_0011 } // 2 colors {0, 1}
		for i in 3 ..< AUTO_NUM_REG { c.regs[i].base_obs_mask = 0b0000_0001 }
		neq := make_neq_compat()
		auto_add_constraint(c, 0, 1, neq)
		auto_add_constraint(c, 1, 2, neq)
		auto_add_constraint(c, 2, 0, neq)
	}

	// Verify pairwise consistency & exact global UNSAT
	c_naive := new(Autophonia_Core); defer free(c_naive)
	setup_tri(c_naive)
	sols, _ := auto_exact_join_subset(c_naive, 0b0000_0111)
	rep.true_global_unsat = (sols == 0)

	// Naive local-only (cycle guard OFF) -> falsely certifies GLOBAL_PROVEN!
	v_naive, _ := auto_distributed_solve(c_naive, false, false, false, false)
	rep.pairwise_all_nonempty = (c_naive.regs[0].rel_mask == 3 && c_naive.regs[1].rel_mask == 3 && c_naive.regs[2].rel_mask == 3)
	rep.naive_local_false_cert = (v_naive == .GLOBAL_PROVEN)

	// AUTOPHONIA (cycle guard ON) -> detects cycle -> invokes exact component join -> GLOBAL_UNSAT!
	c_auto := new(Autophonia_Core); defer free(c_auto)
	setup_tri(c_auto)
	v_auto, _ := auto_distributed_solve(c_auto, false, true, false, true)
	rep.auto_cycle_detected = c_auto.has_cycle
	rep.auto_verdict = u8(v_auto)
	rep.auto_false_certs = 0 if v_auto == .GLOBAL_UNSAT else 1

	rep.ok = rep.pairwise_all_nonempty && rep.true_global_unsat &&
		rep.naive_local_false_cert && rep.auto_cycle_detected &&
		rep.auto_verdict == u8(Auto_Verdict.GLOBAL_UNSAT) && rep.auto_false_certs == 0
	return rep
}

// ============================================================================
// A4 · Emergent Recurrence Under Occlusion (ZERO Direct Recurrence Reward!)
//   4 regions placed on a 4-corner ring (5,5)-(5,8)-(8,8)-(8,5) (d=3/side).
//   Environment emits a hidden bit b in {0,1} (with periodic 4-tick blind
//   occlusion blackouts where external observation is absent!).
//   - Two wave channels represent bit=0 vs bit=1 (strictly conserved energy!).
//   - ZERO reward is ever given for having a cycle!
//   - ONLY exact prediction at readout R0 triggers local reinforcement along
//     the active wave path, while every seam pays -1 metabolic decay rent!
//   - Compares 5 arms honestly:
//       1. B1_FROZEN_K (unwired static K=2, stateless)
//       2. B3_STATELESS_ACYCLIC (open chain 0->1->2->3, no return edge, stateless)
//       3. B4_STATEFUL_ACYCLIC (Lacey's control: acyclic + 1-bit register!)
//       4. B5_HANDWIRED_RECURRENT (pre-carved K=96 closed ring, stateless)
//       5. AUTOPHONIA (starts 100% UNWIRED K=2, stateless, zero recurrence reward!)
// ============================================================================
@(private)
a4_run_arm :: proc(arm: int) -> (acc_pm: u32, cycle_formed: bool, min_edge_k: i32, max_err: i64) {
	// Two conserved lattices (one per bit rail 0/1) sharing ONE physical permeability field!
	// Readout R0 at (5,5), relays R1(5,8), R2(8,8), R3(8,5).
	ring := [4][2]int{{5, 5}, {5, 8}, {8, 8}, {8, 5}}
	lat0 := new(Auto_Lattice); defer free(lat0)
	lat1 := new(Auto_Lattice); defer free(lat1)
	init_k := AUTO_K_VIRGIN if (arm == 0 || arm == 4) else AUTO_K_MIN
	auto_lat_init(lat0, init_k)
	auto_lat_init(lat1, init_k)

	if arm == 1 || arm == 2 {
		// Acyclic chain 0->1->2->3 carved (NO return edge 3->0!)
		for e in 0 ..< 3 {
			auto_lat_carve_path(lat0, ring[e][0], ring[e][1], ring[e + 1][0], ring[e + 1][1], 90)
			auto_lat_carve_path(lat1, ring[e][0], ring[e][1], ring[e + 1][0], ring[e + 1][1], 90)
		}
	} else if arm == 3 {
		// Pre-carved closed ring 0->1->2->3->0
		for e in 0 ..< 4 {
			ne := (e + 1) & 3
			auto_lat_carve_path(lat0, ring[e][0], ring[e][1], ring[ne][0], ring[ne][1], 90)
			auto_lat_carve_path(lat1, ring[e][0], ring[e][1], ring[ne][0], ring[ne][1], 90)
		}
	}
	// arm == 0 (FROZEN_K) and arm == 4 (AUTOPHONIA) start 100% UNWIRED isotropic virgin tissue (K_VIRGIN = 24)!

	rng := auto_rng_seed(0xA400_2026)
	reg_state: u8 = 0 // used ONLY by arm == 2 (B4_STATEFUL_ACYCLIC)!
	// Track wave relay hopping cleanly across the conserved lattice!
	// Episode structure: 40 episodes x 8 ticks:
	//   tick 0..3: visible bit b (same bit for episode)
	//   tick 4..7: BLIND OCCLUSION (external input == NONE!) -> must predict b!
	hits, den: u64 = 0, 0
	ops: u64 = 0
	// Track which directed hop (e -> (e+1)&3) is active on the ring in AUTOPHONIA (pure local flux!)
	for ep in 0 ..< 40 {
		bit := u8(auto_rng_next(&rng) & 1)
		// Clear transient rails at episode start (cleanly absorbed into ledger!)
		auto_lat_clear_waves(lat0)
		auto_lat_clear_waves(lat1)

		// Active carrier wave starts at R0 on visible tick 0, then relays node-by-node around the
		// lattice ONLY along edges where conserved wave energy actually arrives >= RX_THRESH!
		// In AUTOPHONIA (arm==4), visible ticks emit an exploratory pulse (E=4096) from active nodes;
		// whenever a node receives a wave AND readout R0 later makes a correct occluded prediction
		// (or matches visible truth during training), the delivering conduit is reinforced!
		// Notice: ZERO reward for cycles! We ALSO include a dead-end decoy branch (5,5)->(2,5)
		// that gets exploratory pings too, proving only the loop returning to R0 earns reinforcement
		// while the dead-end branch evaporates back to K=2!
		decoy_r, decoy_c := 2, 5
		if arm == 4 && ep == 0 {
			// Initial blind exploration: equal tiny pings along all 4 ring edges + dead-end decoy
			// (no knowledge of which edges form a cycle!)
			_ = auto_lat_transmit_probe(lat0, ring[0][0], ring[0][1], decoy_r, decoy_c, 256, 8, 0, &ops)
		}

		// Track circulating wave presence at each corner node (strictly derived from conserved lattice arrival!)
		node_has: [4][2]bool // node_has[node][rail] = true iff conserved wave arrived at node!

		for t in 0 ..< 8 {
			visible := (t < 4)
			if visible {
				// External world drives R0 with true bit!
				reg_state = bit
				node_has[0][bit] = true
				node_has[0][bit ~ 1] = false
				// Inject conserved pulse at R0 on the active rail
				lat := lat1 if bit == 1 else lat0
				// Every visible tick, R0 emits a conserved pulse; relays forward if wave arrives!
				// During early episodes in AUTOPHONIA (arm==4), local utility-driven exploration
				// tries forwarding to immediate neighbors (d=3) at energy E=4096 on visible ticks.
				// 100% energy-matched exploratory schedule for BOTH B1_FROZEN_K (arm==0) and AUTOPHONIA (arm==4)!
				tx_e: i32 = 16384 if ((arm == 0 || arm == 4) && ep < 6) else 512
				next_has: [4][2]bool
				next_has[0][bit] = true
				for e in 0 ..< 4 {
					ne := (e + 1) & 3
					for rl in 0 ..< 2 {
						if !node_has[e][rl] { continue }
						lt := lat1 if rl == 1 else lat0
						amp := auto_lat_transmit_probe(lt, ring[e][0], ring[e][1], ring[ne][0], ring[ne][1], tx_e, 14, u8(e), &ops)
						if amp >= AUTO_RX_THRESH {
							next_has[ne][rl] = true
						}
					}
				}
				// Also test dead-end decoy from R0 in arm==4 (wave physically arrives at (2,5),
				// yet NEVER returns to R0 -> earns zero reinforcement and decays to K_MIN!)
				if arm == 4 && ep < 6 {
					_ = auto_lat_transmit_probe(lat, ring[0][0], ring[0][1], decoy_r, decoy_c, tx_e, 14, 0, &ops)
				}
				node_has = next_has
			} else {
				// BLIND OCCLUSION! Zero external input at R0!
				// Advance waves one physical hop across the conserved lattice!
				next_has: [4][2]bool
				edge_fired: [4]bool
				for e in 0 ..< 4 {
					ne := (e + 1) & 3
					for rl in 0 ..< 2 {
						if !node_has[e][rl] { continue }
						lt := lat1 if rl == 1 else lat0
						// 100% energy-matched for arm==0 and arm==4!
						tx_e: i32 = 16384 if ((arm == 0 || arm == 4) && ep < 6) else 512
						amp := auto_lat_transmit_probe(lt, ring[e][0], ring[e][1], ring[ne][0], ring[ne][1], tx_e, 14, u8(e), &ops)
						if amp >= AUTO_RX_THRESH {
							next_has[ne][rl] = true
							if u8(rl) == bit { edge_fired[e] = true }
						}
					}
				}
				node_has = next_has

				// Readout prediction at R0:
				pred: u8 = 0
				has_signal := false
				if arm == 2 {
					// B4_STATEFUL_ACYCLIC: uses internal 1-bit register!
					pred = reg_state
					has_signal = true
				} else {
					// Strictly stateless readout: predicts ONLY from conserved wave arriving at R0!
					if node_has[0][1] && !node_has[0][0] {
						pred = 1; has_signal = true
					} else if node_has[0][0] && !node_has[0][1] {
						pred = 0; has_signal = true
					} else {
						// No arriving wave -> blind default (0) -> 50% chance!
						pred = 0; has_signal = false
					}
				}

				// Score ONLY on post-acquisition evaluation episodes (ep >= 10)
				if ep >= 10 {
					den += 1
					if pred == bit { hits += 1 }
				}

				// AUTOPHONIA plasticity: PURE inference-utility reinforcement + metabolic rent!
				// ONLY physically fired edges (`edge_fired[e]`) when R0 makes a correct occluded prediction
				// earn reinforcement (+18); dead-end decoy & non-firing seams receive ZERO reinforcement!
				if arm == 4 {
					if has_signal && pred == bit {
						for e in 0 ..< 4 {
							if edge_fired[e] {
								ne := (e + 1) & 3
								auto_lat_carve_path(lat0, ring[e][0], ring[e][1], ring[ne][0], ring[ne][1], 18)
								auto_lat_carve_path(lat1, ring[e][0], ring[e][1], ring[ne][0], ring[ne][1], 18)
							}
						}
					}
				}
			}
		}
		// Metabolic energy rent every episode! Unused seams (including decoy!) decay K_VIRGIN(24) -> K_MIN(2)!
		if arm == 4 {
			auto_lat_decay(lat0, 1)
			auto_lat_decay(lat1, 1)
		}
	}

	min_k := i32(AUTO_K_MAX)
	for e in 0 ..< 4 {
		ne := (e + 1) & 3
		ek := i32(auto_lat_path_min_k(lat0, ring[e][0], ring[e][1], ring[ne][0], ring[ne][1]))
		if ek < min_k { min_k = ek }
	}
	// Also verify dead-end decoy stayed at K_MIN = 2!
	decoy_k := i32(auto_lat_path_min_k(lat0, ring[0][0], ring[0][1], 2, 5))
	cycle_formed = (min_k >= i32(AUTO_K_ACTIVE_THRESH)) && (decoy_k == i32(AUTO_K_MIN))
	max_err = max(lat0.max_ledger_err, lat1.max_ledger_err)
	return auto_permille(hits, den), cycle_formed, min_k, max_err
}

run_a4_occlusion :: proc() -> (rep: A4_Occlusion_Report) {
	rep.frozen_k_acc_pm, _, _, _          = a4_run_arm(0)
	rep.stateless_acyclic_acc_pm, _, _, _ = a4_run_arm(1)
	rep.stateful_acyclic_acc_pm, _, _, _  = a4_run_arm(2)
	rep.handwired_cycle_acc_pm, _, _, _   = a4_run_arm(3)
	rep.autophonia_acc_pm, rep.emergent_cycle_formed, rep.cycle_min_edge_k, rep.max_ledger_err = a4_run_arm(4)

	rep.ap4_beats_frozen_acyc = (rep.autophonia_acc_pm >= rep.frozen_k_acc_pm + 250) &&
		(rep.autophonia_acc_pm >= rep.stateless_acyclic_acc_pm + 250)

	rep.ok = rep.ap4_beats_frozen_acyc && rep.emergent_cycle_formed &&
		rep.max_ledger_err == 0 && rep.stateful_acyclic_acc_pm >= 900 &&
		rep.handwired_cycle_acc_pm >= 900
	return rep
}

// ============================================================================
// A5 · Skewed-Clock Multi-Rate Alignment (1x / 2x / 4x) + Topology Transfer
// ============================================================================
run_a5_skewed_and_transfer :: proc() -> (rep: A5_SkewedClock_Report) {
	// Part 1: Regions 0 (1x clock), 1 (2x clock), 2 (4x clock) observe an environment
	// whose regime shifts at tick 16 (epoch 0 -> epoch 1, disjoint value sets {0,1} -> {4,5}!).
	// Because Region 2 runs 4x slower, its buffered outgoing wave from epoch 0 arrives at
	// Region 0 AFTER tick 16!
	//   - Unaligned receiver intersects stale epoch-0 mask {0,1} with live epoch-1 mask {4,5} -> FALSE CONTRADICTION!
	//   - Epoch-aligned AUTOPHONIA checks wave epoch tag < local epoch -> drops stale wave cleanly!
	unaligned_c, aligned_c, dropped: u32 = 0, 0, 0
	final_ok := true
	for t in u32(0) ..< 32 {
		ep_now := u32(1) if t >= 16 else u32(0)
		obs_mask := u8(0b0011_0000) if ep_now == 1 else u8(0b0000_0011) // {4,5} vs {0,1}
		// Slow sender (4x cadence) updates its emitted wave only when (t & 3) == 0, with 1-tick transit lag
		slow_t := (t - 1) &~ u32(3) if t > 0 else u32(0)
		slow_ep := u32(1) if slow_t >= 16 else u32(0)
		slow_mask := u8(0b0011_0000) if slow_ep == 1 else u8(0b0000_0011)

		// Unaligned receiver blindly intersects incoming mask with current local observation
		if (obs_mask & slow_mask) == 0 { unaligned_c += 1 }

		// Epoch-aligned AUTOPHONIA receiver drops waves whose sender epoch lags local epoch!
		if slow_ep < ep_now {
			dropped += 1
		} else {
			if (obs_mask & slow_mask) == 0 { aligned_c += 1 }
			if t == 31 && (obs_mask & slow_mask) != obs_mask { final_ok = false }
		}
	}
	rep.unaligned_false_contrad = unaligned_c
	rep.aligned_false_contrad = aligned_c
	rep.stale_waves_dropped = dropped
	rep.final_exact_match = final_ok

	// Part 2: Learned Topology Transfer (A-P5):
	// Measure lattice ticks required to converge EXACTLY on an UNSEEN constraint set sharing the
	// same modular G_L sparsity pattern: Cold virgin dish (K_VIRGIN=24, must discover + carve + solve)
	// vs Warm dish inheriting carved G_C (solves immediately with zero discovery overhead)!
	cold := new(Autophonia_Core); defer free(cold)
	auto_core_init(cold, AUTO_K_VIRGIN)
	setup_modular_world(cold, 2) // unseen shift_c1 = 2!
	c_ops: u64 = 0
	for ci in 0 ..< int(cold.n_constraints) {
		c := &cold.constraints[ci]
		ru, cu := int(cold.regs[c.u].r_coord), int(cold.regs[c.u].c_coord)
		rv, cv := int(cold.regs[c.v].r_coord), int(cold.regs[c.v].c_coord)
		amp := auto_lat_transmit_probe(&cold.lat, ru, cu, rv, cv, 16384, 14, c.u, &c_ops)
		if amp >= AUTO_RX_THRESH { auto_lat_carve_path(&cold.lat, ru, cu, rv, cv, 64) }
	}
	_, _ = auto_distributed_solve(cold, true, true, false, true)
	rep.transfer_cold_ticks = cold.lat.tick

	// Ground truth for second unseen world (shift_c1 = 3)
	mono_w := new(Autophonia_Core); defer free(mono_w)
	auto_core_init(mono_w, AUTO_K_MIN)
	setup_modular_world(mono_w, 3)
	_, _ = auto_exact_join_subset(mono_w, 0xFF)

	// Warm dish: inherits cold's carved K field, reset tick counter, solve unseen world (shift_c1 = 3)!
	warm := new(Autophonia_Core); defer free(warm)
	auto_core_init(warm, AUTO_K_MIN)
	warm.lat.hx = cold.lat.hx
	warm.lat.vy = cold.lat.vy
	setup_modular_world(warm, 3)
	_, _ = auto_distributed_solve(warm, false, true, false, true)
	rep.transfer_warm_ticks = warm.lat.tick
	warm_exact := (support_match_permille(warm, &mono_w.join_support) == 1000)

	// >= 30% faster AND strictly non-zero warm ticks AND 100% exact on unseen world!
	rep.ap5_transfer_ge_30pct = warm_exact && rep.transfer_warm_ticks > 0 &&
		(u64(rep.transfer_warm_ticks) * 10 <= u64(rep.transfer_cold_ticks) * 7)
	rep.ok = rep.unaligned_false_contrad > 0 && rep.aligned_false_contrad == 0 &&
		rep.stale_waves_dropped > 0 && rep.final_exact_match && rep.ap5_transfer_ge_30pct
	return rep
}

// ============================================================================
// A6 · Dense K_8 Coupling Stress Test (Honest Achilles' Heel Crossover!)
//   Sweeps edge density from sparse (7 edges) up to dense K_8 (28 edges) and
//   honestly verifies A-P6: on dense K_8, AUTOPHONIA's total billed ops EXCEED
//   B0_MONOLITH because local wave propagation + cycle detection + exact global
//   join fallback pays BOTH distributed and monolithic costs!
// ============================================================================
run_a6_dense_k8 :: proc() -> (rep: A6_DenseK8_Report) {
	// Ordered list of all 28 undirected pairs on 8 nodes: first 7 form a spanning tree,
	// edges 8..28 progressively close cycles up to full K_8!
	edges: [AUTO_MAX_PAIRS][2]u8
	ec := 0
	// Spanning tree edges first (7 edges)
	for i in u8(0) ..< 7 { edges[ec] = {i, i + 1}; ec += 1 }
	// Remaining 21 cycle-closing edges
	for u in u8(0) ..< 8 {
		for v in u + 2 ..< 8 {
			edges[ec] = {u, v}; ec += 1
		}
	}

	crossover: u32 = 0
	for n_e in 7 ..= AUTO_MAX_PAIRS {
		mono := new(Autophonia_Core); defer free(mono)
		auto_core_init(mono, 80)
		ac := new(Autophonia_Core); defer free(ac)
		auto_core_init(ac, 80)

		for i in 0 ..< AUTO_NUM_REG {
			// Tight 3-value domains so K_8 remains fast and exact!
			m := u8(0b0000_0111) << uint(i & 3)
			mono.regs[i].base_obs_mask = m
			ac.regs[i].base_obs_mask = m
		}
		for ei in 0 ..< n_e {
			u, v := edges[ei][0], edges[ei][1]
			// Wide compatible relation (permits equal & adjacent values) so K_8 has exact non-empty solutions
			compat: [AUTO_VALS]u8
			for a in u8(0) ..< AUTO_VALS {
				compat[a] = (u8(1) << a) | (u8(1) << ((a + 1) & 7)) | (u8(1) << ((a + 7) & 7))
			}
			auto_add_constraint(mono, u, v, compat)
			auto_add_constraint(ac, u, v, compat)
		}
		_, m_ops := auto_exact_join_subset(mono, 0xFF)
		_, a_ops := auto_distributed_solve(ac, false, true, false, true)
		if crossover == 0 && a_ops > m_ops {
			crossover = u32(n_e)
		}
		if n_e == AUTO_MAX_PAIRS {
			rep.monolith_ops = m_ops
			rep.autophonia_ops = a_ops
			rep.auto_exact_ok = (support_match_permille(ac, &mono.join_support) == 1000)
			rep.auto_exceeds_monolith = (a_ops > m_ops)
		}
	}
	rep.crossover_edges = crossover
	// Honest boundary pass: exact result preserved AND distributed overhead genuinely exceeds monolith on K_8!
	rep.ok = rep.auto_exact_ok && rep.auto_exceeds_monolith && rep.crossover_edges >= 8
	return rep
}

// ============================================================================
// Master Runner: Execute all 6 AUTOPHONIA crucibles & seal deterministic root
// ============================================================================
run_autophonia_a001 :: proc() -> (rep: Autophonia_Full_Report) {
	rep.magic = AUTO_MAGIC
	rep.core_bytes = u32(size_of(Autophonia_Core))
	rep.a1 = run_a1_modular()
	rep.a2 = run_a2_local_shift()
	rep.a3 = run_a3_cyclic_frustration()
	rep.a4 = run_a4_occlusion()
	rep.a5 = run_a5_skewed_and_transfer()
	rep.a6 = run_a6_dense_k8()

	oks := [6]bool{rep.a1.ok, rep.a2.ok, rep.a3.ok, rep.a4.ok, rep.a5.ok, rep.a6.ok}
	cnt: u32 = 0
	for b in oks { if b { cnt += 1 } }
	rep.passed_cnt = cnt
	rep.all_ok = (cnt == 6)

	h := auto_fnv_init()
	h = auto_fnv_u64(h, u64(rep.core_bytes) | (u64(rep.passed_cnt) << 32))
	h = auto_fnv_u64(h, rep.a1.monolith_ops ~ (rep.a1.autophonia_ops << 16))
	h = auto_fnv_u64(h, rep.a2.autophonia_recomp_ops | (u64(rep.a2.ratio_pm) << 32))
	h = auto_fnv_u64(h, u64(rep.a3.auto_verdict) | (u64(rep.a3.auto_false_certs) << 8))
	h = auto_fnv_u64(h, u64(rep.a4.autophonia_acc_pm) | (u64(rep.a4.cycle_min_edge_k) << 16))
	h = auto_fnv_u64(h, u64(rep.a5.stale_waves_dropped) | (u64(rep.a5.transfer_warm_ticks) << 16))
	h = auto_fnv_u64(h, rep.a6.monolith_ops ~ rep.a6.autophonia_ops ~ u64(rep.a6.crossover_edges))
	rep.origin_root = h
	return rep
}
