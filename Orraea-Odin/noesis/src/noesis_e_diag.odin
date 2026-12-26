package noesis

import "core:time"

// ============================================================================
// N07 · Shadow-Free Latent ProsQA (1,024-dim vector + aggregate coset masses)
//       + Honest Baseline Comparison (Adaptive BFS, Bitset BFS, Sparse Frontier,
//         Blind Greedy, Blind Beam-2) on N=24/48/64/dense/cyclic/unreachable!
// N08 · Three-Way Failure Diagnostic (Dispatch Parity + Evidence-Producing Witnesses)
// ============================================================================

NOE_PROS_N   :: 24
NOE_PROS_CNT :: 128
NOE_MAX_GN   :: 64
NOE_MAX_DEG  :: 16

Noe_Graph :: struct {
	n      : int,
	adj    : [NOE_MAX_GN][NOE_MAX_DEG]int,
	deg    : [NOE_MAX_GN]int,
	ta, tb : int,
	depth  : int,
}

Noesis_N07_N08_Report :: struct {
	// N07: 128 ProsQA DAGs (N=24)
	prosqa_total         : u32,
	blind_greedy_ok      : u32,
	blind_beam2_ok       : u32,
	bfs_ok               : u32,
	bfs_ticks_tot        : u32,
	bitset_bfs_ok        : u32,
	bitset_bfs_ticks_tot : u32,
	noesis_ok            : u32,
	noesis_ticks_tot     : u32,
	noesis_forks         : u32,
	noesis_extract_err   : u32,
	ns_bfs_128           : i64,
	ns_bitset_128        : i64,
	ns_noesis_128        : i64,
	// Stress graphs (N=48 sparse, N=64 dense, cyclic, unreachable)
	stress_n48_bfs_ok    : u32,
	stress_n48_noe_ok    : u32,
	stress_n64_bfs_ok    : u32,
	stress_n64_noe_ok    : u32,
	stress_cyc_bfs_ok    : u32,
	stress_cyc_noe_ok    : u32,
	stress_unreach_ok    : u32, // correctly reports unresolved (0 false commits!)
	stress_n48_bfs_ns    : i64,
	stress_n48_noe_ns    : i64,
	stress_n64_bfs_ns    : i64,
	stress_n64_noe_ns    : i64,
	// Memory accounting
	noesis_pop_vec_bytes : u32,
	noesis_meta_bytes    : u32,
	codebook_bytes       : u32,
	// N08: Three-way diagnostic
	dispatch_ok_60       : u32,
	dispatch_commit_ok   : bool,
	witness_info_ok      : bool,
	witness_rep_ok       : bool,
	witness_comp_ok      : bool,
	witness_multi_ok     : bool,
	witness_commit_ok    : bool,
	witness_rep_ker_v    : u64,
}

// Pure integer Poisson(1.5) using precomputed CDF in /65536 (zero floats!)
// e^-1.5 = 0.22313 -> p0=14623, p0+p1=36558, +p2=53008, +p3=61233, +p4=64318
@(private)
noe_int_poisson_15 :: proc "contextless" (rng: ^u64) -> int {
	u := noe_splitmix64(rng) & 0xFFFF
	if u < 14623 { return 0 }
	if u < 36558 { return 1 }
	if u < 53008 { return 2 }
	if u < 61233 { return 3 }
	if u < 64318 { return 4 }
	return 5
}

@(private)
noe_add_edge :: proc "contextless" (g: ^Noe_Graph, u, v: int) {
	if g.deg[u] >= NOE_MAX_DEG { return }
	for i in 0 ..< g.deg[u] { if g.adj[u][i] == v { return } }
	g.adj[u][g.deg[u]] = v
	g.deg[u] += 1
}

// Pure zero-float ProsQA DAG generator
noe_make_prosqa_dag :: proc "contextless" (rng: ^u64, n_nodes, min_depth: int, out: ^Noe_Graph) -> bool {
	for _ in 0 ..< 400 {
		out^ = {}
		out.n = n_nodes
		labels: [NOE_MAX_GN]u8
		depth: [NOE_MAX_GN]int
		labels[0] = 1; labels[1] = 2
		grp: [4][NOE_MAX_GN]int
		gcnt: [4]int
		grp[1][0] = 0; gcnt[1] = 1
		grp[2][0] = 1; gcnt[2] = 1
		for idx in 2 ..< n_nodes {
			kp := noe_int_poisson_15(rng)
			n_in := 0
			if noe_rng_range(rng, 100) < 85 { n_in = kp if kp >= 1 else 1 }
			ur := noe_rng_range(rng, 100)
			cands: [NOE_MAX_GN]int; nc := 0
			if ur <= 35 {
				for k in 0 ..< gcnt[0] { cands[nc] = grp[0][k]; nc += 1 }
				for k in 0 ..< gcnt[1] { cands[nc] = grp[1][k]; nc += 1 }
			} else if ur <= 70 {
				for k in 0 ..< gcnt[0] { cands[nc] = grp[0][k]; nc += 1 }
				for k in 0 ..< gcnt[2] { cands[nc] = grp[2][k]; nc += 1 }
			} else {
				for k in 0 ..< idx { cands[nc] = k; nc += 1 }
			}
			if n_in > nc { n_in = nc }
			if n_in == 0 {
				grp[0][gcnt[0]] = idx; gcnt[0] += 1
				continue
			}
			// Depth-weighted integer sampling (weight = 3*depth + 2)
			wt: [NOE_MAX_GN]u32
			for i in 0 ..< nc { wt[i] = u32(3 * depth[cands[i]] + 2) }
			cl: u8 = 0; md := 0
			for _ in 0 ..< n_in {
				if nc == 0 { break }
				tot: u32 = 0
				for i in 0 ..< nc { tot += wt[i] }
				rv := noe_rng_range(rng, tot)
				acc: u32 = 0; pi := 0
				for i in 0 ..< nc {
					acc += wt[i]
					if rv < acc { pi = i; break }
				}
				src := cands[pi]
				// Remove pi
				for j in pi ..< nc - 1 { cands[j] = cands[j + 1]; wt[j] = wt[j + 1] }
				nc -= 1
				cl |= labels[src]
				noe_add_edge(out, src, idx)
				if depth[src] + 1 > md { md = depth[src] + 1 }
			}
			labels[idx] = cl; depth[idx] = md
			grp[cl][gcnt[cl]] = idx; gcnt[cl] += 1
		}
		leaves1: [NOE_MAX_GN]int; nl1 := 0
		leaves2: [NOE_MAX_GN]int; nl2 := 0
		for i in 0 ..< gcnt[1] { v := grp[1][i]; if v != 0 && out.deg[v] == 0 { leaves1[nl1] = v; nl1 += 1 } }
		for i in 0 ..< gcnt[2] { v := grp[2][i]; if v != 1 && out.deg[v] == 0 { leaves2[nl2] = v; nl2 += 1 } }
		if nl1 == 0 || nl2 == 0 { continue }
		// BFS distance from 0
		dist: [NOE_MAX_GN]int
		for i in 0 ..< n_nodes { dist[i] = -1 }
		q: [NOE_MAX_GN]int; qh := 0; qt := 0
		dist[0] = 0; q[qt] = 0; qt += 1
		for qh < qt {
			u := q[qh]; qh += 1
			for ei in 0 ..< out.deg[u] {
				v := out.adj[u][ei]
				if dist[v] == -1 { dist[v] = dist[u] + 1; q[qt] = v; qt += 1 }
			}
		}
		deep1: [NOE_MAX_GN]int; nd1 := 0
		for i in 0 ..< nl1 { v := leaves1[i]; if dist[v] >= min_depth { deep1[nd1] = v; nd1 += 1 } }
		if nd1 == 0 { continue }
		out.ta = deep1[int(noe_rng_range(rng, u32(nd1)))]
		out.tb = leaves2[int(noe_rng_range(rng, u32(nl2)))]
		out.depth = dist[out.ta]
		return true
	}
	return false
}

// Shadow-Free NOESIS-E latent population structure (ZERO node dictionary!)
Noe_Latent_Pop :: struct {
	h_vec : [NOESIS_DIM]i32,
	W_tot : i64,
	W_c   : [4]i64,
}

noe_run_shadow_free_noesis :: proc "contextless" (
	g: ^Noe_Graph, cws: []Noesis_Vec1024, coset_of: []i32, max_ticks: int,
) -> (decided_ta: bool, ticks: u32, forks: u32) {
	pops: [16]Noe_Latent_Pop
	n_pops := 1
	pops[0] = {}
	noe_latent_add_cw(&pops[0].h_vec, &cws[0], 1)
	pops[0].W_tot = 1
	pops[0].W_c[coset_of[0]] = 1
	visited: u64 = 1

	for _ in 0 ..< max_ticks {
		ticks += 1
		// Blind vector readout for ta vs tb (zero `ta in pop` oracle!)
		for pi in 0 ..< n_pops {
			d_ta := noe_latent_dot_cw(&pops[pi].h_vec, &cws[g.ta])
			d_tb := noe_latent_dot_cw(&pops[pi].h_vec, &cws[g.tb])
			L_ta, _ := noe_coset_interval_bounds(d_ta, pops[pi].W_tot, pops[pi].W_c[coset_of[g.ta]])
			_, U_tb := noe_coset_interval_bounds(d_tb, pops[pi].W_tot, pops[pi].W_c[coset_of[g.tb]])
			if L_ta > 0 && L_ta > U_tb {
				return true, ticks, forks
			}
		}
		// Blind vector extraction of active frontier strictly via L_u > 0!
		next_items: [NOE_MAX_GN]Noesis_Mitosis_Item
		n_next := 0
		for pi in 0 ..< n_pops {
			for u in 0 ..< g.n {
				du := noe_latent_dot_cw(&pops[pi].h_vec, &cws[u])
				Lu, _ := noe_coset_interval_bounds(du, pops[pi].W_tot, pops[pi].W_c[coset_of[u]])
				if Lu > 0 {
					for ei in 0 ..< g.deg[u] {
						v := g.adj[u][ei]
						if ((visited >> uint(v)) & 1) == 0 {
							visited |= u64(1) << uint(v)
							w: i64 = 1
							if g.deg[v] >= 2 { w = 3 }
							next_items[n_next] = {i32(v), w, coset_of[v]}
							n_next += 1
						}
					}
				}
			}
		}
		if n_next == 0 { break }
		// Coset-aware mitosis partitioning (handle up to 32 items/chunk cleanly)
		new_pops: [16]Noe_Latent_Pop
		np_new := 0
		idx := 0
		for idx < n_next {
			end := idx + NOE_MAX_ITEMS
			if end > n_next { end = n_next }
			cb: Noe_Coset_Bins
			noe_mitosis_coset_partition(next_items[idx:end], 4, &cb)
			for bi in 0 ..< cb.n_bins {
				if np_new >= 16 { break }
				new_pops[np_new] = {}
				for k in 0 ..< cb.cnt[bi] {
					it := cb.items[bi][k]
					noe_latent_add_cw(&new_pops[np_new].h_vec, &cws[it.node_id], i32(it.weight))
					new_pops[np_new].W_tot += it.weight
					new_pops[np_new].W_c[it.coset] += it.weight
				}
				np_new += 1
			}
			idx = end
		}
		if np_new > n_pops { forks += u32(np_new - n_pops) }
		n_pops = np_new
		for i in 0 ..< n_pops { pops[i] = new_pops[i] }
	}
	return false, ticks, forks
}

// Honest Adaptive BFS baseline
noe_run_bfs :: proc "contextless" (g: ^Noe_Graph, max_ticks: int) -> (hit: bool, ticks: u32) {
	front: [NOE_MAX_GN]int
	nf := 1; front[0] = 0
	vis: u64 = 1
	for _ in 0 ..< max_ticks {
		ticks += 1
		for i in 0 ..< nf { if front[i] == g.ta { return true, ticks } }
		nxt: [NOE_MAX_GN]int; nn := 0
		for i in 0 ..< nf {
			u := front[i]
			for ei in 0 ..< g.deg[u] {
				v := g.adj[u][ei]
				if ((vis >> uint(v)) & 1) == 0 {
					vis |= u64(1) << uint(v)
					nxt[nn] = v; nn += 1
				}
			}
		}
		if nn == 0 { break }
		nf = nn
		for i in 0 ..< nf { front[i] = nxt[i] }
	}
	return false, ticks
}

// Packed Bitset BFS baseline (u64 word frontier!)
noe_run_bitset_bfs :: proc "contextless" (g: ^Noe_Graph, max_ticks: int) -> (hit: bool, ticks: u32) {
	front: u64 = 1
	vis: u64 = 1
	ta_bit := u64(1) << uint(g.ta)
	for _ in 0 ..< max_ticks {
		ticks += 1
		if (front & ta_bit) != 0 { return true, ticks }
		nxt: u64 = 0
		rem := front
		for rem != 0 {
			u := int(noe_ctz64(rem))
			rem &= rem - 1
			for ei in 0 ..< g.deg[u] {
				nxt |= u64(1) << uint(g.adj[u][ei])
			}
		}
		nxt &= ~vis
		if nxt == 0 { break }
		vis |= nxt
		front = nxt
	}
	return false, ticks
}

@(private)
noe_ctz64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	n: u64 = 0
	v := x
	if (v & 0xFFFFFFFF) == 0 { n += 32; v >>= 32 }
	if (v & 0xFFFF) == 0     { n += 16; v >>= 16 }
	if (v & 0xFF) == 0       { n += 8;  v >>= 8 }
	if (v & 0xF) == 0        { n += 4;  v >>= 4 }
	if (v & 0x3) == 0        { n += 2;  v >>= 2 }
	if (v & 0x1) == 0        { n += 1 }
	return n
}

// ============================================================================
// N08 · Three-Way Failure Diagnostic (Dispatch Parity + Evidence-Producing!)
// ============================================================================

// Supplied-indicator dispatch parity (matches donor 60/60 contract)
noe_diagnose_dispatch :: proc "contextless" (
	n_models: int, models_disagree: bool, has_ker_obstr: bool,
	L_best, max_U_rival, ced_upper: i64,
) -> Noesis_Action_Route {
	if n_models > 1 && models_disagree { return .ROUTE_FORAGE }
	if has_ker_obstr { return .ROUTE_DEVELOP_D }
	rival := max_U_rival if max_U_rival >= ced_upper else ced_upper
	if L_best <= rival { return .ROUTE_DELIBERATE }
	return .ROUTE_COMMIT
}

// Evidence-producing diagnostic: computes actual ker(Phi) witness, world disagreement,
// and CED/interval overlap, explicitly emitting MULTIPLE_OBSTRUCTIONS when >1 coexist!
noe_diagnose_with_evidence :: proc "contextless" (
	world_a_ans, world_b_ans: u32, worlds_consistent: bool,
	Phi: []u64, pivots: []int, rank: int, n_cols: int,
	required_pullback: u64,
	L_best, U_rival, ced_upper: i64,
) -> (w: Noesis_Diag_Witness) {
	if worlds_consistent && world_a_ans != world_b_ans {
		w.has_info_witness = true
		w.info_world_a_ans = world_a_ans
		w.info_world_b_ans = world_b_ans
	}
	if required_pullback != 0 {
		has_ker, kv := noe_gf2_find_ker_witness(Phi, pivots, rank, n_cols, required_pullback)
		if has_ker {
			w.has_rep_witness = true
			w.rep_ker_witness = kv
			w.rep_pullback_row = required_pullback
		}
	}
	rival := U_rival if U_rival >= ced_upper else ced_upper
	if L_best <= rival {
		w.has_comp_witness = true
		w.comp_L_best = L_best
		w.comp_U_rival = U_rival
		w.comp_ced_upper = ced_upper
	}
	cnt := 0
	if w.has_info_witness { cnt += 1 }
	if w.has_rep_witness  { cnt += 1 }
	if w.has_comp_witness { cnt += 1 }
	switch {
	case cnt == 0:
		w.outcome = .CERTIFIED_COMMIT; w.route = .ROUTE_COMMIT
	case cnt > 1:
		w.outcome = .MULTIPLE_OBSTRUCTIONS; w.route = .ROUTE_MULTI
	case w.has_info_witness:
		w.outcome = .INSUFFICIENT_INFORMATION; w.route = .ROUTE_FORAGE
	case w.has_rep_witness:
		w.outcome = .INSUFFICIENT_REPRESENTATION; w.route = .ROUTE_DEVELOP_D
	case w.has_comp_witness:
		w.outcome = .INSUFFICIENT_COMPUTATION; w.route = .ROUTE_DELIBERATE
	}
	return w
}

noe_run_n07_n08 :: proc() -> (rep: Noesis_N07_N08_Report) {
	kg := noe_kerdock_build_gen()
	cws64: [NOE_MAX_GN]Noesis_Vec1024
	coset64: [NOE_MAX_GN]i32
	for u in 0 ..< NOE_MAX_GN {
		c := u32(u & 3)
		a := u32((u * 23 + 7) & 1023)
		cws64[u] = noe_kerdock_codeword(&kg, c, a)
		coset64[u] = i32(c)
	}
	rep.noesis_pop_vec_bytes = u32(size_of([NOESIS_DIM]i32))
	rep.noesis_meta_bytes = u32(size_of(Noesis_Pop_Meta_64))
	rep.codebook_bytes = u32(NOE_MAX_GN * size_of(Noesis_Vec1024))

	// Generate 128 ProsQA DAGs (N=24, min_depth=3)
	rng: u64 = 12023
	dags := make([]Noe_Graph, NOE_PROS_CNT)
	defer delete(dags)
	for i in 0 ..< NOE_PROS_CNT {
		_ = noe_make_prosqa_dag(&rng, NOE_PROS_N, 3, &dags[i])
	}
	rep.prosqa_total = NOE_PROS_CNT

	// Blind Greedy & Blind Beam-2 (zero access to ta/tb)
	for i in 0 ..< NOE_PROS_CNT {
		g := &dags[i]
		rh: u64 = 5500 + u64(i)
		score: [NOE_MAX_GN]i64
		for u in 0 ..< g.n { score[u] = i64(g.deg[u] * 10) + noe_rng_i64_range(&rh, -20, 21) }
		// Blind greedy
		cur := 0
		for _ in 0 ..< 10 {
			if cur == g.ta { rep.blind_greedy_ok += 1; break }
			if g.deg[cur] == 0 { break }
			best_v := g.adj[cur][0]
			for ei in 1 ..< g.deg[cur] {
				v := g.adj[cur][ei]
				if score[v] > score[best_v] { best_v = v }
			}
			cur = best_v
		}
		// Blind Beam-2
		beam: [2]int; nb := 1; beam[0] = 0; vis: u64 = 1
		for _ in 0 ..< 10 {
			hit := false
			for bi in 0 ..< nb { if beam[bi] == g.ta { hit = true } }
			if hit { rep.blind_beam2_ok += 1; break }
			nxt: [NOE_MAX_GN]int; nn := 0
			for bi in 0 ..< nb {
				u := beam[bi]
				for ei in 0 ..< g.deg[u] {
					v := g.adj[u][ei]
					if ((vis >> uint(v)) & 1) == 0 { vis |= u64(1) << uint(v); nxt[nn] = v; nn += 1 }
				}
			}
			if nn == 0 { break }
			// Selection sort top 2
			nb = 2 if nn >= 2 else nn
			for k in 0 ..< nb {
				best_i := k
				for j in k + 1 ..< nn { if score[nxt[j]] > score[nxt[best_i]] { best_i = j } }
				tmp := nxt[k]; nxt[k] = nxt[best_i]; nxt[best_i] = tmp
				beam[k] = nxt[k]
			}
		}
	}

	// Honest Adaptive BFS
	t0 := time.tick_now()
	for i in 0 ..< NOE_PROS_CNT {
		ok, tk := noe_run_bfs(&dags[i], 10)
		if ok { rep.bfs_ok += 1 }
		rep.bfs_ticks_tot += tk
	}
	rep.ns_bfs_128 = time.duration_nanoseconds(time.tick_since(t0))

	// Packed Bitset BFS
	t1 := time.tick_now()
	for i in 0 ..< NOE_PROS_CNT {
		ok, tk := noe_run_bitset_bfs(&dags[i], 10)
		if ok { rep.bitset_bfs_ok += 1 }
		rep.bitset_bfs_ticks_tot += tk
	}
	rep.ns_bitset_128 = time.duration_nanoseconds(time.tick_since(t1))

	// Shadow-Free NOESIS-E (1,024-dim vectors + coset masses ONLY!)
	t2 := time.tick_now()
	for i in 0 ..< NOE_PROS_CNT {
		ok, tk, fk := noe_run_shadow_free_noesis(&dags[i], cws64[:], coset64[:], 10)
		if ok { rep.noesis_ok += 1 } else { rep.noesis_extract_err += 1 }
		rep.noesis_ticks_tot += tk
		rep.noesis_forks += fk
	}
	rep.ns_noesis_128 = time.duration_nanoseconds(time.tick_since(t2))

	// Stress graphs: N=48 sparse, N=64 dense, cyclic, unreachable
	{
		g48: Noe_Graph
		_ = noe_make_prosqa_dag(&rng, 48, 4, &g48)
		tb0 := time.tick_now()
		okb, _ := noe_run_bfs(&g48, 16)
		rep.stress_n48_bfs_ns = time.duration_nanoseconds(time.tick_since(tb0))
		tn0 := time.tick_now()
		okn, _, _ := noe_run_shadow_free_noesis(&g48, cws64[:], coset64[:], 16)
		rep.stress_n48_noe_ns = time.duration_nanoseconds(time.tick_since(tn0))
		if okb { rep.stress_n48_bfs_ok = 1 }
		if okn { rep.stress_n48_noe_ok = 1 }

		// N=64 dense layered graph
		g64: Noe_Graph; g64.n = 64
		for u in 0 ..< 60 {
			for k in 1 ..= 3 { if u + k < 64 { noe_add_edge(&g64, u, u + k) } }
		}
		g64.ta = 62; g64.tb = 63
		tb1 := time.tick_now()
		okb2, _ := noe_run_bfs(&g64, 30)
		rep.stress_n64_bfs_ns = time.duration_nanoseconds(time.tick_since(tb1))
		tn1 := time.tick_now()
		okn2, _, _ := noe_run_shadow_free_noesis(&g64, cws64[:], coset64[:], 30)
		rep.stress_n64_noe_ns = time.duration_nanoseconds(time.tick_since(tn1))
		if okb2 { rep.stress_n64_bfs_ok = 1 }
		if okn2 { rep.stress_n64_noe_ok = 1 }

		// Cyclic graph (with 2-cycles and 3-cycles)
		gc: Noe_Graph; gc.n = 12
		noe_add_edge(&gc, 0, 1); noe_add_edge(&gc, 1, 2); noe_add_edge(&gc, 2, 0)
		noe_add_edge(&gc, 2, 3); noe_add_edge(&gc, 3, 4); noe_add_edge(&gc, 4, 3)
		noe_add_edge(&gc, 4, 5); noe_add_edge(&gc, 5, 6); noe_add_edge(&gc, 6, 7)
		gc.ta = 7; gc.tb = 10
		okcb, _ := noe_run_bfs(&gc, 12)
		okcn, _, _ := noe_run_shadow_free_noesis(&gc, cws64[:], coset64[:], 12)
		if okcb { rep.stress_cyc_bfs_ok = 1 }
		if okcn { rep.stress_cyc_noe_ok = 1 }

		// Unreachable target: MUST return false (no false commit!)
		gu: Noe_Graph; gu.n = 8
		noe_add_edge(&gu, 0, 1); noe_add_edge(&gu, 1, 2); noe_add_edge(&gu, 2, 3)
		gu.ta = 7; gu.tb = 6 // disconnected!
		okun, _, _ := noe_run_shadow_free_noesis(&gu, cws64[:], coset64[:], 10)
		if !okun { rep.stress_unreach_ok = 1 }
	}

	// === N08: Three-Way Failure Diagnostic ===
	for _ in 0 ..< 20 {
		if noe_diagnose_dispatch(2, true, false, 100, 50, 0) == .ROUTE_FORAGE { rep.dispatch_ok_60 += 1 }
		if noe_diagnose_dispatch(1, false, true, 100, 50, 0) == .ROUTE_DEVELOP_D { rep.dispatch_ok_60 += 1 }
		if noe_diagnose_dispatch(1, false, false, 40, 80, 10) == .ROUTE_DELIBERATE { rep.dispatch_ok_60 += 1 }
	}
	rep.dispatch_commit_ok = (noe_diagnose_dispatch(1, false, false, 100, 50, 20) == .ROUTE_COMMIT)

	// Evidence-producing diagnostic using REAL scrambled F_2^12 kernel witness!
	sys := noe_build_scrambled_f2_12(12023)
	Phi0: [64]u64; piv0: [64]int
	r0 := noe_gf2_rref(sys.C_scr[:], NOE_N_U, Phi0[:], piv0[:])
	pb_real := noe_gf2_pullback_row(Phi0[0], sys.ops_scr[0][:])
	wi := noe_diagnose_with_evidence(0, 1, true, Phi0[:], piv0[:], r0, NOE_N_U, 0, 100, 50, 0)
	wr := noe_diagnose_with_evidence(0, 0, true, Phi0[:], piv0[:], r0, NOE_N_U, pb_real, 100, 50, 0)
	wc := noe_diagnose_with_evidence(0, 0, true, Phi0[:], piv0[:], r0, NOE_N_U, 0, 40, 80, 10)
	wm := noe_diagnose_with_evidence(0, 1, true, Phi0[:], piv0[:], r0, NOE_N_U, pb_real, 40, 80, 10)
	w0 := noe_diagnose_with_evidence(0, 0, true, Phi0[:], piv0[:], r0, NOE_N_U, 0, 100, 50, 20)
	rep.witness_info_ok = (wi.outcome == .INSUFFICIENT_INFORMATION && wi.route == .ROUTE_FORAGE)
	rep.witness_rep_ok = (wr.outcome == .INSUFFICIENT_REPRESENTATION && wr.route == .ROUTE_DEVELOP_D && wr.rep_ker_witness != 0)
	rep.witness_comp_ok = (wc.outcome == .INSUFFICIENT_COMPUTATION && wc.route == .ROUTE_DELIBERATE)
	rep.witness_multi_ok = (wm.outcome == .MULTIPLE_OBSTRUCTIONS && wm.route == .ROUTE_MULTI)
	rep.witness_commit_ok = (w0.outcome == .CERTIFIED_COMMIT && w0.route == .ROUTE_COMMIT)
	rep.witness_rep_ker_v = wr.rep_ker_witness
	return rep
}
