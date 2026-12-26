package kintsugi

// The smallest kind of rule: "next to state s, in direction d, an empty cell becomes t". One such line is an arrow.

Arrows :: struct {
	gives: [8][256]u8, // 0 where there is no arrow
	count: int,
}

// What an empty cell becomes; `clash` when two arrows disagree.
follow :: proc "contextless" (r: ^Arrows, around: [8]u8) -> (v: u8, clash: bool) {
	for s, d in around {
		g := r.gives[d][s] if s != 0 else 0
		if g == 0 || g == v { continue }
		if v != 0 { return v, true }
		v = g
	}
	return
}

point :: proc "contextless" (r: ^Arrows, p: ^Picture, from: int, d: int) -> bool {
	to := from + AROUND[d]
	if p.cells[from] == 0 || p.cells[to] == 0 { return false }
	r.gives[(d + 4) & 7][p.cells[from]] = p.cells[to] // the new cell looks back
	r.count += 1
	return true
}

// A round trip through every cell of the picture, by trying. `stride` 1 allows all neighbours, 2 only N, E, S, W.
tour :: proc "contextless" (p: ^Picture, stride: int, turns: ^[SIDE * SIDE]u8) -> (length: int, found: bool) {
	cells, start := 0, 0
	for v, i in p.cells { if v != 0 { cells += 1; if start == 0 { start = i } } }
	been: [ROOM]bool
	path: [SIDE * SIDE]int
	next: [SIDE * SIDE]int
	path[0] = start
	been[start] = true
	n := 1
	for n > 0 {
		here := path[n - 1]
		moved := false
		for next[n - 1] < 8 {
			d := next[n - 1]
			next[n - 1] += stride
			to := here + AROUND[d]
			if n == cells && to == start { turns[n - 1] = u8(d); return cells, true }
			if n == cells || p.cells[to] == 0 || been[to] { continue }
			turns[n - 1] = u8(d)
			path[n] = to
			next[n] = 0
			been[to] = true
			n += 1
			moved = true
			break
		}
		if !moved { been[here] = false; n -= 1 }
	}
	return cells, false
}
