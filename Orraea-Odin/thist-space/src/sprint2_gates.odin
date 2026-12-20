package thist_space

import "core:math"
import "core:mem"
import "core:os"
import ph "../../pharos-substrate/src"

// Sprint 2 gate chamber: M3 (upgraded sidecar), M4 (warped Pathfinder), M5 (distinction).
// Seeds, sizes and thresholds are fixed here before any run; no gate is tuned to pass.

M4_SEED :: u64(20261217)
M5_SEED :: u64(20261217)
CHIASMA_SEED :: u64(20261215)

// ================================================================ M3 sidecar (THSP02)

M3_TOPK :: 10

M3v2_Sidecar :: struct {
	rne_named:            int,
	rne_named_ok:         int,
	rne_exhaustive:       int, // finite halves round-tripped plus midpoint / neighbour probes
	rne_exhaustive_ok:    int,
	overflow_refused:     int,
	overflow_cases:       int,
	witness_direct:       u16,
	witness_legacy:       u16,
	items:                int,
	payload_bytes:        int,
	file_bytes:           int,
	digest:               [32]u8,
	queries:              int,
	enclosure_evals:      int,
	enclosure_violations: int,
	top1_flips:           int,
	topk_mismatches:      int,
	shortlist_mean:       f64,
	shortlist_max:        int,
	skip_mean:            f64,
	skip_min:             f64,
	roundtrip_ok:         bool,
	corruptions:          int,
	corruptions_closed:   int,
	thsp01_refused:       bool,
	disk_corruption_closed: bool,
	warm_calls:           int,
	warm_searches:        int,
	warm_allocations:     i64,
	pass:                 bool,
}

@(private = "file")
exact_topk :: proc "contextless" (q: ^Sidecar_Query, items: []Vec, k: int, ids: ^[MAX_TOPK]i32, qs: ^[MAX_TOPK]f64) {
	n := 0
	for i in 0 ..< len(items) {
		v := sidecar_reference_q(q, &items[i])
		id := i32(i)
		if n == k && !(v < qs[k - 1] || (v == qs[k - 1] && id < ids[k - 1])) do continue
		p := n < k ? n : k - 1
		for p > 0 && (qs[p - 1] > v || (qs[p - 1] == v && ids[p - 1] > id)) {
			qs[p] = qs[p - 1]
			ids[p] = ids[p - 1]
			p -= 1
		}
		qs[p] = v
		ids[p] = id
		if n < k do n += 1
	}
}

m3_sidecar_v2 :: proc(res: ^M3v2_Sidecar, rng: ^Rng, out_dir: string) {
	// ---- RNE: named cases
	Named :: struct {
		x:    f64,
		want: u16,
	}
	P := pow2_f64
	tiny_above := transmute(f64)(transmute(u64)P(-25) + 1)
	named := [?]Named{
		{1.0, 0x3c00}, {-2.0, 0xc000}, {0.0, 0x0000}, {-0.0, 0x8000}, {65504.0, 0x7bff}, {-65504.0, 0xfbff},
		{P(-24), 0x0001}, {P(-25), 0x0000}, {1.5 * P(-24), 0x0002}, {tiny_above, 0x0001},
		{P(-14) - P(-24), 0x03ff}, {P(-14) - P(-25), 0x0400}, {P(-14), 0x0400}, {1 + P(-11), 0x3c00}, {1 + 1.5 * P(-10), 0x3c02},
		{5.0e-324, 0x0000}, {-5.0e-324, 0x8000}, {0.1, 0x2e66}, {1 + P(-11) + P(-40), 0x3c01},
	}
	for c in named {
		h, e := f64_to_f16_rne(c.x)
		res.rne_named += 1
		if e == .None && h == c.want do res.rne_named_ok += 1
	}
	over := [?]f64{transmute(f64)(transmute(u64)f64(65504.0) + 1), 65520.0, 1.0e10, -65504.0000001, math.inf_f64(1), math.inf_f64(-1), math.nan_f64()}
	for x in over {
		res.overflow_cases += 1
		if _, e := f64_to_f16_rne(x); e == .Non_Finite do res.overflow_refused += 1
	}
	wx := 1 + P(-11) + P(-40)
	res.witness_direct, _ = f64_to_f16_rne(wx)
	res.witness_legacy = transmute(u16)f16(f32(wx))
	// ---- RNE: exhaustive over every finite positive half and its negative
	for h := u16(0); h <= 0x7bff; h += 1 {
		x := f16_bits_to_f64(h)
		a, ea := f64_to_f16_rne(x)
		b, eb := f64_to_f16_rne(-x)
		res.rne_exhaustive += 2
		if ea == .None && a == h do res.rne_exhaustive_ok += 1
		if eb == .None && b == (h | 0x8000) do res.rne_exhaustive_ok += 1
		if h < 0x7bff {
			nx := f16_bits_to_f64(h + 1)
			mid := (x + nx) * 0.5
			even := (h & 1) == 0 ? h : h + 1
			below := transmute(f64)(transmute(u64)mid - 1)
			above := transmute(f64)(transmute(u64)mid + 1)
			m, em := f64_to_f16_rne(mid)
			lb, el := f64_to_f16_rne(below)
			ub, eu := f64_to_f16_rne(above)
			res.rne_exhaustive += 3
			if em == .None && m == even do res.rne_exhaustive_ok += 1
			if el == .None && lb == h do res.rne_exhaustive_ok += 1
			if eu == .None && ub == h + 1 do res.rne_exhaustive_ok += 1
		}
	}

	// ---- items and queries: the Sprint 1 generator and stream (so the 128 queries are the same)
	ITEMS :: 5040
	QUERIES :: 128
	items := make([]Vec, ITEMS)
	defer delete(items)
	rows := make([]Sidecar_Row16, ITEMS)
	defer delete(rows)
	rows9 := make([]Lorentz_Sidecar_F16, ITEMS)
	defer delete(rows9)
	encode_ok := true
	for i in 0 ..< ITEMS {
		items[i] = cone_point(rng_range(rng, 0.5, 3.0), rand_unit(rng, 8), 8)
		r, e := sidecar16_encode(&items[i])
		if e != .None do encode_ok = false
		rows[i] = r
		rows9[i] = sidecar_encode(&items[i])
	}
	res.items = ITEMS
	queries := make([]Vec, QUERIES)
	defer delete(queries)
	scratch := make([]f64, ITEMS)
	defer delete(scratch)
	res.skip_min = math.inf_f64(1)
	sum_short := 0
	for qi in 0 ..< QUERIES {
		queries[qi] = cone_point(rng_range(rng, 0.5, 3.0), rand_unit(rng, 8), 8)
		sq := sidecar_query_from(&queries[qi])
		cert := sidecar_search_certified_topk(&sq, rows, items, M3_TOPK, scratch, true)
		ids: [MAX_TOPK]i32
		qs: [MAX_TOPK]f64
		exact_topk(&sq, items, M3_TOPK, &ids, &qs)
		res.queries += 1
		res.enclosure_evals += ITEMS
		res.enclosure_violations += cert.violations
		if cert.ids[0] != ids[0] do res.top1_flips += 1
		for j in 0 ..< M3_TOPK do if cert.ids[j] != ids[j] || cert.q[j] != qs[j] {
			res.topk_mismatches += 1
			break
		}
		sum_short += cert.rerank_count
		res.shortlist_max = max(res.shortlist_max, cert.rerank_count)
		res.skip_min = min(res.skip_min, 1 - f64(cert.rerank_count) / f64(ITEMS))
	}
	res.shortlist_mean = f64(sum_short) / f64(QUERIES)
	res.skip_mean = 1 - res.shortlist_mean / f64(ITEMS)

	// ---- THSP02 pack, disk roundtrip, corruption
	stamp := Three_Cursor_Stamp{1, 2, 3, ph.blake3_hash(transmute([]u8)string("thist-space-a002")), 2}
	image, pe := sidecar16_pack(rows, 1.0, stamp)
	defer delete(image)
	if pe != .None do return
	res.payload_bytes = len(image) - THSP_PREFIX_BYTES
	res.file_bytes = len(image)
	for i in 0 ..< 32 do res.digest[i] = image[THSP_DIGEST_OFF + i]
	path := join_path(out_dir, "THSP02-SPRINT2.thsp")
	defer delete(path)
	if sidecar_write(path, image) == .None {
		view: Sidecar16_View
		if sidecar16_open_verified(path, &view) == .None {
			same := len(view.rows) == ITEMS && view.stamp == stamp && view.k == 1.0
			if same do same = mem.compare(mem.slice_to_bytes(view.rows), mem.slice_to_bytes(rows)) == 0
			res.roundtrip_ok = same
			sidecar16_close(&view)
		}
	}
	// a THSP01 image (schema 1, [9]f16 rows) must be refused by the THSP02 reader
	{
		old, oe := sidecar_pack(rows9, 1.0, stamp)
		defer delete(old)
		tv: Sidecar16_View
		res.thsp01_refused = oe == .None && sidecar16_validate_bytes(old, &tv) != .None
	}
	buf := make([]u8, len(image) + 1)
	defer delete(buf)
	try16 :: proc(img: []u8, out: ^M3v2_Sidecar) {
		out.corruptions += 1
		tv: Sidecar16_View
		if sidecar16_validate_bytes(img, &tv) != .None do out.corruptions_closed += 1
	}
	for bit in 0 ..< THSP_PREFIX_BYTES * 8 {
		copy(buf, image)
		buf[bit / 8] ~= u8(1) << uint(bit % 8)
		try16(buf[:len(image)], res)
	}
	for _ in 0 ..< 512 {
		copy(buf, image)
		bit := THSP_PREFIX_BYTES * 8 + rng_below(rng, (len(image) - THSP_PREFIX_BYTES) * 8)
		buf[bit / 8] ~= u8(1) << uint(bit % 8)
		try16(buf[:len(image)], res)
	}
	cuts := [5]int{len(image) - 1, len(image) - SIDECAR16_ROW_BYTES, THSP_PREFIX_BYTES, THSP_PREFIX_BYTES - 1, 0}
	for c in cuts {
		copy(buf, image)
		try16(buf[:c], res)
	}
	copy(buf, image)
	buf[len(image)] = 0
	try16(buf[:len(image) + 1], res)
	copy(buf, image)
	buf[THSP_PREFIX_BYTES + 777] ~= 0x10
	bad_path := join_path(out_dir, "THSP02-CORRUPT-PROBE.thsp")
	defer delete(bad_path)
	if sidecar_write(bad_path, buf[:len(image)]) == .None {
		view: Sidecar16_View
		e := sidecar16_open_verified(bad_path, &view)
		res.disk_corruption_closed = e == .Digest_Mismatch && view.rows == nil
		if e == .None do sidecar16_close(&view)
		_ = os.remove(bad_path)
	}

	// ---- warm: 1,000 frame_distance + ganea_contains + sidecar_interval_dot, 16 certified searches
	f: Forest
	_ = forest_init(&f, 4, 1.0, 64)
	defer forest_destroy(&f)
	_, _ = forest_add_root(&f)
	for i in 1 ..< 64 {
		_, _ = forest_add_child(&f, i32(rng_below(rng, i)), rng_range(rng, 0.2, 1.2), rand_unit(rng, 4), rand_rot(rng, 4))
	}
	cq := Cone_Query{.Is_A, 0.1, .Strict, 0}
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	sink := 0.0
	{
		context.allocator = mem.tracking_allocator(&track)
		before := track.total_allocation_count
		for i in 0 ..< 1000 {
			dd, _, _ := frame_distance(&f, i32(i % 64), i32((i * 7 + 3) % 64))
			ok, _ := ganea_contains(cq, &items[i], &items[(i * 13 + 1) % ITEMS], 8)
			sq := sidecar_query_from(&queries[i % QUERIES])
			qh, lo, hi := sidecar_interval_dot(&sq, &rows[i])
			sink += dd + qh + lo + hi + (ok ? 1 : 0)
		}
		for i in 0 ..< 16 {
			sq := sidecar_query_from(&queries[i])
			c := sidecar_search_certified_topk(&sq, rows, items, M3_TOPK, scratch, false)
			sink += c.q[0]
		}
		res.warm_allocations = track.total_allocation_count - before
	}
	res.warm_calls = 1000
	res.warm_searches = 16
	if !is_finite_f64(sink) do res.warm_allocations += 1_000_000
	res.pass =
		encode_ok &&
		res.rne_named_ok == res.rne_named &&
		res.rne_exhaustive_ok == res.rne_exhaustive &&
		res.overflow_refused == res.overflow_cases &&
		res.witness_direct == 0x3c01 &&
		res.payload_bytes == 80640 &&
		res.enclosure_evals == 645120 &&
		res.enclosure_violations == 0 &&
		res.top1_flips == 0 &&
		res.topk_mismatches == 0 &&
		res.roundtrip_ok &&
		res.thsp01_refused &&
		res.corruptions_closed == res.corruptions &&
		res.disk_corruption_closed &&
		res.warm_allocations == 0
}

// ================================================================ M4 warped Pathfinder

M4_Result :: struct {
	// 4.1
	c1_trials:              int,
	c1_max_rel_value_jump:  f64,
	c1_max_slope_jump:      f64,
	dominance_trials:       int,
	dominance_violations:   int,
	tri_tree:               int,
	tri_tree_violations:    int,
	tri_hub:                int,
	tri_hub_violations:     int,
	tri_max_excess:         f64,
	// 4.2
	chain_pairs:            int,
	chain_max_abs_diff:     f64,
	chain_nodes:            int,
	// 4.3
	clairaut_pairs:         int,
	clairaut_levels:        int,
	clairaut_order_violations: int, // L_N > U_N, L not nondecreasing, U not nonincreasing, gap not shrinking
	clairaut_kernel_violations: int, // L_N > kernel upper route
	clairaut_gap_first_max: f64,
	clairaut_gap_final_max: f64,
	clairaut_gap_final_mean: f64,
	// 4.4
	pareto_linear_weights:  int,
	pareto_linear_t_wins:   int,
	pareto_t_085:           f64,
	pareto_d1_085:          f64,
	pareto_d1_060:          f64,
	pareto_t_060:           f64,
	pareto_tan_phi_c_085:   f64,
	pareto_ok:              bool,
	// 4.5
	anchors_ok:             bool,
	absent_status:          Lookup_Status,
	absent_semantic_status: Lookup_Status,
	entity_absent_status:   Lookup_Status,
	entity_cross_status:    Lookup_Status,
	entity_dag_ok:          bool,
	// 4.6
	moves:                  int,
	trap_moves:             int,
	certified:              int,
	route_switch:           int,
	margin_uncertified:     int,
	false_certificates:     int,
	dwell_shared_moves:     int,
	dwell_shared_max_slack: f64,
	naive_violations:       int, // increment > naive 2 delta_d (must be 0)
	sharper_than_naive:     int,
	naive_would_fail:       int, // certified by us, not by the naive margin
	gauge_preserved:        bool,
	cut_invalidates:        bool,
	// 4.7
	group_queries_tree:     int,
	group_exact_tree:       int,
	group_false_excl_tree:  int,
	group_skip_tree:        f64,
	group_queries_hub:      int,
	group_exact_hub:        int,
	group_false_excl_hub:   int,
	group_skip_hub:         f64,
	warm_calls:             int,
	warm_allocations:       i64,
	pass:                   bool,
	acct:                   Gate_Accounting,
}

M4_TREE_N :: 121
M4_HUB_N :: 96
M4_WELLS :: 6
M4_SEM :: 4

@(private = "file")
sem_of :: #force_inline proc "contextless" (s: []Dir, i: i32) -> []f64 {
	return s[i][:M4_SEM]
}

@(private = "file")
build_tree :: proc(f: ^Forest, rng: ^Rng) {
	_ = forest_init(f, 2, 1.0, M4_TREE_N)
	_, _ = forest_add_root(f)
	for i in 1 ..< M4_TREE_N {
		p := i32((i - 1) / 3)
		ell := 0.25 * f64(1 + rng_below(rng, 4)) // dyadic edge lengths: tree sums are exact
		_, _ = forest_add_child(f, p, ell, rand_unit(rng, 2), rot_identity())
	}
}

@(private = "file")
build_hub :: proc(f: ^Forest, rng: ^Rng) {
	_ = forest_init(f, 4, 1.0, M4_HUB_N)
	_, _ = forest_add_root(f)
	for i in 1 ..< M4_HUB_N {
		_, _ = forest_add_child(f, i32(rng_below(rng, i)), rng_range(rng, 0.2, 1.2), rand_unit(rng, 4), rand_rot(rng, 4))
	}
}

TREE_RATES :: [5]f64{0.35, 0.5, 0.65, 0.8, 0.95}

// Layered (piecewise-constant) warp on [0, H] with a floor at h = 0, w(h) = 1 + beta tanh^2(k h).
// Candidates: the deepest band j touched; bands above it are crossed (merged thickness T_i), the
// remaining angle is spent at rate w_j. Lagrange parameter c (the Clairaut constant): the dual
// sum T_i sqrt(w_i^2 - c^2)/w_i + c theta is a lower bound for every c <= min w; the primal path
// at c (crossing angles plus dwell) is an upper bound.
@(private = "file")
clairaut_w :: #force_inline proc "contextless" (h, beta, kk: f64) -> f64 {
	t := math.tanh(kk * h)
	return 1 + beta * t * t
}

@(private = "file")
layered_candidate :: proc "contextless" (T, w: []f64, wd, theta: f64) -> (dual, primal: f64) {
	cmax := wd
	any := false
	for i in 0 ..< len(T) do if T[i] > 0 {
		any = true
		cmax = min(cmax, w[i])
	}
	if !any do return wd * theta, wd * theta
	thc :: proc "contextless" (T, w: []f64, c: f64) -> f64 {
		s := 0.0
		for i in 0 ..< len(T) do if T[i] > 0 {
			r := w[i] * w[i] - c * c
			if r <= 0 do return math.inf_f64(1)
			s += T[i] * c / (w[i] * math.sqrt(r))
		}
		return s
	}
	c: f64
	if thc(T, w, cmax) <= theta {
		c = cmax
	} else {
		lo, hi := 0.0, cmax
		for _ in 0 ..< 100 {
			mid := 0.5 * (lo + hi)
			if mid <= lo || mid >= hi do break
			if thc(T, w, mid) < theta do lo = mid
			else do hi = mid
		}
		c = lo
	}
	dual = c * theta
	primal = 0
	tc := 0.0
	for i in 0 ..< len(T) do if T[i] > 0 {
		r := math.sqrt(max(0.0, w[i] * w[i] - c * c))
		dual += T[i] * r / w[i]
		if r > 0 {
			primal += T[i] * w[i] / r
			tc += T[i] * c / (w[i] * r)
		} else {
			primal = math.inf_f64(1)
		}
	}
	primal += wd * max(0.0, theta - tc)
	return dual, primal
}

@(private = "file")
layered_bounds :: proc "contextless" (a, b, theta, beta, kk: f64, N: int) -> (L, U: f64) {
	MAXN :: 128
	H := max(a, b)
	lo_end := min(a, b)
	dh := H / f64(N)
	wl, wu: [MAXN]f64
	for i in 0 ..< N {
		wl[i] = clairaut_w(f64(i) * dh, beta, kk)
		wu[i] = clairaut_w(f64(i + 1) * dh, beta, kk)
	}
	ov :: #force_inline proc "contextless" (i: int, dh, lo, hi: f64) -> f64 {
		return max(0.0, min(hi, f64(i + 1) * dh) - max(lo, f64(i) * dh))
	}
	L = math.inf_f64(1)
	U = math.inf_f64(1)
	jb := min(N - 1, int(lo_end / dh))
	for j in 0 ..= jb {
		T: [MAXN]f64
		top := j == jb ? lo_end : f64(j + 1) * dh
		// the dwell band itself is crossed only above the turning height (j == jb case)
		for i in j ..< N do T[i] = ov(i, dh, top, a) + ov(i, dh, top, b)
		dl, _ := layered_candidate(T[:N], wl[:N], wl[j], theta)
		_, pu := layered_candidate(T[:N], wu[:N], wu[j], theta)
		L = min(L, dl)
		U = min(U, pu)
	}
	return L, U
}

m4_run_body :: proc(res: ^M4_Result) {
	rng := Rng{M4_SEED}
	// ---------------- bases
	tree: Forest
	build_tree(&tree, &rng)
	defer forest_destroy(&tree)
	hub: Forest
	build_hub(&hub, &rng)
	defer forest_destroy(&hub)
	tsem := make([]Dir, M4_TREE_N)
	defer delete(tsem)
	hsem := make([]Dir, M4_HUB_N)
	defer delete(hsem)
	for i in 0 ..< M4_TREE_N do tsem[i] = rand_unit(&rng, M4_SEM)
	for i in 0 ..< M4_HUB_N do hsem[i] = rand_unit(&rng, M4_SEM)
	rates := TREE_RATES
	ptree: Pathfinder
	_ = pf_init_tree(&ptree, &tree, 1.0, rates[:])
	hw := [M4_WELLS]i32{0, 7, 19, 33, 58, 81}
	hr := [M4_WELLS]f64{0.30, 0.45, 0.55, 0.65, 0.75, 0.90}
	phub: Pathfinder
	_ = pf_init_hub(&phub, &hub, 1.0, hw[:], hr[:])

	// ---------------- 4.1 C^1 continuity, single-well dominance, triangle
	for _ in 0 ..< 500 {
		W := rng_range(&rng, 0.5, 2)
		m := W * rng_range(&rng, 0.05, 0.95)
		th := rng_range(&rng, 0.01, 3)
		b := well_slope(W, m)
		ls := W * W * b * th / m
		vd := math.hypot(ls, W * th)
		vw := m * th + b * ls
		sd := ls / math.hypot(ls, W * th)
		res.c1_trials += 1
		res.c1_max_rel_value_jump = max(res.c1_max_rel_value_jump, abs(vd - vw) / vd)
		res.c1_max_slope_jump = max(res.c1_max_slope_jump, abs(sd - b))
	}
	for _ in 0 ..< 500 {
		q := i32(rng_below(&rng, M4_HUB_N))
		x := i32(rng_below(&rng, M4_HUB_N))
		j1 := rng_below(&rng, M4_WELLS)
		j2 := (j1 + 1 + rng_below(&rng, M4_WELLS - 1)) % M4_WELLS
		single := pathfinder_distance(&phub, q, sem_of(hsem, q), x, sem_of(hsem, x)).D
		th, _, _ := pf_angle(sem_of(hsem, q), sem_of(hsem, x))
		d1, _, _ := frame_distance(&hub, q, hw[j1])
		d2, _, _ := frame_distance(&hub, hw[j1], hw[j2])
		d3, _, _ := frame_distance(&hub, hw[j2], x)
		res.dominance_trials += 1
		for s in 0 ..= 32 {
			sg := f64(s) / 32
			two, _ := well_geodesic(d1 + d2 + d3, 1.0, sg * hr[j1] + (1 - sg) * hr[j2], th)
			if single > two * (1 + 1.0e-12) {
				res.dominance_violations += 1
				break
			}
		}
	}
	tri :: proc(pf: ^Pathfinder, sem: []Dir, n: int, rng: ^Rng, trials: int, viol: ^int, mx: ^f64) {
		for _ in 0 ..< trials {
			a := i32(rng_below(rng, n))
			b := i32(rng_below(rng, n))
			c := i32(rng_below(rng, n))
			dac := pathfinder_distance(pf, a, sem_of(sem, a), c, sem_of(sem, c)).D
			dab := pathfinder_distance(pf, a, sem_of(sem, a), b, sem_of(sem, b)).D
			dbc := pathfinder_distance(pf, b, sem_of(sem, b), c, sem_of(sem, c)).D
			ex := dac - dab - dbc
			mx^ = max(mx^, ex)
			if ex > 1.0e-12 * (1 + dab + dbc) do viol^ += 1
		}
	}
	res.tri_max_excess = math.inf_f64(-1)
	tri(&ptree, tsem, M4_TREE_N, &rng, 2000, &res.tri_tree_violations, &res.tri_max_excess)
	res.tri_tree = 2000
	tri(&phub, hsem, M4_HUB_N, &rng, 2000, &res.tri_hub_violations, &res.tri_max_excess)
	res.tri_hub = 2000

	// ---------------- 4.2 ancestor chain == exhaustive all-node search (121-node tree)
	res.chain_nodes = tree.count
	for q in 0 ..< M4_TREE_N {
		for x in 0 ..< M4_TREE_N {
			a := pathfinder_distance(&ptree, i32(q), sem_of(tsem, i32(q)), i32(x), sem_of(tsem, i32(x))).D
			e := pathfinder_distance_all_wells(&ptree, i32(q), sem_of(tsem, i32(q)), i32(x), sem_of(tsem, i32(x)))
			res.chain_pairs += 1
			res.chain_max_abs_diff = max(res.chain_max_abs_diff, abs(a - e))
		}
	}

	// ---------------- 4.3 Clairaut sandwich, w(h) = 1 + beta tanh^2(k h)
	LEVELS :: 8 // N = 1, 2, ..., 128
	gsum := 0.0
	for _ in 0 ..< 32 {
		a := rng_range(&rng, 0.1, 3)
		b := rng_range(&rng, 0.1, 3)
		th := rng_range(&rng, 0.05, math.PI)
		beta := rng_range(&rng, 0.5, 3)
		kk := rng_range(&rng, 0.5, 2)
		W := 1 + beta
		direct := math.hypot(abs(a - b), W * th)
		dwell, _ := well_geodesic(a + b, W, 1.0, th)
		kern := min(direct, dwell)
		pL, pU, pg := math.inf_f64(-1), math.inf_f64(1), math.inf_f64(1)
		for lv in 0 ..< LEVELS {
			N := 1 << uint(lv)
			L, U := layered_bounds(a, b, th, beta, kk, N)
			g := U - L
			tol := 1.0e-12 * (1 + U)
			if L > U + tol do res.clairaut_order_violations += 1
			if L < pL - tol do res.clairaut_order_violations += 1
			if U > pU + tol do res.clairaut_order_violations += 1
			if g > pg + tol do res.clairaut_order_violations += 1
			if L > kern + tol do res.clairaut_kernel_violations += 1
			if lv == 0 do res.clairaut_gap_first_max = max(res.clairaut_gap_first_max, g)
			if lv == LEVELS - 1 {
				res.clairaut_gap_final_max = max(res.clairaut_gap_final_max, g)
				gsum += g
			}
			pL, pU, pg = L, U, g
		}
		res.clairaut_pairs += 1
	}
	res.clairaut_levels = LEVELS
	res.clairaut_gap_final_mean = gsum / 32

	// ---------------- 4.4 Pareto-interior target: t = (0.5, 0.5), d1 = (0.1, 0.8), d2 = (0.8, 0.1)
	{
		for i in 0 ..= 1000 {
			al := f64(i) / 1000
			st := al * 0.5 + (1 - al) * 0.5
			s1 := al * 0.1 + (1 - al) * 0.8
			s2 := al * 0.8 + (1 - al) * 0.1
			res.pareto_linear_weights += 1
			if st < s1 && st < s2 do res.pareto_linear_t_wins += 1
		}
		F :: proc "contextless" (l, th, m: f64) -> f64 {
			v, _ := well_geodesic(l, 1.0, m, th)
			return min(v, math.hypot(l, th))
		}
		res.pareto_t_085 = F(0.5, 0.5, 0.85)
		res.pareto_d1_085 = F(0.1, 0.8, 0.85)
		d2_085 := F(0.8, 0.1, 0.85)
		res.pareto_d1_060 = F(0.1, 0.8, 0.60)
		res.pareto_t_060 = F(0.5, 0.5, 0.60)
		d2_060 := F(0.8, 0.1, 0.60)
		b := well_slope(1.0, 0.85)
		res.pareto_tan_phi_c_085 = 0.85 / b
		// the branch switches exactly at theta / l = tan phi_c
		l0 := 0.37
		_, bl := well_geodesic(l0, 1.0, 0.85, l0 * res.pareto_tan_phi_c_085 * (1 - 1.0e-9))
		_, bh := well_geodesic(l0, 1.0, 0.85, l0 * res.pareto_tan_phi_c_085 * (1 + 1.0e-9))
		r4 :: proc "contextless" (x: f64) -> f64 {
			return math.round(x * 10000) / 10000
		}
		res.pareto_ok =
			res.pareto_linear_t_wins == 0 &&
			r4(res.pareto_t_085) == 0.7071 && r4(res.pareto_d1_085) == 0.7327 &&
			res.pareto_t_085 < res.pareto_d1_085 && res.pareto_t_085 < d2_085 &&
			r4(res.pareto_d1_060) == 0.56 && r4(res.pareto_t_060) == 0.70 &&
			res.pareto_d1_060 < res.pareto_t_060 && res.pareto_d1_060 < d2_060 &&
			bl == .Direct && bh == .Dwell
	}

	// ---------------- 4.5 two anchors, Absent and Cross_Frame propagation
	{
		ok := true
		for _ in 0 ..< 200 {
			a1 := i32(rng_below(&rng, M4_HUB_N))
			a2 := i32(rng_below(&rng, M4_HUB_N))
			x := i32(rng_below(&rng, M4_HUB_N))
			anchors := [2]i32{a1, a2}
			r := pathfinder_distance_multi(&phub, anchors[:], sem_of(hsem, a1), x, sem_of(hsem, x))
			r1 := pathfinder_distance(&phub, a1, sem_of(hsem, a1), x, sem_of(hsem, x))
			r2 := pathfinder_distance(&phub, a2, sem_of(hsem, a1), x, sem_of(hsem, x))
			if r.status != .Present || r.D != min(r1.D, r2.D) do ok = false
		}
		res.anchors_ok = ok
		bad := [2]i32{3, -1}
		res.absent_status = pathfinder_distance_multi(&phub, bad[:], sem_of(hsem, 3), 5, sem_of(hsem, 5)).status
		res.absent_semantic_status = pathfinder_distance(&phub, 3, sem_of(hsem, 3), 5, nil).status
		other: Forest
		build_hub(&other, &rng)
		defer forest_destroy(&other)
		hm: Hierarchy_Map
		hierarchy_map_init(&hm)
		defer hierarchy_map_destroy(&hm)
		fa, _ := hm_register_frame(&hm, 1, &hub)
		fb, _ := hm_register_frame(&hm, 1, &other)
		_ = hm_add_occurrence(&hm, 100, 1, 1, fa, 4)
		_ = hm_add_occurrence(&hm, 101, 1, 1, fa, 9)
		_ = hm_add_occurrence(&hm, 101, 1, 1, fa, 40) // DAG entity: two anchors in this frame
		_ = hm_add_occurrence(&hm, 102, 1, 1, fb, 2) // only in the other frame
		s4 := sem_of(hsem, 4)
		s9 := sem_of(hsem, 9)
		res.entity_absent_status = pathfinder_distance_entities(&phub, &hm, fa, 100, s4, 999, s9, 1, 1).status
		res.entity_cross_status = pathfinder_distance_entities(&phub, &hm, fa, 100, s4, 102, s9, 1, 1).status
		dag := pathfinder_distance_entities(&phub, &hm, fa, 100, s4, 101, s9, 1, 1)
		e1 := pathfinder_distance(&phub, 4, s4, 9, s9)
		e2 := pathfinder_distance(&phub, 4, s4, 40, s9)
		res.entity_dag_ok = dag.status == .Present && dag.D == min(e1.D, e2.D)
	}

	// ---------------- 4.6 joint moves and transport certificates (hub base)
	{
		usem :: proc(rng: ^Rng, base: []f64, eps: f64) -> (u: Dir) {
			r := rand_unit(rng, M4_SEM)
			s := 0.0
			for i in 0 ..< M4_SEM {
				u[i] = base[i] + eps * r[i]
				s += u[i] * u[i]
			}
			s = math.sqrt(s)
			for i in 0 ..< M4_SEM do u[i] /= s
			return u
		}
		for t in 0 ..< 1000 {
			trap := t % 4 == 3
			dwell_kind := t % 4 == 1
			q := i32(rng_below(&rng, M4_HUB_N))
			uq := rand_unit(&rng, M4_SEM)
			w := i32(rng_below(&rng, M4_HUB_N))
			x := i32(rng_below(&rng, M4_HUB_N))
			for x == w do x = i32(rng_below(&rng, M4_HUB_N))
			uw := hsem[w]
			ux := hsem[x]
			if dwell_kind {
				// semantic vectors far from the query, structural positions near a cheap well
				for i in 0 ..< M4_SEM {
					uw[i] = -uq[i]
					ux[i] = -uq[i]
				}
				uw = usem(&rng, uw[:M4_SEM], 0.05)
				ux = usem(&rng, ux[:M4_SEM], 0.3)
			}
			// q' : a neighbour (normal) or a well / random node (trap); semantic step
			q2 := q
			if trap {
				q2 = rng_below(&rng, 2) == 0 ? hw[rng_below(&rng, M4_WELLS)] : i32(rng_below(&rng, M4_HUB_N))
			} else if hub.parent[q] >= 0 && rng_below(&rng, 3) != 0 {
				q2 = hub.parent[q]
			}
			uq2 := usem(&rng, uq[:M4_SEM], trap ? 1.5 : (dwell_kind ? 0.01 : 0.05))
			rw := pathfinder_distance(&phub, q, uq[:M4_SEM], w, uw[:M4_SEM])
			rx := pathfinder_distance(&phub, q, uq[:M4_SEM], x, ux[:M4_SEM])
			if rx.D < rw.D {
				w, x = x, w
				uw, ux = ux, uw
				rw, rx = rx, rw
			}
			cw := pathfinder_candidate(&phub, q, uq[:M4_SEM], w, uw[:M4_SEM])
			cx := pathfinder_candidate(&phub, q, uq[:M4_SEM], x, ux[:M4_SEM])
			mv: PF_Move
			mv.stamp = hub.stamp
			dqq, eqq, _ := frame_distance(&hub, q, q2)
			mv.delta_d = dqq + eqq.distance_error_bound + 2 * U64_ROUNDOFF * dqq
			th, et, _ := pf_angle(uq[:M4_SEM], uq2[:M4_SEM])
			mv.delta_t = th + et
			if q2 == q {
				// no structural step: d(q, q') = 0 and every well shift is exactly zero
				mv.delta_d = 0
			}
			for j in 0 ..< M4_WELLS {
				if q2 == q do continue // h_lo = h_hi = 0
				a, ea, _ := frame_distance(&hub, q, hw[j])
				b, eb, _ := frame_distance(&hub, q2, hw[j])
				h := b - a
				e := ea.distance_error_bound + eb.distance_error_bound + 2 * U64_ROUNDOFF * (a + b)
				mv.h_lo[j + 1] = h - e
				mv.h_hi[j + 1] = h + e
			}
			cert := pathfinder_transport_certify(&phub, &cw, &cx, &mv, hub.stamp)
			res.moves += 1
			if trap do res.trap_moves += 1
			rw2 := pathfinder_distance(&phub, q2, uq2[:M4_SEM], w, uw[:M4_SEM])
			rx2 := pathfinder_distance(&phub, q2, uq2[:M4_SEM], x, ux[:M4_SEM])
			switch cert.verdict {
			case .Certified_Win:
				res.certified += 1
				if !(rw2.D < rx2.D) do res.false_certificates += 1
				// naive transport: structural 2 d(q, q') and semantic 2 W delta_theta on the same margin
				if cw.c_hi[cw.best] - cx.c_lo[cw.best] + cert.naive >= 0 do res.naive_would_fail += 1
			case .Uncertified_Route_Switch:
				res.route_switch += 1
			case .Uncertified_Margin:
				res.margin_uncertified += 1
			case .Stale, .Invalid:
				res.false_certificates += 1 // a fresh, valid move must never be refused as stale
			}
			if cert.increment > 2 * mv.delta_d * (1 + 1.0e-12) do res.naive_violations += 1
			if cert.increment < 2 * mv.delta_d do res.sharper_than_naive += 1
			// dwell shared-well moves: same well route and Dwell branch for both, before and after
			if cw.best != 0 && rw.route == phub.wells[cw.best - 1] && rx.route == rw.route && rw2.route == rw.route && rx2.route == rw.route &&
			   rw.branch == .Dwell && rx.branch == .Dwell && rw2.branch == .Dwell && rx2.branch == .Dwell {
				res.dwell_shared_moves += 1
				res.dwell_shared_max_slack = max(res.dwell_shared_max_slack, abs(cert.increment))
			}
		}
		// stamps: a passive gauge keeps certificates, cut_and_link invalidates them
		g: Forest
		build_hub(&g, &rng)
		defer forest_destroy(&g)
		pg: Pathfinder
		_ = pf_init_hub(&pg, &g, 1.0, hw[:], hr[:])
		found := false
		for _ in 0 ..< 400 {
			q := i32(rng_below(&rng, M4_HUB_N))
			w := i32(rng_below(&rng, M4_HUB_N))
			x := i32(rng_below(&rng, M4_HUB_N))
			cw := pathfinder_candidate(&pg, q, sem_of(hsem, q), w, sem_of(hsem, w))
			cx := pathfinder_candidate(&pg, q, sem_of(hsem, q), x, sem_of(hsem, x))
			mv: PF_Move
			mv.stamp = g.stamp
			mv.delta_d = 1.0e-9
			mv.delta_t = 1.0e-9
			for j in 1 ..= M4_WELLS {
				mv.h_lo[j] = -1.0e-9
				mv.h_hi[j] = 1.0e-9
			}
			c1 := pathfinder_transport_certify(&pg, &cw, &cx, &mv, g.stamp)
			if c1.verdict != .Certified_Win do continue
			found = true
			s0 := g.stamp
			r0 := g.gauge_rev
			v := Dir{}
			v[0] = 1
			Rr := rand_rot(&rng, 4)
			H := edge_matrix(1.0, 4, 0.3, &v, &Rr)
			_ = apply_passive_gauge(&g, 5, H)
			cw2 := pathfinder_candidate(&pg, q, sem_of(hsem, q), w, sem_of(hsem, w))
			cx2 := pathfinder_candidate(&pg, q, sem_of(hsem, q), x, sem_of(hsem, x))
			c2 := pathfinder_transport_certify(&pg, &cw2, &cx2, &mv, g.stamp)
			res.gauge_preserved = g.stamp == s0 && g.gauge_rev == r0 + 1 && c2.verdict == .Certified_Win
			// move a leaf subtree under the root
			leaf := i32(M4_HUB_N - 1)
			_ = cut_and_link(&g, leaf, 0, 0.5, rand_unit(&rng, 4), rand_rot(&rng, 4))
			c3 := pathfinder_transport_certify(&pg, &cw2, &cx2, &mv, g.stamp)
			res.cut_invalidates = g.stamp != s0 && c3.verdict == .Stale
			break
		}
		if !found {
			res.gauge_preserved = false
			res.cut_invalidates = false
		}
	}

	// ---------------- 4.7 group exclusion, exact top-10, both bases
	group_run :: proc(pf: ^Pathfinder, sem: []Dir, n: int, gid: []int, ngroups: int, rng: ^Rng, queries: int, exact, false_excl: ^int, skip: ^f64) {
		K :: 10
		groups := make([]PF_Group_Envelope, ngroups)
		defer delete(groups)
		members := make([][dynamic]i32, ngroups)
		defer {
			for &m in members do delete(m)
			delete(members)
		}
		for i in 0 ..< n do append(&members[gid[i]], i32(i))
		for g in 0 ..< ngroups {
			G := &groups[g]
			ms := members[g][:]
			G.center = ms[0]
			G.count = len(ms)
			for x in ms {
				d, e, _ := pf_struct_pub(pf, G.center, x)
				G.radius = max(G.radius, d + e)
			}
			G.radius *= 1 + 4 * U64_ROUNDOFF
			for j in 0 ..< pf.nwells {
				G.well_min[j] = math.inf_f64(1)
				for x in ms {
					d, e, _ := pf_struct_pub(pf, pf.wells[j], x)
					G.well_min[j] = min(G.well_min[j], max(0.0, d - e))
				}
				G.well_min[j] *= 1 - 4 * U64_ROUNDOFF
			}
			s := 0.0
			for i in 0 ..< M4_SEM {
				v := 0.0
				for x in ms do v += sem[x][i]
				G.u[i] = v
				s += v * v
			}
			s = math.sqrt(s)
			for i in 0 ..< M4_SEM do G.u[i] = s > 0 ? G.u[i] / s : (i == 0 ? 1 : 0)
			for x in ms {
				th, et, _ := pf_angle(G.u[:M4_SEM], sem[x][:M4_SEM])
				G.rho = max(G.rho, th + et)
			}
		}
		total, skipped := 0, 0
		for _ in 0 ..< queries {
			q := i32(rng_below(rng, n))
			uq := rand_unit(rng, M4_SEM)
			// brute force
			bid: [K]i32
			bd: [K]f64
			nb := 0
			for x in 0 ..< n {
				d := pathfinder_distance(pf, q, uq[:M4_SEM], i32(x), sem[x][:M4_SEM]).D
				if nb == K && !(d < bd[K - 1]) do continue
				p := nb < K ? nb : K - 1
				for p > 0 && bd[p - 1] > d {
					bd[p] = bd[p - 1]
					bid[p] = bid[p - 1]
					p -= 1
				}
				bd[p] = d
				bid[p] = i32(x)
				if nb < K do nb += 1
			}
			// pruned: groups by increasing lower bound, skip G when the 10th upper bound < D_lo(G)
			lb: [64]f64
			ord: [64]int
			for g in 0 ..< ngroups {
				lb[g] = pathfinder_group_lower_bound(pf, q, uq[:M4_SEM], &groups[g])
				p := g
				for p > 0 && lb[ord[p - 1]] > lb[g] {
					ord[p] = ord[p - 1]
					p -= 1
				}
				ord[p] = g
			}
			pid: [K]i32
			pd: [K]f64
			ph_: [K]f64
			np := 0
			excluded: u64
			for oi in 0 ..< ngroups {
				g := ord[oi]
				if np == K && ph_[K - 1] < lb[g] {
					excluded |= u64(1) << uint(g)
					skipped += groups[g].count
					continue
				}
				for x in members[g] {
					r := pathfinder_distance(pf, q, uq[:M4_SEM], x, sem[x][:M4_SEM])
					d := r.D
					if np == K && !(d < pd[K - 1] || (d == pd[K - 1] && x < pid[K - 1])) do continue
					p := np < K ? np : K - 1
					for p > 0 && (pd[p - 1] > d || (pd[p - 1] == d && pid[p - 1] > x)) {
						pd[p] = pd[p - 1]
						pid[p] = pid[p - 1]
						ph_[p] = ph_[p - 1]
						p -= 1
					}
					pd[p] = d
					pid[p] = x
					ph_[p] = r.hi
					if np < K do np += 1
				}
			}
			total += n
			same := np == nb
			for i in 0 ..< K do if pid[i] != bid[i] do same = false
			if same do exact^ += 1
			for i in 0 ..< nb do if excluded & (u64(1) << uint(gid[bid[i]])) != 0 {
				false_excl^ += 1
				break
			}
		}
		skip^ = f64(skipped) / f64(total)
	}
	{
		gid := make([]int, M4_TREE_N)
		defer delete(gid)
		// groups: the 9 depth-2 subtrees (13 nodes each) and the top 4 nodes
		for i in 0 ..< M4_TREE_N {
			v := i32(i)
			for tree.depth[v] > 2 do v = tree.parent[v]
			gid[i] = tree.depth[v] == 2 ? int(v) - 4 + 1 : 0
		}
		group_run(&ptree, tsem, M4_TREE_N, gid, 10, &rng, 128, &res.group_exact_tree, &res.group_false_excl_tree, &res.group_skip_tree)
		res.group_queries_tree = 128
	}
	{
		gid := make([]int, M4_HUB_N)
		defer delete(gid)
		// groups: 12 contiguous id blocks of 8 (parents precede children, so blocks are local)
		for i in 0 ..< M4_HUB_N do gid[i] = i / 8
		group_run(&phub, hsem, M4_HUB_N, gid, 12, &rng, 128, &res.group_exact_hub, &res.group_false_excl_hub, &res.group_skip_hub)
		res.group_queries_hub = 128
	}

	// ---------------- warm: pathfinder_distance, group bound, transport certify
	{
		G: PF_Group_Envelope
		G.center = 3
		G.radius = 0.5
		for j in 0 ..< phub.nwells do G.well_min[j] = 0.1
		copy(G.u[:], hsem[3][:])
		G.rho = 0.2
		cw := pathfinder_candidate(&phub, 1, sem_of(hsem, 1), 2, sem_of(hsem, 2))
		cx := pathfinder_candidate(&phub, 1, sem_of(hsem, 1), 3, sem_of(hsem, 3))
		mv: PF_Move
		mv.stamp = hub.stamp
		mv.delta_d = 0.01
		mv.delta_t = 0.01
		track: mem.Tracking_Allocator
		mem.tracking_allocator_init(&track, context.allocator)
		defer mem.tracking_allocator_destroy(&track)
		sink := 0.0
		{
			context.allocator = mem.tracking_allocator(&track)
			before := track.total_allocation_count
			for i in 0 ..< 1000 {
				a := i32(i % M4_HUB_N)
				b := i32((i * 7 + 3) % M4_HUB_N)
				sink += pathfinder_distance(&phub, a, sem_of(hsem, a), b, sem_of(hsem, b)).D
				sink += pathfinder_distance(&ptree, i32(i % M4_TREE_N), sem_of(tsem, i32(i % M4_TREE_N)), i32((i * 5) % M4_TREE_N), sem_of(tsem, i32((i * 5) % M4_TREE_N))).D
				sink += pathfinder_group_lower_bound(&phub, a, sem_of(hsem, a), &G)
				c := pathfinder_transport_certify(&phub, &cw, &cx, &mv, hub.stamp)
				sink += c.d_w_hi
			}
			res.warm_allocations = track.total_allocation_count - before
		}
		res.warm_calls = 1000
		if !is_finite_f64(sink) do res.warm_allocations += 1_000_000
	}
}

// Structural distance of either base (exported for envelopes).
pf_struct_pub :: proc "contextless" (pf: ^Pathfinder, a, b: i32) -> (d, err: f64, st: Lookup_Status) {
	switch pf.base {
	case .Tree_LCA:
		dd, s := weighted_lca_distance(pf.forest, a, b)
		return dd, 4 * U64_ROUNDOFF * dd * f64(pf.forest.depth[a] + pf.forest.depth[b] + 1), s
	case .Hyperbolic_Hub:
		dd, env, s := frame_distance(pf.forest, a, b)
		return dd, env.distance_error_bound, s
	}
	return 0, 0, .Invalid_State
}

run_m4 :: proc(res: ^M4_Result) {
	res^ = {}
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	{
		context.allocator = mem.tracking_allocator(&track)
		m4_run_body(res)
	}
	res.acct = {len(track.allocation_map), len(track.bad_free_array)}
	res.pass =
		res.c1_max_rel_value_jump < 1.0e-15 && res.c1_max_slope_jump < 1.0e-15 &&
		res.dominance_violations == 0 &&
		res.tri_tree_violations == 0 && res.tri_hub_violations == 0 &&
		res.chain_pairs == M4_TREE_N * M4_TREE_N && res.chain_max_abs_diff < 1.0e-15 &&
		res.clairaut_pairs == 32 && res.clairaut_order_violations == 0 && res.clairaut_kernel_violations == 0 &&
		res.clairaut_gap_final_max < res.clairaut_gap_first_max &&
		res.pareto_ok &&
		res.anchors_ok && res.absent_status == .Absent && res.absent_semantic_status == .Absent &&
		res.entity_absent_status == .Absent && res.entity_cross_status == .Cross_Frame_Incomparable && res.entity_dag_ok &&
		res.moves == 1000 && res.false_certificates == 0 && res.naive_violations == 0 &&
		res.dwell_shared_moves > 0 && res.dwell_shared_max_slack == 0 &&
		res.sharper_than_naive > 0 &&
		res.gauge_preserved && res.cut_invalidates &&
		res.group_exact_tree == 128 && res.group_false_excl_tree == 0 &&
		res.group_exact_hub == 128 && res.group_false_excl_hub == 0 &&
		res.warm_allocations == 0 &&
		res.acct.leaks == 0 && res.acct.bad_frees == 0
}
