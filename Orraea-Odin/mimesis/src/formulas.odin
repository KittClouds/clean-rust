package mimesis

import "core:math/bits"

POOL :: 1024
FEW :: 10 // wires one output may depend on in any way at all

// Answers of the freshly woken tile that are known already. Every wire is tested against all of them.
Pool :: struct {
	n:    int,
	x, y: [POOL]u64,
}

pool_grow :: proc "contextless" (m: ^Mind, b: ^Box, to: int) {
	for m.pool.n < min(to, POOL) {
		x := roll64(&m.dice) & low_bits(b.ins)
		pool_add(m, x, ask(b, x))
	}
}
pool_add :: proc "contextless" (m: ^Mind, x, y: u64) {
	p := &m.pool
	if p.n == POOL {return}
	p.x[p.n], p.y[p.n] = x, y
	p.n += 1
}

// Whether a formula gives wire w in every known answer.
fits :: proc "contextless" (p: ^Pool, w: int, terms: []u64) -> bool {
	for i in 0 ..< p.n {
		if formula_says(terms, p.x[i]) != p.y[i] >> uint(w) & 1 {return false}
	}
	return true
}

// Formulas are put down in any order of wires and sorted into the mask at the end.
Draft :: struct {
	n:        int,
	from, to: [64]int,
	terms:    [MAX_TERMS]u64,
}
draft_put :: proc "contextless" (d: ^Draft, w: int, terms: []u64) -> bool {
	if d.n + len(terms) > MAX_TERMS {return false}
	d.from[w], d.to[w] = d.n, d.n + len(terms)
	copy(d.terms[d.n:], terms)
	d.n += len(terms)
	return true
}

// Learns the wires in `want`. Returns those for which nothing was found that fits.
learn_formulas :: proc "contextless" (m: ^Mind, b: ^Box, d: ^Draft, want_in: u64, old: []^Mask) -> (want: u64, borrowed: int) {
	want = want_in
	n := b.ins

	// Has one of the older masks this very wire?
	outer: for w in 0 ..< b.outs {
		if want >> uint(w) & 1 == 0 {continue}
		for o in old {
			if o.kind != .FORMULAS || o.ins != b.ins {continue}
			for v in 0 ..< o.outs {
				terms := o.terms[o.from[v]:o.from[v + 1]]
				if o.verdict[v] != .SURE || !telling(terms) || !fits(&m.pool, w, terms) {continue}
				if !draft_put(d, w, terms) {continue}
				want &~= 1 << uint(w)
				borrowed += 1
				continue outer
			}
		}
	}
	if want == 0 {return}

	// Odd or even: poke nothing and then every wire alone.
	zero := ask(b, 0)
	alone: [64]u64
	for j in 0 ..< n {alone[j] = ask(b, 1 << uint(j)) ~ zero}
	for w in 0 ..< b.outs {
		if want >> uint(w) & 1 == 0 {continue}
		terms: [65]u64
		k := 0
		if zero >> uint(w) & 1 == 1 {k = 1}
		for j in 0 ..< n {
			if alone[j] >> uint(w) & 1 == 1 {
				terms[k] = 1 << uint(j)
				k += 1
			}
		}
		if fits(&m.pool, w, terms[:k]) && draft_put(d, w, terms[:k]) {want &~= 1 << uint(w)}
	}
	if want == 0 {return}

	// A few wires, in any way: every mistake leads to one more wire that matters.
	pool_grow(m, b, 512)
	for w in 0 ..< b.outs {
		if want >> uint(w) & 1 == 0 {continue}
		if few_wires(m, b, d, w, zero >> uint(w) & 1) {want &~= 1 << uint(w)}
	}
	if want == 0 || n < 2 {return}

	// Sums of products of two: poke every pair.
	pairs := &m.pairs
	k := 0
	for i in 0 ..< n {
		for j in i + 1 ..< n {
			both := u64(1) << uint(i) | u64(1) << uint(j)
			pairs[k] = {both, ask(b, both) ~ zero ~ alone[i] ~ alone[j]}
			k += 1
		}
	}
	for w in 0 ..< b.outs {
		if want >> uint(w) & 1 == 0 {continue}
		t := 0
		if zero >> uint(w) & 1 == 1 {
			m.work[0] = 0
			t = 1
		}
		for j in 0 ..< n {
			if alone[j] >> uint(w) & 1 == 1 {
				m.work[t] = 1 << uint(j)
				t += 1
			}
		}
		for p in pairs[:k] {
			if p[1] >> uint(w) & 1 == 1 {
				m.work[t] = p[0]
				t += 1
			}
		}
		in_order(m.work[:t])
		if fits(&m.pool, w, m.work[:t]) && draft_put(d, w, m.work[:t]) {want &~= 1 << uint(w)}
	}
	return
}

// A formula that says something about a tile: neither constant nor a bare wire.
telling :: proc "contextless" (terms: []u64) -> bool {
	most := 0
	for t in terms {most = max(most, int(bits.count_ones(t)))}
	return most > 1 || most == 1 && len(terms) - int(terms[0] == 0) > 1
}

few_wires :: proc "contextless" (m: ^Mind, b: ^Box, d: ^Draft, w: int, at_zero: u64) -> bool {
	wire: [FEW]uint
	table := &m.table // table[i]: the answer if exactly the wires chosen by i are on
	table[0] = u8(at_zero)
	mask, k := u64(0), 0
	index :: proc "contextless" (wire: []uint, x: u64) -> (i: int) {
		for j, at in wire {i |= int(x >> j & 1) << uint(at)}
		return
	}
	for i := 0; i < m.pool.n; {
		x, y := m.pool.x[i], u8(m.pool.y[i] >> uint(w) & 1)
		if table[index(wire[:k], x)] == y {
			i += 1
			continue
		}
		if k == FEW {return false}
		// x and its part on the known wires differ. Halve the wires in between until one is left.
		sure, left := x & mask, x &~ mask
		for bits.count_ones(left) > 1 {
			half := left
			drop := bits.count_ones(left) >> 1
			for _ in 0 ..< drop {half &= half - 1} // the lowest half goes
			if u8(ask(b, sure | half) >> uint(w) & 1) == y {left = half} else {
				sure |= half
				left &~= half
			}
		}
		if left == 0 {return false} // the tile contradicts itself: it remembers
		wire[k] = uint(bits.count_trailing_zeros(left))
		mask |= left
		k += 1
		for e in 1 << uint(k - 1) ..< 1 << uint(k) {
			at := u64(0)
			for j, bit in wire[:k] {at |= u64(e >> uint(bit) & 1) << j}
			table[e] = u8(ask(b, at) >> uint(w) & 1)
		}
	}
	// From the table to the sum of products, which is unique.
	size := 1 << uint(k)
	for s := 1; s < size; s <<= 1 {
		for i in 0 ..< size {
			if i & s != 0 {table[i] ~= table[i ~ s]}
		}
	}
	t := 0
	for e in 0 ..< size {
		if table[e] == 0 {continue}
		at := u64(0)
		for j, bit in wire[:k] {at |= u64(e >> uint(bit) & 1) << j}
		m.work[t] = at
		t += 1
	}
	in_order(m.work[:t])
	return draft_put(d, w, m.work[:t])
}

@(private)
in_order :: proc "contextless" (v: []u64) { // shell sort
	for gap := len(v) >> 1; gap > 0; gap >>= 1 {
		for i in gap ..< len(v) {
			for k := i; k >= gap && v[k] < v[k - gap]; k -= gap {v[k], v[k - gap] = v[k - gap], v[k]}
		}
	}
}
