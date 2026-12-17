package syve

import "core:math"
import "core:simd"

// Prior multiplier for document prior (log2(beta(d)) <= 0).
scorer_prior_scale :: #force_inline proc "contextless" (idx: ^Syve_Index, scorer: Scorer_Kind) -> f32 {
	#partial switch scorer {
	case .MLM_QLD_Bits: return 1.0
	case .LXQ_Plus:     return FUSION_ETA * idx.kappa_lxq
	case .BXQ_Plus:     return FUSION_ETA * idx.kappa_bxq
	}
	return 0.0
}

// Pure Information-Based normalized TF over active fields in block (zero divisions).
compute_t_ib :: #force_inline proc "contextless" (
	dh:          ^Doc_Hot,
	tfs:         ^[MAX_FIELDS][BLOCK_SIZE]u16,
	slot:        int,
	active_mask: u8,
) -> f32 {
	acc: f32 = 0.0
	if (active_mask & 0x01) != 0 { acc += f32(tfs[0][slot]) * dh.ib_mul[0] }
	if (active_mask & 0x02) != 0 { acc += f32(tfs[1][slot]) * dh.ib_mul[1] }
	if (active_mask & 0x04) != 0 { acc += f32(tfs[2][slot]) * dh.ib_mul[2] }
	if (active_mask & 0x08) != 0 { acc += f32(tfs[3][slot]) * dh.ib_mul[3] }
	return acc
}

// Per-field bounded MLM TF: x = tf * mlm_mul / ref (avg-length units, tf=1 avg doc -> 1.0), soft cap (1+a)x/(1+ax),
// rescaled by ref. Keeps MLM-QLD's P(t|C) and beta(d) prior intact while capping per-field tf stuffing at (1+1/a)*ref.
mlm_field_term :: #force_inline proc "contextless" (idx: ^Syve_Index, dh: ^Doc_Hot, f: int, tf: u16) -> f32 {
	x := f32(tf) * dh.mlm_mul[f] * idx.mlm_inv_ref[f]
	s := ((1.0 + MLM_SAT_ALPHA) * x) / (1.0 + MLM_SAT_ALPHA * x)
	return s * idx.mlm_ref[f]
}

// Saturated MLM normalized TF over active fields in block.
compute_t_mlm :: #force_inline proc "contextless" (
	idx:         ^Syve_Index,
	dh:          ^Doc_Hot,
	tfs:         ^[MAX_FIELDS][BLOCK_SIZE]u16,
	slot:        int,
	active_mask: u8,
) -> f32 {
	acc: f32 = 0.0
	if (active_mask & 0x01) != 0 { acc += mlm_field_term(idx, dh, 0, tfs[0][slot]) }
	if (active_mask & 0x02) != 0 { acc += mlm_field_term(idx, dh, 1, tfs[1][slot]) }
	if (active_mask & 0x04) != 0 { acc += mlm_field_term(idx, dh, 2, tfs[2][slot]) }
	if (active_mask & 0x08) != 0 { acc += mlm_field_term(idx, dh, 3, tfs[3][slot]) }
	return acc
}

// Single-pass computation of BOTH normalized TFs for register-fused LXQ+ / BXQ+.
compute_t_ib_and_mlm :: #force_inline proc "contextless" (
	idx:         ^Syve_Index,
	dh:          ^Doc_Hot,
	tfs:         ^[MAX_FIELDS][BLOCK_SIZE]u16,
	slot:        int,
	active_mask: u8,
) -> (t_ib: f32, t_mlm: f32) {
	if (active_mask & 0x01) != 0 {
		tf0 := f32(tfs[0][slot])
		t_ib += tf0 * dh.ib_mul[0]
		t_mlm += mlm_field_term(idx, dh, 0, tfs[0][slot])
	}
	if (active_mask & 0x02) != 0 {
		tf1 := f32(tfs[1][slot])
		t_ib += tf1 * dh.ib_mul[1]
		t_mlm += mlm_field_term(idx, dh, 1, tfs[1][slot])
	}
	if (active_mask & 0x04) != 0 {
		tf2 := f32(tfs[2][slot])
		t_ib += tf2 * dh.ib_mul[2]
		t_mlm += mlm_field_term(idx, dh, 2, tfs[2][slot])
	}
	if (active_mask & 0x08) != 0 {
		tf3 := f32(tfs[3][slot])
		t_ib += tf3 * dh.ib_mul[3]
		t_mlm += mlm_field_term(idx, dh, 3, tfs[3][slot])
	}
	return t_ib, t_mlm
}

// Bounded bursty saturation with exact fixed point sat(1) == 1.0 and ceiling 1 + 1/alpha.
sat_burst :: #force_inline proc "contextless" (x, alpha: f32) -> f32 {
	if x <= 0 do return 0.0
	return ((1.0 + alpha) * x) / (1.0 + alpha * x)
}

score_slgd_from_t :: #force_inline proc "contextless" (t_ib: f32, meta: ^Term_Meta) -> f32 {
	if t_ib <= 0 do return 0.0
	s := sat_burst(t_ib, meta.alpha_burst_slgd)
	g := fast_log2_f32(1.0 + s * meta.inv_lambda_df)
	return g if g > 0 else 0.0
}

score_bspl_from_t :: #force_inline proc "contextless" (t_ib: f32, meta: ^Term_Meta) -> f32 {
	if t_ib <= 0 do return 0.0
	s := sat_burst(t_ib, meta.alpha_burst_bspl)
	u := s / (1.0 + s)
	if u <= 0 do return 0.0
	eps := meta.eps_one_minus_lambda
	r: f32
	if eps < BSPL_TAYLOR_EPS {
		r = (1.0 - u) + 0.5 * u * (1.0 - u) * eps
	} else {
		lu := fast_exp2_f32(u * meta.log2_lambda_df)
		lam := 1.0 - eps
		r = (lu - lam) / eps
	}
	if r <= 0 do return 0.0
	if r >= 1.0 do return 0.0
	g := -fast_log2_f32(r)
	return g if g > 0 else 0.0
}

score_dph_posting :: #force_inline proc "contextless" (
	idx:         ^Syve_Index,
	doc_id:      u32,
	tfs:         ^[MAX_FIELDS][BLOCK_SIZE]u16,
	slot:        int,
	active_mask: u8,
	meta:        ^Term_Meta,
) -> f32 {
	dc := &idx.docs_cold[doc_id]
	acc: f32 = 0.0
	TWO_PI :: f32(2.0 * math.PI)
	for f in 0 ..< MAX_FIELDS {
		if (active_mask & (u8(1) << u8(f))) == 0 do continue
		tf_u := tfs[f][slot]
		if tf_u == 0 do continue
		dl_u := dc.field_len[f]
		if dl_u == 0 || idx.avg_dl[f] <= 0 do continue
		tf := f32(tf_u)
		dl1 := f32(dl_u) + 1.0
		ff := tf / dl1 // Strictly in (0, 1) due to Laplace +1
		omf := 1.0 - ff
		norm := (omf * omf) / (tf + 1.0)
		// Hypergeometric divergence against collection frequency, clamped >= 0
		ratio := ff * meta.inv_prob_c
		if ratio <= 0 do continue
		dfr := norm * (tf * fast_log2_f32(ratio) + 0.5 * fast_log2_f32(TWO_PI * tf * omf))
		if dfr > 0 {
			acc += idx.weights[f] * dfr
		}
	}
	return acc
}

// Unified single-posting score in Shannon bits (Zero BM25). Uses the exact same function at index-build and query time.
score_posting :: #force_inline proc "contextless" (
	idx:         ^Syve_Index,
	doc_id:      u32,
	tfs:         ^[MAX_FIELDS][BLOCK_SIZE]u16,
	slot:        int,
	active_mask: u8,
	meta:        ^Term_Meta,
	scorer:      Scorer_Kind,
) -> f32 {
	dh := &idx.docs_hot[doc_id]
	switch scorer {
	case .SLGD_F_Plus:
		t_ib := compute_t_ib(dh, tfs, slot, active_mask)
		return score_slgd_from_t(t_ib, meta)
	case .BSPL_F_Plus:
		t_ib := compute_t_ib(dh, tfs, slot, active_mask)
		return score_bspl_from_t(t_ib, meta)
	case .LGD_F_DF:
		t_ib := compute_t_ib(dh, tfs, slot, active_mask)
		if t_ib <= 0 do return 0.0
		g := fast_log2_f32(1.0 + t_ib * meta.inv_lambda_df)
		return g if g > 0 else 0.0
	case .LGD_F_CTF:
		t_ib := compute_t_ib(dh, tfs, slot, active_mask)
		if t_ib <= 0 do return 0.0
		g := fast_log2_f32(1.0 + t_ib * meta.inv_lambda_ctf)
		return g if g > 0 else 0.0
	case .DPH_F:
		return score_dph_posting(idx, doc_id, tfs, slot, active_mask, meta)
	case .MLM_QLD_Bits:
		t_mlm := compute_t_mlm(idx, dh, tfs, slot, active_mask)
		if t_mlm <= 0 do return 0.0
		g := fast_log2_f32(1.0 + t_mlm * meta.inv_prob_c)
		return g if g > 0 else 0.0
	case .LXQ_Plus:
		t_ib, t_mlm := compute_t_ib_and_mlm(idx, dh, tfs, slot, active_mask)
		g_ib := score_slgd_from_t(t_ib, meta)
		g_lm := fast_log2_f32(1.0 + t_mlm * meta.inv_prob_c) if t_mlm > 0 else f32(0.0)
		if g_lm < 0 do g_lm = 0.0
		g := (1.0 - FUSION_ETA) * g_ib + FUSION_ETA * idx.kappa_lxq * g_lm
		return g if g > 0 else 0.0
	case .BXQ_Plus:
		t_ib, t_mlm := compute_t_ib_and_mlm(idx, dh, tfs, slot, active_mask)
		g_ib := score_bspl_from_t(t_ib, meta)
		g_lm := fast_log2_f32(1.0 + t_mlm * meta.inv_prob_c) if t_mlm > 0 else f32(0.0)
		if g_lm < 0 do g_lm = 0.0
		g := (1.0 - FUSION_ETA) * g_ib + FUSION_ETA * idx.kappa_bxq * g_lm
		return g if g > 0 else 0.0
	}
	return 0.0
}

// ── 8-Wide SIMD Chunk Scoring for High-Throughput TAAT Blocks ─────────────────
// Evaluates 8 contiguous postings in parallel using identical arithmetic to scalar score_posting.

@(private)
score_8_lanes :: #force_inline proc "contextless" (
	idx:        ^Syve_Index,
	d_arr:      [8]u32,
	v_tib:      #simd[8]f32,
	v_tmlm:     #simd[8]f32,
	meta:       ^Term_Meta,
	scorer:     Scorer_Kind,
) -> [8]f32 {
	ZERO := (#simd[8]f32)(0.0)
	ONE  := (#simd[8]f32)(1.0)
	res: [8]f32

	#partial switch scorer {
	case .SLGD_F_Plus:
		va := (#simd[8]f32)(meta.alpha_burst_slgd)
		vs := ((ONE + va) * v_tib) / (ONE + va * v_tib)
		vg := fast_log2_x8(ONE + vs * (#simd[8]f32)(meta.inv_lambda_df))
		arr_t := transmute([8]f32)v_tib
		arr_g := transmute([8]f32)vg
		for i in 0 ..< 8 {
			res[i] = arr_g[i] if (arr_t[i] > 0 && arr_g[i] > 0) else 0.0
		}
		return res
	case .BSPL_F_Plus:
		va := (#simd[8]f32)(meta.alpha_burst_bspl)
		vs := ((ONE + va) * v_tib) / (ONE + va * v_tib)
		vu := vs / (ONE + vs)
		vr: #simd[8]f32
		if meta.eps_one_minus_lambda < BSPL_TAYLOR_EPS {
			ve := (#simd[8]f32)(meta.eps_one_minus_lambda)
			vr = (ONE - vu) + (#simd[8]f32)(0.5) * vu * (ONE - vu) * ve
		} else {
			ve := (#simd[8]f32)(meta.eps_one_minus_lambda)
			vl := ONE - ve
			vlu := fast_exp2_x8(vu * (#simd[8]f32)(meta.log2_lambda_df))
			vr = (vlu - vl) / ve
		}
		// Ensure log2 receives strictly positive lanes before fast_log2_x8
		vr_safe := simd.max(vr, (#simd[8]f32)(1.0e-30))
		vg := ZERO - fast_log2_x8(vr_safe)
		arr_t := transmute([8]f32)v_tib
		arr_r := transmute([8]f32)vr
		arr_g := transmute([8]f32)vg
		for i in 0 ..< 8 {
			res[i] = arr_g[i] if (arr_t[i] > 0 && arr_r[i] > 0 && arr_r[i] < 1.0 && arr_g[i] > 0) else 0.0
		}
		return res
	case .LGD_F_DF:
		vg := fast_log2_x8(ONE + v_tib * (#simd[8]f32)(meta.inv_lambda_df))
		arr_t := transmute([8]f32)v_tib
		arr_g := transmute([8]f32)vg
		for i in 0 ..< 8 {
			res[i] = arr_g[i] if (arr_t[i] > 0 && arr_g[i] > 0) else 0.0
		}
		return res
	case .LGD_F_CTF:
		vg := fast_log2_x8(ONE + v_tib * (#simd[8]f32)(meta.inv_lambda_ctf))
		arr_t := transmute([8]f32)v_tib
		arr_g := transmute([8]f32)vg
		for i in 0 ..< 8 {
			res[i] = arr_g[i] if (arr_t[i] > 0 && arr_g[i] > 0) else 0.0
		}
		return res
	case .MLM_QLD_Bits:
		vg := fast_log2_x8(ONE + v_tmlm * (#simd[8]f32)(meta.inv_prob_c))
		arr_m := transmute([8]f32)v_tmlm
		arr_g := transmute([8]f32)vg
		for i in 0 ..< 8 {
			res[i] = arr_g[i] if (arr_m[i] > 0 && arr_g[i] > 0) else 0.0
		}
		return res
	case .LXQ_Plus:
		va := (#simd[8]f32)(meta.alpha_burst_slgd)
		vs := ((ONE + va) * v_tib) / (ONE + va * v_tib)
		v_gib := fast_log2_x8(ONE + vs * (#simd[8]f32)(meta.inv_lambda_df))
		v_glm := fast_log2_x8(ONE + v_tmlm * (#simd[8]f32)(meta.inv_prob_c))
		arr_t := transmute([8]f32)v_tib
		arr_m := transmute([8]f32)v_tmlm
		a_gib := transmute([8]f32)v_gib
		a_glm := transmute([8]f32)v_glm
		w_lm := FUSION_ETA * idx.kappa_lxq
		w_ib := 1.0 - FUSION_ETA
		for i in 0 ..< 8 {
			gib := a_gib[i] if (arr_t[i] > 0 && a_gib[i] > 0) else f32(0.0)
			glm := a_glm[i] if (arr_m[i] > 0 && a_glm[i] > 0) else f32(0.0)
			g := w_ib * gib + w_lm * glm
			res[i] = g if g > 0 else 0.0
		}
		return res
	case .BXQ_Plus:
		va := (#simd[8]f32)(meta.alpha_burst_bspl)
		vs := ((ONE + va) * v_tib) / (ONE + va * v_tib)
		vu := vs / (ONE + vs)
		vr: #simd[8]f32
		if meta.eps_one_minus_lambda < BSPL_TAYLOR_EPS {
			ve := (#simd[8]f32)(meta.eps_one_minus_lambda)
			vr = (ONE - vu) + (#simd[8]f32)(0.5) * vu * (ONE - vu) * ve
		} else {
			ve := (#simd[8]f32)(meta.eps_one_minus_lambda)
			vl := ONE - ve
			vlu := fast_exp2_x8(vu * (#simd[8]f32)(meta.log2_lambda_df))
			vr = (vlu - vl) / ve
		}
		vr_safe := simd.max(vr, (#simd[8]f32)(1.0e-30))
		v_gib := ZERO - fast_log2_x8(vr_safe)
		v_glm := fast_log2_x8(ONE + v_tmlm * (#simd[8]f32)(meta.inv_prob_c))
		arr_t := transmute([8]f32)v_tib
		arr_r := transmute([8]f32)vr
		arr_m := transmute([8]f32)v_tmlm
		a_gib := transmute([8]f32)v_gib
		a_glm := transmute([8]f32)v_glm
		w_lm := FUSION_ETA * idx.kappa_bxq
		w_ib := 1.0 - FUSION_ETA
		for i in 0 ..< 8 {
			gib := a_gib[i] if (arr_t[i] > 0 && arr_r[i] > 0 && arr_r[i] < 1.0 && a_gib[i] > 0) else f32(0.0)
			glm := a_glm[i] if (arr_m[i] > 0 && a_glm[i] > 0) else f32(0.0)
			g := w_ib * gib + w_lm * glm
			res[i] = g if g > 0 else 0.0
		}
		return res
	}
	_ = d_arr
	return res
}
