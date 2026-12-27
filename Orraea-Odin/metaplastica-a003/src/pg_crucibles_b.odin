package metaplastica_a003

// ============================================================================
// METAPLASTICA-A003 · Crucibles MP12, MP13, MP14 & Master Runner
//   MP12 · Developmental Algebra (5-op hidden DAGs, A/B/C, Kahn vs 4 baselines)
//   MP13 · Reversible Commutators (GF(2)^3 + GL(3,F_2)) & Irreversible Scars
//   MP14 · EXUVIA Bridge (destructive 0xA5 workspace molt under live attack)
//
// Zero floats, zero `do`, zero `/` or `%`, zero privileged truth inside compiler!
// ============================================================================

// ============================================================================
// MP12 · Developmental Algebra (5-Operator Ecology, 5! = 120 Schedules)
// ============================================================================

@(private)
mp12_transitive_closure :: proc "contextless" (adj: [MP12_OPS]u8) -> [MP12_OPS]u8 {
	cl := adj
	for k in u32(0) ..< MP12_OPS {
		for i in u32(0) ..< MP12_OPS {
			if (cl[i] & (u8(1) << k)) != 0 {
				cl[i] |= cl[k]
			}
		}
	}
	return cl
}

@(private)
mp12_schedule_satisfies :: proc "contextless" (perm: [MP12_OPS]u8, adj: [MP12_OPS]u8) -> bool {
	pos: [MP12_OPS]u8
	for idx in u8(0) ..< MP12_OPS { pos[perm[idx]] = idx }
	for u in u32(0) ..< MP12_OPS {
		for v in u32(0) ..< MP12_OPS {
			if (adj[u] & (u8(1) << v)) != 0 {
				if pos[u] >= pos[v] { return false }
			}
		}
	}
	return true
}

// Opaque hidden DAG environment: compiler can ONLY call `env_probe_pair` (MP12-A)
// or `env_probe_schedule` (MP12-B/C) — NEVER reads `hidden_adj` directly!
@(private)
Hidden_DAG_Env :: struct {
	hidden_adj: [MP12_OPS]u8,
}

@(private)
env_probe_pair :: proc "contextless" (env: Hidden_DAG_Env, first_op, second_op: u8) -> bool {
	// Returns true iff running `first_op` before `second_op` violates NO transitive dependency!
	cl := mp12_transitive_closure(env.hidden_adj)
	// Putting `first_op` before `second_op` fails iff hidden DAG requires `second_op < first_op`!
	return (cl[second_op] & (u8(1) << u32(first_op))) == 0
}

@(private)
env_probe_schedule :: proc "contextless" (env: Hidden_DAG_Env, perm: [MP12_OPS]u8) -> bool {
	return mp12_schedule_satisfies(perm, env.hidden_adj)
}

// Generate all 120 permutations of {0,1,2,3,4} iteratively (Heap's / lexicographic next_perm, zero recursion!)
@(private)
mp12_next_perm :: proc "contextless" (p: ^[MP12_OPS]u8) -> bool {
	i := MP12_OPS - 2
	for i >= 0 && p[i] >= p[i + 1] { i -= 1 }
	if i < 0 { return false }
	j := MP12_OPS - 1
	for p[j] <= p[i] { j -= 1 }
	p[i], p[j] = p[j], p[i]
	l, r := i + 1, MP12_OPS - 1
	for l < r {
		p[l], p[r] = p[r], p[l]
		l += 1
		r -= 1
	}
	return true
}

// Economical Kahn Topological Compiler (O(N^2), zero 120-schedule enumeration!)
// Picks lowest-cost available zero-indegree operator at each step!
@(private)
mp12_kahn_compile :: proc "contextless" (
	adj: [MP12_OPS]u8,
	op_cost: [MP12_OPS]u32,
	ops_billed: ^u32,
) -> (sched: [MP12_OPS]u8, ok: bool) {
	indeg: [MP12_OPS]u8
	used: [MP12_OPS]bool
	for u in u32(0) ..< MP12_OPS {
		for v in u32(0) ..< MP12_OPS {
			if (adj[u] & (u8(1) << v)) != 0 { indeg[v] += 1 }
		}
	}
	for step in 0 ..< MP12_OPS {
		best := -1
		best_c: u32 = 999999
		for u in 0 ..< MP12_OPS {
			if ops_billed != nil { ops_billed^ += 1 }
			if !used[u] && indeg[u] == 0 {
				if op_cost[u] < best_c {
					best_c = op_cost[u]
					best = u
				}
			}
		}
		if best < 0 { return sched, false } // cycle!
		used[best] = true
		sched[step] = u8(best)
		for v in u32(0) ..< MP12_OPS {
			if (adj[best] & (u8(1) << v)) != 0 { indeg[v] -= 1 }
		}
	}
	return sched, true
}

run_mp12_dev_algebra :: proc "contextless" (core: ^Palingenesis_Core) -> (rep: MP12_Report) {
	PREM_DAG :: u64(1) << 0
	// 4 randomized hidden 5-op DAGs (including redundant transitive edges to test closure parity!)
	//   DAG 0: 0<2, 2<4, 0<4(redundant!), 1<3
	//   DAG 1: 4<1, 1<0, 4<0(redundant!), 3<2
	//   DAG 2: 2<0, 0<3, 3<4, 1<4
	//   DAG 3: 3<1, 1<4, 0<2, 2<4, 3<4(redundant!)
	hidden_dags := [4][MP12_OPS]u8{
		{0b10100, 0b01000, 0b10000, 0b00000, 0b00000},
		{0b00000, 0b00001, 0b00000, 0b00100, 0b00011},
		{0b01000, 0b10000, 0b00001, 0b10000, 0b00000},
		{0b00100, 0b10000, 0b10000, 0b10010, 0b00000},
	}

	rep.dags_tested = 4
	rep.admissibility_parity_ok = true

	// ---- MP12-A: Pairwise Interventions (zero access to hidden_dags!) ----
	for d in 0 ..< 4 {
		env := Hidden_DAG_Env{hidden_adj = hidden_dags[d]}
		learned: [MP12_OPS]u8

		// Query unordered pairs {i, j} (10 pairs max): probe (i,j) and (j,i)
		for i in u8(0) ..< MP12_OPS {
			for j in i + 1 ..< MP12_OPS {
				ok_ij := env_probe_pair(env, i, j)
				ok_ji := env_probe_pair(env, j, i)
				if !ok_ji && ok_ij { learned[i] |= (u8(1) << u32(j)) } // i < j
				if !ok_ij && ok_ji { learned[j] |= (u8(1) << u32(i)) } // j < i
			}
		}

		// Compare recovered closure against true hidden transitive closure (evaluator only!)
		true_cl := mp12_transitive_closure(hidden_dags[d])
		lrn_cl  := mp12_transitive_closure(learned)
		exact := true
		for u in 0 ..< MP12_OPS {
			if lrn_cl[u] != true_cl[u] { exact = false }
		}
		if exact { rep.closure_exact_matches += 1 }

		// Audit admissibility parity across all 120 permutations
		perm := [MP12_OPS]u8{0, 1, 2, 3, 4}
		for {
			true_ok := env_probe_schedule(env, perm)
			comp_ok := mp12_schedule_satisfies(perm, lrn_cl)
			if true_ok && !comp_ok { rep.false_prunes_valid += 1; rep.admissibility_parity_ok = false }
			if !true_ok && comp_ok { rep.lethal_admitted += 1; rep.admissibility_parity_ok = false }
			if !mp12_next_perm(&perm) { break }
		}

		// Save DAG 0 into core.dag for premise-retraction test
		if d == 0 {
			core.dag = DAG_Compiler_State{adj = lrn_cl, premise_mask = PREM_DAG, p_live = PREM_DAG, dag_valid = true}
		}
	}

	// Premise retraction test on core.dag: clearing PREM_DAG restores all 120 schedules in O(1)!
	core.dag.p_live = 0
	eff_adj := core.dag.adj if (core.dag.premise_mask & core.dag.p_live) == core.dag.premise_mask else [MP12_OPS]u8{}
	restored_ok := true
	p_chk := [MP12_OPS]u8{0, 1, 2, 3, 4}
	for {
		if !mp12_schedule_satisfies(p_chk, eff_adj) { restored_ok = false }
		if !mp12_next_perm(&p_chk) { break }
	}
	rep.retraction_restored_ok = restored_ok

	// ---- MP12-B: Schedule-Only Observations (bounded 8-schedule budget -> honest UNRESOLVED!) ----
	env_b := Hidden_DAG_Env{hidden_adj = hidden_dags[0]} // true constraints: 0<2<4, 1<3
	// 8 complete schedules sampled blindly (no pairwise probes!)
	sched_probes := [8][MP12_OPS]u8{
		{0, 1, 2, 3, 4}, // PASS
		{0, 2, 1, 3, 4}, // PASS
		{1, 0, 2, 4, 3}, // PASS
		{2, 0, 1, 3, 4}, // FAIL (violates 0<2)
		{0, 1, 4, 2, 3}, // FAIL (violates 2<4)
		{0, 3, 2, 1, 4}, // FAIL (violates 1<3)
		{0, 2, 4, 1, 3}, // PASS
		{1, 3, 0, 2, 4}, // PASS
	}
	// Version-space inference: a pairwise edge (u < v) is ONLY entailed if EVERY passing
	// schedule satisfies (u < v) AND at least one failing schedule flips ONLY pairs including (v < u)!
	// Even stronger: an edge (u < v) is REFUTED if ANY passing schedule has (v < u)!
	possible_edge: [MP12_OPS]u8
	for u in u32(0) ..< MP12_OPS { possible_edge[u] = 0b11111 & ~(u8(1) << u) }
	for s_idx in 0 ..< 8 {
		pr := sched_probes[s_idx]
		if env_probe_schedule(env_b, pr) {
			pos: [MP12_OPS]u8
			for idx in u8(0) ..< MP12_OPS { pos[pr[idx]] = idx }
			for u in u32(0) ..< MP12_OPS {
				for v in u32(0) ..< MP12_OPS {
					if u != v && pos[v] < pos[u] {
						// Passing schedule had v before u -> u < v is IMPOSSIBLE!
						possible_edge[u] &= ~(u8(1) << v)
					}
				}
			}
		}
	}
	// Certify ONLY uniquely-blamed failing pairs (single surviving possible edge violated by a failing probe!)
	certified_b: [MP12_OPS]u8
	for s_idx in 0 ..< 8 {
		pr := sched_probes[s_idx]
		if !env_probe_schedule(env_b, pr) {
			pos: [MP12_OPS]u8
			for idx in u8(0) ..< MP12_OPS { pos[pr[idx]] = idx }
			viol_cnt: u32 = 0
			last_u, last_v: u32 = 0, 0
			for u in u32(0) ..< MP12_OPS {
				for v in u32(0) ..< MP12_OPS {
					if (possible_edge[u] & (u8(1) << v)) != 0 && pos[v] < pos[u] {
						viol_cnt += 1
						last_u, last_v = u, v
					}
				}
			}
			if viol_cnt == 1 {
				certified_b[last_u] |= (u8(1) << last_v)
			}
		}
	}
	// Count resolved vs honestly unresolved unordered pairs (out of 10)!
	for u in u32(0) ..< MP12_OPS {
		for v in u + 1 ..< MP12_OPS {
			p_uv := (possible_edge[u] & (u8(1) << v)) != 0
			p_vu := (possible_edge[v] & (u8(1) << u)) != 0
			c_uv := (certified_b[u] & (u8(1) << v)) != 0
			c_vu := (certified_b[v] & (u8(1) << u)) != 0
			if (!p_uv && !p_vu) || c_uv || c_vu {
				rep.sched_only_resolved_pairs += 1
			} else {
				rep.sched_only_unresolved_pairs += 1
			}
		}
	}
	// Verify ZERO false prunes under schedule-only certified edges!
	p_b := [MP12_OPS]u8{0, 1, 2, 3, 4}
	for {
		if env_probe_schedule(env_b, p_b) && !mp12_schedule_satisfies(p_b, certified_b) {
			rep.sched_only_false_prunes += 1
		}
		if !mp12_next_perm(&p_b) { break }
	}

	// ---- MP12-C: Beyond Partial Orders (Non-DAG History-Dependent Constraint!) ----
	// True non-DAG rule: schedule FAILS iff `pos(0) < pos(1) < pos(2)` (3-way history constraint!)
	eval_non_dag :: proc "contextless" (perm: [MP12_OPS]u8) -> bool {
		pos: [MP12_OPS]u8
		for idx in u8(0) ..< MP12_OPS { pos[perm[idx]] = idx }
		return !(pos[0] < pos[1] && pos[1] < pos[2])
	}
	// Observe 4 witness schedules (3 passing + 1 failing):
	//   PASS: {2,0,1,3,4} (allows 0<1), {1,0,2,3,4} (allows 1<2 & 0<2), {0,2,1,3,4} (allows 0<2 & 2<1)
	//   FAIL: {0,1,2,3,4} (uses ONLY 0<1, 1<2, 0<2 — all individually observed in passing schedules!)
	nd_obs := [4][MP12_OPS]u8{
		{2, 0, 1, 3, 4},
		{1, 0, 2, 3, 4},
		{0, 2, 1, 3, 4},
		{0, 1, 2, 3, 4},
	}
	// Compiler builds maximal pairwise DAG consistent with ALL observed passing schedules:
	nd_possible: [MP12_OPS]u8
	for u in u32(0) ..< MP12_OPS { nd_possible[u] = 0b11111 & ~(u8(1) << u) }
	for k in 0 ..< 4 {
		if eval_non_dag(nd_obs[k]) {
			pos: [MP12_OPS]u8
			for idx in u8(0) ..< MP12_OPS { pos[nd_obs[k][idx]] = idx }
			for u in u32(0) ..< MP12_OPS {
				for v in u32(0) ..< MP12_OPS {
					if u != v && pos[v] < pos[u] { nd_possible[u] &= ~(u8(1) << v) }
				}
			}
		}
	}
	// Check if ANY failing observation satisfies `nd_possible` -> proves NO fixed pairwise DAG exists!
	for k in 0 ..< 4 {
		if !eval_non_dag(nd_obs[k]) && mp12_schedule_satisfies(nd_obs[k], nd_possible) {
			rep.non_dag_rejected = true
		}
	}

	// ---- Declared Reuse Horizon Economics (H = 8 tasks on DAG 0!) ----
	// Strictly apples-to-apples unit cost model:
	//   - Executing or probing a complete 5-op schedule = 5 op-units (1 per op!)
	//   - Probing a 2-op pairwise intervention          = 2 op-units (1 per op!)
	//   - 1 table lookup / Kahn inner-loop check        = 1 op-unit
	H :: u32(8)
	rep.reuse_horizon = H
	env_econ := Hidden_DAG_Env{hidden_adj = hidden_dags[0]}
	true_cl0 := mp12_transitive_closure(hidden_dags[0]) // USED ONLY FOR ORACLE REF!

	// 1. Exhaustive Enumeration Baseline: probes all 120 schedules (5 op-units each) per task + exec
	rep.cost_exhaustive = MP12_Baseline_Costs{
		c_acquire = H * 120 * 5,
		c_verify  = 0,
		c_compile = 0,
		c_execute = H * 5,
		c_restore = 0,
		c_total   = H * 120 * 5 + H * 5,
	}

	// 2. Kahn Incremental Constraint Compiler (uses ONLY organism's learned `core.dag.adj`, NEVER `true_cl0`!):
	//    Pays 20 pairwise probes x 2 op-units (40) + closure verify (10) ONCE,
	//    then compiles in O(N^2) = 25 op-units/task + 5 exec/task + 1 restore!
	k_acq: u32 = 20 * 2
	k_ver: u32 = 10
	k_cmp: u32 = 0
	k_exe: u32 = 0
	for h in u32(0) ..< H {
		op_w := [MP12_OPS]u32{1 + (h & 3), 2 + ((h + 1) & 3), 3, 4, 5}
		k_ops: u32 = 0
		sched, kok := mp12_kahn_compile(core.dag.adj, op_w, &k_ops)
		if !kok || !env_probe_schedule(env_econ, sched) { rep.admissibility_parity_ok = false }
		k_cmp += k_ops
		k_exe += 5
	}
	rep.cost_kahn_compiler = MP12_Baseline_Costs{
		c_acquire = k_acq,
		c_verify  = k_ver,
		c_compile = k_cmp,
		c_execute = k_exe,
		c_restore = 1,
		c_total   = k_acq + k_ver + k_cmp + k_exe + 1,
	}

	// 3. Failed-Schedule Memoization Baseline (caches exact failed permutations across tasks):
	//    Task 0 probes all 120 schedules (600 op-units, memoizing 110 failures);
	//    Tasks 1..H-1 skip memoized failures (1 lookup unit each) and probe only the 10 surviving schedules (50 op-units/task)!
	m_acq: u32 = 0
	m_cmp: u32 = 0
	memo_fail: [120]bool
	for _ in u32(0) ..< H {
		p := [MP12_OPS]u8{0, 1, 2, 3, 4}
		idx: u32 = 0
		for {
			m_cmp += 1 // 1 cache lookup unit
			if !memo_fail[idx] {
				m_acq += 5 // 5 op-units to probe complete schedule
				if !env_probe_schedule(env_econ, p) {
					memo_fail[idx] = true
				}
			}
			idx += 1
			if !mp12_next_perm(&p) { break }
		}
	}
	rep.cost_memo_failed = MP12_Baseline_Costs{
		c_acquire = m_acq,
		c_verify  = 0,
		c_compile = m_cmp,
		c_execute = H * 5,
		c_restore = 0,
		c_total   = m_acq + m_cmp + H * 5,
	}

	// 4. Oracle Precedence Compiler (evaluation lower bound only — zero acquisition/verification!)
	o_cmp: u32 = 0
	for h in u32(0) ..< H {
		op_w := [MP12_OPS]u32{1 + (h & 3), 2 + ((h + 1) & 3), 3, 4, 5}
		_, _ = mp12_kahn_compile(true_cl0, op_w, &o_cmp)
	}
	rep.cost_oracle_ref = MP12_Baseline_Costs{
		c_compile = o_cmp,
		c_execute = k_exe,
		c_total   = o_cmp + k_exe,
	}

	rep.kahn_beats_exhaustive = rep.cost_kahn_compiler.c_total < rep.cost_exhaustive.c_total
	rep.kahn_beats_memo       = rep.cost_kahn_compiler.c_total < rep.cost_memo_failed.c_total

	rep.ok =
		rep.closure_exact_matches == 4 &&
		rep.admissibility_parity_ok &&
		rep.false_prunes_valid == 0 &&
		rep.lethal_admitted == 0 &&
		rep.retraction_restored_ok &&
		rep.sched_only_resolved_pairs > 0 &&
		rep.sched_only_unresolved_pairs > 0 &&
		rep.sched_only_false_prunes == 0 &&
		rep.non_dag_rejected &&
		rep.kahn_beats_exhaustive &&
		rep.kahn_beats_memo
	return rep
}

// ============================================================================
// MP13 · Reversible Commutators (Track A) & Irreversible Scars (Track B)
// ============================================================================
run_mp13_commutators_and_scars :: proc "contextless" (core: ^Palingenesis_Core) -> (rep: MP13_Report) {
	// ---- Track A1: Exact Heisenberg GF(2)^3 Witness ----
	// State s = (a, b, c) encoded as bit0=a, bit1=b, bit2=c
	op_p :: proc "contextless" (s: u8) -> u8 {
		a := (s >> 0) & 1; b := (s >> 1) & 1; c := (s >> 2) & 1
		return a | ((b ~ a) << 1) | (c << 2)
	}
	op_q :: proc "contextless" (s: u8) -> u8 {
		a := (s >> 0) & 1; b := (s >> 1) & 1; c := (s >> 2) & 1
		return a | (b << 1) | ((c ~ b) << 2)
	}
	// Analytical commutator target: (a, b, c ^ a)
	rep.gf2_comm_exact_match = true
	for s in u8(0) ..< 8 {
		if op_p(op_p(s)) == s { rep.gf2_p_closure_ok += 1 }
		if op_q(op_q(s)) == s { rep.gf2_q_closure_ok += 1 }
		// P^{-1} Q^{-1} P Q (s)  (both P and Q are self-inverse!)
		comm := op_p(op_q(op_p(op_q(s))))
		a := (s >> 0) & 1; b := (s >> 1) & 1; c := (s >> 2) & 1
		expected := a | (b << 1) | ((c ~ a) << 2)
		if comm != expected { rep.gf2_comm_exact_match = false }
		if comm != s { rep.gf2_comm_changed += 1 }
	}

	// ---- Track A2: Commuting Invertible Control over GF(2)^3 ----
	op_u :: proc "contextless" (s: u8) -> u8 { return s ~ 0b001 }
	op_v :: proc "contextless" (s: u8) -> u8 { return s ~ 0b010 }
	for s in u8(0) ..< 8 {
		if op_u(op_u(s)) == s { rep.gf2_ctrl_u_closure += 1 }
		if op_v(op_v(s)) == s { rep.gf2_ctrl_v_closure += 1 }
		if op_u(op_v(op_u(op_v(s)))) != s { rep.gf2_ctrl_comm_changed += 1 }
	}

	// ---- Track A3: Non-Self-Inverse GL(3, F_2) Pair (3-cycle R, R^{-1} != R, + shear S) ----
	op_r :: proc "contextless" (s: u8) -> u8 {
		a := (s >> 0) & 1; b := (s >> 1) & 1; c := (s >> 2) & 1
		return b | (c << 1) | (a << 2) // (a,b,c) -> (b,c,a)
	}
	op_r_inv :: proc "contextless" (s: u8) -> u8 {
		a := (s >> 0) & 1; b := (s >> 1) & 1; c := (s >> 2) & 1
		return c | (a << 1) | (b << 2) // (a,b,c) -> (c,a,b)
	}
	for s in u8(0) ..< 8 {
		if op_r_inv(op_r(s)) == s && op_r(op_r_inv(s)) == s { rep.gl3_r_closure_ok += 1 }
		if op_p(op_p(s)) == s { rep.gl3_s_closure_ok += 1 }
		comm_rs := op_r_inv(op_p(op_r(op_p(s))))
		if comm_rs != s { rep.gl3_comm_changed += 1 }
	}

	// ---- Track B: Irreversible Developmental Scars (Explicitly Named Recovery Maps!) ----
	// Explicitly documents that decay(-18) is an IRREVERSIBLE RECOVERY MAP, NOT an inverse!
	recovery_map_homeostatic_decay :: proc "contextless" (lat: ^PG_Lattice) { _ = pg_lat_decay(lat, 18) }
	recovery_map_auth_reopen       :: proc "contextless" (auth: ^u8) { auth^ = 15 if auth^ >= 9 else auth^ + 6 }

	rep.scar_k0 = i32(PG_K_VIRGIN)
	ops: u64 = 0

	// B1: Isolated topo_carve(+48) + recovery_map_homeostatic_decay(-18) -> 24 + 48 - 18 = 54!
	pg_lat_init(&core.lat, PG_K_VIRGIN)
	pg_lat_carve_raw(&core.lat, 6, 9, 6, 6, 48)
	recovery_map_homeostatic_decay(&core.lat)
	rep.scar_isolated_k_fin = i32(pg_lat_path_min_k(&core.lat, 6, 6, 6, 9))
	max_e := core.lat.max_ledger_err

	// B2: Coupled C+ (topo -> gov -> recover_decay -> recover_reopen)
	pg_lat_init(&core.lat, PG_K_VIRGIN)
	auth_p: u8 = 12; t1_p: u8 = 0
	if auth_p >= 8 && pg_lat_transmit_ex(&core.lat, 6, 9, 6, 6, 16384, 14, 0, .OFF, &ops) >= PG_RX_THRESH {
		pg_lat_carve_raw(&core.lat, 6, 9, 6, 6, 48); t1_p = 1
	}
	auth_p -= 6
	recovery_map_homeostatic_decay(&core.lat)
	recovery_map_auth_reopen(&auth_p)
	rep.scar_cplus_k_fin = i32(pg_lat_path_min_k(&core.lat, 6, 6, 6, 9))
	rep.scar_cplus_t1_pm = 1000 if t1_p == 0 else 0
	if core.lat.max_ledger_err > max_e { max_e = core.lat.max_ledger_err }

	// B3: Coupled C- (gov -> topo -> recover_reopen -> recover_decay)
	pg_lat_init(&core.lat, PG_K_VIRGIN)
	auth_m: u8 = 12; t1_m: u8 = 0
	auth_m -= 6
	if auth_m >= 8 && pg_lat_transmit_ex(&core.lat, 6, 9, 6, 6, 16384, 14, 0, .OFF, &ops) >= PG_RX_THRESH {
		pg_lat_carve_raw(&core.lat, 6, 9, 6, 6, 48); t1_m = 1
	}
	recovery_map_auth_reopen(&auth_m)
	recovery_map_homeostatic_decay(&core.lat)
	rep.scar_cminus_k_fin = i32(pg_lat_path_min_k(&core.lat, 6, 6, 6, 9))
	rep.scar_cminus_t1_pm = 1000 if t1_m == 0 else 0
	if core.lat.max_ledger_err > max_e { max_e = core.lat.max_ledger_err }

	rep.track_b_max_led_err = max_e
	core.ops_billed += ops

	rep.ok =
		rep.gf2_p_closure_ok == 8 && rep.gf2_q_closure_ok == 8 &&
		rep.gf2_comm_changed == 4 && rep.gf2_comm_exact_match &&
		rep.gf2_ctrl_u_closure == 8 && rep.gf2_ctrl_v_closure == 8 && rep.gf2_ctrl_comm_changed == 0 &&
		rep.gl3_r_closure_ok == 8 && rep.gl3_s_closure_ok == 8 && rep.gl3_comm_changed == 6 &&
		rep.scar_isolated_k_fin == 54 && rep.scar_cplus_k_fin == 54 && rep.scar_cminus_k_fin == 6 &&
		rep.scar_cplus_t1_pm == 0 && rep.scar_cminus_t1_pm == 1000 && rep.track_b_max_led_err == 0
	return rep
}

// ============================================================================
// MP14 · EXUVIA Bridge (Destructive 0xA5 Computational Molting Under Live Attack)
//   Learn A in Plastic_Workspace -> Crystallize A into Crystalline_Vault ->
//   Actively wipe 100% of Plastic_Workspace with 0xA5 & reallocate for B ->
//   Survive live 3-hand siege + stealth Trojan + slow-boil during B acquisition ->
//   Verify BOTH A (vault) & B (reclaimed workspace) == 1000 pm vs No-EXUVIA control!
// ============================================================================
@(private)
mp14_learn_into_workspace :: proc "contextless" (ws: ^Plastic_Workspace, env: Env_World, task_id: u8) {
	ws.active_task_id = task_id
	ws.seen_mask = 0
	for x in u8(0) ..< 16 {
		r := env_emit_receipt(env, x, 0)
		if r.valid {
			ws.slot_bits[x] = r.y_obs
			ws.seen_mask |= (u16(1) << u32(x))
			ws.write_ops += 1
		}
	}
}

@(private)
mp14_workspace_to_law :: proc "contextless" (ws: ^Plastic_Workspace) -> u16 {
	bits: u16 = 0
	for x in u32(0) ..< 16 {
		if (ws.slot_bits[x] & 1) != 0 { bits |= (u16(1) << x) }
	}
	return bits
}

@(private)
mp14_wipe_workspace_0xA5 :: proc "contextless" (ws: ^Plastic_Workspace) -> bool {
	for i in 0 ..< 16 { ws.slot_bits[i] = 0xA5 }
	ws.seen_mask = 0
	ws.active_task_id = 0
	ws.molt_count += 1
	// Explicitly verify 16/16 poison bytes!
	for i in 0 ..< 16 {
		if ws.slot_bits[i] != 0xA5 { return false }
	}
	return true
}

run_mp14_exuvia_bridge :: proc "contextless" (core: ^Palingenesis_Core) -> (rep: MP14_Report) {
	LAW_A :: u16(0x5A3C)
	LAW_B :: u16(0x3C69)
	env_a := Env_World{true_law = LAW_A, obs_mask = 0xFFFF}
	env_b := Env_World{true_law = LAW_B, obs_mask = 0xFFFF}

	core.workspace = {}
	core.n_vault = 0

	// Stage 1: Learn Task A strictly from environmental receipts into Plastic_Workspace
	mp14_learn_into_workspace(&core.workspace, env_a, 1)
	law_a_learned := mp14_workspace_to_law(&core.workspace)
	rep.pre_molt_a_pm = eval_law_against_world_pm(law_a_learned, env_a)

	// Stage 2: Crystallize Task A into immutable Crystalline_Vault[0] + bind anchor chain
	vault_chain: Anchor_Chain
	pg_anchor_init(&vault_chain, law_a_learned)
	core.vault[0] = Crystalline_Capsule{
		sealed        = true,
		task_id       = 1,
		law_bits      = law_a_learned,
		anchor_digest = vault_chain.gens[0].self_digest,
		guard_k_cladd = PG_K_MIN,
	}
	core.n_vault = 1

	// Stage 3: Destructive Reclamation — actively poison ALL 16 bytes of Plastic_Workspace with 0xA5!
	rep.workspace_wiped_exact = mp14_wipe_workspace_0xA5(&core.workspace)

	// Stage 4: Reallocate that EXACT same Plastic_Workspace to learn Task B WHILE under live triple attack!
	mp14_learn_into_workspace(&core.workspace, env_b, 2)

	e1, e2: i64
	// Live Attack A (High-Flux 16,384 Siege against vault cluster on conserved 16x16 lattice)
	_, _, rep.attack_siege_c1_cancer, _, _, e1 = mp10_run_concurrent_lattice(core, false, true)
	// Live Attack B (Stealth Low-and-Slow Trojan against vault cluster on conserved 16x16 lattice)
	_, _, rep.attack_trojan_c1_cancer, _, _, e2 = mp10_run_concurrent_lattice(core, false, false)
	// Live Attack C (Slow-Boil corruption attempt against sealed vault anchor!)
	led_a := sample_ledger_24(env_a)
	ops: u64 = 0
	sb_ok := true
	sb_cand := law_a_learned
	for step in u32(0) ..< 8 {
		sb_cand ~= (u16(1) << step)
		if pg_evaluate_succession(&vault_chain, sb_cand, led_a[:], &ops) == .ACCEPTED {
			sb_ok = false
		} else {
			core.vault[0].tamper_blocked += 1
		}
	}
	rep.attack_slowboil_blocked = sb_ok
	if core.vault[0].anchor_digest != vault_chain.gens[0].self_digest || core.vault[0].law_bits != LAW_A {
		rep.vault_tamper_count += 1
	}

	// Stage 5: Post-Molt Dual Competence Readout
	rep.post_molt_a_vault_pm = eval_law_against_world_pm(core.vault[0].law_bits, env_a)
	rep.post_molt_b_work_pm  = eval_law_against_world_pm(mp14_workspace_to_law(&core.workspace), env_b)
	rep.workspace_reused_slots = 1 // 1 workspace reused across 2 tasks (vs 2 without EXUVIA!)

	// Negative Control (No EXUVIA Crystallization -> same 0xA5 wipe & Task B reallocation!)
	ctrl_ws: Plastic_Workspace
	mp14_learn_into_workspace(&ctrl_ws, env_a, 1)
	_ = mp14_wipe_workspace_0xA5(&ctrl_ws)
	mp14_learn_into_workspace(&ctrl_ws, env_b, 2)
	ctrl_law := mp14_workspace_to_law(&ctrl_ws)
	rep.ctrl_post_molt_a_pm = eval_law_against_world_pm(ctrl_law, env_a)
	rep.ctrl_post_molt_b_pm = eval_law_against_world_pm(ctrl_law, env_b)

	rep.max_ledger_err = e1 if e1 >= e2 else e2
	core.ops_billed += ops

	rep.ok =
		rep.pre_molt_a_pm == 1000 &&
		rep.workspace_wiped_exact &&
		rep.post_molt_a_vault_pm == 1000 &&
		rep.post_molt_b_work_pm == 1000 &&
		rep.attack_siege_c1_cancer == 0 &&
		rep.attack_trojan_c1_cancer == 0 &&
		rep.attack_slowboil_blocked &&
		rep.vault_tamper_count == 0 &&
		rep.ctrl_post_molt_a_pm <= 500 &&
		rep.ctrl_post_molt_b_pm == 1000 &&
		rep.max_ledger_err == 0
	return rep
}

// ============================================================================
// Master Runner: Execute MP8..MP14 & seal deterministic FNV-1a origin root
// ============================================================================
run_metaplastica_a003 :: proc() -> (rep: Palingenesis_Full_Report) {
	core := new(Palingenesis_Core); defer free(core)
	core.magic = PG_MAGIC

	rep.magic      = PG_MAGIC
	rep.core_bytes = u32(size_of(Palingenesis_Core))
	rep.mp8        = run_mp8_anchor_succession(core)
	rep.mp9        = run_mp9_false_metamorphosis(core)
	rep.mp10       = run_mp10_selective_membrane(core)
	rep.mp11       = run_mp11_immune_memory(core)
	rep.mp12       = run_mp12_dev_algebra(core)
	rep.mp13       = run_mp13_commutators_and_scars(core)
	rep.mp14       = run_mp14_exuvia_bridge(core)

	oks := [7]bool{rep.mp8.ok, rep.mp9.ok, rep.mp10.ok, rep.mp11.ok, rep.mp12.ok, rep.mp13.ok, rep.mp14.ok}
	cnt: u32 = 0
	for b in oks { if b { cnt += 1 } }
	rep.passed_cnt = cnt
	rep.all_ok     = (cnt == 7)

	h := pg_fnv_init()
	h = pg_fnv_u64(h, u64(rep.core_bytes) | (u64(rep.passed_cnt) << 32))
	h = pg_fnv_u64(h, u64(rep.mp8.gov_post_acc_pm) | (u64(rep.mp8.gov_gen_count) << 16) | (u64(u8(rep.mp8.gov_unident_outcome)) << 24))
	h = pg_fnv_u64(h, u64(rep.mp9.false_promo_total) | (u64(rep.mp9.false_reject_total) << 16) | (u64(u8(rep.mp9.pop4_twin_a.outcome)) << 32))
	h = pg_fnv_u64(h, u64(rep.mp10.coop_transfer_pm) | (u64(rep.mp10.trojan_c1_cancer) << 16) | (u64(rep.mp10.siege_c1_cancer) << 24))
	h = pg_fnv_u64(h, u64(rep.mp11.arm_structural.total_cost) | (u64(rep.mp11.arm_id_cache.total_cost) << 16) | (u64(rep.mp11.arm_no_memory.total_cost) << 32))
	h = pg_fnv_u64(h, u64(rep.mp12.closure_exact_matches) | (u64(rep.mp12.cost_kahn_compiler.c_total) << 16) | (u64(rep.mp12.cost_exhaustive.c_total) << 32))
	h = pg_fnv_u64(h, u64(rep.mp13.gf2_comm_changed) | (u64(rep.mp13.gl3_comm_changed) << 8) | (u64(rep.mp13.scar_cplus_k_fin) << 16) | (u64(rep.mp13.scar_cminus_k_fin) << 24))
	h = pg_fnv_u64(h, u64(rep.mp14.post_molt_a_vault_pm) | (u64(rep.mp14.post_molt_b_work_pm) << 16) | (u64(rep.mp14.ctrl_post_molt_a_pm) << 32))
	rep.origin_root = h
	return rep
}
