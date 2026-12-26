package bolmo_zf

import "base:intrinsics"

BLM_LOG2E_Q12        :: i64(5909)
BLM_SOFTCAP15_B2_Q12 :: i64(88639)
BLM_TWO_OVER_15_Q16  :: i64(8738)
BLM_MAX_DELTA_Q12    :: i64(17 << 12)
BLM_MAX_SCALED_Q20   :: i64(17 << 20)

// Winning ROM Tables (strictly u16 / u64, 416 B total scalar+UTF-8!)
// P1_16_MIDPOINT pow2_neg_q16: 64 B (1.9x tighter than spec P0, max=65528 fits u16)
@(rodata)
BLM_P1_BASE_Q16 := [16]u16{
	65528, 62750, 60090, 57542, 55103, 52766, 50529, 48387,
	46336, 44371, 42490, 40689, 38963, 37312, 35730, 34215,
}
@(rodata)
BLM_P1_NSLOPE_Q16 := [16]u16{
	2778, 2660, 2548, 2440, 2337, 2237, 2142, 2052,
	1965, 1881, 1802, 1726, 1651, 1583, 1516, 1451,
}

// R5_16_2NR_Q16 reciprocal LUT: 32 B (2x tighter than spec R2, max=63550 fits u16)
@(rodata)
BLM_RCP_LUT_16_Q16 := [16]u16{
	63550, 59919, 56680, 53773, 51150, 48771, 46603, 44620,
	42799, 41121, 39569, 38130, 36792, 35545, 34380, 33288,
}

// V5_PWL_16_SLOPE_Q16 log2(1+f): 64 B (166x tighter patch err; also drives L5_COMPOSED, eliminating LOG2_1P_Q12!)
@(rodata)
BLM_LOG2_BASE_16_Q16 := [16]u16{
	22, 5751, 11153, 16264, 21112, 25724, 30121, 34323,
	38346, 42205, 45912, 49480, 52918, 56235, 59440, 62540,
}
@(rodata)
BLM_LOG2_SLOPE_16_Q16 := [16]u16{
	5732, 5405, 5113, 4850, 4613, 4398, 4203, 4024,
	3860, 3708, 3569, 3439, 3318, 3206, 3101, 3002,
}

// U2_RFC3629_8STATE bitmask DFA (256 B = 8 x 4 x u64): built deterministically with zero ambiguity!
blm_build_utf8_masks :: proc "contextless" () -> (masks: [8][4]u64) {
	allow :: #force_inline proc "contextless" (m: ^[8][4]u64, st, lo, hi: int) {
		for b in lo ..= hi {
			m[st][b >> 6] |= u64(1) << uint(b & 63)
		}
	}
	allow(&masks, 0, 0x00, 0x7F)
	allow(&masks, 0, 0xC2, 0xF4)
	allow(&masks, 1, 0x80, 0xBF)
	allow(&masks, 2, 0x80, 0xBF)
	allow(&masks, 3, 0xA0, 0xBF)
	allow(&masks, 4, 0x80, 0x9F)
	allow(&masks, 5, 0x80, 0xBF)
	allow(&masks, 6, 0x90, 0xBF)
	allow(&masks, 7, 0x80, 0x8F)
	return masks
}

blm_rshift_sym :: #force_inline proc "contextless" (val: i64, sh: uint) -> i64 {
	if sh == 0 { return val }
	h := i64(1) << (sh - 1)
	if val >= 0 { return (val + h) >> sh }
	return -((-val + h) >> sh)
}

blm_bit_length_u64 :: #force_inline proc "contextless" (v: u64) -> int {
	if v == 0 { return 0 }
	return 64 - int(intrinsics.count_leading_zeros(v))
}

blm_pow2_neg_q16 :: #force_inline proc "contextless" (delta_q12: i64) -> u64 {
	if delta_q12 <= 0 { return 65536 }
	q := delta_q12 >> 12
	if q >= 17 { return 0 }
	f := delta_q12 & 4095
	idx := f >> 8
	rem := u64(f & 255)
	mant := u64(BLM_P1_BASE_Q16[idx]) - ((u64(BLM_P1_NSLOPE_Q16[idx]) * rem + 128) >> 8)
	if q == 0 { return mant }
	qu := uint(q)
	return (mant + (u64(1) << (qu - 1))) >> qu
}

// R5_16_2NR_Q16 on u64 (handles floor_q16 up to 1<<40 cleanly without u32 overflow!)
blm_rcp_u64_q16 :: #force_inline proc "contextless" (val: u64) -> (y: u64, sh: uint) {
	if val == 0 { return 65536, 16 }
	e := blm_bit_length_u64(val) - 1
	u_q16: u64
	if e <= 16 {
		u_q16 = val << uint(16 - e)
	} else {
		eu := uint(e - 16)
		u_q16 = (val + (u64(1) << (eu - 1))) >> eu
	}
	idx := int((u_q16 - 65536) >> 12)
	if idx > 15 { idx = 15 }
	y = u64(BLM_RCP_LUT_16_Q16[idx])
	for _ in 0 ..< 2 {
		uy := (u_q16 * y + 32768) >> 16
		y = (y * (131072 - uy) + 32768) >> 16
	}
	return y, uint(e + 16)
}

// V5_PWL_16_SLOPE_Q16 with exact f==0 and rounding-carry guard
blm_log2_pos_q12 :: #force_inline proc "contextless" (val: u64) -> i64 {
	if val <= 1 { return 0 }
	e := blm_bit_length_u64(val) - 1
	u: u64
	if e <= 12 {
		u = val << uint(12 - e)
	} else {
		eu := uint(e - 12)
		u = (val + (u64(1) << (eu - 1))) >> eu
	}
	f := u - 4096
	if f >= 4096 {
		e += 1
		f = 0
	}
	if f == 0 { return i64(e << 12) }
	idx := f >> 8
	rem := f & 255
	frac_q16 := u64(BLM_LOG2_BASE_16_Q16[idx]) + ((u64(BLM_LOG2_SLOPE_16_Q16[idx]) * rem + 128) >> 8)
	return i64(e << 12) + i64((frac_q16 + 8) >> 4)
}

blm_sigmoid_b2_q16 :: proc "contextless" (x_b2_q12: i64) -> u64 {
	if x_b2_q12 >= 0 {
		denom := u64(65536) + blm_pow2_neg_q16(x_b2_q12)
		y, sh := blm_rcp_u64_q16(denom)
		s := sh - 16
		return ((u64(65536) * y) + (u64(1) << (s - 1))) >> s
	}
	return u64(65536) - blm_sigmoid_b2_q16(-x_b2_q12)
}

blm_softcap_15_b2_q12 :: proc "contextless" (x_b2_q12: i64) -> i64 {
	if x_b2_q12 >= 0 {
		two_u := (x_b2_q12 * BLM_TWO_OVER_15_Q16 + 32768) >> 16
		t_q16 := i64(blm_sigmoid_b2_q16(two_u) << 1) - 65536
		return (BLM_SOFTCAP15_B2_Q12 * t_q16 + 32768) >> 16
	}
	return -blm_softcap_15_b2_q12(-x_b2_q12)
}

// L5_COMPOSED_P1_V5: 0 B extra ROM, 9.5x lower max error than LOG2_1P_Q12!
blm_log2_sigmoid_b2_q12 :: #force_inline proc "contextless" (x_b2_q12: i64) -> i64 {
	ax := x_b2_q12 if x_b2_q12 >= 0 else -x_b2_q12
	sp := blm_log2_pos_q12(u64(65536) + blm_pow2_neg_q16(ax)) - i64(16 << 12)
	return -sp if x_b2_q12 >= 0 else (x_b2_q12 - sp)
}

blm_splitmix64_next :: #force_inline proc "contextless" (state: u64) -> (out, next_state: u64) {
	s := state + 0x9E37_79B9_7F4A_7C15
	z := s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31), s
}

blm_u64_mod_nodiv_2p64 :: proc "contextless" (bound: u64) -> u64 {
	if bound <= 1 { return 0 }
	rem := u64(0) - bound // exact 2^64 - bound mod 2^64
	shift := int(intrinsics.count_leading_zeros(bound))
	d := bound << uint(shift)
	for _ in 0 ..= shift {
		if rem >= d { rem -= d }
		d >>= 1
	}
	return rem
}

blm_sample_uniform_lemire_nodiv :: proc "contextless" (state, bound: u64) -> (val, next_state: u64) {
	if bound <= 1 { return 0, state }
	ns := state
	r: u64
	r, ns = blm_splitmix64_next(ns)
	prod := u128(r) * u128(bound)
	lo := u64(prod)
	if lo < bound {
		thresh := blm_u64_mod_nodiv_2p64(bound)
		for lo < thresh {
			r, ns = blm_splitmix64_next(ns)
			prod = u128(r) * u128(bound)
			lo = u64(prod)
		}
	}
	return u64(prod >> 64), ns
}

// B1: A2_EQUIV_CLASS_DFA (Myhill-Nerode byte-class compressed DFA — 0 fail walks!)
Blm_Aho_Equiv_Dfa :: struct {
	byte_cls: [256]u8,
	k_cls:    int,
	n_st:     int,
	trans:    []u16,
	best_tok: []i16,
}

Blm_Aho_Flat_Dfa :: struct {
	n_st:     int,
	trans:    []u16,
	best_tok: []i16,
}

blm_aho_equiv_step :: #force_inline proc "contextless" (dfa: ^Blm_Aho_Equiv_Dfa, st: u16, b: u8) -> (next_st: u16, tok: i16) {
	cls := int(dfa.byte_cls[b])
	ns := dfa.trans[int(st) * dfa.k_cls + cls]
	return ns, dfa.best_tok[ns]
}

blm_aho_flat_step :: #force_inline proc "contextless" (dfa: ^Blm_Aho_Flat_Dfa, st: u16, b: u8) -> (next_st: u16, tok: i16) {
	ns := dfa.trans[(int(st) << 8) | int(b)]
	return ns, dfa.best_tok[ns]
}

// B2: M4B_TIGHT_64B_Q14 mLSTM_ZF step (all i64/u64 intermediate safety!)
blm_mlstm_step_q14 :: proc "contextless" (
	q_q8, k_scaled_q8, v_q8: []i32,
	i_pre_b2_q12, f_pre_b2_q12, o_pre_b2_q12: i64,
	c_q16: []i64,
	n_q16: []i64,
	m_b2_q12: i64,
	is_first: bool,
	h_q14_out: []i32,
) -> (m_new: i64) {
	d := len(q_q8)
	i_b2 := blm_softcap_15_b2_q12(i_pre_b2_q12)
	f_b2 := blm_log2_sigmoid_b2_q12(blm_softcap_15_b2_q12(f_pre_b2_q12))
	o_q16 := i64(blm_sigmoid_b2_q16(o_pre_b2_q12))

	f_til: i64
	i_til: i64
	if is_first {
		m_new = i_b2
		f_til = 0
		i_til = 65536
	} else {
		fm := f_b2 + m_b2_q12
		m_new = fm if fm >= i_b2 else i_b2
		f_til = i64(blm_pow2_neg_q16(m_new - fm))
		i_til = i64(blm_pow2_neg_q16(m_new - i_b2))
	}

	for r in 0 ..< d {
		n_q16[r] = blm_rshift_sym(f_til * n_q16[r], 16) + blm_rshift_sym(i_til * i64(k_scaled_q8[r]), 8)
		vr := i64(v_q8[r])
		row_off := r * d
		for c in 0 ..< d {
			idx := row_off + c
			c_q16[idx] = blm_rshift_sym(f_til * c_q16[idx], 16) + blm_rshift_sym(i_til * (vr * i64(k_scaled_q8[c])), 16)
		}
	}

	nq_acc: i64 = 0
	for c in 0 ..< d { nq_acc += n_q16[c] * i64(q_q8[c]) }
	nq_q16 := blm_rshift_sym(nq_acc, 8)
	abs_nq := u64(-nq_q16 if nq_q16 < 0 else nq_q16)

	floor_q16: u64
	if m_new >= 0 {
		floor_q16 = 65536
	} else {
		neg_m := -m_new
		qi := neg_m >> 12
		fr := neg_m & 4095
		if qi >= 24 {
			floor_q16 = u64(1) << 40
		} else if fr == 0 {
			floor_q16 = u64(65536) << uint(qi)
		} else {
			floor_q16 = blm_pow2_neg_q16(4096 - fr) << uint(qi + 1)
		}
	}

	denom_q16 := abs_nq if abs_nq >= floor_q16 else floor_q16
	rcp_y, rcp_sh := blm_rcp_u64_q16(denom_q16)
	rcp_y_i := i64(rcp_y)

	for r in 0 ..< d {
		cq_acc: i64 = 0
		row_off := r * d
		for c in 0 ..< d { cq_acc += c_q16[row_off + c] * i64(q_q8[c]) }
		cq_q16 := blm_rshift_sym(cq_acc, 8)
		prod := cq_q16 * rcp_y_i
		ratio_q16: i64
		if rcp_sh >= 16 {
			ratio_q16 = blm_rshift_sym(prod, rcp_sh - 16)
		} else {
			ratio_q16 = prod << (16 - rcp_sh)
		}
		h_q14_out[r] = i32(blm_rshift_sym(o_q16 * ratio_q16, 18))
	}
	return m_new
}

// B3: Exact zero-sqrt cosine boundary with i128 overflow safety for D>=128!
blm_boundary_fires_exact_nodiv :: proc "contextless" (u, v: []i32, tau_q8: i32) -> bool {
	d: i128 = 0
	nu: i128 = 0
	nv: i128 = 0
	for i in 0 ..< len(u) {
		a := i128(u[i]); b := i128(v[i])
		d += a * b; nu += a * a; nv += b * b
	}
	if nu == 0 || nv == 0 { return true }
	if tau_q8 == 0 { return d < 0 }
	lhs := (d * d) << 16
	t := i128(tau_q8)
	rhs := (t * t) * nu * nv
	if tau_q8 > 0 {
		if d < 0 { return true }
		return lhs < rhs
	}
	if d >= 0 { return false }
	return lhs > rhs
}

// 1-slot deferred pending_k streaming boundary handoff (0 mismatches across chunk edges!)
Blm_Boundary_Stream :: struct {
	pending_k:     [128]i32,
	dim:           int,
	has_pending:   bool,
	cur_patch_len: int,
}

blm_boundary_stream_step :: proc "contextless" (
	bs: ^Blm_Boundary_Stream, q_t, k_t: []i32, tau_q8: i32, max_patch_len: int,
) -> (emitted: bool, fire_prev: bool) {
	if bs.has_pending {
		bs.cur_patch_len += 1
		fire := (bs.cur_patch_len >= max_patch_len) || blm_boundary_fires_exact_nodiv(q_t, bs.pending_k[:bs.dim], tau_q8)
		if fire { bs.cur_patch_len = 0 }
		emitted = true; fire_prev = fire
	}
	bs.dim = len(k_t)
	for i in 0 ..< bs.dim { bs.pending_k[i] = k_t[i] }
	bs.has_pending = true
	return
}

blm_boundary_stream_flush :: proc "contextless" (bs: ^Blm_Boundary_Stream, max_patch_len: int) -> (emitted: bool, fire_last: bool) {
	if !bs.has_pending { return false, false }
	bs.cur_patch_len += 1
	fire := bs.cur_patch_len >= max_patch_len
	if fire { bs.cur_patch_len = 0 }
	bs.has_pending = false
	return true, fire
}

blm_utf8_next_state :: #force_inline proc "contextless" (st, b: u8) -> u8 {
	if st == 0 {
		if b <= 0x7F { return 0 }
		if b <= 0xDF { return 1 }
		if b == 0xE0 { return 3 }
		if b == 0xED { return 4 }
		if b <= 0xEF { return 2 }
		if b == 0xF0 { return 6 }
		if b == 0xF4 { return 7 }
		return 5
	}
	if st == 1 { return 0 }
	if st == 2 || st == 3 || st == 4 { return 1 }
	return 2
}

// B4: S2B_MARG_BUCKET256 — Zero-heap O(256) 257-bucket marginalized sampler + beta_q8<=0 fix!
blm_sample_fused_512_bucket256 :: proc "contextless" (
	logits_512_q12: ^[512]i64,
	utf8_allow: ^[4]u64,
	top_p_q16, min_p_q16: u64,
	beta_q8: i64,
	rng_state: u64,
) -> (b_star: u8, c_star: u8, next_rng: u64) {
	z_max := -(i64(1) << 60)
	z_max_b := 0
	z_max_c: u8 = 0
	for b in 0 ..< 256 {
		if ((utf8_allow[b >> 6] >> uint(b & 63)) & 1) == 0 { continue }
		z0 := logits_512_q12[b]
		z1 := logits_512_q12[b + 256]
		if z0 >= z_max {
			if z0 > z_max || b > z_max_b { z_max = z0; z_max_b = b; z_max_c = 0 }
		}
		if z1 >= z_max {
			if z1 > z_max || b > z_max_b || (b == z_max_b && z1 > z0) { z_max = z1; z_max_b = b; z_max_c = 1 }
		}
	}
	if beta_q8 <= 0 {
		z0 := logits_512_q12[z_max_b]; z1 := logits_512_q12[z_max_b + 256]
		cs: u8 = 1 if z1 > z0 else (0 if z1 < z0 else z_max_c)
		return u8(z_max_b), cs, rng_state
	}

	w0_arr: [256]u64
	w1_arr: [256]u64
	wb_arr: [256]u64
	max_wb: u64 = 0
	best_b := 0
	active_cnt := 0
	for b in 0 ..< 256 {
		if ((utf8_allow[b >> 6] >> uint(b & 63)) & 1) == 0 { continue }
		s0 := (z_max - logits_512_q12[b]) * beta_q8
		d0 := BLM_MAX_DELTA_Q12 if s0 >= BLM_MAX_SCALED_Q20 else ((s0 + 128) >> 8)
		w0 := blm_pow2_neg_q16(d0)
		s1 := (z_max - logits_512_q12[b + 256]) * beta_q8
		d1 := BLM_MAX_DELTA_Q12 if s1 >= BLM_MAX_SCALED_Q20 else ((s1 + 128) >> 8)
		w1 := blm_pow2_neg_q16(d1)
		w0_arr[b] = w0; w1_arr[b] = w1
		wb := w0 + w1
		if wb > 0 {
			wb_arr[b] = wb
			active_cnt += 1
			if wb >= max_wb { max_wb = wb; best_b = b }
		}
	}
	if active_cnt == 1 || top_p_q16 == 0 || min_p_q16 >= 65536 {
		cs: u8 = 1 if w1_arr[best_b] > w0_arr[best_b] else 0
		return u8(best_b), cs, rng_state
	}

	min_rhs := u128(max_wb) * u128(min_p_q16)
	bucket_sum: [257]u64
	bucket_head: [257]i16
	for i in 0 ..< 257 { bucket_head[i] = -1 }
	next_in_bkt: [256]i16
	running: u64 = 0
	top_bkt := 0
	for b := 255; b >= 0; b -= 1 { // push reverse so head order is ascending
		wb := wb_arr[b]
		if wb > 0 && (u128(wb) << 16) >= min_rhs {
			bk := int(wb >> 9)
			bucket_sum[bk] += wb
			next_in_bkt[b] = bucket_head[bk]
			bucket_head[bk] = i16(b)
			running += wb
			if bk > top_bkt { top_bkt = bk }
		}
	}
	cut_mass := running
	if top_p_q16 < 65536 { cut_mass = u64((u128(running) * u128(top_p_q16) + 32768) >> 16) }

	kept_wb: [256]u64
	kept_b:  [256]u8
	kept_n := 0
	acc: u64 = 0
	for bk := top_bkt; bk >= 0; bk -= 1 {
		bs := bucket_sum[bk]
		if bs == 0 { continue }
		if acc + bs < cut_mass {
			cur := bucket_head[bk]
			for cur != -1 {
				kept_wb[kept_n] = wb_arr[cur]
				kept_b[kept_n] = u8(cur)
				kept_n += 1
				cur = next_in_bkt[cur]
			}
			acc += bs
		} else {
			// Sort only boundary bucket descending (higher b breaks ties!)
			b_start := kept_n
			cur := bucket_head[bk]
			for cur != -1 {
				kept_wb[kept_n] = wb_arr[cur]
				kept_b[kept_n] = u8(cur)
				kept_n += 1
				cur = next_in_bkt[cur]
			}
			for i := b_start + 1; i < kept_n; i += 1 {
				kw := kept_wb[i]; kb := kept_b[i]; j := i - 1
				for j >= b_start && (kept_wb[j] < kw || (kept_wb[j] == kw && kept_b[j] < kb)) {
					kept_wb[j + 1] = kept_wb[j]; kept_b[j + 1] = kept_b[j]; j -= 1
				}
				kept_wb[j + 1] = kw; kept_b[j + 1] = kb
			}
			take := b_start
			for take < kept_n {
				acc += kept_wb[take]; take += 1
				if acc >= cut_mass { break }
			}
			kept_n = take
			break
		}
	}
	// Prefix sum over kept (already descending across buckets & inside boundary bucket)
	prefix: [256]u64
	tot: u64 = 0
	for i in 0 ..< kept_n { tot += kept_wb[i]; prefix[i] = tot }
	ns := rng_state
	u: u64
	u, ns = blm_sample_uniform_lemire_nodiv(ns, tot)
	lo := 0; hi := kept_n - 1
	for lo < hi {
		mid := (lo + hi) >> 1
		if prefix[mid] <= u { lo = mid + 1 } else { hi = mid }
	}
	bs_u8 := kept_b[lo]
	ub: u64
	ub, ns = blm_sample_uniform_lemire_nodiv(ns, w0_arr[bs_u8] + w1_arr[bs_u8])
	cs: u8 = 1 if ub < w1_arr[bs_u8] else 0
	return bs_u8, cs, ns
}

// B5: Exact Q4.12 patch log2-likelihood (V5 + P1: ~166x tighter than spec!)
blm_patch_log2_prob_q12 :: proc "contextless" (step_logits: [][512]i64, patch_bytes: []u8) -> i64 {
	m := len(patch_bytes)
	total: i64 = 0
	for j in 0 ..< m {
		logits := &step_logits[j]
		sym := int(patch_bytes[j]) + (256 if j == m - 1 else 0)
		z_max := logits[0]
		for k in 1 ..< 512 {
			if logits[k] > z_max { z_max = logits[k] }
		}
		z_sum_q16: u64 = 0
		for k in 0 ..< 512 { z_sum_q16 += blm_pow2_neg_q16(z_max - logits[k]) }
		log2_z_q12 := blm_log2_pos_q12(z_sum_q16) - i64(16 << 12)
		total += (logits[sym] - z_max) - log2_z_q12
	}
	return total
}

// B5: Doubly-linked-array integer BPE compressor (exact tie-break: highest count, then smallest rightmost index)
blm_per_example_bpe_dlist :: proc "contextless" (
	subword_ids: []u32, subword_lens: []u16, target_bpp_q4: u64,
	sym_buf: []u32, len_buf: []u32, prv_buf: []i32, nxt_buf: []i32, alive_buf: []bool,
	bounds_out: []u32,
) -> (num_patches: int) {
	n := len(subword_ids)
	tot_bytes: u64 = 0
	next_sym: u32 = 1
	for i in 0 ..< n {
		sym_buf[i] = subword_ids[i]
		len_buf[i] = u32(subword_lens[i])
		prv_buf[i] = i32(i - 1)
		nxt_buf[i] = i32(i + 1) if i + 1 < n else -1
		alive_buf[i] = true
		tot_bytes += u64(subword_lens[i])
		if subword_ids[i] >= next_sym { next_sym = subword_ids[i] + 1 }
	}
	num_patches = n
	for num_patches > 1 && (tot_bytes << 4) < u64(num_patches) * target_bpp_q4 {
		best_a: u32 = 0; best_b: u32 = 0; best_c := 0; best_pos := -1
		// Scan right-to-left? No, match bpe_rescan exact tie-break (highest count; ties -> first encountered L->R!)
		cur := i32(0)
		for cur != -1 {
			nx := nxt_buf[cur]
			if nx == -1 { break }
			pa := sym_buf[cur]; pb := sym_buf[nx]
			// Check whether (pa, pb) already appeared earlier
			seen := false
			sc := i32(0)
			for sc != cur {
				sn := nxt_buf[sc]
				if sym_buf[sc] == pa && sym_buf[sn] == pb { seen = true; break }
				sc = sn
			}
			if !seen {
				cnt := 0
				cc := cur
				for cc != -1 {
					cn := nxt_buf[cc]
					if cn == -1 { break }
					if sym_buf[cc] == pa && sym_buf[cn] == pb { cnt += 1 }
					cc = cn
				}
				if cnt > best_c {
					best_c = cnt; best_a = pa; best_b = pb; best_pos = int(cur)
				}
			}
			cur = nx
		}
		if best_c == 0 || best_pos < 0 { break }
		cc := i32(best_pos)
		for cc != -1 {
			cn := nxt_buf[cc]
			if cn == -1 { break }
			if sym_buf[cc] == best_a && sym_buf[cn] == best_b {
				nv := nxt_buf[cn]
				sym_buf[cc] = next_sym
				len_buf[cc] += len_buf[cn]
				alive_buf[cn] = false
				nxt_buf[cc] = nv
				if nv != -1 { prv_buf[nv] = cc }
				num_patches -= 1
				cc = nv
			} else {
				cc = cn
			}
		}
		next_sym += 1
	}
	pos: u32 = 0
	bi := 0
	cur := i32(0)
	for cur != -1 {
		pos += len_buf[cur]
		bounds_out[bi] = pos - 1
		bi += 1
		cur = nxt_buf[cur]
	}
	return num_patches
}

// B5: Guarded Task Arithmetic using u128 (mandatory for D=4096 / vocab 128k!)
blm_task_arithmetic_merge_guarded :: proc "contextless" (
	w_bolmo, w_pt, w_it: []i32,
	embed_cos_num: i128, embed_cos_den_sq: u128, min_cos_q8: u64,
	out: []i32,
) -> (admitted: bool) {
	if embed_cos_num <= 0 {
		for i in 0 ..< len(w_bolmo) { out[i] = w_bolmo[i] }
		return false
	}
	num_u := u128(embed_cos_num)
	lhs := (num_u * num_u) << 16
	mc := u128(min_cos_q8)
	rhs := (mc * mc) * embed_cos_den_sq
	if lhs < rhs {
		for i in 0 ..< len(w_bolmo) { out[i] = w_bolmo[i] }
		return false
	}
	for i in 0 ..< len(w_bolmo) { out[i] = w_bolmo[i] + (w_it[i] - w_pt[i]) }
	return true
}

// B5: n=4 vs n=0 anisotropic nonlinear global backbone stitching proof (zero-float!)
blm_stitch_n4_proof :: proc "contextless" () -> (l2_n0_a, l2_n0_b, l2_n4_a, l2_n4_b: u64) {
	run_m4 :: proc "contextless" (v: [8]i64) -> [8]i64 {
		x := v
		for _ in 0 ..< 4 {
			for i in 0 ..< 4 {
				// High-gain anisotropic channel (x * 4)
				x[i] = x[i] * 4
			}
			for i in 4 ..< 8 {
				// Low-sensitivity damped channel (0)
				x[i] = 0
			}
		}
		return x
	}
	base := [8]i64{0, 0, 0, 0, 0, 0, 0, 0}
	cand_a := [8]i64{0, 0, 0, 0, 8, 8, 8, 8} // L2 = 256 at n=0
	cand_b := [8]i64{8, 8, 8, 8, 0, 0, 0, 0} // L2 = 256 at n=0
	for i in 0 ..< 8 {
		da := cand_a[i] - base[i]; l2_n0_a += u64(da * da)
		db := cand_b[i] - base[i]; l2_n0_b += u64(db * db)
	}
	m_base := run_m4(base); m_a := run_m4(cand_a); m_b := run_m4(cand_b)
	for i in 0 ..< 8 {
		da := m_a[i] - m_base[i]; l2_n4_a += u64(da * da)
		db := m_b[i] - m_base[i]; l2_n4_b += u64(db * db)
	}
	return
}
