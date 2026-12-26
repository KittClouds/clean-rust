package entropia

// Reduced density matrices by exact partial trace. Entries are numerators over 1 << sde, purity and |rho_01|^2 are
// numerators over 1 << (2 * sde). Those two can pass 2^63, so they are i128 here.

Rho :: struct {
	u00, v00, u11, v11: i64,
	r01:                Octava,
	coh_u, coh_v:       i128, // |rho_01|^2
	pur_u, pur_v:       i128, // Tr(rho^2)
	leak_u, leak_v:     i64,  // weight outside the chosen subspace; 0 for a whole qubit
	sde:                i32,
	status:             Status,
}

@(private)
Sum :: struct {
	u00, v00, u11, v11: i128,
	r01:                [4]i128,
}

@(private)
sum_pair :: #force_inline proc "contextless" (s: ^Sum, a0, a1: Octava) {
	u, v := oct_norm_sq(a0)
	s.u00 += i128(u)
	s.v00 += i128(v)
	u, v = oct_norm_sq(a1)
	s.u11 += i128(u)
	s.v11 += i128(v)
	c := oct_mul(a0, oct_conj(a1))
	s.r01 += {i128(c[0]), i128(c[1]), i128(c[2]), i128(c[3])}
}

// Fills purity and coherence from the entries. Refuses entries that are not a trace-one matrix with this leak.
rho_finish :: proc "contextless" (r: ^Rho) {
	r.coh_u, r.coh_v, r.pur_u, r.pur_v = 0, 0, 0, 0
	if r.sde < 0 || r.sde > SAFE_MAX_SDE + 1 { r.status = .REFUSED_OVERFLOW; return }
	den := i128(1) << uint(r.sde)
	for x in ([8]i64{r.u00, r.v00, r.u11, r.v11, r.r01[0], r.r01[1], r.r01[2], r.r01[3]}) {
		if i128(x) > den || i128(x) < -den { r.status = .REFUSED_NON_UNITARY; return }
	}
	if i128(r.u00) + i128(r.u11) + i128(r.leak_u) != den || i128(r.v00) + i128(r.v11) + i128(r.leak_v) != 0 {
		r.status = .REFUSED_NON_UNITARY
		return
	}
	u0, v0, u1, v1 := i128(r.u00), i128(r.v00), i128(r.u11), i128(r.v11)
	a, b, c, d := i128(r.r01[0]), i128(r.r01[1]), i128(r.r01[2]), i128(r.r01[3])
	r.coh_u = a * a + b * b + c * c + d * d
	r.coh_v = a * b - a * d + b * c + c * d
	if u0 < 0 || u1 < 0 || (v0 * v0) << 1 > u0 * u0 || (v1 * v1) << 1 > u1 * u1 || r.coh_u > den << uint(r.sde) ||
	   negative_wide(u0 * u1 + (v0 * v1) << 1 - r.coh_u, u0 * v1 + v0 * u1 - r.coh_v) { // determinant below zero
		r.coh_u, r.coh_v = 0, 0
		r.status = .REFUSED_NON_UNITARY // no state gives these entries; the bounds also keep the sums below 2^127
		return
	}
	r.pur_u = u0 * u0 + (v0 * v0) << 1 + u1 * u1 + (v1 * v1) << 1 + r.coh_u << 1
	r.pur_v = (u0 * v0) << 1 + (u1 * v1) << 1 + r.coh_v << 1
	r.status = .OK_EXACT
}

// The state norm has already been checked, so every entry is at most 1 << sde and fits.
@(private)
rho_from_sum :: proc "contextless" (s: ^Sum, sde: i32, whole: bool) -> (r: Rho) {
	r.u00, r.v00, r.u11, r.v11 = i64(s.u00), i64(s.v00), i64(s.u11), i64(s.v11)
	r.r01 = {i64(s.r01[0]), i64(s.r01[1]), i64(s.r01[2]), i64(s.r01[3])}
	r.sde = sde
	if !whole {
		r.leak_u = i64(i128(1) << uint(sde) - s.u00 - s.u11)
		r.leak_v = i64(-s.v00 - s.v11)
	}
	rho_finish(&r)
	return r
}

// rho_S of qubit 0; everything else is traced out.
reduced_rho_qubit0 :: proc "contextless" (st: ^State) -> (r: Rho) {
	if e := check_state_admissible(st); e != .OK_EXACT { r.status = e; return r }
	s: Sum
	for e in 0..<1 << uint(st.n - 1) {
		sum_pair(&s, st.amp[e << 1], st.amp[e << 1 | 1])
	}
	return rho_from_sum(&s, st.sde, true)
}

// Block of the two-qubit state (q1 q0) on the basis pair (i0, i1), with q >= 2 traced out. Not renormalized: weight
// outside the pair shows up as leak and lowers the trace.
reduced_rho_pair :: proc "contextless" (st: ^State, i0, i1: int) -> (r: Rho) {
	if e := check_state_admissible(st); e != .OK_EXACT { r.status = e; return r }
	if st.n < 2 || i0 < 0 || i0 > 3 || i1 < 0 || i1 > 3 || i0 == i1 { r.status = .REFUSED_OVERFLOW; return r }
	s: Sum
	for e in 0..<1 << uint(st.n - 2) {
		sum_pair(&s, st.amp[e << 2 | i0], st.amp[e << 2 | i1])
	}
	return rho_from_sum(&s, st.sde, false)
}

// Logical qubit |0_L> = |01>, |1_L> = |10>, written |q1 q0>.
reduced_rho_dfs_logical :: proc "contextless" (st: ^State) -> Rho {
	return reduced_rho_pair(st, 1, 2)
}

rho_is_pure :: proc "contextless" (r: ^Rho) -> bool {
	return r.status == .OK_EXACT && r.pur_v == 0 && r.pur_u == i128(1) << uint(r.sde << 1)
}

// Purity == num over 2^shift.
rho_purity_is :: proc "contextless" (r: ^Rho, num: i128, shift: uint) -> bool {
	return r.status == .OK_EXACT && r.pur_v == 0 && r.pur_u << shift == num << uint(r.sde << 1)
}

// Same matrix, whatever the two exponents are.
rho_equal :: proc "contextless" (x, y: ^Rho) -> bool {
	if x.status != .OK_EXACT || y.status != .OK_EXACT { return false }
	top := max(x.sde, y.sde)
	a, b := uint(top - x.sde), uint(top - y.sde)
	p := [8]i64{x.u00, x.v00, x.u11, x.v11, x.r01[0], x.r01[1], x.r01[2], x.r01[3]}
	q := [8]i64{y.u00, y.v00, y.u11, y.v11, y.r01[0], y.r01[1], y.r01[2], y.r01[3]}
	for i in 0..<8 {
		if i128(p[i]) << a != i128(q[i]) << b { return false }
	}
	return true
}

// P(S == E_m) in the computational basis: (u + v*sqrt(2)) over 1 << sde.
fragment_agreement_prob :: proc "contextless" (st: ^State, m: int) -> (u, v: i64, status: Status) {
	if e := check_state_admissible(st); e != .OK_EXACT { return 0, 0, e }
	if m < 1 || m >= int(st.n) { return 0, 0, .REFUSED_OVERFLOW }
	su, sv: i128
	for x in 0..<1 << uint(st.n) {
		if (x >> uint(m) ~ x) & 1 != 0 { continue }
		a, b := oct_norm_sq(st.amp[x])
		su += i128(a)
		sv += i128(b)
	}
	return i64(su), i64(sv), .OK_EXACT
}

Fragment_Knowledge :: enum u8 {
	NONE,    // E_m looks the same for S = 0 and S = 1: no measurement on it says anything
	PARTIAL,
	FULL,    // the two conditional states are orthogonal: some measurement reads S without error
}

// What E_m alone can tell about the bit S in any basis, not just the computational one. Compares the unnormalized
// states of E_m for S = 0 and S = 1.
fragment_knowledge :: proc "contextless" (st: ^State, m: int) -> (k: Fragment_Knowledge, status: Status) {
	if e := check_state_admissible(st); e != .OK_EXACT { return .NONE, e }
	if m < 1 || m >= int(st.n) { return .NONE, .REFUSED_OVERFLOW }
	s: [2]Sum
	bit := 1 << uint(m)
	for x in 0..<1 << uint(st.n) {
		if x & bit == 0 { sum_pair(&s[x & 1], st.amp[x], st.amp[x | bit]) }
	}
	if s[0].u00 + s[0].u11 != s[1].u00 + s[1].u11 || s[0].v00 + s[0].v11 != s[1].v00 + s[1].v11 { return .PARTIAL, .OK_EXACT } // S itself is biased; not classified further
	if s[0] == s[1] { return .NONE, .OK_EXACT }
	a, b := &s[0], &s[1]
	x, y := a.r01, b.r01
	// Tr(rho_0 rho_1) = u + v*sqrt(2). It is zero exactly when the two states are orthogonal.
	u := a.u00 * b.u00 + (a.v00 * b.v00) << 1 + a.u11 * b.u11 + (a.v11 * b.v11) << 1
	v := a.u00 * b.v00 + a.v00 * b.u00 + a.u11 * b.v11 + a.v11 * b.u11
	u += (x[0] * y[0] + x[1] * y[1] + x[2] * y[2] + x[3] * y[3]) << 1
	v += x[1] * y[0] + x[2] * y[1] + x[3] * y[2] - x[0] * y[3] + x[0] * y[1] + x[1] * y[2] + x[2] * y[3] - x[3] * y[0]
	return .FULL if u == 0 && v == 0 else .PARTIAL, .OK_EXACT
}
