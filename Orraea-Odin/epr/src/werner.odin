package epr

// Werner state p |singlet><singlet| + (1 - p) I over 4 with p = a over 64. The white noise is mixed in as the four basis
// states with equal weight, so the threshold comes out of the state and is not put in as a formula.

WERNER_STEPS :: 64
WERNER_SDE   :: i32(9)

werner_correlation :: proc "contextless" (a: int) -> (c: Correlation) {
	if a < 0 || a > WERNER_STEPS { c.status = .REFUSED_INPUT; return c }
	st: State
	if c.status = prepare_singlet(&st, 2); c.status != .OK { return c }
	pure := correlation(&st, 0, 1)
	if pure.status != .OK || pure.sde != 1 { c.status = .REFUSED_NON_UNITARY; return c }
	add_scaled(&c.t, &pure.t, i64(a) << 2) // a over 64, times 1 over 2, on denominator 512
	for x in 0..<4 {
		if c.status = state_init(&st, 2, x); c.status != .OK { return c }
		basis := correlation(&st, 0, 1)
		add_scaled(&c.t, &basis.t, i64(WERNER_STEPS - a) << 1)
	}
	c.sde = WERNER_SDE
	return c
}

@(private)
add_scaled :: proc "contextless" (to, from: ^[3][3]Real, k: i64) {
	for i in 0..<3 {
		for j in 0..<3 { to[i][j] += {from[i][j][0] * k, from[i][j][1] * k} }
	}
}

werner_chsh :: proc "contextless" (a: int) -> Chsh {
	c := werner_correlation(a)
	return chsh_largest(&c)
}
