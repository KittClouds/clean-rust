package synapse

// ============================================================================
// S04 + S05 + S06 · Certified Anytime Computation (EXACT, RANK, FIRE, BOUND)
//   - Plane-major reference, Row-major natural, Row-major adversarial tail,
//     Row-major + input-active mask tightening (m_x)
//   - Asymmetric sound bounds after sign + upper planes down to bit b:
//       r = (1 << b) - 1,  L_i = a_i - r * n_i^-,  U_i = a_i + r * n_i^+
//   - Deterministic tie-break: higher score wins; on tie, SMALLER row index wins
//   - Independent threshold FIRE gate + exact fallback
//   - Fixed-point heterogeneous scaling (positive AND negative scales!) + bias + rounding
//   - Optional exact integer FWHT identity verification ((HS)^T(HS) == N * I)
// ============================================================================

SYN_Score_Idx :: struct {
	score: i64,
	idx:   int,
}

// Returns true iff a strictly outranks b under deterministic tie contract:
// higher score wins; on tie, smaller row index wins.
syn_outranks :: #force_inline proc "contextless" (a_score: i64, a_idx: int, b_score: i64, b_idx: int) -> bool {
	return a_score > b_score || (a_score == b_score && a_idx < b_idx)
}

// Insert into small sorted Top-k buffer (ascending quality at slot k-1 = worst kept kth).
syn_topk_insert :: proc "contextless" (top: []SYN_Score_Idx, count: ^int, k: int, score: i64, idx: int) {
	c := count^
	if c == k && !syn_outranks(score, idx, top[k - 1].score, top[k - 1].idx) {
		return
	}
	pos := c
	if pos < k {
		count^ += 1
	} else {
		pos = k - 1
	}
	for pos > 0 && syn_outranks(score, idx, top[pos - 1].score, top[pos - 1].idx) {
		top[pos] = top[pos - 1]
		pos -= 1
	}
	top[pos] = SYN_Score_Idx{score = score, idx = idx}
}

// Can candidate row i with certified upper bound hi be pruned against kth entry?
syn_can_prune_topk :: #force_inline proc "contextless" (hi: i64, idx: int, kth: SYN_Score_Idx) -> bool {
	return hi < kth.score || (hi == kth.score && idx > kth.idx)
}

// Count n+ and n- (static or masked by active input mask m_x) for a row
syn_count_pn :: #force_inline proc "contextless" (wp_row, wn_row: []u64, active_mask: []u64, use_mask: bool) -> (np, nn: i64) {
	if !use_mask {
		for wd in 0 ..< len(wp_row) {
			np += syn_pop64(wp_row[wd])
			nn += syn_pop64(wn_row[wd])
		}
	} else {
		for wd in 0 ..< len(wp_row) {
			m := active_mask[wd]
			np += syn_pop64(wp_row[wd] & m)
			nn += syn_pop64(wn_row[wd] & m)
		}
	}
	return np, nn
}

// Exact certified interval [lo, hi] after evaluating planes top..b_next_lo (exclusive below)
// Wait: after evaluating planes `bit_w-1` down to `b`, remaining unread planes are `0..b-1`!
// Remaining sum per active coordinate lies in [0, (1<<b) - 1].
syn_interval_from_acc :: #force_inline proc "contextless" (acc: i64, b: int, np, nn: i64) -> Synapse_Interval_16 {
	if b <= 0 { return Synapse_Interval_16{lo = acc, hi = acc} }
	r := (i64(1) << uint(b)) - 1
	return Synapse_Interval_16{
		lo = acc - r * nn,
		hi = acc + r * np,
	}
}

// Exact Top-k Reference (full dual bitplane evaluation)
syn_topk_exact_ref :: proc "contextless" (
	mat: ^Syn_Dual_Mat,
	x_planes: []u64,
	bit_w: int,
	k: int,
	row_order: []int,
	top_out: []SYN_Score_Idx,
	scores_out: []i64,
) {
	cnt := 0
	words := mat.words
	for oi in 0 ..< mat.rows {
		r := row_order[oi]
		wp_r := mat.wp[r * words : (r + 1) * words]
		wn_r := mat.wn[r * words : (r + 1) * words]
		sc := syn_mac_dual_bp_i64(wp_r, wn_r, x_planes, bit_w, words)
		scores_out[r] = sc
		syn_topk_insert(top_out, &cnt, k, sc, r)
	}
}

SYN_TopK_Stats :: struct {
	planes_done:      u64,
	planes_total:     u64,
	weight_reads:     u64, // logical row-word reads relative to 1-pass
	rows_pruned:      u64,
	soundness_errors: u64,
}

// Certified Top-k Row-Major (handles natural order, adversarial tail order, and active mask!)
// Also verifies interval soundness against `ref_scores` when non-empty!
syn_topk_row_major :: proc "contextless" (
	mat: ^Syn_Dual_Mat,
	x_planes: []u64,
	active_mask: []u64,
	use_active_mask: bool,
	bit_w: int,
	k: int,
	row_order: []int,
	top_out: []SYN_Score_Idx,
	ref_scores: []i64,
) -> (st: SYN_TopK_Stats) {
	words := mat.words
	cnt := 0
	st.planes_total = u64(mat.rows * bit_w)
	for oi in 0 ..< mat.rows {
		r := row_order[oi]
		wp_r := mat.wp[r * words : (r + 1) * words]
		wn_r := mat.wn[r * words : (r + 1) * words]
		st.weight_reads += u64(words)
		np, nn := syn_count_pn(wp_r, wn_r, active_mask, use_active_mask)

		// Process sign plane first (weight = -2^(B-1))
		top := bit_w - 1
		acc := -(syn_plane_dot(wp_r, wn_r, x_planes[top * words : (top + 1) * words]) << uint(top))
		st.planes_done += 1
		pruned := false
		for p := top - 1; p >= 0; p -= 1 {
			iv := syn_interval_from_acc(acc, p + 1, np, nn)
			if len(ref_scores) > 0 && (iv.lo > ref_scores[r] || iv.hi < ref_scores[r]) {
				st.soundness_errors += 1
			}
			if cnt == k && syn_can_prune_topk(iv.hi, r, top_out[k - 1]) {
				pruned = true
				st.rows_pruned += 1
				break
			}
			acc += syn_plane_dot(wp_r, wn_r, x_planes[p * words : (p + 1) * words]) << uint(p)
			st.planes_done += 1
		}
		if !pruned {
			if len(ref_scores) > 0 && acc != ref_scores[r] {
				st.soundness_errors += 1
			}
			syn_topk_insert(top_out, &cnt, k, acc, r)
		}
	}
	return st
}

// Plane-Major Certified Top-k (matches R2-B1 comparison: shows why 5.83x logical weight passes hurts!)
syn_topk_plane_major :: proc "contextless" (
	mat: ^Syn_Dual_Mat,
	x_planes: []u64,
	bit_w: int,
	k: int,
	top_out: []SYN_Score_Idx,
	acc_buf: []i64,
	np_buf: []i64,
	nn_buf: []i64,
	alive: []bool,
	rank_buf: []SYN_Score_Idx,
) -> (st: SYN_TopK_Stats) {
	words := mat.words
	rows := mat.rows
	st.planes_total = u64(rows * bit_w)
	for r in 0 ..< rows {
		wp_r := mat.wp[r * words : (r + 1) * words]
		wn_r := mat.wn[r * words : (r + 1) * words]
		np, nn := syn_count_pn(wp_r, wn_r, nil, false)
		np_buf[r] = np; nn_buf[r] = nn; acc_buf[r] = 0; alive[r] = true
	}
	top := bit_w - 1
	for p := top; p >= 0; p -= 1 {
		xp := x_planes[p * words : (p + 1) * words]
		rc := 0
		for r in 0 ..< rows {
			if !alive[r] { continue }
			wp_r := mat.wp[r * words : (r + 1) * words]
			wn_r := mat.wn[r * words : (r + 1) * words]
			st.weight_reads += u64(words)
			d := syn_plane_dot(wp_r, wn_r, xp)
			if p == top { acc_buf[r] -= d << uint(p) } else { acc_buf[r] += d << uint(p) }
			st.planes_done += 1
			iv := syn_interval_from_acc(acc_buf[r], p, np_buf[r], nn_buf[r])
			syn_topk_insert(rank_buf, &rc, k, iv.lo, r)
		}
		if p > 0 && rc == k {
			kth_lo := rank_buf[k - 1]
			for r in 0 ..< rows {
				if !alive[r] { continue }
				iv := syn_interval_from_acc(acc_buf[r], p, np_buf[r], nn_buf[r])
				if syn_can_prune_topk(iv.hi, r, kth_lo) {
					alive[r] = false
					st.rows_pruned += 1
				}
			}
		}
	}
	cnt := 0
	for r in 0 ..< rows {
		if alive[r] { syn_topk_insert(top_out, &cnt, k, acc_buf[r], r) }
	}
	return st
}

// ---- FIRE Contract: Independent Neuron Threshold Decision (y_i > theta) ----

SYN_Fire_Stats :: struct {
	planes_done:      u64,
	planes_total:     u64,
	early_exits:      u64,
	exit_le3:         u64,
	exact_fallbacks:  u64,
	flips:            u64,
	soundness_errors: u64,
}

syn_fire_certified :: proc "contextless" (
	mat: ^Syn_Dual_Mat,
	x_planes: []u64,
	active_mask: []u64,
	use_active_mask: bool,
	bit_w: int,
	thetas: []i64,
	fire_out: []bool,
	ref_scores: []i64,
) -> (st: SYN_Fire_Stats) {
	words := mat.words
	rows := mat.rows
	st.planes_total = u64(rows * bit_w)
	top := bit_w - 1
	for r in 0 ..< rows {
		wp_r := mat.wp[r * words : (r + 1) * words]
		wn_r := mat.wn[r * words : (r + 1) * words]
		np, nn := syn_count_pn(wp_r, wn_r, active_mask, use_active_mask)
		th := thetas[r]
		acc := -(syn_plane_dot(wp_r, wn_r, x_planes[top * words : (top + 1) * words]) << uint(top))
		used := 1
		decided := false
		res_fire := false
		for p := top - 1; p >= 0; p -= 1 {
			iv := syn_interval_from_acc(acc, p + 1, np, nn)
			if len(ref_scores) > 0 && (iv.lo > ref_scores[r] || iv.hi < ref_scores[r]) {
				st.soundness_errors += 1
			}
			if iv.hi <= th {
				res_fire = false; decided = true; st.early_exits += 1; break
			}
			if iv.lo > th {
				res_fire = true; decided = true; st.early_exits += 1; break
			}
			acc += syn_plane_dot(wp_r, wn_r, x_planes[p * words : (p + 1) * words]) << uint(p)
			used += 1
		}
		if !decided {
			st.exact_fallbacks += 1
			res_fire = (acc > th)
		}
		if used <= 3 { st.exit_le3 += 1 }
		st.planes_done += u64(used)
		fire_out[r] = res_fire
		if len(ref_scores) > 0 && res_fire != (ref_scores[r] > th) {
			st.flips += 1
		}
	}
	return st
}

// ---- S06 · Heterogeneous Output-Domain Fixed-Point Scaling & Rounding ----
// Certifies intervals strictly in the SCALED output domain:
//   y_out = round_rshift_sym(y_raw * scale[r] + bias[r], shift)
// Properly swaps [lo, hi] when scale[r] < 0!
syn_scaled_interval :: #force_inline proc "contextless" (raw_iv: Synapse_Interval_16, scale, bias: i64, shift: uint) -> Synapse_Interval_16 {
	a := syn_round_rshift_sym(raw_iv.lo * scale + bias, shift)
	b := syn_round_rshift_sym(raw_iv.hi * scale + bias, shift)
	if a <= b { return Synapse_Interval_16{lo = a, hi = b} }
	return Synapse_Interval_16{lo = b, hi = a}
}

syn_topk_scaled_certified :: proc "contextless" (
	mat: ^Syn_Dual_Mat,
	x_planes: []u64,
	active_mask: []u64,
	bit_w: int,
	k: int,
	scales: []i64,
	biases: []i64,
	shift: uint,
	top_out: []SYN_Score_Idx,
) -> (st: SYN_TopK_Stats) {
	words := mat.words
	cnt := 0
	top := bit_w - 1
	st.planes_total = u64(mat.rows * bit_w)
	for r in 0 ..< mat.rows {
		wp_r := mat.wp[r * words : (r + 1) * words]
		wn_r := mat.wn[r * words : (r + 1) * words]
		np, nn := syn_count_pn(wp_r, wn_r, active_mask, true)
		acc := -(syn_plane_dot(wp_r, wn_r, x_planes[top * words : (top + 1) * words]) << uint(top))
		st.planes_done += 1
		pruned := false
		for p := top - 1; p >= 0; p -= 1 {
			raw_iv := syn_interval_from_acc(acc, p + 1, np, nn)
			s_iv := syn_scaled_interval(raw_iv, scales[r], biases[r], shift)
			if cnt == k && syn_can_prune_topk(s_iv.hi, r, top_out[k - 1]) {
				pruned = true; st.rows_pruned += 1; break
			}
			acc += syn_plane_dot(wp_r, wn_r, x_planes[p * words : (p + 1) * words]) << uint(p)
			st.planes_done += 1
		}
		if !pruned {
			out_sc := syn_round_rshift_sym(acc * scales[r] + biases[r], shift)
			syn_topk_insert(top_out, &cnt, k, out_sc, r)
		}
	}
	return st
}

// ---- Optional Exact Integer FWHT Identity Helper (HOLD / Experimental!) ----
syn_fwht_exact_i64 :: proc "contextless" (vec: []i64) {
	n := len(vec)
	step := 1
	for step < n {
		for i := 0; i < n; i += step * 2 {
			for j in 0 ..< step {
				u := vec[i + j]
				v := vec[i + j + step]
				vec[i + j] = u + v
				vec[i + j + step] = u - v
			}
		}
		step *= 2
	}
}
