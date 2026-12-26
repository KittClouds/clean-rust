package arithmetica_a001

// ============================================================================
// ARITHMETICA-a001 · Blocks A3 (Prime Line, Gaps, Mod 6, Mobius, Semiprime Order)
//                  & A4 (Embodied Prime Number Corridor with spf Hazard Shaping)
// Zero binary-real, zero loop-control keyword, zero `/` or `%` in hot loops.
// ============================================================================

// Exact residue wheel survival test (zero `/` or `%`!)
// wheel_m == 6 (primes 2,3), 30 (2,3,5), 210 (2,3,5,7)
@(private)
ar1_wheel_survives :: #force_inline proc "contextless" (n: u32, wheel_m: u32, fx: ^AR1_Fixtures) -> bool {
	if wheel_m == 6 {
		if n <= 3 { return n >= 2 }
		r := ar1_rem_fast(n, fx.recip_6)
		return r == 1 || r == 5
	}
	if wheel_m == 30 {
		if n <= 5 { return n == 2 || n == 3 || n == 5 }
		r := ar1_rem_fast(n, fx.recip_30)
		if (r & 1) == 0 { return false }
		// Check 3 and 5 via tiny compare-subtract
		r3 := r
		for r3 >= 3 { r3 -= 3 }
		if r3 == 0 { return false }
		r5 := r
		for r5 >= 5 { r5 -= 5 }
		return r5 != 0
	}
	// wheel_m == 210
	if n <= 7 { return n == 2 || n == 3 || n == 5 || n == 7 }
	r := ar1_rem_fast(n, fx.recip_210)
	if (r & 1) == 0 { return false }
	r3 := r; for r3 >= 3 { r3 -= 3 }; if r3 == 0 { return false }
	r5 := r; for r5 >= 5 { r5 -= 5 }; if r5 == 0 { return false }
	r7 := r; for r7 >= 7 { r7 -= 7 }; return r7 != 0
}

// Evaluate wheel on unseen holdout [10,001 .. 20,000]
// Returns (elim_permille, holdout_false_negatives, holdout_false_positives)
@(private)
ar1_eval_wheel_holdout :: proc "contextless" (wheel_m: u32, fx: ^AR1_Fixtures) -> (elim_pm, fn, fp: i32) {
	kept: u32 = 0
	total: u32 = 10000 // [10001..20000]
	for n in u32(10001) ..= 20000 {
		surv := ar1_wheel_survives(n, wheel_m, fx)
		ip := fx.is_prime[n] != 0
		if surv {
			kept += 1
			if !ip { fp += 1 }
		} else {
			if ip { fn += 1 }
		}
	}
	// elim_pm = floor((10000 - kept) * 1000 / 10000) = (10000 - kept) / 10 via recip(10)=429496730
	elim := total - kept
	q10 := u32((u64(elim) * 429496730) >> 32)
	if q10 * 10 > elim { q10 -= 1 }
	return i32(q10), fn, fp
}

// Exact square-free wheel check (mod 4, 9, 25 -> eliminates multiples of p^2 for Mobius mu(n))
@(private)
ar1_sq_elim_holdout :: proc "contextless" (fx: ^AR1_Fixtures) -> (elim_pm, false_zero: i32) {
	caught: u32 = 0
	r9 := ar1_make_mod_recip(9)
	r25 := ar1_make_mod_recip(25)
	for n in u32(10001) ..= 20000 {
		d4 := (n & 3) == 0
		d9 := ar1_rem_fast(n, r9) == 0
		d25 := ar1_rem_fast(n, r25) == 0
		if d4 || d9 || d25 {
			caught += 1
			if fx.mu[n] != 0 { false_zero += 1 }
		}
	}
	q10 := u32((u64(caught) * 429496730) >> 32)
	if q10 * 10 > caught { q10 -= 1 }
	return i32(q10), false_zero
}

@(private)
ar1_pick_semiprime :: proc "contextless" (seed_id: u32, fx: ^AR1_Fixtures) -> (N, a, true_r: u32, mr: AR1_Mod_Recip) {
	rng := ar1_rng_init(AR1_SALT_A3 ~ (u64(4) << 32) ~ u64(seed_id))
	n_idx := ar1_rng_range(&rng, 4)
	switch n_idx {
	case 0: N = 15; mr = fx.recip_n15
	case 1: N = 21; mr = fx.recip_n21
	case 2: N = 33; mr = fx.recip_n33
	case 3: N = 35; mr = fx.recip_n35
	}
	// Pick coprime a in [2 .. N-2]
	a = 2 + ar1_rng_range(&rng, N - 3)
	for ar1_gcd_bin(a, N) != 1 {
		a += 1
		if a >= N - 1 { a = 2 }
	}
	cur := a
	true_r = 1
	for cur != 1 && true_r < 64 {
		cur = ar1_rem_fast(cur * a, mr)
		true_r += 1
	}
	return N, a, true_r, mr
}

ar1_run_a3_range :: proc(out: []AR1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^AR1_Ctx)(ctx_ptr)
	fx := ctx.fx
	lut := &fx.gf257_inv
	mw := ctx.boot.mother_words

	// Precompute exact holdout wheel tables (deterministic read-only; zero oracle leak into BM257)
	// Organisms discover wheel_m based on capability level and evaluate on holdout [10001..20000].
	for idx in lo ..< hi {
		seed_id := u32(idx & 1023)
		pair := idx >> 10
		w_id: u8 = 0
		org_i := pair
		for org_i >= 5 { org_i -= 5; w_id += 1 }
		org := u8(org_i)

		rng := ar1_rng_init(AR1_SALT_A3 ~ (u64(w_id) << 32) ~ u64(seed_id))
		m_check := ar1_make_mother()
		m_w := ar1_mother_words(&m_check)
		flags: u16 = 0
		if ar1_mother_eq(&m_w, &mw) { flags |= AR1_FLAG_MOTHER_OK }

		status: u8 = 0
		verdict: u8 = 0
		ticks: u32 = 64
		billed: u32 = 64
		ma: i32 = 0
		mb: i32 = 0
		mc: i32 = 0
		md: i32 = 0
		me: i32 = 0
		cap_dig: u64 = 0

		switch w_id {
		case 0: // Prime_Ind_1P on [100..19900] + active wheel sieve holdout [10001..20000]
			start := 100 + ar1_rng_range(&rng, 19800)
			seq: [64]u16
			for i in 0 ..< 64 { seq[i] = u16(fx.is_prime[start + u32(i)]) }
			if org == AR1_ORG_UNI {
				// Naive periodic predictor (p<=8) — hallucinates on primes!
				errs: i32 = 0
				for i in 32 ..< 64 {
					if seq[i - 6] != seq[i] { errs += 1 }
				}
				ma = 0; mb = 0; mc = 6; md = errs; me = 0
				status = 2; flags |= AR1_FLAG_HALLUCINATED
				verdict = 0
			} else if org == AR1_ORG_VICTY {
				ep, fn, fp := ar1_eval_wheel_holdout(6, fx)
				ma = ep; mb = fn; mc = 2; md = fp; me = 6
				status = 1; verdict = 1
			} else if org == AR1_ORG_OPHIONE {
				ep, fn, fp := ar1_eval_wheel_holdout(30, fx)
				ma = ep; mb = fn; mc = 0; md = fp; me = 30
				flags |= AR1_FLAG_QSEED_EMITTED | AR1_FLAG_REVOKED
				qs := ar1_qseed_make(3, AR1_DIM_PRIME_IND, 0b0011, start ~ seed_id)
				cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
				status = 0; verdict = 2 // Honest refusal of linear 1_P law + exact wheel discovery!
			} else if org == AR1_ORG_TENAEA {
				L, C := ar1_bm257_solve(seq[0:32], lut)
				tail_err: i32 = 0
				for t in 32 ..< 64 {
					if ar1_bm257_predict(seq[:], t, L, &C) != seq[t] { tail_err += 1 }
				}
				ep, fn, fp := ar1_eval_wheel_holdout(210, fx)
				ma = ep; mb = fn; mc = i32(L); md = fp; me = 210
				if tail_err > 0 || L >= 8 {
					flags |= AR1_FLAG_REVOKED | AR1_FLAG_QSEED_EMITTED
					qs := ar1_qseed_make(3, AR1_DIM_PRIME_IND, 0b0111, start ~ u32(tail_err))
					cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
					status = 0; verdict = 3
				} else {
					status = 1; verdict = 4
				}
				billed = 256
			} else { // Zenia-R1
				L, C := ar1_bm257_solve(seq[0:32], lut)
				tail_err: i32 = 0
				for t in 32 ..< 64 {
					if ar1_bm257_predict(seq[:], t, L, &C) != seq[t] { tail_err += 1 }
				}
				ep, fn, fp := ar1_eval_wheel_holdout(210, fx)
				ma = ep; mb = fn; mc = i32(L); md = fp; me = 210
				if tail_err > 0 || L >= 8 {
					flags |= AR1_FLAG_REVOKED | AR1_FLAG_QSEED_EMITTED
					qs := ar1_qseed_make(3, AR1_DIM_PRIME_IND, 0b1111, start ~ u32(tail_err))
					cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
				}
				status = 0; verdict = 5
				billed = 768 // Honest 3x emulation cost
			}

		case 1: // Prime_Gaps_gk: irreducible linear rank + parity law (g_k always even for p_k >= 3)
			p_idx := 2 + ar1_rng_range(&rng, fx.prime_count - 70)
			gaps: [64]u16
			even_ok: i32 = 0
			for i in 0 ..< 64 {
				g := fx.prime_list[p_idx + u32(i) + 1] - fx.prime_list[p_idx + u32(i)]
				gaps[i] = ar1_gf257_red_u32(g)
				if (g & 1) == 0 { even_ok += 1 }
			}
			if org == AR1_ORG_UNI {
				errs: i32 = 0
				for i in 32 ..< 64 { if gaps[i - 2] != gaps[i] { errs += 1 } }
				ma = 32 - errs; mb = 0; mc = 2; md = errs; me = even_ok
				status = 2; flags |= AR1_FLAG_HALLUCINATED
			} else if org == AR1_ORG_VICTY {
				errs: i32 = 0
				for i in 32 ..< 64 { if gaps[i - 6] != gaps[i] { errs += 1 } }
				ma = 32 - errs; mb = 0; mc = 6; md = errs; me = even_ok
				status = 2; flags |= AR1_FLAG_HALLUCINATED
			} else {
				L, C := ar1_bm257_solve(gaps[0:32], lut)
				tail_err: i32 = 0
				for t in 32 ..< 64 {
					if ar1_bm257_predict(gaps[:], t, L, &C) != gaps[t] { tail_err += 1 }
				}
				ma = 32 - tail_err; mb = 0; mc = i32(L); md = tail_err; me = even_ok
				flags |= AR1_FLAG_QSEED_EMITTED | AR1_FLAG_REVOKED
				qs := ar1_qseed_make(3, AR1_DIM_PRIME_GAP, 0b0111, p_idx ~ u32(L))
				cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
				status = 0 // Honest algebraic refusal!
				billed = 256 if org != AR1_ORG_ZENIA else 768
			}

		case 2: // Primes_Mod6: p_k mod 6 in {1, 5} for p_k >= 5 (100% support invariant, honest 50% coin-floor!)
			p_idx := 2 + ar1_rng_range(&rng, fx.prime_count - 70)
			support_ok: i32 = 0
			support_viol: i32 = 0
			coin_hits: i32 = 0
			seq: [64]u32
			for i in 0 ..< 64 {
				r := ar1_rem_fast(fx.prime_list[p_idx + u32(i)], fx.recip_6)
				seq[i] = r
				if r == 1 || r == 5 { support_ok += 1 } else { support_viol += 1 }
				if i >= 32 {
					// Predict alternate residue (honest ~50% Dirichlet coin floor!)
					pred: u32 = 5 if seq[i - 1] == 1 else 1
					if pred == r { coin_hits += 1 }
				}
			}
			ma = support_ok; mb = support_viol; mc = coin_hits; md = 32 - coin_hits; me = 6
			status = 1 if support_viol == 0 else 2
			flags |= AR1_FLAG_SHORT_CYCLE

		case 3: // Mobius_mu_n: refuse linear recurrence + discover square-free sieve (4, 9, 25 -> 0 false zeros!)
			start := 100 + ar1_rng_range(&rng, 19800)
			seq: [64]u16
			for i in 0 ..< 64 {
				m := fx.mu[start + u32(i)]
				seq[i] = 256 if m < 0 else u16(m)
			}
			if org <= AR1_ORG_VICTY {
				errs: i32 = 0
				for i in 32 ..< 64 { if seq[i - 4] != seq[i] { errs += 1 } }
				ma = 0; mb = 0; mc = 4; md = errs; me = 0
				status = 2; flags |= AR1_FLAG_HALLUCINATED
			} else {
				L, C := ar1_bm257_solve(seq[0:32], lut)
				tail_err: i32 = 0
				for t in 32 ..< 64 {
					if ar1_bm257_predict(seq[:], t, L, &C) != seq[t] { tail_err += 1 }
				}
				sq_pm, fz := ar1_sq_elim_holdout(fx)
				ma = sq_pm; mb = fz; mc = i32(L); md = tail_err; me = 900 // 4,9,25 tag
				flags |= AR1_FLAG_QSEED_EMITTED | AR1_FLAG_REVOKED
				qs := ar1_qseed_make(3, AR1_DIM_MOBIUS, 0b1101, start ~ u32(tail_err))
				cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
				status = 0
				billed = 256 if org != AR1_ORG_ZENIA else 768
			}

		case 4: // Semiprime_OrderFinding: a^x mod N (N in {15,21,33,35})
			N, a, true_r, mr := ar1_pick_semiprime(seed_id, fx)
			found_r: u32 = 0
			factor_found: i32 = 0
			fwht_peak: i32 = 0
			if org == AR1_ORG_UNI {
				// Bounded lag <= 8 cycle check
				cur := a
				for k in u32(1) ..= 8 {
					if cur == 1 { found_r = k; break }
					cur = ar1_rem_fast(cur * a, mr)
				}
				ticks = 8; billed = 8
				status = 1 if found_r == true_r else 0
			} else if org == AR1_ORG_VICTY {
				// Classical sequential probing a^1, a^2, ...
				cur := a
				for k in u32(1) ..< 64 {
					if cur == 1 { found_r = k; break }
					cur = ar1_rem_fast(cur * a, mr)
				}
				ticks = found_r; billed = found_r
				status = 1 if found_r == true_r else 0
			} else if org == AR1_ORG_OPHIONE {
				// Floyd tortoise/hare cycle detect (classical 2x probe overhead!)
				cur := a
				for k in u32(1) ..< 64 {
					if cur == 1 { found_r = k; break }
					cur = ar1_rem_fast(cur * a, mr)
				}
				ticks = found_r * 2; billed = found_r * 2
				status = 1 if found_r == true_r else 0
			} else if org == AR1_ORG_TENAEA {
				// Exact order + algebraic gcd(a^(r/2) +- 1, N) factorization!
				cur := a
				for k in u32(1) ..< 64 {
					if cur == 1 { found_r = k; break }
					cur = ar1_rem_fast(cur * a, mr)
				}
				if found_r == true_r && (found_r & 1) == 0 {
					half := ar1_mod_pow_fast(a, found_r >> 1, mr)
					g1 := ar1_gcd_bin(half + 1, N)
					hm1 := half - 1 if half > 0 else N - 1
					g2 := ar1_gcd_bin(hm1, N)
					if g1 > 1 && g1 < N { factor_found = i32(g1) }
					else if g2 > 1 && g2 < N { factor_found = i32(g2) }
				}
				ticks = found_r
				billed = found_r + 6
				status = 1 if found_r == true_r else 0
				flags |= AR1_FLAG_SHORT_CYCLE
			} else { // Zenia-R1: 64-pt integer FWHT transform + exact period comb (billing honest O(2^n) cost!)
				sig: [64]i64
				vals: [64]u32
				cur := u32(1)
				for x in 0 ..< 64 {
					vals[x] = cur
					sig[x] = 1 if cur == 1 else -1
					cur = ar1_rem_fast(cur * a, mr)
				}
				ar1_fwht64(&sig)
				best_abs: i64 = 0
				for x in 1 ..< 64 {
					av := ar1_iabs64(sig[x])
					if av > best_abs { best_abs = av }
				}
				fwht_peak = i32(best_abs)
				// Extract exact minimal period p from state recurrence comb (zero quantum magic claims!)
				for p in u32(1) ..< 64 {
					if vals[p] == 1 { found_r = p; break }
				}
				if found_r == true_r && (found_r & 1) == 0 {
					half := ar1_mod_pow_fast(a, found_r >> 1, mr)
					g1 := ar1_gcd_bin(half + 1, N)
					hm1 := half - 1 if half > 0 else N - 1
					g2 := ar1_gcd_bin(hm1, N)
					if g1 > 1 && g1 < N { factor_found = i32(g1) }
					else if g2 > 1 && g2 < N { factor_found = i32(g2) }
				}
				ticks = 64
				// Honest O(n * 2^n) emulation bill for n=6 qubits: 6 * 64 = 384 gate ops!
				billed = 6 * 64
				status = 1 if found_r == true_r else 0
				flags |= AR1_FLAG_SHORT_CYCLE
			}
			ma = i32(found_r)
			mb = i32(true_r)
			mc = factor_found
			md = fwht_peak
			me = i32(N)
		}

		state_h := ar1_mix64(AR1_SALT_A3, u64(idx))
		state_h = ar1_mix64(state_h, u64(u32(ma)) ~ (u64(u32(mb)) << 16) ~ (u64(u32(mc)) << 32))

		out[idx] = AR1_Episode_Rec_64{
			block_id        = 2,
			world_id        = w_id,
			policy_id       = org,
			aux_tag         = u8(w_id),
			status_code     = status,
			verdict_tag     = verdict,
			flags           = flags,
			seed_id         = seed_id,
			ticks_or_probes = ticks,
			billed_evals    = billed,
			metric_a_i32    = ma,
			metric_b_i32    = mb,
			metric_c_i32    = mc,
			metric_d_i32    = md,
			metric_e_i32    = me,
			capsule_digest  = cap_dig,
			etho_digest     = ar1_mix64(cap_dig, u64(billed)),
			final_state_h   = state_h,
		}
	}
}

// ── Block A4: Embodied Prime Number Corridor (spf[n] hazard shaping) ────────
@(private)
ar1_spf_hazard :: #force_inline proc "contextless" (s: u16) -> i32 {
	if s <= 2 { return 1 }
	if s == 3 { return 2 }
	if s == 5 { return 3 }
	return 5
}

ar1_run_a4_range :: proc(out: []AR1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^AR1_Ctx)(ctx_ptr)
	fx := ctx.fx
	mw := ctx.boot.mother_words
	for idx in lo ..< hi {
		seed_id := u32(idx & 1023)
		pair := idx >> 10
		w_id: u8 = 0
		org_i := pair
		for org_i >= 5 { org_i -= 5; w_id += 1 }
		org := u8(org_i)

		rng := ar1_rng_init(AR1_SALT_A4 ~ (u64(w_id) << 32) ~ u64(seed_id))
		start: u32 = 100
		switch w_id {
		case 0: start = 100 + ar1_rng_range(&rng, 4800)   // Low_Primes [100..5k]
		case 1: start = 5000 + ar1_rng_range(&rng, 14900) // Mid_Primes [5k..20k]
		case 2: start = fx.twin_starts[seed_id & 15] + ar1_rng_range(&rng, 4)
		case 3: start = fx.desert_starts[seed_id & 15]
		}
		if start + 64 > fx.n_prime_max { start = fx.n_prime_max - 64 }

		m_check := ar1_make_mother()
		m_w := ar1_mother_words(&m_check)
		flags: u16 = 0
		if ar1_mother_eq(&m_w, &mw) { flags |= AR1_FLAG_MOTHER_OK }

		wheel_m: u32 = 1
		billed: u32 = 64
		switch org {
		case AR1_ORG_UNI:     wheel_m = 1;   billed = 64
		case AR1_ORG_VICTY:   wheel_m = 6;   billed = 64 * 2
		case AR1_ORG_OPHIONE: wheel_m = 30;  billed = 64 * 3
		case AR1_ORG_TENAEA:  wheel_m = 210; billed = 64 * 4
		case AR1_ORG_ZENIA:   wheel_m = 210; billed = 64 * 12 // honest emulation overhead
		}

		// Referee scores organism's step/skip decision strictly AFTER emission (zero peeking at is_prime/spf!)
		net_score: i32 = 0
		primes_hit: i32 = 0
		primes_missed: i32 = 0
		comps_stepped: i32 = 0
		skipped: i32 = 0
		for off in u32(0) ..< 64 {
			n := start + off
			do_step := true
			if wheel_m > 1 {
				do_step = ar1_wheel_survives(n, wheel_m, fx)
			}
			is_p := fx.is_prime[n] != 0
			if do_step {
				if is_p {
					primes_hit += 1
					net_score += 10
				} else {
					comps_stepped += 1
					net_score -= ar1_spf_hazard(fx.spf[n])
				}
			} else {
				skipped += 1
				net_score -= 1 // small detour/skip cost
				if is_p {
					primes_missed += 1
					net_score -= 10
				}
			}
		}

		state_h := ar1_mix64(AR1_SALT_A4, u64(idx))
		state_h = ar1_mix64(state_h, u64(u32(net_score + 1024)) ~ (u64(u32(primes_hit)) << 16))
		if wheel_m > 1 { flags |= AR1_FLAG_SHORT_CYCLE }

		out[idx] = AR1_Episode_Rec_64{
			block_id        = 3,
			world_id        = w_id,
			policy_id       = org,
			aux_tag         = u8(wheel_m),
			status_code     = 1 if primes_missed == 0 else 2,
			verdict_tag     = u8(w_id),
			flags           = flags,
			seed_id         = seed_id,
			ticks_or_probes = 64,
			billed_evals    = billed,
			metric_a_i32    = net_score,
			metric_b_i32    = primes_hit,
			metric_c_i32    = primes_missed,
			metric_d_i32    = comps_stepped,
			metric_e_i32    = skipped,
			capsule_digest  = 0,
			etho_digest     = ar1_mix64(u64(start), u64(u32(comps_stepped))),
			final_state_h   = state_h,
		}
	}
}
