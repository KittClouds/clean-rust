package epr

// Three parties. M = <XXX> - <XYY> - <YXY> - <YYX>. Fixed answers give at most 2, the GHZ state gives 4.

Mermin_Report :: struct {
	corr:            [4]Real, // XXX, XYY, YXY, YYX over 1 << sde[i]
	sde:             [4]i32,
	value:           i64,     // M, a whole number for GHZ
	local_max:       int,     // over all 64 ways to fix the six answers
	local_plus2:     int,
	local_minus2:    int,
	local_all_four:  int,     // strategies that give all four GHZ correlations: must be none
	local_best_hits: int,     // most of the four that one strategy gets right
	status:          Status,
}

mermin_run :: proc "contextless" () -> (rep: Mermin_Report) {
	st: State
	if rep.status = prepare_ghz(&st); rep.status != .OK { return rep }
	settings := [4][MAX_QUBITS]int{{0, 0, 0, 0}, {0, 2, 2, 0}, {2, 0, 2, 0}, {2, 2, 0, 0}}
	signs: [4]int
	for r, i in settings {
		rep.corr[i], rep.sde[i], rep.status = born_parity(&st, 7, r)
		if rep.status != .OK { return rep }
		one := i64(1) << uint(rep.sde[i])
		if rep.corr[i] == {one, 0} { signs[i] = 1 } else if rep.corr[i] == {-one, 0} { signs[i] = -1 }
		rep.value += i64(signs[i]) if i == 0 else i64(-signs[i])
	}
	for mask in 0..<64 {
		// bit set means +1; order x0 y0 x1 y1 x2 y2
		s: [6]int
		for k in 0..<6 { s[k] = 1 if mask >> uint(k) & 1 != 0 else -1 }
		p := [4]int{s[0] * s[2] * s[4], s[0] * s[3] * s[5], s[1] * s[2] * s[5], s[1] * s[3] * s[4]}
		m := p[0] - p[1] - p[2] - p[3]
		hits := 0
		for k in 0..<4 { hits += 1 if p[k] == signs[k] else 0 }
		rep.local_max = max(rep.local_max, m, -m)
		rep.local_plus2 += 1 if m == 2 else 0
		rep.local_minus2 += 1 if m == -2 else 0
		rep.local_all_four += 1 if hits == 4 else 0
		rep.local_best_hits = max(rep.local_best_hits, hits)
	}
	return rep
}
