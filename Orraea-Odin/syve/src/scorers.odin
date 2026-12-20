package syve

import "core:math"
import "core:simd"

// Prior multiplier for document prior (log2(beta(d)) <= 0).
scorer_prior_scale :: #force_inline proc "contextless" (idx: ^Syve_Index, scorer: Scorer_Kind) -> f32 {
	#partial switch scorer {
	case .MLM_QLD_Bits: return 1.0
	case .LXQ_Plus:     return FUSION_ETA * idx.kappa_lxq
	case .BXQ_Plus:     return FUSION_ETA * idx.kappa_bxq
	case .O_LXQ_Plus:   return FUSION_ETA * idx.kappa_olxq
	case .ZF_BXQ_Plus:  return FUSION_ETA * idx.kappa_zfbxq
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
	if tf == 0 do return 0.0
	x := f32(tf) * dh.mlm_mul[f] * idx.mlm_inv_ref[f]
	s := ((1.0 + MLM_SAT_ALPHA) * x) / (1.0 + MLM_SAT_ALPHA * x)
	return s * idx.mlm_ref[f]
}

// 8-wide SIMD computation of t_ib and saturated t_mlm with strictly ONE docs_hot[d] load per doc.
gather_8_t_ib_and_mlm :: #force_inline proc "contextless" (
	idx:            ^Syve_Index,
	d_arr:          [8]u32,
	tfs:            ^[MAX_FIELDS][BLOCK_SIZE]u16,
	slot:           int,
	am:             u8,
	query_acl_mask: u64,
	need_ib:        bool,
	need_mlm:       bool,
) -> (v_tib: #simd[8]f32, v_tmlm: #simd[8]f32, any_auth: bool) {
	if !need_mlm {
		t_ib_arr: [8]f32
		for k_i in 0 ..< 8 {
			dh := &idx.docs_hot[d_arr[k_i]]
			if (dh.acl_mask & query_acl_mask) != 0 {
				any_auth = true
				t_ib_arr[k_i] = compute_t_ib(dh, tfs, slot + k_i, am)
			}
		}
		v_tib = transmute(#simd[8]f32)t_ib_arr
		return
	}

	// Single docs_hot touch per doc for MLM / fused arms, followed by vectorized 8-wide saturation division.
	t_ib_arr:  [8]f32
	tf_mat:    [MAX_FIELDS][8]f32
	mlm_mat:   [MAX_FIELDS][8]f32
	active_nz: u8 = 0

	for k_i in 0 ..< 8 {
		dh := &idx.docs_hot[d_arr[k_i]]
		if (dh.acl_mask & query_acl_mask) == 0 do continue
		any_auth = true
		s := slot + k_i
		if (am & 0x01) != 0 {
			tf0 := tfs[0][s]
			if tf0 != 0 {
				f0 := f32(tf0)
				if need_ib do t_ib_arr[k_i] += f0 * dh.ib_mul[0]
				tf_mat[0][k_i]  = f0
				mlm_mat[0][k_i] = dh.mlm_mul[0]
				active_nz |= 0x01
			}
		}
		if (am & 0x02) != 0 {
			tf1 := tfs[1][s]
			if tf1 != 0 {
				f1 := f32(tf1)
				if need_ib do t_ib_arr[k_i] += f1 * dh.ib_mul[1]
				tf_mat[1][k_i]  = f1
				mlm_mat[1][k_i] = dh.mlm_mul[1]
				active_nz |= 0x02
			}
		}
		if (am & 0x04) != 0 {
			tf2 := tfs[2][s]
			if tf2 != 0 {
				f2 := f32(tf2)
				if need_ib do t_ib_arr[k_i] += f2 * dh.ib_mul[2]
				tf_mat[2][k_i]  = f2
				mlm_mat[2][k_i] = dh.mlm_mul[2]
				active_nz |= 0x04
			}
		}
		if (am & 0x08) != 0 {
			tf3 := tfs[3][s]
			if tf3 != 0 {
				f3 := f32(tf3)
				if need_ib do t_ib_arr[k_i] += f3 * dh.ib_mul[3]
				tf_mat[3][k_i]  = f3
				mlm_mat[3][k_i] = dh.mlm_mul[3]
				active_nz |= 0x08
			}
		}
	}
	if !any_auth do return
	v_tib = transmute(#simd[8]f32)t_ib_arr

	ONE := (#simd[8]f32)(1.0)
	VA  := (#simd[8]f32)(MLM_SAT_ALPHA)
	V1A := (#simd[8]f32)(1.0 + MLM_SAT_ALPHA)

	if (active_nz & 0x01) != 0 {
		vx := (transmute(#simd[8]f32)tf_mat[0]) * (transmute(#simd[8]f32)mlm_mat[0]) * (#simd[8]f32)(idx.mlm_inv_ref[0])
		v_tmlm += ((V1A * vx) / (ONE + VA * vx)) * (#simd[8]f32)(idx.mlm_ref[0])
	}
	if (active_nz & 0x02) != 0 {
		vx := (transmute(#simd[8]f32)tf_mat[1]) * (transmute(#simd[8]f32)mlm_mat[1]) * (#simd[8]f32)(idx.mlm_inv_ref[1])
		v_tmlm += ((V1A * vx) / (ONE + VA * vx)) * (#simd[8]f32)(idx.mlm_ref[1])
	}
	if (active_nz & 0x04) != 0 {
		vx := (transmute(#simd[8]f32)tf_mat[2]) * (transmute(#simd[8]f32)mlm_mat[2]) * (#simd[8]f32)(idx.mlm_inv_ref[2])
		v_tmlm += ((V1A * vx) / (ONE + VA * vx)) * (#simd[8]f32)(idx.mlm_ref[2])
	}
	if (active_nz & 0x08) != 0 {
		vx := (transmute(#simd[8]f32)tf_mat[3]) * (transmute(#simd[8]f32)mlm_mat[3]) * (#simd[8]f32)(idx.mlm_inv_ref[3])
		v_tmlm += ((V1A * vx) / (ONE + VA * vx)) * (#simd[8]f32)(idx.mlm_ref[3])
	}
	return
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

// v1.2: Odds-parameterized Bounded Bursty LGD-F+ (closes IZ0 stopword floor leak).
score_oslgd_from_t :: #force_inline proc "contextless" (t_ib: f32, meta: ^Term_Meta) -> f32 {
	if t_ib <= 0 do return 0.0
	s := sat_burst(t_ib, meta.alpha_burst_slgd)
	g := fast_log2_f32(1.0 + s * meta.rho_odds)
	return g if g > 0 else 0.0
}

// v1.2/v1.3: Cancellation-free & splice-smooth Zero-Floor Smoothed Power-Law (ZF-SPL-F+).
score_zfspl_small_y_from_t :: #force_inline proc "contextless" (t_ib: f32, meta: ^Term_Meta, k0: f32) -> f32 {
	if t_ib <= 0 do return 0.0
	s := sat_burst(t_ib, meta.alpha_burst_zfspl)
	one_minus_u := k0 / (k0 + s)
	y := one_minus_u * meta.ln_1p_rho
	q1 := y * (f32(0.5) + y * (f32(1.0 / 6.0) + y * (f32(1.0 / 24.0) + y * (f32(1.0 / 120.0) + y * (f32(1.0 / 720.0) + y * (f32(1.0 / 5040.0) + y * f32(1.0 / 40320.0)))))))
	e := (meta.c_spl_excess - q1) / (1.0 + q1)
	if e <= 0 do return 0.0
	g: f32
	if e >= ZFSPL_E_SPLICE {
		g = fast_log2_f32(1.0 + e)
	} else {
		g = e * (1.0 - e * (f32(0.5) - e * f32(1.0 / 3.0))) * LOG2_E
	}
	return g if g > 0 else 0.0
}

score_zfspl_from_t :: #force_inline proc "contextless" (t_ib: f32, meta: ^Term_Meta, k0: f32) -> f32 {
	if t_ib <= 0 do return 0.0
	s := sat_burst(t_ib, meta.alpha_burst_zfspl)
	one_minus_u := k0 / (k0 + s)
	y := one_minus_u * meta.ln_1p_rho
	g: f32
	if y >= ZFSPL_Y_SPLICE {
		z := one_minus_u * meta.log2_1p_rho
		denom := fast_exp2_f32(z) - 1.0
		if denom <= 0 do return 0.0
		ratio := (one_minus_u * meta.rho_odds) / denom
		if ratio <= 1.0 do return 0.0
		g = fast_log2_f32(ratio)
	} else {
		// 7-term Horner for (exp(y) - 1)/y - 1: truncation error < 2.2e-8 (< 0.2 ULP) at y = 0.5
		q1 := y * (f32(0.5) + y * (f32(1.0 / 6.0) + y * (f32(1.0 / 24.0) + y * (f32(1.0 / 120.0) + y * (f32(1.0 / 720.0) + y * (f32(1.0 / 5040.0) + y * f32(1.0 / 40320.0)))))))
		e := (meta.c_spl_excess - q1) / (1.0 + q1)
		if e <= 0 do return 0.0
		if e >= ZFSPL_E_SPLICE {
			g = fast_log2_f32(1.0 + e)
		} else {
			g = e * (1.0 - e * (f32(0.5) - e * f32(1.0 / 3.0))) * LOG2_E
		}
	}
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
	case .O_SLGD_F_Plus:
		t_ib := compute_t_ib(dh, tfs, slot, active_mask)
		return score_oslgd_from_t(t_ib, meta)
	case .ZF_SPL_F_Plus:
		t_ib := compute_t_ib(dh, tfs, slot, active_mask)
		return score_zfspl_from_t(t_ib, meta, idx.zfspl_k0)
	case .O_ZFX:
		t_ib := compute_t_ib(dh, tfs, slot, active_mask)
		g_o := score_oslgd_from_t(t_ib, meta)
		g_zf := score_zfspl_from_t(t_ib, meta, idx.zfspl_k0)
		g := (1.0 - FUSION_ETA) * g_o + FUSION_ETA * idx.kappa_oz * g_zf
		return g if g > 0 else 0.0
	case .O_LXQ_Plus:
		t_ib, t_mlm := compute_t_ib_and_mlm(idx, dh, tfs, slot, active_mask)
		g_ib := score_oslgd_from_t(t_ib, meta)
		g_lm := fast_log2_f32(1.0 + t_mlm * meta.inv_prob_c) if t_mlm > 0 else f32(0.0)
		if g_lm < 0 do g_lm = 0.0
		g := (1.0 - FUSION_ETA) * g_ib + FUSION_ETA * idx.kappa_olxq * g_lm
		return g if g > 0 else 0.0
	case .ZF_BXQ_Plus:
		t_ib, t_mlm := compute_t_ib_and_mlm(idx, dh, tfs, slot, active_mask)
		g_ib := score_zfspl_from_t(t_ib, meta, idx.zfspl_k0)
		g_lm := fast_log2_f32(1.0 + t_mlm * meta.inv_prob_c) if t_mlm > 0 else f32(0.0)
		if g_lm < 0 do g_lm = 0.0
		g := (1.0 - FUSION_ETA) * g_ib + FUSION_ETA * idx.kappa_zfbxq * g_lm
		return g if g > 0 else 0.0
	}
	return 0.0
}

// ── 8-Wide SIMD Chunk Scoring for High-Throughput TAAT Blocks ─────────────────
// Evaluates 8 contiguous postings in parallel using identical arithmetic to scalar score_posting.

@(private)
score_oslgd_x8 :: #force_inline proc "contextless" (v_tib: #simd[8]f32, meta: ^Term_Meta) -> #simd[8]f32 {
	ZERO := (#simd[8]f32)(0.0)
	ONE  := (#simd[8]f32)(1.0)
	va := (#simd[8]f32)(meta.alpha_burst_slgd)
	vs := ((ONE + va) * v_tib) / (ONE + va * v_tib)
	varg := simd.max(ONE + vs * (#simd[8]f32)(meta.rho_odds), ONE)
	vg := fast_log2_x8(varg)
	valid := simd.lanes_gt(v_tib, ZERO) & simd.lanes_gt(vg, ZERO)
	return simd.select(valid, vg, ZERO)
}

// Bit-exact exp2-free fast path for terms with ln_1p_rho < 0.5 (all postings guaranteed y < 0.5).
@(private)
score_zfspl_x8_small_y :: #force_inline proc "contextless" (v_tib: #simd[8]f32, meta: ^Term_Meta, k0: f32) -> #simd[8]f32 {
	ZERO := (#simd[8]f32)(0.0)
	ONE  := (#simd[8]f32)(1.0)
	va := (#simd[8]f32)(meta.alpha_burst_zfspl)
	vs := ((ONE + va) * v_tib) / (ONE + va * v_tib)
	vk0 := (#simd[8]f32)(k0)
	vomu := vk0 / (vk0 + vs)
	vy := vomu * (#simd[8]f32)(meta.ln_1p_rho)

	vq1 := vy * ((#simd[8]f32)(0.5) + vy * ((#simd[8]f32)(1.0 / 6.0) + vy * ((#simd[8]f32)(1.0 / 24.0) + vy * ((#simd[8]f32)(1.0 / 120.0) + vy * ((#simd[8]f32)(1.0 / 720.0) + vy * ((#simd[8]f32)(1.0 / 5040.0) + vy * (#simd[8]f32)(1.0 / 40320.0)))))))
	ve := ((#simd[8]f32)(meta.c_spl_excess) - vq1) / (ONE + vq1)
	ve_pos := simd.max(ve, ZERO)

	vg_small: #simd[8]f32
	if simd.reduce_min(ve_pos) >= ZFSPL_E_SPLICE {
		vg_small = fast_log2_x8(ONE + ve_pos)
	} else if simd.reduce_max(ve_pos) < ZFSPL_E_SPLICE {
		vg_small = ve_pos * (ONE - ve_pos * ((#simd[8]f32)(0.5) - ve_pos * (#simd[8]f32)(1.0 / 3.0))) * (#simd[8]f32)(LOG2_E)
	} else {
		vg_ebig := fast_log2_x8(ONE + ve_pos)
		vg_esml := ve_pos * (ONE - ve_pos * ((#simd[8]f32)(0.5) - ve_pos * (#simd[8]f32)(1.0 / 3.0))) * (#simd[8]f32)(LOG2_E)
		vg_small = simd.select(simd.lanes_ge(ve_pos, (#simd[8]f32)(ZFSPL_E_SPLICE)), vg_ebig, vg_esml)
	}
	valid := simd.lanes_gt(v_tib, ZERO) & simd.lanes_gt(ve, ZERO) & simd.lanes_gt(vg_small, ZERO)
	return simd.select(valid, vg_small, ZERO)
}

@(private)
score_zfspl_x8 :: #force_inline proc "contextless" (v_tib: #simd[8]f32, meta: ^Term_Meta, k0: f32) -> #simd[8]f32 {
	ZERO := (#simd[8]f32)(0.0)
	ONE  := (#simd[8]f32)(1.0)
	va := (#simd[8]f32)(meta.alpha_burst_zfspl)
	vs := ((ONE + va) * v_tib) / (ONE + va * v_tib)
	vk0 := (#simd[8]f32)(k0)
	vomu := vk0 / (vk0 + vs)
	vy := vomu * (#simd[8]f32)(meta.ln_1p_rho)

	// Vector-uniform branch skipping: avoids executing BOTH exp2+log2 AND 7-term Horner+log2 on ~99% of chunks!
	if simd.reduce_min(vy) >= ZFSPL_Y_SPLICE {
		vz := vomu * (#simd[8]f32)(meta.log2_1p_rho)
		vdenom := fast_exp2_x8(vz) - ONE
		vdenom_safe := simd.max(vdenom, (#simd[8]f32)(1.0e-30))
		vratio := (vomu * (#simd[8]f32)(meta.rho_odds)) / vdenom_safe
		vratio_safe := simd.max(vratio, ONE)
		vg_large := fast_log2_x8(vratio_safe)
		valid := simd.lanes_gt(v_tib, ZERO) & simd.lanes_gt(vdenom, ZERO) & simd.lanes_gt(vratio, ONE) & simd.lanes_gt(vg_large, ZERO)
		return simd.select(valid, vg_large, ZERO)
	}
	if simd.reduce_max(vy) < ZFSPL_Y_SPLICE {
		vq1 := vy * ((#simd[8]f32)(0.5) + vy * ((#simd[8]f32)(1.0 / 6.0) + vy * ((#simd[8]f32)(1.0 / 24.0) + vy * ((#simd[8]f32)(1.0 / 120.0) + vy * ((#simd[8]f32)(1.0 / 720.0) + vy * ((#simd[8]f32)(1.0 / 5040.0) + vy * (#simd[8]f32)(1.0 / 40320.0)))))))
		ve := ((#simd[8]f32)(meta.c_spl_excess) - vq1) / (ONE + vq1)
		ve_pos := simd.max(ve, ZERO)
		vg_small: #simd[8]f32
		if simd.reduce_min(ve_pos) >= ZFSPL_E_SPLICE {
			vg_small = fast_log2_x8(ONE + ve_pos)
		} else if simd.reduce_max(ve_pos) < ZFSPL_E_SPLICE {
			vg_small = ve_pos * (ONE - ve_pos * ((#simd[8]f32)(0.5) - ve_pos * (#simd[8]f32)(1.0 / 3.0))) * (#simd[8]f32)(LOG2_E)
		} else {
			vg_ebig := fast_log2_x8(ONE + ve_pos)
			vg_esml := ve_pos * (ONE - ve_pos * ((#simd[8]f32)(0.5) - ve_pos * (#simd[8]f32)(1.0 / 3.0))) * (#simd[8]f32)(LOG2_E)
			vg_small = simd.select(simd.lanes_ge(ve_pos, (#simd[8]f32)(ZFSPL_E_SPLICE)), vg_ebig, vg_esml)
		}
		valid := simd.lanes_gt(v_tib, ZERO) & simd.lanes_gt(ve, ZERO) & simd.lanes_gt(vg_small, ZERO)
		return simd.select(valid, vg_small, ZERO)
	}

	// Mixed 8-lane chunk straddling y = 0.5: evaluate both and blend per lane
	vz := vomu * (#simd[8]f32)(meta.log2_1p_rho)
	vdenom := fast_exp2_x8(vz) - ONE
	vdenom_safe := simd.max(vdenom, (#simd[8]f32)(1.0e-30))
	vratio := (vomu * (#simd[8]f32)(meta.rho_odds)) / vdenom_safe
	vratio_safe := simd.max(vratio, ONE)
	vg_large := fast_log2_x8(vratio_safe)
	vg_large = simd.select(simd.lanes_gt(vdenom, ZERO) & simd.lanes_gt(vratio, ONE), vg_large, ZERO)

	vq1 := vy * ((#simd[8]f32)(0.5) + vy * ((#simd[8]f32)(1.0 / 6.0) + vy * ((#simd[8]f32)(1.0 / 24.0) + vy * ((#simd[8]f32)(1.0 / 120.0) + vy * ((#simd[8]f32)(1.0 / 720.0) + vy * ((#simd[8]f32)(1.0 / 5040.0) + vy * (#simd[8]f32)(1.0 / 40320.0)))))))
	ve := ((#simd[8]f32)(meta.c_spl_excess) - vq1) / (ONE + vq1)
	ve_pos := simd.max(ve, ZERO)
	vg_ebig := fast_log2_x8(ONE + ve_pos)
	vg_esml := ve_pos * (ONE - ve_pos * ((#simd[8]f32)(0.5) - ve_pos * (#simd[8]f32)(1.0 / 3.0))) * (#simd[8]f32)(LOG2_E)
	vg_small := simd.select(simd.lanes_ge(ve_pos, (#simd[8]f32)(ZFSPL_E_SPLICE)), vg_ebig, vg_esml)
	vg_small = simd.select(simd.lanes_gt(ve, ZERO), vg_small, ZERO)

	vg := simd.select(simd.lanes_ge(vy, (#simd[8]f32)(ZFSPL_Y_SPLICE)), vg_large, vg_small)
	valid := simd.lanes_gt(v_tib, ZERO) & simd.lanes_gt(vg, ZERO)
	return simd.select(valid, vg, ZERO)
}

@(private)
score_8_lanes :: #force_inline proc "contextless" (
	idx:          ^Syve_Index,
	d_arr:        [8]u32,
	v_tib:        #simd[8]f32,
	v_tmlm:       #simd[8]f32,
	meta:         ^Term_Meta,
	scorer:       Scorer_Kind,
	small_y_only: bool = false,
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
	case .O_SLGD_F_Plus:
		return transmute([8]f32)score_oslgd_x8(v_tib, meta)
	case .ZF_SPL_F_Plus:
		if small_y_only {
			return transmute([8]f32)score_zfspl_x8_small_y(v_tib, meta, idx.zfspl_k0)
		}
		return transmute([8]f32)score_zfspl_x8(v_tib, meta, idx.zfspl_k0)
	case .O_ZFX:
		v_go := score_oslgd_x8(v_tib, meta)
		v_gz := score_zfspl_x8_small_y(v_tib, meta, idx.zfspl_k0) if small_y_only else score_zfspl_x8(v_tib, meta, idx.zfspl_k0)
		v_g := (#simd[8]f32)(1.0 - FUSION_ETA) * v_go + (#simd[8]f32)(FUSION_ETA * idx.kappa_oz) * v_gz
		v_g = simd.max(v_g, ZERO)
		return transmute([8]f32)v_g
	case .O_LXQ_Plus:
		v_gib := score_oslgd_x8(v_tib, meta)
		v_lm_arg := simd.max(ONE + v_tmlm * (#simd[8]f32)(meta.inv_prob_c), ONE)
		v_glm := simd.select(simd.lanes_gt(v_tmlm, ZERO), simd.max(fast_log2_x8(v_lm_arg), ZERO), ZERO)
		v_g := (#simd[8]f32)(1.0 - FUSION_ETA) * v_gib + (#simd[8]f32)(FUSION_ETA * idx.kappa_olxq) * v_glm
		v_g = simd.max(v_g, ZERO)
		return transmute([8]f32)v_g
	case .ZF_BXQ_Plus:
		v_gib := score_zfspl_x8_small_y(v_tib, meta, idx.zfspl_k0) if small_y_only else score_zfspl_x8(v_tib, meta, idx.zfspl_k0)
		v_lm_arg := simd.max(ONE + v_tmlm * (#simd[8]f32)(meta.inv_prob_c), ONE)
		v_glm := simd.select(simd.lanes_gt(v_tmlm, ZERO), simd.max(fast_log2_x8(v_lm_arg), ZERO), ZERO)
		v_g := (#simd[8]f32)(1.0 - FUSION_ETA) * v_gib + (#simd[8]f32)(FUSION_ETA * idx.kappa_zfbxq) * v_glm
		v_g = simd.max(v_g, ZERO)
		return transmute([8]f32)v_g
	}
	_ = d_arr
	return res
}
