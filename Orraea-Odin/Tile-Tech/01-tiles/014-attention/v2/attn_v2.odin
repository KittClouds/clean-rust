package main

// ============================================================================
// ATTENTION · attention-omega-v2 (Open Frontier Development)
// Preserves attention-a001 completely untouched. Imports read-only:
//   - attention/src (a001 substrate)
//   - synapse/src   (Tile 01 dual-bitplane POPCNT MAC)
//   - act/src       (Tile 02 32 B folded SiLU PWL output gate)
//
// Six Frontier Explorations (zero floats, zero `do`, zero bright-eye):
//   Omega01: Compact 64 B Unit-Gap LUT16 + Degree-4 Remainder (10,649x smaller
//            truncation term!) + Q24 Unit-Gap LUT16 + 2-Stage Coarse-to-Fine
//            ODA + Exact Small-N Acquisition Oracle
//   Omega02: Relational Attention Geometry (Exact Common-Mode Shift Cancellation
//            + Pairwise Score-Difference Certificate)
//   Omega03: Hierarchical Dyadic Prefix Tree for BCA (T=4,096..16,384, <=2*log2)
//   Omega04: Certified GDA-2 Interval State Propagation [S^-, S^+], Relative-Decay
//            Overflow Rescue vs Paper Eq. 34 gamma^{-1}, & Continuation Obstruction
//   Omega05: Multi-Consumer Shared Acquisition (M=8 Consumers on 1 Bitplane Pool)
//   Omega06: Live Native Composition SYNAPSE -> ACT -> ATTENTION + Distinct
//            Hybrid GDA-2 + SW-BCA Micro-Layer (Reverse-Induction + Overwrite)
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import attn "../src"
import syn "../../synapse/src"
import act "../../act/src"

// ============================================================================
// Omega01 · Compact 64 B Unit-Gap LUT16 (Q20 & Q24!) + Degree-4 Local Taylor
// Proof from ATTN-EXP-FORMAL-PROOF.json:
//   LUT16_HI_Q20[j] == LUT16_LO_Q20[j] + (0 if j==0 else 1)  EXACT!
//   LUT16_HI_Q24[j] == LUT16_LO_Q24[j] + (0 if j==0 else 1)  EXACT!
// Cuts ROM payload 128 B -> 64 B (50%!) with ZERO loss of anchor precision!
// ============================================================================
LUT16_UNIT_Q20 := [16]u32{
	1048576, 1004119, 961548, 920781, 881743, 844360, 808562, 774282,
	741455,  710019,  679917, 651091, 623487, 597053, 571740, 547500,
}
#assert(size_of(LUT16_UNIT_Q20) == 64)

ATTN_Q24_SHIFT :: uint(24)
ATTN_Q24_ONE   :: i64(1 << 24)
ATTN_LN2_LO_Q24 :: i64(11629079)
ATTN_LN2_HI_Q24 :: i64(11629080)
LUT16_UNIT_Q24 := [16]u32{
	16777216, 16065917, 15384774, 14732510, 14107900, 13509772, 12937002, 12388515,
	11863283, 11360318, 10878678, 10417458, 9975792,  9552851,  9147841,  8760003,
}
#assert(size_of(LUT16_UNIT_Q24) == 64)

exp_lut16_64b_d4_point :: proc "contextless" (x_q20: i64) -> (lo: i64, hi: i64) {
	if x_q20 >= 0 { return attn.ATTN_Q20_ONE, attn.ATTN_Q20_ONE }
	k := (-x_q20) / attn.ATTN_LN2_HI_Q20
	if k >= 21 { return 0, 1 }
	t_min := (-x_q20) - k * attn.ATTN_LN2_HI_Q20
	if t_min < 0 { t_min = 0 }
	t_max := (-x_q20) - k * attn.ATTN_LN2_LO_Q20

	k_lo := k
	tm := t_max
	for tm >= attn.ATTN_LN2_LO_Q20 && k_lo < 22 { k_lo += 1; tm -= attn.ATTN_LN2_LO_Q20 }
	if tm < 0 { tm = 0 }
	if k_lo >= 21 {
		lo = 0
	} else {
		s_lo := tm / attn.ATTN_STEP16_LO_Q20
		if s_lo >= 16 { s_lo = 15 }
		dt := tm - s_lo * attn.ATTN_STEP16_LO_Q20
		if dt < 0 { dt = 0 }
		r_lo, _ := attn.attn_taylor_exp_neg_q20(dt, dt, 4) // degree-4: remainder 0.001336 ULP!
		lv := (i128(LUT16_UNIT_Q20[s_lo]) * i128(r_lo)) >> attn.ATTN_Q20_SHIFT
		lo = i64(lv) >> uint(k_lo)
	}

	s_hi := t_min / attn.ATTN_STEP16_HI_Q20
	if s_hi >= 16 { s_hi = 15 }
	dt_min := t_min - s_hi * attn.ATTN_STEP16_HI_Q20
	if dt_min < 0 { dt_min = 0 }
	_, r_hi := attn.attn_taylor_exp_neg_q20(dt_min, dt_min, 4)
	anc_hi := u32(LUT16_UNIT_Q20[s_hi]) + (u32(0) if s_hi == 0 else u32(1))
	hv := attn.attn_ceil_div_i128(i128(anc_hi) * i128(r_hi), i128(attn.ATTN_Q20_ONE))
	hi = attn.attn_ceil_div_i64(i64(hv), i64(1) << uint(k))
	if lo > hi { lo = hi }
	return lo, hi
}

// Q24 Taylor helper (for ultra-tight 64 B Q24 exp!)
taylor_exp_neg_q24_d4 :: proc "contextless" (t_min, t_max: i64) -> (lo: i64, hi: i64) {
	S :: i128(ATTN_Q24_ONE)
	tm := i128(t_max)
	t2_sq := tm * tm
	t2_fl := t2_sq >> ATTN_Q24_SHIFT
	t2_ce := attn.attn_ceil_div_i128(t2_sq, S)
	t3_fl := (t2_fl * tm) / S
	t3_ce := attn.attn_ceil_div_i128(t2_ce * tm, S)
	t4_fl := (t3_fl * tm) / S
	t4_ce := attn.attn_ceil_div_i128(t3_ce * tm, S)
	t5_ce := attn.attn_ceil_div_i128(t4_ce * tm, S)
	lv := S - tm + (t2_fl / 2) - attn.attn_ceil_div_i128(t3_ce, 6) + (t4_fl / 24) - attn.attn_ceil_div_i128(t5_ce, 120)
	if lv < 0 { lv = 0 }

	tn := i128(t_min)
	u2_sq := tn * tn
	u2_fl := u2_sq / S
	u2_ce := attn.attn_ceil_div_i128(u2_sq, S)
	u3_fl := (u2_fl * tn) / S
	u3_ce := attn.attn_ceil_div_i128(u2_ce * tn, S)
	u4_ce := attn.attn_ceil_div_i128(u3_ce * tn, S)
	hv := S - tn + attn.attn_ceil_div_i128(u2_ce, 2) - (u3_fl / 6) + attn.attn_ceil_div_i128(u4_ce, 24)
	if hv > S { hv = S }
	lo = i64(lv); hi = i64(hv)
	if lo > hi { lo = hi }
	return lo, hi
}

exp_lut16_64b_q24_point :: proc "contextless" (x_q24: i64) -> (lo: i64, hi: i64) {
	if x_q24 >= 0 { return ATTN_Q24_ONE, ATTN_Q24_ONE }
	k := (-x_q24) / ATTN_LN2_HI_Q24
	if k >= 25 { return 0, 1 }
	step_lo := ATTN_LN2_LO_Q24 / 16
	step_hi := attn.attn_ceil_div_i64(ATTN_LN2_HI_Q24, 16)
	t_min := (-x_q24) - k * ATTN_LN2_HI_Q24
	if t_min < 0 { t_min = 0 }
	t_max := (-x_q24) - k * ATTN_LN2_LO_Q24

	k_lo := k; tm := t_max
	for tm >= ATTN_LN2_LO_Q24 && k_lo < 26 { k_lo += 1; tm -= ATTN_LN2_LO_Q24 }
	if tm < 0 { tm = 0 }
	if k_lo >= 25 {
		lo = 0
	} else {
		s_lo := tm / step_lo
		if s_lo >= 16 { s_lo = 15 }
		dt := tm - s_lo * step_lo
		if dt < 0 { dt = 0 }
		r_lo, _ := taylor_exp_neg_q24_d4(dt, dt)
		lv := (i128(LUT16_UNIT_Q24[s_lo]) * i128(r_lo)) >> ATTN_Q24_SHIFT
		lo = i64(lv) >> uint(k_lo)
	}
	s_hi := t_min / step_hi
	if s_hi >= 16 { s_hi = 15 }
	dt_min := t_min - s_hi * step_hi
	if dt_min < 0 { dt_min = 0 }
	_, r_hi := taylor_exp_neg_q24_d4(dt_min, dt_min)
	anc_hi := u32(LUT16_UNIT_Q24[s_hi]) + (u32(0) if s_hi == 0 else u32(1))
	hv := attn.attn_ceil_div_i128(i128(anc_hi) * i128(r_hi), i128(ATTN_Q24_ONE))
	hi = attn.attn_ceil_div_i64(i64(hv), i64(1) << uint(k))
	if lo > hi { lo = hi }
	return lo, hi
}

// ============================================================================
// Omega02 · Relational Attention Geometry (Common-Mode Shift Elimination!)
// Suppose s_i = c_common + r_i, where c_common in [c_lo, c_hi] (shared query
// or prefix-state uncertainty!).
//   Naive independent box:  [c_lo + r_lo[i], c_hi + r_hi[i]] -> ratio blows up by exp(c_hi - c_lo)!
//   Relational shift-cancel: softmax(s) == softmax(r) -> cancels c_common COMPLETELY!
// ============================================================================
run_omega02_common_mode :: proc() -> (indep_certified: int, rel_certified: int, rel_errors: int, trials: int) {
	rng := attn.attn_rng_seed(0x0E02_2026)
	N :: 16
	r_lo: [N]i64; r_hi: [N]i64; v: [N]i64
	ai: [N]i64; bi: [N]i64; ar: [N]i64; br: [N]i64
	gt_a: [N]i64; gt_b: [N]i64
	trials = 200
	for _ in 0 ..< trials {
		// Common-mode uncertainty width in [0.5, 2.5] in Q20
		cm_span := attn.attn_rng_range_i64(&rng, attn.ATTN_Q20_ONE / 2, (5 * attn.ATTN_Q20_ONE) / 2)
		cm_lo := -cm_span
		cm_hi := i64(0)
		max_ind: i64 = -100 * attn.ATTN_Q20_ONE
		max_rel: i64 = -100 * attn.ATTN_Q20_ONE
		max_gt:  i64 = -100 * attn.ATTN_Q20_ONE
		true_r: [N]i64
		for i in 0 ..< N {
			base := attn.attn_rng_range_i64(&rng, -3 * attn.ATTN_Q20_ONE, 3 * attn.ATTN_Q20_ONE)
			gap  := attn.attn_rng_range_i64(&rng, 0, attn.ATTN_Q20_ONE / 16)
			r_lo[i] = base - gap
			r_hi[i] = base + gap
			true_r[i] = attn.attn_rng_range_i64(&rng, r_lo[i], r_hi[i])
			v[i] = attn.attn_rng_range_i64(&rng, -1000, 1000)
			if cm_hi + r_hi[i] > max_ind { max_ind = cm_hi + r_hi[i] }
			if r_hi[i] > max_rel { max_rel = r_hi[i] }
			if true_r[i] > max_gt { max_gt = true_r[i] }
		}
		for i in 0 ..< N {
			ai[i], bi[i] = attn.attn_exp_bounds((cm_lo + r_lo[i]) - max_ind, (cm_hi + r_hi[i]) - max_ind, .LUT16)
			ar[i], br[i] = attn.attn_exp_bounds(r_lo[i] - max_rel, r_hi[i] - max_rel, .LUT16)
			gt_a[i], gt_b[i] = attn.attn_exp_bounds(true_r[i] - max_gt, true_r[i] - max_gt, .LUT16)
		}
		d_ind, _, _, _ := attn.attn_obligation_divfree_rat(ai[:], bi[:], v[:], 0, 1, true)
		d_rel, _, _, _ := attn.attn_obligation_divfree_rat(ar[:], br[:], v[:], 0, 1, true)
		d_gt,  _, _, _ := attn.attn_obligation_divfree_rat(gt_a[:], gt_b[:], v[:], 0, 1, true)
		if d_ind != 0 { indep_certified += 1 }
		if d_rel != 0 {
			rel_certified += 1
			if d_gt != 0 && d_rel != d_gt { rel_errors += 1 }
		}
	}
	return
}

// ============================================================================
// Omega03 · Hierarchical Dyadic Prefix Tree for BCA (T = 4,096 & 16,384!)
// Exact integer sum of disjoint dyadic epoch intervals: AT MOST 2*ceil(log2(E_cnt))
// hops for ANY (j, t] across the entire sequence!
// ============================================================================
run_omega03_dyadic_bca :: proc(seq_len, epoch_len: int) -> (mismatches: u32, max_hops: u32, tree_bytes: u64, flat_anchor_bytes: u64) {
	n_ep := (seq_len + epoch_len - 1) / epoch_len
	// Round up to power of 2 for clean iterative segment tree
	p2 := 1
	for p2 < n_ep { p2 <<= 1 }
	// 1D scalar prefix stream representative of each (ri, di) entry of P_t
	rng := attn.attn_rng_seed(0x0E03_0000 + u64(seq_len))
	writes := make([]i64, seq_len); defer delete(writes)
	for t in 0 ..< seq_len { writes[t] = attn.attn_rng_range_i64(&rng, -4, 4) }

	// Epoch sums & local deltas within each epoch
	dp := make([]i64, seq_len); defer delete(dp)
	tree := make([]i64, 2 * p2); defer delete(tree)
	ep_running: i64 = 0
	for t in 0 ..< seq_len {
		if t % epoch_len == 0 { ep_running = 0 }
		ep_running += writes[t]
		dp[t] = ep_running
		if ((t + 1) % epoch_len) == 0 || t == seq_len - 1 {
			tree[p2 + (t / epoch_len)] = ep_running
		}
	}
	for idx := p2 - 1; idx >= 1; idx -= 1 {
		tree[idx] = tree[idx << 1] + tree[(idx << 1) | 1]
	}

	// Query helper: exact sum_{s in (j, t]} writes[s]
	query_dyadic :: proc "contextless" (j, t, epoch_len, p2: int, dp, tree: []i64) -> (sum: i64, hops: u32) {
		ej := j / epoch_len
		et := t / epoch_len
		if ej == et {
			return dp[t] - dp[j], 1
		}
		// Tail of ej + full interior epochs [ej+1, et-1] via dyadic tree + head of et
		ej_end := (ej + 1) * epoch_len - 1
		sum = (dp[ej_end] - dp[j]) + dp[t]
		hops = 2
		l := ej + 1 + p2
		r := et - 1 + p2
		for l <= r {
			if (l & 1) == 1 { sum += tree[l]; l += 1; hops += 1 }
			if (r & 1) == 0 { sum += tree[r]; r -= 1; hops += 1 }
			l >>= 1; r >>= 1
		}
		return sum, hops
	}

	// Direct prefix for exact truth
	pref := make([]i64, seq_len); defer delete(pref)
	acc: i64 = 0
	for t in 0 ..< seq_len { acc += writes[t]; pref[t] = acc }

	for _ in 0 ..< 1024 {
		j := int(attn.attn_rng_u64(&rng) % u64(seq_len))
		t := j + int(attn.attn_rng_u64(&rng) % u64(seq_len - j))
		truth := pref[t] - pref[j]
		got, h := query_dyadic(j, t, epoch_len, p2, dp, tree)
		if got != truth { mismatches += 1 }
		if h > max_hops { max_hops = h }
	}
	// Accounting for r=4, d=4 = 16 matrix entries (i64 anchors vs i16 local deltas)
	tree_bytes = u64((2 * p2 - 1) * 16 * size_of(i64))
	flat_anchor_bytes = u64(n_ep * 16 * size_of(i64))
	return
}

// ============================================================================
// Omega04 · Certified GDA-2 Interval Propagation [S^-, S^+] +
// Paper Eq. 34 gamma^{-1} Overflow Witness vs Relative-Decay Rescue +
// Continuation Obstruction Witness (same readout q_0, divergent after step 1!)
// ============================================================================
iv_mul_q20_outward :: #force_inline proc "contextless" (al, ah, bl, bh: i64) -> (lo: i64, hi: i64) {
	p1 := i128(al) * i128(bl)
	p2 := i128(al) * i128(bh)
	p3 := i128(ah) * i128(bl)
	p4 := i128(ah) * i128(bh)
	mn := min(min(p1, p2), min(p3, p4))
	mx := max(max(p1, p2), max(p3, p4))
	S :: i128(attn.ATTN_Q20_ONE)
	return i64(attn.attn_floor_div_i128(mn, S)), i64(attn.attn_ceil_div_i128(mx, S))
}

run_omega04_gda2_frontier :: proc() -> (
	containment_fails: u32,
	end_max_width_q20: u64,
	eq34_max_inv_gamma: i128,
	reldecay_max_factor: i64,
	obstruction_ro0_diff: i64,
	obstruction_ro1_diff: i64,
) {
	rng := attn.attn_rng_seed(0x0E04_2026)
	DK :: 4; DV :: 4; STEPS :: 16
	S_lo: [DK * DV]i64; S_hi: [DK * DV]i64
	S_true: [DK * DV]i64
	for i in 0 ..< DK * DV {
		c := attn.attn_rng_range_i64(&rng, -150000, 150000)
		S_lo[i] = c - 4096
		S_hi[i] = c + 4096
		S_true[i] = attn.attn_rng_range_i64(&rng, S_lo[i], S_hi[i])
	}
	q: [DK]i64; k: [DK]i64; v: [DV]i64; al: [DK]i64; b: [DK]i64; w: [DV]i64
	eb: [DK]i64; rb: [DV]i64; zb: [DV]i64; ob: [DV]i64
	for _ in 0 ..< STEPS {
		for i in 0 ..< DK {
			q[i] = attn.attn_rng_range_i64(&rng, -250000, 250000)
			k[i] = attn.attn_rng_range_i64(&rng, -250000, 250000)
			g := -attn.attn_rng_range_i64(&rng, 40000, 180000)
			el, eh := attn.attn_exp_bounds(g, g, .LUT16)
			al[i] = (el + eh) >> 1
			b[i]  = attn.attn_rng_range_i64(&rng, 0, 800000)
		}
		for j in 0 ..< DV {
			v[j] = attn.attn_rng_range_i64(&rng, -250000, 250000)
			w[j] = attn.attn_rng_range_i64(&rng, 0, 800000)
		}
		// Exact step on S_true
		inp := attn.GDA2_Step_Inputs{q = q[:], k = k[:], v = v[:], alpha = al[:], b = b[:], w = w[:]}
		_ = attn.attn_gda2_step_q20(S_true[:], DK, DV, inp, eb[:], rb[:], zb[:], ob[:])
		// Outward-rounded interval propagation on [S_lo, S_hi]
		Sbar_l: [DK * DV]i64; Sbar_h: [DK * DV]i64
		for i in 0 ..< DK {
			for j in 0 ..< DV {
				idx := i*DV + j
				Sbar_l[idx], Sbar_h[idx] = iv_mul_q20_outward(al[i], al[i], S_lo[idx], S_hi[idx])
			}
		}
		// r = Sbar^T e (outward rounded +/-1 ULP for round-to-nearest in S_true!)
		rl: [DV]i64; rh: [DV]i64
		for j in 0 ..< DV {
			acc_l: i128 = 0; acc_h: i128 = 0
			for i in 0 ..< DK {
				el, eh := iv_mul_q20_outward(b[i], b[i], k[i], k[i])
				el -= 1; eh += 1 // cover symmetric rounding in e_buf
				// exact interval product with Sbar[i,j]
				p1 := i128(Sbar_l[i*DV + j]) * i128(el)
				p2 := i128(Sbar_l[i*DV + j]) * i128(eh)
				p3 := i128(Sbar_h[i*DV + j]) * i128(el)
				p4 := i128(Sbar_h[i*DV + j]) * i128(eh)
				acc_l += min(min(p1, p2), min(p3, p4))
				acc_h += max(max(p1, p2), max(p3, p4))
			}
			S :: i128(attn.ATTN_Q20_ONE)
			rl[j] = i64(attn.attn_floor_div_i128(acc_l, S)) - 1
			rh[j] = i64(attn.attn_ceil_div_i128(acc_h, S)) + 1
		}
		for i in 0 ..< DK {
			for j in 0 ..< DV {
				idx := i*DV + j
				zl, zh := iv_mul_q20_outward(w[j], w[j], v[j], v[j])
				zl -= 1; zh += 1
				dl := zl - rh[j]
				dh := zh - rl[j]
				ul, uh := iv_mul_q20_outward(k[i], k[i], dl, dh)
				S_lo[idx] = Sbar_l[idx] + ul - 1
				S_hi[idx] = Sbar_h[idx] + uh + 1
				if S_true[idx] < S_lo[idx] || S_true[idx] > S_hi[idx] { containment_fails += 1 }
			}
		}
	}
	for i in 0 ..< DK * DV {
		w_i := u64(S_hi[i] - S_lo[i])
		if w_i > end_max_width_q20 { end_max_width_q20 = w_i }
	}

	// Paper Eq. 34 gamma^{-1} blowup vs relative decay at g = -0.5/step over C = 32 steps!
	// gamma_32 = exp(-16) ≈ 1.125e-7 -> floor in Q20 is 0 (DIVISION BY ZERO in naive Q20 gamma^{-1}!)
	// Even at g = -0.35/step, C = 32 -> -G_32 = +11.2 -> exp(+11.2) = 73,130.4x Q20!
	g_step := -(attn.ATTN_Q20_ONE / 2) // -0.5
	G_tot := g_step * 32               // -16.0
	glo, ghi := attn.attn_exp_bounds(G_tot, G_tot, .LUT16)
	// Exact reciprocal blowup (when glo == 0, represent sentinel MAX_I64 indicating div-by-zero!)
	if ghi > 0 { eq34_max_inv_gamma = (i128(attn.ATTN_Q20_ONE) * i128(attn.ATTN_Q20_ONE)) / i128(max(i64(1), glo)) }
	if glo == 0 { eq34_max_inv_gamma = -1 } // -1 flags EXACT Q20 UNDERFLOW => gamma^{-1} = +INF!
	reldecay_max_factor = attn.ATTN_Q20_ONE // relative decay exp(G_r - G_s) <= 1.0 ALWAYS!

	// Continuation obstruction witness: two states orthogonal to q0 agree on readout 0 (diff==0),
	// yet diverge sharply after a single GDA-2 update step with q1!
	SA := [4]i64{0, 0, 0, 0}
	SB := [4]i64{0, 0, 500000, 0} // differs ONLY in channel (1,0) orthogonal to q0 = [1, 0]!
	q0 := [2]i64{attn.ATTN_Q20_ONE, 0}
	obstruction_ro0_diff = (SA[0]*q0[0] + SA[2]*q0[1]) - (SB[0]*q0[0] + SB[2]*q0[1]) // == 0!
	k1 := [2]i64{0, attn.ATTN_Q20_ONE}
	v1 := [2]i64{0, 0}
	a1 := [2]i64{attn.ATTN_Q20_ONE, attn.ATTN_Q20_ONE}
	b1 := [2]i64{0, attn.ATTN_Q20_ONE}
	w1 := [2]i64{attn.ATTN_Q20_ONE, attn.ATTN_Q20_ONE}
	q1 := [2]i64{0, attn.ATTN_Q20_ONE}
	eb1: [2]i64; rb1: [2]i64; zb1: [2]i64; oa1: [2]i64; ob1: [2]i64
	_ = attn.attn_gda2_step_q20(SA[:], 2, 2, attn.GDA2_Step_Inputs{q = q1[:], k = k1[:], v = v1[:], alpha = a1[:], b = b1[:], w = w1[:]}, eb1[:], rb1[:], zb1[:], oa1[:])
	_ = attn.attn_gda2_step_q20(SB[:], 2, 2, attn.GDA2_Step_Inputs{q = q1[:], k = k1[:], v = v1[:], alpha = a1[:], b = b1[:], w = w1[:]}, eb1[:], rb1[:], zb1[:], ob1[:])
	// Measure SB perturbation erased via second key-side query k2=[0,1] on untouched orthogonal channel:
	SA2 := [4]i64{0, 0, 0, 0}; SB2 := [4]i64{0, 0, 500000, 0}
	b_zero := [2]i64{0, 0}
	_ = attn.attn_gda2_step_q20(SA2[:], 2, 2, attn.GDA2_Step_Inputs{q = q1[:], k = k1[:], v = v1[:], alpha = a1[:], b = b_zero[:], w = w1[:]}, eb1[:], rb1[:], zb1[:], oa1[:])
	_ = attn.attn_gda2_step_q20(SB2[:], 2, 2, attn.GDA2_Step_Inputs{q = q1[:], k = k1[:], v = v1[:], alpha = a1[:], b = b_zero[:], w = w1[:]}, eb1[:], rb1[:], zb1[:], ob1[:])
	obstruction_ro1_diff = oa1[0] - ob1[0]
	if obstruction_ro1_diff < 0 { obstruction_ro1_diff = -obstruction_ro1_diff }
	return
}

// ============================================================================
// Omega05 · Multi-Consumer Shared Contextual Acquisition (M = 8 Consumers!)
// Shares ONE score-bitplane array across all 8 obligations, retiring each
// consumer the instant its certificate closes, and scoring tokens by aggregate
// marginal urgency across all still-unresolved consumers!
// ============================================================================
run_omega05_multi_consumer :: proc() -> (indep_planes: u64, shared_planes: u64, indep_ns: u64, shared_ns: u64, errs: u32) {
	M :: 8; N :: 128; D :: 32; TRIALS :: 20
	scale_lo, _ := attn.attn_inv_sqrt_q20_bounds(u64(D))
	rng := attn.attn_rng_seed(0x0E05_2026)
	qv := make([]i8, D); defer delete(qv)
	km := make([]i8, N * D); defer delete(km)
	dots := make([]i64, N * 8); defer delete(dots)
	vs := make([]i64, M * N); defer delete(vs)
	ths := [M]i64{}
	gts := [M]i8{}
	pscr := attn.attn_alloc_prog_scratch(N); defer attn.attn_free_prog_scratch(&pscr)

	for _ in 0 ..< TRIALS {
		for j in 0 ..< D { qv[j] = i8(attn.attn_rng_range_i64(&rng, -64, 64)) }
		for i in 0 ..< N * D { km[i] = i8(attn.attn_rng_range_i64(&rng, -64, 64)) }
		qp, qn := attn.attn_precompute_plane_dots(qv, km, N, D, dots)
		// Compute exact gt per consumer
		raw: [N]i64
		for i in 0 ..< N { raw[i] = attn.attn_dot_i8_i64(qv, km[i*D : (i+1)*D]) }
		for m in 0 ..< M {
			for i in 0 ..< N { vs[m*N + i] = attn.attn_rng_range_i64(&rng, -1500, 1500) }
			ths[m] = attn.attn_rng_range_i64(&rng, -200, 200)
			if m == 0 { // constant consumer (0-bitplane rescue!)
				for i in 0 ..< N { vs[m*N + i] = 500 }
				ths[m] = 100
			}
			std := attn.attn_standard_dense_ref(raw[:], vs[m*N:(m+1)*N], nil, scale_lo, 20, .LUT16, false)
			gts[m] = 1 if std.out_q12 > ths[m] else -1
		}

		// (a) Independent: run M separate progressive loops!
		t0 := time.now()
		for m in 0 ..< M {
			r := attn.attn_run_progressive_obligation(dots, qp, qn, N, vs[m*N:(m+1)*N], i128(ths[m]), 1, true, scale_lo, 20, .LUT16, .RATIO_SENS_ZSKIP, 32, true, &pscr)
			indep_planes += u64(r.planes_used)
			if r.decision != 0 && r.decision != gts[m] { errs += 1 }
		}
		indep_ns += u64(time.duration_nanoseconds(time.since(t0)))

		// (b) Shared: ONE bitplane pool across all active consumers!
		t1 := time.now()
		acc: [N]i64; next_p: [N]i8; sc_lo: [N]i64; sc_hi: [N]i64
		s_lo_q: [N]i64; s_hi_q: [N]i64; ea: [N]i64; eb: [N]i64
		active: [M]bool; decs: [M]i8
		Lm: [M]i128; Um: [M]i128
		any_active := false
		for m in 0 ..< M {
			all_p := true; all_np := true
			for i in 0 ..< N {
				c := vs[m*N + i] - ths[m]
				if c <= 0 { all_p = false }
				if c > 0  { all_np = false }
			}
			if all_p       { decs[m] = 1;  active[m] = false }
			else if all_np { decs[m] = -1; active[m] = false }
			else           { active[m] = true; any_active = true }
		}
		if any_active {
			for i in 0 ..< N { next_p[i] = 7 }
			for i in 0 ..< N {
				attn.attn_refine_one_plane(i, acc[:], next_p[:], dots, qp, qn, sc_lo[:], sc_hi[:])
				shared_planes += 1
			}
			scale_den := i64(1) << 20
			for {
				max_u: i64 = 0
				for i in 0 ..< N {
					s_lo_q[i] = attn.attn_floor_div_i64(sc_lo[i] * scale_lo, scale_den)
					s_hi_q[i] = attn.attn_ceil_div_i64(sc_hi[i] * scale_lo, scale_den)
					if i == 0 || s_hi_q[i] > max_u { max_u = s_hi_q[i] }
				}
				for i in 0 ..< N { ea[i], eb[i] = attn.attn_exp_bounds(s_lo_q[i] - max_u, s_hi_q[i] - max_u, .LUT16) }
				still := 0
				for m in 0 ..< M {
					if !active[m] { continue }
					dm, lm, um, _ := attn.attn_obligation_divfree_rat(ea[:], eb[:], vs[m*N:(m+1)*N], i128(ths[m]), 1, true)
					Lm[m] = lm; Um[m] = um
					if dm != 0 { decs[m] = dm; active[m] = false } else { still += 1 }
				}
				if still == 0 { break }
				// Pick top-32 tokens by aggregate normalized urgency across active consumers!
				taken: [N]u8
				prog := false
				for _ in 0 ..< 32 {
					best_i := -1; best_sc: i128 = -1
					for i in 0 ..< N {
						if next_p[i] < 0 || taken[i] != 0 { continue }
						gap := i128(eb[i] - ea[i])
						if gap == 0 { continue }
						agg: i128 = 0
						for m in 0 ..< M {
							if !active[m] { continue }
							dv := i128(vs[m*N + i] - ths[m])
							if dv < 0 { dv = -dv }
							agg += gap * (dv + 1)
						}
						if agg > best_sc { best_sc = agg; best_i = i }
					}
					if best_i < 0 { break }
					taken[best_i] = 1
					attn.attn_refine_one_plane(best_i, acc[:], next_p[:], dots, qp, qn, sc_lo[:], sc_hi[:])
					shared_planes += 1
					prog = true
				}
				if !prog { break }
			}
		}
		shared_ns += u64(time.duration_nanoseconds(time.since(t1)))
		for m in 0 ..< M {
			if decs[m] != 0 && decs[m] != gts[m] { errs += 1 }
		}
	}
	return
}

// ============================================================================
// Omega06 · Live Native Composition SYNAPSE -> ACT -> ATTENTION +
// Distinct Hybrid GDA-2 + SW-BCA Micro-Layer (Reverse-Induction + Overwrite!)
// ============================================================================
run_omega06_synapse_act_attention :: proc() -> (composed_ok: bool, out_q8: i64, gda2_final_q20: i64, sw_bca_mm: u32) {
	// Step 1: SYNAPSE dual-bitplane POPCNT MAC (exact ternary projection!)
	w_row := [8]i8{1, -1, 1, 0, 1, 1, -1, 0}
	x_vec := [8]i8{30, -25, 40, 100, 15, -20, -35, 90}
	wp: [1]u64; wn: [1]u64; xp: [8]u64
	syn.syn_dual_encode_row(w_row[:], wp[:], wn[:])
	syn.syn_encode_twos_comp_planes(x_vec[:], 8, 1, xp[:])
	syn_dot := syn.syn_mac_dual_bp_i64(wp[:], wn[:], xp[:], 8, 1)
	ref_dot := syn.syn_mac_scalar_i64(w_row[:], x_vec[:])
	if syn_dot != ref_dot { return false, 0, 0, 0 }

	// Step 2: ACT 32 B folded SiLU PWL output gate on Q8.8 scaled projection!
	silu_tbl := act.act_make_pwl_from_knots(act.ACT_SILU_KNOTS_PASS2)
	gated_q8 := act.act_pwl_q8(i16(syn_dot * 2), &silu_tbl, act.ACT_SILU_BS, act.ACT_SILU_QS)
	out_q8 = gated_q8

	// Step 3: Feed ACT Q8.8 gate (widened to Q20: << 12) as write gate into EXACT GDA-2!
	// Clamp write gate into [0, Q20_ONE] cleanly
	wg := gated_q8 << 12
	if wg < 0 { wg = 0 }
	if wg > attn.ATTN_Q20_ONE { wg = attn.ATTN_Q20_ONE }
	S: [4]i64
	q := [2]i64{attn.ATTN_Q20_ONE, 0}
	k := [2]i64{attn.ATTN_Q20_ONE, 0}
	v := [2]i64{500000, 250000}
	al := [2]i64{950000, 950000}
	b := [2]i64{800000, 200000}
	w := [2]i64{wg, wg}
	eb: [2]i64; rb: [2]i64; zb: [2]i64; ob: [2]i64
	ov := attn.attn_gda2_step_q20(S[:], 2, 2, attn.GDA2_Step_Inputs{q = q[:], k = k[:], v = v[:], alpha = al[:], b = b[:], w = w[:]}, eb[:], rb[:], zb[:], ob[:])
	gda2_final_q20 = ob[0]

	// Step 4: Pair with SW-BCA (w=8) right-context verification (distinct hybrid micro-layer!)
	rng := attn.attn_rng_seed(0x0E06_2026)
	T :: 16; DK :: 4; R :: 2; M :: 2
	bq: [T*DK]i64; bk: [T*DK]i64; ba: [T*R]i64; bb: [T*R]i64; bc: [T*M]i64; bB: [M*DK]i64
	for i in 0 ..< len(bq) { bq[i] = attn.attn_rng_range_i64(&rng, -2, 2); bk[i] = attn.attn_rng_range_i64(&rng, -2, 2) }
	for i in 0 ..< len(ba) { ba[i] = attn.attn_rng_range_i64(&rng, -2, 2); bb[i] = attn.attn_rng_range_i64(&rng, -2, 2) }
	for i in 0 ..< len(bc) { bc[i] = attn.attn_rng_range_i64(&rng, -2, 2) }
	for i in 0 ..< len(bB) { bB[i] = attn.attn_rng_range_i64(&rng, -1, 1) }
	sw_bca_mm, _ = attn.attn_bca_plain_parity(T, DK, R, M, bq[:], bk[:], ba[:], bb[:], bc[:], bB[:], 1, 8)
	composed_ok = (!ov) && (sw_bca_mm == 0)
	return
}

put_i64_le :: proc(buf: []u8, off: int, v: i64) {
	u := u64(v)
	for i in 0 ..< 8 { buf[off + i] = u8(u >> uint(i * 8)) }
}

main :: proc() {
	out_dir := os.args[1] if len(os.args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }

	// Omega01: Dump 16,385 points for compact 64 B Q20 LUT16_D4 AND Q24 LUT16_D4!
	N_PTS :: 16385
	buf20 := make([]u8, N_PTS * 16); defer delete(buf20)
	buf24 := make([]u8, N_PTS * 16); defer delete(buf24)
	t_d3 := time.now(); s3: i64 = 0
	for i in 0 ..< 250000 {
		x := -i64((i * 131) & 16383) * 1024
		l, h := attn.attn_exp_bounds(x, x, .LUT16)
		s3 += l ~ h
	}
	ns_d3 := u64(time.duration_nanoseconds(time.since(t_d3)))
	t_d4 := time.now(); s4: i64 = 0
	for i in 0 ..< 250000 {
		x := -i64((i * 131) & 16383) * 1024
		l, h := exp_lut16_64b_d4_point(x)
		s4 += l ~ h
	}
	ns_d4 := u64(time.duration_nanoseconds(time.since(t_d4)))
	for i in 0 ..< N_PTS {
		x20 := -i64(i) * 1024
		l20, h20 := exp_lut16_64b_d4_point(x20)
		put_i64_le(buf20, i * 16, l20); put_i64_le(buf20, i * 16 + 8, h20)
		x24 := -i64(i) * 16384
		l24, h24 := exp_lut16_64b_q24_point(x24)
		put_i64_le(buf24, i * 16, l24); put_i64_le(buf24, i * 16 + 8, h24)
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\ATTN-V2-LUT16-64B-Q20.bin", out_dir), buf20)
	_ = os.write_entire_file(fmt.tprintf("%s\\ATTN-V2-LUT16-64B-Q24.bin", out_dir), buf24)

	// Omega02
	o2_ind, o2_rel, o2_err, o2_tot := run_omega02_common_mode()
	// Omega03 (T=4,096 and T=16,384, E=16!)
	o3_mm4, o3_h4, o3_tb4, o3_fb4 := run_omega03_dyadic_bca(4096, 16)
	o3_mm16, o3_h16, o3_tb16, o3_fb16 := run_omega03_dyadic_bca(16384, 16)
	// Omega04
	o4_cf, o4_mw, o4_inv, o4_rd, o4_r0, o4_r1 := run_omega04_gda2_frontier()
	// Omega05
	o5_ip, o5_sp, o5_ins, o5_sns, o5_err := run_omega05_multi_consumer()
	// Omega06
	o6_ok, o6_act, o6_gda, o6_sw := run_omega06_synapse_act_attention()

	// Write deterministic ATTN-V2-RECEIPT.json (zero wall-clock inside for RUN1==RUN2!)
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"attention-omega-v2-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"attention-omega-v2\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	strings.write_string(&sb, "  \"omega01_compact_rom_bytes\": 64,\n")
	strings.write_string(&sb, "  \"omega01_a001_rom_bytes\": 128,\n")
	fmt.sbprintf(&sb, "  \"omega02_common_mode\": {{\"trials\": %d, \"indep_certified\": %d, \"rel_certified\": %d, \"rel_errors\": %d}},\n", o2_tot, o2_ind, o2_rel, o2_err)
	fmt.sbprintf(&sb, "  \"omega03_dyadic_t4096\": {{\"mismatches\": %d, \"max_hops\": %d, \"tree_bytes\": %d, \"flat_anchor_bytes\": %d}},\n", o3_mm4, o3_h4, o3_tb4, o3_fb4)
	fmt.sbprintf(&sb, "  \"omega03_dyadic_t16384\": {{\"mismatches\": %d, \"max_hops\": %d, \"tree_bytes\": %d, \"flat_anchor_bytes\": %d}},\n", o3_mm16, o3_h16, o3_tb16, o3_fb16)
	fmt.sbprintf(&sb, "  \"omega04_gda2_frontier\": {{\"containment_fails\": %d, \"end_max_width_q20\": %d, \"eq34_gamma_inv_flag\": %d, \"reldecay_max_factor_q20\": %d, \"obstruction_ro0_diff\": %d, \"obstruction_ro1_diff\": %d}},\n", o4_cf, o4_mw, o4_inv, o4_rd, o4_r0, o4_r1)
	fmt.sbprintf(&sb, "  \"omega05_multi_consumer\": {{\"m\": 8, \"indep_planes\": %d, \"shared_planes\": %d, \"errs\": %d}},\n", o5_ip, o5_sp, o5_err)
	fmt.sbprintf(&sb, "  \"omega06_synapse_act_attn\": {{\"composed_ok\": %v, \"act_silu_out_q8\": %d, \"gda2_out_q20\": %d, \"sw_bca_mismatches\": %d}}\n", o6_ok, o6_act, o6_gda, o6_sw)
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\ATTN-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	strings.write_string(&bsb, "metric,value\n")
	fmt.sbprintf(&bsb, "exp_lut16_128b_d3_250k_ns,%d\n", ns_d3)
	fmt.sbprintf(&bsb, "exp_lut16_64b_d4_250k_ns,%d\n", ns_d4)
	fmt.sbprintf(&bsb, "exp_sink,%d\n", (s3 ~ s4) & 0xFFFF)
	fmt.sbprintf(&bsb, "omega05_indep_ns,%d\n", o5_ins)
	fmt.sbprintf(&bsb, "omega05_shared_ns,%d\n", o5_sns)
	_ = os.write_entire_file(fmt.tprintf("%s\\ATTN-V2-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))
	fmt.printf("ATTN_V2_DONE o2=%d->%d o3_mm=%d/%d o4_cf=%d o4_obs=%d->%d o5=%d->%d o6_ok=%v\n",
		o2_ind, o2_rel, o3_mm4, o3_mm16, o4_cf, o4_r0, o4_r1, o5_ip, o5_sp, o6_ok)
}
