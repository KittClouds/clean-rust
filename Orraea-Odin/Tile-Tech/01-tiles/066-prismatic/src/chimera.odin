package prismatic

// O05 CHIMERA, O07 DISTINCTION, O06 GENESIS. Small hidden states (n up to 16) are kept as one bit per state;
// bigger ones go through decision diagrams.

POP_BITS  :: 16
POP_WORDS :: 1 << (POP_BITS - 6)

LANE := [6]u64{0xAAAA_AAAA_AAAA_AAAA, 0xCCCC_CCCC_CCCC_CCCC, 0xF0F0_F0F0_F0F0_F0F0, 0xFF00_FF00_FF00_FF00, 0xFFFF_0000_FFFF_0000, 0xFFFF_FFFF_0000_0000}

Population :: struct { n, words: u32, w: [POP_WORDS]u64 } // w: bit x set = state x is possible

pop_init :: proc "contextless" (s: ^Population, n: int, full: bool) -> bool {
	if n < 1 || n > POP_BITS { return false }
	s.n = u32(n)
	s.words = 1 << uint(n - 6) if n > 6 else 1
	for i in 0..<POP_WORDS { s.w[i] = 0 }
	if full { for i in 0..<s.words { s.w[i] = max(u64) if n >= 6 else ones(1 << uint(n)) } }
	return true
}
pop_count :: proc "contextless" (s: ^Population) -> (c: int) { for v in s.w[:s.words] { c += pop(v) }; return c }
pop_has :: #force_inline proc "contextless" (s: ^Population, x: u64) -> bool { return (s.w[x >> 6] >> (x & 63)) & 1 != 0 }
pop_put :: #force_inline proc "contextless" (s: ^Population, x: u64) { s.w[x >> 6] |= 1 << (x & 63) }

// The 64 readings of a parity probe over states 64i..64i+63.
@(private)
lanes_low :: #force_inline proc "contextless" (mask: u64) -> (v: u64) { for m := mask & 63; m != 0; m &= m - 1 { v ~= LANE[low(m)] }; return v }
@(private)
lanes :: #force_inline proc "contextless" (lo, mask: u64, i: int) -> u64 { return lo ~ (0 - par((mask >> 6) & u64(i))) }

pop_observe :: proc "contextless" (s: ^Population, mask: u64, parity: u8) {
	lo := lanes_low(mask) ~ (0 if parity != 0 else max(u64))
	for i in 0..<int(s.words) { s.w[i] &= lanes(lo, mask, i) }
}

// --- predicates as small typed programs, 64 states at a time ---

Op :: enum u8 { INPUT, CONST, NOT, AND, OR, XOR, MUX, ATLEAST, PARITY }
Gate_Op :: struct { mask: u64, op: Op, a, b, c: u8, pad: [4]u8 } // a, b, c name earlier lines; MUX is c if a else b
PROGRAM_MAX :: 48
Program :: struct { line: [PROGRAM_MAX]Gate_Op, count: u8, inputs: u8, pad: [6]u8 }

program_valid :: proc "contextless" (p: ^Program) -> bool {
	if p.count == 0 || p.count > PROGRAM_MAX || p.inputs == 0 || p.inputs > 64 { return false }
	for g, i in p.line[:p.count] {
		used := 0
		switch g.op {
		case .INPUT: if g.a >= p.inputs { return false }
		case .CONST: if g.a > 1 { return false }
		case .NOT: used = 1
		case .AND, .OR, .XOR: used = 2
		case .MUX: used = 3
		case .ATLEAST, .PARITY: if g.mask & ~ones(int(p.inputs)) != 0 { return false }
		}
		if (used > 0 && int(g.a) >= i) || (used > 1 && int(g.b) >= i) || (used > 2 && int(g.c) >= i) { return false }
	}
	return true
}

program_lanes :: proc "contextless" (p: ^Program, block: u64) -> u64 {
	v: [PROGRAM_MAX]u64
	input :: #force_inline proc "contextless" (j: int, block: u64) -> u64 { return LANE[j] if j < 6 else 0 - ((block >> uint(j - 6)) & 1) }
	for g, i in p.line[:p.count] {
		switch g.op {
		case .INPUT: v[i] = input(int(g.a), block)
		case .CONST: v[i] = 0 - u64(g.a)
		case .NOT: v[i] = ~v[g.a]
		case .AND: v[i] = v[g.a] & v[g.b]
		case .OR: v[i] = v[g.a] | v[g.b]
		case .XOR: v[i] = v[g.a] ~ v[g.b]
		case .MUX: v[i] = v[g.a] & v[g.c] | ~v[g.a] & v[g.b]
		case .PARITY: v[i] = lanes_low(g.mask) ~ (0 - par((g.mask >> 6) & block))
		case .ATLEAST:
			// bit-sliced count, then a sliced comparison with a
			n: [7]u64
			for m := g.mask; m != 0; m &= m - 1 { c := input(low(m), block); for &d in n { d, c = d ~ c, d & c } }
			less, same := u64(0), max(u64)
			for k := 6; k >= 0; k -= 1 { t := 0 - u64((g.a >> uint(k)) & 1); less |= same & ~n[k] & t; same &= ~(n[k] ~ t) }
			v[i] = ~less
		}
	}
	return v[p.count - 1]
}

program_table :: proc "contextless" (p: ^Program, f: ^Population) -> Outcome {
	if !program_valid(p) { return .UNSUPPORTED }
	if !pop_init(f, int(p.inputs), false) { return .CAPACITY_EXCEEDED }
	keep := max(u64) if p.inputs >= 6 else ones(1 << p.inputs)
	for i in 0..<int(f.words) { f.w[i] = program_lanes(p, u64(i)) & keep }
	return .RESOLVED
}

Split :: struct { u, v: u64, outcome: Outcome, value: u8, pad: [6]u8 } // u reads 0, v reads 1

// Settled only when every possible state agrees and there is at least one.
decide :: proc "contextless" (s, f: ^Population) -> (d: Split) {
	if s.n != f.n { d.outcome = .UNSUPPORTED; return }
	zero, one := false, false
	for i in 0..<int(s.words) {
		if z := s.w[i] & ~f.w[i]; z != 0 && !zero { zero = true; d.u = u64(i << 6 + low(z)) }
		if z := s.w[i] & f.w[i]; z != 0 && !one { one = true; d.v = u64(i << 6 + low(z)) }
		if zero && one { d.outcome = .AMBIGUOUS; return }
	}
	if !zero && !one { d.outcome = .INCONSISTENT; return }
	d.value = 1 if one else 0
	return
}

// The same without a stored table: the predicate is evaluated only where states are still possible.
decide_program :: proc "contextless" (s: ^Population, p: ^Program) -> (d: Split, work: int) {
	if !program_valid(p) || u32(p.inputs) != s.n { d.outcome = .UNSUPPORTED; return }
	zero, one := false, false
	for i in 0..<int(s.words) {
		if s.w[i] == 0 { continue }
		work += 1
		f := program_lanes(p, u64(i))
		if z := s.w[i] & ~f; z != 0 && !zero { zero = true; d.u = u64(i << 6 + low(z)) }
		if z := s.w[i] & f; z != 0 && !one { one = true; d.v = u64(i << 6 + low(z)) }
		if zero && one { d.outcome = .AMBIGUOUS; return }
	}
	if !zero && !one { d.outcome = .INCONSISTENT; return }
	d.value = 1 if one else 0
	return
}

// --- the same with up to CLOUD-1 wrong readings: layer f holds the states that need exactly f faults ---

CLOUD :: 4
Cloud :: struct { layer: [CLOUD]Population, k: int }

cloud_init :: proc "contextless" (c: ^Cloud, start: ^Population, k: int) -> bool {
	if k < 0 || k >= CLOUD { return false }
	c.k = k
	for f in 0..<CLOUD { if f == 0 { c.layer[0] = start^ } else { _ = pop_init(&c.layer[f], int(start.n), false) } }
	return true
}
cloud_observe :: proc "contextless" (c: ^Cloud, mask: u64, parity: u8) {
	lo := lanes_low(mask) ~ (0 if parity != 0 else max(u64))
	for i in 0..<int(c.layer[0].words) {
		ok := lanes(lo, mask, i)
		for f := c.k; f >= 0; f -= 1 { c.layer[f].w[i] = c.layer[f].w[i] & ok | (c.layer[f - 1].w[i] & ~ok if f > 0 else 0) }
	}
}
cloud_all :: proc "contextless" (c: ^Cloud, out: ^Population) { out^ = c.layer[0]; for f in 1..=c.k { for i in 0..<int(out.words) { out.w[i] |= c.layer[f].w[i] } } }

// --- distinctions: the set of u xor v over all opposing pairs ---

// Moves state x to x xor u within every word.
@(private)
word_shift :: #force_inline proc "contextless" (w0: u64, u: u64) -> u64 {
	w := w0
	for m := u & 63; m != 0; m &= m - 1 { j := low(m); s := uint(1) << uint(j); w = (w & LANE[j]) >> s | (w << s) & LANE[j] }
	return w
}

distinctions :: proc "contextless" (s, f, d: ^Population) -> (work: int) {
	_ = pop_init(d, int(s.n), false)
	a, b := 0, 0
	for i in 0..<int(s.words) { a += pop(s.w[i] & f.w[i]); b += pop(s.w[i] & ~f.w[i]) }
	flip: u64 = max(u64) if a > b else 0 // walk the smaller side
	for i in 0..<int(s.words) {
		for z := s.w[i] & (f.w[i] ~ flip); z != 0; z &= z - 1 {
			u := u64(i << 6 + low(z))
			for j in 0..<int(s.words) {
				o := s.w[j] & ~(f.w[j] ~ flip)
				if o != 0 { d.w[u64(j) ~ (u >> 6)] |= word_shift(o, u) }
			}
			work += int(s.words)
		}
	}
	return work
}

// A distinction that no listed probe sees, if any.
distinction_uncovered :: proc "contextless" (d: ^Population, masks: []u64) -> (h: u64, found: bool) {
	lo: [MENU_MAX]u64
	for m, k in masks { lo[k] = lanes_low(m) }
	for i in 0..<int(d.words) {
		z := d.w[i]
		if z == 0 { continue }
		for m, k in masks { z &= ~lanes(lo[k], m, i) }
		if z != 0 { return u64(i << 6 + low(z)), true }
	}
	return 0, false
}

// Fortification input from explicit distinctions.
fort_distinctions :: proc "contextless" (f: ^Fort, d: ^Population, menu: []Probe, k: int) -> Outcome {
	if r := fort_begin(f, menu); r != .RESOLVED { return r }
	for i in 0..<int(d.words) { for z := d.w[i]; z != 0; z &= z - 1 { if !fort_need(f, menu, u64(i << 6 + low(z)), 0, 2 * k + 1) { return .CAPACITY_EXCEEDED } } }
	return .RESOLVED
}

Lazy_Scratch :: struct { u: [1 << 12]u16, seen: [1 << 12]u8 }

// An opposing pair that all chosen probes read alike, found without building the distinction set.
twins :: proc "contextless" (s, f: ^Population, menu: []Probe, chosen: u64, l: ^Lazy_Scratch) -> (d: Split) {
	if pop(chosen) > 12 { d.outcome = .CAPACITY_EXCEEDED; return }
	for i in 0..<1 << uint(pop(chosen)) { l.seen[i] = 0 }
	other: [1 << 12]u16
	for i in 0..<int(s.words) {
		for z := s.w[i]; z != 0; z &= z - 1 {
			x := u64(i << 6 + low(z))
			sig, k := 0, uint(0)
			for c := chosen; c != 0; c &= c - 1 { sig |= int(par(menu[low(c)].mask & x)) << k; k += 1 }
			y := u8(1) << ((f.w[i] >> (x & 63)) & 1)
			if l.seen[sig] & ~y != 0 {
				a := u64(l.u[sig] if y == 2 else other[sig])
				d.outcome, d.u, d.v = .AMBIGUOUS, a if y == 2 else x, x if y == 2 else a
				return
			}
			l.seen[sig] |= y
			if y == 1 { l.u[sig] = u16(x) } else { other[sig] = u16(x) }
		}
	}
	return
}

// Cheapest fixed probe set for a decision, with k = 0 needs generated only when a plan fails.
fort_lazy :: proc "contextless" (f: ^Fort, s, t: ^Population, menu: []Probe, l: ^Lazy_Scratch, budget: int) -> (p: Fort_Plan, rounds: int) {
	if r := fort_begin(f, menu); r != .RESOLVED { p.outcome = r; return }
	for rounds < NEEDS {
		w := p.work
		p = fort_exact(f, budget - w)
		p.work += w
		rounds += 1
		if p.outcome != .ACQUIRABLE || !p.exact { return }
		d := twins(s, t, menu, p.chosen, l)
		if d.outcome == .RESOLVED { return }
		if d.outcome != .AMBIGUOUS || !fort_need(f, menu, d.u ~ d.v, 0, 1) { p.outcome = .CAPACITY_EXCEEDED; p.exact = false; return }
	}
	p.outcome = .CAPACITY_EXCEEDED
	return
}

// --- instruments made to order ---

Build :: enum u8 { BIT, WITNESS, GLOBAL }

// What the workshop can really make. A mask outside this is mathematics, not an instrument.
Rig :: struct {
	reach:     u64, // state bits a probe can touch
	granted:   u64, // state bits a probe may touch
	base, per: u16, // cost = base + per * bits read
	weight:    u8,  // most bits in one probe
	pad:       [3]u8,
}

Instrument :: struct { mask: u64, cost: u32, outcome: Outcome, pad: [3]u8 } // ACQUIRABLE when buildable and allowed

rig_check :: proc "contextless" (r: Rig, mask: u64) -> (i: Instrument) {
	i.mask = mask
	i.cost = u32(r.base) + u32(r.per) * u32(pop(mask))
	i.outcome = .ACQUIRABLE
	if mask == 0 { i.outcome = .UNSUPPORTED } else if mask & ~r.reach != 0 || pop(mask) > int(r.weight) { i.outcome = .INSTRUMENT_UNAVAILABLE } else if mask & ~r.granted != 0 { i.outcome = .AUTHORITY_DENIED }
	return
}

// The elementary probe for a pair: one differing bit, the lowest that can be built and is allowed.
genesis_bit :: proc "contextless" (u, v: u64, r: Rig) -> Instrument {
	h := u ~ v
	if h == 0 { return {outcome = .UNSUPPORTED} }
	pick := h & r.reach & r.granted if r.weight > 0 else 0
	if pick != 0 { return rig_check(r, pick & (0 - pick)) }
	return rig_check(r, h & r.reach & (0 - (h & r.reach)) if h & r.reach != 0 else h & (0 - h))
}

Wave :: struct { a, b: [1 << 12]i32 }

// Signed counts for all 2^n masks at once (Walsh transform): a[m] = sum over states of +1 / -1 by reading m.
@(private)
walsh :: proc "contextless" (v: []i32) {
	for w := 1; w < len(v); w <<= 1 { for hi := 0; hi < len(v); hi += 2 * w { for i in hi..<hi + w { x, y := v[i], v[i + w]; v[i], v[i + w] = x + y, x - y } } }
}

// The buildable probe that separates most opposing pairs per cost. With a witness, only probes that split it count.
// A pair is separated when its two states read differently. n up to 12.
genesis_best :: proc "contextless" (s, f: ^Population, r: Rig, how: Build, u, v: u64, w: ^Wave) -> (best: Instrument, work: int) {
	if how == .BIT { return genesis_bit(u, v, r), 1 }
	if s.n > 12 { return {outcome = .CAPACITY_EXCEEDED}, 0 }
	size := 1 << s.n
	for x in 0..<size { i := u64(x); in_ := pop_has(s, i); one := pop_has(f, i); w.a[x] = 1 if in_ && one else 0; w.b[x] = 1 if in_ && !one else 0 }
	walsh(w.a[:size]); walsh(w.b[:size])
	work = 2 * size * int(s.n)
	best.outcome = .INSTRUMENT_UNAVAILABLE
	na, nb := i64(w.a[0]), i64(w.b[0])
	score := i64(0)
	for m in 1..<size {
		if how == .WITNESS && par(u64(m) & (u ~ v)) == 0 { continue }
		i := rig_check(r, u64(m))
		if i.outcome != .ACQUIRABLE { if i.outcome == .AUTHORITY_DENIED && best.outcome == .INSTRUMENT_UNAVAILABLE { best.outcome, best.mask, best.cost = i.outcome, i.mask, i.cost }; continue }
		// separated pairs = (na*nb - a[m]*b[m]) / 2
		z := na * nb - i64(w.a[m]) * i64(w.b[m])
		if z > 0 && (best.outcome != .ACQUIRABLE || z * i64(best.cost) > score * i64(i.cost)) { best, score = i, z }
	}
	return
}

// --- decision diagrams for up to 64 inputs ---

BDD_NODES :: 1 << 14
Bdd_Node :: struct { lo, hi: u16, var: u16 }
Bdd_Memo :: struct { f, g, h, r: u16 }
Bdd :: struct {
	node: [BDD_NODES]Bdd_Node, // 0 = false, 1 = true
	slot: [2 * BDD_NODES]u16,
	memo: [BDD_NODES]Bdd_Memo,
	count: int,
	full:  bool,
	work:  int,
}

bdd_init :: proc "contextless" (b: ^Bdd) {
	b.count, b.full, b.work = 2, false, 0
	b.node[0], b.node[1] = {0, 0, 64}, {1, 1, 64}
	for &s in b.slot { s = 0 }
	for &m in b.memo { m = {} }
}

@(private)
bdd_node :: proc "contextless" (b: ^Bdd, var, lo, hi: u16) -> u16 {
	if lo == hi { return lo }
	i := int((u64(var) * 0x9E37_79B9 ~ u64(lo) * 0x85EB_CA6B ~ u64(hi) * 0xC2B2_AE35) * 0x9E37_79B9_7F4A_7C15 >> 49)
	for b.slot[i] != 0 { n := b.node[b.slot[i]]; if n.var == var && n.lo == lo && n.hi == hi { return b.slot[i] }; i = (i + 1) & (2 * BDD_NODES - 1) }
	if b.count >= BDD_NODES { b.full = true; return 0 }
	b.node[b.count] = {lo, hi, var}
	b.slot[i] = u16(b.count)
	b.count += 1
	return u16(b.count - 1)
}

// if f then g else h. Depth is bounded by the 64 variables.
bdd_ite :: proc "contextless" (b: ^Bdd, f, g, h: u16) -> u16 {
	if b.full { return 0 }
	if f == 1 || g == h { return g }
	if f == 0 { return h }
	if g == 1 && h == 0 { return f }
	k := int((u64(f) * 0x9E37_79B9 ~ u64(g) * 0x85EB_CA6B ~ u64(h) * 0xC2B2_AE35) * 0x9E37_79B9_7F4A_7C15 >> 50)
	if m := b.memo[k]; m.f == f && m.g == g && m.h == h { return m.r }
	b.work += 1
	x, y, z := b.node[f], b.node[g], b.node[h]
	v := min(x.var, y.var, z.var)
	lo := bdd_ite(b, x.lo if x.var == v else f, y.lo if y.var == v else g, z.lo if z.var == v else h)
	hi := bdd_ite(b, x.hi if x.var == v else f, y.hi if y.var == v else g, z.hi if z.var == v else h)
	r := bdd_node(b, v, lo, hi)
	if !b.full { b.memo[k] = {f, g, h, r} }
	return r
}

bdd_parity :: proc "contextless" (b: ^Bdd, mask: u64, parity: u8) -> u16 { // 1 where parity(mask & x) == parity
	even, odd := u16(1), u16(0)
	for j := 63; j >= 0; j -= 1 { if (mask >> uint(j)) & 1 != 0 { even, odd = bdd_node(b, u16(j), even, odd), bdd_node(b, u16(j), odd, even) } }
	return odd if parity != 0 else even
}

bdd_program :: proc "contextless" (b: ^Bdd, p: ^Program) -> (r: u16, ok: bool) {
	if !program_valid(p) { return 0, false }
	v: [PROGRAM_MAX]u16
	for g, i in p.line[:p.count] {
		switch g.op {
		case .INPUT: v[i] = bdd_node(b, u16(g.a), 0, 1)
		case .CONST: v[i] = u16(g.a)
		case .NOT: v[i] = bdd_ite(b, v[g.a], 0, 1)
		case .AND: v[i] = bdd_ite(b, v[g.a], v[g.b], 0)
		case .OR: v[i] = bdd_ite(b, v[g.a], 1, v[g.b])
		case .XOR: v[i] = bdd_ite(b, v[g.a], bdd_ite(b, v[g.b], 0, 1), v[g.b])
		case .MUX: v[i] = bdd_ite(b, v[g.a], v[g.c], v[g.b])
		case .PARITY: v[i] = bdd_parity(b, g.mask, 1)
		case .ATLEAST:
			at: [65]u16 // at[j]: at least j of the inputs handled so far
			at[0] = 1
			seen := 0
			for j := 63; j >= 0; j -= 1 {
				if (g.mask >> uint(j)) & 1 == 0 { continue }
				seen += 1
				for c := min(seen, int(g.a)); c >= 1; c -= 1 { at[c] = bdd_node(b, u16(j), at[c], at[c - 1]) }
			}
			v[i] = at[g.a] if g.a <= 64 else 0
		}
	}
	return v[p.count - 1], !b.full
}

bdd_any :: proc "contextless" (b: ^Bdd, f: u16) -> (x: u64, ok: bool) {
	at := f
	for at > 1 { n := b.node[at]; if n.lo != 0 { at = n.lo } else { x |= bit(int(n.var)); at = n.hi } }
	return x, at == 1
}

bdd_decide :: proc "contextless" (b: ^Bdd, s, f: u16) -> (d: Split) {
	one := bdd_ite(b, s, f, 0)
	zero := bdd_ite(b, f, 0, s)
	if b.full { d.outcome = .CAPACITY_EXCEEDED; return }
	v, y := bdd_any(b, one)
	u, n := bdd_any(b, zero)
	d.u, d.v, d.value = u, v, 1 if y else 0
	d.outcome = .AMBIGUOUS if y && n else .RESOLVED if y || n else .INCONSISTENT
	return
}
