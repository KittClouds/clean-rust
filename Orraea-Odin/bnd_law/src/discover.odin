// Dual-Peak Multi-Grammar 1-Level Boundary Discovery (B0..B5).
// Zero floats, zero `do`, zero `/` or `%` operators, zero heap allocations.
package bnd_law

Holdout_Cert :: struct {
	ok:     bool,
	gain_S: i64,
	tot:    i64,
	dmg:    i64,
}

certify_boundary_holdout :: proc "contextless" (
	bnd: Bnd_Atom,
	xs0, xs1: []i32, ctxs: []u8, delta: []i32,
	idx_B: []int,
) -> (hc: Holdout_Cert) {
	gain_S, dmg_S, pos_S, neg_S: i64
	keep_A, dmg_A, pos_A, neg_A: i64
	for i in idx_B {
		d := i64(delta[i])
		if d == 0 { continue }
		sd := eval_boundary_signed_dist(bnd, i32(i), xs0[i], xs1[i], ctxs[i])
		if sd >= 0 {
			gain_S += d
			if d > 0 { pos_S += 1 } else { neg_S += 1; dmg_S += -d }
		} else {
			keep_A -= d
			if d < 0 { pos_A += 1 } else { neg_A += 1; dmg_A += d }
		}
	}
	n_S := pos_S + neg_S
	n_A := pos_A + neg_A
	d_S := pos_S - neg_S
	d_A := pos_A - neg_A
	ok_S := (n_S >= 5) && (gain_S > (dmg_S << 1)) && (((d_S > 0) && (d_S * d_S >= 9 * n_S)) || (neg_S == 0))
	ok_A := (n_A >= 5) && (keep_A > (dmg_A << 1)) && (((d_A > 0) && (d_A * d_A >= 9 * n_A)) || (neg_A == 0))
	hc.ok = ok_S && ok_A
	hc.gain_S = gain_S
	hc.tot = gain_S + keep_A
	hc.dmg = dmg_S + dmg_A
	return hc
}

eval_boundary_on_A :: proc "contextless" (
	bnd: Bnd_Atom,
	xs0, xs1: []i32, ctxs: []u8, delta: []i32,
	idx_A: []int,
) -> (tot: i64, dmg: i64) {
	for i in idx_A {
		d := i64(delta[i])
		if d == 0 { continue }
		sd := eval_boundary_signed_dist(bnd, i32(i), xs0[i], xs1[i], ctxs[i])
		if sd >= 0 {
			tot += d
			if d < 0 { dmg += -d }
		} else {
			tot -= d
			if d > 0 { dmg += d }
		}
	}
	return tot, dmg
}

@(private)
Pair_I32 :: struct {
	key: i32,
	val: i32,
}

@(private)
sort_pairs_i32 :: proc "contextless" (arr: []Pair_I32) {
	for i in 1 ..< len(arr) {
		cur := arr[i]
		j := i - 1
		for j >= 0 && (arr[j].key > cur.key || (arr[j].key == cur.key && arr[j].val > cur.val)) {
			arr[j + 1] = arr[j]
			j -= 1
		}
		arr[j + 1] = cur
	}
}

@(private)
sort_ints :: proc "contextless" (arr: []int) {
	for i in 1 ..< len(arr) {
		cur := arr[i]
		j := i - 1
		for j >= 0 && arr[j] > cur {
			arr[j + 1] = arr[j]
			j -= 1
		}
		arr[j + 1] = cur
	}
}

Discover_1L_Result :: struct {
	found: bool,
	bnd:   Bnd_Atom,
	score: i64,
}

// Compete all 6 boundary grammars (B0..B5) on any differential advantage vector `delta`.
discover_boundary_from_delta :: proc "contextless" (
	delta: []i32,
	xs0, xs1: []i32, ctxs: []u8,
	idx_A, idx_B: []int,
	allow_b5_circle: bool = true,
) -> (res: Discover_1L_Result) {
	if len(idx_A) < 10 || len(idx_B) < 10 || len(idx_A) > MAX_N { return res }

	consider :: #force_inline proc "contextless" (
		cand: Bnd_Atom,
		xs0, xs1: []i32, ctxs: []u8, delta: []i32,
		idx_A, idx_B: []int,
		res: ^Discover_1L_Result,
	) {
		totA, dmgA := eval_boundary_on_A(cand, xs0, xs1, ctxs, delta, idx_A)
		if totA <= 0 { return }
		hc := certify_boundary_holdout(cand, xs0, xs1, ctxs, delta, idx_B)
		if !hc.ok || hc.gain_S <= 0 { return }
		mdl := MDL_BND[cand.grammar]
		sc := ((totA + hc.tot - (dmgA + hc.dmg)) << 3) - (mdl << 3)
		if sc > 0 && (!res.found || sc > res.score) {
			res.found = true
			res.bnd = cand
			res.score = sc
		}
	}

	// B0: Axis-aligned thresholds
	for feat: i8 = 0; feat <= 1; feat += 1 {
		for d_lt: u8 = 0; d_lt <= 1; d_lt += 1 {
			for th: i32 = -7; th <= 7; th += 1 {
				consider(Bnd_Atom{grammar = BND_B0_AXIS, flag = d_lt, p0 = feat, theta = th}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
			}
		}
	}

	// B1: Dual-Peak Outlier-Proof Oblique Hyperplanes (raw L1 + sign-only!)
	pairs: [MAX_N]Pair_I32
	na := len(idx_A)
	for nrm in OBLIQUE_NORMALS {
		a_n, b_n := nrm[0], nrm[1]
		for k in 0 ..< na {
			idx := idx_A[k]
			pairs[k] = {i32(a_n) * xs0[idx] + i32(b_n) * xs1[idx], delta[idx]}
		}
		sort_pairs_i32(pairs[:na])
		suff_l1: i64 = 0
		suff_sg: i64 = 0
		b_th_l1: i32 = 0
		b_th_sg: i32 = 0
		bv_l1: i64 = -(i64(1) << 60)
		bv_sg: i64 = -(i64(1) << 60)
		for k := na - 1; k >= 1; k -= 1 {
			d := i64(pairs[k].val)
			suff_l1 += d
			suff_sg += 1 if d > 0 else (-1 if d < 0 else 0)
			if pairs[k].key != pairs[k - 1].key {
				if suff_l1 > bv_l1 { bv_l1 = suff_l1; b_th_l1 = pairs[k].key }
				if suff_sg > bv_sg { bv_sg = suff_sg; b_th_sg = pairs[k].key }
			}
		}
		if bv_l1 > 0 {
			for dth: i32 = -1; dth <= 1; dth += 1 {
				consider(Bnd_Atom{grammar = BND_B1_OBLIQUE, p0 = a_n, p1 = b_n, theta = b_th_l1 + dth}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
			}
		}
		if bv_sg > 0 && b_th_sg != b_th_l1 {
			for dth: i32 = -1; dth <= 1; dth += 1 {
				consider(Bnd_Atom{grammar = BND_B1_OBLIQUE, p0 = a_n, p1 = b_n, theta = b_th_sg + dth}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
			}
		}
	}

	// B2: Dual-Peak O(N) Temporal Changepoint
	a_sorted: [MAX_N]int
	for k in 0 ..< na { a_sorted[k] = idx_A[k] }
	sort_ints(a_sorted[:na])
	t_lo := a_sorted[0] + 4
	t_hi := a_sorted[na - 1] - 4
	if t_lo <= t_hi {
		suff_l1: i64 = 0; suff_sg: i64 = 0
		bt_ge1, bt_ge2 := -1, -1
		bv_ge1: i64 = 0; bv_ge2: i64 = 0
		for pos := na - 1; pos >= 1; pos -= 1 {
			ic := a_sorted[pos]
			d := i64(delta[ic])
			suff_l1 += d
			suff_sg += 1 if d > 0 else (-1 if d < 0 else 0)
			if suff_l1 > bv_ge1 { bv_ge1 = suff_l1; bt_ge1 = ic }
			if suff_sg >= bv_ge2 && d > 0 { bv_ge2 = suff_sg; bt_ge2 = ic }
		}
		bgs := [2]int{bt_ge1, bt_ge2}
		for bt in bgs {
			if bt > 0 {
				for dt := -2; dt <= 2; dt += 1 {
					ct := bt + dt
					if ct >= t_lo && ct <= t_hi {
						consider(Bnd_Atom{grammar = BND_B2_TEMPORAL, flag = 0, theta = i32(ct)}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
					}
				}
			}
		}
		pref_l1: i64 = 0; pref_sg: i64 = 0
		bt_lt1, bt_lt2 := -1, -1
		bv_lt1: i64 = 0; bv_lt2: i64 = 0
		for pos in 0 ..< na - 1 {
			ic := a_sorted[pos]
			d := i64(delta[ic])
			pref_l1 += d
			pref_sg += 1 if d > 0 else (-1 if d < 0 else 0)
			if pref_l1 > bv_lt1 { bv_lt1 = pref_l1; bt_lt1 = a_sorted[pos + 1] }
			if pref_sg >= bv_lt2 && d > 0 { bv_lt2 = pref_sg; bt_lt2 = a_sorted[pos + 1] }
		}
		bls := [2]int{bt_lt1, bt_lt2}
		for bt in bls {
			if bt > 0 {
				for dt := -2; dt <= 2; dt += 1 {
					ct := bt + dt
					if ct >= t_lo && ct <= t_hi {
						consider(Bnd_Atom{grammar = BND_B2_TEMPORAL, flag = 1, theta = i32(ct)}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
					}
				}
			}
		}
	}

	// B3: Fast WHT-16 Parity Cut
	hist: [16]i64
	wh: [16]i64
	for i in idx_A { hist[ctxs[i] & 15] += i64(delta[i]) }
	wht16_int(&hist, &wh)
	bm: i8 = 1
	bw: i64 = -1
	for m in 1 ..< 16 {
		aw := iabs64(wh[m])
		if aw > bw { bw = aw; bm = i8(m) }
	}
	for par: u8 = 0; par <= 1; par += 1 {
		consider(Bnd_Atom{grammar = BND_B3_PARITY, flag = par, p0 = bm}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
	}

	// B4: L1-Diamond Validity Pocket
	for c0: i8 = -2; c0 <= 2; c0 += 1 {
		for c1: i8 = -2; c1 <= 2; c1 += 1 {
			for rad: i32 = 3; rad <= 7; rad += 1 {
				consider(Bnd_Atom{grammar = BND_B4_DIAMOND, flag = 0, p0 = c0, p1 = c1, theta = rad}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
				consider(Bnd_Atom{grammar = BND_B4_DIAMOND, flag = 1, p0 = c0, p1 = c1, theta = rad}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
			}
		}
	}

	// B5: Exact Quadratic L2-Circle Pocket (zero float, zero sqrt!)
	if allow_b5_circle {
		for c0: i8 = -2; c0 <= 2; c0 += 1 {
			for c1: i8 = -2; c1 <= 2; c1 += 1 {
				for k in 0 ..< na {
					idx := idx_A[k]
					dx := xs0[idx] - i32(c0)
					dy := xs1[idx] - i32(c1)
					pairs[k] = {dx * dx + dy * dy, delta[idx]}
				}
				sort_pairs_i32(pairs[:na])
				// Outside-is-B (d2 > r_sq, suffix sum): test lower, midpoint, and upper edge of max-gain gap!
				s_out: i64 = 0
				best_lo_out: i32 = -1
				best_hi_out: i32 = -1
				bv_out: i64 = 0
				for k := na - 1; k >= 1; k -= 1 {
					s_out += i64(pairs[k].val)
					if pairs[k].key != pairs[k - 1].key && s_out > bv_out {
						bv_out = s_out
						best_lo_out = pairs[k - 1].key
						best_hi_out = pairs[k].key - 1
					}
				}
				if best_lo_out >= 4 {
					mid_out := (best_lo_out + best_hi_out) >> 1
					consider(Bnd_Atom{grammar = BND_B5_CIRCLE, flag = 0, p0 = c0, p1 = c1, theta = best_lo_out}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
					if mid_out != best_lo_out {
						consider(Bnd_Atom{grammar = BND_B5_CIRCLE, flag = 0, p0 = c0, p1 = c1, theta = mid_out}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
					}
					if best_hi_out != best_lo_out && best_hi_out != mid_out {
						consider(Bnd_Atom{grammar = BND_B5_CIRCLE, flag = 0, p0 = c0, p1 = c1, theta = best_hi_out}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
					}
				}
				// Inside-is-B (d2 <= r_sq, prefix sum): test lower, midpoint, and upper edge of max-gain gap!
				s_in: i64 = 0
				best_lo_in: i32 = -1
				best_hi_in: i32 = -1
				bv_in: i64 = 0
				for k in 0 ..< na - 1 {
					s_in += i64(pairs[k].val)
					if pairs[k].key != pairs[k + 1].key && s_in > bv_in {
						bv_in = s_in
						best_lo_in = pairs[k].key
						best_hi_in = pairs[k + 1].key - 1
					}
				}
				if best_lo_in >= 4 {
					mid_in := (best_lo_in + best_hi_in) >> 1
					consider(Bnd_Atom{grammar = BND_B5_CIRCLE, flag = 1, p0 = c0, p1 = c1, theta = best_lo_in}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
					if mid_in != best_lo_in {
						consider(Bnd_Atom{grammar = BND_B5_CIRCLE, flag = 1, p0 = c0, p1 = c1, theta = mid_in}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
					}
					if best_hi_in != best_lo_in && best_hi_in != mid_in {
						consider(Bnd_Atom{grammar = BND_B5_CIRCLE, flag = 1, p0 = c0, p1 = c1, theta = best_hi_in}, xs0, xs1, ctxs, delta, idx_A, idx_B, &res)
					}
				}
			}
		}
	}
	return res
}

discover_boundary_1level :: proc "contextless" (
	law_A, law_B: Law_Atom,
	xs0, xs1: []i32, ctxs: []u8, ys: []i32,
	idx_A, idx_B: []int,
	allow_b5_circle: bool = true,
) -> Discover_1L_Result {
	delta: [MAX_N]i32
	n := len(ys)
	if n > MAX_N { return {} }
	compute_diff_adv(law_A, law_B, xs0, xs1, ctxs, ys, delta[:n])
	return discover_boundary_from_delta(delta[:n], xs0, xs1, ctxs, idx_A, idx_B, allow_b5_circle)
}
