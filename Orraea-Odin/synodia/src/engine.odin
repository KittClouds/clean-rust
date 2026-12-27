// The sheet on the exact engine: its cells are qubits at, at + 1, ... of a stabilizer state.
package synodia

import st "../stab"

// The letters of one check: Z on the cells of a flip check, X on those of a phase check.
check_letters :: proc "contextless" (g: ^Graph, k, at: int) -> (p: st.Pauli) {
	i, j := int(g.plaquette[k].x), int(g.plaquette[k].y)
	for r in max(i - 1, 0) ..< min(i + 1, g.d) {
		for c in max(j - 1, 0) ..< min(j + 1, g.d) {st.put(&p, at + r * g.d + c, .Z if g.kind == .FLIP else .X)}
	}
	return
}
// What is stored: X down the first column, Z along the first row, Y both.
stored :: proc "contextless" (d, at: int, l: st.Letter) -> (p: st.Pauli) {
	for i in 0 ..< d {
		if l == .X || l == .Y {st.put(&p, at + i * d, .X)}
		if l == .Z || l == .Y {st.put(&p, at + i, .Z)}
	}
	if l == .Y {st.put(&p, at, .Y)}
	return
}

// Measures p and, if it is not as wanted, applies `turn`, which must not commute with p.
steer :: proc "contextless" (s: ^st.State, p, turn: ^st.Pauli, minus := false) {
	if got, _ := st.measure(s, p); got != minus {st.apply(s, turn)}
}

// Measures every check of both kinds, heals, and applies the repair. Cells in |0> become a sheet that stores |0>.
heal_sheet :: proc "contextless" (s: ^st.State, p: ^Pair_Healer, at: int, by: Healer) -> bool {
	for v in 0 ..< p.flips.checks {
		a, b := check_letters(&p.flips, v, at), check_letters(&p.phases, v, at)
		p.seen_f[v], _ = st.measure(s, &a)
		p.seen_p[v], _ = st.measure(s, &b)
	}
	heal_pair(p, by, 0) or_return
	fix: st.Pauli
	for c in 0 ..< p.flips.cells {
		if p.fix_f[c] {fix.x[(at + c) >> 6] |= 1 << uint((at + c) & 63)}
		if p.fix_p[c] {fix.z[(at + c) >> 6] |= 1 << uint((at + c) & 63)}
	}
	st.apply(s, &fix)
	return true
}

// Heals the single readings of a whole sheet (true for -1), all taken with the letter of g's checks, and returns what they say
// about the stored value.
read_stored :: proc "contextless" (p: ^Pair_Healer, g: ^Graph, readings: []bool, by: Healer) -> (minus, ok: bool) {
	particles(g, readings, p.seen_f[:])
	heal_one(p, by, g, p.seen_f[:], nil, p.fix_f[:]) or_return
	for c in 0 ..< g.cells {
		if crosses(g, c) {minus ~= readings[c] != p.fix_f[c]}
	}
	return minus, true
}
