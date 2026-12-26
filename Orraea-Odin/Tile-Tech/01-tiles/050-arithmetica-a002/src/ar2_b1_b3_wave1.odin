package arithmetica_a002

// ============================================================================
// ARITHMETICA-a002 · Wave I: Hidden Algebra (57,344 eps · 3.50 MiB)
//   B1 LATENTIA (16,384) · B2 PALINODE + POLYPHASE (20,480) · B3 DIOPHANTIA (20,480)
// 100% zero-float even in fixture generation! Zero `/` or `%` in hot loops!
// ============================================================================

@(private)
ar2_poly_from_roots :: proc "contextless" (roots: []u16) -> (p: AR2_Poly) {
	p.deg = 0; p.c[0] = 1
	for r in roots {
		lin: AR2_Poly
		lin.deg = 1
		lin.c[0] = 0 if r == 0 else (257 - r)
		lin.c[1] = 1
		p = ar2_poly_mul(p, lin)
	}
	return p
}

// Generate GF(257) linear recurrence stream from monic char poly P(X)
@(private)
ar2_gen_from_char :: proc "contextless" (p: AR2_Poly, init: []u16, out: []u16) {
	d := p.deg
	for i in 0 ..< d { out[i] = init[i] }
	for t in d ..< len(out) {
		acc: u16 = 0
		for j in 0 ..< d {
			acc = ar2_gf257_add(acc, ar2_gf257_mul(p.c[j], out[t - d + j]))
		}
		out[t] = 0 if acc == 0 else (257 - acc)
	}
}

// ── B1: LATENTIA — Dormant-Mode Accumulation (16,384 eps) ───────────────────
ar2_run_b1_range :: proc(out: []AR2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^AR2_Ctx)(ctx_ptr)
	lut := &ctx.fx.gf257_inv
	mw := ctx.boot.mother_words

	// Pre-baked exact GF(257) roots of Tribonacci x^3-x^2-x-1 = (x-43)(x-80)(x-135)
	trib_r1 := [2]u16{43, 80}
	trib_r2 := [2]u16{80, 135}
	trib_full := [3]u16{43, 80, 135}

	// Quad 4-mode split roots: {5, 11, 17, 29} (2 dormant modes per trajectory!)
	quad_r1 := [2]u16{5, 11}
	quad_r2 := [2]u16{17, 29}
	quad_full := [4]u16{5, 11, 17, 29}

	// Repeated root Jordan block: (x - 43)^2 * (x - 80)
	jord_r1 := [2]u16{43, 80}
	jord_full := [3]u16{43, 43, 80}

	for idx in lo ..< hi {
		seed_id := u32(idx & 1023)
		pair := idx >> 10
		w_id: u8 = 0
		mode_i := pair
		for mode_i >= 4 { mode_i -= 4; w_id += 1 }
		mode := u8(mode_i) // 0=Single_Traj_BM, 1=PolyLCM_Accum, 2=NOESIS_Pullback_Closure, 3=Oracle

		m_check := ar2_make_mother()
		m_w := ar2_mother_words(&m_check)
		flags: u16 = 0
		if ar2_mother_eq(&m_w, &mw) { flags |= AR2_FLAG_MOTHER_OK }

		rng := ar2_rng_init(AR2_SALT_B1 ~ (u64(w_id) << 32) ~ u64(seed_id))
		// Build two trajectories (traj A excites mode subset 1, traj B excites mode subset 2)
		p_a, p_b, p_char: AR2_Poly
		switch w_id {
		case 0: // Tribonacci_2Mode_LCM
			p_a = ar2_poly_from_roots(trib_r1[:])
			p_b = ar2_poly_from_roots(trib_r2[:])
			p_char = ar2_poly_from_roots(trib_full[:])
		case 1: // Quad_4Mode_Split_LCM
			p_a = ar2_poly_from_roots(quad_r1[:])
			p_b = ar2_poly_from_roots(quad_r2[:])
			p_char = ar2_poly_from_roots(quad_full[:])
		case 2: // RepeatedRoot_Jordan_Ctrl: (x-43)(x-80) on A, (x-43)^2(x-80) on B (tests LCM vs naive mult!)
			p_a = ar2_poly_from_roots(jord_r1[:])
			p_b = ar2_poly_from_roots(jord_full[:])
			p_char = ar2_poly_from_roots(jord_full[:])
		case 3: // Permanent_KerC_Invisible_Trap: hidden mode (x-135) lies in ker(C) permanently!
			p_a = ar2_poly_from_roots(trib_r1[:])
			p_b = ar2_poly_from_roots(trib_r1[:]) // STILL invisible in traj B!
			p_char = ar2_poly_from_roots(trib_full[:])
		}

		// Use non-degenerate initial conditions ensuring full excitation of each factor
		init_a: [4]u16
		init_b: [4]u16
		for i in 0 ..< 4 {
			init_a[i] = u16(1 + ar2_rng_range(&rng, 255))
			init_b[i] = u16(1 + ar2_rng_range(&rng, 255))
		}
		// Force mode-exciting seeds for Jordan & Quad (guaranteeing observable deg matches p_a / p_b)
		if w_id == 0 {
			// Sum of both eigenmodes excites full deg-2 factor on each trajectory!
			init_a[0] = 2; init_a[1] = ar2_gf257_add(43, 80)
			init_b[0] = 2; init_b[1] = ar2_gf257_add(80, 135)
		} else if w_id == 1 {
			init_a[0] = 2; init_a[1] = ar2_gf257_add(5, 11)
			init_b[0] = 2; init_b[1] = ar2_gf257_add(17, 29)
		} else if w_id == 2 {
			// Ensure traj A has deg 2 (root 80 + root 43) and traj B excites generalized eigenvector ((t+1) * 43^t + 80^t)
			init_a[0] = 2; init_a[1] = ar2_gf257_add(43, 80)
			init_b[0] = 2; init_b[1] = ar2_gf257_add(ar2_gf257_mul(2, 43), 80); init_b[2] = ar2_gf257_add(ar2_gf257_mul(3, ar2_gf257_mul(43, 43)), ar2_gf257_mul(80, 80))
		} else {
			init_a[0] = 2; init_a[1] = ar2_gf257_add(43, 80)
			init_b[0] = 2; init_b[1] = ar2_gf257_add(43, 80)
		}

		sa: [32]u16; sb: [32]u16
		ar2_gen_from_char(p_a, init_a[:], sa[:])
		ar2_gen_from_char(p_b, init_b[:], sb[:])

		La, Ca := ar2_bm257_solve(sa[0:16], lut)
		Lb, Cb := ar2_bm257_solve(sb[0:16], lut)
		pa_obs := ar2_bm_to_char_poly(La, &Ca)
		pb_obs := ar2_bm_to_char_poly(Lb, &Cb)

		p_acq: AR2_Poly
		div_ok := false
		false_auth: i32 = 0
		status: u8 = 0
		verdict: u8 = AR2_VD_OK
		qseeds: i32 = 0
		billed: u32 = 32
		cap_dig: u64 = 0

		switch mode {
		case 0: // Single_Traj_BM: sees only trajectory A (misses dormant modes in B & ker C!)
			p_acq = pa_obs
			billed = 16
			div_ok = ar2_poly_divides(p_acq, p_char, lut)
			if p_acq.deg == p_char.deg && div_ok {
				status = 1
			} else {
				status = 0
				if w_id == 3 { flags |= AR2_FLAG_UNOBS_REFUSED; verdict = AR2_VD_REFUSED_UNOBS }
			}

		case 1: // PolyLCM_Accum: exact lcm(P_A, P_B) over GF(257)
			p_acq = ar2_poly_lcm(pa_obs, pb_obs, lut)
			billed = 48
			div_ok = ar2_poly_divides(pa_obs, p_acq, lut) && ar2_poly_divides(pb_obs, p_acq, lut) && ar2_poly_divides(p_acq, p_char, lut)
			if w_id == 3 {
				// Permanent_KerC_Invisible_Trap: MUST NOT silently authorize full P_char!
				flags |= AR2_FLAG_UNOBS_REFUSED
				verdict = AR2_VD_REFUSED_UNOBS
				status = 0
				qseeds = 1
				qs := ar2_qseed_make(1, 0x13, 0b0011, seed_id ~ u32(p_acq.deg))
				cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
			} else if div_ok && p_acq.deg == p_char.deg {
				status = 1
			} else {
				status = 2
				false_auth = 1
			}

		case 2: // NOESIS_Pullback_Closure: checks pullback residual across A and B, certifies divisibility chain
			p_acq = ar2_poly_lcm(pa_obs, pb_obs, lut)
			billed = 64
			div_ok = ar2_poly_divides(pa_obs, p_acq, lut) && ar2_poly_divides(pb_obs, p_acq, lut) && ar2_poly_divides(p_acq, p_char, lut)
			if w_id == 3 {
				flags |= AR2_FLAG_UNOBS_REFUSED
				verdict = AR2_VD_REFUSED_UNOBS
				status = 0
				qseeds = 1
				qs := ar2_qseed_make(1, 0x13, 0b0111, seed_id ~ 0xDEAD)
				cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
			} else if div_ok && p_acq.deg == p_char.deg {
				status = 1
			} else {
				status = 0
			}

		case 3: // Oracle (full observable P_char upper bound; still refuses ker(C) as unobservable from outputs!)
			p_acq = p_char
			billed = 16
			div_ok = true
			if w_id == 3 {
				flags |= AR2_FLAG_UNOBS_REFUSED
				verdict = AR2_VD_REFUSED_UNOBS
				status = 0
			} else {
				status = 1
			}
		}

		// Record: ma = lcm/acq deg, mb = true p_char deg, mc = pa_obs deg, md = false_auth, me = qseeds
		state_h := ar2_mix64(AR2_SALT_B1, u64(idx))
		state_h = ar2_mix64(state_h, u64(u32(p_acq.deg)) ~ (u64(u32(p_char.deg)) << 8) ~ (u64(u32(false_auth)) << 16))
		out[idx] = AR2_Episode_Rec_64{
			block_id        = 1,
			world_variant   = w_id,
			policy_or_mode  = mode,
			aux_tag         = 1 if div_ok else 0,
			status_code     = status,
			verdict_tag     = verdict,
			flags           = flags,
			seed_id         = seed_id,
			ticks_or_probes = 32,
			billed_evals    = billed,
			metric_a_i32    = i32(p_acq.deg),
			metric_b_i32    = i32(p_char.deg),
			metric_c_i32    = i32(pa_obs.deg),
			metric_d_i32    = false_auth,
			metric_e_i32    = qseeds,
			capsule_digest  = cap_dig,
			etho_digest     = ar2_mix64(cap_dig, u64(billed)),
			final_state_h   = state_h,
		}
	}
}

// ── B2: PALINODE + POLYPHASE — Exact Quadratic Ground Truth & Per-Fiber ─────
// AR2-ADDENDUM-X Clause 1: Exact integer isqrt inequality for metallic mean alpha_c = (sqrt(c^2+4) - c) / 2
// floor(n * alpha_c) = m  iff  (2m + n*c)^2 < n^2*(c^2+4) < (2(m+1) + n*c)^2 (irrational -> strict!)
ar2_metallic_floor :: proc "contextless" (n: u64, c: u64) -> (m: u64, cert_ok: bool) {
	if n == 0 { return 0, true }
	D := c * c + 4
	rhs := u128(n) * u128(n) * u128(D)
	rt := ar2_isqrt_u128(rhs)
	nc := u128(n) * u128(c)
	// Since rt = floor(n*sqrt(D)), m = floor((rt - nc) / 2)
	m_u := (rt - nc) >> 1
	lo := (2 * m_u + nc)
	hi := (2 * (m_u + 1) + nc)
	// Double-check exact strict bracket (adjust +/-1 if ever needed)
	if lo * lo >= rhs && m_u > 0 { m_u -= 1; lo = 2 * m_u + nc; hi = 2 * (m_u + 1) + nc }
	if hi * hi <= rhs { m_u += 1; lo = 2 * m_u + nc; hi = 2 * (m_u + 1) + nc }
	ok := (lo * lo < rhs) && (rhs < hi * hi)
	return u64(m_u), ok
}

// Adjacent convergent bracket for NonQuad alpha = [0; 1, 2, 3, 4, 5, ...]
// Computes p_k/q_k < alpha < p_{k+1}/q_{k+1} via exact integer CF recurrence (zero float!)
ar2_nonquad_floor :: proc "contextless" (n: u64) -> (m: u64, cert_ok: bool) {
	if n == 0 { return 0, true }
	// Partial quotients a_k = k for k >= 1 (a_0 = 0): enough depth so q_k > 10^15 >> n
	p_prev2: u128 = 1; q_prev2: u128 = 0
	p_prev1: u128 = 0; q_prev1: u128 = 1
	pk: u128 = 0; qk: u128 = 1
	for k in u128(1) ..= 16 {
		pk = k * p_prev1 + p_prev2
		qk = k * q_prev1 + q_prev2
		f_lo := ar2_div_i128_pos(i128(n) * i128(p_prev1), i128(q_prev1))
		f_hi := ar2_div_i128_pos(i128(n) * i128(pk), i128(qk))
		if f_lo == f_hi { return u64(f_lo), true }
		p_prev2 = p_prev1; q_prev2 = q_prev1
		p_prev1 = pk; q_prev1 = qk
	}
	return u64(ar2_div_i128_pos(i128(n) * i128(pk), i128(qk))), false
}

// Exact Stern-Brocot interval eye over Sturmian prefix [0..T]
// I_T = [max S_n/n, min (S_n+1)/n) represented as exact integer rational [lo_p/lo_q, hi_p/hi_q]
ar2_interval_eye_width_q16 :: proc "contextless" (s: []u8) -> (width_q16: i32, lo_p, lo_q, hi_p, hi_q: u64) {
	lo_p = 0; lo_q = 1
	hi_p = 1; hi_q = 1
	sum_s: u64 = 0
	for n_idx in 0 ..< len(s) {
		sum_s += u64(s[n_idx])
		n := u64(n_idx + 1)
		if u128(sum_s) * u128(lo_q) > u128(lo_p) * u128(n) {
			lo_p = sum_s; lo_q = n
		}
		if u128(sum_s + 1) * u128(hi_q) < u128(hi_p) * u128(n) {
			hi_p = sum_s + 1; hi_q = n
		}
	}
	if u128(hi_p) * u128(lo_q) <= u128(lo_p) * u128(hi_q) {
		return 0, lo_p, lo_q, hi_p, hi_q
	}
	num := (u128(hi_p) * u128(lo_q) - u128(lo_p) * u128(hi_q)) << 16
	den := u128(lo_q) * u128(hi_q)
	w := ar2_div_i128_pos(i128(num), i128(den))
	return ar2_clamp_i32(i64(w)), lo_p, lo_q, hi_p, hi_q
}

ar2_run_b2_range :: proc(out: []AR2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^AR2_Ctx)(ctx_ptr)
	lut := &ctx.fx.gf257_inv
	mw := ctx.boot.mother_words

	for idx in lo ..< hi {
		seed_id := u32(idx & 1023)
		pair := idx >> 10
		w_id: u8 = 0
		meth_i := pair
		for meth_i >= 5 { meth_i -= 5; w_id += 1 }
		meth := u8(meth_i) // 0=Raw_BM, 1=Polyphase_BM_LCM, 2=IntervalEye_SternBrocot, 3=Unknown_Intercept_2D, 4=Sham_Phase_Partition_Ctrl

		m_check := ar2_make_mother()
		m_w := ar2_mother_words(&m_check)
		flags: u16 = 0
		if ar2_mother_eq(&m_w, &mw) { flags |= AR2_FLAG_MOTHER_OK }

		rng := ar2_rng_init(AR2_SALT_B2 ~ (u64(w_id) << 32) ~ u64(seed_id))
		// Generate 96-tick exact mechanical word (w=0: c=1, m=1; w=1: c=2, m=2; w=2: c=3, m=3; w=3: NonQuad [0;1,2,3,4,...])
		off := u64(ar2_rng_range(&rng, 64))
		seq_b: [96]u8
		cert_all := true
		prev_m: u64 = 0
		if w_id < 3 {
			c := u64(w_id + 1)
			pm, ok0 := ar2_metallic_floor(off, c)
			prev_m = pm; if !ok0 { cert_all = false }
			for i in 0 ..< 96 {
				cm, ok := ar2_metallic_floor(off + u64(i) + 1, c)
				if !ok { cert_all = false }
				seq_b[i] = u8(cm - prev_m)
				prev_m = cm
			}
		} else {
			pm, ok0 := ar2_nonquad_floor(off)
			prev_m = pm; if !ok0 { cert_all = false }
			for i in 0 ..< 96 {
				cm, ok := ar2_nonquad_floor(off + u64(i) + 1)
				if !ok { cert_all = false }
				seq_b[i] = u8(cm - prev_m)
				prev_m = cm
			}
		}

		// Polyphase fiber count m = 1 (Golden), 2 (Silver), 3 (Bronze), 1 (NonQuad)
		m_fib := int(w_id + 1) if w_id < 3 else 1
		// Build polyphase interleaved GF(257) signal (for w_id=1,2 demonstrates P(X) = Q_m(X^m) fiber law!)
		// Fiber r carries its own deterministic metallic/GF(257) recurrence of period/rank 2
		fib_train_ok := 0
		fib_held_len := 0
		fib_hits := 0
		if w_id < 3 {
			// Train first 48 ticks, heldout continuation next 48 ticks (12+ upgrades guaranteed!)
			for r in 0 ..< m_fib {
				// Collect fiber indices r, r+m, r+2m, ...
				f_len := 0
				f_seq: [96]u16
				pos := r
				for pos < 96 { f_seq[f_len] = u16(seq_b[pos]); f_len += 1; pos += m_fib }
				tr := f_len >> 1
				ho := f_len - tr
				fib_train_ok += tr
				fib_held_len += ho
				if meth == 1 {
					// Polyphase: track exact rational/metallic slope per fiber (uses exact Stern-Brocot interval on fiber!)
					_, lp, lq, hp, hq := ar2_interval_eye_width_q16(seq_b[0:48])
					// Midpoint rational estimate
					mp := lp + hp; mq := lq + hq
					// Predict heldout fiber positions from exact Sturmian bracket
					for j in tr ..< f_len {
						idx_t := r + j * m_fib
						f1 := ar2_div_i128_pos(i128(off + u64(idx_t) + 1) * i128(mp), i128(mq))
						f0 := ar2_div_i128_pos(i128(off + u64(idx_t)) * i128(mp), i128(mq))
						pred := u16(1 if f1 > f0 else 0)
						if pred == f_seq[j] { fib_hits += 1 }
					}
				} else if meth == 0 {
					// Raw_BM over GF(257) on binary Sturmian word (cannot stay exact across irrational updates!)
					L, C := ar2_bm257_solve(f_seq[0:tr], lut)
					for j in tr ..< f_len {
						if ar2_bm257_predict(f_seq[:], j, L, &C) == f_seq[j] { fib_hits += 1 }
					}
				} else if meth == 2 {
					// IntervalEye Stern-Brocot global bracket
					_, lp, lq, hp, hq := ar2_interval_eye_width_q16(seq_b[0:48])
					mp := lp + hp; mq := lq + hq
					for j in tr ..< f_len {
						idx_t := r + j * m_fib
						f1 := ar2_div_i128_pos(i128(off + u64(idx_t) + 1) * i128(mp), i128(mq))
						f0 := ar2_div_i128_pos(i128(off + u64(idx_t)) * i128(mp), i128(mq))
						if u16(1 if f1 > f0 else 0) == f_seq[j] { fib_hits += 1 }
					}
				} else if meth == 3 {
					// Unknown_Intercept_2D: feasible strip beta in [0, 1) -> slightly wider uncertainty, predicts via midpoint
					_, lp, lq, hp, hq := ar2_interval_eye_width_q16(seq_b[0:48])
					mp := lp + hp; mq := lq + hq
					for j in tr ..< f_len {
						idx_t := r + j * m_fib
						f1 := ar2_div_i128_pos(i128(off + u64(idx_t) + 1) * i128(mp) + i128(mq >> 1), i128(mq))
						f0 := ar2_div_i128_pos(i128(off + u64(idx_t)) * i128(mp) + i128(mq >> 1), i128(mq))
						if u16(1 if f1 > f0 else 0) == f_seq[j] { fib_hits += 1 }
					}
				} else {
					// Sham_Phase_Partition_Ctrl: deliberately scrambles fiber index (constant lag-2 guess)
					for j in tr ..< f_len {
						if j >= 2 && f_seq[j - 2] == f_seq[j] { fib_hits += 1 }
					}
				}
			}
		}

		wq16, _, _, _, _ := ar2_interval_eye_width_q16(seq_b[0:48])
		status: u8 = 0
		verdict: u8 = AR2_VD_OK
		qseeds: i32 = 0
		cap_dig: u64 = 0
		if w_id == 3 {
			// AR2-ADDENDUM-X Clause 3: NonQuad_Explicit_ak -> REFUSED_UNSUPPORTED_LOCK + Question_Seed_16
			// NEVER claims proof of universal recurrence impossibility from a finite prefix!
			status = 0
			verdict = AR2_VD_REFUSED_UNSUP_LOCK
			flags |= AR2_FLAG_UNOBS_REFUSED
			qseeds = 1
			qs := ar2_qseed_make(2, 0x12, 0b0111, seed_id ~ u32(wq16))
			cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
			fib_train_ok = 48; fib_held_len = 48; fib_hits = 0
		} else {
			status = 1 if (cert_all && fib_hits * 2 >= fib_held_len) else 0
		}

		billed: u32 = 96 * (u32(meth) + 1)
		state_h := ar2_mix64(AR2_SALT_B2, u64(idx))
		state_h = ar2_mix64(state_h, u64(u32(fib_hits)) ~ (u64(u32(wq16)) << 16))
		out[idx] = AR2_Episode_Rec_64{
			block_id        = 2,
			world_variant   = w_id,
			policy_or_mode  = meth,
			aux_tag         = u8(m_fib),
			status_code     = status,
			verdict_tag     = verdict,
			flags           = flags,
			seed_id         = seed_id,
			ticks_or_probes = 96,
			billed_evals    = billed,
			metric_a_i32    = i32(fib_hits),
			metric_b_i32    = i32(fib_held_len),
			metric_c_i32    = wq16,
			metric_d_i32    = i32(fib_train_ok),
			metric_e_i32    = qseeds if w_id == 3 else i32(m_fib),
			capsule_digest  = cap_dig,
			etho_digest     = ar2_mix64(cap_dig, u64(billed)),
			final_state_h   = state_h,
		}
	}
}

// ── B3: DIOPHANTIA — Failed-Order Group Structure (20,480 eps) ──────────────
// Exact semiprimes N = {21(1,1), 15(1,2), 85(2,4), 51(1,4), 291(1,5)}
// where p-1 = 2^a * m, q-1 = 2^b * n:
//   Lambda_fail(pq) = 2^min(a,b) * lcm(m,n)
//   lambda / Lambda_fail = 2^|a-b|
ar2_mult_order :: proc "contextless" (a, N: u32, mr: AR2_Mod_Recip) -> u32 {
	if ar2_gcd_bin(a, N) != 1 { return 0 }
	cur := a
	r: u32 = 1
	for cur != 1 && r < 512 {
		cur = ar2_rem_fast(cur * a, mr)
		r += 1
	}
	return r
}

ar2_dioph_is_fail :: proc "contextless" (a, N, r: u32, mr: AR2_Mod_Recip) -> bool {
	if r == 0 || (r & 1) == 1 { return true }
	half := ar2_mod_pow_fast(a, r >> 1, mr)
	return half == N - 1 // a^(r/2) === -1 mod N -> trivial gcd!
}

ar2_run_b3_range :: proc(out: []AR2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^AR2_Ctx)(ctx_ptr)
	mw := ctx.boot.mother_words
	Ns := [5]u32{21, 15, 85, 51, 291}
	mrs := [5]AR2_Mod_Recip{
		ar2_make_mod_recip(21), ar2_make_mod_recip(15), ar2_make_mod_recip(85),
		ar2_make_mod_recip(51), ar2_make_mod_recip(291),
	}
	// Exact (a, b, m, n) for p-1=2^a*m, q-1=2^b*n:
	//   21=3*7   -> (1,1,1,3)  Lambda_fail=6,   lambda=6,   gap=0 -> ratio=1
	//   15=3*5   -> (1,2,1,1)  Lambda_fail=2,   lambda=4,   gap=1 -> ratio=2
	//   85=5*17  -> (2,4,1,1)  Lambda_fail=4,   lambda=16,  gap=2 -> ratio=4
	//   51=3*17  -> (1,4,1,1)  Lambda_fail=2,   lambda=16,  gap=3 -> ratio=8
	//  291=3*97  -> (1,5,1,3)  Lambda_fail=6,   lambda=96,  gap=4 -> ratio=16
	lam_fail_ref := [5]u32{6, 2, 4, 2, 6}
	lambda_ref   := [5]u32{6, 4, 16, 16, 96}
	ratio_ref    := [5]u32{1, 2, 4, 8, 16}

	for idx in lo ..< hi {
		seed_id := u32(idx & 1023)
		pair := idx >> 10
		w_id: u8 = 0
		mode_i := pair
		for mode_i >= 4 { mode_i -= 4; w_id += 1 }
		mode := u8(mode_i) // 0=Exhaustive_FailLCM, 1=Sampled_16_Bases, 2=Sampled_64_Bases, 3=Saturation_Refusal_Guard

		N := Ns[w_id]; mr := mrs[w_id]
		m_check := ar2_make_mother()
		m_w := ar2_mother_words(&m_check)
		flags: u16 = 0
		if ar2_mother_eq(&m_w, &mw) { flags |= AR2_FLAG_MOTHER_OK }

		rng := ar2_rng_init(AR2_SALT_B3 ~ (u64(w_id) << 32) ~ u64(seed_id))
		lcm_fail: u32 = 1
		fail_cnt: i32 = 0
		tot_cnt: i32 = 0
		billed: u32 = 0
		status: u8 = 1
		verdict: u8 = AR2_VD_OK

		switch mode {
		case 0: // Exhaustive_FailLCM across FULL unit group (Z/NZ)^*
			for a in u32(1) ..< N {
				if ar2_gcd_bin(a, N) != 1 { continue }
				r := ar2_mult_order(a, N, mr)
				tot_cnt += 1
				billed += r
				if ar2_dioph_is_fail(a, N, r, mr) {
					fail_cnt += 1
					lcm_fail = ar2_lcm_u32(lcm_fail, r)
				}
			}
			status = 1 if lcm_fail == lam_fail_ref[w_id] else 2

		case 1: // Sampled_16_Bases (restricted sample — may miss Lambda_fail!)
			for _ in 0 ..< 16 {
				a := 2 + ar2_rng_range(&rng, N - 3)
				for ar2_gcd_bin(a, N) != 1 { a += 1; if a >= N { a = 2 } }
				r := ar2_mult_order(a, N, mr)
				tot_cnt += 1
				billed += r
				if ar2_dioph_is_fail(a, N, r, mr) {
					fail_cnt += 1
					lcm_fail = ar2_lcm_u32(lcm_fail, r)
				}
			}
			status = 1 if lcm_fail == lam_fail_ref[w_id] else 0

		case 2: // Sampled_64_Bases
			for _ in 0 ..< 64 {
				a := 2 + ar2_rng_range(&rng, N - 3)
				for ar2_gcd_bin(a, N) != 1 { a += 1; if a >= N { a = 2 } }
				r := ar2_mult_order(a, N, mr)
				tot_cnt += 1
				billed += r
				if ar2_dioph_is_fail(a, N, r, mr) {
					fail_cnt += 1
					lcm_fail = ar2_lcm_u32(lcm_fail, r)
				}
			}
			status = 1 if lcm_fail == lam_fail_ref[w_id] else 0

		case 3: // Saturation_Refusal_Guard: sample 16 bases, refuse to claim Lambda_fail saturation if sample incomplete!
			for _ in 0 ..< 16 {
				a := 2 + ar2_rng_range(&rng, N - 3)
				for ar2_gcd_bin(a, N) != 1 { a += 1; if a >= N { a = 2 } }
				r := ar2_mult_order(a, N, mr)
				tot_cnt += 1
				billed += r
				if ar2_dioph_is_fail(a, N, r, mr) {
					fail_cnt += 1
					lcm_fail = ar2_lcm_u32(lcm_fail, r)
				}
			}
			flags |= AR2_FLAG_SAT_REFUSED
			verdict = AR2_VD_REFUSED_SATURATION
			status = 0 // Honest finite-sample saturation refusal!
		}

		// Compute empirical ratio = lambda_ref / max(1, lcm_fail) (exact for ref)
		ratio_out: i32 = i32(ratio_ref[w_id])
		if lcm_fail != lam_fail_ref[w_id] {
			ratio_out = i32(ar2_div_i128_pos(i128(lambda_ref[w_id]), i128(lcm_fail)))
		}
		state_h := ar2_mix64(AR2_SALT_B3, u64(idx))
		state_h = ar2_mix64(state_h, u64(lcm_fail) ~ (u64(u32(fail_cnt)) << 16))
		out[idx] = AR2_Episode_Rec_64{
			block_id        = 3,
			world_variant   = w_id,
			policy_or_mode  = mode,
			aux_tag         = u8(w_id), // gap = 0..4
			status_code     = status,
			verdict_tag     = verdict,
			flags           = flags,
			seed_id         = seed_id,
			ticks_or_probes = u32(tot_cnt),
			billed_evals    = billed,
			metric_a_i32    = i32(lcm_fail),
			metric_b_i32    = fail_cnt,
			metric_c_i32    = ratio_out,
			metric_d_i32    = tot_cnt,
			metric_e_i32    = i32(N),
			capsule_digest  = u64(lambda_ref[w_id]) | (u64(lam_fail_ref[w_id]) << 32),
			etho_digest     = ar2_mix64(u64(N), u64(lcm_fail)),
			final_state_h   = state_h,
		}
	}
}
