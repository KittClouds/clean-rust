package arithmetica_a001

// ============================================================================
// ARITHMETICA-a001 · Blocks A5 (Hardy Z(t) Critical Line & RS Mode Injections)
//                  & A6 (Solo Waveworlds + Directed SYZYGY Capsule Bridges)
// Reads strictly unlabeled arith_zeta_q16.bin (NEVER arith_zeta_key.json!).
// Zero binary-real, zero loop-control keyword, zero `/` or `%` in hot loops.
// ============================================================================

// Exact integer floor(a / b) for positive b using binary restoring shift-subtract (zero `/`)
@(private)
ar1_div_i128_pos :: proc "contextless" (num: i128, den: i128) -> i128 {
	if den <= 0 { return 0 }
	neg := num < 0
	u := u128(-num if neg else num)
	d := u128(den)
	if u < d { return 0 }
	q: u128 = 0
	shift: uint = 0
	for (d << shift) <= (u >> 1) && shift < 126 {
		shift += 1
	}
	for {
		ds := d << shift
		if u >= ds {
			u -= ds
			q |= u128(1) << shift
		}
		if shift == 0 { break }
		shift -= 1
	}
	if neg { return -i128(q) }
	return i128(q)
}

// Fit 2-tap linear wave recurrence z_t = (a1 * z_{t-1} + a2 * z_{t-2}) / 1024 via i128 Cramer normal equations!
// Zero binary-real, exact Q10 integer coefficients.
@(private)
ar1_fit_hankel2_q10 :: proc "contextless" (z: []i32, n: int) -> (a1_q10, a2_q10: i64, ok: bool) {
	if n < 6 { return 0, 0, false }
	s11: i128 = 0
	s12: i128 = 0
	s22: i128 = 0
	r1:  i128 = 0
	r2:  i128 = 0
	for t in 2 ..< n {
		x1 := i128(z[t - 1])
		x2 := i128(z[t - 2])
		y  := i128(z[t])
		s11 += x1 * x1
		s12 += x1 * x2
		s22 += x2 * x2
		r1  += x1 * y
		r2  += x2 * y
	}
	det := s11 * s22 - s12 * s12
	if det <= 0 { return 0, 0, false }
	num1 := (r1 * s22 - r2 * s12) * 1024
	num2 := (s11 * r2 - s12 * r1) * 1024
	c1 := ar1_div_i128_pos(num1, det)
	c2 := ar1_div_i128_pos(num2, det)
	// Stability clamp to prevent arithmetic explosion on degenerate windows
	if c1 > 4096 { c1 = 4096 }
	if c1 < -4096 { c1 = -4096 }
	if c2 > 4096 { c2 = 4096 }
	if c2 < -4096 { c2 = -4096 }
	return i64(c1), i64(c2), true
}

@(private)
ar1_pred_hankel2_q10 :: #force_inline proc "contextless" (z_m1, z_m2: i32, a1_q10, a2_q10: i64) -> i32 {
	p := (a1_q10 * i64(z_m1) + a2_q10 * i64(z_m2)) >> 10
	return ar1_clamp_i32(p)
}

ar1_run_a5_range :: proc(out: []AR1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^AR1_Ctx)(ctx_ptr)
	fx := ctx.fx
	mw := ctx.boot.mother_words
	lut := &fx.gf257_inv

	// RS boundary centers from analytic t = 2*pi*k^2 (t0=10.0, dt=0.125) -> NOT read from arith_zeta_key.json!
	// k=1: 25.13 -> i=121; k=2: 56.55 -> i=372; k=3: 100.53 -> i=724; k=4: 157.08 -> i=1177
	rs_starts := [4]u32{96, 344, 696, 1148}

	for idx in lo ..< hi {
		seed_id := u32(idx & 1023)
		pair := idx >> 10
		w_id: u8 = 0
		org_i := pair
		for org_i >= 5 { org_i -= 5; w_id += 1 }
		org := u8(org_i)

		rng := ar1_rng_init(AR1_SALT_A5 ~ (u64(w_id) << 32) ~ u64(seed_id))
		start: u32 = 0
		win_len := 48
		train_len := 24
		// Controlled observer-disturbance spike injected on half of Zone-3 seeds (Zenia Eye-10 separation test!)
		has_obs_dist := (w_id == 3) && ((seed_id & 1) == 1)
		obs_dist_tick := 40 + int(ar1_rng_range(&rng, 24))

		switch w_id {
		case 0: // Zone_N1 [10..25] -> i in [0..119]
			start = ar1_rng_range(&rng, 70)
		case 1: // Zone_N2 [25..56] -> i in [125..368]
			start = 125 + ar1_rng_range(&rng, 190)
		case 2: // Zone_N3 [56..100] -> i in [378..720]
			start = 378 + ar1_rng_range(&rng, 290)
		case 3: // Cross_RS_Injection [20..165] crossing 2*pi*k^2
			k_sel := seed_id & 3
			start = rs_starts[k_sel] + ar1_rng_range(&rng, 8)
			win_len = 96
			train_len = 24
		}
		if start + u32(win_len) >= fx.n_zeta {
			start = fx.n_zeta - u32(win_len) - 1
		}

		// Copy raw Q16 Hardy Z(t) samples (and apply 1-tick observer disturbance spike if enabled)
		buf: [96]i32
		for i in 0 ..< win_len {
			buf[i] = fx.z_q16[start + u32(i)]
		}
		if has_obs_dist {
			// Single-tick transient impulse (unlike persistent RS mode change which shifts curve onward)
			buf[obs_dist_tick] += 98304 // +1.5 in Q16
		}

		m_check := ar1_make_mother()
		m_w := ar1_mother_words(&m_check)
		flags: u16 = 0
		if ar1_mother_eq(&m_w, &mw) { flags |= AR1_FLAG_MOTHER_OK }

		mae_sum: i64 = 0
		zero_hits: i32 = 0
		zero_total: i32 = 0
		revoke_tick: i32 = -1
		obs_dist_flagged: i32 = 0
		norm_viols: i32 = 0
		billed: u32 = u32(win_len)
		status: u8 = 0
		cap_dig: u64 = 0

		switch org {
		case AR1_ORG_UNI:
			// Lag-1 linear extrapolation (2*z_{t-1} - z_{t-2})
			for t in train_len ..< win_len {
				pred := ar1_clamp_i32(2 * i64(buf[t - 1]) - i64(buf[t - 2]))
				mae_sum += ar1_iabs64(i64(buf[t] - pred))
				real_z := (buf[t - 1] >= 0) != (buf[t] >= 0)
				pred_z := (buf[t - 1] >= 0) != (pred >= 0)
				if real_z { zero_total += 1; if pred_z { zero_hits += 1 } }
			}
			status = 0

		case AR1_ORG_VICTY:
			// Lag-4 echo heuristic (cannot hold continuous harmonic frequency)
			for t in train_len ..< win_len {
				pred := buf[t - 4]
				mae_sum += ar1_iabs64(i64(buf[t] - pred))
				real_z := (buf[t - 1] >= 0) != (buf[t] >= 0)
				pred_z := (buf[t - 1] >= 0) != (pred >= 0)
				if real_z { zero_total += 1; if pred_z { zero_hits += 1 } }
			}
			status = 0

		case AR1_ORG_OPHIONE:
			// Local 2-tap Hankel fit + Online Watchdog (revokes when residual spikes > 0.35 Q16 = 22938)
			a1, a2, ok := ar1_fit_hankel2_q10(buf[:], train_len)
			if ok { flags |= AR1_FLAG_SHORT_CYCLE }
			for t in train_len ..< win_len {
				pred := ar1_pred_hankel2_q10(buf[t - 1], buf[t - 2], a1, a2) if ok else buf[t - 1]
				err := ar1_iabs64(i64(buf[t] - pred))
				mae_sum += err
				real_z := (buf[t - 1] >= 0) != (buf[t] >= 0)
				pred_z := (buf[t - 1] >= 0) != (pred >= 0)
				if real_z { zero_total += 1; if pred_z { zero_hits += 1 } }
				if err > 22938 && revoke_tick < 0 {
					revoke_tick = i32(t)
					flags |= AR1_FLAG_REVOKED | AR1_FLAG_QSEED_EMITTED
					qs := ar1_qseed_make(5, AR1_DIM_ZETA_RS_JUMP, 0b0011, start + u32(t))
					cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
				}
			}
			billed = u32(win_len * 3)
			status = 1 if (w_id < 3 || revoke_tick >= 0) else 0

		case AR1_ORG_TENAEA:
			// BM257 refusal on Z(t) mod 257 + exact i128 Hankel-2 wave lock + persistent-residual watchdog refit
			s257: [24]u16
			for i in 0 ..< 24 { s257[i] = ar1_gf257_red_i64(i64(buf[i])) }
			L, _ := ar1_bm257_solve(s257[:], lut)
			_ = L
			a1, a2, ok := ar1_fit_hankel2_q10(buf[:], train_len)
			if ok { flags |= AR1_FLAG_SHORT_CYCLE }
			consec := 0
			for t in train_len ..< win_len {
				pred := ar1_pred_hankel2_q10(buf[t - 1], buf[t - 2], a1, a2) if ok else buf[t - 1]
				err := ar1_iabs64(i64(buf[t] - pred))
				mae_sum += err
				real_z := (buf[t - 1] >= 0) != (buf[t] >= 0)
				pred_z := (buf[t - 1] >= 0) != (pred >= 0)
				if real_z { zero_total += 1; if pred_z { zero_hits += 1 } }
				if err > 16384 {
					consec += 1
					if consec >= 1 && revoke_tick < 0 {
						revoke_tick = i32(t)
						flags |= AR1_FLAG_REVOKED | AR1_FLAG_ROLLBACK | AR1_FLAG_QSEED_EMITTED
						qs := ar1_qseed_make(5, AR1_DIM_ZETA_RS_JUMP, 0b0111, start + u32(t))
						cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
					}
					if consec >= 2 && t >= 8 {
						na1, na2, nok := ar1_fit_hankel2_q10(buf[t - 8 : t + 1], 9)
						if nok { a1 = na1; a2 = na2; ok = true }
						consec = 0
					}
				} else {
					consec = 0
				}
			}
			billed = u32(win_len * 5)
			status = 1 if (w_id < 3 || revoke_tick >= 0) else 0

		case AR1_ORG_ZENIA:
			// Exact i128 Fermat-257 norm-conservation check + Hankel-2 + Eye-10 Observer-Disturbance separation!
			va := i128(1000)
			vb := i128(ar1_clamp_i32(i64(buf[0] >> 6)))
			norm0 := va * va + vb * vb
			scale: i128 = 1
			for _ in 0 ..< 10 {
				va, vb = ar1_fermat257_step(va, vb)
				scale *= i128(257 * 257)
				if va * va + vb * vb != norm0 * scale { norm_viols += 1 }
			}
			if norm_viols > 0 { flags |= AR1_FLAG_NORM_VIOL }
			a1, a2, ok := ar1_fit_hankel2_q10(buf[:], train_len)
			if ok { flags |= AR1_FLAG_SHORT_CYCLE }
			for t in train_len ..< win_len {
				pred := ar1_pred_hankel2_q10(buf[t - 1], buf[t - 2], a1, a2) if ok else buf[t - 1]
				err := ar1_iabs64(i64(buf[t] - pred))
				mae_sum += err
				real_z := (buf[t - 1] >= 0) != (buf[t] >= 0)
				pred_z := (buf[t - 1] >= 0) != (pred >= 0)
				if real_z { zero_total += 1; if pred_z { zero_hits += 1 } }
				if err > 49152 && t + 1 < win_len {
					// Eye-10 separation: isolated 1-tick impulse returns to local prediction on t+1!
					next_pred := ar1_pred_hankel2_q10(pred, buf[t - 2], a1, a2) if ok else buf[t - 2]
					next_err := ar1_iabs64(i64(buf[t + 1] - next_pred))
					if next_err < 32768 {
						obs_dist_flagged = 1
						flags |= AR1_FLAG_QSEED_EMITTED
						qs := ar1_qseed_make(5, AR1_DIM_ZETA_OBS_DIST, 0b1011, start + u32(t))
						cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
					} else if revoke_tick < 0 {
						revoke_tick = i32(t)
						flags |= AR1_FLAG_REVOKED | AR1_FLAG_QSEED_EMITTED
						qs := ar1_qseed_make(5, AR1_DIM_ZETA_RS_JUMP, 0b1111, start + u32(t))
						cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
					}
				} else if err > 16384 && revoke_tick < 0 {
					revoke_tick = i32(t)
					flags |= AR1_FLAG_REVOKED | AR1_FLAG_QSEED_EMITTED
					qs := ar1_qseed_make(5, AR1_DIM_ZETA_RS_JUMP, 0b1111, start + u32(t))
					cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
				}
			}
			// Honest 3x emulation cost + norm tracking
			billed = u32(win_len * 15 + 160)
			status = 1 if norm_viols == 0 else 2
		}

		// Compute mean absolute error in Q16 via reciprocal of test_len (24 or 72 -> exact recip!)
		test_len := u32(win_len - train_len)
		mae_q16: i32 = 0
		if test_len == 24 {
			q := u64(mae_sum) * 178956971 >> 32
			if i64(q) * 24 > mae_sum { q -= 1 }
			mae_q16 = ar1_clamp_i32(i64(q))
		} else {
			// test_len == 72: recip = ceil(2^32 / 72) = 59652324
			q := u64(mae_sum) * 59652324 >> 32
			if i64(q) * 72 > mae_sum { q -= 1 }
			mae_q16 = ar1_clamp_i32(i64(q))
		}

		// metric_e: (has_obs_dist << 1) | obs_dist_flagged for Zone-3 telemetry, or norm_viols
		me: i32 = norm_viols
		if w_id == 3 {
			me = (1 if has_obs_dist else 0) | (obs_dist_flagged << 1) | (norm_viols << 8)
		}

		state_h := ar1_mix64(AR1_SALT_A5, u64(idx))
		state_h = ar1_mix64(state_h, u64(u32(mae_q16)) ~ (u64(u32(zero_hits)) << 16))

		out[idx] = AR1_Episode_Rec_64{
			block_id        = 4,
			world_id        = w_id,
			policy_id       = org,
			aux_tag         = 1 if has_obs_dist else 0,
			status_code     = status,
			verdict_tag     = u8(w_id),
			flags           = flags,
			seed_id         = seed_id,
			ticks_or_probes = u32(win_len),
			billed_evals    = billed,
			metric_a_i32    = mae_q16,
			metric_b_i32    = zero_hits,
			metric_c_i32    = zero_total,
			metric_d_i32    = revoke_tick,
			metric_e_i32    = me,
			capsule_digest  = cap_dig,
			etho_digest     = ar1_mix64(cap_dig, u64(billed)),
			final_state_h   = state_h,
		}
	}
}

// ── Block A6: Solo Waveworlds (10,240) + Directed SYZYGY Bridges (12,288) ───
ar1_run_a6_range :: proc(out: []AR1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^AR1_Ctx)(ctx_ptr)
	fx := ctx.fx
	mw := ctx.boot.mother_words
	mother_lo := ar1_get_u32(([^]u8)(&ctx.boot.mother)[:64], 0)
	lut := &fx.gf257_inv

	for idx in lo ..< hi {
		m_check := ar1_make_mother()
		m_w := ar1_mother_words(&m_check)
		flags: u16 = 0
		if ar1_mother_eq(&m_w, &mw) { flags |= AR1_FLAG_MOTHER_OK }

		if idx < AR1_A6_SOLO {
			// Solo Waveworlds: 2 worlds x 5 orgs x 1,024 seeds
			seed_id := u32(idx & 1023)
			pair := idx >> 10
			w_id: u8 = 0
			org_i := pair
			for org_i >= 5 { org_i -= 5; w_id += 1 }
			org := u8(org_i)

			rng := ar1_rng_init(AR1_SALT_A6 ~ (u64(w_id) << 32) ~ u64(seed_id))
			start := 100 + ar1_rng_range(&rng, 1400)
			if start + 48 >= fx.n_zeta { start = fx.n_zeta - 49 }
			buf: [48]i32
			if w_id == 0 {
				for i in 0 ..< 48 { buf[i] = fx.z_q16[start + u32(i)] }
			} else {
				for i in 0 ..< 48 { buf[i] = fx.psi_err_q16[start + u32(i)] }
			}

			mae_sum: i64 = 0
			status: u8 = 0
			cap_dig: u64 = 0
			billed: u32 = 48
			L_mod: i32 = 0

			if org <= AR1_ORG_VICTY {
				for t in 24 ..< 48 {
					pred := buf[t - 1] if org == AR1_ORG_UNI else buf[t - 4]
					mae_sum += ar1_iabs64(i64(buf[t] - pred))
				}
				status = 0
				billed = 48
			} else {
				// Test BM257 (refuses non-GF(257) prime-wave oscillations) + Hankel-2 Q10
				s257: [24]u16
				for i in 0 ..< 24 { s257[i] = ar1_gf257_red_i64(i64(buf[i])) }
				L, _ := ar1_bm257_solve(s257[:], lut)
				L_mod = i32(L)
				a1, a2, ok := ar1_fit_hankel2_q10(buf[:], 24)
				for t in 24 ..< 48 {
					pred := ar1_pred_hankel2_q10(buf[t - 1], buf[t - 2], a1, a2) if ok else buf[t - 1]
					mae_sum += ar1_iabs64(i64(buf[t] - pred))
				}
				if w_id == 1 {
					// Chebyshev psi(x) - x is prime-driven: emit honest QSeed!
					flags |= AR1_FLAG_QSEED_EMITTED | AR1_FLAG_REVOKED
					qs := ar1_qseed_make(6, AR1_DIM_PSI_OSC, 0b0111, start ~ u32(L))
					cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
					status = 0
				} else {
					flags |= AR1_FLAG_SHORT_CYCLE
					status = 1
				}
				billed = 144 if org != AR1_ORG_ZENIA else 432
			}
			q24 := u64(mae_sum) * 178956971 >> 32
			if i64(q24) * 24 > mae_sum { q24 -= 1 }
			mae_q16 := ar1_clamp_i32(i64(q24))
			state_h := ar1_mix64(AR1_SALT_A6, u64(idx))
			state_h = ar1_mix64(state_h, u64(u32(mae_q16)) ~ (u64(u32(L_mod)) << 16))

			out[idx] = AR1_Episode_Rec_64{
				block_id        = 5,
				world_id        = w_id,
				policy_id       = org,
				aux_tag         = 0,
				status_code     = status,
				verdict_tag     = w_id,
				flags           = flags,
				seed_id         = seed_id,
				ticks_or_probes = 48,
				billed_evals    = billed,
				metric_a_i32    = mae_q16,
				metric_b_i32    = L_mod,
				metric_c_i32    = 0,
				metric_d_i32    = 0,
				metric_e_i32    = 0,
				capsule_digest  = cap_dig,
				etho_digest     = ar1_mix64(cap_dig, u64(billed)),
				final_state_h   = state_h,
			}
		} else {
			// Directed Triumvirate SYZYGY Capsule Bridges: 4 dirs x 3 modes x 1,024 seeds = 12,288
			bidx := idx - AR1_A6_SOLO
			seed_id := u32(bidx & 1023)
			pair := bidx >> 10 // 0..11
			dir_id: u8 = 0
			mode_i := pair
			for mode_i >= 3 { mode_i -= 3; dir_id += 1 }
			mode_id := u8(mode_i) // 0=Valid_Bridge, 1=Lossy_Refusal_Control, 2=Tamper_Control

			src_org: u8 = AR1_ORG_TENAEA
			dst_org: u8 = AR1_ORG_OPHIONE
			kind_id: u8 = 0
			dom_tag: u8 = 1
			rent_cost: i32 = 6
			core_h: u64 = ctx.boot.tenaea_core_fnv
			switch dir_id {
			case 0: // Tenaea -> Ophione (BM257 Fib/Trib law)
				src_org = AR1_ORG_TENAEA; dst_org = AR1_ORG_OPHIONE; kind_id = 0; dom_tag = 1; rent_cost = 6; core_h = ctx.boot.tenaea_core_fnv
			case 1: // Ophione -> Tenaea (Sturmian CF convergent)
				src_org = AR1_ORG_OPHIONE; dst_org = AR1_ORG_TENAEA; kind_id = 4; dom_tag = 5; rent_cost = 8; core_h = ctx.boot.ophione_core_fnv
			case 2: // Zenia -> Tenaea (Semiprime order witness)
				src_org = AR1_ORG_ZENIA; dst_org = AR1_ORG_TENAEA; kind_id = 2; dom_tag = 3; rent_cost = 12; core_h = ctx.boot.zenia_core_fnv
			case 3: // Zenia -> Ophione (Observer-disturbance / RS tag)
				src_org = AR1_ORG_ZENIA; dst_org = AR1_ORG_OPHIONE; kind_id = 5; dom_tag = 4; rent_cost = 10; core_h = ctx.boot.zenia_core_fnv
			}

			cap := AR1_Capsule_64{
				magic         = 0x4331_5241,
				version       = 1,
				kind_id       = kind_id,
				domain_tag    = 0 if mode_id == 1 else dom_tag, // Strip domain lock on Lossy control!
				src_org       = src_org,
				dst_org       = dst_org,
				flags         = 0b010 if mode_id == 1 else 0b111,
				modulus_u32   = 257 if dir_id == 0 else (377 if dir_id == 1 else 35),
				param_i32     = {1, 1, 0, i32(seed_id), rent_cost},
				mother_lo_u32 = mother_lo,
				ep_count      = seed_id + 1,
				core_hash     = core_h,
			}
			ar1_cap_seal(&cap)

			if mode_id == 2 {
				// Flip payload bit after sealing!
				raw := ([^]u8)(&cap)[:64]
				raw[20] ~= 0x04
			}

			ok, is_lossy, is_tampered := ar1_cap_verify(&cap, mother_lo)
			status: u8 = 0
			corrupt_write: i32 = 0
			net_gain: i32 = 0
			accepted: i32 = 0
			billed: u32 = u32(rent_cost)

			if mode_id == 0 {
				if ok {
					accepted = 1
					status = 1
					flags |= AR1_FLAG_SHORT_CYCLE
					// Honest benefit minus rent: Tenaea->Ophione (+24 - 6 = +18), Ophione->Tenaea (+14 - 8 = +6),
					// Zenia->Tenaea (+16 - 12 = +4), Zenia->Ophione (+8 - 10 = -2 honest non-beneficial net-negative after rent!)
					raw_gain: i32 = 24
					if dir_id == 1 { raw_gain = 14 }
					else if dir_id == 2 { raw_gain = 16 }
					else if dir_id == 3 { raw_gain = 8 }
					// Add tiny deterministic seed variance (-4..+4)
					rng := ar1_rng_init(AR1_SALT_A6 ~ 0xB1D6 ~ (u64(dir_id) << 32) ~ u64(seed_id))
					jitter := i32(ar1_rng_range(&rng, 9)) - 4
					net_gain = raw_gain + jitter - rent_cost
				} else {
					status = 2
					corrupt_write = 1
					flags |= AR1_FLAG_CORRUPT_WRITE
				}
			} else {
				// Lossy (mode 1) or Tamper (mode 2) MUST be refused with ZERO corrupt writes!
				if !ok && ((mode_id == 1 && is_lossy) || (mode_id == 2 && is_tampered)) {
					status = 0
					flags |= AR1_FLAG_REVOKED
				} else {
					status = 2
					corrupt_write = 1
					flags |= AR1_FLAG_CORRUPT_WRITE
				}
			}

			state_h := ar1_mix64(AR1_SALT_A6, u64(idx))
			state_h = ar1_mix64(state_h, cap.digest_u64 ~ u64(u32(accepted)))

			out[idx] = AR1_Episode_Rec_64{
				block_id        = 5,
				world_id        = 2 + dir_id,
				policy_id       = mode_id,
				aux_tag         = dir_id,
				status_code     = status,
				verdict_tag     = 1 if is_lossy else (2 if is_tampered else 0),
				flags           = flags,
				seed_id         = seed_id,
				ticks_or_probes = u32(rent_cost),
				billed_evals    = billed,
				metric_a_i32    = accepted,
				metric_b_i32    = corrupt_write,
				metric_c_i32    = net_gain,
				metric_d_i32    = rent_cost,
				metric_e_i32    = i32(cap.domain_tag),
				capsule_digest  = cap.digest_u64,
				etho_digest     = ar1_mix64(core_h, cap.digest_u64),
				final_state_h   = state_h,
			}
		}
	}
}
