package entropia

// Decoherence-free subspace on 4 qubits (q0, q1 the pair, q2 = E0, q3 = E1), and the phase-damping channel in two
// forms: as a unitary with a traced-out partner (Stinespring) and as a sum of two Kraus operators.

Dfs_Mode :: enum u8 {
	COLLECTIVE,  // both qubits write into E0
	UNENCODED,   // the same noise on (|00> + zeta^r |01>)
	INDEPENDENT, // q0 writes into E0, q1 into E1
}

// Encoded input is (|01> + zeta^r |10>), both over sqrt(2).
dfs_prepare :: proc "contextless" (st: ^State, mode: Dfs_Mode, r: int) -> Status {
	if e := state_init(st, 4); e != .OK_EXACT { return e }
	if e := apply_H(st, 0); e != .OK_EXACT { return e }
	if mode == .UNENCODED {
		if e := apply_phase(st, 0, r); e != .OK_EXACT { return e }
	} else {
		if e := apply_CNOT(st, 0, 1); e != .OK_EXACT { return e }
		if e := apply_X(st, 0); e != .OK_EXACT { return e }
		if e := apply_phase(st, 1, r); e != .OK_EXACT { return e }
	}
	return .OK_EXACT
}

dfs_noise :: proc "contextless" (st: ^State, mode: Dfs_Mode) -> Status {
	if e := apply_CNOT(st, 0, 2); e != .OK_EXACT { return e }
	return apply_CNOT(st, 1, 3 if mode == .INDEPENDENT else 2)
}

// The unencoded qubit is q0 itself, the encoded one the pair block on |01>, |10>.
dfs_run :: proc "contextless" (mode: Dfs_Mode, r: int) -> (rho: Rho) {
	st: State
	if rho.status = dfs_prepare(&st, mode, r); rho.status != .OK_EXACT { return rho }
	if rho.status = dfs_noise(&st, mode); rho.status != .OK_EXACT { return rho }
	return reduced_rho_qubit0(&st) if mode == .UNENCODED else reduced_rho_dfs_logical(&st)
}

// sum_i K_i rho K_i^dagger with K_0 = diag(1, 1 over sqrt(2)), K_1 = diag(0, 1 over sqrt(2)). Over the common
// denominator 2 the diagonals of K_i are (sqrt(2), 1) and (0, 1) with one sqrt(2) taken out of each.
kraus_ch_dephase_rho :: proc "contextless" (rho: ^Rho) -> (out: Rho) {
	in_ := rho^
	rho_finish(&in_)
	if in_.status != .OK_EXACT { out.status = in_.status; return out }
	if in_.leak_u != 0 || in_.leak_v != 0 { out.status = .REFUSED_NON_UNITARY; return out }
	if in_.sde > SAFE_MAX_SDE { out.status = .REFUSED_OVERFLOW; return out }
	out.sde = in_.sde + 1
	// K_0 term: 00 gets sqrt(2)*sqrt(2), 11 gets 1, 01 gets sqrt(2)
	out.u00, out.v00 = in_.u00 << 1, in_.v00 << 1
	out.u11, out.v11 = in_.u11, in_.v11
	out.r01 = oct_mul_sqrt2(in_.r01)
	// K_1 term: only 11
	out.u11 += in_.u11
	out.v11 += in_.v11
	rho_finish(&out)
	return out
}

// Same channel through CH(q0 -> partner) on a partner that must still be in |0>.
stinespring_ch_dephase :: proc "contextless" (st: ^State, partner: int) -> (out: Rho) {
	if st.n < 1 || st.n > MAX_QUBITS || partner < 1 || partner >= int(st.n) { out.status = .REFUSED_OVERFLOW; return out }
	for x in 0..<1 << uint(st.n) {
		if x >> uint(partner) & 1 != 0 && st.amp[x] != ZERO { out.status = .REFUSED_NON_UNITARY; return out }
	}
	next := st^
	if out.status = apply_CH(&next, 0, partner); out.status != .OK_EXACT { return out }
	return reduced_rho_qubit0(&next)
}

// Both forms on (|0> + zeta^r |1>) over sqrt(2).
kraus_compare_octant :: proc "contextless" (r: int) -> (same: bool, kraus, stinespring: Rho) {
	st: State
	if state_init(&st, 2) != .OK_EXACT || apply_H(&st, 0) != .OK_EXACT || apply_phase(&st, 0, r) != .OK_EXACT { return false, kraus, stinespring }
	before := reduced_rho_qubit0(&st)
	kraus = kraus_ch_dephase_rho(&before)
	stinespring = stinespring_ch_dephase(&st, 1)
	return rho_equal(&kraus, &stinespring), kraus, stinespring
}

// |0> or |1> through the channel.
kraus_pointer_state :: proc "contextless" (bit: int) -> (rho: Rho) {
	st: State
	if rho.status = state_init(&st, 2, bit & 1); rho.status != .OK_EXACT { return rho }
	return stinespring_ch_dephase(&st, 1)
}
