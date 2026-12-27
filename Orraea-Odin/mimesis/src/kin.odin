package mimesis

import "core:math/bits"

// Three ways in which two masks can be related. All are read off the masks alone; the tiles are not poked again.

SAMPLE :: 1024

Kin :: struct {
	listens: int, // telling wires that follow the same formula in both, wherever they are
	laws:    int, // laws that the answers of both obey
	chance:  int, // how unlikely that is between strangers: about 2^-chance
	judges:  int, // wires of the first that fall silent when it is fed by the second, though each input wire still moves
	undoes:  bool, // the first takes back what the second did
}

Sample :: struct {
	n:     int,
	x, y:  [SAMPLE]u64,
	moves: u64, // wires that are not always the same
}

sample_of :: proc "contextless" (c: ^Mask, s: ^Sample, seed: u32) {
	d := dice_from(seed)
	s.n, s.moves = SAMPLE, 0
	z := begin(c)
	for i in 0 ..< SAMPLE {
		if below(&d, 32) == 0 {z = begin(c)}
		s.x[i] = roll64(&d) & low_bits(c.ins)
		s.y[i] = answer(c, &z, s.x[i])
		s.moves |= s.y[i] ~ s.y[0]
	}
}

@(private)
Heap :: struct {n: int, row: [64]u64} // independent rows, each with a leading bit of its own

@(private)
pile :: proc "contextless" (h: ^Heap, v_in: u64) {
	v := v_in
	for r in h.row[:h.n] {v = min(v, v ~ r)}
	if v == 0 {return}
	h.row[h.n] = v
	h.n += 1
}

kin_of :: proc "contextless" (a, b: ^Mask, sa, sb: ^Sample) -> (k: Kin) {
	if a.outs == b.outs {
		common := sa.moves & sb.moves & sure_wires(a) & sure_wires(b)
		p := int(bits.count_ones(common))
		ha, hb: Heap
		for y in sa.y {pile(&ha, (y ~ sa.y[0]) & common)}
		for y in sb.y {pile(&hb, (y ~ sb.y[0]) & common)}
		both := ha
		for r in hb.row[:hb.n] {pile(&both, r)}
		pile(&both, (sa.y[0] ~ sb.y[0]) & common)
		k.laws = p - both.n
		// Two spaces of laws of sizes i and j drawn blindly from p wires share s of them with chance 2^-(s (p + s - i - j)).
		k.chance = k.laws * (p + k.laws - (p - ha.n) - (p - hb.n))
	}
	if a.kind == .FORMULAS && b.kind == .FORMULAS && a.ins == b.ins {
		taken := u64(0)
		for w in 0 ..< a.outs {
			ta := a.terms[a.from[w]:a.from[w + 1]]
			if a.verdict[w] != .SURE || !telling(ta) {continue}
			search: for v in 0 ..< b.outs {
				tb := b.terms[b.from[v]:b.from[v + 1]]
				if b.verdict[v] != .SURE || taken >> uint(v) & 1 == 1 || len(ta) != len(tb) {continue}
				for t, i in ta {
					if tb[i] != t {continue search}
				}
				taken |= 1 << uint(v)
				k.listens += 1
				break
			}
		}
	}
	if a.kind == .FORMULAS && a.ins == b.outs && sure_wires(b) == low_bits(b.outs) {
		d := dice_from(0x4B49_4E00)
		quiet, loud := low_bits(a.outs), u64(0)
		none, first, first_loud := u64(0), u64(0), u64(0)
		undone, plain := a.outs == b.ins && b.kind == .FORMULAS, true
		for i in 0 ..< SAMPLE {
			y := answer(a, &none, sb.y[i])
			undone &&= y == sb.x[i]
			plain &&= sb.y[i] == sb.x[i]
			// The same wires moving, but each on its own.
			w := answer(a, &none, sb.y[0] ~ roll64(&d) & sb.moves)
			if i == 0 {first, first_loud = y, w}
			quiet &~= y ~ first
			loud |= w ~ first_loud
		}
		k.judges = int(bits.count_ones(quiet & loud & sure_wires(a)))
		k.undoes = undone && !plain
	}
	return
}
