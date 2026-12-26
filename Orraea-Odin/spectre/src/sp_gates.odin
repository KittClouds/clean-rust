package spectre

// ============================================================================
// Exact Dyadic Unitary Gates in Z[1/sqrt(2)]: {H, X, Z, CX, CCZ, CCCZ}
// Overflow-proof i64 intermediate butterflies + GCD-2 dyadic renormalization +
// strict exact norm assertion sum(amp[x]^2) == 1 << p2_norm!
// Zero floats, zero `do`, zero heap allocations.
// ============================================================================

sp_init_basis :: proc "contextless" (n_qubits: u8, basis_idx: u16, p2_cap: u8 = 0) -> Spectre_State_64 {
	s: Spectre_State_64
	s.n_qubits = n_qubits
	s.p2_norm = 0
	s.p2_cap = p2_cap
	s.last_meas = 0xFFFF
	s.flags = SP_SF_CLIFFORD_ONLY | SP_SF_NORM_OK
	s.belnap = SP_BELNAP_TRUE
	s.amp[basis_idx & u16((1 << n_qubits) - 1)] = 1
	s.custody_digest = sp_state_digest(&s)
	return s
}

sp_norm_sq :: proc "contextless" (s: ^Spectre_State_64) -> i64 {
	dim := 1 << s.n_qubits
	acc: i64 = 0
	for i in 0 ..< dim {
		a := i64(s.amp[i])
		acc += a * a
	}
	return acc
}

sp_check_norm :: proc "contextless" (s: ^Spectre_State_64) -> bool {
	if s.p2_norm > 60 {
		s.norm_viols += 1
		s.flags &= ~SP_SF_NORM_OK
		s.belnap = SP_BELNAP_CONTESTED
		return false
	}
	ok := sp_norm_sq(s) == (i64(1) << u64(s.p2_norm))
	if ok {
		s.flags |= SP_SF_NORM_OK
	} else {
		s.norm_viols += 1
		s.flags &= ~SP_SF_NORM_OK
		s.belnap = SP_BELNAP_CONTESTED
	}
	return ok
}

sp_renorm_gcd2 :: proc "contextless" (buf: ^[16]i64, dim: int, p2: ^u8) {
	for p2^ >= 2 {
		all_even := true
		for i in 0 ..< dim {
			if (buf[i] & 1) != 0 { all_even = false; break }
		}
		if !all_even { break }
		for i in 0 ..< dim {
			buf[i] >>= 1
		}
		p2^ -= 2
	}
}

sp_commit_buf :: proc "contextless" (s: ^Spectre_State_64, buf: ^[16]i64, dim: int, p2: u8) -> bool {
	p := p2
	sp_renorm_gcd2(buf, dim, &p)
	// Hard coherence horizon check: if next exact norm exponent exceeds p2_cap, caller collapses!
	for i in 0 ..< dim {
		if buf[i] < -32767 || buf[i] > 32767 {
			s.norm_viols += 1
			s.flags &= ~SP_SF_NORM_OK
			return false
		}
		s.amp[i] = i16(buf[i])
	}
	s.p2_norm = p
	s.op_count += 1
	s.tick_t += 1
	ok := sp_check_norm(s)
	s.custody_digest = sp_state_digest(s)
	return ok
}

// Canonical sign normalization (first nonzero amplitude > 0) for quotient manifolds.
sp_canon_sign :: proc "contextless" (s: ^Spectre_State_64) {
	dim := 1 << s.n_qubits
	sign: i16 = 0
	for i in 0 ..< dim {
		if s.amp[i] != 0 { sign = s.amp[i]; break }
	}
	if sign < 0 {
		for i in 0 ..< dim { s.amp[i] = -s.amp[i] }
	}
}

sp_apply_h :: proc "contextless" (s: ^Spectre_State_64, q: u8) -> bool {
	dim := 1 << s.n_qubits
	step := 1 << q
	buf: [16]i64
	for i in 0 ..< dim { buf[i] = i64(s.amp[i]) }
	for i in 0 ..< dim {
		if (i & step) == 0 {
			u := buf[i]
			v := buf[i | step]
			buf[i] = u + v
			buf[i | step] = u - v
		}
	}
	p2_next := s.p2_norm + 1
	// Pre-check hard coherence horizon AFTER GCD-2 renorm!
	sp_renorm_gcd2(&buf, dim, &p2_next)
	if s.p2_cap > 0 && p2_next > s.p2_cap {
		// Exact Born-rule Z-basis collapse triggered by coherence horizon!
		s.flags |= SP_SF_HORIZON_COLLAPSED
		return sp_collapse_z_deterministic(s)
	}
	return sp_commit_buf(s, &buf, dim, p2_next)
}

sp_apply_x :: proc "contextless" (s: ^Spectre_State_64, q: u8) -> bool {
	dim := 1 << s.n_qubits
	step := 1 << q
	for i in 0 ..< dim {
		if (i & step) == 0 {
			s.amp[i], s.amp[i | step] = s.amp[i | step], s.amp[i]
		}
	}
	s.op_count += 1
	s.tick_t += 1
	ok := sp_check_norm(s)
	s.custody_digest = sp_state_digest(s)
	return ok
}

sp_apply_z :: proc "contextless" (s: ^Spectre_State_64, q: u8) -> bool {
	dim := 1 << s.n_qubits
	step := 1 << q
	for i in 0 ..< dim {
		if (i & step) != 0 {
			s.amp[i] = -s.amp[i]
		}
	}
	s.op_count += 1
	s.tick_t += 1
	ok := sp_check_norm(s)
	s.custody_digest = sp_state_digest(s)
	return ok
}

sp_apply_cx :: proc "contextless" (s: ^Spectre_State_64, c, t: u8) -> bool {
	if c == t { return false }
	dim := 1 << s.n_qubits
	cm := 1 << c
	tm := 1 << t
	for i in 0 ..< dim {
		if (i & cm) != 0 && (i & tm) == 0 {
			s.amp[i], s.amp[i | tm] = s.amp[i | tm], s.amp[i]
		}
	}
	s.op_count += 1
	s.tick_t += 1
	ok := sp_check_norm(s)
	s.custody_digest = sp_state_digest(s)
	return ok
}

sp_apply_ccz :: proc "contextless" (s: ^Spectre_State_64, mask: u8) -> bool {
	// Flips sign of any basis state containing all 3 target bits (e.g. 0b111 for standard CCZ).
	dim := 1 << s.n_qubits
	s.flags &= ~SP_SF_CLIFFORD_ONLY
	for i in 0 ..< dim {
		if (u8(i) & mask) == mask {
			s.amp[i] = -s.amp[i]
		}
	}
	s.op_count += 1
	s.tick_t += 1
	ok := sp_check_norm(s)
	s.custody_digest = sp_state_digest(s)
	return ok
}

sp_apply_cccz :: proc "contextless" (s: ^Spectre_State_64, target_state: u16) -> bool {
	// Exact phase oracle flipping target_state on n <= 4.
	dim := 1 << s.n_qubits
	s.flags &= ~SP_SF_CLIFFORD_ONLY
	if int(target_state) < dim {
		s.amp[target_state] = -s.amp[target_state]
	}
	s.op_count += 1
	s.tick_t += 1
	ok := sp_check_norm(s)
	s.custody_digest = sp_state_digest(s)
	return ok
}

sp_apply_encoded_gate :: proc "contextless" (s: ^Spectre_State_64, b: u8) -> bool {
	k, q1, q2 := sp_decode_gate(b)
	switch k {
	case SP_G_H:    return sp_apply_h(s, q1)
	case SP_G_X:    return sp_apply_x(s, q1)
	case SP_G_Z:    return sp_apply_z(s, q1)
	case SP_G_CX:   return sp_apply_cx(s, q1, q2)
	case SP_G_CCZ:  return sp_apply_ccz(s, 0b111)
	case SP_G_CCCZ: return sp_apply_cccz(s, u16((1 << s.n_qubits) - 1))
	}
	return true
}

// Exact integer Grover diffusion D = (2/N) * sum(amp) - amp[x] with exact GCD-2 renorm.
// Uses i64 intermediate arithmetic — zero overflow up to p2 <= 28 inside i16!
sp_apply_grover_diffusion :: proc "contextless" (s: ^Spectre_State_64) -> bool {
	dim := 1 << s.n_qubits
	half_n := i64(dim >> 1)
	sum_a: i64 = 0
	for i in 0 ..< dim { sum_a += i64(s.amp[i]) }
	buf: [16]i64
	for i in 0 ..< dim {
		buf[i] = sum_a - half_n * i64(s.amp[i])
	}
	// Factor of 2/N = 1/half_n => p2 increases by 2*(n - 1).
	p2_next := s.p2_norm + u8(2 * (int(s.n_qubits) - 1))
	sp_renorm_gcd2(&buf, dim, &p2_next)
	if s.p2_cap > 0 && p2_next > s.p2_cap {
		s.flags |= SP_SF_HORIZON_COLLAPSED
		return sp_collapse_z_deterministic(s)
	}
	return sp_commit_buf(s, &buf, dim, p2_next)
}

// Exact rational probability |amp[idx]|^2 / 2^p2_norm (zero floats!).
sp_prob_exact :: proc "contextless" (s: ^Spectre_State_64, idx: int) -> (num, den: u64) {
	a := i64(s.amp[idx])
	return u64(a * a), u64(1) << u64(s.p2_norm)
}
