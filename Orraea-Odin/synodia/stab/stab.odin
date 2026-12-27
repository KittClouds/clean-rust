// Exact stabilizer states of up to 1,024 qubits, after Aaronson and Gottesman. A state is a list of n products of X, Y and
// Z that leave it unchanged (the stabilizers) and n partners (the destabilizers), all as plain bits.
//
// The bits are kept by qubit, not by row, so one word operation treats 64 rows. Row k of the partners is bit k of words
// 0..15, stabilizer k is bit k of words 16..31. A row means (-1)^sign times the product of its letters, with Y = iXZ.
package synodia_stab

import "core:math/bits"

MAX_Q :: 1024
HALF :: MAX_Q >> 6
ROWS :: 2 * HALF
Column :: [ROWS]u64 // one bit for each row
Set :: [HALF]u64 // one bit for each qubit

State :: struct {
	x, z:  [MAX_Q]Column,
	sign:  Column,
	n:     int,
	seed:  u64, // the chances of the measurements
	draws: u64,
}

// A product of letters: X where only x is set, Z where only z is, Y where both are. `minus` negates it.
Pauli :: struct {
	x, z:  Set,
	minus: bool,
}

Letter :: enum u8 {I, X, Y, Z}

put :: proc "contextless" (p: ^Pauli, q: int, l: Letter) {
	w, b := q >> 6, u64(1) << uint(q & 63)
	p.x[w] &~= b
	p.z[w] &~= b
	if l == .X || l == .Y {p.x[w] |= b}
	if l == .Z || l == .Y {p.z[w] |= b}
}
has :: #force_inline proc "contextless" (s: ^Set, q: int) -> bool {return s[q >> 6] >> uint(q & 63) & 1 == 1}

mix64 :: proc "contextless" (v: u64) -> u64 {
	z := v + 0x9e3779b97f4a7c15
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

// All qubits in |0>.
init :: proc "contextless" (s: ^State, n: int, seed: u64) -> bool {
	if n < 1 || n > MAX_Q {return false}
	s^ = {}
	s.n, s.seed = n, seed
	for q in 0 ..< n {
		s.x[q][q >> 6] = 1 << uint(q & 63)
		s.z[q][HALF + q >> 6] = 1 << uint(q & 63)
	}
	return true
}

h :: proc "contextless" (s: ^State, q: int) {
	x, z := &s.x[q], &s.z[q]
	for w in 0 ..< ROWS {
		s.sign[w] ~= x[w] & z[w]
		x[w], z[w] = z[w], x[w]
	}
}
// The quarter turn that takes X to Y, and its inverse.
phase :: proc "contextless" (s: ^State, q: int) {
	x, z := &s.x[q], &s.z[q]
	for w in 0 ..< ROWS {
		s.sign[w] ~= x[w] & z[w]
		z[w] ~= x[w]
	}
}
phase_back :: proc "contextless" (s: ^State, q: int) {
	x, z := &s.x[q], &s.z[q]
	for w in 0 ..< ROWS {
		s.sign[w] ~= x[w] &~ z[w]
		z[w] ~= x[w]
	}
}
cx :: proc "contextless" (s: ^State, control, target: int) {
	xc, zc, xt, zt := &s.x[control], &s.z[control], &s.x[target], &s.z[target]
	for w in 0 ..< ROWS {
		s.sign[w] ~= xc[w] & zt[w] &~ (xt[w] ~ zc[w])
		xt[w] ~= xc[w]
		zc[w] ~= zt[w]
	}
}
cz :: proc "contextless" (s: ^State, a, b: int) {
	xa, za, xb, zb := &s.x[a], &s.z[a], &s.x[b], &s.z[b]
	for w in 0 ..< ROWS {
		s.sign[w] ~= xa[w] & xb[w] & (za[w] ~ zb[w])
		za[w] ~= xb[w]
		zb[w] ~= xa[w]
	}
}
apply :: proc "contextless" (s: ^State, p: ^Pauli) {
	s.sign ~= against(s, p)
}

// The rows that do not commute with p.
against :: proc "contextless" (s: ^State, p: ^Pauli) -> (rows: Column) {
	for w in 0 ..< HALF {
		for left := p.x[w] | p.z[w]; left != 0; left &= left - 1 {
			q := w << 6 + int(bits.trailing_zeros(left))
			if has(&p.z, q) {rows ~= s.x[q]}
			if has(&p.x, q) {rows ~= s.z[q]}
		}
	}
	return
}

// What a measurement of p would give: +1 or -1 when it is certain, 0 when it is a coin toss.
expect :: proc "contextless" (s: ^State, p: ^Pauli) -> int {
	rows := against(s, p)
	for w in HALF ..< ROWS {
		if rows[w] != 0 {return 0}
	}
	return -1 if certain(s, p, &rows) else 1
}

// Measures p. True is the outcome -1. `tossed` says that chance decided.
measure :: proc "contextless" (s: ^State, p: ^Pauli) -> (minus, tossed: bool) {
	rows := against(s, p)
	pick := -1
	for w in HALF ..< ROWS {
		if rows[w] != 0 {
			pick = (w - HALF) << 6 + int(bits.trailing_zeros(rows[w]))
			break
		}
	}
	if pick < 0 {return certain(s, p, &rows), false}

	// Every other row that does not commute is multiplied by the picked one. (c2, c1) counts quarter turns.
	at, own, partner := HALF + pick >> 6, u64(1) << uint(pick & 63), pick >> 6
	rows[at] &~= own
	rows[partner] &~= own
	c1, c2: Column
	for q in 0 ..< s.n {
		x, z := &s.x[q], &s.z[q]
		px, pz := x[at] & own != 0, z[at] & own != 0
		if px || pz {
			ax, az := ~u64(0) if px else 0, ~u64(0) if pz else 0
			for w in 0 ..< ROWS {
				turned := ((ax & z[w]) ~ (az & x[w])) & rows[w]
				back := ((ax &~ az & z[w] &~ x[w]) | (ax & az & x[w] &~ z[w]) | (az &~ ax & x[w] & z[w])) & rows[w]
				c2[w] ~= (c1[w] & turned &~ back) | (back &~ c1[w])
				c1[w] ~= turned
				x[w] ~= rows[w] & ax
				z[w] ~= rows[w] & az
			}
		}
		x[partner] = x[partner] &~ own | (own if px else 0)
		z[partner] = z[partner] &~ own | (own if pz else 0)
		x[at] = x[at] &~ own | (own if has(&p.x, q) else 0)
		z[at] = z[at] &~ own | (own if has(&p.z, q) else 0)
	}
	flip := ~u64(0) if s.sign[at] & own != 0 else 0
	for w in 0 ..< ROWS {s.sign[w] ~= c2[w] ~ (rows[w] & flip)}
	minus = mix64(s.seed ~ mix64(s.draws)) >> 63 == 1
	s.draws += 1
	s.sign[partner] = s.sign[partner] &~ own | (own & flip)
	s.sign[at] = s.sign[at] &~ own | (own if minus != p.minus else 0)
	return minus, true
}

// p commutes with every stabilizer, so it is a product of some of them, up to its sign: of those whose partners do not
// commute with p. Whether that sign is minus.
@(private)
certain :: proc "contextless" (s: ^State, p: ^Pauli, rows: ^Column) -> bool {
	quarter, half := 0, 0
	for w in 0 ..< HALF {half += int(bits.count_ones(s.sign[HALF + w] & rows[w]))}
	for q in 0 ..< s.n {
		carry: u64 // all ones when an odd number of earlier rows had a Z here
		for w in 0 ..< HALF {
			x, z := s.x[q][HALF + w] & rows[w], s.z[q][HALF + w] & rows[w]
			if x | z == 0 {continue}
			quarter += int(bits.count_ones(x & z))
			before := z << 1 // bit k: how many of the rows below k have a Z here, odd or even
			for k in ([6]uint{1, 2, 4, 8, 16, 32}) {before ~= before << k}
			before ~= carry
			half += int(bits.count_ones(before & x))
			if bits.count_ones(z) & 1 == 1 {carry = ~carry}
		}
	}
	for w in 0 ..< HALF {quarter -= int(bits.count_ones(p.x[w] & p.z[w]))}
	return ((quarter >> 1 + half) & 1 == 1) != p.minus
}

stabilizer :: proc "contextless" (s: ^State, k: int) -> (p: Pauli) {
	w, b := HALF + k >> 6, u64(1) << uint(k & 63)
	for q in 0 ..< s.n {
		if s.x[q][w] & b != 0 {p.x[q >> 6] |= 1 << uint(q & 63)}
		if s.z[q][w] & b != 0 {p.z[q >> 6] |= 1 << uint(q & 63)}
	}
	p.minus = s.sign[w] & b != 0
	return
}

same_state :: proc "contextless" (a, b: ^State) -> bool {
	if a.n != b.n {return false}
	for k in 0 ..< b.n {
		p := stabilizer(b, k)
		if expect(a, &p) != 1 {return false}
	}
	return true
}
