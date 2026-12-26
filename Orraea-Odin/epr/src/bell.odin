package epr

// Correlations of two qubits. Every measurement here is a direction on the sphere, and every value is exact in
// Z[sqrt(2)]. Two independent ways to the same number: expectation of the operator, and Born's rule after a rotation.

Real :: [2]i64 // u + v*sqrt(2)

CORR_MAX_SDE :: i32(24) // keeps every sum and square below far from the i64 limit
DIRECTIONS   :: 18

// Directions times sqrt(2). 0 to 7 are the octants of the xy plane (0 = X, 2 = Y), 8 and 9 are Z and -Z, then the
// diagonals of the xz and the yz plane. The set contains the opposite of each of its members.
@(rodata)
DIRECTION := [DIRECTIONS][3]Real{
	{{0, 1}, {}, {}}, {{1, 0}, {1, 0}, {}}, {{}, {0, 1}, {}}, {{-1, 0}, {1, 0}, {}},
	{{0, -1}, {}, {}}, {{-1, 0}, {-1, 0}, {}}, {{}, {0, -1}, {}}, {{1, 0}, {-1, 0}, {}},
	{{}, {}, {0, 1}}, {{}, {}, {0, -1}},
	{{1, 0}, {}, {1, 0}}, {{1, 0}, {}, {-1, 0}}, {{-1, 0}, {}, {1, 0}}, {{-1, 0}, {}, {-1, 0}},
	{{}, {1, 0}, {1, 0}}, {{}, {1, 0}, {-1, 0}}, {{}, {-1, 0}, {1, 0}}, {{}, {-1, 0}, {-1, 0}},
}

real_mul :: #force_inline proc "contextless" (x, y: Real) -> Real {
	return {x[0] * y[0] + (x[1] * y[1]) << 1, x[0] * y[1] + x[1] * y[0]}
}

real_less :: #force_inline proc "contextless" (x, y: Real) -> bool {
	return negative_wide(i128(x[0]) - i128(y[0]), i128(x[1]) - i128(y[1]))
}

// t[i][j] = <sigma_i on qa, sigma_j on qb> over 1 << sde, with 0, 1, 2 for X, Y, Z.
Correlation :: struct {
	t:      [3][3]Real,
	sde:    i32,
	status: Status,
}

// Both arguments of the sum use the same x; a Pauli matrix moves x to x ~ flip and multiplies by a power of i.
@(private)
pauli_phase :: #force_inline proc "contextless" (axis, bit: int) -> int { // in steps of zeta
	if axis == 1 { return 2 if bit == 0 else 6 }
	return 4 if axis == 2 && bit == 1 else 0
}

correlation :: proc "contextless" (st: ^State, qa, qb: int) -> (c: Correlation) {
	if c.status = check_state_admissible(st); c.status != .OK { return c }
	if st.sde > CORR_MAX_SDE || qa < 0 || qb < 0 || qa >= int(st.n) || qb >= int(st.n) || qa == qb { c.status = .REFUSED_OVERFLOW; return c }
	c.sde = st.sde
	for i in 0..<3 {
		for j in 0..<3 {
			flip := (1 << uint(qa) if i != 2 else 0) | (1 << uint(qb) if j != 2 else 0)
			sum: Octava
			for x in 0..<1 << uint(st.n) {
				turned := st.amp[x]
				for _ in 0..<(pauli_phase(i, x >> uint(qa) & 1) + pauli_phase(j, x >> uint(qb) & 1)) & 7 { turned = oct_mul_z(turned) }
				sum += oct_mul(oct_conj(st.amp[x ~ flip]), turned)
			}
			if sum[2] != 0 || sum[1] != -sum[3] { c.status = .REFUSED_NON_UNITARY; return c } // an expectation is real
			c.t[i][j] = {sum[0], sum[1]}
		}
	}
	return c
}

// Product of the outcomes (+1 or -1) of the qubits in mask, each measured along octant r[q] of the xy plane.
born_parity :: proc "contextless" (st: ^State, mask: int, r: [MAX_QUBITS]int) -> (value: Real, sde: i32, status: Status) {
	if e := check_state_admissible(st); e != .OK { return {}, 0, e }
	if mask <= 0 || mask >= 1 << uint(st.n) { return {}, 0, .REFUSED_OVERFLOW }
	turned := st^
	for q in 0..<int(st.n) {
		if mask >> uint(q) & 1 == 0 { continue }
		if e := apply_phase(&turned, q, -r[q]); e != .OK { return {}, 0, e }
		if e := apply_H(&turned, q); e != .OK { return {}, 0, e }
	}
	su, sv: i64
	for x in 0..<1 << uint(st.n) {
		u, v := oct_norm_sq(turned.amp[x])
		p := x & mask
		p ~= p >> 2
		p ~= p >> 1
		if p & 1 != 0 { u, v = -u, -v }
		su += u
		sv += v
	}
	return {su, sv}, turned.sde, .OK
}

// table[a][b] = E(a, b) over 1 << (sde + 1), for all pairs of directions.
Table :: [DIRECTIONS][DIRECTIONS]Real

table_fill :: proc "contextless" (c: ^Correlation, table: ^Table) {
	for a in 0..<DIRECTIONS {
		row: [3]Real
		for j in 0..<3 {
			for i in 0..<3 { row[j] += real_mul(DIRECTION[a][i], c.t[i][j]) }
		}
		for b in 0..<DIRECTIONS {
			table[a][b] = real_mul(row[0], DIRECTION[b][0]) + real_mul(row[1], DIRECTION[b][1]) + real_mul(row[2], DIRECTION[b][2])
		}
	}
}

Chsh :: struct {
	value:    Real,   // E(a0,b0) + E(a0,b1) + E(a1,b0) - E(a1,b1) over 1 << shift
	settings: [4]int, // a0, a1, b0, b1
	shift:    i32,
	status:   Status, // compared with 2 and 2*sqrt(2)
}

// Largest CHSH value over all 18^4 choices of settings. Other directions could give more.
chsh_largest :: proc "contextless" (c: ^Correlation) -> (best: Chsh) {
	if c.status != .OK { best.status = c.status; return best }
	table: Table
	table_fill(c, &table)
	best.shift = c.sde + 1
	for b0 in 0..<DIRECTIONS {
		for b1 in 0..<DIRECTIONS {
			i, k := 0, 0
			p, m := table[0][b0] + table[0][b1], table[0][b0] - table[0][b1]
			for a in 1..<DIRECTIONS {
				x, y := table[a][b0] + table[a][b1], table[a][b0] - table[a][b1]
				if real_less(p, x) { p, i = x, a }
				if real_less(m, y) { m, k = y, a }
			}
			if real_less(best.value, p + m) { best.value, best.settings = p + m, {i, k, b0, b1} }
		}
	}
	best.status = chsh_class(best.value, 1 << uint(best.shift))
	return best
}

// Where |value over den| lies: up to 2, up to 2*sqrt(2), or beyond.
chsh_class :: proc "contextless" (value: Real, den: i64) -> Status {
	if den <= 0 || den > 1 << 60 { return .REFUSED_OVERFLOW }
	s := value
	if real_less(s, {}) { s = -s }
	if !real_less({den << 1, 0}, s) { return .OK_NO_VIOLATION }
	return .OK_ABOVE_QUANTUM if real_less({0, den << 1}, s) else .OK_NONLOCAL
}
