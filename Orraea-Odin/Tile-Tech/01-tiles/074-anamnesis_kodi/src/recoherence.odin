package ak

// S is qubit 0, its partner E_L is one logical qubit of the 5-qubit code on qubits 1 to 5:
// (|0>|0_L> + |1>|1_L>) over sqrt(2). Uncoupling flips E_L back with XXXXX where S is 1, then H on S. D0 is the chance to
// find S in 0 afterwards; 1 means that S has all its coherence back.

Recoherence_Mode :: enum u8 {
	RAW,       // no repair
	REPAIRED,  // syndrome of E_L read, fault undone on E_L only
	PROJECTED, // repaired, then E_L forced to |0_L>: that reads out S and destroys the superposition
}

Recoherence_Report :: struct {
	d0, den:  i64,
	syndrome: int,
	status:   Status,
}

recoherence_start :: proc "contextless" (st: ^State) -> Status {
	st^ = {}
	st.n, st.sde = 6, CODE5_SDE + 1
	for x in 0..<uint(32) {
		if CODE5_SUPP0 >> x & 1 != 0 { st.amp[x << 1] = -ONE if CODE5_NEG0 >> x & 1 != 0 else ONE }
		if CODE5_SUPP1 >> x & 1 != 0 { st.amp[x << 1 | 1] = -ONE if CODE5_NEG1 >> x & 1 != 0 else ONE }
	}
	return check_state_admissible(st)
}

recoherence_uncouple :: proc "contextless" (st: ^State) -> Status {
	for q in 1..<6 {
		if e := apply_CNOT(st, 0, q); e != .OK_EXACT { return e }
	}
	return apply_H(st, 0)
}

// Keeps the part with E_L in |0_L> and scales it back to norm 1. Works when the chance of that part is one half.
recoherence_project :: proc "contextless" (st: ^State) -> Status {
	if e := check_state_admissible(st); e != .OK_EXACT { return e }
	if st.n != 6 || st.sde > 32 { return .REFUSED_OVERFLOW }
	out := State{n = 6, sde = st.sde + CODE5_SDE << 1 - 1}
	for s in 0..<uint(2) {
		overlap: Octava
		for x in 0..<uint(32) {
			if CODE5_SUPP0 >> x & 1 != 0 { overlap += -st.amp[x << 1 | s] if CODE5_NEG0 >> x & 1 != 0 else st.amp[x << 1 | s] }
		}
		for x in 0..<uint(32) {
			if CODE5_SUPP0 >> x & 1 != 0 { out.amp[x << 1 | s] = -overlap if CODE5_NEG0 >> x & 1 != 0 else overlap }
		}
	}
	if e := check_state_admissible(&out); e != .OK_EXACT { return e }
	out.sde = sde_reduce(out.amp[:64], out.sde)
	st^ = out
	return .OK_EXACT
}

// Chance of 0 on qubit 0 as a fraction with denominator 1 << shift. Refused when it is no such fraction.
chance_of_zero :: proc "contextless" (st: ^State, shift: uint) -> (num: i64, status: Status) {
	if e := check_state_admissible(st); e != .OK_EXACT { return 0, e }
	if shift > 30 || st.sde > 32 { return 0, .REFUSED_OVERFLOW }
	su, sv: i64
	for i in 0..<1 << uint(st.n) {
		if i & 1 != 0 { continue }
		u, v := oct_norm_sq(st.amp[i])
		su += u
		sv += v
	}
	scaled := su << shift
	num = scaled >> uint(st.sde)
	if sv != 0 || num << uint(st.sde) != scaled { return 0, .REFUSED_NON_UNITARY }
	return num, .OK_EXACT
}

recoherence_run :: proc "contextless" (fault: int, mode: Recoherence_Mode) -> (rep: Recoherence_Report) {
	p, ok := fault_pauli(fault, 5)
	if !ok { rep.status = .REFUSED_OVERFLOW; return rep }
	st: State
	if rep.status = recoherence_start(&st); rep.status != .OK_EXACT { return rep }
	if rep.status = pauli_apply(&st, {p.x << 1, p.z << 1}); rep.status != .OK_EXACT { return rep }
	done: Status
	if mode == .RAW {
		rep.syndrome, done = code5_syndrome(&st, 1)
	} else {
		rep.syndrome, done = code5_repair(&st, 1)
	}
	rep.status = done
	if refused(done) { return rep }
	shift := uint(4)
	if mode == .PROJECTED {
		if e := recoherence_project(&st); e != .OK_EXACT { rep.status = e; return rep }
		shift = 5
	}
	if e := recoherence_uncouple(&st); e != .OK_EXACT { rep.status = e; return rep }
	e: Status
	if rep.d0, e = chance_of_zero(&st, shift); e != .OK_EXACT { rep.status = e; return rep }
	rep.den = 1 << shift
	return rep
}
