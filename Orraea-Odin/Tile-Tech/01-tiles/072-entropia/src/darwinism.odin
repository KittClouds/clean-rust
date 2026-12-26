package entropia

// How the environment keeps records of S. All arrangements start from |+>_S |000000>_E on 7 qubits.

FRAGMENTS :: 6

Darwin_Mode :: enum u8 {
	BRANCHED,    // CNOT(S -> E_1..E_6): six copies of the bit
	LOST_ONE,    // E_1..E_5 uncomputed, E_6 left
	UNCOMPUTED,  // all six uncomputed
	SCRAMBLED,   // branched, then H on every E_m. The record moves to the X basis; it is not destroyed
	PARITY,      // S is the parity of E_1..E_6: really hidden from every single fragment, in every basis
}

darwin_prepare :: proc "contextless" (st: ^State, mode: Darwin_Mode) -> Status {
	if e := collision_start(st); e != .OK_EXACT { return e }
	if mode == .PARITY {
		for m in 1..<FRAGMENTS {
			if e := apply_H(st, m); e != .OK_EXACT { return e }
		}
		for q in 0..<FRAGMENTS {
			if e := apply_CNOT(st, q, FRAGMENTS); e != .OK_EXACT { return e }
		}
		return .OK_EXACT
	}
	for m in 1..=FRAGMENTS {
		if e := apply_CNOT(st, 0, m); e != .OK_EXACT { return e }
	}
	undo := 0
	#partial switch mode {
	case .LOST_ONE:   undo = FRAGMENTS - 1
	case .UNCOMPUTED: undo = FRAGMENTS
	case .SCRAMBLED:
		for m in 1..=FRAGMENTS {
			if e := apply_H(st, m); e != .OK_EXACT { return e }
		}
	}
	for m in 1..=undo {
		if e := apply_CNOT(st, 0, m); e != .OK_EXACT { return e }
	}
	return .OK_EXACT
}

Darwin_Report :: struct {
	rho:       Rho,
	agree_u:   [FRAGMENTS]i64, // P(S == E_m) numerators over 1 << rho.sde
	agree_v:   [FRAGMENTS]i64,
	knowledge: [FRAGMENTS]Fragment_Knowledge,
	certain:   u32,            // fragments with P = 1
	coin_flip: u32,            // fragments with P = 1 over 2
	status:    Status,
}

darwin_run :: proc "contextless" (mode: Darwin_Mode) -> (rep: Darwin_Report) {
	st: State
	if rep.status = darwin_prepare(&st, mode); rep.status != .OK_EXACT { return rep }
	rep.rho = reduced_rho_qubit0(&st)
	if rep.status = rep.rho.status; rep.status != .OK_EXACT { return rep }
	den := i64(1) << uint(st.sde)
	for i in 0..<FRAGMENTS {
		u, v, e := fragment_agreement_prob(&st, i + 1)
		k, f := fragment_knowledge(&st, i + 1)
		if e != .OK_EXACT || f != .OK_EXACT { rep.status = e if e != .OK_EXACT else f; return rep }
		rep.agree_u[i], rep.agree_v[i], rep.knowledge[i] = u, v, k
		if v == 0 && u == den { rep.certain += 1 }
		if v == 0 && u << 1 == den { rep.coin_flip += 1 }
	}
	return rep
}
