package epr

// Two singlets, A-B on qubits 0, 1 and C-D on 2, 3. A Bell measurement on B and C leaves A and D, which never met,
// maximally entangled in each of the four results, but only for someone who is told the result.

Swap_Report :: struct {
	before:       Correlation,    // A-D at the start
	after:        Correlation,    // A-D after the measurement basis change, results not looked at
	per_result:   [4]Correlation, // A-D given result (C << 1 | B)
	chsh:         [4]Chsh,
	probability4: [4]i64,         // four times the chance of each result
	status:       Status,
}

swap_prepare :: proc "contextless" (st: ^State) -> Status {
	if e := prepare_singlet(st, 4); e != .OK { return e }
	return make_singlet(st, 2, 3)
}

swap_measure_basis :: proc "contextless" (st: ^State) -> Status {
	return both(apply_CNOT(st, 1, 2), apply_H(st, 1))
}

// State of A and D given the result. Works for results of chance one quarter, where the factor 2 is exact.
swap_given :: proc "contextless" (st: ^State, result: int, out: ^State) -> Status {
	if e := check_state_admissible(st); e != .OK { return e }
	if st.n != 4 || result < 0 || result > 3 { return .REFUSED_OVERFLOW }
	out^ = {}
	out.n = 2
	su, sv: i64
	for a in 0..<2 {
		for d in 0..<2 {
			x := st.amp[d << 3 | result << 1 | a]
			out.amp[d << 1 | a] = x
			u, v := oct_norm_sq(x)
			su += u
			sv += v
		}
	}
	if sv != 0 || su << 2 != i64(1) << uint(st.sde) { return .REFUSED_NON_UNITARY }
	out.sde = sde_reduce(out.amp[:4], st.sde - 2)
	return check_state_admissible(out)
}

swap_run :: proc "contextless" () -> (rep: Swap_Report) {
	st, ad: State
	if rep.status = swap_prepare(&st); rep.status != .OK { return rep }
	rep.before = correlation(&st, 0, 3)
	if rep.status = swap_measure_basis(&st); rep.status != .OK { return rep }
	rep.after = correlation(&st, 0, 3)
	for k in 0..<4 {
		if rep.status = swap_given(&st, k, &ad); rep.status != .OK { return rep }
		rep.probability4[k] = 1
		rep.per_result[k] = correlation(&ad, 0, 1)
		rep.chsh[k] = chsh_largest(&rep.per_result[k])
	}
	return rep
}

correlation_is_zero :: proc "contextless" (c: ^Correlation) -> bool {
	return c.status == .OK && c.t == {}
}
