package quantum_mind_ocellus

import "core:math/bits"

// ============================================================================
// Blade 4: Zero-Float 64-Qubit Weyl Symplectic Pauli Algebra,
// 3-Tier Thinking Ladder, Super-Quantum No-Operator-Lift Theorem, and
// Expansion #1: Automatic 2-Qubit Stabilizer Lift Synthesizer.
// ============================================================================

weyl_mul :: #force_inline proc "contextless" (a, b: Weyl_Pauli) -> Weyl_Pauli {
	p := (u32(a.phase) + u32(b.phase) + 2 * u32(bits.count_ones(a.z & b.x))) & 3
	return Weyl_Pauli{x = a.x ~ b.x, z = a.z ~ b.z, phase = u8(p)}
}

weyl_commutes :: #force_inline proc "contextless" (a, b: Weyl_Pauli) -> bool {
	return ((bits.count_ones(a.x & b.z) ~ bits.count_ones(a.z & b.x)) & 1) == 0
}

weyl_is_hermitian_involution :: #force_inline proc "contextless" (a: Weyl_Pauli) -> bool {
	return ((u32(a.phase) ~ u32(bits.count_ones(a.x & a.z))) & 1) == 0
}

pauli_from_string :: proc "contextless" (s: string, neg: bool = false) -> Weyl_Pauli {
	x: u64 = 0
	z: u64 = 0
	for q in 0 ..< min(len(s), 64) {
		ch := s[q]
		if ch == 'X' || ch == 'Y' {
			x |= u64(1) << u64(q)
		}
		if ch == 'Z' || ch == 'Y' {
			z |= u64(1) << u64(q)
		}
	}
	p := (u32(bits.count_ones(x & z)) + (u32(2) if neg else u32(0))) & 3
	return Weyl_Pauli{x = x, z = z, phase = u8(p)}
}

verify_pauli_lift :: proc "contextless" (ops: []Weyl_Pauli, rows: []u64, rhs: []u8) -> Pauli_Lift_Check {
	if len(ops) == 0 || len(ops) > MAX_QM_VARS || len(rows) > MAX_QM_CONTEXTS || len(rhs) < len(rows) {
		return Pauli_Lift_Check{ok = false, status = .Invalid_Input}
	}
	for i in 0 ..< len(ops) {
		if !weyl_is_hermitian_involution(ops[i]) {
			return Pauli_Lift_Check{ok = false, status = .Not_Hermitian, bad_var_a = u8(i)}
		}
	}
	for ci in 0 ..< len(rows) {
		mask := rows[ci]
		if len(ops) < 64 && (mask >> u64(len(ops))) != 0 {
			return Pauli_Lift_Check{ok = false, status = .Invalid_Input, bad_ctx = u8(ci)}
		}
		for u in 0 ..< len(ops) {
			if ((mask >> u64(u)) & 1) == 0 {
				continue
			}
			for v := u + 1; v < len(ops); v += 1 {
				if ((mask >> u64(v)) & 1) == 0 {
					continue
				}
				if !weyl_commutes(ops[u], ops[v]) {
					return Pauli_Lift_Check{
						ok        = false,
						status    = .Non_Commuting_Context,
						bad_ctx   = u8(ci),
						bad_var_a = u8(u),
						bad_var_b = u8(v),
					}
				}
			}
		}
		prod := Weyl_Pauli{x = 0, z = 0, phase = 0}
		for u in 0 ..< len(ops) {
			if ((mask >> u64(u)) & 1) != 0 {
				prod = weyl_mul(prod, ops[u])
			}
		}
		expected_phase := u8(2) if ((rhs[ci] & 1) != 0) else u8(0)
		if prod.x != 0 || prod.z != 0 || prod.phase != expected_phase {
			return Pauli_Lift_Check{
				ok             = false,
				status         = .Wrong_Context_Product,
				bad_ctx        = u8(ci),
				expected_phase = expected_phase,
				got_phase      = prod.phase,
			}
		}
	}
	return Pauli_Lift_Check{ok = true, status = .Verified}
}

// Super-Quantum No-Operator-Lift Theorem:
// If every pair of variables in V_core co-occurs in at least one context of rows,
// any Hermitian involution assignment must pairwise commute across V_core, forcing
// prod_{i in dual_mask} prod_{v in C_i} O_v = +I != (-1)^(XOR b_i) = -I in ANY Hilbert space!
proves_super_quantum_no_lift :: proc "contextless" (rows: []u64, rhs: []u8, dual_mask: u64) -> Super_Quantum_Check {
	if !verify_dual_cert(rows, rhs, dual_mask) {
		return Super_Quantum_Check{no_lift_proven = false}
	}
	v_core: u64 = 0
	for i in 0 ..< len(rows) {
		if ((dual_mask >> u64(i)) & 1) != 0 {
			v_core |= rows[i]
		}
	}
	for u in 0 ..< 64 {
		if ((v_core >> u64(u)) & 1) == 0 {
			continue
		}
		for v := u + 1; v < 64; v += 1 {
			if ((v_core >> u64(v)) & 1) == 0 {
				continue
			}
			pair := (u64(1) << u64(u)) | (u64(1) << u64(v))
			covered := false
			for ci in 0 ..< len(rows) {
				if (rows[ci] & pair) == pair {
					covered = true
					break
				}
			}
			if !covered {
				return Super_Quantum_Check{no_lift_proven = false, witness_u = u8(u), witness_v = u8(v)}
			}
		}
	}
	return Super_Quantum_Check{no_lift_proven = true}
}

// Canonical Peres-Mermin 2-Qubit Magic Square (9 vars, 6 contexts).
make_peres_mermin_system :: proc "contextless" () -> (sys: Context_System_64, ops: [9]Weyl_Pauli) {
	sys.n_vars = 9
	sys.n_ctx = 6
	sys.rows[0] = 0b000_000_111 // (0,1,2)
	sys.rows[1] = 0b000_111_000 // (3,4,5)
	sys.rows[2] = 0b111_000_000 // (6,7,8)
	sys.rows[3] = 0b001_001_001 // (0,3,6)
	sys.rows[4] = 0b010_010_010 // (1,4,7)
	sys.rows[5] = 0b100_100_100 // (2,5,8)
	sys.rhs[0] = 0; sys.rhs[1] = 0; sys.rhs[2] = 0
	sys.rhs[3] = 0; sys.rhs[4] = 0; sys.rhs[5] = 1
	for i in 0 ..< 6 {
		sys.sat_lo[i] = 1.0
		sys.sat_hi[i] = 1.0
		sys.shots[i] = 1000
	}
	sys.nd_tol = 0.02
	names := [9]string{"IZ", "ZI", "ZZ", "XI", "IX", "XX", "XZ", "ZX", "YY"}
	for i in 0 ..< 9 {
		ops[i] = pauli_from_string(names[i])
	}
	return
}

// Canonical Mermin 3-Qubit GHZ Star (10 vars, 5 contexts).
make_mermin_ghz_star_system :: proc "contextless" () -> (sys: Context_System_64, ops: [10]Weyl_Pauli) {
	sys.n_vars = 10
	sys.n_ctx = 5
	sys.rows[0] = (1 << 0) | (1 << 1) | (1 << 2) | (1 << 6)
	sys.rows[1] = (1 << 0) | (1 << 4) | (1 << 5) | (1 << 7)
	sys.rows[2] = (1 << 3) | (1 << 1) | (1 << 5) | (1 << 8)
	sys.rows[3] = (1 << 3) | (1 << 4) | (1 << 2) | (1 << 9)
	sys.rows[4] = (1 << 6) | (1 << 7) | (1 << 8) | (1 << 9)
	sys.rhs[0] = 0; sys.rhs[1] = 0; sys.rhs[2] = 0; sys.rhs[3] = 0; sys.rhs[4] = 1
	for i in 0 ..< 5 {
		sys.sat_lo[i] = 1.0
		sys.sat_hi[i] = 1.0
		sys.shots[i] = 1000
	}
	sys.nd_tol = 0.02
	names := [10]string{"XII", "IXI", "IIX", "YII", "IYI", "IIY", "XXX", "XYY", "YXY", "YYX"}
	for i in 0 ..< 10 {
		ops[i] = pauli_from_string(names[i])
	}
	return
}

// Canonical Specker Triangle (3 vars, 3 contexts, super-quantum).
make_specker_triangle_system :: proc "contextless" () -> (sys: Context_System_64) {
	sys.n_vars = 3
	sys.n_ctx = 3
	sys.rows[0] = 0b011
	sys.rows[1] = 0b110
	sys.rows[2] = 0b101
	sys.rhs[0] = 0; sys.rhs[1] = 0; sys.rhs[2] = 1
	for i in 0 ..< 3 {
		sys.sat_lo[i] = 1.0
		sys.sat_hi[i] = 1.0
		sys.shots[i] = 1000
	}
	sys.nd_tol = 0.02
	return
}

// Expansion #1: Automatic 2-Qubit Stabilizer Lift Synthesizer (zero floats, zero heap allocs).
// Discovers a valid assignment of distinct nontrivial 2-qubit Hermitian Paulis (from the 15
// operators {I,X,Y,Z}^2 \ {II}) respecting every context's pairwise commutation and product
// parity (+I or -I), using deterministic backtracking with context-forced last-variable deduction!
// Note: when all variables except one in a context are assigned, the final operator is UNIQUELY
// forced by prod_others * (-1)^parity, pruning the search tree by 15x per context!
synthesize_2qubit_pauli_lift :: proc "contextless" (
	n_vars: int,
	rows:   []u64,
	rhs:    []u8,
	out_ops: []Weyl_Pauli,
) -> (found: bool, nodes_visited: u64) {
	if n_vars <= 0 || n_vars > 15 || len(out_ops) < n_vars || len(rows) == 0 || len(rows) > MAX_QM_CONTEXTS || len(rhs) < len(rows) {
		return false, 0
	}
	// Quick Super-Quantum No-Lift prune before search!
	f2 := gf2_solve_or_dual(rows, rhs)
	if f2.status == .UNSAT {
		core := minimize_dual_core(rows, rhs, f2.dual_mask)
		if proves_super_quantum_no_lift(rows, rhs, core).no_lift_proven {
			return false, 0
		}
	}

	// Build the 15 nontrivial canonical +1 Hermitian 2-qubit Paulis (and index table 0..15 by xz mask).
	cand: [15]Weyl_Pauli
	by_xz: [16]Weyl_Pauli
	by_xz[0] = Weyl_Pauli{x = 0, z = 0, phase = 0}
	ci := 0
	for x in u64(0) ..< 4 {
		for z in u64(0) ..< 4 {
			if x == 0 && z == 0 {
				continue
			}
			p := u8(bits.count_ones(x & z) & 3)
			w := Weyl_Pauli{x = x, z = z, phase = p}
			cand[ci] = w
			by_xz[(x << 2) | z] = w
			ci += 1
		}
	}

	// Build co-occurrence commutation mask for each variable.
	comm_req: [16]u16
	for r_idx in 0 ..< len(rows) {
		m := rows[r_idx]
		for u in 0 ..< n_vars {
			if ((m >> u64(u)) & 1) == 0 {
				continue
			}
			for v in 0 ..< n_vars {
				if v != u && ((m >> u64(v)) & 1) != 0 {
					comm_req[u] |= u16(1) << u16(v)
				}
			}
		}
	}

	// Variable order: place highest-degree variables first, breaking ties by context completion!
	assigned: [16]bool
	used_xz:  [16]bool
	cur_ops:  [16]Weyl_Pauli
	NODE_CAP :: u64(250_000)

	// Check if assigning variable v = w satisfies all partial/complete contexts and commutation.
	check_assign :: proc "contextless" (
		v: int, w: Weyl_Pauli, n_vars: int, rows: []u64, rhs: []u8,
		comm_req: ^[16]u16, assigned: ^[16]bool, cur_ops: ^[16]Weyl_Pauli,
	) -> bool {
		// Check commutation against assigned co-occurring neighbors.
		req := comm_req[v]
		for u in 0 ..< n_vars {
			if ((req >> u16(u)) & 1) != 0 && assigned[u] {
				if !weyl_commutes(w, cur_ops[u]) {
					return false
				}
			}
		}
		// Check completed contexts containing v.
		for ri in 0 ..< len(rows) {
			m := rows[ri]
			if ((m >> u64(v)) & 1) == 0 {
				continue
			}
			all_done := true
			prod := Weyl_Pauli{x = 0, z = 0, phase = 0}
			for u in 0 ..< n_vars {
				if ((m >> u64(u)) & 1) == 0 {
					continue
				}
				if u == v {
					prod = weyl_mul(prod, w)
				} else if assigned[u] {
					prod = weyl_mul(prod, cur_ops[u])
				} else {
					all_done = false
					break
				}
			}
			if all_done {
				exp_p := u8(2) if ((rhs[ri] & 1) != 0) else u8(0)
				if prod.x != 0 || prod.z != 0 || prod.phase != exp_p {
					return false
				}
			}
		}
		return true
	}

	// Recursive DFS with unit-context propagation (MRV = pick unassigned var in a 1-left context first).
	dfs :: proc "contextless" (
		depth: int, n_vars: int, rows: []u64, rhs: []u8,
		cand: ^[15]Weyl_Pauli, by_xz: ^[16]Weyl_Pauli, comm_req: ^[16]u16,
		assigned: ^[16]bool, used_xz: ^[16]bool, cur_ops: ^[16]Weyl_Pauli,
		nodes: ^u64, node_cap: u64,
	) -> bool {
		if depth == n_vars {
			return true
		}
		if nodes^ >= node_cap {
			return false
		}
		nodes^ += 1

		// 1. Unit-context propagation: if any context has exactly 1 unassigned var, its Pauli is uniquely forced!
		forced_v := -1
		forced_ctx := -1
		for ri in 0 ..< len(rows) {
			m := rows[ri]
			rem := 0
			last_u := -1
			for u in 0 ..< n_vars {
				if ((m >> u64(u)) & 1) != 0 && !assigned[u] {
					rem += 1
					last_u = u
				}
			}
			if rem == 1 {
				forced_v = last_u
				forced_ctx = ri
				break
			}
		}
		if forced_v >= 0 {
			m := rows[forced_ctx]
			prod := Weyl_Pauli{x = 0, z = 0, phase = 0}
			for u in 0 ..< n_vars {
				if u != forced_v && ((m >> u64(u)) & 1) != 0 {
					prod = weyl_mul(prod, cur_ops[u])
				}
			}
			if (rhs[forced_ctx] & 1) != 0 {
				prod.phase = (prod.phase + 2) & 3
			}
			xz := (prod.x << 2) | prod.z
			if xz == 0 || used_xz[xz] || !weyl_is_hermitian_involution(prod) {
				return false
			}
			// Try canonical +sign (and skip -sign unless needed; canonical sign first keeps lift clean).
			signs := [2]Weyl_Pauli{prod, by_xz[xz]}
			n_try := 1
			if prod.phase != by_xz[xz].phase {
				// prod is already uniquely forced to match context parity!
				n_try = 1
			}
			for si in 0 ..< n_try {
				w := signs[si]
				if check_assign(forced_v, w, n_vars, rows, rhs, comm_req, assigned, cur_ops) {
					assigned[forced_v] = true
					used_xz[xz] = true
					cur_ops[forced_v] = w
					if dfs(depth + 1, n_vars, rows, rhs, cand, by_xz, comm_req, assigned, used_xz, cur_ops, nodes, node_cap) {
						return true
					}
					assigned[forced_v] = false
					used_xz[xz] = false
				}
			}
			return false
		}

		// 2. Otherwise branch on first unassigned var with highest assigned-neighbor degree.
		best_v := -1
		best_score := -1
		for v in 0 ..< n_vars {
			if assigned[v] {
				continue
			}
			sc := 0
			req := comm_req[v]
			for u in 0 ..< n_vars {
				if ((req >> u16(u)) & 1) != 0 {
					sc += 10 if assigned[u] else 1
				}
			}
			if sc > best_score {
				best_score = sc
				best_v = v
			}
		}
		if best_v < 0 {
			return false
		}
		// Symmetry breaking on the very first variable: try IZ (xz=1) first, then ZI, then rest.
		for ci in 0 ..< 15 {
			w := cand[ci]
			xz := (w.x << 2) | w.z
			if used_xz[xz] {
				continue
			}
			if !check_assign(best_v, w, n_vars, rows, rhs, comm_req, assigned, cur_ops) {
				continue
			}
			assigned[best_v] = true
			used_xz[xz] = true
			cur_ops[best_v] = w
			if dfs(depth + 1, n_vars, rows, rhs, cand, by_xz, comm_req, assigned, used_xz, cur_ops, nodes, node_cap) {
				return true
			}
			assigned[best_v] = false
			used_xz[xz] = false
		}
		return false
	}

	nodes: u64 = 0
	ok := dfs(0, n_vars, rows, rhs, &cand, &by_xz, &comm_req, &assigned, &used_xz, &cur_ops, &nodes, NODE_CAP)
	if ok {
		for i in 0 ..< n_vars {
			out_ops[i] = cur_ops[i]
		}
		return verify_pauli_lift(out_ops[:n_vars], rows, rhs).ok, nodes
	}
	return false, nodes
}

classify_thinking_ladder :: proc "contextless" (
	sys:  ^Context_System_64,
	lift: []Weyl_Pauli = nil,
) -> (tier: Ladder_Tier, sq: Super_Quantum_Check) {
	n := int(sys.n_ctx)
	f2 := gf2_solve_or_dual(sys.rows[:n], sys.rhs[:n])
	if f2.status == .SAT {
		return .Tier0_Classical_SAT, {}
	}
	core := minimize_dual_core(sys.rows[:n], sys.rhs[:n], f2.dual_mask)
	sq = proves_super_quantum_no_lift(sys.rows[:n], sys.rhs[:n], core)
	if sq.no_lift_proven {
		return .Tier2_Super_Quantum_No_Lift, sq
	}
	if lift != nil && len(lift) >= int(sys.n_vars) {
		if verify_pauli_lift(lift[:int(sys.n_vars)], sys.rows[:n], sys.rhs[:n]).ok {
			return .Tier1_Quantum_Pauli_Lift, sq
		}
	}
	return .Tier2_Unresolved_Lift, sq
}
