package crossbar

// ============================================================================
// C01..C07 · CROSSBAR Core Routing, Screening, Angular Admission, Variable
// Recruitment/Null Sink, Admission-First Balancing, Certified Top-k & Ecology
// ============================================================================

// C01 · Signed 64-point Fast Walsh-Hadamard Transform (exact integer, 0 float!)
// Packs sign bits (>= 0 -> 1, < 0 -> 0) into a single 64-bit syndrome word.
cb_sfwht_sign_u64 :: proc "contextless" (x: []i32, signs: []i8) -> u64 {
	buf: [64]i64
	n := len(x)
	if n > 64 { n = 64 }
	for i in 0 ..< n {
		buf[i] = i64(x[i]) * i64(signs[i])
	}
	// Butterfly stages: h = 1, 2, 4, 8, 16, 32
	for h := 1; h < 64; h <<= 1 {
		step := h << 1
		for i := 0; i < 64; i += step {
			for j := i; j < i + h; j += 1 {
				u := buf[j]
				v := buf[j + h]
				buf[j]     = u + v
				buf[j + h] = u - v
			}
		}
	}
	sig: u64 = 0
	for i in 0 ..< 64 {
		if buf[i] >= 0 { sig |= u64(1) << uint(i) }
	}
	return sig
}

// Control: Unbalanced sign-only SimHash (no Hadamard mixing!)
cb_simhash_u64 :: proc "contextless" (x: []i32, signs: []i8) -> u64 {
	sig: u64 = 0
	n := len(x)
	if n > 64 { n = 64 }
	for i in 0 ..< n {
		if i64(x[i]) * i64(signs[i]) >= 0 { sig |= u64(1) << uint(i) }
	}
	return sig
}

// Exact integer dot product & squared L2 norm (i128 safe)
cb_dot_i32 :: #force_inline proc "contextless" (a, b: []i32) -> i128 {
	s: i128 = 0
	for i in 0 ..< len(a) { s += i128(a[i]) * i128(b[i]) }
	return s
}

cb_norm2_i32 :: #force_inline proc "contextless" (a: []i32) -> u128 {
	s: u128 = 0
	for i in 0 ..< len(a) {
		v := i128(a[i])
		s += u128(v * v)
	}
	return s
}

// C02 · Exact division-free, sqrt-free, 256-bit overflow-free Angular Admission:
//   d > 0  AND  b^2 * d^2 >= a^2 * X * P
// Zero vectors (X == 0 or P == 0) safely return false!
cb_angular_admit :: #force_inline proc "contextless" (d: i128, x_norm2, p_norm2: u128, tau_a, tau_b: u64) -> bool {
	if d <= 0 || x_norm2 == 0 || p_norm2 == 0 || tau_b == 0 { return false }
	// d > 0 => d^2 fits in 256b; compute b^2 * d^2 vs a^2 * (X * P) exactly!
	du := u128(d)
	dh, dl := cb_mul_u128_wide(du, du)
	b2 := u128(tau_b) * u128(tau_b)
	// Multiply (dh, dl) * b2 assuming dh == 0 (for D<=1024, i32 coords, d <= 1024*2^62 -> checked below)
	if dh != 0 { return false } // overflow guard fails closed!
	lh, ll := cb_mul_u128_wide(dl, b2)

	xh, xl := cb_mul_u128_wide(x_norm2, p_norm2)
	if xh != 0 { return false } // overflow guard fails closed!
	a2 := u128(tau_a) * u128(tau_a)
	rh, rl := cb_mul_u128_wide(xl, a2)
	return cb_cmp_u256(lh, ll, rh, rl) >= 0
}

// Exact zero-float normalized angular comparison between two positive-dot candidates:
//   d1 / sqrt(P1)  vs  d2 / sqrt(P2)  <=>  d1^2 * P2  vs  d2^2 * P1  (exact 256-bit!)
// Returns +1 if candidate 1 strictly higher cosine, -1 if lower, 0 if tie.
cb_cmp_angular_pos :: proc "contextless" (d1: i128, p1: u128, d2: i128, p2: u128) -> int {
	if d1 <= 0 && d2 <= 0 {
		if d1 > d2 { return 1 }
		if d1 < d2 { return -1 }
		return 0
	}
	if d1 > 0 && d2 <= 0 { return 1 }
	if d1 <= 0 && d2 > 0 { return -1 }
	s1 := u128(d1) * u128(d1)
	s2 := u128(d2) * u128(d2)
	h1, l1 := cb_mul_u128_wide(s1, p2)
	h2, l2 := cb_mul_u128_wide(s2, p1)
	return cb_cmp_u256(h1, l1, h2, l2)
}

// C04 · Exact competitive margin check (e.g. margin = 81/100 => cos_e >= 0.9 * cos_best):
//   m_den^2 * d_e^2 * P_best >= m_num^2 * d_best^2 * P_e
cb_in_competitive_margin :: proc "contextless" (d_e: i128, p_e: u128, d_best: i128, p_best: u128, m_num2, m_den2: u128) -> bool {
	if d_e <= 0 || d_best <= 0 || p_e == 0 || p_best == 0 { return false }
	se := u128(d_e) * u128(d_e)
	sb := u128(d_best) * u128(d_best)
	// Multiply with 256-bit safety (m_num2 <= 10000, m_den2 <= 10000)
	lh, ll := cb_mul_u128_wide(se * m_den2, p_best)
	rh, rl := cb_mul_u128_wide(sb * m_num2, p_e)
	return cb_cmp_u256(lh, ll, rh, rl) >= 0
}

// C05 · Certified strict Top-k interval predicate: min_{e in K} L_e > max_{j not in K} U_j
cb_topk_certified :: proc "contextless" (lo, hi: []i64, selected_k: []int) -> bool {
	n := len(lo)
	k := len(selected_k)
	if k == 0 || k > n || len(hi) != n { return false }
	min_l := lo[selected_k[0]]
	for idx in 1 ..< k {
		if lo[selected_k[idx]] < min_l { min_l = lo[selected_k[idx]] }
	}
	for j in 0 ..< n {
		in_k := false
		for idx in 0 ..< k {
			if selected_k[idx] == j { in_k = true; break }
		}
		if !in_k && hi[j] >= min_l { return false }
	}
	return true
}

// C06 · Exact integer mixing over admitted experts using shared residual-corrected Q30 reciprocal!
// Returns (mixed_out, null_sink_flag).
cb_mix_experts_q30 :: proc "contextless" (weights: []u64, vals: []i64) -> (out: i64, null_sink: bool) {
	if len(weights) == 0 || len(weights) != len(vals) { return 0, true }
	if len(weights) == 1 {
		if weights[0] == 0 { return 0, true }
		return vals[0], false
	}
	sum_w: u64 = 0
	num: i128 = 0
	for i in 0 ..< len(weights) {
		sum_w += weights[i]
		num += i128(weights[i]) * i128(vals[i])
	}
	if sum_w == 0 { return 0, true }
	// Use shared exact Q30 reciprocal when in qualified domain [65536, 131072]; exact div otherwise
	if sum_w >= 65536 && sum_w <= 131072 {
		rcp, _ := cb_inv_q30_exact(sum_w)
		prod := num * i128(rcp)
		half :: i128(1) << 29
		if prod >= 0 { return i64((prod + half) >> 30), false }
		return -i64((-prod + half) >> 30), false
	}
	half := i128(sum_w >> 1)
	if num >= 0 { return i64((num + half) / i128(sum_w)), false }
	return -i64((-num + half) / i128(sum_w)), false
}

// ---- Benchmark Suite: Reproduces Inherited C01-C07 Results on Exact Seeds ----

Cb_Router_Stats :: struct {
	hits:           u32,
	ood_fp:         u32,
	id_abstain:     u32,
	shortlist_miss: u32,
	assignments:    u32,
	max_load:       u32,
	dots_eval:      u32,
	wall_ns:        u64,
}

cb_run_router_stream :: proc(seed: u64, mode: Cb_Route_Mode, screen_kind: int) -> (st: Cb_Router_Stats) {
	// screen_kind: 0=SFWHT, 1=SimHash, 2=FNV, 3=ExactGlobal
	E :: 64; D :: 64; T_ID :: 512; T_ALL :: 640
	rng := cb_rng_seed(seed)
	p := make([]i32, E * D); defer delete(p)
	norms := make([]u128, E); defer delete(norms)
	signs: [D]i8
	sigs: [E]u64
	fnvs: [E]u64
	for i in 0 ..< E * D { p[i] = i32(cb_rng_range_i64(&rng, -64, 64)) }
	for j in 0 ..< D { signs[j] = 1 if (cb_rng_u64(&rng) & 1) == 0 else -1 }
	for e in 0 ..< E {
		row := p[e*D : (e+1)*D]
		norms[e] = cb_norm2_i32(row)
		sigs[e] = cb_sfwht_sign_u64(row, signs[:]) if screen_kind == 0 else cb_simhash_u64(row, signs[:])
		fnvs[e] = cb_fnv1a_i32(row)
	}

	xs := make([]i32, T_ALL * D); defer delete(xs)
	labels := make([]i32, T_ALL); defer delete(labels)
	for t in 0 ..< T_ALL {
		if t < T_ID {
			e := int(cb_rng_u64(&rng) % 8) if (cb_rng_u64(&rng) % 10) < 7 else int(cb_rng_u64(&rng) % E)
			labels[t] = i32(e)
			for j in 0 ..< D { xs[t*D + j] = p[e*D + j] + i32(cb_rng_range_i64(&rng, -12, 12)) }
		} else {
			labels[t] = -1
			amp: i64 = 4 if t < 576 else 128 // low-energy AND high-energy OOD!
			for j in 0 ..< D { xs[t*D + j] = i32(cb_rng_range_i64(&rng, -amp, amp)) }
		}
	}

	loads: [E]u32
	ids: [4]int
	dists: [E]int
	ds_buf: [E]i128
	elig: [E]int
	chosen: [2]int

	for t in 0 ..< T_ALL {
		x := xs[t*D : (t+1)*D]
		e_true := int(labels[t])
		xx := cb_norm2_i32(x)
		n_ids := 4
		if screen_kind == 3 {
			// Exact global dot screening (control!)
			n_ids = 4
			for j in 0 ..< E { ds_buf[j] = cb_dot_i32(x, p[j*D:(j+1)*D]); st.dots_eval += 1 }
			taken: [E]u8
			for k in 0 ..< 4 {
				bi := -1; bd: i128 = 0
				for j in 0 ..< E {
					if taken[j] != 0 { continue }
					if bi < 0 || cb_cmp_angular_pos(ds_buf[j], norms[j], bd, norms[bi]) > 0 {
						bi = j; bd = ds_buf[j]
					}
				}
				taken[bi] = 1; ids[k] = bi
			}
		} else if screen_kind == 2 {
			// FNV routing control
			hx := cb_fnv1a_i32(x)
			for j in 0 ..< E { dists[j] = cb_pop64(hx ~ fnvs[j]) }
			taken: [E]u8
			for k in 0 ..< 4 {
				bi := -1
				for j in 0 ..< E {
					if taken[j] == 0 && (bi < 0 || dists[j] < dists[bi]) { bi = j }
				}
				taken[bi] = 1; ids[k] = bi
			}
		} else {
			h := cb_sfwht_sign_u64(x, signs[:]) if screen_kind == 0 else cb_simhash_u64(x, signs[:])
			for j in 0 ..< E { dists[j] = cb_pop64(h ~ sigs[j]) }
			taken: [E]u8
			for k in 0 ..< 4 {
				bi := -1
				for j in 0 ..< E {
					if taken[j] == 0 && (bi < 0 || dists[j] < dists[bi]) { bi = j }
				}
				taken[bi] = 1; ids[k] = bi
			}
		}
		if screen_kind != 3 {
			for k in 0 ..< n_ids {
				j := ids[k]
				ds_buf[j] = cb_dot_i32(x, p[j*D:(j+1)*D])
				st.dots_eval += 1
			}
		}

		// Admission filter (cosine >= 1/2 => a=1, b=2)
		n_elig := 0
		for k in 0 ..< n_ids {
			j := ids[k]
			if mode == .RAW || cb_angular_admit(ds_buf[j], xx, norms[j], 1, 2) {
				elig[n_elig] = j
				n_elig += 1
			}
		}
		// Exact angular ranking among eligible candidates
		for i in 1 ..< n_elig {
			key := elig[i]
			jj := i - 1
			for jj >= 0 && cb_cmp_angular_pos(ds_buf[elig[jj]], norms[elig[jj]], ds_buf[key], norms[key]) < 0 {
				elig[jj + 1] = elig[jj]
				jj -= 1
			}
			elig[jj + 1] = key
		}

		n_ch := 0
		if mode == .PROTECTED && n_elig > 0 {
			best := elig[0]
			chosen[0] = best; n_ch = 1
			// Near margin: cos_j >= 0.9 * cos_best => 81 / 100
			pick := -1
			for ii in 1 ..< n_elig {
				cand := elig[ii]
				if cb_in_competitive_margin(ds_buf[cand], norms[cand], ds_buf[best], norms[best], 81, 100) {
					if pick < 0 || loads[cand] < loads[pick] || (loads[cand] == loads[pick] && cand < pick) {
						pick = cand
					}
				}
			}
			if pick >= 0 { chosen[1] = pick; n_ch = 2 }
		} else {
			n_ch = min(2, n_elig)
			for k in 0 ..< n_ch { chosen[k] = elig[k] }
		}

		in_hit := false
		in_ids := false
		for k in 0 ..< n_ids { if ids[k] == e_true { in_ids = true } }
		for k in 0 ..< n_ch {
			j := chosen[k]
			loads[j] += 1
			if j == e_true { in_hit = true }
		}
		st.assignments += u32(n_ch)
		if e_true >= 0 {
			if in_hit { st.hits += 1 }
			if n_ch == 0 { st.id_abstain += 1 }
			if !in_ids { st.shortlist_miss += 1 }
		} else if n_ch > 0 {
			st.ood_fp += 1
		}
	}
	for e in 0 ..< E {
		if loads[e] > st.max_load { st.max_load = loads[e] }
	}
	return st
}

// C07 · Authored Substitutable Expert Ecology (8 families x 2 banks, 1,024 skewed reqs)
cb_run_ecology_fixture :: proc() -> (unbal_max, bal_max, unbal_dead, bal_dead, fam_parity: u32) {
	FAM :: 8; BANKS :: 2; REQS :: 1024
	rng := cb_rng_seed(0xEC01_0001)
	loads_u: [FAM * BANKS]u32
	loads_b: [FAM * BANKS]u32
	for _ in 0 ..< REQS {
		// Skewed family demand (first family heavy)
		r := cb_rng_u64(&rng) % 100
		f := 0 if r < 46 else int(cb_rng_u64(&rng) % FAM)
		// Unbalanced: always pick bank 0
		eu := f * BANKS
		loads_u[eu] += 1
		// Balanced within substitutable family f ONLY!
		e0 := f * BANKS
		e1 := e0 + 1
		eb := e0 if loads_b[e0] <= loads_b[e1] else e1
		loads_b[eb] += 1
		if (eb / BANKS) == f { fam_parity += 1 }
	}
	for i in 0 ..< FAM * BANKS {
		if loads_u[i] > unbal_max { unbal_max = loads_u[i] }
		if loads_b[i] > bal_max   { bal_max   = loads_b[i] }
		if loads_u[i] == 0 { unbal_dead += 1 }
		if loads_b[i] == 0 { bal_dead   += 1 }
	}
	return
}
