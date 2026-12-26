package chronospindle

// ============================================================================
// Wing II · Veil
//   - Asymmetric adaptive-width reciprocal factorization u = T_k*(K v), v = T_j*(K^T u)
//   - Negative control: symmetrized (K + K^T) power iteration
//   - Centered cross-time covariance K_cov = N*K - M1_cur * M1_prev^T
//   - L1-normalized integer power iteration + Ray Scan over a in {+-1..+-48}
//   - World 10 Last Wall:
//       * Differential OTP (dx = x_t ^ x_{t-1}, dy = y_t * y_{t-1}) -> M2^Delta / BoolTensor3
//       * Top-8 spatial M2 shortlist -> 8x8 lifted K_{P,cov} (256 B)
//       * Orthogonal Walsh strata (M1 odd vs M2 even)
// Pure integer, zero floats, zero raw buffer.
// ============================================================================

cs_veil_reset :: proc "contextless" (v: ^CS_Veil) {
	v^ = {}
}

cs_veil_renorm_m2 :: proc "contextless" (mat: ^[CS_D][CS_D]i32) -> bool {
	max_abs: i32 = 0
	for i in 0..<CS_D {
		for j in 0..<CS_D {
			av := cs_iabs32(mat[i][j])
			if av > max_abs { max_abs = av }
		}
	}
	if max_abs >= 1_000_000_000 {
		for i in 0..<CS_D {
			for j in 0..<CS_D {
				mat[i][j] >>= 1
			}
		}
		return true
	}
	return false
}

// Stream 1 tick into spatial M1, M2, and differential OTP M2^Delta (and optional BoolTensor3).
// Pass bt3 = nil when 3-XOR scratch is not attached.
cs_veil_push :: proc "contextless" (v: ^CS_Veil, x: u16, y_pm1: i8, bt3: ^CS_BoolTensor3 = nil) -> bool {
	renormed := false
	s: [CS_D]i32
	yi := i32(y_pm1)
	for i in 0..<CS_D {
		si: i32 = 1 if ((x >> uint(i)) & 1) != 0 else -1
		s[i] = si
		v.m1_cur[i] += si * yi
	}
	for i in 0..<CS_D {
		sy := s[i] * yi
		for j in (i + 1)..<CS_D {
			v.m2_spatial[i][j] += sy * s[j]
			v.m2_spatial[j][i] = v.m2_spatial[i][j]
		}
	}
	if cs_veil_renorm_m2(&v.m2_spatial) { renormed = true }

	if v.has_prev != 0 {
		v.n_pairs += 1
		dx_bits := x ~ v.prev_x
		dy := yi * i32(v.prev_y_pm1)
		ds: [CS_D]i32
		ps: [CS_D]i32
		for i in 0..<CS_D {
			// For x_t in {+1,-1} encoded as bit {1,0}: x_t * x_{t-1} = +1 iff bit unchanged!
			ds[i] = -1 if ((dx_bits >> uint(i)) & 1) != 0 else 1
			ps[i] = 1 if ((v.prev_x >> uint(i)) & 1) != 0 else -1
			v.m1_prev[i] += ps[i] * i32(v.prev_y_pm1)
		}
		for i in 0..<CS_D {
			sy_d := ds[i] * dy
			sy_k := s[i] * dy
			for j in 0..<CS_D {
				v.k_pair[i][j] += sy_k * ps[j]
			}
			for j in (i + 1)..<CS_D {
				v.m2_delta[i][j] += sy_d * ds[j]
				v.m2_delta[j][i] = v.m2_delta[i][j]
			}
		}
		if cs_veil_renorm_m2(&v.k_pair) { renormed = true }
		if cs_veil_renorm_m2(&v.m2_delta) { renormed = true }

		if bt3 != nil {
			// Encode differential signs into u16: bit=1 => +1 (unchanged), bit=0 => -1 (flipped).
			dx_pm1 := (~dx_bits) & 0xFFFF
			cs_bt3_add(bt3, dx_pm1, i8(dy))
		}

		if v.lift_ready != 0 {
			v.n_lift += 1
			zc: [CS_SHORT_PAIRS]i32
			zp: [CS_SHORT_PAIRS]i32
			for p in 0..<CS_SHORT_PAIRS {
				a := int(v.short_a[p])
				b := int(v.short_b[p])
				pa: i32 = 1 if ((v.prev_x >> uint(a)) & 1) != 0 else -1
				pb: i32 = 1 if ((v.prev_x >> uint(b)) & 1) != 0 else -1
				zc[p] = s[a] * s[b]
				zp[p] = pa * pb
				v.m1_lift_cur[p] += zc[p] * yi
				v.m1_lift_prev[p] += zp[p] * i32(v.prev_y_pm1)
			}
			for p in 0..<CS_SHORT_PAIRS {
				zy := zc[p] * dy
				for q in 0..<CS_SHORT_PAIRS {
					v.k_lift[p][q] += zy * zp[q]
				}
			}
		}
	}

	v.prev_x = x
	v.prev_y_pm1 = y_pm1
	v.has_prev = 1
	return renormed
}

// Export k_pair, m1_cur, m1_prev to i64 for centered K_cov construction.
cs_veil_export_kcov :: proc "contextless" (v: ^CS_Veil, out_m1c: ^[CS_D]i64, out_kcov: ^[CS_D][CS_D]i64) {
	k64: [CS_D][CS_D]i64
	m1c: [CS_D]i64
	m1p: [CS_D]i64
	for i in 0..<CS_D {
		m1c[i] = i64(v.m1_cur[i])
		m1p[i] = i64(v.m1_prev[i])
		for j in 0..<CS_D {
			k64[i][j] = i64(v.k_pair[i][j])
		}
	}
	out_m1c^ = m1c
	cs_veil_build_kcov(&k64, &m1c, &m1p, i64(v.n_pairs), out_kcov)
}

// Compute anti-sticky autocorrelation sign directly from Veil k_pair: u^T K_pair v < 0 flags rho < 0.
cs_veil_check_anti_sticky :: proc "contextless" (v: ^CS_Veil, u: ^[CS_D]i8) -> (quad: i64, anti_sticky: bool) {
	quad = 0
	for i in 0..<CS_D {
		if u[i] == 0 { continue }
		for j in 0..<CS_D {
			if u[j] == 0 { continue }
			quad += i64(u[i]) * i64(v.k_pair[i][j]) * i64(u[j])
		}
	}
	return quad, quad < 0
}

// Compute exact centered cross-time covariance K_cov = N*K - M1_cur * M1_prev^T (in i64).
cs_veil_build_kcov :: proc "contextless" (
	k_raw: ^[CS_D][CS_D]i64,
	m1_cur, m1_prev: ^[CS_D]i64,
	n_pairs: i64,
	out_kcov: ^[CS_D][CS_D]i64,
) {
	// Guard i64 overflow via safe downshift if n_pairs * max|k| approaches limit.
	max_k: i64 = 1
	for i in 0..<CS_D {
		for j in 0..<CS_D {
			av := cs_iabs64(k_raw[i][j])
			if av > max_k { max_k = av }
		}
	}
	sh: uint = 0
	for (n_pairs * max_k) > (1 << 56) {
		sh += 1
		max_k >>= 1
		if max_k == 0 { max_k = 1; break }
	}
	for i in 0..<CS_D {
		for j in 0..<CS_D {
			term_k := (i128(n_pairs) * i128(k_raw[i][j])) >> sh
			term_m := (i128(m1_cur[i]) * i128(m1_prev[j])) >> sh
			out_kcov[i][j] = i64(term_k - term_m)
		}
	}
}

// Pure integer scaling helper to avoid overflow in power iterations.
@(private)
cs_scale_vec_i64 :: proc "contextless" (v: ^[CS_D]i64) {
	mx: i64 = 0
	for i in 0..<CS_D {
		av := cs_iabs64(v[i])
		if av > mx { mx = av }
	}
	if mx > 1024 {
		div := mx / 1024
		if div < 1 { div = 1 }
		for i in 0..<CS_D {
			v[i] /= div
		}
	}
}

// Asymmetric Adaptive-Width Reciprocal Factorization:
//   u_{n+1} = T_{k*}(K v_n),  v_{n+1} = T_{j*}(K^T u_{n+1})
// with Cauchy-Schwarz matched-filter width selection over {1, 3, 5, 7}.
cs_veil_asymmetric_factor :: proc "contextless" (
	k_mat: ^[CS_D][CS_D]i64,
) -> (f_out: CS_State_Fn, f_trig: CS_State_Fn, u_vec: [CS_D]i8, v_vec: [CS_D]i8, ku: int, jv: int) {
	widths := [4]int{1, 3, 5, 7}
	// Seed column with max L1 energy (break ties deterministically by index)
	best_c := 0
	best_e: i128 = -1
	for j in 0..<CS_D {
		e: i128 = 0
		for i in 0..<CS_D { e += i128(cs_iabs64(k_mat[i][j])) }
		if e > best_e { best_e = e; best_c = j }
	}
	col: [CS_D]i64
	for i in 0..<CS_D { col[i] = k_mat[i][best_c] }
	ku, _ = cs_infer_width_mf(&col, widths[:])
	f_out, u_vec = cs_top_k_maj(&col, ku)

	// Reciprocal iterations
	g_u: [CS_D]i64
	g_v: [CS_D]i64
	jv = widths[0]
	for _ in 0..<8 {
		// g_v = K^T u
		for j in 0..<CS_D {
			s: i128 = 0
			for i in 0..<CS_D {
				if u_vec[i] != 0 { s += i128(k_mat[i][j]) * i128(u_vec[i]) }
			}
			g_v[j] = i64(s)
		}
		jv, _ = cs_infer_width_mf(&g_v, widths[:])
		fn_v, vn := cs_top_k_maj(&g_v, jv)
		// g_u = K v
		for i in 0..<CS_D {
			s: i128 = 0
			for j in 0..<CS_D {
				if vn[j] != 0 { s += i128(k_mat[i][j]) * i128(vn[j]) }
			}
			g_u[i] = i64(s)
		}
		ku, _ = cs_infer_width_mf(&g_u, widths[:])
		fn_u, un := cs_top_k_maj(&g_u, ku)
		same := cs_fn_eq(fn_u, f_out) && cs_fn_eq(fn_v, f_trig)
		f_out = fn_u
		f_trig = fn_v
		u_vec = un
		v_vec = vn
		if same { break }
	}
	return f_out, f_trig, u_vec, v_vec, ku, jv
}

// Negative control: symmetrized (K + K^T) symmetric power iteration (mixes u and v, loses directionality).
cs_veil_sym_control_factor :: proc "contextless" (k_mat: ^[CS_D][CS_D]i64) -> CS_State_Fn {
	sym: [CS_D][CS_D]i64
	for i in 0..<CS_D {
		for j in 0..<CS_D {
			sym[i][j] = k_mat[i][j] + k_mat[j][i]
		}
	}
	v: [CS_D]i64
	// Uniform positive seed into symmetric power iteration v <- (K + K^T) v
	for i in 0..<CS_D {
		s: i128 = 0
		for j in 0..<CS_D { s += i128(cs_iabs64(sym[i][j])) }
		v[i] = i64(s >> 4)
	}
	cs_scale_vec_i64(&v)
	nxt: [CS_D]i64
	for _ in 0..<8 {
		for i in 0..<CS_D {
			s: i128 = 0
			for j in 0..<CS_D { s += i128(sym[i][j]) * i128(v[j]) }
			nxt[i] = i64(s >> 4)
		}
		cs_scale_vec_i64(&nxt)
		v = nxt
	}
	widths := [4]int{1, 3, 5, 7}
	k_hat, _ := cs_infer_width_mf(&v, widths[:])
	f_sym, _ := cs_top_k_maj(&v, k_hat)
	return f_sym
}

// Integer L1-normalized power iteration for dominant left singular direction d of K_cov.
cs_veil_dominant_dir :: proc "contextless" (kcov: ^[CS_D][CS_D]i64) -> (dv: [CS_D]i64) {
	best_c := 0
	best_e: i128 = -1
	for j in 0..<CS_D {
		e: i128 = 0
		for i in 0..<CS_D { e += i128(cs_iabs64(kcov[i][j])) }
		if e > best_e { best_e = e; best_c = j }
	}
	for i in 0..<CS_D { dv[i] = kcov[i][best_c] }
	cs_scale_vec_i64(&dv)

	rv: [CS_D]i64
	for _ in 0..<8 {
		for j in 0..<CS_D {
			s: i128 = 0
			for i in 0..<CS_D { s += i128(kcov[i][j]) * i128(dv[i]) }
			rv[j] = i64(s >> 4)
		}
		cs_scale_vec_i64(&rv)
		for i in 0..<CS_D {
			s: i128 = 0
			for j in 0..<CS_D { s += i128(kcov[i][j]) * i128(rv[j]) }
			dv[i] = i64(s >> 4)
		}
		cs_scale_vec_i64(&dv)
	}
	return dv
}

@(private)
cs_top_m_sum_abs :: proc "contextless" (v: ^[CS_D]i64, m: int) -> i64 {
	a: [CS_D]i64
	for i in 0..<CS_D { a[i] = cs_iabs64(v[i]) }
	for i in 1..<CS_D {
		key := a[i]
		j := i - 1
		for j >= 0 && a[j] < key {
			a[j + 1] = a[j]
			j -= 1
		}
		a[j + 1] = key
	}
	s: i64 = 0
	for i in 0..<m { s += a[i] }
	return s if s > 0 else 1
}

// Matched-filter Ray Scan on 16*M1 + a*d (a in {+-1..+-48}) for unequal dwell & overlap.
cs_veil_ray_scan :: proc "contextless" (
	m1: ^[CS_D]i64,
	kcov: ^[CS_D][CS_D]i64,
	widths: []int,
) -> (f0: CS_State_Fn, f1: CS_State_Fn) {
	dv := cs_veil_dominant_dir(kcov)
	m1_t := cs_top_m_sum_abs(m1, 8)
	d_t := cs_top_m_sum_abs(&dv, 8)
	dv_eq: [CS_D]i64
	for i in 0..<CS_D {
		dv_eq[i] = i64((i128(dv[i]) * i128(m1_t)) / i128(d_t))
	}

	best_p_sc: i64 = -1_000_000_000
	best_n_sc: i64 = -1_000_000_000
	best_p_vec: [CS_D]i64
	best_n_vec: [CS_D]i64
	for a16 in 1..=48 {
		vp: [CS_D]i64
		vn: [CS_D]i64
		for i in 0..<CS_D {
			vp[i] = 16 * m1[i] + i64(a16) * dv_eq[i]
			vn[i] = 16 * m1[i] - i64(a16) * dv_eq[i]
		}
		kp, scp := cs_infer_width_mf(&vp, widths)
		if scp > best_p_sc {
			best_p_sc = scp
			f0, _ = cs_top_k_maj(&vp, kp)
			best_p_vec = vp
		}
		kn, scn := cs_infer_width_mf(&vn, widths)
		if scn > best_n_sc {
			best_n_sc = scn
			f1, _ = cs_top_k_maj(&vn, kn)
			best_n_vec = vn
		}
	}
	f0.out_sgn = cs_align_sign(&best_p_vec, f0)
	f1.out_sgn = cs_align_sign(&best_n_vec, f1)
	return f0, f1
}

// Negative control: equal-scale M1 +/- d_eq (fails under unequal dwell pi0 != pi1).
cs_veil_equal_scale_control :: proc "contextless" (
	m1: ^[CS_D]i64,
	kcov: ^[CS_D][CS_D]i64,
	k: int,
) -> (f0: CS_State_Fn, f1: CS_State_Fn) {
	dv := cs_veil_dominant_dir(kcov)
	m1_t := cs_top_m_sum_abs(m1, 2 * k)
	d_t := cs_top_m_sum_abs(&dv, 2 * k)
	vp: [CS_D]i64
	vn: [CS_D]i64
	for i in 0..<CS_D {
		de := i64((i128(dv[i]) * i128(m1_t)) / i128(d_t))
		vp[i] = m1[i] + de
		vn[i] = m1[i] - de
	}
	f0, _ = cs_top_k_maj(&vp, k)
	f1, _ = cs_top_k_maj(&vn, k)
	f0.out_sgn = cs_align_sign(&vp, f0)
	f1.out_sgn = cs_align_sign(&vn, f1)
	return f0, f1
}

// Extract top-1 pair from an M2 matrix (zero diagonal ignored).
cs_veil_best_m2_pair :: proc "contextless" (mat: ^[CS_D][CS_D]i32) -> (a, b: int, val: i32) {
	best_abs: i32 = -1
	for i in 0..<CS_D {
		for j in (i + 1)..<CS_D {
			av := cs_iabs32(mat[i][j])
			if av > best_abs {
				best_abs = av
				a, b = i, j
				val = mat[i][j]
			}
		}
	}
	return a, b, val
}

// Lock top-8 spatial M2 pairs into the lifted 8x8 K_{P,cov} bank.
cs_veil_lock_top8_pairs :: proc "contextless" (v: ^CS_Veil) {
	// Collect top 8 pairs (i < j) by |m2_spatial[i][j]|
	scores: [CS_SHORT_PAIRS]i32
	for p in 0..<CS_SHORT_PAIRS { scores[p] = -1 }
	for i in 0..<CS_D {
		for j in (i + 1)..<CS_D {
			av := cs_iabs32(v.m2_spatial[i][j])
			if av > scores[CS_SHORT_PAIRS - 1] {
				pos := CS_SHORT_PAIRS - 1
				for pos > 0 && av > scores[pos - 1] {
					scores[pos] = scores[pos - 1]
					v.short_a[pos] = v.short_a[pos - 1]
					v.short_b[pos] = v.short_b[pos - 1]
					pos -= 1
				}
				scores[pos] = av
				v.short_a[pos] = u8(i)
				v.short_b[pos] = u8(j)
			}
		}
	}
	v.k_lift = {}
	v.m1_lift_cur = {}
	v.m1_lift_prev = {}
	v.n_lift = 0
	v.lift_ready = 1
}

// Extract the two unrelated pure 2-XOR states from the 8x8 lifted K_{P,cov} (256 B).
cs_veil_solve_lifted_xor2 :: proc "contextless" (v: ^CS_Veil) -> (f0: CS_State_Fn, f1: CS_State_Fn) {
	kc: [CS_SHORT_PAIRS][CS_SHORT_PAIRS]i64
	n := i128(v.n_lift)
	if n == 0 { n = 1 }
	for p in 0..<CS_SHORT_PAIRS {
		for q in 0..<CS_SHORT_PAIRS {
			kc[p][q] = i64(n * i128(v.k_lift[p][q]) - i128(v.m1_lift_cur[p]) * i128(v.m1_lift_prev[q]))
		}
	}
	best_c := 0
	best_e: i128 = -1
	for q in 0..<CS_SHORT_PAIRS {
		e: i128 = 0
		for p in 0..<CS_SHORT_PAIRS { e += i128(cs_iabs64(kc[p][q])) }
		if e > best_e { best_e = e; best_c = q }
	}
	dv: [CS_SHORT_PAIRS]i64
	for p in 0..<CS_SHORT_PAIRS { dv[p] = kc[p][best_c] }
	// Power iteration on 8x8 kc
	rv: [CS_SHORT_PAIRS]i64
	for _ in 0..<6 {
		mx: i64 = 0
		for q in 0..<CS_SHORT_PAIRS {
			s: i128 = 0
			for p in 0..<CS_SHORT_PAIRS { s += i128(kc[p][q]) * i128(dv[p]) }
			rv[q] = i64(s >> 8)
			if cs_iabs64(rv[q]) > mx { mx = cs_iabs64(rv[q]) }
		}
		if mx > 1024 {
			d := mx / 1024
			for q in 0..<CS_SHORT_PAIRS { rv[q] /= d }
		}
		mx = 0
		for p in 0..<CS_SHORT_PAIRS {
			s: i128 = 0
			for q in 0..<CS_SHORT_PAIRS { s += i128(kc[p][q]) * i128(rv[q]) }
			dv[p] = i64(s >> 8)
			if cs_iabs64(dv[p]) > mx { mx = cs_iabs64(dv[p]) }
		}
		if mx > 1024 {
			d := mx / 1024
			for p in 0..<CS_SHORT_PAIRS { dv[p] /= d }
		}
	}
	idx_pos := 0
	idx_neg := 0
	for p in 1..<CS_SHORT_PAIRS {
		if dv[p] > dv[idx_pos] { idx_pos = p }
		if dv[p] < dv[idx_neg] { idx_neg = p }
	}
	a0, b0 := int(v.short_a[idx_pos]), int(v.short_b[idx_pos])
	a1, b1 := int(v.short_a[idx_neg]), int(v.short_b[idx_neg])
	sg0: i8 = 1 if v.m2_spatial[a0][b0] >= 0 else -1
	sg1: i8 = 1 if v.m2_spatial[a1][b1] >= 0 else -1
	f0 = CS_State_Fn{mask = (u16(1) << uint(a0)) | (u16(1) << uint(b0)), out_sgn = sg0, kind = 1}
	f1 = CS_State_Fn{mask = (u16(1) << uint(a1)) | (u16(1) << uint(b1)), out_sgn = sg1, kind = 1}
	return f0, f1
}
