package catbox

// Largest K3 over all 8 histories of three definite values, and largest |K4| over all 16 of four.
macrorealist_bounds :: proc "contextless" () -> (k3, k4: i64) {
	k3 = -4
	for h in 0 ..< 16 {
		q: [4]i64
		for &v, i in q { v = 1 - 2 * i64(h >> uint(i) & 1) }
		k3 = max(k3, q[0] * q[1] + q[1] * q[2] - q[0] * q[2])
		k4 = max(k4, abs(q[0] * q[1] + q[1] * q[2] + q[2] * q[3] - q[0] * q[3]))
	}
	return
}

// Correlator of the values now and `steps` turns of 45 degrees later, starting from zero. With peek, every value in
// between is copied to a fresh qubit first.
two_time :: proc "contextless" (s: ^State, steps: uint, peek: bool) -> Exact {
	state_zero(s, 4)
	for t in 1 ..= steps {
		apply_M1_rot45(s, 0)
		if peek && t < steps { apply_CNOT(s, 0, t) }
	}
	return parity_z(s, 1)
}

// value = K3 = 2 C(1) - C(2), or K4 = 3 C(1) - C(3).
leggett_garg :: proc "contextless" (terms: u32, peek: bool) -> Outcome {
	s: State
	if terms != 3 && terms != 4 { return {status = .REFUSED_OVERFLOW} }
	total: Exact
	ops := u32(0)
	one := two_time(&s, 1, peek)
	ops += s.ops
	for _ in 1 ..< terms { total = exact_add(total, one) }
	total = exact_add(total, exact_neg(two_time(&s, uint(terms - 1), peek)))
	s.ops += ops
	bound := i64(terms - 2)
	beyond := exact_cmp(total, bound) > 0 || (terms == 4 && exact_cmp(total, -bound) < 0)
	return finish(&s, total, u64(bound), .OK_VIOLATION_EXACT if beyond else .OK_BOUND_HELD)
}
