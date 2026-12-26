package symphonia

// S06 CHOIR and S09 METAMORPH: signed couplings learned from which features are active together. The learning
// path sees activity masks only. Weights are i8 with stated bounds; hitting a bound is part of the rule, not a
// hidden saturation of an invariant.

CHOIR_N :: 64

Choir_Rule :: struct { up, down, cap, bind, split: i8 }

Choir :: struct {
	n:       u32,
	updates: u32,
	w:       [CHOIR_N][CHOIR_N]i8,
}

// One observation: pairs seen together move up, pairs where only one is active move down.
choir_observe :: proc "contextless" (c: ^Choir, r: Choir_Rule, active: u64) {
	for i in 0..<int(c.n) {
		if (active >> uint(i)) & 1 == 0 { continue }
		for j in 0..<int(c.n) {
			if i == j { continue }
			both := (active >> uint(j)) & 1 != 0
			v := i32(c.w[i][j]) + (i32(r.up) if both else -i32(r.down))
			v = clamp(v, -i32(r.cap), i32(r.cap))
			c.w[i][j] = i8(v)
			c.w[j][i] = i8(v)
			c.updates += 1
		}
	}
}

Relation :: enum u8 { AMBIGUOUS, BOUND, SEPARATE }

choir_direct :: proc "contextless" (c: ^Choir, r: Choir_Rule, i, j: int) -> Relation {
	v := c.w[i][j]
	if v >= r.bind { return .BOUND }
	if v <= -r.split { return .SEPARATE }
	return .AMBIGUOUS
}

// Runs the learned couplings as an oscillator bank. work counts pair visits.
choir_settle :: proc "contextless" (c: ^Choir, phase: []u8, ticks: int, seed: u64) -> (work: i64) {
	rng := rng_make(seed)
	n := int(c.n)
	res: [CHOIR_N]i32
	shift: [CHOIR_N]u32
	for i in 0..<n {
		phase[i] = u8(rng_u64(&rng))
		sum: u32 = 0
		for j in 0..<n { sum += u32(abs(i32(c.w[i][j]))) }
		shift[i] = bit_len(sum)
	}
	for _ in 0..<ticks {
		for i in 0..<n {
			f: i32 = 0
			for j in 0..<n { f += i32(c.w[i][j]) * tri8(phase[j] - phase[i]) }
			z := res[i] + f
			q := round_shift(z, shift[i])
			res[i] = z - (q << shift[i])
			phase[i] += u8(q)
		}
		work += i64(n * n)
	}
	return work
}

choir_phase_relation :: proc "contextless" (a, b: u8) -> Relation {
	d := abs(i32(i8(a - b)))
	if d <= 16 { return .BOUND }
	if d >= 40 { return .SEPARATE }
	return .AMBIGUOUS
}

// --- sparse store with contexts ---

META_N   :: 32
META_K   :: 8  // strongest partners kept per feature
META_CTX :: 4
META_LOG :: 8

Meta_Edge :: struct { to: u8, w: i8 } // w = 0 marks a free slot

Meta_Context :: struct { row: [META_N][META_K]Meta_Edge }

Meta_Rule :: struct { up, down, cap, bind: i8, alarm, grace: u8, decay_every: u16, contexts: bool }

Metamorph :: struct {
	ctx:      [META_CTX]Meta_Context,
	log:      [META_LOG]u32, // latest activity masks
	stamp:    [META_CTX]u32, // when each context was last left
	t:        u32,
	n:        u16,
	decay_in: u16,
	log_at:   u8,
	live:     u8,
	used:     u8,
	surprise: u8,
	frozen:   b8, // plasticity off; context choice still works
	grace:    u8, // observations a new context gets before it can raise the alarm
	pad:      [2]u8,
}

meta_init :: proc "contextless" (m: ^Metamorph, r: Meta_Rule, n: int) -> Status {
	if n < 2 || n > META_N { return .REFUSED_CAPACITY }
	m^ = {}
	m.n, m.used, m.decay_in, m.grace = u16(n), 1, r.decay_every, r.grace
	return .OK
}

meta_bound :: proc "contextless" (m: ^Metamorph, r: Meta_Rule, ctx, i, j: int) -> bool {
	for e in m.ctx[ctx].row[i] { if e.w >= r.bind && int(e.to) == j { return true } }
	return false
}

// How well a context explains a mask: +1 for each active pair it knows, -1 for each it does not.
@(private)
meta_fit :: proc "contextless" (m: ^Metamorph, r: Meta_Rule, ctx: int, mask: u32) -> (fit: int) {
	for i in 0..<int(m.n) {
		if (mask >> uint(i)) & 1 == 0 { continue }
		known := 0
		for e in m.ctx[ctx].row[i] { if e.w >= r.bind && (mask >> e.to) & 1 != 0 { known += 1 } }
		others := pop64(u64(mask)) - 1
		fit += 2 * known - others
	}
	return fit
}

@(private)
meta_learn :: proc "contextless" (m: ^Metamorph, r: Meta_Rule, mask: u32) {
	c := &m.ctx[m.live]
	for i in 0..<int(m.n) {
		if (mask >> uint(i)) & 1 == 0 { continue }
		missing := mask & ~(u32(1) << uint(i))
		for &e in c.row[i] {
			if e.w == 0 { continue }
			if (mask >> e.to) & 1 != 0 { e.w = min(e.w + r.up, r.cap); missing &= ~(u32(1) << e.to) } else { e.w = max(e.w - r.down, 0) }
		}
		// admit new partners into free slots, else wear down the weakest
		for missing != 0 {
			j := bit_len(missing & (~missing + 1)) - 1
			missing &= missing - 1
			weak := 0
			for e, k in c.row[i] { if e.w < c.row[i][weak].w { weak = k } }
			if c.row[i][weak].w == 0 { c.row[i][weak] = Meta_Edge{u8(j), r.up} } else { c.row[i][weak].w -= 1 }
		}
	}
	if m.decay_in > 0 {
		m.decay_in -= 1
		if m.decay_in == 0 {
			m.decay_in = r.decay_every
			for &row in c.row { for &e in row { if e.w > 0 && e.w < r.bind { e.w -= 1 } } }
		}
	}
}

// One observation. Returns true when the live context changed.
meta_observe :: proc "contextless" (m: ^Metamorph, r: Meta_Rule, mask: u32) -> (switched: bool) {
	m.t += 1
	m.log[m.log_at] = mask
	m.log_at = (m.log_at + 1) & (META_LOG - 1)
	if m.grace > 0 { m.grace -= 1 } else if r.contexts && mask & (mask - 1) != 0 {
		if meta_fit(m, r, int(m.live), mask) < 0 { m.surprise = min(m.surprise + 2, 200) } else if m.surprise > 0 { m.surprise -= 1 }
		if m.surprise >= r.alarm {
			// score every stored context on the last half of the log
			best, best_fit := -1, 0
			for c in 0..<int(m.used) {
				fit := 0
				for k in 1..=(META_LOG >> 1) { fit += meta_fit(m, r, c, m.log[(int(m.log_at) - k) & (META_LOG - 1)]) }
				if fit > best_fit { best = c; best_fit = fit }
			}
			fresh := best < 0
			if fresh && !m.frozen {
				if int(m.used) < META_CTX { best = int(m.used); m.used += 1 } else {
					best = 1 if m.live == 0 else 0
					for c in 0..<META_CTX { if c != int(m.live) && m.stamp[c] < m.stamp[best] { best = c } }
				}
				m.ctx[best] = {}
				m.grace = r.grace
			}
			if best >= 0 && best != int(m.live) { m.stamp[m.live] = m.t; m.live = u8(best); switched = true }
			m.surprise = 0
		}
	}
	if !m.frozen { meta_learn(m, r, mask) }
	return switched
}
