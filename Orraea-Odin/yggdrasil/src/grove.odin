package yggdrasil

import "core:slice"

// GROVE: in an ultrametric, the two smallest of the three depths between any three objects are equal. Medians of
// several views can break that. The closure repairs it: the depth of a pair becomes the best worst step over all
// paths between them, which a maximum spanning tree gives.
//
// WITNESS: a pair that was observed stays DIRECT with its observed depth. A pair known only through others is
// CLOSURE, with the path that supports it. One is never turned into the other.

Edge :: struct {
	u, v, depth: i32,
}

median3 :: proc(a, b, c: int) -> int { return max(min(a, b), min(max(a, b), c)) }

ultrametric_violated :: proc(ab, bc, ac: int) -> bool {
	lowest := min(ab, bc, ac)
	return median3(ab, bc, ac) != lowest
}

Grove :: struct {
	n, width: int,    // depths run from 0 to width
	direct:   []Edge, // u < v, sorted, one per pair
	parent:   []i32,  // spanning tree, -1 at a root
	step:     []i32,  // depth of the edge to the parent
	level:    []i32,
}

// Several observations of one pair keep the deepest. Refuses objects out of range, self-pairs and depths outside 0..width.
grove_build :: proc(edges: []Edge, n, width: int, allocator := context.allocator) -> (g: Grove, ok: bool) {
	if n < 0 || n > int(max(i32)) || width < 0 || width > 64 { return {}, false }
	for e in edges {
		if e.u < 0 || e.v < 0 || int(e.u) >= n || int(e.v) >= n || e.u == e.v || e.depth < 0 || int(e.depth) > width { return {}, false }
	}
	sorted := make([]Edge, len(edges), allocator)
	defer delete(sorted, allocator)
	for e, i in edges { sorted[i] = {min(e.u, e.v), max(e.u, e.v), e.depth} }
	slice.sort_by(sorted, proc(a, b: Edge) -> bool {
		if a.u != b.u { return a.u < b.u }
		if a.v != b.v { return a.v < b.v }
		return a.depth > b.depth
	})
	kept := 0
	for e in sorted {
		if kept > 0 && sorted[kept - 1].u == e.u && sorted[kept - 1].v == e.v { continue }
		sorted[kept] = e
		kept += 1
	}
	g = {n, width, make([]Edge, kept, allocator), make([]i32, n, allocator), make([]i32, n, allocator), make([]i32, n, allocator)}
	copy(g.direct, sorted)

	// Kruskal, deepest first. Ties go by object number, so the tree does not depend on the order of the input.
	slice.sort_by(sorted[:kept], proc(a, b: Edge) -> bool {
		if a.depth != b.depth { return a.depth > b.depth }
		if a.u != b.u { return a.u < b.u }
		return a.v < b.v
	})
	group := make([]i32, n, allocator)
	size := make([]i32, n, allocator)
	defer delete(group, allocator)
	defer delete(size, allocator)
	for i in 0..<n { group[i], size[i], g.parent[i], g.level[i] = i32(i), 1, -1, -1 }
	find :: proc(group: []i32, x: i32) -> i32 {
		at := x
		for group[at] != at {
			group[at] = group[group[at]]
			at = group[at]
		}
		return at
	}
	for e in sorted[:kept] {
		big, small := e.u, e.v
		gb, gs := find(group, big), find(group, small)
		if gb == gs { continue }
		if size[gb] < size[gs] { big, small, gb, gs = small, big, gs, gb }
		// make `small` the root of its own tree, then hang it below `big`
		above, step := big, e.depth
		for at := small; at >= 0; {
			next, next_step := g.parent[at], g.step[at]
			g.parent[at], g.step[at] = above, step
			above, step, at = at, next_step, next
		}
		group[gs] = gb
		size[gb] += size[gs]
	}
	for i in 0..<n {
		hops, top := i32(0), i32(i)
		for g.level[top] < 0 && g.parent[top] >= 0 {
			top = g.parent[top]
			hops += 1
		}
		at_level := max(g.level[top], 0) + hops
		for at := i32(i); g.level[at] < 0; at = g.parent[at] {
			g.level[at] = at_level
			at_level -= 1
			if g.parent[at] < 0 { break }
		}
	}
	return g, true
}

grove_destroy :: proc(g: ^Grove, allocator := context.allocator) {
	delete(g.direct, allocator)
	delete(g.parent, allocator)
	delete(g.step, allocator)
	delete(g.level, allocator)
	g^ = {}
}

Witness :: struct {
	rel:     Rel_Kind, // DIRECT, CLOSURE, UNRESOLVED, or CERTIFIED for an object and itself
	depth:   int,      // observed for DIRECT, best worst step for CLOSURE
	closure: int,      // closure depth in every case; -1 if there is no path
	hops:    int,      // length of the path that supports the closure depth
}

direct_depth :: proc(g: ^Grove, u, v: int) -> (depth: int, ok: bool) {
	a, b := i32(min(u, v)), i32(max(u, v))
	base, n := 0, len(g.direct)
	for n > 0 {
		half := (n + 1) >> 1
		e := g.direct[base + half - 1]
		if e.u < a || (e.u == a && e.v < b) { base += half }
		n -= half
	}
	if base == len(g.direct) || g.direct[base].u != a || g.direct[base].v != b { return 0, false }
	return int(g.direct[base].depth), true
}

// Writes the supporting path, u first and v last, as far as `path` has room; it needs hops + 1 places.
witness :: proc(g: ^Grove, u, v: int, path: []i32) -> (w: Witness, ok: bool) {
	if u < 0 || v < 0 || u >= g.n || v >= g.n { return {}, false }
	if u == v {
		if len(path) > 0 { path[0] = i32(u) }
		return {.CERTIFIED, g.width, g.width, 0}, true
	}
	a, b := i32(u), i32(v)
	worst := i32(max(i32))
	up, down := 0, 0
	for a != b {
		if g.level[a] >= g.level[b] {
			if g.parent[a] < 0 { // both are roots now, of different trees
				d, seen := direct_depth(g, u, v)
				assert(!seen, "a direct pair is always connected")
				return {.UNRESOLVED, d, -1, 0}, true
			}
			if up < len(path) { path[up] = a }
			up += 1
			worst = min(worst, g.step[a])
			a = g.parent[a]
		} else {
			worst = min(worst, g.step[b])
			b = g.parent[b]
			down += 1
		}
	}
	w = {.CLOSURE, int(worst), int(worst), up + down}
	if up < len(path) { path[up] = a }
	at := i32(v)
	for i := w.hops; i > up; i -= 1 {
		if i < len(path) { path[i] = at }
		at = g.parent[at]
	}
	if d, seen := direct_depth(g, u, v); seen { w.rel, w.depth = .DIRECT, d }
	return w, true
}

// result is the depth. aux holds the closure depth in the low half and the hops of its path in the high half.
op_witness :: proc(c: ^Ygg_Chain, g: ^Grove, u, v: int, path: []i32) -> (w: Witness, r: Ygg_Receipt_64) {
	ok: bool
	w, ok = witness(g, u, v, path)
	if !ok || len(path) < w.hops + 1 { return {}, refuse(c, .WITNESS) }
	status := Status.CERTIFIED_EXACT
	#partial switch w.rel {
	case .CLOSURE:    status = .CLOSURE_WITNESSED
	case .UNRESOLVED: return w, seal(c, .WITNESS, .UNRESOLVED, .UNRESOLVED, 0, 0)
	}
	flags := FLAG_CONFLICT if w.closure > w.depth else u8(0)
	return w, seal(c, .WITNESS, status, w.rel, u64(w.depth), u64(w.closure) | u64(w.hops) << 32, 0, {probe = w.hops}, flags)
}

// Three depths of one triple. result is 1 if they break the ultrametric rule, aux is the closure depth of the weakest pair.
op_triple :: proc(c: ^Ygg_Chain, ab, bc, ac: int) -> Ygg_Receipt_64 {
	if min(ab, bc, ac) < 0 || max(ab, bc, ac) > 64 { return refuse(c, .GROVE) }
	return exact(c, .GROVE, 1 if ultrametric_violated(ab, bc, ac) else 0, u64(median3(ab, bc, ac)))
}
