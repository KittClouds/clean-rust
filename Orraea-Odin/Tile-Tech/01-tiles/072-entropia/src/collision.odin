package entropia

// Collision model: S meets six fresh environment qubits one after the other, each time through CH(S -> E_k).
// After k collisions |rho_01|^2 = 1 over 2^(k+2) and purity = (2^k + 1) over 2^(k+1).

COLLISIONS :: 6

// |+>_S |000000>_E
collision_start :: proc "contextless" (st: ^State) -> Status {
	if e := state_init(st, MAX_QUBITS); e != .OK_EXACT { return e }
	return apply_H(st, 0)
}

collision_forward :: proc "contextless" (st: ^State, steps: int) -> Status {
	if steps < 0 || steps > COLLISIONS { return .REFUSED_OVERFLOW }
	for k in 1..=steps {
		if e := apply_CH(st, 0, k); e != .OK_EXACT { return e }
	}
	return .OK_EXACT
}

collision_reverse :: proc "contextless" (st: ^State, steps: int) -> Status {
	if steps < 0 || steps > COLLISIONS { return .REFUSED_OVERFLOW }
	for k := steps; k >= 1; k -= 1 {
		if e := apply_CH(st, 0, k); e != .OK_EXACT { return e }
	}
	return .OK_EXACT
}

collision_matches_law :: proc "contextless" (r: ^Rho, k: int) -> bool {
	if r.status != .OK_EXACT || r.coh_v != 0 { return false }
	coherence := r.coh_u << uint(k + 2) == i128(1) << uint(r.sde << 1)
	return coherence && rho_purity_is(r, i128(1) << uint(k) + 1, uint(k + 1))
}

Collision_Report :: struct {
	curve:       [COLLISIONS + 1]Rho,
	law_holds:   [COLLISIONS + 1]bool,
	reversed_ok: bool, // all 128 amplitudes and sde came back
	status:      Status,
}

collision_run :: proc "contextless" () -> (rep: Collision_Report) {
	st: State
	if rep.status = collision_start(&st); rep.status != .OK_EXACT { return rep }
	start := st
	for k in 0..=COLLISIONS {
		if k > 0 {
			if rep.status = apply_CH(&st, 0, k); rep.status != .OK_EXACT { return rep }
		}
		rep.curve[k] = reduced_rho_qubit0(&st)
		rep.law_holds[k] = collision_matches_law(&rep.curve[k], k)
	}
	if rep.status = collision_reverse(&st, COLLISIONS); rep.status != .OK_EXACT { return rep }
	rep.reversed_ok = state_equal(&st, &start)
	return rep
}
