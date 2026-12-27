// The rotated surface code: d x d cells (d odd), one qubit each, and d*d - 1 checks between them, coloured like a
// chessboard. A check looks at the four cells around it, or at two on the rim. It can only say odd or even.
//
// Two kinds of damage are healed apart from each other. A flip (X) is seen by the Z checks, a phase (Z) by the X checks,
// and Y is both. A chain of flips is invisible except at its two ends: the particles. Chains of flips may also end at the
// upper and lower rim, chains of phases at the left and right one. Only a chain from rim to rim harms what is stored.
package synodia

MAX_D :: 17
MAX_CELLS :: MAX_D * MAX_D
MAX_CHECKS :: (MAX_CELLS - 1) >> 1 // of each kind
MAX_ROUNDS :: MAX_D
MAX_NODES :: MAX_CHECKS * (MAX_ROUNDS + 1)
MAX_EDGES :: (MAX_CELLS + MAX_CHECKS) * MAX_ROUNDS
RIM :: i16(-1)

Kind :: enum u8 {FLIP, PHASE}

// The places where particles can be, and the edges by which one mishap links two of them, or one and the rim.
// With misreads, one layer of places for each round and a last one for the readout of all cells, which is not misread.
Graph :: struct {
	kind:             Kind,
	d, cells, checks: int,
	rounds:           int, // 0: checks are never misread
	step:             int, // edges in one round: the cells, then the checks
	n_nodes, n_edges: int,
	a, b:             [MAX_EDGES]i16, // b may be RIM
	first:            [MAX_NODES + 1]i32,
	around:           [2 * MAX_EDGES]i16, // the edges at each place
	plaquette:        [MAX_CHECKS][2]u8, // row and column of the check's lower right cell, 0..d
}

valid_d :: proc "contextless" (d: int) -> bool {return d >= 3 && d <= MAX_D && d & 1 == 1}

graph_init :: proc "contextless" (g: ^Graph, kind: Kind, d: int, rounds := 0) -> bool {
	if !valid_d(d) || rounds < 0 || rounds > MAX_ROUNDS {return false}
	g^ = {kind = kind, d = d, cells = d * d, checks = (d * d - 1) >> 1, rounds = rounds}
	number: [(MAX_D + 1) * (MAX_D + 1)]i16
	k := 0
	for i in 0 ..= d {
		for j in 0 ..= d {
			inner_i, inner_j := i > 0 && i < d, j > 0 && j < d
			number[i * (d + 1) + j] = RIM
			mine := (i + j) & 1 == int(kind)
			if mine && (inner_i && inner_j || kind == .FLIP && inner_i || kind == .PHASE && inner_j) {
				number[i * (d + 1) + j] = i16(k)
				g.plaquette[k] = {u8(i), u8(j)}
				k += 1
			}
		}
	}
	layers := max(rounds, 1)
	g.step = g.cells + (g.checks if rounds > 0 else 0)
	g.n_nodes = g.checks * (rounds + 1)
	g.n_edges = g.step * layers
	for t in 0 ..< layers {
		for r in 0 ..< d {
			for c in 0 ..< d {
				p, q := r * (d + 1) + c, (r + 1) * (d + 1) + c + 1
				if (r + c) & 1 != int(kind) {p, q = p + 1, q - 1}
				one, two := number[p], number[q]
				if one == RIM {one, two = two, one}
				e := t * g.step + r * d + c
				g.a[e] = one + i16(t * g.checks)
				g.b[e] = RIM if two == RIM else two + i16(t * g.checks)
			}
		}
		if rounds == 0 {break}
		for v in 0 ..< g.checks {
			e := t * g.step + g.cells + v
			g.a[e], g.b[e] = i16(t * g.checks + v), i16((t + 1) * g.checks + v)
		}
	}
	for e in 0 ..< g.n_edges {
		g.first[g.a[e] + 1] += 1
		if g.b[e] != RIM {g.first[g.b[e] + 1] += 1}
	}
	for v in 0 ..< g.n_nodes {g.first[v + 1] += g.first[v]}
	at := g.first
	for e in 0 ..< g.n_edges {
		for v in ([2]i16{g.a[e], g.b[e]}) {
			if v == RIM {continue}
			g.around[at[v]] = i16(e)
			at[v] += 1
		}
	}
	return true
}

// Where the particles sit after these mishaps (a cell or a check for each edge). Returns their number.
particles :: proc "contextless" (g: ^Graph, mishaps, marks: []bool) -> (n: int) {
	for v in 0 ..< g.n_nodes {marks[v] = false}
	for e in 0 ..< g.n_edges {
		if !mishaps[e] {continue}
		marks[g.a[e]] ~= true
		if g.b[e] != RIM {marks[g.b[e]] ~= true}
	}
	for v in 0 ..< g.n_nodes {n += int(marks[v])}
	return
}

// Mishaps and repair together: does any particle remain, and does a chain run from rim to rim? Such a chain crosses the
// first row (flips) or the first column (phases) an odd number of times.
judge :: proc "contextless" (g: ^Graph, mishaps, fix: []bool) -> (clean, harmed: bool) {
	odd: [MAX_NODES]bool
	for e in 0 ..< g.n_edges {
		if mishaps[e] == fix[e] {continue}
		odd[g.a[e]] ~= true
		if g.b[e] != RIM {odd[g.b[e]] ~= true}
		cell := e
		for cell >= g.step {cell -= g.step}
		if cell < g.cells && crosses(g, cell) {harmed ~= true}
	}
	for v in 0 ..< g.n_nodes {
		if odd[v] {return false, harmed}
	}
	return true, harmed
}

crosses :: #force_inline proc "contextless" (g: ^Graph, cell: int) -> bool {
	if g.kind == .FLIP {return cell < g.d}
	c := cell
	for c >= g.d {c -= g.d}
	return c == 0
}
