package ak

import "core:math/bits"

// Public operations. Each returns one sealed receipt; a refusal is a receipt too.

@(private)
pack_pauli :: #force_inline proc "contextless" (p: Pauli) -> u64 {
	return u64(p.x) | u64(p.z) << 8
}

// result = r, aux = fault masks, metric = matching amplitudes over all, depth = syndrome
op_phase3 :: proc "contextless" (ch: ^Chain, r: int, fault: Pauli) -> Ak_Receipt_64 {
	t := phase3_trial(r, fault)
	return emit(ch, .PHASE3_ECC, t.status, u64(r & 7), pack_pauli(fault), i64(t.matching), i64(t.size), t.syndrome, 0, 8)
}

op_code5 :: proc "contextless" (ch: ^Chain, r: int, fault: Pauli) -> Ak_Receipt_64 {
	t := code5_trial(r, fault)
	return emit(ch, .CODE5_ECC, t.status, u64(r & 7), pack_pauli(fault), i64(t.matching), i64(t.size), t.syndrome, 0, 6)
}

// result = fault number, aux = mode, metric = D0, depth = syndrome
op_recoherence :: proc "contextless" (ch: ^Chain, fault: int, mode: Recoherence_Mode) -> Ak_Receipt_64 {
	t := recoherence_run(fault, mode)
	return emit(ch, .CORR_RECOHERENCE, t.status, u64(fault), u64(mode), t.d0, t.den, t.syndrome, 0, 13)
}

// result = first pair at the minimum, aux = pairs at the minimum, metric = distance over 64, depth = steps
op_census :: proc "contextless" (ch: ^Chain, book: ^Codebook, steps: int) -> Ak_Receipt_64 {
	c := census_run(book, steps)
	if refused(c.status) { return emit(ch, .DYN_CODEBOOK, c.status, 0, 0, 0, 0, 0, 0, 0) }
	status := c.status if c.reversal_errors == 0 else Status.REFUSED_CORRUPTED
	return emit(ch, .DYN_CODEBOOK, status, u64(c.pair[0]) | u64(c.pair[1]) << 16, u64(c.pairs_at_min), i64(c.d_min), 64, steps, c.radius, u32(c.pairs))
}

// result = origin, aux = received word, metric = flips over 64, depth = flips, fiber = codewords at that distance
op_decode :: proc "contextless" (ch: ^Chain, book: ^Codebook, received: u64, radius: int) -> Ak_Receipt_64 {
	d := codebook_decode(book, received, radius)
	return emit(ch, .DYN_CODEBOOK, d.status, u64(d.origin), received, i64(d.distance), 64, d.distance, d.ties, ORIGINS)
}

op_tier1 :: proc "contextless" (ch: ^Chain, received: u64, steps: int) -> Ak_Receipt_64 {
	o, status := tier1_origin(received, steps)
	return emit(ch, .DYN_CODEBOOK, status, u64(o), received, 0, 1, steps if steps_ok(steps) else 0, 1 if status == .OK_UNIQUE_ORIGIN else 0, 1)
}

// result = the origin, aux = erased cells, metric = origins left over ways tried, fiber = origins left. While more than
// one is left (and at most 12), depth is the number of erased cells to look up in the worst case.
op_fiber :: proc "contextless" (ch: ^Chain, final, erased: u64, steps: int) -> Ak_Receipt_64 {
	f := past_fiber(final, erased, steps)
	origin, depth := 0, 0
	for w, k in f.origins {
		if w != 0 { origin = k << 6 + int(bits.count_trailing_zeros(w)); break }
	}
	if f.status == .REFUSED_FIBER_OPEN {
		if p, ok := fiber_questions(&f, erased, steps); ok { depth, _ = exact_minimax_depth(&p) }
	}
	return emit(ch, .MINIMAX_RETRO, f.status, u64(origin), erased, i64(f.count), i64(f.tried), depth, f.count, u32(f.tried))
}

// result = exact depth, aux = greedy and fixed depth, metric = exact over greedy, fiber = candidates
op_minimax :: proc "contextless" (ch: ^Chain, p: ^Question_Set) -> Ak_Receipt_64 {
	e, s1 := exact_minimax_depth(p)
	g, s2 := greedy_worst_depth(p)
	f, _ := fixed_worst_depth(p)
	status := s1 if s1 != .OK_EXACT else s2
	return emit(ch, .MINIMAX_RETRO, status, u64(e), u64(g) | u64(f) << 8, i64(e), i64(max(g, 1)), e, p.m if status != .REFUSED_OVERFLOW else 0, u32(p.n & 31))
}

// result = fragment, aux = mode and basis, metric = chance of agreement
op_basis :: proc "contextless" (ch: ^Chain, mode: Witness_Mode, fragment: int, basis: Basis) -> Ak_Receipt_64 {
	st: State
	h: i64
	e := witness_prepare(&st, mode)
	if e == .OK_EXACT { h, e = basis_agreement(&st, fragment, basis) }
	return emit(ch, .BASIS_RETRO, e, u64(fragment), u64(mode) | u64(basis) << 8, h, 2, 0, 0, 14)
}
