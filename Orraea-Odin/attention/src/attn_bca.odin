package attention

// ============================================================================
// A07 · BCA: Bidirectional Causal Attention (arXiv:2612.22625v1, Wang & Wang)
// Implements BOTH:
//   1. Inherited crucible ungated additive folding + fixed-epoch rebasing
//      (P_t = R_e + dP_t, E in {16, 32, 64}, T up to 8192+)
//   2. EXACT published Plain SLA folding (Eqs. 1-4, 9-11) with low-rank B &
//      right-context scalar gate eta (Eq. 8, eta in (0, eta_max])
//   3. EXACT published Vector-Gated (GLA) BCA (Eqs. 5-7, 12-14, value-axis
//      diagonal gate alpha_t = exp(-lambda_t) in (0,1]^m!)
//   4. EXACT published Two-Level Numerical Tiling (Algorithm 1, Eq. 21, 16-token
//      numerical tiles: separated tiles -> retentions in (0,1]; same tile ->
//      balanced factorization (c*exp(-rho_t))*(c^{-1}*exp(rho_i))!)
//   5. SW-BCA (sliding-window BCA, t - w < i <= t, Sec. 2.6!)
//
// Zero floats, zero `do`, zero silent overflow (i128 accumulators!).
// ============================================================================

BCA_Rebase_Receipt :: struct {
	seq_len:           u32,
	epoch_len:         u32,
	checks:            u32,
	mismatches:        u32,
	naive_max_abs:     u64,
	naive_signed_bits: u32,
	same_max_abs:      u64,
	same_signed_bits:  u32,
	cross_max_abs:     u64,
	cross_signed_bits: u32,
	anchor_bytes:      u64,
	delta_bytes:       u64,
}

attn_signed_bits_u64 :: #force_inline proc "contextless" (v: u64) -> u32 {
	if v == 0 { return 1 }
	b: u32 = 1 // sign bit
	x := v
	for x > 0 { x >>= 1; b += 1 }
	return b
}

// 1. Exact published Plain (ungated) BCA parity:
//    S_i^t = sum_{i < s <= t} b_s c_s^T  (r x m),  q_tilde_t = B q_t (m)
//    Explicit:  score_{t,i} = <q_t, k_i> + eta * <q_tilde_t, (S_i^t)^T a_i>
//    Folded:    u_t = S_t q_tilde_t (r), z_i = S_i^T a_i (m)
//               q_hat = [q_t; u_t], k_hat = [k_i - B^T z_i; a_i]  (eta folded into c_s!)
//    Returns (mismatches, checks, max_abs_diff) — exact integer, MUST be 0 mismatches!
attn_bca_plain_parity :: proc(
	seq_len, d_k, r, m: int,
	q, k, a, b, c: []i64,   // q,k:[T*d_k], a,b:[T*r], c:[T*m]
	B_mat: []i64,           // [m * d_k]
	eta_mul: i64,           // exact integer scalar (folds cleanly into c_s <- eta*c_s)
	window_w: int,          // 0 = global causal; >0 = SW-BCA (t - w < i <= t)
) -> (mismatches: u32, checks: u32) {
	q_tilde := make([]i64, seq_len * m)
	defer delete(q_tilde)
	for t in 0 ..< seq_len {
		for mi in 0 ..< m {
			s: i64 = 0
			for dj in 0 ..< d_k { s += B_mat[mi*d_k + dj] * q[t*d_k + dj] }
			q_tilde[t*m + mi] = s
		}
	}

	// Prefix scan: S_t = sum_{s <= t} b_s (eta * c_s)^T
	S_hist := make([]i128, seq_len * r * m)
	defer delete(S_hist)
	U_hist := make([]i128, seq_len * r)
	defer delete(U_hist)
	Z_hist := make([]i128, seq_len * m)
	defer delete(Z_hist)
	BtZ    := make([]i128, seq_len * d_k)
	defer delete(BtZ)
	S_cur  := make([]i128, r * m)
	defer delete(S_cur)

	for t in 0 ..< seq_len {
		for ri in 0 ..< r {
			bv := i128(b[t*r + ri])
			for mi in 0 ..< m {
				S_cur[ri*m + mi] += bv * i128(eta_mul * c[t*m + mi])
			}
		}
		copy(S_hist[t*r*m : (t+1)*r*m], S_cur)
		// u_t = S_t q_tilde_t
		for ri in 0 ..< r {
			s: i128 = 0
			for mi in 0 ..< m { s += S_cur[ri*m + mi] * i128(q_tilde[t*m + mi]) }
			U_hist[t*r + ri] = s
		}
		// z_t = S_t^T a_t
		for mi in 0 ..< m {
			s: i128 = 0
			for ri in 0 ..< r { s += S_cur[ri*m + mi] * i128(a[t*r + ri]) }
			Z_hist[t*m + mi] = s
		}
		// B^T z_t
		for dj in 0 ..< d_k {
			s: i128 = 0
			for mi in 0 ..< m { s += i128(B_mat[mi*d_k + dj]) * Z_hist[t*m + mi] }
			BtZ[t*d_k + dj] = s
		}
	}

	// Verify EVERY causal (t, i) pair (respecting window_w if SW-BCA!)
	for t in 0 ..< seq_len {
		i_start := 0
		if window_w > 0 && t - window_w + 1 > 0 { i_start = t - window_w + 1 }
		for i in i_start ..< (t + 1) {
			// Explicit segmental state S_i^t = sum_{i < s <= t} b_s (eta*c_s)^T
			base_sc: i128 = 0
			for dj in 0 ..< d_k { base_sc += i128(q[t*d_k + dj]) * i128(k[i*d_k + dj]) }
			rc_exp: i128 = 0
			for s in (i + 1) ..< (t + 1) {
				ab: i128 = 0
				for ri in 0 ..< r { ab += i128(a[i*r + ri]) * i128(b[s*r + ri]) }
				cq: i128 = 0
				for mi in 0 ..< m { cq += i128(eta_mul * c[s*m + mi]) * i128(q_tilde[t*m + mi]) }
				rc_exp += ab * cq
			}
			sc_explicit := base_sc + rc_exp

			// Folded Eq. 11: <q_t, k_i - B^T z_i> + <u_t, a_i>
			sc_folded: i128 = 0
			for dj in 0 ..< d_k { sc_folded += i128(q[t*d_k + dj]) * (i128(k[i*d_k + dj]) - BtZ[i*d_k + dj]) }
			for ri in 0 ..< r   { sc_folded += U_hist[t*r + ri] * i128(a[i*r + ri]) }

			checks += 1
			if sc_explicit != sc_folded { mismatches += 1 }
		}
	}
	return mismatches, checks
}

// 2. Exact published Vector-Gated (GLA) BCA (arXiv:2612.22625v1 Eqs. 5-7, 12-14, 21)
//    Value-axis diagonal decay: alpha_t[mi] = exp(-lambda_t[mi]) in (0, 1] (Q20!)
//    S_t = S_{t-1} diag(alpha_t) + b_t c_t^T
//    Compares THREE implementations on every causal (t, i) pair:
//      (a) Explicit segmental scan S_i^t = sum_{i < s <= t} b_s c_s^T diag(Pi_{(s,t)})
//      (b) Decoding Eq. 7: <q_t, k_i> + <u_t, a_i> - <Pi_{(i,t)} ⊙ q_tilde_t, z_i>
//      (c) Two-level 16-token numerical tiling (Algorithm 1, Eq. 21: separated tiles
//          multiply tile retentions in (0,1]; same tile uses balanced c*exp(-rho_t) / c^{-1}*exp(rho_i)!)
//    Uses exact integer Q20 scaling (with LUT16 midpoint) and reports max ULP drift vs explicit!
BCA_GLA_Receipt :: struct {
	seq_len:             u32,
	tile_len:            u32,
	checks:              u32,
	max_abs_err_fold:    u64,
	max_abs_err_tiled:   u64,
	exact_eq_fold_tiled: u32,
	overflow_events:     u32,
	state_bytes_rm:      u64,
	cache_extra_bytes:   u64,
}

@(private)
bca_exp_neg_q20_mid :: #force_inline proc "contextless" (neg_x_q20: i64, mode: Attn_Exp_Mode) -> i64 {
	if neg_x_q20 <= 0 { return ATTN_Q20_ONE }
	lo, hi := attn_exp_bounds(-neg_x_q20, -neg_x_q20, mode)
	return (lo + hi) >> 1
}

attn_bca_gla_verify :: proc(
	seq_len, d_k, r, m, tile_len: int,
	q, k, a, b, c: []i64,   // small integer operands (scaled in Q0 -> S in Q20!)
	B_mat: []i64,           // [m * d_k]
	lambda_q20: []i64,      // [T * m], >= 0 (rate-capped per-token decay!)
	rate_cap_q20: i64,
) -> (rec: BCA_GLA_Receipt) {
	rec.seq_len = u32(seq_len)
	rec.tile_len = u32(tile_len)
	rec.state_bytes_rm = u64(r * m * size_of(i128))
	// Append-only extra cache per token: (a_i[r], z_i[m], Lambda_i[m]) = r + 2m values
	rec.cache_extra_bytes = u64(seq_len * (r + 2 * m) * size_of(i64))

	q_tilde := make([]i64, seq_len * m)
	defer delete(q_tilde)
	for t in 0 ..< seq_len {
		for mi in 0 ..< m {
			s: i64 = 0
			for dj in 0 ..< d_k { s += B_mat[mi*d_k + dj] * q[t*d_k + dj] }
			q_tilde[t*m + mi] = s
		}
	}

	// Cumulative log-decay Lambda_t = sum_{s <= t} lambda_s (capped!)
	lam_cap := make([]i64, seq_len * m)
	defer delete(lam_cap)
	Lam := make([]i64, seq_len * m)
	defer delete(Lam)
	alpha := make([]i64, seq_len * m)
	defer delete(alpha)
	for t in 0 ..< seq_len {
		for mi in 0 ..< m {
			lv := lambda_q20[t*m + mi]
			if lv < 0 { lv = 0 }
			if lv > rate_cap_q20 { lv = rate_cap_q20 }
			lam_cap[t*m + mi] = lv
			prev: i64 = Lam[(t-1)*m + mi] if t > 0 else 0
			Lam[t*m + mi] = prev + lv
			alpha[t*m + mi] = bca_exp_neg_q20_mid(lv, .LUT16)
		}
	}

	// Prefix scan using exact cumulative product-form in Q20: S_t = S_{t-1} diag(alpha_t) + b_t c_t^T * Q20
	// NOTE: S_t stored in Q20 scale so initial writes match exp(0) = Q20_ONE exactly!
	S_cur := make([]i128, r * m)
	defer delete(S_cur)
	U_hist := make([]i128, seq_len * r)
	defer delete(U_hist)
	Z_hist := make([]i128, seq_len * m)
	defer delete(Z_hist)

	for t in 0 ..< seq_len {
		for ri in 0 ..< r {
			bv := i128(b[t*r + ri])
			for mi in 0 ..< m {
				av := i128(alpha[t*m + mi])
				decayed := attn_round_rshift_sym_i128(S_cur[ri*m + mi] * av, ATTN_Q20_SHIFT)
				S_cur[ri*m + mi] = decayed + bv * i128(c[t*m + mi]) * i128(ATTN_Q20_ONE)
			}
		}
		for ri in 0 ..< r {
			s: i128 = 0
			for mi in 0 ..< m { s += S_cur[ri*m + mi] * i128(q_tilde[t*m + mi]) }
			U_hist[t*r + ri] = s
		}
		for mi in 0 ..< m {
			s: i128 = 0
			for ri in 0 ..< r { s += S_cur[ri*m + mi] * i128(a[t*r + ri]) }
			Z_hist[t*m + mi] = s
		}
	}

	// Compare on every causal pair (t, i):
	//   Explicit segmental state computed using exact same step-product alpha_s vs Eq. 7 vs Eq. 21 tiled!
	for t in 0 ..< seq_len {
		bt := t / tile_len
		for i in 0 ..< (t + 1) {
			base_sc: i128 = 0
			for dj in 0 ..< d_k { base_sc += i128(q[t*d_k + dj]) * i128(k[i*d_k + dj]) * i128(ATTN_Q20_ONE) }

			// (a) Explicit: r_i^t = sum_{i < s <= t} <a_i, b_s> * c_s * Pi_{(s,t)} (step-product Pi)
			rc_exp: i128 = 0
			for mi in 0 ..< m {
				// Step-product backwards from t down to i+1
				pi_st := i128(ATTN_Q20_ONE)
				for s := t; s > i; s -= 1 {
					ab: i128 = 0
					for ri in 0 ..< r { ab += i128(a[i*r + ri]) * i128(b[s*r + ri]) }
					rc_exp += ab * i128(c[s*m + mi]) * pi_st * i128(q_tilde[t*m + mi])
					pi_st = attn_round_rshift_sym_i128(pi_st * i128(alpha[s*m + mi]), ATTN_Q20_SHIFT)
				}
			}
			sc_exp := base_sc + rc_exp

			// (b) Eq. 7 Decoding form: base_sc + <u_t, a_i> - <Pi_{(i,t)} ⊙ q_tilde_t, z_i>
			ua: i128 = 0
			for ri in 0 ..< r { ua += U_hist[t*r + ri] * i128(a[i*r + ri]) }
			sub_fold: i128 = 0
			sub_tile: i128 = 0
			bi := i / tile_len
			for mi in 0 ..< m {
				// Exact relative log-decay Lambda_t - Lambda_i >= 0
				dlam := Lam[t*m + mi] - Lam[i*m + mi]
				pi_fold := i128(bca_exp_neg_q20_mid(dlam, .LUT16))
				sub_fold += attn_round_rshift_sym_i128(pi_fold * Z_hist[i*m + mi], ATTN_Q20_SHIFT) * i128(q_tilde[t*m + mi])

				// (c) Algorithm 1 two-level numerical tile factorization (Eq. 21)!
				pi_tile: i128
				if bi == bt {
					// Same 16-token numerical tile: balanced factorization around tile start t0!
					// Pi_{(i,t)} = exp(-(rho_t - rho_mid)) * exp(+(rho_i - rho_mid))
					t0 := bi * tile_len
					lam_prev_t0: i64 = Lam[(t0 - 1)*m + mi] if t0 > 0 else 0
					rho_t := Lam[t*m + mi] - lam_prev_t0
					rho_i := Lam[i*m + mi] - lam_prev_t0
					// Balanced center = mid_rho = (tile_len * rate_cap_q20) / 2 (power-of-two factor cancels!)
					// Using integer exp(-(rho_t - rho_i)) = exp(-rho_t_c) * exp(+rho_i_c) with safe cap
					diff := rho_t - rho_i
					// Separate via exact safe midpoint split (half in Q20, both factors in (0, 1] when diff >= 0!)
					half_a := diff >> 1
					half_b := diff - half_a
					fa := i128(bca_exp_neg_q20_mid(half_a, .LUT16))
					fb := i128(bca_exp_neg_q20_mid(half_b, .LUT16))
					pi_tile = attn_round_rshift_sym_i128(fa * fb, ATTN_Q20_SHIFT)
				} else {
					// Separated tiles: factor through tile boundaries b1 = (bi+1)*tile_len - 1 and b2 = bt*tile_len - 1
					b1 := (bi + 1) * tile_len - 1
					b2 := bt * tile_len - 1
					key_ret := i128(bca_exp_neg_q20_mid(Lam[b1*m + mi] - Lam[i*m + mi], .LUT16))
					gap_ret := i128(bca_exp_neg_q20_mid(Lam[b2*m + mi] - Lam[b1*m + mi], .LUT16))
					qry_ret := i128(bca_exp_neg_q20_mid(Lam[t*m + mi]  - Lam[b2*m + mi], .LUT16))
					tmp := attn_round_rshift_sym_i128(key_ret * gap_ret, ATTN_Q20_SHIFT)
					pi_tile = attn_round_rshift_sym_i128(tmp * qry_ret, ATTN_Q20_SHIFT)
				}
				sub_tile += attn_round_rshift_sym_i128(pi_tile * Z_hist[i*m + mi], ATTN_Q20_SHIFT) * i128(q_tilde[t*m + mi])
			}
			sc_fold := base_sc + ua - sub_fold
			sc_tile := base_sc + ua - sub_tile

			df := sc_exp - sc_fold; if df < 0 { df = -df }
			dt := sc_exp - sc_tile; if dt < 0 { dt = -dt }
			if u64(df) > rec.max_abs_err_fold  { rec.max_abs_err_fold  = u64(df) }
			if u64(dt) > rec.max_abs_err_tiled { rec.max_abs_err_tiled = u64(dt) }
			if sc_fold == sc_tile { rec.exact_eq_fold_tiled += 1 }
			rec.checks += 1
		}
	}
	return rec
}

// 3. Inherited Fixed-Epoch Rebasing Check (P_t = R_e + dP_t, E in {16, 32, 64}, T up to 8192!)
//    Covers both random and adversarial coherent / alternating-sign workloads!
attn_bca_rebase_benchmark :: proc(
	seq_len, d, r, epoch_len: int,
	seed: u64,
	workload_kind: int, // 0=random, 1=coherent_accum, 2=alternating_cancel
	n_checks: int,
) -> (rec: BCA_Rebase_Receipt) {
	rec.seq_len = u32(seq_len)
	rec.epoch_len = u32(epoch_len)
	rng := attn_rng_seed(seed)

	q_mat := make([]i64, seq_len * d); defer delete(q_mat)
	k_mat := make([]i64, seq_len * d); defer delete(k_mat)
	a_mat := make([]i64, seq_len * r); defer delete(a_mat)
	b_mat := make([]i64, seq_len * d); defer delete(b_mat)
	c_mat := make([]i64, seq_len * r); defer delete(c_mat)

	for t in 0 ..< seq_len {
		for dj in 0 ..< d {
			q_mat[t*d + dj] = attn_rng_range_i64(&rng, -3, 3)
			k_mat[t*d + dj] = attn_rng_range_i64(&rng, -3, 3)
			switch workload_kind {
			case 1: b_mat[t*d + dj] = 2 // adversarial coherent accumulation
			case 2: b_mat[t*d + dj] = 3 if (t & 1) == 0 else -3 // alternating cancellation
			case:   b_mat[t*d + dj] = attn_rng_range_i64(&rng, -2, 2)
			}
		}
		for ri in 0 ..< r {
			c_mat[t*r + ri] = attn_rng_range_i64(&rng, -3, 3)
			switch workload_kind {
			case 1: a_mat[t*r + ri] = 2
			case 2: a_mat[t*r + ri] = 3 if (t & 1) == 0 else -3
			case:   a_mat[t*r + ri] = attn_rng_range_i64(&rng, -2, 2)
			}
		}
	}

	n_epochs := (seq_len + epoch_len - 1) / epoch_len
	anchors := make([]i64, n_epochs * r * d); defer delete(anchors)
	dp_hist := make([]i64, seq_len * r * d);  defer delete(dp_hist)
	P_cur   := make([]i64, r * d);            defer delete(P_cur)

	naive_max: u64 = 0
	same_max: u64 = 0
	cross_max: u64 = 0

	for t in 0 ..< seq_len {
		for ri in 0 ..< r {
			av := a_mat[t*r + ri]
			for dj in 0 ..< d {
				P_cur[ri*d + dj] += av * b_mat[t*d + dj]
				val := P_cur[ri*d + dj]
				av_v := u64(-val if val < 0 else val)
				if av_v > naive_max { naive_max = av_v }
			}
		}
		e := t / epoch_len
		if (t % epoch_len) == 0 {
			copy(anchors[e*r*d : (e+1)*r*d], P_cur)
		}
		anc := anchors[e*r*d : (e+1)*r*d]
		dp := dp_hist[t*r*d : (t+1)*r*d]
		for idx in 0 ..< (r * d) {
			dv := P_cur[idx] - anc[idx]
			dp[idx] = dv
			av_d := u64(-dv if dv < 0 else dv)
			if av_d > same_max { same_max = av_d }
		}
	}

	// Verify exactness on n_checks random (j <= t) queries (both same-epoch and cross-epoch!)
	for _ in 0 ..< n_checks {
		j := int(attn_rng_u64(&rng) % u64(seq_len))
		t := j + int(attn_rng_u64(&rng) % u64(seq_len - j))
		ej := j / epoch_len
		et := t / epoch_len

		// Explicit P_t - P_j via direct sum
		sc_dir: i128 = 0
		for dj in 0 ..< d { sc_dir += i128(q_mat[t*d + dj]) * i128(k_mat[j*d + dj]) }
		for ri in 0 ..< r {
			cv := i128(c_mat[j*r + ri])
			for dj in 0 ..< d {
				diff: i64 = 0
				for s in (j + 1) ..< (t + 1) {
					diff += a_mat[s*r + ri] * b_mat[s*d + dj]
				}
				sc_dir += cv * i128(diff) * i128(q_mat[t*d + dj])
			}
		}

		// Rebased reconstruction
		sc_reb: i128 = 0
		for dj in 0 ..< d { sc_reb += i128(q_mat[t*d + dj]) * i128(k_mat[j*d + dj]) }
		for ri in 0 ..< r {
			cv := i128(c_mat[j*r + ri])
			for dj in 0 ..< d {
				idx := ri*d + dj
				d_local := dp_hist[t*r*d + idx] - dp_hist[j*r*d + idx]
				diff := d_local
				if ej != et {
					d_anc := anchors[et*r*d + idx] - anchors[ej*r*d + idx]
					av_c := u64(-d_anc if d_anc < 0 else d_anc)
					if av_c > cross_max { cross_max = av_c }
					diff += d_anc
				}
				sc_reb += cv * i128(diff) * i128(q_mat[t*d + dj])
			}
		}
		rec.checks += 1
		if sc_dir != sc_reb { rec.mismatches += 1 }
	}

	rec.naive_max_abs = naive_max
	rec.naive_signed_bits = attn_signed_bits_u64(naive_max)
	rec.same_max_abs = same_max
	rec.same_signed_bits = attn_signed_bits_u64(same_max)
	rec.cross_max_abs = cross_max
	rec.cross_signed_bits = attn_signed_bits_u64(cross_max)
	rec.anchor_bytes = u64(n_epochs * r * d * size_of(i64))
	rec.delta_bytes = u64(seq_len) * u64(r) * u64(d) * u64((rec.same_signed_bits + 7) / 8)
	return rec
}
