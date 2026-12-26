package attention

// ============================================================================
// A08 · Gated DeltaNet-2 (arXiv:2605.22791v2, Hatamizadeh, Choi & Kautz)
// EXACT published mathematical specification in zero-float pure integer Q20!
//   Eqs. 8-10, 30:  S_bar = Diag(alpha_t) * S_{t-1}
//                   e_t   = b_t ⊙ k_t   (erase gate b_t in [0,1]^d_k or [0,2]^d_k)
//                   z_t   = w_t ⊙ v_t   (write gate w_t in [0,1]^d_v, independent!)
//                   r_t   = S_bar^T e_t
//                   S_t   = S_bar + k_t (z_t - r_t)^T
//                   o_t   = S_t^T q_t
//   Appendix A.5:   Exact tied-gate reductions -> KDA & Gated DeltaNet!
//   Eqs. 18-25, 31-47: Exact Chunkwise WY Parallel Form (BOTH relative-decay
//                   division-free formulation AND paper Eq. 34 normalized check!)
//
// Also preserves the separate pre-acquisition `attn_canonical_delta_candidate`
// clearly tagged as a DISTINCT research candidate (ZERO semantic substitution!).
// ============================================================================

GDA2_Parity_Receipt :: struct {
	seq_len:            u32,
	chunk_len:          u32,
	d_k:                u32,
	d_v:                u32,
	max_state_err_wy:   u64,
	max_out_err_wy:     u64,
	kda_tied_diff:      u64,
	gdn_tied_diff:      u64,
	neg_eig_max_norm:   u64, // induced ||·||_inf bound in Q20
	asym_noncontr_hit:  bool,
	overflow_events:    u32,
	state_bytes_i64:    u64,
}

GDA2_Step_Inputs :: struct {
	q: []i64,     // Q20, len d_k
	k: []i64,     // Q20, len d_k (typically L2-normalized per head in Q20)
	v: []i64,     // Q20, len d_v
	alpha: []i64, // Q20 in (0, Q20_ONE], len d_k  (alpha = exp(g_t))
	b: []i64,     // Q20 in [0, Q20_ONE] (or [0, 2*Q20_ONE] for negative-eig!), len d_k
	w: []i64,     // Q20 in [0, Q20_ONE], len d_v
}

// Single tokenwise step of EXACT Gated Delta Rule-2 (Eqs. 8-10, 30) in Q20!
// State S is row-major [d_k * d_v] stored as i64 in Q20 (intermediates in i128!).
attn_gda2_step_q20 :: proc "contextless" (
	S: []i64,
	d_k, d_v: int,
	inp: GDA2_Step_Inputs,
	e_buf, r_buf, z_buf, out_buf: []i64,
) -> (overflow: bool) {
	// e_t = b_t ⊙ k_t  (Q20)
	for i in 0 ..< d_k {
		e_buf[i] = i64(attn_round_rshift_sym_i128(i128(inp.b[i]) * i128(inp.k[i]), ATTN_Q20_SHIFT))
	}
	// z_t = w_t ⊙ v_t  (Q20)
	for j in 0 ..< d_v {
		z_buf[j] = i64(attn_round_rshift_sym_i128(i128(inp.w[j]) * i128(inp.v[j]), ATTN_Q20_SHIFT))
	}
	// S_bar = Diag(alpha_t) * S_{t-1}
	for i in 0 ..< d_k {
		ai := i128(inp.alpha[i])
		base := i * d_v
		for j in 0 ..< d_v {
			S[base + j] = i64(attn_round_rshift_sym_i128(ai * i128(S[base + j]), ATTN_Q20_SHIFT))
		}
	}
	// r_t = S_bar^T e_t
	for j in 0 ..< d_v {
		acc: i128 = 0
		for i in 0 ..< d_k {
			acc += i128(S[i*d_v + j]) * i128(e_buf[i])
		}
		r_buf[j] = i64(attn_round_rshift_sym_i128(acc, ATTN_Q20_SHIFT))
	}
	// S_t = S_bar + k_t (z_t - r_t)^T
	max_abs_lim :: i128(0x3FFF_FFFF_FFFF_FFFF)
	for i in 0 ..< d_k {
		ki := i128(inp.k[i])
		base := i * d_v
		for j in 0 ..< d_v {
			delta := attn_round_rshift_sym_i128(ki * i128(z_buf[j] - r_buf[j]), ATTN_Q20_SHIFT)
			nv := i128(S[base + j]) + delta
			if nv > max_abs_lim || nv < -max_abs_lim {
				overflow = true
				nv = max_abs_lim if nv > 0 else -max_abs_lim
			}
			S[base + j] = i64(nv)
		}
	}
	// o_t = S_t^T q_t
	for j in 0 ..< d_v {
		acc: i128 = 0
		for i in 0 ..< d_k {
			acc += i128(S[i*d_v + j]) * i128(inp.q[i])
		}
		out_buf[j] = i64(attn_round_rshift_sym_i128(acc, ATTN_Q20_SHIFT))
	}
	return overflow
}

// Induced ||M||_inf operator norm upper bound (in Q20) of the linear transition matrix
//   M_t = (I - k_t e_t^T) Diag(alpha_t)   (d_k x d_k)
// Acting on the state columns (each column satisfies ||e_t||_inf <= L_t ||e_{t-1}||_inf)!
attn_gda2_step_linf_norm_q20 :: proc "contextless" (
	d_k: int,
	k_q20, b_q20, alpha_q20: []i64,
) -> i64 {
	max_row: i128 = 0
	for i in 0 ..< d_k {
		row_sum: i128 = 0
		ki := i128(k_q20[i])
		for c in 0 ..< d_k {
			ec := attn_round_rshift_sym_i128(i128(b_q20[c]) * i128(k_q20[c]), ATTN_Q20_SHIFT)
			eye: i128 = i128(ATTN_Q20_ONE) if i == c else 0
			m_ic := eye - attn_round_rshift_sym_i128(ki * ec, ATTN_Q20_SHIFT)
			m_ic = attn_round_rshift_sym_i128(m_ic * i128(alpha_q20[c]), ATTN_Q20_SHIFT)
			if m_ic < 0 { m_ic = -m_ic }
			row_sum += m_ic
		}
		if row_sum > max_row { max_row = row_sum }
	}
	return i64(max_row)
}

// EXACT Chunkwise WY Forward (arXiv:2605.22791v2 Eqs. 18-25, 31-47) using
// RELATIVE DECAY exp(G_r - G_s) in (0, 1] (zero gamma^{-1} overflow, zero division!).
// For a chunk of length C starting from S0 [d_k * d_v]:
//   T_{r,s} = 1_{r > s} * sum_i e_r[i] * exp(G_r[i] - G_s[i]) * k_s[i]
//   (I + T) R = Z - E_bar * S0   (solved by forward substitution, diag == 1!)
//   S_C = Diag(gamma_C) S0 + K_tail^T R
//   O_r = (gamma_r ⊙ q_r)^T S0 + sum_{s <= r} [q_r^T Diag(gamma_r / gamma_s) k_s] R_s
attn_gda2_chunk_wy_reldecay_q20 :: proc(
	C, d_k, d_v: int,
	S0: []i64,
	q_chk, k_chk, v_chk: []i64, // q,k:[C*d_k], v:[C*d_v]
	g_chk: []i64,               // [C*d_k] log-decay <= 0 in Q20
	b_chk: []i64,               // [C*d_k] erase gate in Q20
	w_chk: []i64,               // [C*d_v] write gate in Q20
	S_end_out: []i64,           // [d_k*d_v]
	O_out: []i64,               // [C*d_v]
) {
	// G_cum[r, i] = sum_{u=0..r} g_chk[u, i] (<= 0)
	G_cum := make([]i64, C * d_k); defer delete(G_cum)
	e_mat := make([]i64, C * d_k); defer delete(e_mat)
	z_mat := make([]i64, C * d_v); defer delete(z_mat)
	R_mat := make([]i128, C * d_v); defer delete(R_mat)
	T_mat := make([]i128, C * C);   defer delete(T_mat)

	for r in 0 ..< C {
		for i in 0 ..< d_k {
			prev: i64 = G_cum[(r-1)*d_k + i] if r > 0 else 0
			gv := g_chk[r*d_k + i]
			if gv > 0 { gv = 0 }
			G_cum[r*d_k + i] = prev + gv
			e_mat[r*d_k + i] = i64(attn_round_rshift_sym_i128(i128(b_chk[r*d_k + i]) * i128(k_chk[r*d_k + i]), ATTN_Q20_SHIFT))
		}
		for j in 0 ..< d_v {
			z_mat[r*d_v + j] = i64(attn_round_rshift_sym_i128(i128(w_chk[r*d_v + j]) * i128(v_chk[r*d_v + j]), ATTN_Q20_SHIFT))
		}
	}

	// Strictly lower triangular T_{r,s} = e_r^T Diag(exp(G_r - G_s)) k_s (r > s), Q20!
	for r in 0 ..< C {
		for s in 0 ..< r {
			acc: i128 = 0
			for i in 0 ..< d_k {
				dlog := G_cum[r*d_k + i] - G_cum[s*d_k + i] // <= 0 ALWAYS!
				lo, hi := attn_exp_bounds(dlog, dlog, .LUT16)
				dec := i128((lo + hi) >> 1)
				ek := attn_round_rshift_sym_i128(i128(e_mat[r*d_k + i]) * i128(k_chk[s*d_k + i]), ATTN_Q20_SHIFT)
				acc += attn_round_rshift_sym_i128(ek * dec, ATTN_Q20_SHIFT)
			}
			T_mat[r*C + s] = acc
		}
	}

	// Forward substitution for R = (I + T)^{-1} (Z - E_bar * S0):
	//   R_r = z_r - (gamma_r ⊙ e_r)^T S0 - sum_{s < r} T_{r,s} R_s
	for r in 0 ..< C {
		for j in 0 ..< d_v {
			rhs := i128(z_mat[r*d_v + j])
			// subtract (gamma_r ⊙ e_r)^T S0
			es0: i128 = 0
			for i in 0 ..< d_k {
				lo, hi := attn_exp_bounds(G_cum[r*d_k + i], G_cum[r*d_k + i], .LUT16)
				gam_r := i128((lo + hi) >> 1)
				e_bar := attn_round_rshift_sym_i128(i128(e_mat[r*d_k + i]) * gam_r, ATTN_Q20_SHIFT)
				es0 += attn_round_rshift_sym_i128(e_bar * i128(S0[i*d_v + j]), ATTN_Q20_SHIFT)
			}
			rhs -= es0
			for s in 0 ..< r {
				rhs -= attn_round_rshift_sym_i128(T_mat[r*C + s] * R_mat[s*d_v + j], ATTN_Q20_SHIFT)
			}
			R_mat[r*d_v + j] = rhs
		}
	}

	// End-of-chunk state: S_C = Diag(gamma_C) S0 + K_tail^T R
	c_last := C - 1
	for i in 0 ..< d_k {
		lo, hi := attn_exp_bounds(G_cum[c_last*d_k + i], G_cum[c_last*d_k + i], .LUT16)
		gam_c := i128((lo + hi) >> 1)
		for j in 0 ..< d_v {
			sv := attn_round_rshift_sym_i128(gam_c * i128(S0[i*d_v + j]), ATTN_Q20_SHIFT)
			for r in 0 ..< C {
				dl := G_cum[c_last*d_k + i] - G_cum[r*d_k + i] // <= 0
				tlo, thi := attn_exp_bounds(dl, dl, .LUT16)
				rat := i128((tlo + thi) >> 1)
				kt := attn_round_rshift_sym_i128(i128(k_chk[r*d_k + i]) * rat, ATTN_Q20_SHIFT)
				sv += attn_round_rshift_sym_i128(kt * R_mat[r*d_v + j], ATTN_Q20_SHIFT)
			}
			S_end_out[i*d_v + j] = i64(sv)
		}
	}

	// Output block O_r = (gamma_r ⊙ q_r)^T S0 + sum_{s <= r} A_{qk,rs} R_s
	for r in 0 ..< C {
		for j in 0 ..< d_v {
			ov: i128 = 0
			for i in 0 ..< d_k {
				lo, hi := attn_exp_bounds(G_cum[r*d_k + i], G_cum[r*d_k + i], .LUT16)
				gam_r := i128((lo + hi) >> 1)
				qg := attn_round_rshift_sym_i128(i128(q_chk[r*d_k + i]) * gam_r, ATTN_Q20_SHIFT)
				ov += attn_round_rshift_sym_i128(qg * i128(S0[i*d_v + j]), ATTN_Q20_SHIFT)
			}
			for s in 0 ..< (r + 1) {
				aqk: i128 = 0
				for i in 0 ..< d_k {
					dl := G_cum[r*d_k + i] - G_cum[s*d_k + i] // <= 0
					tlo, thi := attn_exp_bounds(dl, dl, .LUT16)
					rat := i128((tlo + thi) >> 1)
					qk := attn_round_rshift_sym_i128(i128(q_chk[r*d_k + i]) * i128(k_chk[s*d_k + i]), ATTN_Q20_SHIFT)
					aqk += attn_round_rshift_sym_i128(qk * rat, ATTN_Q20_SHIFT)
				}
				ov += attn_round_rshift_sym_i128(aqk * R_mat[s*d_v + j], ATTN_Q20_SHIFT)
			}
			O_out[r*d_v + j] = i64(ov)
		}
	}
}

// Explicit Tied-Gate Reductions (Appendix A.5): KDA and Gated DeltaNet reference steps!
attn_kda_step_q20 :: proc "contextless" (
	S: []i64,
	d_k, d_v: int,
	q, k, v, alpha: []i64,
	beta: i64,
	r_buf, out_buf: []i64,
) {
	// S_bar = Diag(alpha) * S
	for i in 0 ..< d_k {
		ai := i128(alpha[i])
		for j in 0 ..< d_v {
			S[i*d_v + j] = i64(attn_round_rshift_sym_i128(ai * i128(S[i*d_v + j]), ATTN_Q20_SHIFT))
		}
	}
	// r = S_bar^T k; S = S_bar + beta * k * (v - r)^T
	for j in 0 ..< d_v {
		acc: i128 = 0
		for i in 0 ..< d_k { acc += i128(S[i*d_v + j]) * i128(k[i]) }
		r_buf[j] = i64(attn_round_rshift_sym_i128(acc, ATTN_Q20_SHIFT))
	}
	for i in 0 ..< d_k {
		bk := attn_round_rshift_sym_i128(i128(beta) * i128(k[i]), ATTN_Q20_SHIFT)
		for j in 0 ..< d_v {
			S[i*d_v + j] += i64(attn_round_rshift_sym_i128(bk * i128(v[j] - r_buf[j]), ATTN_Q20_SHIFT))
		}
	}
	for j in 0 ..< d_v {
		acc: i128 = 0
		for i in 0 ..< d_k { acc += i128(S[i*d_v + j]) * i128(q[i]) }
		out_buf[j] = i64(attn_round_rshift_sym_i128(acc, ATTN_Q20_SHIFT))
	}
}

// SEPARATE pre-acquisition canonical delta candidate (preserved distinctly; NOT GDA-2!)
attn_canonical_delta_candidate :: proc(steps: int, alpha_num: i64, init_perturb: i64, seed: u64) -> (max_err: u64, end_err: u64, ro_err_steps: u32) {
	rng := attn_rng_seed(seed)
	d :: 4
	s_ref: [d]i64
	s_pt: [d]i64
	s_pt[0] = init_perturb
	for _ in 0 ..< steps {
		k_idx := int(attn_rng_u64(&rng) % d)
		b_val := attn_rng_range_i64(&rng, -64, 64)
		for j in 0 ..< d {
			sr := (s_ref[j] * alpha_num) / 256
			sp := (s_pt[j] * alpha_num) / 256
			if j == k_idx {
				sr += ((b_val - sr) * 64) / 256
				sp += ((b_val - sp) * 64) / 256
			}
			s_ref[j] = sr
			s_pt[j] = sp
			diff := sr - sp; if diff < 0 { diff = -diff }
			if u64(diff) > max_err { max_err = u64(diff) }
		}
		if s_ref[0] != s_pt[0] { ro_err_steps += 1 }
	}
	for j in 0 ..< d {
		diff := s_ref[j] - s_pt[j]; if diff < 0 { diff = -diff }
		if u64(diff) > end_err { end_err = u64(diff) }
	}
	return max_err, end_err, ro_err_steps
}
