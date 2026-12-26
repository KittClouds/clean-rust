package epr

@(private)
both :: #force_inline proc "contextless" (a, b: Status) -> Status {
	return a if a != .OK else b
}

// (|01> - |10>) over sqrt(2) on qubits a and b that are both |0>, up to a sign.
make_singlet :: proc "contextless" (st: ^State, a, b: int) -> Status {
	e := both(apply_X(st, a), apply_X(st, b))
	return both(both(e, apply_H(st, a)), apply_CNOT(st, a, b))
}

// (|000> + |111>) over sqrt(2)
prepare_ghz :: proc "contextless" (st: ^State) -> Status {
	e := both(state_init(st, 3), apply_H(st, 0))
	return both(both(e, apply_CNOT(st, 0, 1)), apply_CNOT(st, 0, 2))
}

// Singlet on qubits 0 and 1, |0> on the others.
prepare_singlet :: proc "contextless" (st: ^State, n: int) -> Status {
	if n < 2 { return .REFUSED_OVERFLOW }
	if e := state_init(st, n); e != .OK { return e }
	return make_singlet(st, 0, 1)
}
