package catbox

// What an experiment finds: the exact value, a second result, and what became of the state.
Outcome :: struct {
	value:  Exact,
	result: u64,
	status: Catbox_Status,
	ops:    u32,
}

// Reads the outcome off a finished state, or passes a refusal on.
@(private)
finish :: proc "contextless" (s: ^State, value: Exact, result: u64, status: Catbox_Status) -> Outcome {
	verdict := check_state_admissible(s)
	if verdict != .OK_COHERENT { return {status = verdict, ops = s.ops} }
	return {value, result, status, s.ops}
}

@(private)
pack :: proc "contextless" (a, b: i64, shift: i32) -> u64 { return u64(a) | u64(b) << 16 | u64(shift) << 32 }

// Four-qubit cat with relative phase z^r. value = <XXXX>; result = alive | dead << 16 | shift << 32.
cat_parity :: proc "contextless" (r: u32) -> Outcome {
	s: State
	prepare_cat_box(&s, 4, 4, r)
	alive, dead := open_box_z_marginals(&s, 4)
	seen := pack(alive.u, dead.u, alive.shift)
	e := global_x_parity_expectation(&s, 4)
	return finish(&s, e, seen, .OK_COHERENT)
}

// The coin: |0000> or |1111>, one or the other and never both.
coin_parity :: proc "contextless" (dead: bool) -> Outcome {
	s: State
	state_zero(&s, 4)
	if dead {
		for q in uint(0) ..< 4 { apply_X(&s, q) }
	}
	a, d := open_box_z_marginals(&s, 4)
	seen := pack(a.u, d.u, a.shift)
	e := global_x_parity_expectation(&s, 4)
	return finish(&s, e, seen, .OK_DECOHERED)
}

// Overlap left between the two branches after one qubit has met one environment qubit in |+> through a controlled
// quarter turn (r = 2) or its reverse (r = 6): (1 + i)/2 or (1 - i)/2. Read off the two-qubit state.
@(private)
overlap :: proc "contextless" (s: ^State, r: u32) -> (o: Octava, sde: i32) {
	state_zero(s, 2)
	apply_H(s, 0)
	apply_H(s, 1)
	apply_CRz(s, 0, 1, r)
	// Branch 1 against branch 0: sum of conj(branch 0) * branch 1. Branch 0 is real and equal on both lanes.
	o = s.amp[1] + s.amp[3]
	if s.amp[0] != s.amp[2] || s.amp[0] != {1, 0, 0, 0} { s.status = .REFUSED_NON_UNITARY }
	return o, 2 * s.sde - 2 // both branches carry the scale once, and each weighs one half
}

oct_mul :: proc "contextless" (x, y: Octava) -> (z: Octava) {
	t := y
	for c in x {
		for v, i in t { z[i] += c * v }
		t = oct_mul_z(t)
	}
	return
}

// Every cat qubit meets its own environment qubit once. value = purity of the cat; result = k with squared coherence
// 2^-k. The environments factorise, so the coherence is one half times the product of the overlaps.
damp :: proc "contextless" (cat: u32) -> Outcome {
	s: State
	if cat < 1 || cat > MAX_QUBITS { return {status = .REFUSED_OVERFLOW} }
	total, sde, ops := Octava{1, 0, 0, 0}, i32(2), u32(0)
	for _ in 0 ..< cat {
		o, e := overlap(&s, 2)
		total = oct_mul(total, o)
		sde += e
		ops += s.ops
	}
	// purity = 1/2 + 2 |coherence|^2, over 2^(sde - 1)
	m := oct_norm_sq(total)
	value := Exact{{1 << uint(sde - 2) + m.u, m.v}, sde - 1}
	level := sde
	for m.u & 1 == 0 && m.v == 0 {
		m.u >>= 1
		level -= 1
	}
	for value.u & 1 == 0 && value.v & 1 == 0 {
		value.u >>= 1
		value.v >>= 1
		value.shift -= 1
	}
	s.ops = ops
	return finish(&s, value, u64(level), .OK_DECOHERED)
}

// The same with real environment qubits, up to three cat qubits in six: purity from the whole state.
damp_in_full :: proc "contextless" (cat: uint) -> Outcome {
	s: State
	if cat < 1 || cat > 3 { return {status = .REFUSED_OVERFLOW} }
	prepare_cat_box(&s, 2 * cat, cat, 0)
	for q in 0 ..< cat {
		apply_H(&s, cat + q)
		apply_CRz(&s, q, cat + q, 2)
	}
	branch := 1 << cat - 1
	c: Octava
	alive, dead := i64(0), i64(0)
	for e in 0 ..< 1 << cat {
		a, b := s.amp[(e << cat) & (SIZE - 1)], s.amp[(e << cat | branch) & (SIZE - 1)]
		c += oct_mul(oct_conj(a), b)
		alive += oct_norm_sq(a).u
		dead += oct_norm_sq(b).u
	}
	m := oct_norm_sq(c)
	value := Exact{{alive * alive + dead * dead + 2 * m.u, 2 * m.v}, 2 * s.sde}
	return finish(&s, value, 0, .OK_DECOHERED)
}

// Five-qubit cat; with peek, one outside qubit copies qubit `from`. value = <XXXXX>.
photon_peek :: proc "contextless" (peek: bool, from: u32) -> Outcome {
	s: State
	prepare_cat_box(&s, 6, 5, 0)
	if peek { apply_CNOT(&s, uint(min(from, 5)), 5) }
	if from > 4 { s.status = .REFUSED_OVERFLOW }
	e := global_x_parity_expectation(&s, 5)
	return finish(&s, e, 0, .OK_DECOHERED if peek else .OK_COHERENT)
}

// Every qubit of the cat turns by one octant; value = <X..X> = cos(K * 45 degrees).
heisenberg :: proc "contextless" (cat: u32) -> Outcome {
	s: State
	n := uint(cat)
	prepare_cat_box(&s, n, n, 0)
	for q in 0 ..< n { apply_Rz_octant(&s, q, 1) }
	e := global_x_parity_expectation(&s, n)
	return finish(&s, e, 0, .OK_COHERENT)
}

// Parities of neighbouring qubits, bit i = q_i xor q_(i+1). ok only when every branch gives the same answer, so that
// reading them out tells nothing about which branch holds.
z_syndrome :: proc "contextless" (s: ^State, n_cat: uint) -> (syndrome: uint, ok: bool) {
	first := true
	for a, x in s.amp[:size_of_state(s)] {
		if a == {} { continue }
		here := (uint(x) ~ uint(x) >> 1) & (1 << (n_cat - 1) - 1)
		if !first && here != syndrome { return 0, false }
		syndrome, first = here, false
	}
	return syndrome, !first
}

// Flips the fewest qubits that explain the syndrome. That makes at most half the qubits wrong.
z_repair :: proc "contextless" (s: ^State, n_cat, syndrome: uint) {
	flip := uint(0) // qubit 0 taken as right
	for q in 1 ..< n_cat { flip |= (flip >> (q - 1) ~ syndrome >> (q - 1)) & 1 << q }
	all := uint(1) << n_cat - 1
	if 2 * uint(bits_set(flip)) > n_cat { flip ~= all }
	for q in 0 ..< n_cat {
		if flip >> q & 1 == 1 { apply_X(s, q) }
	}
}

@(private)
bits_set :: proc "contextless" (x: uint) -> (n: int) {
	for t := x; t != 0; t &= t - 1 { n += 1 }
	return
}

NO_FAULT :: u32(7)

// Four-qubit sensor with an optional flipped qubit before the field. value = <XXXX>; result = syndrome.
ecc_sense :: proc "contextless" (fault: u32, repair: bool) -> Outcome {
	s: State
	prepare_cat_box(&s, 4, 4, 0)
	if fault != NO_FAULT { apply_X(&s, uint(fault)) }
	syndrome, clear := z_syndrome(&s, 4)
	if !clear && s.status < .REFUSED_OVERFLOW { s.status = .REFUSED_NON_UNITARY }
	if repair { z_repair(&s, 4, syndrome) }
	for q in uint(0) ..< 4 { apply_Rz_octant(&s, q, 1) }
	e := global_x_parity_expectation(&s, 4)
	return finish(&s, e, u64(syndrome), .OK_REPAIRED if repair && syndrome != 0 else .OK_COHERENT)
}
