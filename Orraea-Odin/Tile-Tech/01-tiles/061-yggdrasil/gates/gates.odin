package gates

import "core:slice"
import ygg "../src"

// Every number is checked again by oracles/verify_yggdrasil.py. `*_digest` fields fold the actual answers, not only the error counts.
Report :: struct {
	// G1
	ultra7_triples, ultra7_viols: int,
	valuation8_pairs, valuation8_errs: int,
	balls8_checks, balls8_errs: int,
	ball_algebra_trials, ball_algebra_errs: int,
	radix_checks, radix_errs: int,
	var_triples, var_viols, var_errs: int,
	slice_checks, slice_errs: int,
	nearest_queries, nearest_errs: int,
	nearest_digest: u64,
	// G2
	tri_values, tri_errs: int,
	tri_isometry_pairs, tri_isometry_errs: int,
	swap_pairs, swap_errs: int,
	break_before, break_after: int,
	ergod_cycle, ergod_not_single: int,
	ergod_digest: u64,
	inv_trials, inv_errs, inv_even_refused: int,
	sqrt16_valid, sqrt16_errs, sqrt16_refused: int,
	sqrt64_trials, sqrt64_errs: int,
	hensel_digest: u64,
	// G3
	zoom_queries, zoom_errs, zoom_certificate_errs: int,
	wide_errs: int,       // coordinates over the whole admitted range, where the split needs more than 64 bits
	wide_addresses: u64,
	// G4
	median_ab, median_bc, median_ac, median_violated: int,
	closure_graphs, closure_viols, closure_errs, witness_errs: int,
	closure_digest: u64,
	chain_pairs, chain_closure, chain_false_direct, chain_depth, chain_hops: int,
	// G5
	rm_repairs, rm_errs: int,
	bch_repairs, bch_errs: int,
	leaf_repairs, leaf_errs: int,
	uep_roundtrip_errs: int,
	uep_tables_digest, uep_codes_digest: u64,
	uep_trials: int,
	uep_distortion, tmr_distortion, uep_root_loss, tmr_root_loss: [3]int, // at 2, 5 and 8 %, in units of 2^-16
	burst_trials, burst_uep_loss, burst_tmr_loss: int,
	burst_exhaustive, burst_exhaustive_loss: int,
	haar_trials, haar_errs: int,
	haar_digest: u64,
	haar_depths, haar_depth_errs: int,
	// G6
	summary_checks, summary_errs, interval_checks, interval_errs: int,
	graft_trials, graft_errs, stale_offered, stale_admitted: int,
	summary_digest: u64,
	chorus_errs, chorus_ops, dense_ops: [3]int, // N = 64, 256, 1024
	chorus_digest: u64,
	radial_accepted, nonradial_refused, nonradial_values: int,
}

Zoom_Row :: struct {
	world:        World,
	dim, queries: int,
	errs:         int,
	pt, bound:    int,
	gave_up_at:   int,
	flat, spent:  i64,
	build:        i64,
	nodes:        int,
	pure:         int, // points whose depth-4 ball belongs mostly to their own cluster; Clustered only
	addresses, hits: u64,
}

ZOOM_DIMS :: [3]int{8, 32, 64}
ZOOM_ROWS :: 12

Journal :: struct {
	items: [128]ygg.Ygg_Receipt_64,
	len:   int,
}

@(private)
keep :: proc(j: ^Journal, r: ygg.Ygg_Receipt_64) -> ygg.Ygg_Receipt_64 {
	j.items[j.len] = r
	j.len += 1
	return r
}

run :: proc(rep: ^Report, rows: ^[ZOOM_ROWS]Zoom_Row) {
	algebra(rep)
	seek(rep)
	isometries(rep)
	hensel(rep)
	zoom(rep, rows)
	closure(rep)
	aegis(rep)
	haar(rep)
	summaries(rep)
	chorus(rep)
}

// Answers that stay exact even if the way to them goes wrong: a poor split still searches correctly, a neighbouring
// code still repairs. These values were computed by the oracle as well, from the definitions.
PIN_WIDE  :: u64(16406815809854026304)
PIN_ROWS  :: u64(17236729688620856255)
PIN_CODES :: u64(5868374292077196168)

pin_rows :: proc(rows: ^[ZOOM_ROWS]Zoom_Row) -> (h: u64) {
	for w in rows { for v in ([4]u64{w.addresses, u64(w.pt), u64(w.bound), u64(w.build)}) { h = ygg.fold64(h, v) } }
	return h
}

passed :: proc(r: ^Report, rows: ^[ZOOM_ROWS]Zoom_Row) -> (ok: [8]bool) {
	ok[0] = true // decided by the caller
	ok[1] = r.ultra7_triples == 2_097_152 && r.ultra7_viols == 0 && r.valuation8_pairs == 65_536 && r.valuation8_errs == 0 &&
	        r.balls8_checks == 589_824 && r.balls8_errs == 0 && r.ball_algebra_trials == 20_000 && r.ball_algebra_errs == 0 &&
	        r.radix_errs == 0 && r.var_triples == 50_000 && r.var_viols == 0 && r.var_errs == 0 && r.slice_errs == 0 &&
	        r.nearest_queries == 1_000 && r.nearest_errs == 0
	ok[2] = r.tri_values == 65_536 && r.tri_errs == 0 && r.tri_isometry_errs == 0 && r.swap_errs == 0 &&
	        r.break_before == 2 && r.break_after == 0 && r.ergod_cycle == 65_536 && r.ergod_not_single == 0 &&
	        r.inv_trials == 5_000 && r.inv_errs == 0 && r.inv_even_refused == 5_000 &&
	        r.sqrt16_valid == 8_192 && r.sqrt16_errs == 0 && r.sqrt16_refused == 57_344 && r.sqrt64_trials == 5_000 && r.sqrt64_errs == 0
	ok[3] = r.zoom_queries == 624 && r.zoom_errs == 0 && r.zoom_certificate_errs == 0 && r.wide_errs == 0 && r.wide_addresses == PIN_WIDE && pin_rows(rows) == PIN_ROWS
	for w in rows {
		// "at least 93% skipped" and "below 0.15 of a flat scan", without dividing
		cheap := (w.queries * N - w.pt) * 100 >= 93 * w.queries * N && w.spent * 100 < 15 * w.flat
		switch w.world {
		case .Clustered:     ok[3] &&= w.gave_up_at == 0 && (w.dim != 64 || cheap)
		case .Duplicates:    ok[3] &&= w.gave_up_at == 0
		case .Diffuse:       ok[3] &&= w.dim < 32 || w.gave_up_at > 0
		case .All_Identical: ok[3] &&= w.gave_up_at > 0
		}
	}
	ok[4] = r.median_ab == 8 && r.median_bc == 8 && r.median_ac == 0 && r.median_violated == 1 &&
	        r.closure_viols == 0 && r.closure_errs == 0 && r.witness_errs == 0 &&
	        r.chain_pairs == 465 && r.chain_closure == 465 && r.chain_false_direct == 0 && r.chain_depth == 8 && r.chain_hops == 31
	ok[5] = r.rm_errs == 0 && r.bch_errs == 0 && r.leaf_repairs == 4096 && r.leaf_errs == 0 && r.uep_roundtrip_errs == 0 && r.burst_uep_loss == 0 && r.burst_tmr_loss == 500 &&
	        r.burst_trials == 500 && r.burst_exhaustive_loss == 0 && r.haar_trials == 200 && r.haar_errs == 0 && r.haar_depths == 9 && r.haar_depth_errs == 0
	ok[5] &&= ygg.fold64(r.uep_tables_digest, r.uep_codes_digest) == PIN_CODES
	for i in 0..<3 { ok[5] &&= r.uep_distortion[i] < r.tmr_distortion[i] }
	ok[6] = r.summary_checks == 12_000 && r.summary_errs == 0 && r.interval_errs == 0 && r.graft_errs == 0 && r.stale_admitted == 0 && r.stale_offered > 0 &&
	        r.chorus_errs == {} && r.chorus_ops == {316, 1276, 5116} && r.dense_ops == {8192, 131_072, 2_097_152} &&
	        r.radial_accepted == 1 && r.nonradial_refused == 1 && r.nonradial_values == 8
	ok[7] = true // likewise
	return ok
}

// The depth by its definition, one bit at a time.
@(private)
slow_depth :: proc(a, b: u64, w: int) -> (d: int) {
	for d < w && (a >> uint(d)) & 1 == (b >> uint(d)) & 1 { d += 1 }
	return d
}

algebra :: proc(rep: ^Report) {
	for a in u64(0)..<128 { for b in u64(0)..<128 {
		ab := ygg.depth_bin(a, b, 7)
		for x in u64(0)..<128 {
			rep.ultra7_triples += 1
			if ygg.depth_bin(a, x, 7) < min(ab, ygg.depth_bin(b, x, 7)) { rep.ultra7_viols += 1 }
		}
	} }
	for a in u64(0)..<256 { for b in u64(0)..<256 {
		d := slow_depth(a, b, 8)
		rep.valuation8_pairs += 1
		if ygg.depth_bin(a, b, 8) != d { rep.valuation8_errs += 1 }
		for k in 0..=8 {
			rep.balls8_checks += 1
			if ygg.ball_contains(ygg.ball_make(a, k), b) != (d >= k) { rep.balls8_errs += 1 }
		}
	} }
	r := Rng{SEED}
	for _ in 0..<20_000 { // against the 256 members themselves
		p := ygg.ball_make(next(&r), below(&r, 9))
		q := ygg.ball_make(next(&r) if below(&r, 2) == 0 else p.prefix ~ (next(&r) & 1) << uint(below(&r, 8)), below(&r, 9))
		met := false
		shared := 8
		for x in u64(0)..<256 {
			in_p, in_q := slow_depth(x, p.prefix, 8) >= p.k, slow_depth(x, q.prefix, 8) >= q.k
			met ||= in_p && in_q
			if in_p || in_q { shared = min(shared, slow_depth(x, p.prefix, 8)) }
		}
		j := ygg.ball_join(p, q)
		rep.ball_algebra_trials += 1
		if ygg.balls_intersect(p, q) != met || j.k != shared || !ygg.ball_contains(j, p.prefix) { rep.ball_algebra_errs += 1 }
	}
	for a in u64(0)..<256 { for b in u64(0)..<256 { for g in 0..=3 {
		digits := 0
		for digits < 8 >> uint(g) && (a >> uint(digits << uint(g))) & ygg.low_mask(1 << uint(g)) == (b >> uint(digits << uint(g))) & ygg.low_mask(1 << uint(g)) { digits += 1 }
		d, ok := ygg.depth_radix(a, b, g, 8)
		rep.radix_checks += 1
		if !ok || d != digits { rep.radix_errs += 1 }
	} } }
	for a in u64(0)..<3 { for b in u64(0)..<3 { // three siblings, all equally far apart
		d, ok := ygg.depth_radix(a, b, 1, 16)
		rep.radix_checks += 1
		if !ok || d != (8 if a == b else 0) { rep.radix_errs += 1 }
	} }
	widths := [4]int{2, 3, 1, 3}
	br, br_ok := ygg.branching_make(widths[:])
	if !br_ok { rep.var_errs += 1 }
	slow_var :: proc(a, b: u64, widths: []int) -> (d: int) {
		at := uint(0)
		for w in widths {
			if (a >> at) & ygg.low_mask(w) != (b >> at) & ygg.low_mask(w) { return d }
			at += uint(w)
			d += 1
		}
		return d
	}
	for _ in 0..<50_000 {
		a, b, x := u64(below(&r, 512)), u64(below(&r, 512)), u64(below(&r, 512))
		ab, bx, ax := ygg.depth_var(br, a, b), ygg.depth_var(br, b, x), ygg.depth_var(br, a, x)
		rep.var_triples += 1
		if ax < min(ab, bx) { rep.var_viols += 1 }
		if ab != slow_var(a, b, widths[:]) { rep.var_errs += 1 }
	}
	for i in u64(0)..<5 { for j in u64(0)..<i { if ygg.depth_var(br, 1 | i << 2, 1 | j << 2) != 1 { rep.var_errs += 1 } } }
}

seek :: proc(rep: ^Report) {
	top := max(u64)
	check :: proc(rep: ^Report, keys: []u64, w: int, queries: []u64) {
		s, ok := ygg.seek_build(keys, w)
		defer ygg.seek_destroy(&s)
		if !ok { rep.slice_errs += 1 }
		for q in queries { for k in 0..=w + 1 {
			lo, hi := ygg.ball_slice(s.rev, q, k, w)
			good := lo >= 0 && lo <= hi && hi <= len(keys)
			for id, i in s.ids { good &&= (i >= lo && i < hi) == (slow_depth(keys[id], q, w) >= min(k, w)) }
			rep.slice_checks += 1
			if !good { rep.slice_errs += 1 }
		} }
	}
	edges := [?]u64{0, 1, 2, 3, top - 1, top, top, 1 << 63, 0xAAAA_AAAA_AAAA_AAAA, 1, 0}
	asked := [?]u64{0, 1, 2, top, top - 1, 1 << 63, 0xAAAA_AAAA_AAAA_AAAA, 0x5555_5555_5555_5555}
	check(rep, edges[:], 64, asked[:])
	check(rep, edges[:1], 64, asked[:])
	check(rep, edges[:0], 64, asked[:])
	small: [40]u64
	r := Rng{SEED + 1}
	for w in ([4]int{1, 2, 5, 63}) {
		for &x in small { x = next(&r) & ygg.low_mask(w) }
		check(rep, small[:], w, small[:8])
	}
	flood: [600]u64 // long runs of ties on every side
	kinds := [4]u64{7, 7, 7 | 1 << 40, 6}
	for &x, i in flood { x = kinds[i & 3] }
	check(rep, flood[:], 64, asked[:4])
	for q in ([5]u64{7, 6, 5, 7 | 1 << 40, 0}) {
		s, _ := ygg.seek_build(flood[:], 64)
		defer ygg.seek_destroy(&s)
		depth, lo, hi, _ := ygg.nearest(s.rev, q, 64)
		l, h := ygg.ball_slice(s.rev, q, depth, 64)
		if l != lo || h != hi || lo >= hi { rep.nearest_errs += 1 }
	}
	// 4,096 keys, a quarter of them repeated, some queries among the keys
	keys: [4096]u64
	for &x, i in keys { x = keys[i >> 1] if i & 3 == 3 else next(&r) }
	s, _ := ygg.seek_build(keys[:], 64)
	defer ygg.seek_destroy(&s)
	for i in 0..<1000 {
		q := keys[below(&r, 4096)] ~ (0 if i & 1 == 0 else u64(1) << uint(below(&r, 64))) if i & 3 != 3 else next(&r)
		best, ties := -1, 0
		for x in keys {
			d := slow_depth(x, q, 64) if ygg.depth_bin(x, q, 64) >= best else -1
			if d > best { best, ties = d, 0 }
			if d == best { ties += 1 }
		}
		depth, lo, hi, ok := ygg.nearest(s.rev, q, 64)
		good := ok && depth == best && hi - lo == ties
		for id in s.ids[lo:hi] { good &&= ygg.depth_bin(keys[id], q, 64) == best }
		rep.nearest_queries += 1
		if !good { rep.nearest_errs += 1 }
		for v in ([3]int{depth, lo, hi}) { rep.nearest_digest = ygg.fold64(rep.nearest_digest, u64(v)) }
	}
}

isometries :: proc(rep: ^Report) {
	seen: [65_536]bool
	for x in u64(0)..<65_536 {
		y := ygg.tri_forward(x, 16)
		rep.tri_values += 1
		if seen[y] || ygg.tri_inverse(y, 16) != x || ygg.tri_inverse_fast(y, 16) != x { rep.tri_errs += 1 }
		seen[y] = true
	}
	r := Rng{SEED + 2}
	for _ in 0..<100_000 {
		a := next(&r)
		d := below(&r, 65)
		b := a ~ ((next(&r) | 1) << uint(d)) // depth d exactly, or equal for 64
		rep.tri_isometry_pairs += 1
		fa, fb := ygg.tri_forward(a, 64), ygg.tri_forward(b, 64)
		if ygg.depth_bin(fa, fb, 64) != d || ygg.tri_inverse(fa, 64) != a || ygg.tri_inverse_fast(b, 64) != ygg.tri_inverse(b, 64) { rep.tri_isometry_errs += 1 }
		k := 1 + below(&r, 64)
		p := a & ygg.low_mask(k) if below(&r, 2) == 0 else next(&r) & ygg.low_mask(k)
		q := p ~ u64(1) << uint(k - 1)
		sa, sb := ygg.ball_swap(a, k, p, q), ygg.ball_swap(b, k, p, q)
		rep.swap_pairs += 1
		if ygg.depth_bin(sa, sb, 64) != d || ygg.ball_swap(sa, k, p, q) != a { rep.swap_errs += 1 }
	}
	// balls 001 and 000 are not siblings: 1 moves, 5 stays
	rep.break_before = ygg.depth_bin(1, 5, 64)
	rep.break_after = ygg.depth_bin(ygg.ball_swap(1, 3, 1, 0), ygg.ball_swap(5, 3, 1, 0), 64)
	for k in 1..=16 {
		steps, x := 0, u64(0)
		for {
			x = ygg.ergod_step(x, k)
			steps += 1
			if k == 16 { rep.ergod_digest = ygg.fold64(rep.ergod_digest, x) }
			if x == 0 || steps > 1 << uint(k) { break }
		}
		if steps != 1 << uint(k) { rep.ergod_not_single += 1 }
		if k == 16 { rep.ergod_cycle = steps }
	}
}

hensel :: proc(rep: ^Report) {
	r := Rng{SEED + 3}
	for _ in 0..<5_000 {
		m := next(&r) | 1
		x, ok := ygg.inv64(m)
		rep.inv_trials += 1
		if !ok || m * x != 1 { rep.inv_errs += 1 }
		if _, even := ygg.inv64(m - 1); !even { rep.inv_even_refused += 1 }
		a := (next(&r) << 3) | 1
		y, good := ygg.sqrt64(a)
		rep.sqrt64_trials += 1
		if !good || y * y != a || y & 3 != 1 || y >> 63 != 0 { rep.sqrt64_errs += 1 }
		rep.hensel_digest = ygg.fold64(ygg.fold64(rep.hensel_digest, x), y)
	}
	for a in u64(0)..<65_536 {
		y, ok := ygg.sqrt64(a)
		if a & 7 == 1 {
			rep.sqrt16_valid += 1
			if !ok || y * y != a || y & 3 != 1 || y >> 63 != 0 { rep.sqrt16_errs += 1 } // modulo 2^64, so modulo 2^16 as well
			rep.hensel_digest = ygg.fold64(rep.hensel_digest, y)
		} else if !ok {
			rep.sqrt16_refused += 1
		}
	}
}

// Points in the depth-4 ball where their own cluster is the most common one, added up over the balls.
purity :: proc(addrs: []u64) -> (pure: int) {
	count: [16][GROUPS]int
	for a, i in addrs { count[a & 15][i >> 6] += 1 }
	for &ball in count { pure += slice.max(ball[:]) }
	return pure
}

scene_run :: proc(rep: ^Report, s: ^Scene, world: World) -> (w: Zoom_Row) {
	c := ygg.chain_begin()
	t, built := ygg.genesis_build(&c, s.points)
	w = {world = world, dim = s.points.dim, queries = s.asked, build = t.build_cost, nodes = len(t.nodes), addresses = built.result_u64}
	if world == .Clustered { w.pure = purity(t.addrs) }
	f := ygg.forest_make(t)
	defer ygg.forest_destroy(&f)
	front := make([]ygg.Front, w.nodes)
	defer delete(front)
	all := make([]ygg.Hit, N)
	defer delete(all)
	for i in 0..<s.asked {
		q := s.queries[i * w.dim:][:w.dim]
		for &h, p in all { h = {ygg.dist_sq(q, ygg.point(s.points, p)), i32(p)} }
		slice.sort_by(all, proc(a, b: ygg.Hit) -> bool { return a.dist_sq < b.dist_sq || (a.dist_sq == b.dist_sq && a.id < b.id) })
		out: [TOP]ygg.Hit
		z, r := ygg.forest_query(&c, &f, q, TOP, front, out[:])
		if z.count != TOP || !slice.equal(out[:], all[:TOP]) { w.errs += 1 }
		if z.unexplored <= out[TOP - 1].dist_sq { rep.zoom_certificate_errs += 1 }
		w.pt += z.pt_evals
		w.bound += z.bound_evals
		w.hits = ygg.fold64(w.hits, r.result_u64)
	}
	w.gave_up_at, w.flat, w.spent = f.gave_up_at, f.flat_cost, f.spent
	// logical addresses are still there, whatever happened to the nodes
	h := u64(0)
	for a in f.tree.addrs { h = ygg.fold64(h, a) }
	if h != w.addresses { w.errs += 1 }
	return w
}

zoom :: proc(rep: ^Report, rows: ^[ZOOM_ROWS]Zoom_Row) {
	at := 0
	for world in World { for dim in ZOOM_DIMS {
		s := scene_make(world, dim, SEED)
		defer scene_destroy(&s)
		w := scene_run(rep, &s, world)
		rep.zoom_queries += w.queries
		rep.zoom_errs += w.errs
		rows[at] = w
		at += 1
	} }
	s := scene_make(.Diffuse, 8, SEED + 9)
	defer scene_destroy(&s)
	r := Rng{SEED + 9}
	for &x in s.points.coords { x = i32(between(&r, -32_768, 32_767)) }
	w := scene_run(rep, &s, .Diffuse)
	rep.wide_errs, rep.wide_addresses = w.errs, w.addresses
}

closure :: proc(rep: ^Report) {
	// three views of a, b, c; each is an ultrametric, their medians are not
	views := [3][3]u64{{0, 1 << 8, 1 << 9}, {0, 1 << 8, 1}, {1, 0, 1 << 8}}
	d: [3][3]int
	for v, i in views {
		d[i] = {ygg.depth_bin(v[0], v[1], 16), ygg.depth_bin(v[1], v[2], 16), ygg.depth_bin(v[0], v[2], 16)}
		if ygg.ultrametric_violated(d[i][0], d[i][1], d[i][2]) { rep.closure_errs += 1 }
	}
	rep.median_ab = ygg.median3(d[0][0], d[1][0], d[2][0])
	rep.median_bc = ygg.median3(d[0][1], d[1][1], d[2][1])
	rep.median_ac = ygg.median3(d[0][2], d[1][2], d[2][2])
	rep.median_violated = 1 if ygg.ultrametric_violated(rep.median_ab, rep.median_bc, rep.median_ac) else 0

	r := Rng{SEED + 4}
	SIZE :: 24
	path: [64]i32
	for trial in 0..<200 {
		edges: [dynamic]ygg.Edge
		defer delete(edges)
		seen, wide: [SIZE][SIZE]int
		for i in 0..<SIZE { for j in 0..<SIZE { seen[i][j], wide[i][j] = -1, -1 } }
		if trial == 0 { // the triple from above
			append(&edges, ygg.Edge{0, 1, 8}, ygg.Edge{1, 2, 8}, ygg.Edge{0, 2, 0})
		} else {
			count := below(&r, 60) // not in the loop head: Odin evaluates the end of a range again on every pass
			for _ in 0..<count {
				u, v := below(&r, SIZE), below(&r, SIZE)
				if u != v { append(&edges, ygg.Edge{i32(u), i32(v), i32(below(&r, 17))}) }
			}
		}
		for e in edges {
			best := max(seen[e.u][e.v], int(e.depth))
			seen[e.u][e.v], seen[e.v][e.u] = best, best
		}
		wide = seen
		for k in 0..<SIZE { for i in 0..<SIZE { for j in 0..<SIZE { wide[i][j] = max(wide[i][j], min(wide[i][k], wide[k][j])) } } }
		g, ok := ygg.grove_build(edges[:], SIZE, 16)
		defer ygg.grove_destroy(&g)
		if !ok { rep.closure_errs += 1 }
		rep.closure_graphs += 1
		for u in 0..<SIZE { for v in 0..<SIZE {
			if u == v { continue }
			w, _ := ygg.witness(&g, u, v, path[:])
			rel := ygg.Rel_Kind.DIRECT if seen[u][v] >= 0 else .CLOSURE if wide[u][v] >= 0 else .UNRESOLVED
			if w.rel != rel || w.closure != wide[u][v] || (rel == .DIRECT && w.depth != seen[u][v]) { rep.closure_errs += 1 }
			if rel != .UNRESOLVED { // every step of the path was observed, and the worst one is the claimed depth
				worst := 99
				for i in 0..<w.hops { worst = min(worst, seen[path[i]][path[i + 1]]) }
				if worst != w.closure || int(path[0]) != u || int(path[w.hops]) != v { rep.witness_errs += 1 }
			}
			for value in ([3]int{w.depth, w.closure, w.hops}) { rep.closure_digest = ygg.fold64(rep.closure_digest, u64(value)) }
			for x in 0..<SIZE { if x != u && x != v && w.closure < min(wide[u][x], wide[x][v]) { rep.closure_viols += 1 } }
		} }
	}

	chain: [31]ygg.Edge
	for &e, i in chain { e = {i32(i), i32(i + 1), 8} }
	g, _ := ygg.grove_build(chain[:], 32, 16)
	defer ygg.grove_destroy(&g)
	for i in 0..<32 { for j in i + 2..<32 {
		w, _ := ygg.witness(&g, i, j, path[:])
		rep.chain_pairs += 1
		if w.rel == .CLOSURE && w.depth == 8 && w.hops == j - i { rep.chain_closure += 1 }
		if w.rel == .DIRECT { rep.chain_false_direct += 1 }
	} }
	w, _ := ygg.witness(&g, 0, 31, path[:])
	rep.chain_depth, rep.chain_hops = w.depth, w.hops
	for i in 0..<32 { if int(path[i]) != i { rep.witness_errs += 1 } }
}

BER := [3]u64{85_899_345, 214_748_364, 343_597_383} // 2, 5 and 8 % of 2^32

noise :: proc(r: ^Rng, code_bits: int, chance: u64) -> (e: u64) {
	for i in 0..<uint(code_bits) { if next(r) >> 32 < chance { e |= u64(1) << i } }
	return e
}

// 2^-depth in units of 2^-16; nothing if the address came back whole.
distortion :: proc(a, b: u16) -> int { return 0 if a == b else 65_536 >> uint(ygg.depth_bin(u64(a), u64(b), 16)) }

aegis :: proc(rep: ^Report) {
	t: ygg.Aegis_Tables
	ygg.aegis_tables(&t)
	for v in t.rm { rep.uep_tables_digest = ygg.fold64(rep.uep_tables_digest, u64(v)) }
	for v in t.bch { rep.uep_tables_digest = ygg.fold64(rep.uep_tables_digest, u64(v)) }
	for x in 0..<65_536 {
		code := ygg.aegis_encode(u16(x))
		back, certain := ygg.aegis_decode(&t, code)
		if int(back) != x || !certain || code >> 43 != 0 || int(ygg.tmr_decode(ygg.tmr_encode(u16(x)))) != x { rep.uep_roundtrip_errs += 1 }
		rep.uep_codes_digest = ygg.fold64(rep.uep_codes_digest, code)
	}
	for e in u64(0)..<65_536 {
		weight := 0
		for i in uint(0)..<16 { weight += int(e >> i) & 1 }
		if weight <= 3 { for m in 0..<32 {
			back, certain := ygg.aegis_decode(&t, ygg.aegis_encode(u16(m)) ~ e)
			rep.rm_repairs += 1
			if int(back) != m || !certain { rep.rm_errs += 1 }
			if weight == 3 {
				rep.burst_exhaustive += 1
				if int(back) & 31 != m { rep.burst_exhaustive_loss += 1 }
			}
		} }
		if weight <= 2 && e >> 15 == 0 { for m in 0..<128 {
			back, certain := ygg.aegis_decode(&t, ygg.aegis_encode(u16(m << 5)) ~ e << 16)
			rep.bch_repairs += 1
			if int(back) != m << 5 || !certain { rep.bch_errs += 1 }
		} }
	}
	for m in u64(0)..<16 { for pick in u64(0)..<256 { // for each of the four bits: which copy is damaged, if any
		e := u64(0)
		for bit in uint(0)..<4 { if copy_no := (pick >> (2 * bit)) & 3; copy_no < 3 { e |= u64(1) << (31 + uint(copy_no) * 4 + bit) } }
		back, certain := ygg.aegis_decode(&t, ygg.aegis_encode(u16(m << 12)) ~ e)
		rep.leaf_repairs += 1
		if u64(back) != m << 12 || !certain { rep.leaf_errs += 1 }
	} }
	r := Rng{SEED + 5}
	rep.uep_trials = 20_000
	for chance, b in BER { for _ in 0..<rep.uep_trials {
		x := u16(next(&r))
		u, _ := ygg.aegis_decode(&t, ygg.aegis_encode(x) ~ noise(&r, 43, chance))
		v := ygg.tmr_decode(ygg.tmr_encode(x) ~ noise(&r, 48, chance))
		rep.uep_distortion[b] += distortion(x, u)
		rep.tmr_distortion[b] += distortion(x, v)
		if (x ~ u) & 31 != 0 { rep.uep_root_loss[b] += 1 }
		if (x ~ v) & 31 != 0 { rep.tmr_root_loss[b] += 1 }
	} }
	// three flips aimed at the root: any three code bits of its block, against all three copies of one root bit
	for _ in 0..<500 {
		x := u16(next(&r))
		e := u64(0)
		for flips := 0; flips < 3; {
			bit := u64(1) << uint(below(&r, 16))
			if e & bit == 0 { flips += 1 }
			e |= bit
		}
		u, _ := ygg.aegis_decode(&t, ygg.aegis_encode(x) ~ e)
		v := ygg.tmr_decode(ygg.tmr_encode(x) ~ ygg.tmr_encode(u16(1) << uint(below(&r, 5))))
		rep.burst_trials += 1
		if (x ~ u) & 31 != 0 { rep.burst_uep_loss += 1 }
		if (x ~ v) & 31 != 0 { rep.burst_tmr_loss += 1 }
	}
}

haar :: proc(rep: ^Report) {
	r := Rng{SEED + 6}
	x, y: [256]i64
	for trial in 0..<200 {
		for &v in x { v = i64(between(&r, -500, 500)) if trial < 100 else i64(next(&r)) } // half of them wrap around
		y = x
		_ = ygg.haar_forward(y[:])
		for v in y { rep.haar_digest = ygg.fold64(rep.haar_digest, u64(v)) }
		_ = ygg.haar_inverse(y[:])
		rep.haar_trials += 1
		if x != y { rep.haar_errs += 1 }
	}
	for k in 0..=8 { // a value per ball of depth k, with neighbours at depth k forced apart
		for &v, a in x { v = i64((a & int(ygg.low_mask(k))) * 3 + 1) }
		_ = ygg.haar_forward(x[:])
		rep.haar_depths += 1
		if ygg.haar_depth(x[:]) != k { rep.haar_depth_errs += 1 }
	}
}

@(private)
slow_summary :: proc(values: ^[256]i32, k: int, p: u64) -> (s: ygg.Summary) {
	s = {0, max(i32), min(i32), 0, 0, max(u32)}
	for v, a in values {
		if slow_depth(u64(a), p, 8) < k { continue }
		s.sum += i64(v)
		s.lo, s.hi = min(s.lo, v), max(s.hi, v)
		s.xor ~= u32(v)
		s.any |= u32(v)
		s.common &= u32(v)
	}
	return s
}

summaries :: proc(rep: ^Report) {
	r := Rng{SEED + 7}
	values: [256]i32
	for &v in values { v = i32(between(&r, -50, 50)) }
	t: ygg.Summary_Tree
	_ = ygg.summary_init(&t, values[:])
	c := ygg.chain_begin()
	check :: proc(rep: ^Report, c: ^ygg.Ygg_Chain, t: ^ygg.Summary_Tree, values: ^[256]i32, k: int, p: u64) -> (errs: int) {
		want := slow_summary(values, k, p)
		h, _ := ygg.summary_handle(t, k, p)
		for a in ygg.Algebra {
			got := ygg.op_summary(c, t, h, a)
			w1, w2: i64
			switch a {
			case .SUM:      w1 = want.sum
			case .MIN:      w1 = i64(want.lo)
			case .MAX:      w1 = i64(want.hi)
			case .XOR:      w1 = i64(want.xor)
			case .OR:       w1 = i64(want.any)
			case .AND:      w1 = i64(want.common)
			case .INTERVAL: w1, w2 = i64(want.lo), i64(want.hi)
			}
			bad := got.status != .CERTIFIED_EXACT || i64(got.result_u64) != w1 || i64(got.aux_u64) != w2
			rep.summary_digest = ygg.fold64(ygg.fold64(rep.summary_digest, got.result_u64), got.aux_u64)
			if bad { errs += 1 }
			if a == .INTERVAL {
				rep.interval_checks += 1
				if bad { rep.interval_errs += 1 }
			}
		}
		return errs
	}
	for _ in 0..<2_000 {
		a := u8(below(&r, 256))
		values[a] = i32(between(&r, -50, 50))
		_ = ygg.op_edit(&c, &t, a, values[a])
		k := below(&r, 9)
		p := next(&r) & ygg.low_mask(k)
		before := rep.interval_errs
		rep.summary_errs += check(rep, &c, &t, &values, k, p) - (rep.interval_errs - before)
		rep.summary_checks += 6
	}
	for _ in 0..<200 {
		k := 1 + below(&r, 8)
		p, q := next(&r) & ygg.low_mask(k), next(&r) & ygg.low_mask(k)
		if p == q { q ~= 1 }
		old, _ := ygg.summary_handle(&t, below(&r, 9), 0)
		got := ygg.op_graft(&c, &t, k, p, q)
		moved := values
		for v, a in values { moved[ygg.ball_swap(u64(a), k, p, q)] = v }
		values = moved
		rep.graft_trials += 1
		bad := got.status != .CERTIFIED_EXACT || got.state_epoch != u64(1 + rep.graft_trials) || t.epoch != got.state_epoch
		for d in 0..=8 { for x in u64(0)..<1 << uint(d) { // every ball
			h, _ := ygg.summary_handle(&t, d, x)
			bad ||= t.nodes[h.node] != slow_summary(&values, d, x)
		} }
		if bad { rep.graft_errs += 1 }
		rep.stale_offered += 1
		if ygg.op_summary(&c, &t, old, .SUM).status != .STALE_EPOCH_REJECTED { rep.stale_admitted += 1 }
	}
}

dense_radial :: proc(f, kappa, g: []i64, m: int) {
	for &v, x in g {
		s: i64
		for y, at in f { s += kappa[ygg.depth_bin(u64(x), u64(at), m)] * y }
		v = s
	}
}

chorus :: proc(rep: ^Report) {
	r := Rng{SEED + 8}
	f, want: [1024]i64
	space: [2048]i64
	kappa: [11]i64
	for m, i in ([3]int{6, 8, 10}) {
		n := 1 << uint(m)
		for &v in f[:n] { v = i64(between(&r, -50, 50)) }
		for &v in kappa[:m + 1] { v = i64(between(&r, -10, 20)) }
		dense_radial(f[:n], kappa[:m + 1], want[:n], m)
		g, ops, ok := ygg.chorus(f[:n], kappa[:m + 1], space[:])
		rep.chorus_ops[i], rep.dense_ops[i] = ops, 2 * n * n
		for v, x in want[:n] {
			if !ok || g[x] != v { rep.chorus_errs[i] += 1 }
			rep.chorus_digest = ygg.fold64(rep.chorus_digest, u64(v))
		}
	}
	// x * y is not radial. Applied to all ones it gives eight different sums; a radial kernel gives one.
	product, radial: [64]i64
	for &v, i in product { v = i64((i >> 3) * (i & 7)) }
	for &v, i in radial { v = kappa[ygg.depth_bin(u64(i >> 3), u64(i & 7), 3)] }
	found: [4]i64
	if is, _, ok := ygg.radial_check(radial[:], 8, found[:]); ok && is && slice.equal(found[:], kappa[:4]) { rep.radial_accepted = 1 }
	if is, at, ok := ygg.radial_check(product[:], 8, found[:]); ok && !is {
		same := ygg.depth_bin(u64(at.x), u64(at.y), 3) == ygg.depth_bin(u64(at.x2), u64(at.y2), 3)
		if same && product[at.x * 8 + at.y] != product[at.x2 * 8 + at.y2] { rep.nonradial_refused = 1 }
	}
	sums: [8]i64
	for v, i in product { sums[i >> 3] += v }
	slice.sort(sums[:])
	for v, i in sums { if i == 0 || v != sums[i - 1] { rep.nonradial_values += 1 } }
}
