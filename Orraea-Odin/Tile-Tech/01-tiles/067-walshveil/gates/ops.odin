package walshveil_gates

import wv "../src"

// ---- random numbers: state += golden ratio, then mix64 ----

Rng :: struct {
	state: u64,
}

rng_next :: proc "contextless" (r: ^Rng) -> u64 {
	r.state += 0x9e3779b97f4a7c15
	return wv.mix64(r.state)
}

rng_below :: proc "contextless" (r: ^Rng, n: int) -> int {
	return int((rng_next(r) >> 32) * u64(n) >> 32)
}

rng_range :: proc "contextless" (r: ^Rng, lo, hi: int) -> i64 {
	return i64(lo + rng_below(r, hi - lo + 1))
}

// ---- operators under test ----

Dense_Kind :: enum u8 {
	PLAIN, // A x
	RMS, // A x * floor(4096 / max(1, isqrt(|x|^2)))
	LAYER, // the same after subtracting the mean
	SIGNED_GAIN, // the gain depends on the sign of the first entry
	HALVED, // floor(A x / 4): not linear, numerators need not divide
}

Dense_Op :: struct {
	kind:      Dense_Kind,
	a:         []i32, // row-major
	d:         int,
	epoch:     u64,
	calls:     int,
	change_at: int, // at this call the matrix is replaced by its negative; 0 for never
	silent:    bool, // the change does not touch the epoch
	counter:   i64, // stateful operators add this to every output
	stateful:  bool,
	centred:   [wv.MAX_DIM]i64,
}

isqrt :: proc "contextless" (n: u128) -> i64 {
	r := u128(0)
	for b := uint(63); b < 64; b -= 1 {
		t := r | 1 << b
		if t * t <= n { r = t }
	}
	return i64(r)
}

dense_gain :: proc "contextless" (ctx: rawptr, x: []i64) -> i64 {
	o := cast(^Dense_Op)ctx
	#partial switch o.kind {
	case .RMS:
		return 4096 / max(1, isqrt(wv.energy(x)))
	case .LAYER:
		sum := i64(0)
		for v in x { sum += v }
		mean := sum / i64(len(x))
		n := u128(0)
		for v in x { n += u128((v - mean) * (v - mean)) }
		return 4096 / max(1, isqrt(n))
	case .SIGNED_GAIN:
		return 3 if x[0] >= 0 else 5
	}
	return 1
}

dense_epoch :: proc "contextless" (ctx: rawptr) -> u64 { return (cast(^Dense_Op)ctx).epoch }

dense_reset :: proc "contextless" (ctx: rawptr) { (cast(^Dense_Op)ctx).counter = 0 }

dense_eval :: proc "contextless" (ctx: rawptr, x, y: []i64) -> bool {
	o := cast(^Dense_Op)ctx
	if len(x) != o.d || len(y) != o.d { return false }
	o.calls += 1
	if o.change_at != 0 && o.calls == o.change_at {
		for &v in o.a { v = -v }
		if !o.silent { o.epoch += 1 }
	}
	from := x
	if o.kind == .LAYER {
		sum := i64(0)
		for v in x { sum += v }
		mean := sum / i64(o.d)
		for v, i in x { o.centred[i] = v - mean }
		from = o.centred[:o.d]
	}
	gain := dense_gain(ctx, x)
	for r in 0 ..< o.d {
		sum := i64(0)
		for c, j in o.a[r * o.d:][:o.d] { sum += i64(c) * from[j] }
		y[r] = sum * gain
		if o.kind == .HALVED { y[r] = sum >> 2 }
		if o.stateful { y[r] += o.counter }
	}
	if o.stateful { o.counter += 1 }
	return true
}

dense_operator :: proc(o: ^Dense_Op) -> wv.Wv_Operator {
	caps := wv.Wv_Caps{.STATELESS}
	switch o.kind {
	case .PLAIN:
		caps += {.LINEAR, .ZEROED_BLOCKS_OK}
	case .RMS:
		caps += {.SIGN_INVARIANT_GAIN, .GAIN_READABLE, .ZEROED_BLOCKS_OK}
	case .LAYER, .SIGNED_GAIN:
		caps += {.GAIN_READABLE}
	case .HALVED:
	}
	if o.stateful { caps = caps - {.STATELESS} + {.RESETTABLE} }
	return {ctx = o, contract = {revision = 1, dim = u32(o.d), caps = caps, in_bits = 20, out_bits = 48}, eval = dense_eval, epoch = dense_epoch, gain = dense_gain, reset = dense_reset}
}

// Nonzero blocks only. Extra edges are the ones nobody declared.
Edge :: struct {
	to, from: int,
	a:        [16]i64, // width x width, at most 4 x 4
}

Sparse_Op :: struct {
	edges: []Edge,
	extra: []Edge,
	width: int,
	d:     int,
	epoch: u64,
	calls: int,
}

sparse_epoch :: proc "contextless" (ctx: rawptr) -> u64 { return (cast(^Sparse_Op)ctx).epoch }

sparse_eval :: proc "contextless" (ctx: rawptr, x, y: []i64) -> bool {
	o := cast(^Sparse_Op)ctx
	if len(x) != o.d || len(y) != o.d { return false }
	o.calls += 1
	for &v in y { v = 0 }
	for list in ([2][]Edge{o.edges, o.extra}) {
		for &e in list {
			for i in 0 ..< o.width {
				sum := i64(0)
				for j in 0 ..< o.width { sum += e.a[i * o.width + j] * x[e.from * o.width + j] }
				y[e.to * o.width + i] += sum
			}
		}
	}
	return true
}

sparse_operator :: proc(o: ^Sparse_Op) -> wv.Wv_Operator {
	return {ctx = o, contract = {revision = 1, dim = u32(o.d), caps = {.STATELESS, .LINEAR, .ZEROED_BLOCKS_OK}, in_bits = 20, out_bits = 40}, eval = sparse_eval, epoch = sparse_epoch}
}

// y[out] = sum of coefficient * product of entries. One entry per block.
Term :: struct {
	coefficient: i64,
	m:           wv.Wv_Monomial,
}

Poly_Op :: struct {
	terms: []Term,
	k:     int,
	calls: int,
}

poly_eval :: proc "contextless" (ctx: rawptr, x, y: []i64) -> bool {
	o := cast(^Poly_Op)ctx
	o.calls += 1
	for &v in y { v = 0 }
	for &t in o.terms { y[max(t.m.out, 0)] += term_value(&t, x) }
	return true
}

term_value :: proc "contextless" (t: ^Term, x: []i64) -> i64 {
	p := t.coefficient
	for i in 0 ..< t.m.n { for _ in 0 ..< t.m.times[i] { p *= x[t.m.block[i]] } }
	return p
}

poly_operator :: proc(o: ^Poly_Op) -> wv.Wv_Operator {
	never :: proc "contextless" (ctx: rawptr) -> u64 { return 7 }
	return {ctx = o, contract = {revision = 1, dim = u32(o.k), caps = {.STATELESS, .POLYNOMIAL}, in_bits = 4, out_bits = 40}, eval = poly_eval, epoch = never}
}

// ---- making inputs ----

random_matrix :: proc(r: ^Rng, d, bound: int) -> []i32 {
	a := make([]i32, d * d)
	for &v in a { v = i32(rng_range(r, -bound, bound)) }
	return a
}

random_vector :: proc(r: ^Rng, d, bound: int) -> []i64 {
	x := make([]i64, d)
	for &v in x { v = rng_range(r, -bound, bound) }
	return x
}

random_block :: proc(r: ^Rng, to, from, width, bound: int) -> (e: Edge) {
	e.to, e.from = to, from
	for &v in e.a[:width * width] { v = rng_range(r, -bound, bound) }
	return
}

// The declared operator of a graph: a block on every port and one for each direction of every edge.
graph_edges :: proc(r: ^Rng, g: ^wv.Wv_Graph, width: int) -> []Edge {
	list: [dynamic]Edge
	for i in 0 ..< g.n {
		append(&list, random_block(r, i, i, width, 6))
		for j in 0 ..< g.n { if wv.set_has(g.adj[i], j) { append(&list, random_block(r, i, j, width, 6)) } }
	}
	return list[:]
}

// What the block diagonal alone gives.
diagonal_truth :: proc(edges: []Edge, width, d: int, x: []i64) -> []i64 {
	y := make([]i64, d)
	for &e in edges {
		if e.to != e.from { continue }
		for i in 0 ..< width { for j in 0 ..< width { y[e.to * width + i] += e.a[i * width + j] * x[e.from * width + j] } }
	}
	return y
}

king_graph :: proc(side: int) -> (g: wv.Wv_Graph) {
	g.n = side * side
	for i in 0 ..< g.n {
		for j in 0 ..< i {
			if abs(i / side - j / side) <= 1 && abs(i % side - j % side) <= 1 { wv.graph_link(&g, i, j) }
		}
	}
	return
}

random_graph :: proc(r: ^Rng, n, percent: int) -> (g: wv.Wv_Graph) {
	g.n = n
	for i in 0 ..< n { for j in 0 ..< i { if rng_below(r, 100) < percent { wv.graph_link(&g, i, j) } } }
	return
}

// Buffers for one run.
Desk :: struct {
	acc, sx, y, out, row: []i64,
}

desk :: proc(d: int) -> Desk {
	return {make([]i64, d), make([]i64, d), make([]i64, d), make([]i64, d), make([]i64, d)}
}

// A whole schedule from start to certificate.
pinch :: proc(op: ^wv.Wv_Operator, p: ^wv.Wv_Partition, s: ^wv.Wv_Label_Schedule, x: []i64, w: Desk, keep: []i64 = nil) -> (st: wv.Wv_Stream, r: wv.Wv_Receipt_64) {
	thread: wv.Wv_Thread
	wv.stream_begin(&st, op, p, s, x, w.acc, w.sx, w.y, keep, 0)
	wv.stream_run(&st, max(u32))
	r = wv.stream_finish(&st, true, &thread)
	return
}
