package thist_space

import "core:math"
import "core:mem"
import "core:os"
import "core:testing"
import ph "../../pharos-substrate/src"

// Gate chamber M1-M3. The CLI runs exactly these procedures and serialises their results.
// Seeds, sizes and thresholds are fixed here before any run; no gate is tuned to pass.

REF_LADDER_DISTANCE :: 3.724203569553054 // prior THIST R02 Moving Forest reference (checked analytically below)
REF_SCALE4_DISTORTION :: 1.18 // prior reference "about 1.18" at scale 4 (reported, not a gate)
LADDER_H :: [9]f64{0, 8, 16, 24, 32, 64, 128, 256, 512}
TERNARY_SCALES :: [5]f64{0.5, 1, 2, 3, 4}
M1_SEED :: u64(19)
M2_SEED :: u64(19)
M3_SEED :: u64(20261214)
EXACT_TOL :: 1.0e-14
LADDER_TOL :: 1.0e-12

// ---------------------------------------------------------------- helpers

rand_unit :: proc "contextless" (r: ^Rng, m: int) -> (d: Dir) {
	for {
		s := 0.0
		for i in 0 ..< m {
			d[i] = rng_range(r, -1, 1)
			s += d[i] * d[i]
		}
		if s > 1.0e-4 && s <= 1 {
			s = math.sqrt(s)
			for i in 0 ..< m do d[i] /= s
			return d
		}
	}
}

dir2 :: proc "contextless" (a, b: f64) -> (d: Dir) {
	d[0] = a
	d[1] = b
	return d
}

rand_rot :: proc "contextless" (r: ^Rng, m: int) -> Rot {
	R := rot_identity()
	for i in 0 ..< m {
		for j in i + 1 ..< m {
			th := rng_range(r, -math.PI, math.PI)
			c, s := math.cos(th), math.sin(th)
			for l in 0 ..< m {
				a, b := R[l][i], R[l][j]
				R[l][i] = c * a - s * b
				R[l][j] = s * a + c * b
			}
		}
	}
	return R
}

forest_digest :: proc(f: ^Forest) -> [32]u8 {
	n := f.count
	parts: [11][32]u8
	parts[0] = ph.blake3_hash(mem.slice_to_bytes(f.parent[:n]))
	parts[1] = ph.blake3_hash(mem.slice_to_bytes(f.depth[:n]))
	parts[2] = ph.blake3_hash(mem.slice_to_bytes(f.up[:n]))
	parts[3] = ph.blake3_hash(mem.slice_to_bytes(f.first_kid[:n]))
	parts[4] = ph.blake3_hash(mem.slice_to_bytes(f.next_sib[:n]))
	parts[5] = ph.blake3_hash(mem.slice_to_bytes(f.ell[:n]))
	parts[6] = ph.blake3_hash(mem.slice_to_bytes(f.dir[:n]))
	parts[7] = ph.blake3_hash(mem.slice_to_bytes(f.G[:n]))
	parts[8] = ph.blake3_hash(mem.slice_to_bytes(f.lor_res[:n]))
	parts[9] = ph.blake3_hash(mem.slice_to_bytes(f.anchor[:n]))
	meta := [4]u64{u64(f.count), f.stamp.bound_transport_rev, f.edges_mutated, f.gauge_rev}
	parts[10] = ph.blake3_hash(mem.slice_to_bytes(meta[:]))
	return ph.blake3_hash(mem.slice_to_bytes(parts[:]))
}

@(private = "file")
all_pairs :: proc(f: ^Forest, D: []f64) -> (fallbacks: int, bad: int) {
	n := f.count
	for x in 0 ..< n {
		D[x * n + x] = 0
		for y in x + 1 ..< n {
			dd, env, st := frame_distance(f, i32(x), i32(y))
			if st != .Present do bad += 1
			if env.used_stable_fallback do fallbacks += 1
			D[x * n + y] = dd
			D[y * n + x] = dd
		}
	}
	return fallbacks, bad
}

@(private = "file")
in_subtree :: proc(f: ^Forest, s: i32, mark: []bool) {
	for v in 0 ..< f.count {
		w := i32(v)
		mark[v] = false
		for w >= 0 {
			if w == s {
				mark[v] = true
				break
			}
			w = f.parent[w]
		}
	}
}

Gate_Accounting :: struct {
	leaks:      int,
	bad_frees:  int,
}

// ---------------------------------------------------------------- M1 Moving Forest

M1_Result :: struct {
	ladder_ref_formula:     f64,
	ladder_ref_delta:       f64,
	ladder_sym_err:         [9]f64,
	ladder_sym_bound:       [9]f64,
	ladder_sym_fallback:    [9]bool,
	ladder_naive_err:       [9]f64,
	ladder_naive_finite:    [9]bool,
	ladder_max_sym_err:     f64,
	naive_first_fail_h:     f64,
	ladder_pass:            bool,
	ternary_nodes:          int,
	ternary_pairs:          int,
	distortion:             [5]f64,
	edge_err:               [5]f64,
	sibling_err:            [5]f64,
	ternary_fallback_pairs: [5]int,
	ternary_bad:            int,
	monotone:               bool,
	ternary_pass:           bool,
	reloc_nodes:            int,
	reloc_trials:           int,
	reloc_internal_pairs:   int,
	reloc_stationary_pairs: int,
	reloc_internal_max:     f64,
	reloc_stationary_max:   f64,
	reloc_root_err:         f64,
	reloc_single_edge:      int,
	reloc_rev_ok:           int,
	cycle_trials:           int,
	cycle_rejected_clean:   int,
	root_move_clean:        bool,
	gauge_nodes:            int,
	gauge_pairs:            int,
	gauge_max:              f64,
	reloc_pass:             bool,
	pass:                   bool,
	acct:                   Gate_Accounting,
}

@(private = "file")
m1_ladder :: proc(res: ^M1_Result) {
	ch, sh := math.cosh(2.0), math.sinh(2.0)
	ref := math.acosh(ch * ch - sh * sh * math.cos(2 * math.PI / 3))
	res.ladder_ref_formula = ref
	res.ladder_ref_delta = abs(ref - REF_LADDER_DISTANCE)
	f: Forest
	_ = forest_init(&f, 2, 1.0, 8)
	defer forest_destroy(&f)
	res.naive_first_fail_h = -1
	hs := LADDER_H
	ok := true
	for h, i in hs {
		f.count = 0
		root, _ := forest_add_root(&f)
		e1: Dir
		e1[0] = 1
		R := rot_identity()
		c, s := math.cos(0.37), math.sin(0.37)
		R[0][0], R[0][1], R[1][0], R[1][1] = c, -s, s, c
		A, ea := forest_add_child(&f, root, h, e1, R)
		x, ex := forest_add_child(&f, A, 2, dir2(math.cos(math.PI / 3), math.sin(math.PI / 3)), rot_identity())
		y, ey := forest_add_child(&f, A, 2, dir2(math.cos(-math.PI / 3), math.sin(-math.PI / 3)), rot_identity())
		if ea != .None || ex != .None || ey != .None {
			ok = false
			continue
		}
		dd, env, st := frame_distance(&f, x, y)
		err := st == .Present ? abs(dd - REF_LADDER_DISTANCE) : math.inf_f64(1)
		res.ladder_sym_err[i] = err
		res.ladder_sym_bound[i] = env.distance_error_bound
		res.ladder_sym_fallback[i] = env.used_stable_fallback
		res.ladder_max_sym_err = max(res.ladder_max_sym_err, err)
		if !(err <= LADDER_TOL) do ok = false
		X := frame_global_naive(&f, x)
		Y := frame_global_naive(&f, y)
		Q := -lorentz_inner(&X, &Y, 3)
		fin := is_finite_f64(Q)
		res.ladder_naive_finite[i] = fin
		nerr := math.inf_f64(1)
		if fin do nerr = abs(math.acosh(max(1.0, Q)) - REF_LADDER_DISTANCE)
		res.ladder_naive_err[i] = fin ? nerr : -1
		if res.naive_first_fail_h < 0 && !(nerr <= 1.0e-6) do res.naive_first_fail_h = h
	}
	res.ladder_pass = ok && res.ladder_ref_delta <= 1.0e-15
}

@(private = "file")
m1_ternary :: proc(res: ^M1_Result) {
	N :: 121
	parents := make([]i32, N)
	defer delete(parents)
	parents[0] = -1
	for i in 1 ..< N do parents[i] = i32((i - 1) / 3)
	f: Forest
	_ = forest_init(&f, 2, 1.0, N)
	defer forest_destroy(&f)
	scales := TERNARY_SCALES
	res.ternary_nodes = N
	ok := true
	for sc, si in scales {
		if sarkar_build(&f, parents, sc) != .None {
			ok = false
			continue
		}
		rmin, rmax := math.inf_f64(1), 0.0
		pairs := 0
		for x in 0 ..< N {
			for y in x + 1 ..< N {
				dd, env, st := frame_distance(&f, i32(x), i32(y))
				if st != .Present {
					res.ternary_bad += 1
					continue
				}
				if env.used_stable_fallback do res.ternary_fallback_pairs[si] += 1
				a := forest_lca(&f, i32(x), i32(y))
				hops := f.depth[x] + f.depth[y] - 2 * f.depth[a]
				rho := dd / (f64(hops) * sc)
				rmin = min(rmin, rho)
				rmax = max(rmax, rho)
				pairs += 1
			}
		}
		res.ternary_pairs = pairs
		res.distortion[si] = rmax / rmin
		for v in 1 ..< N {
			dd, _, _ := frame_distance(&f, parents[v], i32(v))
			res.edge_err[si] = max(res.edge_err[si], abs(dd - sc))
		}
		for a in 1 ..< N {
			for b in a + 1 ..< N {
				if parents[a] != parents[b] do continue
				nrays := parents[a] == 0 ? 3 : 4
				ra, rb := (a - 1) % 3, (b - 1) % 3
				theta := 2 * math.PI * f64(rb - ra) / f64(nrays)
				want := sarkar_sibling_distance(1.0, sc, theta)
				dd, _, _ := frame_distance(&f, i32(a), i32(b))
				res.sibling_err[si] = max(res.sibling_err[si], abs(dd - want))
			}
		}
		if !(res.edge_err[si] <= LADDER_TOL) || !(res.sibling_err[si] <= LADDER_TOL) do ok = false
	}
	res.monotone = true
	for i in 1 ..< len(scales) {
		if !(res.distortion[i] < res.distortion[i - 1]) do res.monotone = false
	}
	res.ternary_pass = ok && res.monotone && res.ternary_bad == 0 && res.ternary_pairs == 7260
}

@(private = "file")
m1_relocation :: proc(res: ^M1_Result) {
	N :: 128
	TRIALS :: 32
	rng := Rng{M1_SEED}
	f: Forest
	_ = forest_init(&f, 4, 1.0, N)
	defer forest_destroy(&f)
	_, _ = forest_add_root(&f)
	for i in 1 ..< N {
		p := i32(rng_below(&rng, i))
		_, _ = forest_add_child(&f, p, rng_range(&rng, 0.2, 1.2), rand_unit(&rng, 4), rand_rot(&rng, 4))
	}
	res.reloc_nodes = f.count
	D0 := make([]f64, N * N)
	defer delete(D0)
	D1 := make([]f64, N * N)
	defer delete(D1)
	mark := make([]bool, N)
	defer delete(mark)
	Gs := make([]Mat, N)
	defer delete(Gs)
	Ps := make([]i32, N)
	defer delete(Ps)

	for _ in 0 ..< TRIALS {
		_, _ = all_pairs(&f, D0)
		s := i32(1 + rng_below(&rng, N - 1))
		in_subtree(&f, s, mark)
		p := i32(-1)
		for _ in 0 ..< 10000 {
			c := i32(rng_below(&rng, N))
			if !mark[c] && c != f.parent[s] {
				p = c
				break
			}
		}
		if p < 0 do continue
		copy(Gs, f.G[:N])
		copy(Ps, f.parent[:N])
		root_before := f.G[0]
		anchor_before := f.anchor[0]
		rev0 := f.stamp.bound_transport_rev
		if cut_and_link(&f, s, p, rng_range(&rng, 0.2, 1.2), rand_unit(&rng, 4), rand_rot(&rng, 4)) != .None do continue
		res.reloc_trials += 1
		if f.stamp.bound_transport_rev == rev0 + 1 do res.reloc_rev_ok += 1
		changed := 0
		for v in 0 ..< N {
			if Ps[v] != f.parent[v] || Gs[v] != f.G[v] do changed += 1
		}
		if changed == 1 && Ps[s] != f.parent[s] do res.reloc_single_edge += 1
		if f.G[0] != root_before || f.anchor[0] != anchor_before do res.reloc_root_err = max(res.reloc_root_err, 1)
		_, _ = all_pairs(&f, D1)
		for x in 0 ..< N {
			for y in x + 1 ..< N {
				dl := abs(D1[x * N + y] - D0[x * N + y])
				if mark[x] && mark[y] {
					res.reloc_internal_pairs += 1
					res.reloc_internal_max = max(res.reloc_internal_max, dl)
				} else if !mark[x] && !mark[y] {
					res.reloc_stationary_pairs += 1
					res.reloc_stationary_max = max(res.reloc_stationary_max, dl)
					if x == 0 do res.reloc_root_err = max(res.reloc_root_err, dl)
				}
			}
		}
	}

	// cycle attachments and root moves fail closed with zero mutation
	for _ in 0 ..< TRIALS {
		s := i32(1 + rng_below(&rng, N - 1))
		in_subtree(&f, s, mark)
		members := 0
		for v in 0 ..< N do if mark[v] do members += 1
		pick := rng_below(&rng, members)
		p := i32(-1)
		for v in 0 ..< N {
			if mark[v] {
				if pick == 0 {
					p = i32(v)
					break
				}
				pick -= 1
			}
		}
		before := forest_digest(&f)
		e := cut_and_link(&f, s, p, 0.5, rand_unit(&rng, 4), rot_identity())
		res.cycle_trials += 1
		if e == .Cycle && forest_digest(&f) == before do res.cycle_rejected_clean += 1
	}
	{
		before := forest_digest(&f)
		e1: Dir
		e1[0] = 1
		e := cut_and_link(&f, 0, 1, 0.5, e1, rot_identity())
		res.root_move_clean = e == .Root_Move && forest_digest(&f) == before
	}

	// passive gauge: distances unchanged
	_, _ = all_pairs(&f, D0)
	GAUGES :: 16
	for _ in 0 ..< GAUGES {
		v := i32(rng_below(&rng, N))
		ru := rand_unit(&rng, 4)
		rr := rand_rot(&rng, 4)
		H := edge_matrix(1.0, 4, rng_range(&rng, 0, 0.5), &ru, &rr)
		if apply_passive_gauge(&f, v, H) == .None do res.gauge_nodes += 1
	}
	_, _ = all_pairs(&f, D1)
	for x in 0 ..< N {
		for y in x + 1 ..< N {
			res.gauge_pairs += 1
			res.gauge_max = max(res.gauge_max, abs(D1[x * N + y] - D0[x * N + y]))
		}
	}
	res.reloc_pass =
		res.reloc_trials == TRIALS &&
		res.reloc_internal_max < EXACT_TOL &&
		res.reloc_stationary_max < EXACT_TOL &&
		res.reloc_root_err == 0 &&
		res.reloc_single_edge == TRIALS &&
		res.reloc_rev_ok == TRIALS &&
		res.cycle_rejected_clean == TRIALS &&
		res.root_move_clean &&
		res.gauge_nodes == GAUGES &&
		res.gauge_max < EXACT_TOL
}

run_m1 :: proc(res: ^M1_Result) {
	res^ = {}
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	{
		context.allocator = mem.tracking_allocator(&track)
		m1_ladder(res)
		m1_ternary(res)
		m1_relocation(res)
	}
	res.acct = {len(track.allocation_map), len(track.bad_free_array)}
	res.pass = res.ladder_pass && res.ternary_pass && res.reloc_pass && res.acct.leaks == 0 && res.acct.bad_frees == 0
}

// ---------------------------------------------------------------- M2 cones and isolation

M2_Result :: struct {
	n:                       int,
	K:                       f64,
	relations:               int,
	two_step_paths:          int,
	missing_closures:        int,
	reverse_pairs:           int,
	sample_exclusion:        int,
	coincident_self:         int,
	exclusion_probe:         int,
	exclusion_failed_closed: int,
	asym_mismatch:           int,
	chain_guard_ok:          bool,
	legacy_relations:        int,
	legacy_paths:            int,
	legacy_missing:          int,
	cone_pass:               bool,
	cross_status:            Lookup_Status,
	absent_status:           Lookup_Status,
	absent_rev_status:       Lookup_Status,
	dag_handles:             int,
	dag_distance_status:     Lookup_Status,
	lca_pairs:               int,
	lca_matches:             int,
	lca_hier_matches:        int,
	triangle_triples:        int,
	triangle_violations:     int,
	triangle_max_excess:     f64,
	missing_factor_status:   Lookup_Status,
	masked_factor_status:    Lookup_Status,
	bad_mask_status:         Lookup_Status,
	zero_weight_rejected:    bool,
	isolation_pass:          bool,
	pass:                    bool,
	acct:                    Gate_Accounting,
}

@(private = "file")
m2_cones :: proc(res: ^M2_Result) {
	N :: 512
	rng := Rng{M2_SEED}
	q := Cone_Query{.Is_A, 0.1, .Strict, 0}
	res.n = N
	res.K = q.K
	P := make([]Vec, N)
	defer delete(P)
	for i in 0 ..< N {
		h := rng_range(&rng, 0.35, 4.0)
		th := rng_range(&rng, 0, 2 * math.PI)
		P[i] = cone_point(h, dir2(math.cos(th), math.sin(th)), 2)
	}
	rel := make([]bool, N * N)
	defer delete(rel)
	leg := make([]bool, N * N)
	defer delete(leg)
	for i in 0 ..< N {
		for j in 0 ..< N {
			if i == j {
				_, st := ganea_contains(q, &P[i], &P[j], 2)
				if st == .Coincident do res.coincident_self += 1
				continue
			}
			ok, st := ganea_contains(q, &P[i], &P[j], 2)
			if st == .Inside_Exclusion_Ball do res.sample_exclusion += 1
			rel[i * N + j] = ok
			if ok do res.relations += 1
			lo := legacy_origin_angle_contains(q.K, &P[i], &P[j], 2)
			leg[i * N + j] = lo
			if lo do res.legacy_relations += 1
		}
	}
	for y in 0 ..< N {
		for x in 0 ..< N {
			if !rel[x * N + y] do continue
			for z in 0 ..< N {
				if z == x || !rel[y * N + z] do continue
				res.two_step_paths += 1
				if !rel[x * N + z] do res.missing_closures += 1
			}
		}
		for x in 0 ..< N {
			if !leg[x * N + y] do continue
			for z in 0 ..< N {
				if z == x || !leg[y * N + z] do continue
				res.legacy_paths += 1
				if !leg[x * N + z] do res.legacy_missing += 1
			}
		}
	}
	for i in 0 ..< N {
		for j in i + 1 ..< N {
			if rel[i * N + j] && rel[j * N + i] do res.reverse_pairs += 1
		}
	}
	for i in 0 ..< N {
		for j in 0 ..< N {
			if i == j || !rel[i * N + j] do continue
			dsc, _ := is_descendant_cone(q, &P[j], &P[i], 2)
			anc, _ := is_ancestor_cone(q, &P[j], &P[i], 2)
			if !dsc || anc != rel[j * N + i] do res.asym_mismatch += 1
		}
	}
	// points inside the exclusion ball (sinh h < 2K) fail closed
	for i in 0 ..< 16 {
		h := 0.01 + 0.18 * f64(i) / 16
		X := cone_point(h, dir2(1, 0), 2)
		res.exclusion_probe += 1
		ok, st := ganea_contains(q, &X, &P[i], 2)
		if !ok && st == .Inside_Exclusion_Ball do res.exclusion_failed_closed += 1
	}
	q2 := q
	q2.relation = .Part_Of
	q3 := q
	q3.K = 0.2
	res.chain_guard_ok = cone_chain_allowed(q, q) && !cone_chain_allowed(q, q2) && !cone_chain_allowed(q, q3)
	res.cone_pass =
		res.missing_closures == 0 &&
		res.reverse_pairs == 0 &&
		res.exclusion_failed_closed == res.exclusion_probe &&
		res.coincident_self == N &&
		res.asym_mismatch == 0 &&
		res.chain_guard_ok
}

@(private = "file")
m2_isolation :: proc(res: ^M2_Result) {
	N :: 200
	rng := Rng{M2_SEED + 1}
	f1, f2: Forest
	_ = forest_init(&f1, 4, 1.0, N)
	defer forest_destroy(&f1)
	_ = forest_init(&f2, 4, 1.0, N)
	defer forest_destroy(&f2)
	for fp in ([2]^Forest{&f1, &f2}) {
		_, _ = forest_add_root(fp)
		for i in 1 ..< N {
			p := i32(rng_below(&rng, i))
			ell := f64(1 + rng_below(&rng, 64)) / 64 // dyadic: path sums are exact in binary64
			_, _ = forest_add_child(fp, p, ell, rand_unit(&rng, 4), rand_rot(&rng, 4))
		}
	}
	hm: Hierarchy_Map
	hierarchy_map_init(&hm)
	defer hierarchy_map_destroy(&hm)
	F1, _ := hm_register_frame(&hm, 1, &f1)
	F2, _ := hm_register_frame(&hm, 2, &f2)
	for i in 0 ..< N {
		_ = hm_add_occurrence(&hm, Entity_ID(1000 + i), 1, 1, F1, i32(i))
		_ = hm_add_occurrence(&hm, Entity_ID(1000 + i), 2, 1, F2, i32(i))
	}
	_ = hm_add_occurrence(&hm, 9999, 1, 1, F1, 5)
	_ = hm_add_occurrence(&hm, 9999, 1, 1, F1, 17)
	_ = hm_add_occurrence(&hm, 7777, 1, 1, F1, 3)

	_, _, res.cross_status = hierarchy_distance(&hm, 1000, 1, 1001, 2, 1)
	_, _, res.absent_status = hierarchy_distance(&hm, 424242, 1, 1000, 1, 1)
	_, _, res.absent_rev_status = hierarchy_distance(&hm, 1000, 1, 1001, 1, 2)
	handles, _ := hierarchy_lookup(&hm, 9999, 1, 1)
	res.dag_handles = len(handles)
	_, _, res.dag_distance_status = hierarchy_distance(&hm, 9999, 1, 1003, 1, 1)

	// weighted LCA distance against brute-force BFS over the same tree
	dist := make([]f64, N)
	defer delete(dist)
	seen := make([]bool, N)
	defer delete(seen)
	queue := make([]i32, N)
	defer delete(queue)
	for src in 0 ..< N {
		for i in 0 ..< N {
			seen[i] = false
			dist[i] = 0
		}
		head, tail := 0, 0
		queue[tail] = i32(src)
		tail += 1
		seen[src] = true
		for head < tail {
			u := queue[head]
			head += 1
			pu := f1.parent[u]
			if pu >= 0 && !seen[pu] {
				seen[pu] = true
				dist[pu] = dist[u] + f1.ell[u]
				queue[tail] = pu
				tail += 1
			}
			c := f1.first_kid[u]
			for c >= 0 {
				if !seen[c] {
					seen[c] = true
					dist[c] = dist[u] + f1.ell[c]
					queue[tail] = c
					tail += 1
				}
				c = f1.next_sib[c]
			}
		}
		for dst in src + 1 ..< N {
			res.lca_pairs += 1
			w, st := weighted_lca_distance(&f1, i32(src), i32(dst))
			if st == .Present && w == dist[dst] do res.lca_matches += 1
			wh, sth := hierarchy_weighted_lca_distance(&hm, Entity_ID(1000 + src), 1, Entity_ID(1000 + dst), 1, 1)
			if sth == .Present && wh == dist[dst] do res.lca_hier_matches += 1
		}
	}

	// product metric
	pm: Product_Metric
	ws := [2]f64{0.5, 0.25}
	hs := [2]Hierarchy_ID{1, 2}
	_ = product_metric_init(&pm, 1.0, ws[:], hs[:])
	bad := Product_Metric{}
	wz := [2]f64{0.5, 0}
	res.zero_weight_rejected = !product_metric_init(&bad, 1.0, wz[:], hs[:])
	sem := make([][8]f64, N)
	defer delete(sem)
	for i in 0 ..< N {
		u := rand_unit(&rng, 8)
		for j in 0 ..< 8 do sem[i][j] = u[j]
	}
	TRIPLES :: 1000
	for res.triangle_triples < TRIPLES {
		a, b, c := rng_below(&rng, N), rng_below(&rng, N), rng_below(&rng, N)
		if a == b || b == c || a == c do continue
		dab, s1 := product_distance(&pm, &hm, 0b11, Entity_ID(1000 + a), Entity_ID(1000 + b), 1, sem[a][:], sem[b][:])
		dbc, s2 := product_distance(&pm, &hm, 0b11, Entity_ID(1000 + b), Entity_ID(1000 + c), 1, sem[b][:], sem[c][:])
		dac, s3 := product_distance(&pm, &hm, 0b11, Entity_ID(1000 + a), Entity_ID(1000 + c), 1, sem[a][:], sem[c][:])
		res.triangle_triples += 1
		if s1 != .Present || s2 != .Present || s3 != .Present {
			res.triangle_violations += 1
			continue
		}
		excess := dac - (dab + dbc)
		res.triangle_max_excess = res.triangle_triples == 1 ? excess : max(res.triangle_max_excess, excess)
		if excess > 1.0e-12 do res.triangle_violations += 1
	}
	_, res.missing_factor_status = product_distance(&pm, &hm, 0b11, 7777, 1000, 1, sem[3][:], sem[0][:])
	_, res.masked_factor_status = product_distance(&pm, &hm, 0b01, 7777, 1000, 1, sem[3][:], sem[0][:])
	_, res.bad_mask_status = product_distance(&pm, &hm, 0b100, 1000, 1001, 1, sem[0][:], sem[1][:])
	res.isolation_pass =
		res.cross_status == .Cross_Frame_Incomparable &&
		res.absent_status == .Absent &&
		res.absent_rev_status == .Absent &&
		res.dag_handles == 2 &&
		res.dag_distance_status == .Present &&
		res.lca_matches == res.lca_pairs &&
		res.lca_hier_matches == res.lca_pairs &&
		res.lca_pairs == N * (N - 1) / 2 &&
		res.triangle_triples == TRIPLES &&
		res.triangle_violations == 0 &&
		res.missing_factor_status == .Absent &&
		res.masked_factor_status == .Present &&
		res.bad_mask_status == .Invalid_State &&
		res.zero_weight_rejected
}

run_m2 :: proc(res: ^M2_Result) {
	res^ = {}
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	{
		context.allocator = mem.tracking_allocator(&track)
		m2_cones(res)
		m2_isolation(res)
	}
	res.acct = {len(track.allocation_map), len(track.bad_free_array)}
	res.pass = res.cone_pass && res.isolation_pass && res.acct.leaks == 0 && res.acct.bad_frees == 0
}

// ---------------------------------------------------------------- M3 BCI-00 and sidecar

// Independent exact oracle: a Kulisch-style accumulator of signed base-2^32 digits, fed by a
// decoder that goes through the hardware f32 -> f64 conversion instead of the bit fields.
Kulisch :: struct {
	d: [24]i64,
}

@(private = "file")
oracle_decode :: proc "contextless" (bits: u32) -> (m: u64, shift: u32, neg: bool, ok: bool) {
	v := f64(transmute(f32)bits)
	if !is_finite_f64(v) do return 0, 0, false, false
	if v == 0 do return 0, 0, false, true
	b := transmute(u64)abs(v)
	er := i64((b >> 52) & 0x7ff)
	M := (b & ((u64(1) << 52) - 1)) | (u64(1) << 52)
	sh := er - 1075 + 149
	for M & 1 == 0 {
		M >>= 1
		sh += 1
	}
	if sh < 0 do return 0, 0, false, false
	return M, u32(sh), v < 0, true
}

@(private = "file")
kul_add :: proc "contextless" (k: ^Kulisch, m: u64, shift: u32, neg: bool) {
	pos := int(shift / 32)
	v := u128(m) << (shift % 32)
	parts := [3]i64{i64(v & 0xffffffff), i64((v >> 32) & 0xffffffff), i64(v >> 64)}
	for i in 0 ..< 3 {
		if neg {
			k.d[pos + i] -= parts[i]
		} else {
			k.d[pos + i] += parts[i]
		}
	}
}

@(private = "file")
kul_propagate :: proc "contextless" (d: ^[24]i64) -> i64 {
	carry := i64(0)
	for i in 0 ..< 24 {
		t := d[i] + carry
		carry = t >> 32
		d[i] = t - (carry << 32)
	}
	return carry
}

@(private = "file")
kul_norm :: proc "contextless" (k: ^Kulisch) -> (neg: bool, d: [24]i64, ok: bool) {
	d = k.d
	c := kul_propagate(&d)
	if c < 0 {
		neg = true
		d = k.d
		for i in 0 ..< 24 do d[i] = -d[i]
		c = kul_propagate(&d)
	}
	return neg, d, c == 0
}

@(private = "file")
kul_matches :: proc "contextless" (k: ^Kulisch, b: Big_Int_640) -> bool {
	neg, d, ok := kul_norm(k)
	if !ok do return false
	for i in 20 ..< 24 do if d[i] != 0 do return false
	zero := true
	for i in 0 ..< 20 do if d[i] != 0 do zero = false
	if zero do return big_is_zero(b)
	if neg != b.neg do return false
	for i in 0 ..< BIG_LIMBS {
		if b.mag[i] != (u64(d[2 * i]) | (u64(d[2 * i + 1]) << 32)) do return false
	}
	return true
}

@(private = "file")
rand_finite_bits :: proc "contextless" (r: ^Rng) -> u32 {
	for {
		b := u32(rng_next(r))
		if (b >> 23) & 0xff != 0xff do return b
	}
}

@(private = "file")
move_bits :: proc "contextless" (r: ^Rng, b: u32) -> u32 {
	u := rng_f64(r)
	switch {
	case u < 0.5:
		return b
	case u < 0.75:
		for {
			dlt := i64(rng_below(r, 2001)) - 1000
			nb := i64(b) + dlt
			if nb < 0 || nb > 0xffffffff do continue
			c := u32(nb)
			if (c >> 31) != (b >> 31) || (c >> 23) & 0xff == 0xff do continue
			return c
		}
	}
	return rand_finite_bits(r)
}

M3_Result :: struct {
	dots:                 int,
	dots_ok:              int,
	l1:                   int,
	l1_ok:                int,
	transport:            int,
	transport_joint:      int,
	transport_ok:         int,
	hex_roundtrips:       int,
	hex_ok:               int,
	edge_encodings:       int,
	edge_ok:              int,
	zero_hex_distinct:    bool,
	non_finite:           int,
	non_finite_refused:   int,
	witness_stored_bits:  u32,
	witness_ratio:        f64,
	witness_exact:        bool,
	bci_pass:             bool,
	side:                 M3v2_Sidecar,
	pass:                 bool,
	acct:                 Gate_Accounting,
}

@(private = "file")
m3_bci :: proc(res: ^M3_Result, rng: ^Rng) {
	D :: 8
	q, x, q2, x2: [D]u32
	for _ in 0 ..< 2000 {
		for i in 0 ..< D {
			q[i] = rand_finite_bits(rng)
			x[i] = rand_finite_bits(rng)
		}
		res.dots += 1
		got, e := dyadic_dot_f32(q[:], x[:])
		k: Kulisch
		good := true
		for i in 0 ..< D {
			mq, sq, nq, oq := oracle_decode(q[i])
			mx, sx, nx, ox := oracle_decode(x[i])
			if !oq || !ox {
				good = false
				break
			}
			if mq != 0 && mx != 0 do kul_add(&k, mq * mx, sq + sx, nq != nx)
		}
		if e == .None && good && kul_matches(&k, got) do res.dots_ok += 1
	}
	for _ in 0 ..< 2000 {
		for i in 0 ..< D {
			x[i] = rand_finite_bits(rng)
			x2[i] = move_bits(rng, x[i])
		}
		res.l1 += 1
		got, e := dyadic_l1_delta_f32(x[:], x2[:])
		total: Kulisch
		good := true
		for i in 0 ..< D {
			m0, s0, n0, o0 := oracle_decode(x[i])
			m1, s1, n1, o1 := oracle_decode(x2[i])
			if !o0 || !o1 {
				good = false
				break
			}
			kc: Kulisch
			if m1 != 0 do kul_add(&kc, m1, s1, n1)
			if m0 != 0 do kul_add(&kc, m0, s0, !n0)
			_, dg, okc := kul_norm(&kc)
			if !okc {
				good = false
				break
			}
			for j in 0 ..< 24 do total.d[j] += dg[j]
		}
		if e == .None && good && kul_matches(&total, got) do res.l1_ok += 1
	}
	for t in 0 ..< 3000 {
		joint := t >= 2000
		for i in 0 ..< D {
			q[i] = rand_finite_bits(rng)
			x[i] = rand_finite_bits(rng)
			x2[i] = move_bits(rng, x[i])
			q2[i] = joint ? move_bits(rng, q[i]) : q[i]
		}
		res.transport += 1
		if joint do res.transport_joint += 1
		bound, e := dyadic_transport_bound(q[:], q2[:], x[:], x2[:])
		if e != .None do continue
		holds, e2 := dyadic_transport_holds(bound, q[:], q2[:], x[:], x2[:])
		if e2 != .None || !holds do continue
		hx := big_to_hex(bound)
		back, e3 := big_from_hex(hx[:])
		if e3 != .None || big_cmp(back, bound) != 0 do continue
		holds2, _ := dyadic_transport_holds(back, q[:], q2[:], x[:], x2[:])
		if !holds2 do continue
		up, e4 := big_to_f64_up(bound, DYADIC_PROD_EXP)
		if e4 != .None || !is_finite_f64(up) do continue
		upb, e5 := big_from_f64_units(up, DYADIC_PROD_EXP)
		if e5 != .None || big_cmp(upb, bound) < 0 do continue
		res.transport_ok += 1
	}
	for i in 0 ..< 16000 {
		b := u32(rng_next(rng))
		if i == 0 do b = 0x00000000
		if i == 1 do b = 0x80000000
		res.hex_roundtrips += 1
		hx := dyadic_custody_hex(b)
		back, e := dyadic_custody_parse(hx[:])
		if e == .None && back == b && dyadic_custody_hex(back) == hx do res.hex_ok += 1
	}
	EDGE := [10]u32{0x00000000, 0x80000000, 0x00000001, 0x80000001, 0x007fffff, 0x00800000, 0x80800000, 0x7f7fffff, 0xff7fffff, 0x3f800000}
	for b in EDGE {
		res.edge_encodings += 1
		d, e := dyadic_decode_f32(b)
		if e != .None do continue
		n, en := dyadic_n(d)
		if en != .None do continue
		v := f64(transmute(f32)b)
		want, ew := big_from_f64_units(abs(v), DYADIC_UNIT_EXP)
		if ew != .None do continue
		if big_cmp(big_abs(n), want) != 0 do continue
		if !big_is_zero(n) && n.neg != (v < 0) do continue
		if big_is_zero(n) && n.neg do continue
		res.edge_ok += 1
	}
	res.zero_hex_distinct = dyadic_custody_hex(0x00000000) != dyadic_custody_hex(0x80000000)
	NF := [3]u32{0x7f800000, 0xff800000, 0x7fc00000}
	for b in NF {
		res.non_finite += 1
		_, e := dyadic_decode_f32(b)
		qq := [2]u32{0x3f800000, b}
		xx := [2]u32{0x3f800000, 0x3f800000}
		_, e2 := dyadic_dot_f32(qq[:], xx[:])
		if e == .Non_Finite_Input && e2 == .Non_Finite_Input do res.non_finite_refused += 1
	}
	// witness: request 1 + 3*2^-25, binary32 stores 1 + 2^-23 (ratio 4/3)
	old := [1]u32{0x3f800000}
	requested := 1.0 + 3.0 * math.pow(2.0, -25.0)
	stored := [1]u32{dyadic_store_f32(requested)}
	res.witness_stored_bits = stored[0]
	realized, e1 := dyadic_l1_delta_f32(old[:], stored[:])
	req, e2 := big_from_u64_shifted(3, 124, false) // 3 * 2^-25 = 3 * 2^124 units of 2^-149
	three, _ := big_from_u64_shifted(3, 0, false)
	four, _ := big_from_u64_shifted(4, 0, false)
	l, _ := big_mul(three, realized)
	r, _ := big_mul(four, req)
	fr, _ := big_to_f64_up(realized, DYADIC_UNIT_EXP)
	fq, _ := big_to_f64_up(req, DYADIC_UNIT_EXP)
	res.witness_ratio = fr / fq
	res.witness_exact = e1 == .None && e2 == .None && stored[0] == 0x3f800001 && big_cmp(l, r) == 0
	res.bci_pass =
		res.dots_ok == res.dots && res.dots == 2000 &&
		res.l1_ok == res.l1 && res.l1 == 2000 &&
		res.transport_ok == res.transport && res.transport == 3000 && res.transport_joint == 1000 &&
		res.hex_ok == res.hex_roundtrips && res.hex_roundtrips == 16000 &&
		res.edge_ok == res.edge_encodings && res.edge_encodings == 10 && res.zero_hex_distinct &&
		res.non_finite_refused == 3 &&
		res.witness_exact
}

join_path :: proc(dir, name: string) -> string {
	b := make([]u8, len(dir) + 1 + len(name))
	copy(b, dir)
	b[len(dir)] = '/'
	copy(b[len(dir) + 1:], name)
	return string(b)
}

run_m3 :: proc(res: ^M3_Result, out_dir: string) {
	res^ = {}
	rng := Rng{M3_SEED}
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	{
		context.allocator = mem.tracking_allocator(&track)
		m3_bci(res, &rng)
		m3_sidecar_v2(&res.side, &rng, out_dir)
	}
	res.acct = {len(track.allocation_map), len(track.bad_free_array)}
	res.pass = res.bci_pass && res.side.pass && res.acct.leaks == 0 && res.acct.bad_frees == 0
}

// ---------------------------------------------------------------- odin test entry points

TEST_OUT_DIR :: "C:/thist-space-target/test-out"

@(test)
test_blake3_vector :: proc(t: ^testing.T) {
	// BLAKE3("") = af1349b9 f5f9a1a6 ...
	d := ph.blake3_hash(nil)
	testing.expect(t, d[0] == 0xaf && d[1] == 0x13 && d[2] == 0x49 && d[3] == 0xb9, "blake3 empty vector")
}

@(test)
test_m1_moving_forest :: proc(t: ^testing.T) {
	r := new(M1_Result)
	defer free(r)
	run_m1(r)
	testing.expect(t, r.ladder_pass, "M1 ladder")
	testing.expect(t, r.ternary_pass, "M1 ternary")
	testing.expect(t, r.reloc_pass, "M1 relocation")
	testing.expect(t, r.acct.leaks == 0, "M1 leaks")
}

@(test)
test_m2_cones_isolation :: proc(t: ^testing.T) {
	r := new(M2_Result)
	defer free(r)
	run_m2(r)
	testing.expect(t, r.cone_pass, "M2 cones")
	testing.expect(t, r.isolation_pass, "M2 isolation")
	testing.expect(t, r.acct.leaks == 0, "M2 leaks")
}

@(test)
test_m3_bci_sidecar :: proc(t: ^testing.T) {
	_ = os.make_directory_all(TEST_OUT_DIR)
	r := new(M3_Result)
	defer free(r)
	run_m3(r, TEST_OUT_DIR)
	testing.expect(t, r.bci_pass, "M3 BCI-00")
	testing.expect(t, r.side.pass, "M3 THSP02 certified sidecar")
	testing.expect(t, r.acct.leaks == 0, "M3 leaks")
}

@(test)
test_m4_warped_pathfinder :: proc(t: ^testing.T) {
	r := new(M4_Result)
	defer free(r)
	run_m4(r)
	testing.expect(t, r.pass, "M4 warped pathfinder")
	testing.expect(t, r.acct.leaks == 0, "M4 leaks")
}

@(test)
test_m4_v2_group_cells :: proc(t: ^testing.T) {
	r := new(M4V2_Result)
	defer free(r)
	run_m4_v2(r)
	testing.expect(t, r.pass, "M4-v2 group envelopes and branch-and-bound")
	testing.expect(t, r.acct.leaks == 0, "M4-v2 leaks")
}

@(test)
test_m5_distinction :: proc(t: ^testing.T) {
	r := new(M5_Result)
	defer free(r)
	run_m5(r)
	testing.expect(t, r.pass, "M5 distinction")
	testing.expect(t, r.acct.leaks == 0, "M5 leaks")
}
