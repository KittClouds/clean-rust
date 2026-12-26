package symphonia

// Shared graph store plus S02 HARMONY, S04 RESONANCE, S05 BIFURCATION and S10 CADENCE.

Edge :: struct { u, v: u16, w: i16 }

// Compressed rows over caller-owned buffers. arcs = 2 * edges.
Graph :: struct {
	n, m:  int,
	start: []u32, // n + 1
	nbr:   []u16,
	w:     []i16,
	eid:   []u32,
	edges: []Edge,
}

// Refuses self loops, repeated edges and out-of-range nodes. Buffers: start n+1, nbr/w/eid 2m.
graph_build :: proc "contextless" (g: ^Graph, n: int, edges: []Edge, start: []u32, nbr: []u16, w: []i16, eid: []u32) -> Status {
	m := len(edges)
	if n <= 0 || n > 65535 || len(start) < n + 1 || len(nbr) < 2 * m || len(w) < 2 * m || len(eid) < 2 * m { return .REFUSED_CAPACITY }
	for i in 0..=n { start[i] = 0 }
	for e in edges {
		if int(e.u) >= n || int(e.v) >= n || e.u == e.v { return .REFUSED_INPUT }
		start[int(e.u) + 1] += 1
		start[int(e.v) + 1] += 1
	}
	for i in 0..<n { start[i + 1] += start[i] }
	for e, k in edges {
		// start[] doubles as the write cursor and is shifted back afterwards
		a, b := start[e.u], start[e.v]
		nbr[a], w[a], eid[a] = e.v, e.w, u32(k)
		nbr[b], w[b], eid[b] = e.u, e.w, u32(k)
		start[e.u] += 1
		start[e.v] += 1
	}
	for i := n; i > 0; i -= 1 { start[i] = start[i - 1] }
	start[0] = 0
	g^ = Graph{n, m, start[:n + 1], nbr[:2 * m], w[:2 * m], eid[:2 * m], edges}
	for i in 0..<n {
		row := nbr[start[i]:start[i + 1]]
		for a, x in row { for b in row[x + 1:] { if a == b { return .REFUSED_INPUT } } }
	}
	return .OK
}

Gain_Mode :: enum u8 { FIXED, GLOBAL_DEGREE, LOCAL_DEGREE }

// A bank of oscillators over phase type P (u8 or u16). All slices are caller-owned and length n.
Osc :: struct($P: typeid) {
	phase:  []P,
	freq:   []i32,
	res:    []i32,
	force:  []i32,
	shift:  []u8,
	pin_k:  i32, // S05: strength of the harmonic pin, 0 = off
	pin_m:  u32, // S05: number of attractors
	pin_at: P,
	discharged: i64, // S04: residual given up when a gain became coarser, in units of 2^-31 phase
}

amplitude :: #force_inline proc "contextless" ($P: typeid) -> i32 { return i32(1) << (size_of(P) * 8 - 2) }

// S04: changing the gain keeps the residual's meaning. Going finer is exact. Going coarser rounds and reports
// the part that no longer fits: res_old == (res_new << (s0 - s1)) + lost.
residual_convert :: proc "contextless" (res: i32, s0, s1: u32) -> (new_res, lost: i32) {
	if s1 >= s0 { return res << (s1 - s0), 0 }
	d := s0 - s1
	new_res = round_shift(res, d)
	return new_res, res - (new_res << d)
}

// S10: picks each node's shift. base adds head-room over the (weighted) degree. Refuses graphs whose worst-case
// force could leave the 30-bit range.
cadence_set :: proc "contextless" (o: ^Osc($P), g: ^Graph, mode: Gain_Mode, base: u32) -> Status {
	amp := i64(amplitude(P))
	top: u32 = 0
	for pass in 0..<2 {
		for i in 0..<g.n {
			sum: i64 = 0
			for a in g.start[i]..<g.start[i + 1] { sum += i64(abs(i32(g.w[a]))) }
			if pass == 0 {
				if (sum + i64(abs(o.pin_k))) * amp >= 1 << 30 { return .REFUSED_OVERFLOW }
				top = max(top, bit_len(u32(sum)))
				continue
			}
			s := base
			switch mode {
			case .FIXED:
			case .GLOBAL_DEGREE: s += top
			case .LOCAL_DEGREE: s += bit_len(u32(sum))
			}
			if s > 24 { return .REFUSED_CAPACITY }
			lost: i32
			o.res[i], lost = residual_convert(o.res[i], u32(o.shift[i]), s)
			o.discharged += i64(lost) << (31 - u32(o.shift[i]))
			o.shift[i] = u8(s)
		}
	}
	return .OK
}

// One synchronous tick. sign = +1 attracts, -1 repels. Returns the number of phases moved by coupling.
osc_step :: proc "contextless" (o: ^Osc($P), g: ^Graph, sign: i32) -> (moved: int) #no_bounds_check {
	for i in 0..<g.n {
		p, f := o.phase[i], i32(0)
		for a in g.start[i]..<g.start[i + 1] { f += i32(g.w[a]) * tri(o.phase[g.nbr[a]] - p) }
		f *= sign
		if o.pin_k != 0 { f -= o.pin_k * tri(P(u32(p - o.pin_at) * o.pin_m)) }
		o.force[i] = f
	}
	for i in 0..<g.n {
		s := u32(o.shift[i])
		z := o.res[i] + o.force[i]
		q := round_shift(z, s)
		o.res[i] = z - (q << s)
		o.phase[i] += P(o.freq[i] + q)
		if q != 0 { moved += 1 }
	}
	return moved
}

// In-place variant: each node sees its neighbours' newest phases.
osc_sweep :: proc "contextless" (o: ^Osc($P), g: ^Graph, sign: i32) -> (moved: int) #no_bounds_check {
	for i in 0..<g.n {
		p, f := o.phase[i], i32(0)
		for a in g.start[i]..<g.start[i + 1] { f += i32(g.w[a]) * tri(o.phase[g.nbr[a]] - p) }
		f *= sign
		if o.pin_k != 0 { f -= o.pin_k * tri(P(u32(p - o.pin_at) * o.pin_m)) }
		s := u32(o.shift[i])
		z := o.res[i] + f
		q := round_shift(z, s)
		o.res[i] = z - (q << s)
		o.phase[i] = p + P(o.freq[i] + q)
		if q != 0 { moved += 1 }
	}
	return moved
}

// Balanced states (exact opposites, evenly spaced rings) feel no force and never move. When nothing moved and
// the phases still differ, this nudges each node by -1, 0 or +1 from a seeded stream.
osc_unstick :: proc "contextless" (o: ^Osc($P), g: ^Graph, rng: ^Rng) {
	unit := i32(1) << (size_of(P) * 8 - 8)
	for i in 0..<g.n { o.phase[i] += P(unit * i32(rng_below(rng, 3) - 1)) }
}

// Dense all-to-all unit coupling on u8 phases through a phase histogram: cost n + 65536 instead of n * n, and
// equal to osc_step on the complete graph. All nodes share one shift.
dense_step :: proc "contextless" (phase: []u8, res: []i32, shift: u32) -> Status {
	n := len(phase)
	if n > 65535 || len(res) != n || shift > 24 { return .REFUSED_INPUT }
	hist: [256]i32
	for p in phase { hist[p] += 1 }
	// sum over all phases of wave(q - p) depends on p only, so 256 values serve every node.
	force: [256]i32
	#no_bounds_check for p in 0..<256 {
		f: i32 = 0
		for q in 0..<256 { f += hist[q] * i32(TRI8_LUT[u8(q - p)]) }
		force[p] = f
	}
	for p, i in phase {
		z := res[i] + force[p]
		q := round_shift(z, shift)
		res[i] = z - (q << shift)
		phase[i] = p + u8(q)
	}
	return .OK
}

// Length of the shortest arc that holds every phase, on the 256-step dial. 0 means all equal.
arc_spread :: proc "contextless" (phase: []$P) -> int {
	seen: [256]bool
	for p in phase { seen[u8(p >> (size_of(P) * 8 - 8))] = true }
	first, last, gap := -1, -1, 0
	for i in 0..<256 {
		if !seen[i] { continue }
		if first < 0 { first = i } else { gap = max(gap, i - last) }
		last = i
	}
	if first < 0 { return 0 }
	gap = max(gap, first + 256 - last)
	return 256 - gap
}
