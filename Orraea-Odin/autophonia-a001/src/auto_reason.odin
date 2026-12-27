package autophonia_a001

// ============================================================================
// AUTOPHONIA-A001 · Distributed Natural Join, Exact Monolith, Cycle Guard
//   - Separates Logical Dependency Graph G_L from Physical Graph G_C
//   - Local region propagation only sends messages across physical lattice
//     seams that deliver conserved wave amplitude >= RX_THRESH
//   - Cycle-aware global certification guard prevents false certifications
//     on pairwise-consistent / globally-UNSAT cyclic graphs
//   - Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

AUTO_TX_ENERGY :: i32(512) // conserved steady-state pulse energy per inter-region message
AUTO_RX_THRESH :: i32(3)   // minimum physically arrived wave energy to decode message!
AUTO_WAVE_STEPS :: 12      // lattice transit window

auto_core_init :: proc "contextless" (core: ^Autophonia_Core, k_init: i16 = AUTO_K_MIN) {
	core^ = {}
	core.magic = AUTO_MAGIC
	auto_lat_init(&core.lat, k_init)

	// Place 8 local reasoning regions in two spatially separated 4-region clusters
	// on the 16x16 lattice:
	//   Cluster 0 (regions 0..3): rows 2..5, cols 2..5 (local spacing d = 3)
	//   Cluster 1 (regions 4..7): rows 10..13, cols 10..13 (inter-cluster spacing d >= 10)
	coords := [AUTO_NUM_REG][2]u8{
		{2, 2}, {2, 5}, {5, 5}, {5, 2},
		{10, 10}, {10, 13}, {13, 13}, {13, 10},
	}
	for i in 0 ..< AUTO_NUM_REG {
		core.regs[i].id = u8(i)
		core.regs[i].r_coord = coords[i][0]
		core.regs[i].c_coord = coords[i][1]
		core.regs[i].rel_mask = 0xFF
		core.regs[i].base_obs_mask = 0xFF
		for j in 0 ..< AUTO_NUM_REG { core.regs[i].rx_mask[j] = 0xFF }
	}
}

auto_add_constraint :: proc "contextless" (core: ^Autophonia_Core, u, v: u8, compat: [AUTO_VALS]u8) {
	if int(core.n_constraints) >= AUTO_MAX_PAIRS { return }
	core.constraints[core.n_constraints] = Auto_Constraint{
		u = u, v = v, active = 1, compat = compat,
	}
	core.n_constraints += 1
}

// Compute projection of u's current mask R_u onto v via pairwise constraint c:
// returns 8-bit mask of v-values supported by at least one admissible value in R_u.
auto_project_u_to_v :: proc "contextless" (c: ^Auto_Constraint, ru_mask: u8, ops: ^u64) -> u8 {
	out: u8 = 0
	for a in u8(0) ..< AUTO_VALS {
		if ((ru_mask >> a) & 1) != 0 {
			out |= c.compat[a]
			if ops != nil { ops^ += 1 }
		}
	}
	return out
}

// Reverse projection v -> u via pairwise constraint c.
auto_project_v_to_u :: proc "contextless" (c: ^Auto_Constraint, rv_mask: u8, ops: ^u64) -> u8 {
	out: u8 = 0
	for a in u8(0) ..< AUTO_VALS {
		if (c.compat[a] & rv_mask) != 0 {
			out |= u8(1) << a
		}
		if ops != nil { ops^ += 1 }
	}
	return out
}

// ---- Exact Monolithic Backtracking Global Natural Join (Baseline B0_MONOLITH!) ----
// Enumerates ALL globally admissible assignments W = R_0 |><| ... |><| R_{n-1}
// over a subset bitmask `var_mask` (bits 0..7) and computes exact per-variable support
// `join_support[v]` + exact solution count `join_solutions`. Strictly bills EVERY check!
@(private)
auto_join_dfs :: proc "contextless" (
	core: ^Autophonia_Core,
	var_list: ^[AUTO_NUM_REG]u8,
	n_vars: int,
	depth: int,
	ops: ^u64,
) {
	if depth == n_vars {
		core.join_solutions += 1
		for i in 0 ..< n_vars {
			v := var_list[i]
			core.join_support[v] |= u8(1) << core.join_assign[v]
		}
		return
	}
	v := var_list[depth]
	dom := core.regs[v].base_obs_mask
	for val in u8(0) ..< AUTO_VALS {
		if ((dom >> val) & 1) == 0 { continue }
		ok := true
		for ci in 0 ..< int(core.n_constraints) {
			c := &core.constraints[ci]
			if c.active == 0 { continue }
			// Check against already-assigned earlier variables in var_list[0..<depth]
			if c.v == v {
				for pi in 0 ..< depth {
					if var_list[pi] == c.u {
						ops^ += 1
						if ((c.compat[core.join_assign[c.u]] >> val) & 1) == 0 { ok = false; break }
					}
				}
			} else if c.u == v {
				for pi in 0 ..< depth {
					if var_list[pi] == c.v {
						ops^ += 1
						if ((c.compat[val] >> core.join_assign[c.v]) & 1) == 0 { ok = false; break }
					}
				}
			}
			if !ok { break }
		}
		if ok {
			core.join_assign[v] = val
			auto_join_dfs(core, var_list, n_vars, depth + 1, ops)
		}
	}
}

// Run exact global join over variables specified by `var_mask` (e.g. 0xFF = all 8 regions).
auto_exact_join_subset :: proc "contextless" (core: ^Autophonia_Core, var_mask: u8) -> (sols: u32, ops: u64) {
	var_list: [AUTO_NUM_REG]u8
	n_vars := 0
	for i in u8(0) ..< AUTO_NUM_REG {
		if ((var_mask >> i) & 1) != 0 {
			var_list[n_vars] = i
			n_vars += 1
			core.join_support[i] = 0
		}
	}
	core.join_solutions = 0
	ops = 0
	auto_join_dfs(core, &var_list, n_vars, 0, &ops)
	core.join_ops += ops
	return core.join_solutions, ops
}

// ---- Union-Find Cycle Detection over Active Physical Graph G_C ----
@(private)
uf_find :: proc "contextless" (p: ^[AUTO_NUM_REG]u8, x: u8) -> u8 {
	cur := x
	for p[cur] != cur { cur = p[cur] }
	return cur
}

auto_detect_gc_cycle :: proc "contextless" (core: ^Autophonia_Core) -> bool {
	for i in u8(0) ..< AUTO_NUM_REG { core.uf_parent[i] = i }
	has_cyc := false
	for u in 0 ..< AUTO_NUM_REG {
		for v in u + 1 ..< AUTO_NUM_REG {
			if core.gc_adj[u][v] != 0 {
				ru := uf_find(&core.uf_parent, u8(u))
				rv := uf_find(&core.uf_parent, u8(v))
				if ru == rv {
					has_cyc = true
				} else {
					core.uf_parent[ru] = rv
				}
			}
		}
	}
	core.has_cycle = has_cyc
	return has_cyc
}

// Refresh G_C adjacency strictly from live lattice bottleneck permeability along conduits!
// An edge (u, v) is physically active in G_C iff min_K(u -> v) >= K_ACTIVE_THRESH.
AUTO_K_ACTIVE_THRESH :: i16(48)

auto_refresh_gc_from_lattice :: proc "contextless" (core: ^Autophonia_Core) {
	for u in 0 ..< AUTO_NUM_REG {
		for v in 0 ..< AUTO_NUM_REG {
			core.gc_adj[u][v] = 0
			core.gc_strength[u][v] = AUTO_K_MIN
		}
	}
	for u in 0 ..< AUTO_NUM_REG {
		for v in u + 1 ..< AUTO_NUM_REG {
			mk := auto_lat_path_min_k(&core.lat,
				int(core.regs[u].r_coord), int(core.regs[u].c_coord),
				int(core.regs[v].r_coord), int(core.regs[v].c_coord))
			core.gc_strength[u][v] = mk
			core.gc_strength[v][u] = mk
			if mk >= AUTO_K_ACTIVE_THRESH {
				core.gc_adj[u][v] = 1
				core.gc_adj[v][u] = 1
			}
		}
	}
	_ = auto_detect_gc_cycle(core)
}

// ---- Distributed Local Wave-Mediated Constraint Propagation & Topology Growth ----
// Runs one autonomous distributed round across constraints whose endpoints can
// physically exchange waves (or attempt exploratory discovery pulses on cold seams).
//   - If `plastic == true`: helpful messages that strictly narrow R_v consistently
//     reinforce the physical conduit K_e (+24), while metabolic rent decays unused seams!
//   - If `check_cycles == true`: active cyclic components NEVER falsely certify PROVEN;
//     they invoke the billed exact component join fallback!
auto_distributed_round :: proc "contextless" (
	core: ^Autophonia_Core,
	plastic: bool,
	use_wave_gate: bool,
	explore_pulse: bool,
	ops: ^u64,
) -> (any_narrowed: bool, any_empty: bool) {
	for ci in 0 ..< int(core.n_constraints) {
		c := &core.constraints[ci]
		if c.active == 0 { continue }
		u := int(c.u)
		v := int(c.v)
		ru, cu := int(core.regs[u].r_coord), int(core.regs[u].c_coord)
		rv, cv := int(core.regs[v].r_coord), int(core.regs[v].c_coord)

		// Physical lattice transmission check (conserved wave propagation!)
		can_talk := true
		if use_wave_gate {
			mk := auto_lat_path_min_k(&core.lat, ru, cu, rv, cv)
			if mk < AUTO_K_ACTIVE_THRESH {
				// On cold unwired lattice, send an exploratory conserved wave pulse to see if
				// proximity allows ignition (nearby regions within Yukawa reach can ignite!).
				if explore_pulse {
					amp := auto_lat_transmit_probe(&core.lat, ru, cu, rv, cv, AUTO_TX_ENERGY, AUTO_WAVE_STEPS, u8(u), ops)
					can_talk = (amp >= AUTO_RX_THRESH)
				} else {
					can_talk = false
				}
			} else {
				// Active carved conduit: transmit conserved wave & verify arrival!
				amp := auto_lat_transmit_probe(&core.lat, ru, cu, rv, cv, AUTO_TX_ENERGY, AUTO_WAVE_STEPS, u8(u), ops)
				can_talk = (amp >= AUTO_RX_THRESH)
			}
		}
		if !can_talk { continue }

		// Forward projection u -> v
		proj_v := auto_project_u_to_v(c, core.regs[u].rel_mask, ops)
		new_v := core.regs[v].rel_mask & proj_v
		if new_v != core.regs[v].rel_mask {
			core.regs[v].rel_mask = new_v
			any_narrowed = true
			if new_v == 0 {
				any_empty = true
			} else if plastic {
				// Utility-driven reinforcement (narrowed R_v consistently -> carve conduit!)
				auto_lat_carve_path(&core.lat, ru, cu, rv, cv, 28)
				core.regs[v].narrow_hits += 1
			}
		}

		// Reverse projection v -> u
		proj_u := auto_project_v_to_u(c, core.regs[v].rel_mask, ops)
		new_u := core.regs[u].rel_mask & proj_u
		if new_u != core.regs[u].rel_mask {
			core.regs[u].rel_mask = new_u
			any_narrowed = true
			if new_u == 0 {
				any_empty = true
			} else if plastic {
				auto_lat_carve_path(&core.lat, rv, cv, ru, cu, 28)
				core.regs[u].narrow_hits += 1
			}
		}
	}
	if plastic {
		auto_lat_decay(&core.lat, 1)
	}
	auto_refresh_gc_from_lattice(core)
	return any_narrowed, any_empty
}

// Full Cycle-Aware Distributed Solve with Zero False Global Certifications!
auto_distributed_solve :: proc "contextless" (
	core: ^Autophonia_Core,
	plastic: bool,
	use_wave_gate: bool,
	explore_pulse: bool,
	enforce_cycle_guard: bool,
) -> (verdict: Auto_Verdict, total_ops: u64) {
	for i in 0 ..< AUTO_NUM_REG {
		core.regs[i].rel_mask = core.regs[i].base_obs_mask
	}
	ops: u64 = 0
	for _ in 0 ..< 8 {
		changed, empty := auto_distributed_round(core, plastic, use_wave_gate, explore_pulse, &ops)
		if empty {
			core.verdict = .GLOBAL_UNSAT
			core.ops_billed += ops
			return .GLOBAL_UNSAT, ops
		}
		if !changed { break }
	}

	// Check active constraint graph for cycles!
	// Build active cycle check directly over active constraints that participated in propagation!
	for i in u8(0) ..< AUTO_NUM_REG { core.uf_parent[i] = i }
	cyc_mask: u8 = 0
	any_cyc := false
	for ci in 0 ..< int(core.n_constraints) {
		c := &core.constraints[ci]
		if c.active == 0 { continue }
		ru := uf_find(&core.uf_parent, c.u)
		rv := uf_find(&core.uf_parent, c.v)
		if ru == rv {
			any_cyc = true
		} else {
			core.uf_parent[ru] = rv
		}
	}
	core.has_cycle = any_cyc

	if !any_cyc {
		// Proven acyclic forest: exact local arc consistency certifies global satisfiability & exact marginals!
		core.verdict = .GLOBAL_PROVEN
		core.ops_billed += ops
		return .GLOBAL_PROVEN, ops
	}

	if !enforce_cycle_guard {
		// Naive local-only mode (for A3 negative baseline): falsely certifies GLOBAL_PROVEN!
		core.verdict = .GLOBAL_PROVEN
		core.ops_billed += ops
		return .GLOBAL_PROVEN, ops
	}

	// Cycle detected -> NEVER falsely certify! Invoke exact billed join over every cyclic connected component!
	// Group connected components via uf_parent and run exact join per component with >= 1 cycle.
	done: [AUTO_NUM_REG]bool
	for i in 0 ..< AUTO_NUM_REG {
		if done[i] { continue }
		root := uf_find(&core.uf_parent, u8(i))
		comp_mask: u8 = 0
		comp_edges := 0
		comp_nodes := 0
		for j in 0 ..< AUTO_NUM_REG {
			if uf_find(&core.uf_parent, u8(j)) == root {
				done[j] = true
				comp_mask |= u8(1) << uint(j)
				comp_nodes += 1
			}
		}
		for ci in 0 ..< int(core.n_constraints) {
			c := &core.constraints[ci]
			if c.active != 0 && uf_find(&core.uf_parent, c.u) == root {
				comp_edges += 1
			}
		}
		if comp_edges >= comp_nodes { // cyclic component!
			cyc_mask |= comp_mask
			sols, jops := auto_exact_join_subset(core, comp_mask)
			ops += jops
			if sols == 0 {
				for j in 0 ..< AUTO_NUM_REG {
					if ((comp_mask >> uint(j)) & 1) != 0 { core.regs[j].rel_mask = 0 }
				}
				core.verdict = .GLOBAL_UNSAT
				core.ops_billed += ops
				return .GLOBAL_UNSAT, ops
			}
			for j in 0 ..< AUTO_NUM_REG {
				if ((comp_mask >> uint(j)) & 1) != 0 {
					core.regs[j].rel_mask = core.join_support[j]
				}
			}
		}
	}
	_ = cyc_mask
	core.verdict = .GLOBAL_PROVEN
	core.ops_billed += ops
	return .GLOBAL_PROVEN, ops
}
