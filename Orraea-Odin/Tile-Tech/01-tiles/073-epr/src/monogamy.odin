package epr

// Toner and Verstraete: when A uses the same two measurements towards B and C, S_AB^2 + S_AC^2 <= 8. Here the left side
// is maximized over all choices from the 18 directions: A's pair is shared, B and C choose freely.

Monogamy_Report :: struct {
	largest:  Real,   // largest S_AB^2 + S_AC^2, over 1 << shift
	s_ab:     Real,   // the two values there, over 1 << (sde + 1)
	s_ac:     Real,
	a:        [2]int, // A's directions there
	shift:    i32,
	status:   Status, // OK_BOUND_HELD, or OK_ABOVE_QUANTUM if the theorem were wrong
}

monogamy_run :: proc "contextless" (st: ^State) -> (rep: Monogamy_Report) {
	if st.n < 3 { rep.status = .REFUSED_OVERFLOW; return rep }
	ab, ac := correlation(st, 0, 1), correlation(st, 0, 2)
	if e := both(ab.status, ac.status); e != .OK { rep.status = e; return rep }
	tb, tc: Table
	table_fill(&ab, &tb)
	table_fill(&ac, &tc)
	rep.shift = (ab.sde + 1) << 1
	for a0 in 0..<DIRECTIONS {
		for a1 in 0..<DIRECTIONS {
			sb, sc := best_reply(&tb, a0, a1), best_reply(&tc, a0, a1)
			total := real_mul(sb, sb) + real_mul(sc, sc)
			if real_less(rep.largest, total) { rep.largest, rep.s_ab, rep.s_ac, rep.a = total, sb, sc, {a0, a1} }
		}
	}
	rep.status = .OK_ABOVE_QUANTUM if real_less({i64(8) << uint(rep.shift), 0}, rep.largest) else .OK_BOUND_HELD
	return rep
}

@(private)
best_reply :: proc "contextless" (t: ^Table, a0, a1: int) -> Real {
	p, m := t[a0][0] + t[a1][0], t[a0][0] - t[a1][0]
	for b in 1..<DIRECTIONS {
		x, y := t[a0][b] + t[a1][b], t[a0][b] - t[a1][b]
		if real_less(p, x) { p = x }
		if real_less(m, y) { m = y }
	}
	return p + m
}
