package symphonia

// S07 CHROMA: k-colouring. COLOURED is only ever returned after checking every edge.

CHROMA_N    :: 256
CHROMA_NONE :: u8(255)

Chroma_Scratch :: struct {
	phase: [CHROMA_N]u8,
	freq, res, force: [CHROMA_N]i32,
	shift: [CHROMA_N]u8,
	used:  [CHROMA_N]u32,
	order: [CHROMA_N]u16,
	next:  [CHROMA_N]u8,
	near:  [CHROMA_N][8]u16,
	tabu:  [CHROMA_N][8]u32,
}

Chroma_Verdict :: enum u8 { UNRESOLVED, COLOURED, PROVEN_IMPOSSIBLE, REFUSED }

colour_conflicts :: proc "contextless" (g: ^Graph, col: []u8) -> (c: int) {
	for e in g.edges { if col[e.u] == col[e.v] || col[e.u] == CHROMA_NONE { c += 1 } }
	return c
}

@(private)
chroma_verdict :: proc "contextless" (g: ^Graph, col: []u8, k: int) -> Chroma_Verdict {
	for c in col[:g.n] { if int(c) >= k { return .UNRESOLVED } }
	return .COLOURED if colour_conflicts(g, col) == 0 else .UNRESOLVED
}

// Repulsive phases with a k-fold pin; colour = which of the k sectors the phase sits in.
chroma_phase :: proc "contextless" (g: ^Graph, k, ticks: int, pin: i32, seed: u64, col: []u8, s: ^Chroma_Scratch) -> (work: i64, v: Chroma_Verdict) {
	if g.n > CHROMA_N || k < 2 || k > 8 { return 0, .REFUSED }
	n := g.n
	rng := rng_make(seed)
	for i in 0..<n { s.phase[i] = u8(rng_u64(&rng)); s.freq[i] = 0; s.res[i] = 0; s.shift[i] = 0 }
	o := Osc(u8){phase = s.phase[:n], freq = s.freq[:n], res = s.res[:n], force = s.force[:n], shift = s.shift[:n], pin_k = pin, pin_m = u32(k)}
	if cadence_set(&o, g, .LOCAL_DEGREE, 0) != .OK { return 0, .REFUSED }
	half := ticks >> 1
	for t in 0..<ticks {
		o.pin_k = pin if t >= half else 0
		osc_sweep(&o, g, -1)
	}
	for i in 0..<n { c := (u32(s.phase[i]) * u32(k) + 128) >> 8; col[i] = u8(c) if c < u32(k) else 0 }
	return i64(2 * g.m) * i64(ticks), chroma_verdict(g, col, k)
}

// Tabu repair: always takes the best move of a clashing node, and forbids the colour it left for a while, so the
// search can climb out of dead ends. Keeps a neighbour-colour count table. Work counts table cells read or
// written. Stops at zero clashes or at the budget. The earlier min-conflict walk solved nothing on the tuning
// set and was replaced (see OPTIMIZATION-LEDGER.json).
chroma_repair :: proc "contextless" (g: ^Graph, k: int, budget: i64, seed: u64, col: []u8, s: ^Chroma_Scratch) -> (work: i64, v: Chroma_Verdict) {
	if g.n > CHROMA_N || k < 2 || k > 8 { return 0, .REFUSED }
	rng := rng_make(seed)
	n := g.n
	for i in 0..<n {
		if int(col[i]) >= k { col[i] = 0 }
		s.near[i], s.tabu[i] = {}, {}
	}
	for e in g.edges { s.near[e.u][col[e.v]] += 1; s.near[e.v][col[e.u]] += 1 }
	bad := colour_conflicts(g, col)
	best := bad
	work = 3 * i64(g.m)
	for step := u32(1); bad > 0 && work < budget; step += 1 {
		pick_i, pick_c, pick_d, ties, clashing := -1, 0, max(int), 0, 0
		for i in 0..<n {
			here := int(s.near[i][col[i]])
			if here == 0 { continue }
			clashing += 1
			for c in 0..<k {
				if c == int(col[i]) { continue }
				d := int(s.near[i][c]) - here
				if s.tabu[i][c] > step && bad + d >= best { continue }
				if d < pick_d { pick_d = d; pick_i = i; pick_c = c; ties = 1 } else if d == pick_d {
					ties += 1
					if rng_below(&rng, ties) == 0 { pick_i = i; pick_c = c }
				}
			}
		}
		work += i64(n + clashing * k)
		if pick_i < 0 { continue }
		old := col[pick_i]
		s.tabu[pick_i][old] = step + 1 + u32(rng_below(&rng, 10)) + u32(clashing * 5 >> 3)
		col[pick_i] = u8(pick_c)
		bad += pick_d
		best = min(best, bad)
		for a in g.start[pick_i]..<g.start[pick_i + 1] { x := g.nbr[a]; s.near[x][old] -= 1; s.near[x][pick_c] += 1 }
		work += 2 * i64(g.start[pick_i + 1] - g.start[pick_i])
	}
	return work, chroma_verdict(g, col, k)
}

// First fit in index order (dsatur = false) or most-constrained-first (dsatur = true).
chroma_greedy :: proc "contextless" (g: ^Graph, k: int, dsatur: bool, col: []u8, s: ^Chroma_Scratch) -> (work: i64, v: Chroma_Verdict) {
	if g.n > CHROMA_N || k < 1 || k > 32 { return 0, .REFUSED }
	n := g.n
	for i in 0..<n { col[i] = CHROMA_NONE; s.used[i] = 0 }
	full := u32(u64(1) << uint(k) - 1)
	for step in 0..<n {
		i := step
		if dsatur {
			best := -1
			for j in 0..<n {
				if col[j] != CHROMA_NONE { continue }
				key := pop64(u64(s.used[j])) << 16 + int(g.start[j + 1] - g.start[j])
				if key > best { best = key; i = j }
			}
			work += i64(n)
		}
		free := full & ~s.used[i]
		if free == 0 { return work, .UNRESOLVED }
		c := bit_len(free & (~free + 1)) - 1
		col[i] = u8(c)
		for a in g.start[i]..<g.start[i + 1] { s.used[g.nbr[a]] |= 1 << c }
		work += i64(g.start[i + 1] - g.start[i])
	}
	return work, chroma_verdict(g, col, k)
}

// Backtracking over nodes in degree order, first node's colours broken by symmetry. Decides the question or
// runs out of nodes.
chroma_exact :: proc "contextless" (g: ^Graph, k: int, node_budget: int, col: []u8, s: ^Chroma_Scratch) -> (nodes: int, v: Chroma_Verdict) {
	n := g.n
	if n > CHROMA_N || k < 1 || k > 32 { return 0, .REFUSED }
	for i in 0..<n {
		col[i] = CHROMA_NONE
		d, j := g.start[i + 1] - g.start[i], i
		for j > 0 && g.start[int(s.order[j - 1]) + 1] - g.start[s.order[j - 1]] < d { s.order[j] = s.order[j - 1]; j -= 1 }
		s.order[j] = u16(i)
		s.next[i] = 0
	}
	depth := 0
	for depth < n {
		if nodes >= node_budget { return nodes, .UNRESOLVED }
		nodes += 1
		i := s.order[depth]
		c := int(s.next[depth])
		top := min(k, depth + 1) // node at depth d never needs a colour above d
		found := false
		for ; c < top; c += 1 {
			ok := true
			for a in g.start[i]..<g.start[int(i) + 1] { if int(col[g.nbr[a]]) == c { ok = false; break } }
			if ok { found = true; break }
		}
		if found {
			col[i] = u8(c)
			s.next[depth] = u8(c + 1)
			depth += 1
			if depth < n { s.next[depth] = 0 }
			continue
		}
		col[i] = CHROMA_NONE
		if depth == 0 { return nodes, .PROVEN_IMPOSSIBLE }
		depth -= 1
		col[s.order[depth]] = CHROMA_NONE
	}
	return nodes, chroma_verdict(g, col, k)
}
