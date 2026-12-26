package yggdrasil

// GENESIS: gives every point a 2-adic address by splitting the set in two again and again. The side taken at depth d
// is bit d of the address. Points must lie in the domain below, which keeps every product exact.

MAX_COORD  :: 32_767 // and down to -32,768
MAX_DIM    :: 4_096
MAX_POINTS :: 1 << 20

// Points as one flat array, dim coordinates each. Borrowed, not copied.
Points :: struct {
	coords: []i32,
	n, dim: int,
}

point :: #force_inline proc(p: Points, i: int) -> []i32 { return p.coords[i * p.dim:][:p.dim] }

points_admitted :: proc(p: Points) -> bool {
	if p.dim < 1 || p.dim > MAX_DIM || p.n < 0 || p.n > MAX_POINTS || len(p.coords) != p.n * p.dim { return false }
	return coords_admitted(p.coords)
}

@(private)
coords_admitted :: proc(v: []i32) -> bool {
	worst: i32 = 0
	for x in v { worst = max(worst, x ~ (x >> 31)) } // x, or -x - 1 below zero
	return worst <= MAX_COORD
}

Zoom_Node :: struct {
	left, right:  i32, // -1 in a leaf
	first, count: i32, // members are order[first:][:count]
	depth:        i32,
	radius:       i64, // no member is farther than this from the centre
}

Zoom_Tree :: struct {
	points:     Points,
	addrs:      []u64, // logical addresses; these outlive the nodes
	order:      []i32,
	nodes:      [dynamic]Zoom_Node,
	envelopes:  [dynamic]i32, // per node: lowest corner, highest corner, centre
	build_cost: i64,          // coordinate operations spent on building
}

dist_sq :: proc(a, b: []i32) -> (s: i64) {
	other := b[:len(a)]
	for x, i in a {
		d := i64(x - other[i])
		s += d * d
	}
	return s
}

isqrt_floor :: proc(v: i64) -> i64 {
	if v <= 0 { return 0 }
	rest, root := u64(v), u64(0)
	bit := u64(1) << (uint(bit_len(rest) - 1) & ~uint(1))
	for bit != 0 {
		if rest >= root + bit {
			rest -= root + bit
			root = (root >> 1) + bit
		} else {
			root >>= 1
		}
		bit >>= 2
	}
	return i64(root)
}

isqrt_ceil :: proc(v: i64) -> i64 {
	r := isqrt_floor(v)
	return r if r * r >= v else r + 1
}

// Squared distance from q to the nearest point of the box.
box_bound :: proc(q, lo, hi: []i32) -> (s: i64) {
	low, high := lo[:len(q)], hi[:len(q)]
	for x, i in q {
		d := i64(max(low[i] - x, x - high[i], 0))
		s += d * d
	}
	return s
}

// The triangle inequality, with the distance rounded down and the radius rounded up, so it never claims too much.
ball_bound :: proc(q, centre: []i32, radius: i64) -> i64 {
	gap := max(isqrt_floor(dist_sq(q, centre)) - radius, 0)
	return gap * gap
}

@(private)
envelope :: #force_inline proc(t: ^Zoom_Tree, node: int) -> (lo, hi, centre: []i32) {
	d := t.points.dim
	e := t.envelopes[node * 3 * d:][:3 * d]
	return e[:d], e[d:2 * d], e[2 * d:]
}

node_bound :: #force_inline proc(t: ^Zoom_Tree, node: int, q: []i32) -> i64 {
	lo, hi, centre := envelope(t, node)
	return max(box_bound(q, lo, hi), ball_bound(q, centre, t.nodes[node].radius))
}

@(private)
Splitter :: struct {
	t:            ^Zoom_Tree,
	side, trial:  []bool, // per member: goes right
	spare:        []i32,
	s0, s1, w:    []i64,
	depth, leaf:  int,
}

// Refuses points outside the domain. An empty set gives an empty tree. Sets that cannot be split end in one leaf.
genesis_build :: proc(c: ^Ygg_Chain, p: Points, max_depth := 8, leaf_cap := 32, allocator := context.allocator) -> (t: Zoom_Tree, r: Ygg_Receipt_64) {
	if !points_admitted(p) || max_depth < 0 || max_depth > 64 || leaf_cap < 1 { return {}, refuse(c, .GENESIS) }
	t = {
		points = p,
		addrs = make([]u64, p.n, allocator), order = make([]i32, p.n, allocator),
		nodes = make([dynamic]Zoom_Node, allocator), envelopes = make([dynamic]i32, allocator),
	}
	if p.n > 0 {
		s := Splitter{
			t = &t, depth = max_depth, leaf = leaf_cap,
			side = make([]bool, p.n, allocator), trial = make([]bool, p.n, allocator), spare = make([]i32, p.n, allocator),
			s0 = make([]i64, p.dim, allocator), s1 = make([]i64, p.dim, allocator), w = make([]i64, p.dim, allocator),
		}
		for &o, i in t.order { o = i32(i) }
		grow(&s, 0, p.n, 0)
		delete(s.side, allocator)
		delete(s.trial, allocator)
		delete(s.spare, allocator)
		delete(s.s0, allocator)
		delete(s.s1, allocator)
		delete(s.w, allocator)
	}
	h := u64(0)
	for a in t.addrs { h = fold64(h, a) }
	return t, seal(c, .GENESIS, .CERTIFIED_EXACT, .CERTIFIED, h, u64(len(t.nodes)), 0, {pt = p.n, rent = -t.build_cost})
}

tree_destroy :: proc(t: ^Zoom_Tree, allocator := context.allocator) {
	delete(t.addrs, allocator)
	delete(t.order, allocator)
	delete(t.nodes)
	delete(t.envelopes)
	t^ = {}
}

@(private)
grow :: proc(s: ^Splitter, first, count, depth: int) -> i32 {
	t := s.t
	id := len(t.nodes)
	append(&t.nodes, Zoom_Node{left = -1, right = -1, first = i32(first), count = i32(count), depth = i32(depth)})
	resize(&t.envelopes, (id + 1) * 3 * t.points.dim)
	members := t.order[first:][:count]

	lo, hi, centre := envelope(t, id)
	copy(lo, point(t.points, int(members[0])))
	copy(hi, lo)
	for m in members[1:] {
		for x, j in point(t.points, int(m)) {
			lo[j] = min(lo[j], x)
			hi[j] = max(hi[j], x)
		}
	}
	flat := true
	for &x, j in centre {
		x = (lo[j] + hi[j]) >> 1
		flat &&= lo[j] == hi[j]
	}
	far: i64 = 0
	for m in members { far = max(far, dist_sq(centre, point(t.points, int(m)))) }
	t.nodes[id].radius = isqrt_ceil(far)
	t.build_cost += i64(3 * count * t.points.dim)

	if depth >= s.depth || count <= s.leaf || flat { return i32(id) }
	left := split(s, members)
	if left == 0 { return i32(id) }
	for m in members[left:] { t.addrs[m] |= u64(1) << uint(depth) }
	l := grow(s, first, left, depth + 1)
	r := grow(s, first + left, count - left, depth + 1)
	t.nodes[id].left, t.nodes[id].right = l, r
	return i32(id)
}

// Two far-apart members seed two groups, then up to three rounds of 2-means move members to the nearer mean.
// Reorders members so that the left group comes first, each group in its old order. Returns the size of the left
// group, or 0 if the set cannot be split.
@(private)
split :: proc(s: ^Splitter, members: []i32) -> int {
	p := s.t.points
	a := farthest(s, members, int(members[0]))
	b := farthest(s, members, a)
	if a == b { return 0 }
	for x, j in point(p, a) { s.s0[j] = i64(x) }
	for x, j in point(p, b) { s.s1[j] = i64(x) }
	n0, n1 := 1, 1
	for round in 0..<4 {
		left, moved := assign(s, members, n0, n1)
		if left == 0 || left == len(members) {
			if round == 0 { return 0 }
			break
		}
		if round > 0 && !moved { break }
		s.side, s.trial = s.trial, s.side
		n0, n1 = left, len(members) - left
		if round == 3 { break }
		for j in 0..<p.dim { s.s0[j], s.s1[j] = 0, 0 }
		for m, i in members {
			sum := s.s1 if s.side[i] else s.s0
			for x, j in point(p, int(m)) { sum[j] += i64(x) }
		}
		s.t.build_cost += i64(len(members) * p.dim)
	}
	l, r := 0, n0
	for m, i in members {
		if s.side[i] {
			s.spare[r] = m
			r += 1
		} else {
			s.spare[l] = m
			l += 1
		}
	}
	copy(members, s.spare[:len(members)])
	return n0
}

@(private)
farthest :: proc(s: ^Splitter, members: []i32, from: int) -> int {
	best, at := i64(-1), from
	for m in members {
		if d := dist_sq(point(s.t.points, from), point(s.t.points, int(m))); d > best { best, at = d, int(m) }
	}
	s.t.build_cost += i64(len(members) * s.t.points.dim)
	return at
}

// With group sums S0, S1 of sizes n0, n1, x is at least as near to the left mean exactly when
//   2*n0*n1 * (w . x) <= n0^2*|S1|^2 - n1^2*|S0|^2,   w = n0*S1 - n1*S0.
// Everything stays below 2^123 for admitted points.
@(private)
assign :: proc(s: ^Splitter, members: []i32, n0, n1: int) -> (left: int, moved: bool) {
	q0, q1: i128
	for j in 0..<s.t.points.dim {
		s.w[j] = i64(n0) * s.s1[j] - i64(n1) * s.s0[j]
		q0 += i128(s.s0[j]) * i128(s.s0[j])
		q1 += i128(s.s1[j]) * i128(s.s1[j])
	}
	limit := i128(n0) * i128(n0) * q1 - i128(n1) * i128(n1) * q0
	scale := i128(n0) * i128(n1) * 2
	for m, i in members {
		dot: i128
		for x, j in point(s.t.points, int(m)) { dot += i128(s.w[j]) * i128(x) }
		right := scale * dot > limit
		moved ||= right != s.side[i]
		s.trial[i] = right
		left += 0 if right else 1
	}
	s.t.build_cost += i64(len(members) * s.t.points.dim)
	return left, moved
}
