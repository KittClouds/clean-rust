package quantum_mind_v2

import "core:math/bits"
import qm "../src"

// ============================================================================
// quantum_mind_v2 — Beyond-Scope Creative Expansion (Pure Integer, Zero Float)
// Five unified organs built cleanly on top of quantum_mind_ocellus (a001):
//   I.   Clifford Conjugation & Orbit Transport Engine (H, S, CNOT, CZ on u64 Weyl)
//   II.  Exact Aaronson-Gottesman Stabilizer Tableau & Live Contextual Measurement
//   III. Generalized Z_3 (Qutrit) Weyl-Heisenberg Algebra & Exact F_3 Dual Solver
//   IV.  Independent Obstruction Circuit Rank (beta_1_obs) over F_2 Dual Space
//   V.   Hybrid Classical / Quantum-Synthesized / Super-Quantum-Split Partitioner
// ============================================================================

// ── Organ I: Exact Integer Clifford Conjugation (up to 64 qubits) ─────────────

clifford_h :: #force_inline proc "contextless" (w: qm.Weyl_Pauli, q: u32) -> qm.Weyl_Pauli {
	bit := u64(1) << q
	xq := (w.x >> q) & 1
	zq := (w.z >> q) & 1
	nx := (w.x & ~bit) | (zq << q)
	nz := (w.z & ~bit) | (xq << q)
	np := (u32(w.phase) + 2 * u32(xq & zq)) & 3
	return qm.Weyl_Pauli{x = nx, z = nz, phase = u8(np)}
}

clifford_s :: #force_inline proc "contextless" (w: qm.Weyl_Pauli, q: u32) -> qm.Weyl_Pauli {
	xq := (w.x >> q) & 1
	nz := w.z ~ (xq << q)
	np := (u32(w.phase) + u32(xq)) & 3
	return qm.Weyl_Pauli{x = w.x, z = nz, phase = u8(np)}
}

clifford_cnot :: #force_inline proc "contextless" (w: qm.Weyl_Pauli, ctrl, targ: u32) -> qm.Weyl_Pauli {
	if ctrl == targ {
		return w
	}
	xc := (w.x >> ctrl) & 1
	zt := (w.z >> targ) & 1
	nx := w.x ~ (xc << targ)
	nz := w.z ~ (zt << ctrl)
	return qm.Weyl_Pauli{x = nx, z = nz, phase = w.phase}
}

clifford_cz :: #force_inline proc "contextless" (w: qm.Weyl_Pauli, a, b: u32) -> qm.Weyl_Pauli {
	return clifford_h(clifford_cnot(clifford_h(w, b), a, b), b)
}

Clifford_Gate_Kind :: enum u8 {
	H    = 0,
	S    = 1,
	CNOT = 2,
	CZ   = 3,
}

Clifford_Gate :: struct {
	kind: Clifford_Gate_Kind,
	a:    u8,
	b:    u8,
}

apply_clifford_circuit :: proc "contextless" (w: qm.Weyl_Pauli, circuit: []Clifford_Gate) -> qm.Weyl_Pauli {
	cur := w
	for g in circuit {
		switch g.kind {
		case .H:
			cur = clifford_h(cur, u32(g.a))
		case .S:
			cur = clifford_s(cur, u32(g.a))
		case .CNOT:
			cur = clifford_cnot(cur, u32(g.a), u32(g.b))
		case .CZ:
			cur = clifford_cz(cur, u32(g.a), u32(g.b))
		}
	}
	return cur
}

transport_pauli_lift :: proc "contextless" (ops: []qm.Weyl_Pauli, circuit: []Clifford_Gate, dst: []qm.Weyl_Pauli) {
	for i in 0 ..< min(len(ops), len(dst)) {
		dst[i] = apply_clifford_circuit(ops[i], circuit)
	}
}

// ── Organ II: Exact Aaronson-Gottesman Stabilizer Tableau (up to 8 qubits) ────
// Uses standard Hermitian Pauli phase bit r (0 -> +1, 1 -> -1) with the exact
// CHP multiplication phase function g(x1, z1, x2, z2).

MAX_TAB_QUBITS :: 8

Stabilizer_Tableau :: struct {
	n: u8,
	x: [2 * MAX_TAB_QUBITS]u8,
	z: [2 * MAX_TAB_QUBITS]u8,
	r: [2 * MAX_TAB_QUBITS]u8,
}

tableau_init_zero :: proc "contextless" (n: int) -> Stabilizer_Tableau {
	t: Stabilizer_Tableau
	if n <= 0 || n > MAX_TAB_QUBITS {
		return t
	}
	t.n = u8(n)
	for i in 0 ..< n {
		t.x[i] = u8(1 << uint(i))       // Destabilizer X_i
		t.z[n + i] = u8(1 << uint(i))   // Stabilizer Z_i
	}
	return t
}

@(private)
chp_g :: #force_inline proc "contextless" (x1, z1, x2, z2: u8) -> int {
	if x1 == 0 && z1 == 0 {
		return 0
	}
	if x1 == 1 && z1 == 1 {
		return int(z2) - int(x2)
	}
	if x1 == 1 && z1 == 0 {
		return int(z2) * (2 * int(x2) - 1)
	}
	return int(x2) * (1 - 2 * int(z2))
}

@(private)
tableau_rowsum :: proc "contextless" (t: ^Stabilizer_Tableau, h, i: int) {
	n := int(t.n)
	s := 2 * int(t.r[h]) + 2 * int(t.r[i])
	for j in 0 ..< n {
		s += chp_g((t.x[i] >> uint(j)) & 1, (t.z[i] >> uint(j)) & 1, (t.x[h] >> uint(j)) & 1, (t.z[h] >> uint(j)) & 1)
	}
	mod4 := ((s % 4) + 4) % 4
	t.r[h] = 0 if (mod4 == 0) else 1
	t.x[h] ~= t.x[i]
	t.z[h] ~= t.z[i]
}

tableau_h :: proc "contextless" (t: ^Stabilizer_Tableau, q: u32) {
	n := int(t.n)
	bit := u8(1 << q)
	for i in 0 ..< 2 * n {
		xq := (t.x[i] >> q) & 1
		zq := (t.z[i] >> q) & 1
		t.r[i] ~= (xq & zq)
		t.x[i] = (t.x[i] & ~bit) | (zq << q)
		t.z[i] = (t.z[i] & ~bit) | (xq << q)
	}
}

tableau_s :: proc "contextless" (t: ^Stabilizer_Tableau, q: u32) {
	n := int(t.n)
	for i in 0 ..< 2 * n {
		xq := (t.x[i] >> q) & 1
		zq := (t.z[i] >> q) & 1
		t.r[i] ~= (xq & zq)
		t.z[i] ~= (xq << q)
	}
}

tableau_cnot :: proc "contextless" (t: ^Stabilizer_Tableau, ctrl, targ: u32) {
	n := int(t.n)
	for i in 0 ..< 2 * n {
		xc := (t.x[i] >> ctrl) & 1
		zc := (t.z[i] >> ctrl) & 1
		xt := (t.x[i] >> targ) & 1
		zt := (t.z[i] >> targ) & 1
		t.r[i] ~= xc & zt & (xt ~ zc ~ 1)
		t.x[i] ~= xc << targ
		t.z[i] ~= zt << ctrl
	}
}

tableau_prepare_bell_phi_plus :: proc "contextless" () -> Stabilizer_Tableau {
	t := tableau_init_zero(2)
	tableau_h(&t, 0)
	tableau_cnot(&t, 0, 1)
	return t
}

tableau_prepare_ghz3 :: proc "contextless" () -> Stabilizer_Tableau {
	t := tableau_init_zero(3)
	tableau_h(&t, 0)
	tableau_cnot(&t, 0, 1)
	tableau_cnot(&t, 0, 2)
	return t
}

// Measures any Hermitian n-qubit Weyl_Pauli observable on the stabilizer tableau!
// Converts Weyl phase p into CHP sign bit r = ((p - popcnt(x&z)) & 3) >> 1.
// Returns (outcome in {0=+1, 1=-1}, deterministic).
tableau_measure_pauli :: proc "contextless" (t: ^Stabilizer_Tableau, w: qm.Weyl_Pauli, rng: ^u64) -> (outcome: u8, deterministic: bool) {
	n := int(t.n)
	px := u8(w.x)
	pz := u8(w.z)
	// Hermitian Pauli sign bit: +1 => 0, -1 => 1
	pr := u8(((u32(w.phase) - u32(bits.count_ones(w.x & w.z))) & 3) >> 1)

	// Check if observable anticommutes with any stabilizer row n..2n-1.
	p_row := -1
	for i in n ..< 2 * n {
		anti := (bits.count_ones(u64(t.x[i] & pz)) ~ bits.count_ones(u64(t.z[i] & px))) & 1
		if anti != 0 {
			p_row = i
			break
		}
	}

	if p_row >= 0 {
		// Random outcome (collapses state!).
		for i in 0 ..< 2 * n {
			if i == p_row {
				continue
			}
			anti := (bits.count_ones(u64(t.x[i] & pz)) ~ bits.count_ones(u64(t.z[i] & px))) & 1
			if anti != 0 {
				tableau_rowsum(t, i, p_row)
			}
		}
		t.x[p_row - n] = t.x[p_row]
		t.z[p_row - n] = t.z[p_row]
		t.r[p_row - n] = t.r[p_row]

		x := rng^
		x = x ~ (x >> 12)
		x = x ~ (x << 25)
		x = x ~ (x >> 27)
		rng^ = x
		bit := u8(x & 1)
		t.x[p_row] = px
		t.z[p_row] = pz
		t.r[p_row] = bit ~ pr
		return bit, false
	}

	// Deterministic outcome: compute product of stabilizers matching destabilizer anticommutation!
	acc_x: u8 = 0
	acc_z: u8 = 0
	acc_r: int = 0
	for i in 0 ..< n {
		anti := (bits.count_ones(u64(t.x[i] & pz)) ~ bits.count_ones(u64(t.z[i] & px))) & 1
		if anti != 0 {
			si := n + i
			s := 2 * acc_r + 2 * int(t.r[si])
			for j in 0 ..< n {
				s += chp_g((t.x[si] >> uint(j)) & 1, (t.z[si] >> uint(j)) & 1, (acc_x >> uint(j)) & 1, (acc_z >> uint(j)) & 1)
			}
			mod4 := ((s % 4) + 4) % 4
			acc_r = 0 if (mod4 == 0) else 1
			acc_x ~= t.x[si]
			acc_z ~= t.z[si]
		}
	}
	return u8(acc_r) ~ pr, true
}

// ── Organ III: Generalized Z_3 (Qutrit) Weyl-Heisenberg & Exact F_3 Solver ────

MAX_F3_VARS :: 16
MAX_F3_ROWS :: 16

Weyl_Qutrit :: struct {
	x:     u8, // base-3 digits packed (up to 4 qutrits: 0..80)
	z:     u8,
	phase: u8, // exponent of omega = exp(2*pi*i/3), in {0, 1, 2}
	n_qt:  u8,
}

@(private)
qutrit_digit :: #force_inline proc "contextless" (val: u8, q: int) -> int {
	v := int(val)
	for _ in 0 ..< q {
		v /= 3
	}
	return v % 3
}

@(private)
qutrit_pack :: proc "contextless" (d: []int) -> u8 {
	out := 0
	mul := 1
	for v in d {
		out += (v % 3) * mul
		mul *= 3
	}
	return u8(out)
}

// W_3(x, z, p) = omega^p * X_3^x * Z_3^z, where Z_3 X_3 = omega * X_3 Z_3!
weyl3_mul :: proc "contextless" (a, b: Weyl_Qutrit) -> Weyl_Qutrit {
	n := int(max(a.n_qt, b.n_qt))
	xd: [4]int
	zd: [4]int
	cross := 0
	for q in 0 ..< n {
		ax := qutrit_digit(a.x, q)
		az := qutrit_digit(a.z, q)
		bx := qutrit_digit(b.x, q)
		bz := qutrit_digit(b.z, q)
		xd[q] = (ax + bx) % 3
		zd[q] = (az + bz) % 3
		cross += az * bx
	}
	return Weyl_Qutrit{
		x     = qutrit_pack(xd[:n]),
		z     = qutrit_pack(zd[:n]),
		phase = u8((int(a.phase) + int(b.phase) + cross) % 3),
		n_qt  = u8(n),
	}
}

weyl3_commutes :: proc "contextless" (a, b: Weyl_Qutrit) -> bool {
	n := int(max(a.n_qt, b.n_qt))
	symp := 0
	for q in 0 ..< n {
		ax := qutrit_digit(a.x, q)
		az := qutrit_digit(a.z, q)
		bx := qutrit_digit(b.x, q)
		bz := qutrit_digit(b.z, q)
		symp += ax * bz - az * bx
	}
	return ((symp % 3) + 3) % 3 == 0
}

F3_Solve_Result :: struct {
	sat:        bool,
	assignment: [MAX_F3_VARS]u8,
	dual_y:     [MAX_F3_ROWS]u8,
	valid_cert: bool,
}

f3_verify_dual :: proc "contextless" (A: [][MAX_F3_VARS]u8, b: []u8, n_vars: int, y: []u8) -> bool {
	nonzero := false
	rhs_sum := 0
	for i in 0 ..< len(A) {
		yi := int(y[i] % 3)
		if yi != 0 {
			nonzero = true
			rhs_sum += yi * int(b[i] % 3)
		}
	}
	if !nonzero || (rhs_sum % 3) == 0 {
		return false
	}
	for v in 0 ..< n_vars {
		col_sum := 0
		for i in 0 ..< len(A) {
			col_sum += int(y[i] % 3) * int(A[i][v] % 3)
		}
		if (col_sum % 3) != 0 {
			return false
		}
	}
	return true
}

f3_solve_or_dual :: proc "contextless" (A: [][MAX_F3_VARS]u8, b: []u8, n_vars: int) -> F3_Solve_Result {
	m := len(A)
	if m == 0 || m > MAX_F3_ROWS || n_vars <= 0 || n_vars > MAX_F3_VARS || len(b) < m {
		return {}
	}
	piv_a:    [MAX_F3_VARS][MAX_F3_VARS]u8
	piv_b:    [MAX_F3_VARS]u8
	piv_comb: [MAX_F3_VARS][MAX_F3_ROWS]u8
	piv_used: [MAX_F3_VARS]bool

	for i in 0 ..< m {
		row:  [MAX_F3_VARS]u8
		comb: [MAX_F3_ROWS]u8
		for v in 0 ..< n_vars {
			row[v] = A[i][v] % 3
		}
		rhs := b[i] % 3
		comb[i] = 1

		for v in 0 ..< n_vars {
			if row[v] == 0 {
				continue
			}
			if piv_used[v] {
				// In F_3, inv(1) = 1, inv(2) = 2; pivot is normalized to 1.
				fac := int(row[v])
				for c in 0 ..< n_vars {
					row[c] = u8(((int(row[c]) - fac * int(piv_a[v][c])) % 3 + 3) % 3)
				}
				rhs = u8(((int(rhs) - fac * int(piv_b[v])) % 3 + 3) % 3)
				for r_i in 0 ..< m {
					comb[r_i] = u8(((int(comb[r_i]) - fac * int(piv_comb[v][r_i])) % 3 + 3) % 3)
				}
			} else {
				// Normalize row[v] to 1 (in F_3 multiplying by row[v] always gives 1!).
				inv := int(row[v])
				for c in 0 ..< n_vars {
					piv_a[v][c] = u8((int(row[c]) * inv) % 3)
				}
				piv_b[v] = u8((int(rhs) * inv) % 3)
				for r_i in 0 ..< m {
					piv_comb[v][r_i] = u8((int(comb[r_i]) * inv) % 3)
				}
				piv_used[v] = true
				row = {}
				rhs = 0
				break
			}
		}

		all_zero := true
		for v in 0 ..< n_vars {
			if row[v] != 0 {
				all_zero = false
				break
			}
		}
		if all_zero && rhs != 0 {
			return F3_Solve_Result{
				sat        = false,
				dual_y     = comb,
				valid_cert = f3_verify_dual(A, b, n_vars, comb[:m]),
			}
		}
	}

	// Back-substitute (highest pivot down to 0).
	x: [MAX_F3_VARS]u8
	for v := n_vars - 1; v >= 0; v -= 1 {
		if !piv_used[v] {
			continue
		}
		acc := 0
		for c := v + 1; c < n_vars; c += 1 {
			acc += int(piv_a[v][c]) * int(x[c])
		}
		x[v] = u8(((int(piv_b[v]) - acc) % 3 + 3) % 3)
	}
	ok := true
	for i in 0 ..< m {
		s := 0
		for v in 0 ..< n_vars {
			s += int(A[i][v]) * int(x[v])
		}
		if (s % 3) != int(b[i] % 3) {
			ok = false
			break
		}
	}
	return F3_Solve_Result{sat = ok, assignment = x, valid_cert = ok}
}

// ── Organ IV: Independent Obstruction Circuit Rank (beta_1_obs) ───────────────
// Computes the exact F_2 linear rank of the subspace spanned by discovered
// minimal odd-parity dual circuits (0 consistent, 1 Specker, 2 coupled pair, ...).

obstruction_betti_rank :: proc "contextless" (rows: []u64, rhs: []u8) -> (beta1_obs: int, total_dual_dim: int) {
	n := min(len(rows), qm.MAX_QM_CONTEXTS)
	if n == 0 || len(rhs) < n {
		return 0, 0
	}
	// First compute matrix rank of rows -> total dual kernel dimension = n - rank.
	piv: [64]u64
	used: [64]bool
	mat_rank := 0
	for i in 0 ..< n {
		a := rows[i]
		for a != 0 {
			p := 63 - int(bits.count_leading_zeros(a))
			if used[p] {
				a ~= piv[p]
			} else {
				piv[p] = a
				used[p] = true
				mat_rank += 1
				break
			}
		}
	}
	total_dual_dim = n - mat_rank

	// Enumerate minimal odd-parity cores and compute exact F_2 rank of their span.
	cores := qm.enumerate_minimal_dual_cores(rows[:n], rhs[:n], qm.MAX_QM_CORES)
	cpiv: [64]u64
	cused: [64]bool
	for ci in 0 ..< int(cores.count) {
		m := cores.masks[ci]
		for m != 0 {
			p := 63 - int(bits.count_leading_zeros(m))
			if cused[p] {
				m ~= cpiv[p]
			} else {
				cpiv[p] = m
				cused[p] = true
				beta1_obs += 1
				break
			}
		}
	}
	return beta1_obs, total_dual_dim
}

// ── Organ V: Hybrid Classical / Quantum-Synthesized / Split Partitioner ───────

Component_Kind :: enum u8 {
	Classical_Backbone    = 0,
	Quantum_Pauli_Island  = 1,
	Super_Quantum_Scar    = 2,
	Unresolved_Component  = 3,
}

Component_Report :: struct {
	kind:        Component_Kind,
	eq_mask:     u64,
	var_mask:    u64,
	splits_used: i32,
	ops_found:   u8,
	ops:         [16]qm.Weyl_Pauli,
}

Hybrid_Partition_Report :: struct {
	n_components:      u8,
	components:        [8]Component_Report,
	total_hybrid_splits: i32,
	pure_split_cost:   i32,
	quantum_islands:   u8,
	classical_count:   u8,
	super_quantum_scars: u8,
	all_resolved:      bool,
}

// Decomposes an arbitrary context system into variable-disjoint connected components,
// keeping classical components classical, automatically lifting non-commutation-closed
// UNSAT islands to 2-qubit Weyl Pauli operators (0 splits!), and surgically splitting
// ONLY commutation-closed super-quantum scars with min_context_splits.
hybrid_surgical_partition :: proc "contextless" (rows: []u64, rhs: []u8) -> Hybrid_Partition_Report {
	out: Hybrid_Partition_Report
	n := min(len(rows), qm.MAX_QM_CONTEXTS)
	if n == 0 || len(rhs) < n {
		return out
	}
	ps, _ := qm.min_context_splits(rows[:n], rhs[:n])
	out.pure_split_cost = i32(ps)

	visited: u64 = 0
	all_ok := true
	for start in 0 ..< n {
		if ((visited >> u64(start)) & 1) != 0 {
			continue
		}
		if int(out.n_components) >= len(out.components) {
			all_ok = false
			break
		}
		// BFS over equations sharing any variable.
		comp_eqs := u64(1) << u64(start)
		comp_vars := rows[start]
		changed := true
		for changed {
			changed = false
			for i in 0 ..< n {
				bit := u64(1) << u64(i)
				if (comp_eqs & bit) != 0 {
					continue
				}
				if (rows[i] & comp_vars) != 0 {
					comp_eqs |= bit
					comp_vars |= rows[i]
					changed = true
				}
			}
		}
		visited |= comp_eqs

		// Remap component vars & equations tightly to 0..nv-1 / 0..ne-1.
		local_vars: [64]u8
		nv := 0
		for v in 0 ..< 64 {
			if ((comp_vars >> u64(v)) & 1) != 0 {
				local_vars[v] = u8(nv)
				nv += 1
			}
		}
		sub_rows: [qm.MAX_QM_CONTEXTS]u64
		sub_rhs:  [qm.MAX_QM_CONTEXTS]u8
		ne := 0
		for i in 0 ..< n {
			if ((comp_eqs >> u64(i)) & 1) == 0 {
				continue
			}
			rm: u64 = 0
			for v in 0 ..< 64 {
				if ((rows[i] >> u64(v)) & 1) != 0 {
					rm |= u64(1) << u64(local_vars[v])
				}
			}
			sub_rows[ne] = rm
			sub_rhs[ne] = rhs[i] & 1
			ne += 1
		}

		cr := &out.components[out.n_components]
		cr.eq_mask = comp_eqs
		cr.var_mask = comp_vars
		out.n_components += 1

		f2 := qm.gf2_solve_or_dual(sub_rows[:ne], sub_rhs[:ne])
		if f2.status == .SAT {
			cr.kind = .Classical_Backbone
			cr.splits_used = 0
			out.classical_count += 1
			continue
		}

		core := qm.minimize_dual_core(sub_rows[:ne], sub_rhs[:ne], f2.dual_mask)
		if qm.proves_super_quantum_no_lift(sub_rows[:ne], sub_rhs[:ne], core).no_lift_proven {
			sc, _ := qm.min_context_splits(sub_rows[:ne], sub_rhs[:ne])
			cr.kind = .Super_Quantum_Scar
			cr.splits_used = i32(sc)
			out.total_hybrid_splits += i32(sc)
			out.super_quantum_scars += 1
			continue
		}

		ok_lift, _ := qm.synthesize_2qubit_pauli_lift(nv, sub_rows[:ne], sub_rhs[:ne], cr.ops[:])
		if ok_lift {
			cr.kind = .Quantum_Pauli_Island
			cr.splits_used = 0
			cr.ops_found = u8(nv)
			out.quantum_islands += 1
		} else {
			cr.kind = .Unresolved_Component
			sc, _ := qm.min_context_splits(sub_rows[:ne], sub_rhs[:ne])
			cr.splits_used = i32(sc)
			out.total_hybrid_splits += i32(sc)
			all_ok = false
		}
	}
	out.all_resolved = all_ok
	return out
}

// Coupled 12-context heterogeneous test tapestry:
//   - Classical backbone: vars 0,1,2 (3 contexts, parity 0,0,0)
//   - Peres-Mermin island: vars 3..11 (6 contexts, parities 0,0,0,0,0,1)
//   - Specker super-quantum scar: vars 12,13,14 (3 contexts, parities 0,0,1)
make_coupled_12ctx_tapestry :: proc "contextless" () -> (rows: [12]u64, rhs: [12]u8) {
	rows[0] = (1 << 0) | (1 << 1)
	rows[1] = (1 << 1) | (1 << 2)
	rows[2] = (1 << 2) | (1 << 0)
	rhs[0] = 0; rhs[1] = 0; rhs[2] = 0

	pm, _ := qm.make_peres_mermin_system()
	for i in 0 ..< 6 {
		rows[3 + i] = pm.rows[i] << 3
		rhs[3 + i] = pm.rhs[i]
	}

	rows[9]  = (1 << 12) | (1 << 13)
	rows[10] = (1 << 13) | (1 << 14)
	rows[11] = (1 << 14) | (1 << 12)
	rhs[9] = 0; rhs[10] = 0; rhs[11] = 1
	return
}
