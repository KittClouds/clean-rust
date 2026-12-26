package attention

// ============================================================================
// A01 + A03 + A04 + A05 + A06 · Standard Attention, Ratio-Space Extrema,
// Division-Free Obligation Engine, Consumer-Directed Projection & Progressive
// Selective Bitplane Score Acquisition (SYNAPSE-compatible two's-complement!)
//
// Zero floats, zero `do`, zero hidden completed scores, exact 256-bit rational
// comparisons, explicit ALL_MASKED handling, strict & non-strict predicates!
// ============================================================================

import "core:mem"

Attn_Select_Mode :: enum u8 {
	UNIFORM           = 0,
	SCORE_GAP         = 1,
	WEIGHT_GAP        = 2,
	OBLIGATION_IMPACT = 3,
	RATIO_SENS        = 4,
	RATIO_SENS_ZSKIP  = 5,
}

Attn_Stop_Mode :: enum u8 {
	DIVFREE        = 0,
	RATIO_RATIONAL = 1,
	SIMPLEX        = 2,
}

Attn_Progressive_Result :: struct {
	status:         Attn_Status,
	decision:       i8,  // +1 (predicate TRUE), -1 (predicate FALSE), 0 (UNRESOLVED)
	belnap:         u8,
	planes_used:    u32,
	planes_total:   u32,
	cert_iters:     u32,
	exp_evals:      u32,
	selector_ops:   u32,
	max_u_drops:    u32,
	fallback_exact: bool,
	lo_bound:       i128,
	hi_bound:       i128,
}

Attn_Std_Result :: struct {
	status:        Attn_Status,
	belnap:        u8,
	out_num_q12:   i128,
	out_den_q20:   i128,
	out_q12:       i64,
	max_score_q20: i64,
	active_count:  u32,
}

Attn_Ratio_Result :: struct {
	status: Attn_Status,
	lo:     Attn_Rat_32,
	hi:     Attn_Rat_32,
}

// ---- Mask Helpers ----

attn_mask_allowed :: #force_inline proc "contextless" (mask_words: []u64, idx: int) -> bool {
	if len(mask_words) == 0 { return true }
	wd := idx >> 6
	if wd >= len(mask_words) { return false }
	return ((mask_words[wd] >> uint(idx & 63)) & 1) != 0
}

// ---- A01 · Exact Integer Dot Product, Standard Dense & Online Streaming Softmax ----

attn_dot_i8_i64 :: #force_inline proc "contextless" (q, k: []i8) -> i64 {
	s: i64 = 0
	for j in 0 ..< len(q) { s += i64(q[j]) * i64(k[j]) }
	return s
}

// Dense exact scaled dot-product softmax (scalar reference, explicit mask & ALL_MASKED safety!)
// score_q20 = floor(raw_dot * scale_mul_q20 / 2^scale_shift) (outward midpoint from LUT16)
attn_standard_dense_ref :: proc "contextless" (
	raw_scores: []i64,
	v_q12: []i64,
	mask_words: []u64,
	scale_mul_q20: i64,
	scale_shift: uint,
	exp_mode: Attn_Exp_Mode,
	use_hi_exp: bool,
) -> (res: Attn_Std_Result) {
	n := len(raw_scores)
	if n == 0 || len(v_q12) != n || scale_mul_q20 < 0 {
		res.status = .INVALID_INPUT
		res.belnap = ATTN_BELNAP_UNKNOWN
		return res
	}
	has_any := false
	max_s: i64 = 0
	active: u32 = 0
	for i in 0 ..< n {
		if !attn_mask_allowed(mask_words, i) { continue }
		sq := attn_floor_div_i64(raw_scores[i] * scale_mul_q20, i64(1) << scale_shift)
		if !has_any || sq > max_s { max_s = sq }
		has_any = true
		active += 1
	}
	if !has_any {
		res.status = .ALL_MASKED
		res.belnap = ATTN_BELNAP_UNKNOWN
		return res
	}
	num: i128 = 0
	den: i128 = 0
	for i in 0 ..< n {
		if !attn_mask_allowed(mask_words, i) { continue }
		sq := attn_floor_div_i64(raw_scores[i] * scale_mul_q20, i64(1) << scale_shift)
		lo, hi := attn_exp_bounds(sq - max_s, sq - max_s, exp_mode)
		w := hi if use_hi_exp else ((lo + hi) >> 1)
		num += i128(w) * i128(v_q12[i])
		den += i128(w)
	}
	if den <= 0 {
		res.status = .OVERFLOW_GUARD
		res.belnap = ATTN_BELNAP_UNKNOWN
		return res
	}
	res.status = .OK
	res.belnap = ATTN_BELNAP_TRUE
	res.out_num_q12 = num
	res.out_den_q20 = den
	res.out_q12 = i64(attn_round_div_sym_i128(num, den))
	res.max_score_q20 = max_s
	res.active_count = active
	return res
}

// Numerically stable integer online streaming softmax baseline (1-pass running max_s!)
// Rescales accumulated (num, den) whenever a larger score arrives using exp(old_max - new_max).
attn_standard_streaming_softmax :: proc "contextless" (
	raw_scores: []i64,
	v_q12: []i64,
	mask_words: []u64,
	scale_mul_q20: i64,
	scale_shift: uint,
	exp_mode: Attn_Exp_Mode,
) -> (res: Attn_Std_Result) {
	n := len(raw_scores)
	if n == 0 || len(v_q12) != n || scale_mul_q20 < 0 {
		res.status = .INVALID_INPUT
		res.belnap = ATTN_BELNAP_UNKNOWN
		return res
	}
	has_any := false
	max_s: i64 = 0
	num: i128 = 0
	den: i128 = 0
	active: u32 = 0
	for i in 0 ..< n {
		if !attn_mask_allowed(mask_words, i) { continue }
		sq := attn_floor_div_i64(raw_scores[i] * scale_mul_q20, i64(1) << scale_shift)
		if !has_any {
			has_any = true
			max_s = sq
			w := i128(ATTN_Q20_ONE)
			num = w * i128(v_q12[i])
			den = w
		} else if sq > max_s {
			delta := max_s - sq // strictly < 0
			rlo, rhi := attn_exp_bounds(delta, delta, exp_mode)
			rmid := i128((rlo + rhi) >> 1)
			num = attn_round_rshift_sym_i128(num * rmid, ATTN_Q20_SHIFT)
			den = attn_round_rshift_sym_i128(den * rmid, ATTN_Q20_SHIFT)
			max_s = sq
			w := i128(ATTN_Q20_ONE)
			num += w * i128(v_q12[i])
			den += w
		} else {
			wlo, whi := attn_exp_bounds(sq - max_s, sq - max_s, exp_mode)
			w := i128((wlo + whi) >> 1)
			num += w * i128(v_q12[i])
			den += w
		}
		active += 1
	}
	if !has_any {
		res.status = .ALL_MASKED
		res.belnap = ATTN_BELNAP_UNKNOWN
		return res
	}
	if den <= 0 {
		res.status = .OVERFLOW_GUARD
		res.belnap = ATTN_BELNAP_UNKNOWN
		return res
	}
	res.status = .OK
	res.belnap = ATTN_BELNAP_TRUE
	res.out_num_q12 = num
	res.out_den_q20 = den
	res.out_q12 = i64(attn_round_div_sym_i128(num, den))
	res.max_score_q20 = max_s
	res.active_count = active
	return res
}

// ---- A03 · Exact Zero-Float Rational Ratio-Space Extrema (Non-Subtractive!) ----
// Requires `order` sorted ascending by `v[order[k]]`.
// Scratch buffers (len >= n + 1): pa_n, pa_d, pb_n, pb_d, sa_n, sa_d, sb_n, sb_d.
attn_ratio_rational_extrema :: proc "contextless" (
	a, b: []i64,
	v: []i64,
	order: []int,
	scratch_8: []i128,
) -> (res: Attn_Ratio_Result) {
	n := len(order)
	if n == 0 || len(scratch_8) < 8 * (n + 1) {
		res.status = .INVALID_INPUT
		return res
	}
	stride := n + 1
	pa_n := scratch_8[0*stride : 1*stride]
	pa_d := scratch_8[1*stride : 2*stride]
	pb_n := scratch_8[2*stride : 3*stride]
	pb_d := scratch_8[3*stride : 4*stride]
	sa_n := scratch_8[4*stride : 5*stride]
	sa_d := scratch_8[5*stride : 6*stride]
	sb_n := scratch_8[6*stride : 7*stride]
	sb_d := scratch_8[7*stride : 8*stride]

	pa_n[0] = 0; pa_d[0] = 0; pb_n[0] = 0; pb_d[0] = 0
	for k in 0 ..< n {
		idx := order[k]
		ai := i128(a[idx])
		bi := i128(b[idx])
		vi := i128(v[idx])
		pa_n[k + 1] = pa_n[k] + ai * vi
		pa_d[k + 1] = pa_d[k] + ai
		pb_n[k + 1] = pb_n[k] + bi * vi
		pb_d[k + 1] = pb_d[k] + bi
	}
	sa_n[n] = 0; sa_d[n] = 0; sb_n[n] = 0; sb_d[n] = 0
	for k := n - 1; k >= 0; k -= 1 {
		idx := order[k]
		ai := i128(a[idx])
		bi := i128(b[idx])
		vi := i128(v[idx])
		sa_n[k] = sa_n[k + 1] + ai * vi
		sa_d[k] = sa_d[k + 1] + ai
		sb_n[k] = sb_n[k + 1] + bi * vi
		sb_d[k] = sb_d[k + 1] + bi
	}

	best_lo_n := pb_n[0] + sa_n[0]
	best_lo_d := pb_d[0] + sa_d[0]
	best_hi_n := pa_n[0] + sb_n[0]
	best_hi_d := pa_d[0] + sb_d[0]
	for k in 1 ..< (n + 1) {
		ln := pb_n[k] + sa_n[k]
		ld := pb_d[k] + sa_d[k]
		if ld > 0 && (best_lo_d == 0 || attn_cmp_rat_i128(ln, ld, best_lo_n, best_lo_d) < 0) {
			best_lo_n = ln; best_lo_d = ld
		}
		hn := pa_n[k] + sb_n[k]
		hd := pa_d[k] + sb_d[k]
		if hd > 0 && (best_hi_d == 0 || attn_cmp_rat_i128(hn, hd, best_hi_n, best_hi_d) > 0) {
			best_hi_n = hn; best_hi_d = hd
		}
	}
	if best_lo_d <= 0 || best_hi_d <= 0 {
		res.status = .UNRESOLVED
		return res
	}
	res.status = .OK
	res.lo = Attn_Rat_32{num = best_lo_n, den = best_lo_d}
	res.hi = Attn_Rat_32{num = best_hi_n, den = best_hi_d}
	return res
}

// Exact threshold check on rational bounds for strict (y > theta_num/theta_den) or non-strict (>=).
attn_ratio_predicate_check :: #force_inline proc "contextless" (
	r: Attn_Ratio_Result,
	theta_num, theta_den: i128,
	strict: bool,
) -> i8 {
	if r.status != .OK || theta_den <= 0 { return 0 }
	c_lo := attn_cmp_rat_i128(r.lo.num, r.lo.den, theta_num, theta_den)
	c_hi := attn_cmp_rat_i128(r.hi.num, r.hi.den, theta_num, theta_den)
	if strict {
		if c_lo > 0  { return 1 }
		if c_hi <= 0 { return -1 }
	} else {
		if c_lo >= 0 { return 1 }
		if c_hi < 0  { return -1 }
	}
	return 0
}

// ---- A04 · Division-Free Obligation Engine (Strict AND Non-Strict, Rational Threshold!) ----
// Predicate: (sum w_i v_i) / (sum w_i)  >  theta_num / theta_den   (strict=true)
//        or: (sum w_i v_i) / (sum w_i)  >= theta_num / theta_den   (strict=false)
// Assumes positive denominator (guaranteed when at least one active token is at max_u!).
attn_obligation_divfree_rat :: proc "contextless" (
	a, b: []i64,
	v: []i64,
	theta_num, theta_den: i128,
	strict: bool,
) -> (dec: i8, lo: i128, hi: i128, ok: bool) {
	n := len(a)
	if n == 0 || len(b) != n || len(v) != n || theta_den <= 0 { return 0, 0, 0, false }
	all_pos := true
	all_nonneg := true
	all_neg := true
	all_nonpos := true
	has_pos_mass := false
	for i in 0 ..< n {
		if b[i] > 0 { has_pos_mass = true }
		c := i128(v[i]) * theta_den - theta_num
		if c > 0 {
			all_neg = false
			all_nonpos = false
			lo += i128(a[i]) * c
			hi += i128(b[i]) * c
		} else if c == 0 {
			all_pos = false
			all_neg = false
		} else {
			all_pos = false
			all_nonneg = false
			lo += i128(b[i]) * c
			hi += i128(a[i]) * c
		}
	}
	if !has_pos_mass { return 0, lo, hi, false }
	if strict {
		if all_pos    { return 1, lo, hi, true }
		if all_nonpos { return -1, lo, hi, true }
		if lo > 0     { return 1, lo, hi, true }
		if hi <= 0    { return -1, lo, hi, true }
	} else {
		if all_nonneg { return 1, lo, hi, true }
		if all_neg    { return -1, lo, hi, true }
		if lo >= 0    { return 1, lo, hi, true }
		if hi < 0     { return -1, lo, hi, true }
	}
	return 0, lo, hi, true
}

// Baseline control: Marginal probability box + simplex greedy check (exact integer)
attn_simplex_check :: proc "contextless" (
	a, b: []i64,
	v: []i64,
	order: []int,
	theta_num, theta_den: i128,
	strict: bool,
	pl_buf, pu_buf: []i64,
) -> i8 {
	n := len(order)
	if n == 0 || theta_den <= 0 { return 0 }
	tot_a: i128 = 0
	tot_b: i128 = 0
	for i in 0 ..< n {
		tot_a += i128(a[i])
		tot_b += i128(b[i])
	}
	S :: i128(ATTN_Q20_ONE)
	sum_pl: i128 = 0
	for k in 0 ..< n {
		idx := order[k]
		ai := i128(a[idx])
		bi := i128(b[idx])
		dl := ai + (tot_b - bi)
		du := bi + (tot_a - ai)
		plk := (ai * S) / dl if dl > 0 else 0
		puk := attn_ceil_div_i128(bi * S, du) if du > 0 else S
		if puk > S { puk = S }
		pl_buf[k] = i64(plk)
		pu_buf[k] = i64(puk)
		sum_pl += plk
	}
	// Greedy min
	rem := S - sum_pl
	lo_num: i128 = 0
	for k in 0 ..< n {
		idx := order[k]
		add := i128(pu_buf[k] - pl_buf[k])
		if add > rem { add = rem }
		if add < 0   { add = 0 }
		lo_num += (i128(pl_buf[k]) + add) * i128(v[idx])
		rem -= add
	}
	// Greedy max
	rem = S - sum_pl
	hi_num: i128 = 0
	for k := n - 1; k >= 0; k -= 1 {
		idx := order[k]
		add := i128(pu_buf[k] - pl_buf[k])
		if add > rem { add = rem }
		if add < 0   { add = 0 }
		hi_num += (i128(pl_buf[k]) + add) * i128(v[idx])
		rem -= add
	}
	c_lo := attn_cmp_rat_i128(lo_num, S, theta_num, theta_den)
	c_hi := attn_cmp_rat_i128(hi_num, S, theta_num, theta_den)
	if strict {
		if c_lo > 0  { return 1 }
		if c_hi <= 0 { return -1 }
	} else {
		if c_lo >= 0 { return 1 }
		if c_hi < 0  { return -1 }
	}
	return 0
}

// ---- A05 · Consumer-Directed Linear Projection v_i* = r^T v_i ----
// Computes v_star[i] = sum_c r[c] * V[i*d_v + c] in exact i64 (exact arithmetic!),
// absorbing bias b into effective threshold theta_star = theta - b.
attn_project_values_exact :: proc "contextless" (
	v_mat: []i64,
	n_tokens, d_v: int,
	r_vec: []i64,
	v_star_out: []i64,
) -> bool {
	if n_tokens <= 0 || d_v <= 0 || len(v_mat) < n_tokens * d_v || len(r_vec) < d_v || len(v_star_out) < n_tokens {
		return false
	}
	for i in 0 ..< n_tokens {
		base := i * d_v
		s: i64 = 0
		for c in 0 ..< d_v {
			s += r_vec[c] * v_mat[base + c]
		}
		v_star_out[i] = s
	}
	return true
}

// ---- A06 · Progressive Bitplane Score Acquisition (SYNAPSE-compatible!) ----
// k_mat is row-major [n * d] of i8; q_vec is [d] of i8.
// Encodes signed 2's-complement bitplanes p=0..7 lazily OR via pre-encoded word masks
// without EVER leaking lower unrefined planes into sc_lo/sc_hi!
Attn_Plane_Dots :: struct {
	n:       int,
	d:       int,
	q_pos:   i64,
	q_neg:   i64,
	dots:    []i64, // flat [n * 8] where dots[i*8 + p] = dot(bit p of k[i], q)
}

attn_precompute_plane_dots :: proc(q_vec: []i8, k_mat: []i8, n, d: int, dots_out: []i64) -> (q_pos, q_neg: i64) {
	q_pos = 0
	q_neg = 0
	for j in 0 ..< d {
		qj := i64(q_vec[j])
		if qj > 0 { q_pos += qj } else if qj < 0 { q_neg += -qj }
	}
	for i in 0 ..< n {
		row := k_mat[i*d : (i+1)*d]
		base := i * 8
		for p in 0 ..< 8 {
			s: i64 = 0
			for j in 0 ..< d {
				if ((u8(row[j]) >> uint(p)) & 1) != 0 {
					s += i64(q_vec[j])
				}
			}
			dots_out[base + p] = s
		}
	}
	return q_pos, q_neg
}

attn_refine_one_plane :: #force_inline proc "contextless" (
	i: int,
	acc: []i64,
	next_p: []i8,
	dots: []i64,
	q_pos, q_neg: i64,
	sc_lo, sc_hi: []i64,
) -> bool {
	p := int(next_p[i])
	if p < 0 { return false }
	dval := dots[i*8 + p]
	if p == 7 {
		acc[i] -= dval << 7
	} else {
		acc[i] += dval << uint(p)
	}
	next_p[i] = i8(p - 1)
	if p == 0 {
		sc_lo[i] = acc[i]
		sc_hi[i] = acc[i]
	} else {
		r := (i64(1) << uint(p)) - 1
		sc_lo[i] = acc[i] - r * q_neg
		sc_hi[i] = acc[i] + r * q_pos
	}
	return true
}

Attn_Prog_Scratch :: struct {
	acc:      []i64,
	next_p:   []i8,
	sc_lo:    []i64,
	sc_hi:    []i64,
	s_lo_q20: []i64,
	s_hi_q20: []i64,
	a:        []i64,
	b:        []i64,
	t_lo:     []i128,
	t_hi:     []i128,
	c_vec:    []i128,
	cand_sc:  []i128,
	cand_idx: []int,
	taken:    []u8,
}

attn_alloc_prog_scratch :: proc(n: int) -> (sc: Attn_Prog_Scratch) {
	sc.acc      = make([]i64, n)
	sc.next_p   = make([]i8, n)
	sc.sc_lo    = make([]i64, n)
	sc.sc_hi    = make([]i64, n)
	sc.s_lo_q20 = make([]i64, n)
	sc.s_hi_q20 = make([]i64, n)
	sc.a        = make([]i64, n)
	sc.b        = make([]i64, n)
	sc.t_lo     = make([]i128, n)
	sc.t_hi     = make([]i128, n)
	sc.c_vec    = make([]i128, n)
	sc.cand_sc  = make([]i128, n)
	sc.cand_idx = make([]int, n)
	sc.taken    = make([]u8, n)
	return sc
}

attn_free_prog_scratch :: proc(sc: ^Attn_Prog_Scratch) {
	delete(sc.acc); delete(sc.next_p); delete(sc.sc_lo); delete(sc.sc_hi)
	delete(sc.s_lo_q20); delete(sc.s_hi_q20); delete(sc.a); delete(sc.b)
	delete(sc.t_lo); delete(sc.t_hi); delete(sc.c_vec)
	delete(sc.cand_sc); delete(sc.cand_idx); delete(sc.taken)
}

// Incremental O(B) division-free progressive obligation engine (zero heap alloc in warm path!)
// Selects top-B unresolved tokens via partial top-B selection (no full N log N sort!).
attn_run_progressive_obligation :: proc "contextless" (
	dots: []i64,
	q_pos, q_neg: i64,
	n: int,
	v: []i64,
	theta_num, theta_den: i128,
	strict: bool,
	scale_mul_q20: i64,
	scale_shift: uint,
	exp_mode: Attn_Exp_Mode,
	select_mode: Attn_Select_Mode,
	batch_b: int,
	use_zero_skip: bool,
	sc: ^Attn_Prog_Scratch,
) -> (res: Attn_Progressive_Result) {
	if n <= 0 || theta_den <= 0 || scale_mul_q20 < 0 || batch_b <= 0 {
		res.status = .INVALID_INPUT
		res.belnap = ATTN_BELNAP_UNKNOWN
		return res
	}
	res.planes_total = u32(n * 8)

	all_pos := true
	all_nonneg := true
	all_neg := true
	all_nonpos := true
	for i in 0 ..< n {
		ci := i128(v[i]) * theta_den - theta_num
		sc.c_vec[i] = ci
		if ci > 0 {
			all_neg = false; all_nonpos = false
		} else if ci == 0 {
			all_pos = false; all_neg = false
		} else {
			all_pos = false; all_nonneg = false
		}
	}
	// Constant / all-same-sign zero-bitplane rescue!
	if use_zero_skip {
		if strict {
			if all_pos    { res.status = .OK; res.decision = 1;  res.belnap = ATTN_BELNAP_TRUE;  res.cert_iters = 1; return res }
			if all_nonpos { res.status = .OK; res.decision = -1; res.belnap = ATTN_BELNAP_FALSE; res.cert_iters = 1; return res }
		} else {
			if all_nonneg { res.status = .OK; res.decision = 1;  res.belnap = ATTN_BELNAP_TRUE;  res.cert_iters = 1; return res }
			if all_neg    { res.status = .OK; res.decision = -1; res.belnap = ATTN_BELNAP_FALSE; res.cert_iters = 1; return res }
		}
	}

	// Sign plane p = 7 for all tokens
	mem.zero_slice(sc.acc)
	for i in 0 ..< n { sc.next_p[i] = 7 }
	planes_used: u32 = 0
	for i in 0 ..< n {
		attn_refine_one_plane(i, sc.acc, sc.next_p, dots, q_pos, q_neg, sc.sc_lo, sc.sc_hi)
		planes_used += 1
	}

	scale_den := i64(1) << scale_shift
	max_u: i64 = 0
	for i in 0 ..< n {
		lq := attn_floor_div_i64(sc.sc_lo[i] * scale_mul_q20, scale_den)
		hq := attn_ceil_div_i64(sc.sc_hi[i] * scale_mul_q20, scale_den)
		sc.s_lo_q20[i] = lq
		sc.s_hi_q20[i] = hq
		if i == 0 || hq > max_u { max_u = hq }
	}

	L: i128 = 0
	U: i128 = 0
	exp_evals: u32 = 0
	for i in 0 ..< n {
		ai, bi := attn_exp_bounds(sc.s_lo_q20[i] - max_u, sc.s_hi_q20[i] - max_u, exp_mode)
		exp_evals += 1
		sc.a[i] = ai
		sc.b[i] = bi
		ci := sc.c_vec[i]
		tl: i128
		th: i128
		if ci >= 0 {
			tl = i128(ai) * ci
			th = i128(bi) * ci
		} else {
			tl = i128(bi) * ci
			th = i128(ai) * ci
		}
		sc.t_lo[i] = tl
		sc.t_hi[i] = th
		L += tl
		U += th
	}

	cert_iters: u32 = 0
	sel_ops: u32 = 0
	max_u_drops: u32 = 0
	dead_thresh := -(20 * ATTN_LN2_HI_Q20)

	dirty_buf := sc.cand_idx // alias safely when selecting vs updating

	for {
		cert_iters += 1
		res.lo_bound = L
		res.hi_bound = U
		if strict {
			if L > 0  { res.status = .OK; res.decision = 1;  res.belnap = ATTN_BELNAP_TRUE;  break }
			if U <= 0 { res.status = .OK; res.decision = -1; res.belnap = ATTN_BELNAP_FALSE; break }
		} else {
			if L >= 0 { res.status = .OK; res.decision = 1;  res.belnap = ATTN_BELNAP_TRUE;  break }
			if U < 0  { res.status = .OK; res.decision = -1; res.belnap = ATTN_BELNAP_FALSE; break }
		}

		// Uniform branch
		if select_mode == .UNIFORM {
			progressed := false
			new_max: i64 = 0
			first := true
			for i in 0 ..< n {
				if attn_refine_one_plane(i, sc.acc, sc.next_p, dots, q_pos, q_neg, sc.sc_lo, sc.sc_hi) {
					planes_used += 1
					progressed = true
					sc.s_lo_q20[i] = attn_floor_div_i64(sc.sc_lo[i] * scale_mul_q20, scale_den)
					sc.s_hi_q20[i] = attn_ceil_div_i64(sc.sc_hi[i] * scale_mul_q20, scale_den)
				}
				if first || sc.s_hi_q20[i] > new_max { new_max = sc.s_hi_q20[i]; first = false }
			}
			if !progressed {
				res.status = .UNRESOLVED
				res.belnap = ATTN_BELNAP_UNKNOWN
				res.fallback_exact = true
				break
			}
			if new_max < max_u { max_u_drops += 1 }
			max_u = new_max
			L = 0; U = 0
			for i in 0 ..< n {
				ai, bi := attn_exp_bounds(sc.s_lo_q20[i] - max_u, sc.s_hi_q20[i] - max_u, exp_mode)
				exp_evals += 1
				sc.a[i] = ai; sc.b[i] = bi
				ci := sc.c_vec[i]
				if ci >= 0 { sc.t_lo[i] = i128(ai) * ci; sc.t_hi[i] = i128(bi) * ci }
				else       { sc.t_lo[i] = i128(bi) * ci; sc.t_hi[i] = i128(ai) * ci }
				L += sc.t_lo[i]; U += sc.t_hi[i]
			}
			continue
		}

		// Midpoint for ratio_sens
		mid_v_num := theta_num
		if select_mode == .RATIO_SENS || select_mode == .RATIO_SENS_ZSKIP {
			nm: i128 = 0
			dm: i128 = 0
			for i in 0 ..< n {
				wm := i128((sc.a[i] + sc.b[i]) >> 1)
				nm += wm * i128(v[i]) * theta_den
				dm += wm
			}
			if dm > 0 { mid_v_num = nm / dm }
			sel_ops += u32(n)
		}

		// Score candidates & perform O(B) selection scan!
		zskip := (select_mode == .RATIO_SENS_ZSKIP) || use_zero_skip
		n_cands := 0
		for i in 0 ..< n {
			if sc.next_p[i] < 0 { continue }
			if zskip && sc.b[i] <= 1 && (sc.s_hi_q20[i] - max_u) < dead_thresh { continue }
			if zskip && sc.c_vec[i] == 0 { continue }
			sel_ops += 2
			dv: i128
			sv: i128
			switch select_mode {
			case .SCORE_GAP:
				sv = i128(sc.sc_hi[i] - sc.sc_lo[i])
			case .WEIGHT_GAP:
				sv = i128(sc.b[i] - sc.a[i])
			case .OBLIGATION_IMPACT:
				dv = sc.c_vec[i]
				if dv < 0 { dv = -dv }
				sv = i128(sc.b[i] - sc.a[i]) * (dv + 1)
			case .RATIO_SENS, .RATIO_SENS_ZSKIP:
				dv = i128(v[i]) * theta_den - mid_v_num
				if dv < 0 { dv = -dv }
				sv = i128(sc.b[i] - sc.a[i]) * (dv + 1)
			case .UNIFORM:
				sv = 0
			}
			sc.cand_sc[i] = sv
			sc.taken[i] = 0
			n_cands += 1
		}
		if n_cands == 0 {
			// Check whether dead-skipped tokens prevented resolution; fallback!
			res.status = .UNRESOLVED
			res.belnap = ATTN_BELNAP_UNKNOWN
			res.fallback_exact = true
			break
		}

		take := batch_b
		if take > n_cands { take = n_cands }
		// Fast top-B selection (for B <= 64 this avoids sorting N entries!)
		n_dirty := 0
		for _ in 0 ..< take {
			best_i := -1
			best_s: i128 = -1
			for i in 0 ..< n {
				if sc.next_p[i] < 0 || sc.taken[i] != 0 { continue }
				if zskip && sc.b[i] <= 1 && (sc.s_hi_q20[i] - max_u) < dead_thresh { continue }
				if zskip && sc.c_vec[i] == 0 { continue }
				if sc.cand_sc[i] > best_s {
					best_s = sc.cand_sc[i]
					best_i = i
				}
			}
			if best_i < 0 { break }
			sc.taken[best_i] = 1
			dirty_buf[n_dirty] = best_i
			n_dirty += 1
		}

		anchor_dropped := false
		for k in 0 ..< n_dirty {
			tok := dirty_buf[k]
			old_hi := sc.s_hi_q20[tok]
			attn_refine_one_plane(tok, sc.acc, sc.next_p, dots, q_pos, q_neg, sc.sc_lo, sc.sc_hi)
			planes_used += 1
			lq := attn_floor_div_i64(sc.sc_lo[tok] * scale_mul_q20, scale_den)
			hq := attn_ceil_div_i64(sc.sc_hi[tok] * scale_mul_q20, scale_den)
			sc.s_lo_q20[tok] = lq
			sc.s_hi_q20[tok] = hq
			if old_hi == max_u && hq < max_u { anchor_dropped = true }
		}

		if anchor_dropped {
			true_m := sc.s_hi_q20[0]
			for i in 1 ..< n {
				if sc.s_hi_q20[i] > true_m { true_m = sc.s_hi_q20[i] }
			}
			if true_m != max_u {
				max_u = true_m
				max_u_drops += 1
				L = 0; U = 0
				for i in 0 ..< n {
					ai, bi := attn_exp_bounds(sc.s_lo_q20[i] - max_u, sc.s_hi_q20[i] - max_u, exp_mode)
					exp_evals += 1
					sc.a[i] = ai; sc.b[i] = bi
					ci := sc.c_vec[i]
					if ci >= 0 { sc.t_lo[i] = i128(ai) * ci; sc.t_hi[i] = i128(bi) * ci }
					else       { sc.t_lo[i] = i128(bi) * ci; sc.t_hi[i] = i128(ai) * ci }
					L += sc.t_lo[i]; U += sc.t_hi[i]
				}
				continue
			}
		}

		// True O(B) incremental update!
		for k in 0 ..< n_dirty {
			tok := dirty_buf[k]
			ai, bi := attn_exp_bounds(sc.s_lo_q20[tok] - max_u, sc.s_hi_q20[tok] - max_u, exp_mode)
			exp_evals += 1
			sc.a[tok] = ai; sc.b[tok] = bi
			ci := sc.c_vec[tok]
			tl: i128
			th: i128
			if ci >= 0 { tl = i128(ai) * ci; th = i128(bi) * ci }
			else       { tl = i128(bi) * ci; th = i128(ai) * ci }
			L += tl - sc.t_lo[tok]
			U += th - sc.t_hi[tok]
			sc.t_lo[tok] = tl
			sc.t_hi[tok] = th
		}
	}

	res.planes_used = planes_used
	res.cert_iters = cert_iters
	res.exp_evals = exp_evals
	res.selector_ops = sel_ops
	res.max_u_drops = max_u_drops
	return res
}
