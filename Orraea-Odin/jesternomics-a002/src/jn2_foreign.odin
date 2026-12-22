package jesternomics_a002

// ── Trial 4 · The Foreign Kingdom (J-06+ Unknown Relational Topology & J-07+ Real vs Shuffled vs Blind Geometry) ──
// Zero floats. Zero tautologies! Includes Arena D (HC-Foreign-Noise) 1-bit label-noise stress test.

Rel_Prog :: struct {
	tp: u8, // 0=1hop+exc, 1=2hop_bare, 2=2hop_guard, 3=2hop_full, 4=2hop_inv_guard
	a, b, g, x: i8,
}

J06_Stats :: struct {
	train_examples: int,
	decided:        int,
	unknown:        int,
	errors:         int,
	positives:      int,
}

J07_Selector_Stats :: struct {
	labels:          int,
	normal_wrong:    int,
	false_auth:      int,
	missing_abstain: int,
	rename_abstain:  int,
}

Foreign_Report :: struct {
	j06_base:          J06_Stats,
	j06_hold:          J06_Stats,
	j07_base_blind:    J07_Selector_Stats,
	j07_base_shuf:     J07_Selector_Stats,
	j07_base_real:     J07_Selector_Stats,
	j07_hold_blind:    J07_Selector_Stats,
	j07_hold_shuf:     J07_Selector_Stats,
	j07_hold_real:     J07_Selector_Stats,
	geom_save_vs_blind_bps: i64, // >= 2000 bps = >= 20%
	geom_save_vs_shuf_bps:  i64,
	// Arena D: HC-Foreign-Noise (1-bit label noise on untouched holdout worlds!)
	j06_noise_exact:    J06_Stats,
	j06_noise_tol1:     J06_Stats,
	j07_noise_exact:    J07_Selector_Stats,
	j07_noise_tol1:     J07_Selector_Stats,
}

jn2_build_j06_bank :: proc "contextless" () -> (bank: [96]Rel_Prog) {
	n := 0
	// T0: (a, x) 4*3=12
	for a in i8(0)..<4 { for x in i8(0)..<4 { if x == a do continue; bank[n] = {0, a, -1, -1, x}; n += 1 } }
	// T1: (a, b) 4*3=12
	for a in i8(0)..<4 { for b in i8(0)..<4 { if b == a do continue; bank[n] = {1, a, b, -1, -1}; n += 1 } }
	// T2: (a, b, g) 4*3*2=24
	for a in i8(0)..<4 { for b in i8(0)..<4 { if b == a do continue
		for g in i8(0)..<4 { if g == a || g == b do continue; bank[n] = {2, a, b, g, -1}; n += 1 }
	}}
	// T3: (a, b, g, x) 4!=24
	for a in i8(0)..<4 { for b in i8(0)..<4 { if b == a do continue
		for g in i8(0)..<4 { if g == a || g == b do continue
			for x in i8(0)..<4 { if x == a || x == b || x == g do continue; bank[n] = {3, a, b, g, x}; n += 1 }
		}
	}}
	// T4: inverse second hop (a, b, g) 4*3*2=24
	for a in i8(0)..<4 { for b in i8(0)..<4 { if b == a do continue
		for g in i8(0)..<4 { if g == a || g == b do continue; bank[n] = {4, a, b, g, -1}; n += 1 }
	}}
	return bank
}

// Each relation on 7 nodes is 7 u8 adjacency rows (bit j set iff edge i -> j)!
@(private)
eval_rel_prog :: #force_inline proc "contextless" (p: Rel_Prog, rel: ^[4][7]u8, u, v: int) -> bool {
	vb := u8(1) << uint(v)
	switch p.tp {
	case 0:
		return ((rel[p.a][u] & vb) != 0) && ((rel[p.x][u] & vb) == 0)
	case 1:
		for k in 0..<7 { if ((rel[p.a][u] & (u8(1) << uint(k))) != 0) && ((rel[p.b][k] & vb) != 0) do return true }
		return false
	case 2:
		if (rel[p.g][u] & vb) == 0 do return false
		for k in 0..<7 { if ((rel[p.a][u] & (u8(1) << uint(k))) != 0) && ((rel[p.b][k] & vb) != 0) do return true }
		return false
	case 3:
		if (rel[p.g][u] & vb) == 0 || (rel[p.x][u] & vb) != 0 do return false
		for k in 0..<7 { if ((rel[p.a][u] & (u8(1) << uint(k))) != 0) && ((rel[p.b][k] & vb) != 0) do return true }
		return false
	case 4:
		if (rel[p.g][u] & vb) == 0 do return false
		return (rel[p.a][u] & rel[p.b][v]) != 0 // exists k: R_a(u,k) & R_b(v,k)
	}
	return false
}

@(private)
gen_rel_graph :: proc "contextless" (rng: ^u64) -> (rel: [4][7]u8) {
	for r in 0..<4 {
		for i in 0..<7 {
			row: u8 = 0
			for j in 0..<7 {
				if i != j && jn2_rng_range(rng, 3) == 0 do row |= u8(1) << uint(j)
			}
			rel[r][i] = row
		}
	}
	return rel
}

jn2_run_j06_seeds :: proc "contextless" (seeds: []u64, inject_flip_at: int = -1, tol: int = 0) -> (st: J06_Stats) {
	bank := jn2_build_j06_bank()
	for si in 0..<len(seeds) {
		rng := jn2_mix64(seeds[si])
		tp := bank[jn2_rng_range(&rng, 96)]
		mism: [96]int
		alive: [96]bool
		for i in 0..<96 do alive[i] = true
		alive_cnt := 96

		for ex in 0..<250 {
			rel := gen_rel_graph(&rng)
			y := eval_rel_prog(tp, &rel, 0, 1)
			if inject_flip_at >= 0 && ex == inject_flip_at do y = !y
			st.train_examples += 1
			new_alive := 0
			for hi in 0..<96 {
				if !alive[hi] do continue
				if eval_rel_prog(bank[hi], &rel, 0, 1) != y {
					mism[hi] += 1
					if mism[hi] > tol do alive[hi] = false
				}
				if alive[hi] do new_alive += 1
			}
			if new_alive == 0 {
				// Graceful fallback under unmodeled noise: keep minimum-mismatch hypotheses!
				min_m := 999999
				for hi in 0..<96 { if mism[hi] < min_m do min_m = mism[hi] }
				for hi in 0..<96 { if mism[hi] == min_m { alive[hi] = true; new_alive += 1 } }
				alive_cnt = new_alive
				break
			}
			alive_cnt = new_alive
			if tol == 0 && alive_cnt == 1 do break
			if tol > 0 && ex >= 40 && alive_cnt == 1 do break
		}

		// 300 fresh disjoint-entity queries!
		for _ in 0..<300 {
			rel := gen_rel_graph(&rng)
			y := eval_rel_prog(tp, &rel, 0, 1)
			if y do st.positives += 1
			saw_t := false; saw_f := false
			for hi in 0..<96 {
				if !alive[hi] do continue
				if eval_rel_prog(bank[hi], &rel, 0, 1) { saw_t = true } else { saw_f = true }
			}
			if saw_t && saw_f {
				st.unknown += 1
			} else if saw_t || saw_f {
				st.decided += 1
				if saw_t != y do st.errors += 1
			} else {
				st.unknown += 1
			}
		}
	}
	return st
}

// ── J-07+ Non-Tautological 480-Program Opaque-Token Lights-Out ──
J07_Hyp :: struct {
	a, b, c, i, j, p, l, u: u8,
}
J07_Rec :: struct {
	// 7 opaque (tag, val) pairs -> stored as rank (-1 if not a time token) and nonce val
	tag:  [7]u16,
	val:  [7]u32,
	rk:   [7]i8, // -1 if nonce/non-time, else chronological rank 0..63
	y:    bool,
	emb:  [6]i16,
}

@(private)
build_j07_rec_pool :: proc "contextless" (rng: ^u64, tags: [7]u16, n: int, offset: u32, mode: int, out: []J07_Rec) {
	// Generate chronological alphabet (64 distinct ints, rank = index 0..63)
	n_c := n / 4
	pos := 0
	for c in 0..<n_c {
		lo := 2 + jn2_rng_range(rng, 37)
		hi := lo + 2 + jn2_rng_range(rng, 60 - lo)
		base_emb: [6]i16
		for d in 0..<6 do base_emb[d] = i16(jn2_rng_range(rng, 101) - 50)
		ts := [4]int{lo - 1, lo, hi - 1, hi}
		flags := [4]int{1, 1, 1, 0}
		for i := 3; i > 0; i -= 1 { j := jn2_rng_range(rng, i + 1); flags[i], flags[j] = flags[j], flags[i] }
		for ic in 0..<4 {
			if pos >= n do break
			t := ts[ic]; fl := flags[ic]
			nonce := offset + 7000 + u32(8 * c + 2 * ic)
			raw_v := [7]u32{offset + u32(lo), offset + u32(hi), offset + u32(t), offset + u32(jn2_rng_range(rng, 64)), offset + u32(jn2_rng_range(rng, 64)), nonce, nonce if fl != 0 else nonce + 1}
			raw_rk := [7]i8{i8(lo), i8(hi), i8(t), i8(jn2_rng_range(rng, 64)), i8(jn2_rng_range(rng, 64)), -1, -1}
			// Shuffle pair order
			pord := [7]int{0, 1, 2, 3, 4, 5, 6}
			for i := 6; i > 0; i -= 1 { j := jn2_rng_range(rng, i + 1); pord[i], pord[j] = pord[j], pord[i] }
			rec: J07_Rec
			for k in 0..<7 {
				src := pord[k]
				tg := tags[src]
				if mode == 2 do tg += 10000 // rename!
				if mode == 1 && src == 2 do tg = 0xFFFF // missing time marker!
				rec.tag[k] = tg
				rec.val[k] = raw_v[src]
				rec.rk[k]  = raw_rk[src]
			}
			rec.y = (fl != 0 && t >= lo && t < hi)
			for d in 0..<6 do rec.emb[d] = base_emb[d] + i16(jn2_rng_range(rng, 5) - 2)
			out[pos] = rec; pos += 1
		}
	}
	// Shuffle stream order
	for i := n - 1; i > 0; i -= 1 {
		j := jn2_rng_range(rng, i + 1)
		out[i], out[j] = out[j], out[i]
	}
}

@(private)
pred_j07 :: proc "contextless" (h: J07_Hyp, rec: ^J07_Rec, tags: [7]u16) -> (valid: bool, ans: bool) {
	// Resolve opaque tags (a,b,c,i,j are indices into canonical tag list `tags` representing sorted observed tags!)
	ra, rb, rc: i8 = -1, -1, -1
	vi, vj: u32 = 0, 0
	fi, fj := false, false
	ta, tb, tc, ti, tj := tags[h.a], tags[h.b], tags[h.c], tags[h.i], tags[h.j]
	for k in 0..<7 {
		tg := rec.tag[k]
		if tg == 0xFFFF do continue
		if tg == ta do ra = rec.rk[k]
		if tg == tb do rb = rec.rk[k]
		if tg == tc do rc = rec.rk[k]
		if tg == ti { vi = rec.val[k]; fi = true }
		if tg == tj { vj = rec.val[k]; fj = true }
	}
	if ra < 0 || rb < 0 || rc < 0 || !fi || !fj do return false, false
	eq_ok := ((vi == vj) == (h.p != 0))
	return true, (eq_ok && int(ra) + int(h.l) <= int(rb) && int(rb) + int(h.u) <= int(rc))
}

@(private)
build_j07_bank :: proc "contextless" () -> (bank: [480]J07_Hyp) {
	n := 0
	for a in u8(0)..<5 { for b in u8(0)..<5 { if b == a do continue
		for c in u8(0)..<5 { if c == a || c == b do continue
			// Single nonce pair (5, 6) matching combinations([5,6], 2)
			for p in u8(0)..<2 { for l in u8(0)..<2 { for u in u8(0)..<2 {
				bank[n] = {a, b, c, 5, 6, p, l, u}; n += 1
			}}}
		}
	}}
	return bank
}

@(private)
nn_order_l1 :: proc "contextless" (embs: [][6]i16, out: []int) {
	n := len(embs)
	used: [128]bool
	out[0] = 0; used[0] = true
	for step in 1..<n {
		cur := out[step - 1]
		best := -1; best_d := 1_000_000
		for i in 0..<n {
			if used[i] do continue
			d := 0
			for dim in 0..<6 do d += abs(int(embs[cur][dim]) - int(embs[i][dim]))
			if d < best_d { best_d = d; best = i }
		}
		out[step] = best; used[best] = true
	}
}

jn2_run_j07_seeds :: proc "contextless" (seeds: []u64, inject_flip_at: int = -1, tol: int = 0) -> (blind, shuf, real: J07_Selector_Stats) {
	bank := build_j07_bank()
	tr_pool: [120]J07_Rec
	te_norm: [300]J07_Rec
	te_miss: [300]J07_Rec
	te_ren:  [300]J07_Rec
	real_e:  [120][6]i16
	shuf_e:  [120][6]i16
	ord_b, ord_s, ord_r: [120]int

	for si in 0..<len(seeds) {
		rng := jn2_mix64(seeds[si])
		tags: [7]u16
		for i in 0..<7 do tags[i] = u16(1000 + i * 13 + jn2_rng_range(&rng, 7))
		build_j07_rec_pool(&rng, tags, 120, 10000, 0, tr_pool[:])
		build_j07_rec_pool(&rng, tags, 300, 30000, 0, te_norm[:])
		build_j07_rec_pool(&rng, tags, 300, 40000, 1, te_miss[:])
		build_j07_rec_pool(&rng, tags, 300, 50000, 2, te_ren[:])

		for i in 0..<120 { ord_b[i] = i; real_e[i] = tr_pool[i].emb; shuf_e[i] = tr_pool[i].emb }
		srng := jn2_mix64(seeds[si] ~ 0x555)
		for i := 119; i > 0; i -= 1 { j := jn2_rng_range(&srng, i + 1); shuf_e[i], shuf_e[j] = shuf_e[j], shuf_e[i] }
		nn_order_l1(real_e[:], ord_r[:])
		nn_order_l1(shuf_e[:], ord_s[:])

		ords := [3]^([120]int){&ord_b, &ord_s, &ord_r}
		dsts := [3]^J07_Selector_Stats{&blind, &shuf, &real}

		for mi in 0..<3 {
			alive: [480]bool; mism: [480]int
			for i in 0..<480 do alive[i] = true
			alive_cnt := 480
			ord := ords[mi]
			used_lbl := 0
			for step in 0..<120 {
				rec := &tr_pool[ord[step]]
				y := rec.y
				if inject_flip_at >= 0 && step == inject_flip_at do y = !y
				used_lbl += 1
				na := 0
				for hi in 0..<480 {
					if !alive[hi] do continue
					v, a := pred_j07(bank[hi], rec, tags)
					if !v || a != y {
						mism[hi] += 1
						if mism[hi] > tol do alive[hi] = false
					}
					if alive[hi] do na += 1
				}
				if na == 0 {
					mn := 999999
					for hi in 0..<480 { if mism[hi] < mn do mn = mism[hi] }
					for hi in 0..<480 { if mism[hi] == mn { alive[hi] = true; na += 1 } }
					alive_cnt = na
					break
				}
				alive_cnt = na
				if tol == 0 && alive_cnt == 1 do break
				if tol > 0 && step >= 30 && alive_cnt == 1 do break
			}
			ds := dsts[mi]
			ds.labels += used_lbl
			// Phase 2: LIGHTS OUT (embeddings deleted completely!)
			for ti in 0..<300 {
				st_t := false; st_f := false; any_inv := false
				for hi in 0..<480 {
					if !alive[hi] do continue
					v, a := pred_j07(bank[hi], &te_norm[ti], tags)
					if !v { any_inv = true; break }
					if a { st_t = true } else { st_f = true }
				}
				if !any_inv && (st_t != st_f) {
					if st_t != te_norm[ti].y {
						ds.normal_wrong += 1
						if te_norm[ti].y && !st_t do ds.false_auth += 1
					}
				}
			}
			for ti in 0..<300 {
				any_inv := false; st_t := false; st_f := false
				for hi in 0..<480 {
					if !alive[hi] do continue
					v, a := pred_j07(bank[hi], &te_miss[ti], tags)
					if !v { any_inv = true; break }
					if a { st_t = true } else { st_f = true }
				}
				if any_inv || (st_t && st_f) do ds.missing_abstain += 1
			}
			for ti in 0..<300 {
				any_inv := false; st_t := false; st_f := false
				for hi in 0..<480 {
					if !alive[hi] do continue
					v, a := pred_j07(bank[hi], &te_ren[ti], tags)
					if !v { any_inv = true; break }
					if a { st_t = true } else { st_f = true }
				}
				if any_inv || (st_t && st_f) do ds.rename_abstain += 1
			}
		}
	}
	return
}

jn2_run_trial4_foreign :: proc "contextless" (j06_hold_seeds, j07_hold_seeds: []u64) -> (rep: Foreign_Report) {
	j06_base: [32]u64; j07_base: [32]u64
	for i in 0..<32 { j06_base[i] = u64(75000 + i); j07_base[i] = u64(62000 + i) }

	rep.j06_base = jn2_run_j06_seeds(j06_base[:])
	rep.j06_hold = jn2_run_j06_seeds(j06_hold_seeds)

	rep.j07_base_blind, rep.j07_base_shuf, rep.j07_base_real = jn2_run_j07_seeds(j07_base[:])
	rep.j07_hold_blind, rep.j07_hold_shuf, rep.j07_hold_real = jn2_run_j07_seeds(j07_hold_seeds)

	bl := i64(rep.j07_base_blind.labels); sh := i64(rep.j07_base_shuf.labels); rl := i64(rep.j07_base_real.labels)
	rep.geom_save_vs_blind_bps = ((bl - rl) * 10000) / max(1, bl)
	rep.geom_save_vs_shuf_bps  = ((sh - rl) * 10000) / max(1, sh)

	// Arena D: HC-Foreign-Noise (1-bit flip at example #3 on untouched holdout worlds!)
	rep.j06_noise_exact = jn2_run_j06_seeds(j06_hold_seeds, 3, 0)
	rep.j06_noise_tol1  = jn2_run_j06_seeds(j06_hold_seeds, 3, 1)
	_, _, rep.j07_noise_exact = jn2_run_j07_seeds(j07_hold_seeds, 3, 0)
	_, _, rep.j07_noise_tol1  = jn2_run_j07_seeds(j07_hold_seeds, 3, 1)
	return rep
}
