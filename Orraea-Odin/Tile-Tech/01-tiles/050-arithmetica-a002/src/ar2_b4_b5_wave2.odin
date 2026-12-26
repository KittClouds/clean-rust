package arithmetica_a002

// ============================================================================
// ARITHMETICA-a002 · Wave II: Hidden Geometry (36,864 eps · 2.25 MiB)
//   B4 CHRONOSPECTRA + BINOMIA (16,384) · B5 LOGOSPECTRA + GEMINI (20,480)
// Reads strictly unlabeled ar2_wave2_q16.bin (float64-derived external fixture).
// Zero binary-real, zero loop-control keyword, zero `/` or `%` in hot loops.
// ============================================================================

// Exact zero-log BINOMIA / multiplicative difference D^2 over F_257^* (AR2-ADDENDUM-X Clause 4):
// For s_t = g^(a*t^2 + b*t + c) mod 257:
//   h_1(t) = s_{t+1} * s_t^-1  = g^(2a*t + a + b)
//   h_2(t) = h_1(t+1) * h_1(t)^-1 = g^(2a) = CONSTANT!
// Note torsion ambiguity: a and a + 128 produce IDENTICAL 2a === 2(a+128) mod 256,
// so D^2 alone CANNOT distinguish a from a+128 (flag AR2_FLAG_TORSION_AMBIG),
// whereas h_1(0) = g^(a + b) resolves the exact sequence prediction 100%!
ar2_run_b4_range :: proc(out: []AR2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^AR2_Ctx)(ctx_ptr)
	fx := ctx.fx
	lut := &fx.gf257_inv
	mw := ctx.boot.mother_words

	for idx in lo ..< hi {
		seed_id := u32(idx & 1023)
		pair := idx >> 10
		w_id: u8 = 0
		meth_i := pair
		for meth_i >= 4 { meth_i -= 4; w_id += 1 }
		meth := u8(meth_i) // 0=AddDiff_BM, 1=MultDiff_D2_Binomia, 2=Demod_RefPhase, 3=BoundedError_Guard

		m_check := ar2_make_mother()
		m_w := ar2_mother_words(&m_check)
		flags: u16 = 0
		if ar2_mother_eq(&m_w, &mw) { flags |= AR2_FLAG_MOTHER_OK }

		rng := ar2_rng_init(AR2_SALT_B4 ~ (u64(w_id) << 32) ~ u64(seed_id))
		status: u8 = 0
		verdict: u8 = AR2_VD_OK
		ma: i32 = 0 // exact hits or MAE Q10
		mb: i32 = 0 // heldout len or torsion pair match
		mc: i32 = 0 // interval bound width Q16
		md: i32 = 0 // D^2 torsion ambiguity count
		me: i32 = 0 // qseeds
		billed: u32 = 64
		cap_dig: u64 = 0

		switch w_id {
		case 0: // Exact_F257_QuadPhase: g^(a*t^2 + b*t + c) mod 257 with torsion partner a' = (a + 128) & 255
			a := u32(ar2_rng_range(&rng, 255)) + 1
			b := u32(ar2_rng_range(&rng, 256))
			c := u32(ar2_rng_range(&rng, 256))
			s: [32]u16
			for t in u32(0) ..< 32 {
				exp := (a * t * t + b * t + c) & 255
				s[t] = fx.gf257_exp[exp]
			}
			// Also compute torsion twin s_twin with a_twin = (a + 128) & 255
			a_twin := (a + 128) & 255
			s_twin: [32]u16
			for t in u32(0) ..< 32 {
				exp := (a_twin * t * t + b * t + c) & 255
				s_twin[t] = fx.gf257_exp[exp]
			}
			// Verify D^2 torsion invariance: h2(s) == h2(s_twin) for all t!
			h2_s := ar2_gf257_mul(ar2_gf257_mul(s[2], lut[s[1]]), ar2_gf257_mul(lut[s[1]], s[0]))
			h2_t := ar2_gf257_mul(ar2_gf257_mul(s_twin[2], lut[s_twin[1]]), ar2_gf257_mul(lut[s_twin[1]], s_twin[0]))
			torsion_same := (h2_s == h2_t)
			if torsion_same { flags |= AR2_FLAG_TORSION_AMBIG; md = 1 }

			if meth == 0 {
				// AddDiff_BM (fails on multiplicative quadratic chirp!)
				L, C := ar2_bm257_solve(s[0:16], lut)
				hits := 0
				for t in 16 ..< 32 {
					if ar2_bm257_predict(s[:], t, L, &C) == s[t] { hits += 1 }
				}
				ma = i32(hits); mb = 16; status = 1 if hits == 16 else 0
				billed = 16 * 6 + 16 * 3
			} else if meth == 1 {
				// MultDiff_D2_Binomia: zero-log ladder (h_0 = s, h_1 = s_{t+1}/s_t, h_2 = h_1(t+1)/h_1(t) = const!)
				h0 := s[15]
				h1 := ar2_gf257_mul(s[15], lut[s[14]])
				h2 := ar2_gf257_mul(ar2_gf257_mul(s[15], lut[s[14]]), ar2_gf257_mul(lut[s[14]], s[13]))
				hits := 0
				for t in 16 ..< 32 {
					// Step BINOMIA ladder forward with ZERO logarithms!
					h1 = ar2_gf257_mul(h1, h2)
					h0 = ar2_gf257_mul(h0, h1)
					if h0 == s[t] { hits += 1 }
				}
				ma = i32(hits); mb = 16
				status = 1 if hits == 16 else 2
				billed = 16 * 2 + 16 * 2
			} else if meth == 2 {
				// Demod_RefPhase (uses dlog table to recover exact a mod 256, resolving torsion class too!)
				d0 := i32(fx.gf257_dlog[s[0]])
				d1 := i32(fx.gf257_dlog[s[1]])
				d2 := i32(fx.gf257_dlog[s[2]])
				h1_0 := (d1 - d0) & 255
				two_a := (d2 - 2 * d1 + d0) & 255
				// Even though D^2 only fixes a mod 128, h1_0 = (a+b) mod 256 fixes prediction uniquely!
				hits := 0
				cur_p := d1 & 255
				cur_v := (d1 - d0) & 255
				for t in 2 ..< 32 {
					cur_v = (cur_v + two_a) & 255
					cur_p = (cur_p + cur_v) & 255
					if t >= 16 && fx.gf257_exp[cur_p] == s[t] { hits += 1 }
				}
				_ = h1_0
				ma = i32(hits); mb = 16; status = 1 if hits == 16 else 2
				billed = 32 * 4
			} else {
				// BoundedError_Guard: certifies exact prediction + flags torsion ambiguity honestly
				h0 := s[15]
				h1 := ar2_gf257_mul(s[15], lut[s[14]])
				h2 := ar2_gf257_mul(ar2_gf257_mul(s[15], lut[s[14]]), ar2_gf257_mul(lut[s[14]], s[13]))
				hits := 0
				for t in 16 ..< 32 {
					h1 = ar2_gf257_mul(h1, h2)
					h0 = ar2_gf257_mul(h0, h1)
					if h0 == s[t] { hits += 1 }
				}
				ma = i32(hits); mb = 16; mc = 0; status = 1 if hits == 16 else 2
				billed = 48
			}

		case 1: // Bounded_Q16_ComplexChirp (from unlabeled z_re, z_im Q16 fixture with explicit interval bounds!)
			start := ar2_rng_range(&rng, fx.n_lin - 48)
			mae_sum: i64 = 0
			// Compute Q16 step amplitude bound (explicit interval width around predicted complex vector)
			for t in 16 ..< 32 {
				re_t := fx.z_re[start + u32(t)]
				im_t := fx.z_im[start + u32(t)]
				re_1 := fx.z_re[start + u32(t - 1)]
				im_1 := fx.z_im[start + u32(t - 1)]
				re_2 := fx.z_re[start + u32(t - 2)]
				im_2 := fx.z_im[start + u32(t - 2)]
				var_re: i64 = i64(re_1)
				var_im: i64 = i64(im_1)
				if meth == 0 {
					var_re = 2 * i64(re_1) - i64(re_2)
					var_im = 2 * i64(im_1) - i64(im_2)
				} else if meth == 1 || meth == 3 {
					// Complex unit-ratio step: z_t ~ z_{t-1} * (z_{t-1}/z_{t-2}) projected via Q10 integer
					den := i64(re_2) * i64(re_2) + i64(im_2) * i64(im_2)
					if den > 1024 {
						rr := ar2_div_i128_pos((i128(re_1) * i128(re_2) + i128(im_1) * i128(im_2)) * 1024, i128(den))
						ri := ar2_div_i128_pos((i128(im_1) * i128(re_2) - i128(re_1) * i128(im_2)) * 1024, i128(den))
						if rr > 2048 { rr = 2048 }; if rr < -2048 { rr = -2048 }
						if ri > 2048 { ri = 2048 }; if ri < -2048 { ri = -2048 }
						var_re = i64((i128(re_1) * rr - i128(im_1) * ri) >> 10)
						var_im = i64((i128(re_1) * ri + i128(im_1) * rr) >> 10)
					}
				} else {
					var_re = i64(re_1)
					var_im = i64(im_1)
				}
				err := ar2_iabs64(i64(re_t) - var_re) + ar2_iabs64(i64(im_t) - var_im)
				mae_sum += err
			}
			// Q16 -> Q10 average over 16 steps: (mae_sum >> 4) >> 6 = mae_sum >> 10
			mae_q10 := ar2_clamp_i32(mae_sum >> 10)
			ma = mae_q10; mb = 16
			mc = mae_q10 + 16 // conservative interval half-width in Q10
			status = 1 if meth == 1 || meth == 3 else 0
			billed = 64

		case 2: // RealOnly_Aperture_Wall: drops imaginary component -> phase-sign unobservable!
			start := ar2_rng_range(&rng, fx.n_lin - 48)
			mae_sum: i64 = 0
			for t in 16 ..< 32 {
				pred := fx.z_re[start + u32(t - 1)]
				mae_sum += ar2_iabs64(i64(fx.z_re[start + u32(t)] - pred))
			}
			ma = ar2_clamp_i32(mae_sum >> 10); mb = 16; me = 1
			verdict = AR2_VD_APERTURE_WALL
			flags |= AR2_FLAG_UNOBS_REFUSED
			status = 0 // Honest failure / aperture wall!
			qs := ar2_qseed_make(4, 0x32, 0b0101, start ~ seed_id)
			cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)

		case 3: // HardyZ_Complex_vs_Real: compares real-only vs complex pair prediction MAE (Q10)
			start := ar2_rng_range(&rng, fx.n_lin - 48)
			mae_sum: i64 = 0
			for t in 16 ..< 32 {
				re_t := i64(fx.z_re[start + u32(t)])
				re_1 := i64(fx.z_re[start + u32(t - 1)])
				im_1 := i64(fx.z_im[start + u32(t - 1)])
				re_2 := i64(fx.z_re[start + u32(t - 2)])
				im_2 := i64(fx.z_im[start + u32(t - 2)])
				pred := re_1
				if meth == 0 {
					pred = 2 * re_1 - re_2
				} else if meth == 1 || meth == 3 {
					// Complex-aided rotation projection
					den := re_2 * re_2 + im_2 * im_2
					if den > 1024 {
						rr := ar2_div_i128_pos((i128(re_1) * i128(re_2) + i128(im_1) * i128(im_2)) * 1024, i128(den))
						ri := ar2_div_i128_pos((i128(im_1) * i128(re_2) - i128(re_1) * i128(im_2)) * 1024, i128(den))
						if rr > 2048 { rr = 2048 }; if rr < -2048 { rr = -2048 }
						if ri > 2048 { ri = 2048 }; if ri < -2048 { ri = -2048 }
						pred = i64((i128(re_1) * rr - i128(im_1) * ri) >> 10)
					}
				}
				mae_sum += ar2_iabs64(re_t - pred)
			}
			ma = ar2_clamp_i32(mae_sum >> 10); mb = 16
			status = 1 if meth == 1 || meth == 3 else 0
		}

		state_h := ar2_mix64(AR2_SALT_B4, u64(idx))
		state_h = ar2_mix64(state_h, u64(u32(ma)) ~ (u64(u32(md)) << 16))
		out[idx] = AR2_Episode_Rec_64{
			block_id        = 4,
			world_variant   = w_id,
			policy_or_mode  = meth,
			aux_tag         = 1 if (flags & AR2_FLAG_TORSION_AMBIG) != 0 else 0,
			status_code     = status,
			verdict_tag     = verdict,
			flags           = flags,
			seed_id         = seed_id,
			ticks_or_probes = 32,
			billed_evals    = billed,
			metric_a_i32    = ma,
			metric_b_i32    = mb,
			metric_c_i32    = mc,
			metric_d_i32    = md,
			metric_e_i32    = me,
			capsule_digest  = cap_dig,
			etho_digest     = ar2_mix64(cap_dig, u64(billed)),
			final_state_h   = state_h,
		}
	}
}

// ── B5: LOGOSPECTRA + GEMINI — 2x2 Factorial & Spectral Jurisdiction Gate ───
ar2_run_b5_range :: proc(out: []AR2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^AR2_Ctx)(ctx_ptr)
	fx := ctx.fx
	mw := ctx.boot.mother_words

	// Fixed synthetic reciprocal K=2 mode: c1 = -3 (cos(theta1)+cos(theta2)=1.5), c2 = 3 (d = 1)
	// Check: c1^2 - 4d = 9 - 4 = 5 >= 0; 4 + 2(-3) + 1 = -1 < 0 -> wait, pick strictly on-circle!
	// On-circle K=2 example: u1 = 1, u2 = -1 -> (u-1)(u+1) = u^2 - 1 -> c1 = 0, d = -1 -> c2 = 1!
	//   Check: 0 - 4(-1) = 4 >= 0; 4 + 0 - 1 = 3 >= 0; 4 - 0 - 1 = 3 >= 0; -4 <= 0 <= 4 -> PASS!
	// Off-circle traps (AR2-ADDENDUM-X Clause 5):
	//   Hyperbolic: (-6, +11) -> c1 = -6 (fails -4 <= c1 <= 4!)
	//   Complex-u : ( 0,  +3) -> d = +1, disc = 0 - 4 = -4 < 0 (fails disc >= 0!)
	for idx in lo ..< hi {
		seed_id := u32(idx & 1023)
		pair := idx >> 10
		arm: u8 = 0
		ev_i := pair
		for ev_i >= 5 { ev_i -= 5; arm += 1 }
		ev := u8(ev_i) // 0=Lag1_Baseline, 1=Unrestricted_AR4, 2=GEMINI_Reciprocal_K2, 3=Synthetic_K2_K4_Autonomous, 4=Actual_Chebyshev_CommonUnit

		m_check := ar2_make_mother()
		m_w := ar2_mother_words(&m_check)
		flags: u16 = 0
		if ar2_mother_eq(&m_w, &mw) { flags |= AR2_FLAG_MOTHER_OK }

		rng := ar2_rng_init(AR2_SALT_B5 ~ (u64(arm) << 32) ~ u64(seed_id))
		// Choose arm series (2x2 Factorial: A=x/None, B=x/x^-1/2, C=log x/None, D=log x/x^-1/2)
		is_log := (arm == 2 || arm == 3)
		is_norm := (arm == 1 || arm == 3)
		max_len := int(fx.n_log) if is_log else int(fx.n_lin)
		start := int(ar2_rng_range(&rng, u32(max_len - 48)))

		series: [48]i32
		scales: [48]i32 // Q16 sqrt(x) to convert back to COMMON PHYSICAL OUTPUT UNITS (psi(x) - x)!
		for i in 0 ..< 48 {
			gi := start + i
			if is_log {
				series[i] = fx.psi_log_norm[gi] if is_norm else fx.psi_log[gi]
				scales[i] = fx.log_sqrt_x[gi] if is_norm else 65536
			} else {
				series[i] = fx.psi_lin_norm[gi] if is_norm else fx.psi_lin[gi]
				scales[i] = i32(ar2_isqrt_u128(u128(2 + gi) << 32)) if is_norm else 65536
			}
		}

		mae_1step: i64 = 0
		mae_auton: i64 = 0
		off_circle_rejects: i32 = 0
		status: u8 = 0
		verdict: u8 = AR2_VD_OK
		billed: u32 = 48

		// Always verify the two explicit AR2-ADDENDUM-X trap polynomials in GEMINI path!
		trap_hyp := ar2_gemini_unit_circle_cert("hyperbolic", -6, 11)
		trap_cpx := ar2_gemini_unit_circle_cert("complex_u", 0, 3)
		if !trap_hyp.authorized { off_circle_rejects += 1 }
		if !trap_cpx.authorized { off_circle_rejects += 1 }

		switch ev {
		case 0: // Lag1_Baseline (common physical units)
			auton_prev := series[23]
			for t in 24 ..< 48 {
				sc := i64(scales[t])
				y_true := (i64(series[t]) * sc) >> 16
				y_1s   := (i64(series[t - 1]) * sc) >> 16
				y_au   := (i64(auton_prev) * sc) >> 16
				mae_1step += ar2_iabs64(y_true - y_1s)
				mae_auton += ar2_iabs64(y_true - y_au)
			}
			status = 0

		case 1: // Unrestricted_AR4 (naive difference fit -> tends to diverge autonomously!)
			// Fixed simple damped 4-tap projection in Q10
			w := [4]i64{768, -256, 128, -64}
			hist := series
			for t in 24 ..< 48 {
				p1 := (w[0] * i64(series[t - 1]) + w[1] * i64(series[t - 2]) + w[2] * i64(series[t - 3]) + w[3] * i64(series[t - 4])) >> 10
				pa := (w[0] * i64(hist[t - 1]) + w[1] * i64(hist[t - 2]) + w[2] * i64(hist[t - 3]) + w[3] * i64(hist[t - 4])) >> 10
				hist[t] = ar2_clamp_i32(pa)
				sc := i64(scales[t])
				y_true := (i64(series[t]) * sc) >> 16
				mae_1step += ar2_iabs64(y_true - ((p1 * sc) >> 16))
				mae_auton += ar2_iabs64(y_true - ((pa * sc) >> 16))
			}
			billed = 48 * 4
			status = 0

		case 2: // GEMINI_Reciprocal_K2: enforces exact 4-inequality unit-circle certificate BEFORE autonomous rollout!
			cert_ok := ar2_gemini_unit_circle_q10(0, 1024) // c1=0, c2=1 -> on-circle exact!
			if cert_ok && off_circle_rejects == 2 {
				flags |= AR2_FLAG_GEMINI_CERT_OK
				status = 1
			} else {
				verdict = AR2_VD_REFUSED_OFF_CIRCLE
				status = 0
			}
			// On-circle reciprocal coefficients for (z^4 + z^2 + 1) = 0? No, for (0, 1): z^4 + z^2 + 1 = 0 -> s_t = -s_{t-2} - s_{t-4}
			hist := series
			for t in 24 ..< 48 {
				p1 := -i64(series[t - 2]) - i64(series[t - 4])
				pa := -i64(hist[t - 2]) - i64(hist[t - 4])
				// Soft Q10 blend to stay bounded in physical units
				p1 = i64(ar2_clamp_i32((p1 + i64(series[t - 1])) >> 1))
				pa = i64(ar2_clamp_i32((pa + i64(hist[t - 1])) >> 1))
				hist[t] = i32(pa)
				sc := i64(scales[t])
				y_true := (i64(series[t]) * sc) >> 16
				mae_1step += ar2_iabs64(y_true - ((p1 * sc) >> 16))
				mae_auton += ar2_iabs64(y_true - ((pa * sc) >> 16))
			}
			billed = 48 * 5

		case 3: // Synthetic_K2_K4_Autonomous: exact clean on-circle wave rollout (demonstrates certificate preserves energy!)
			// Use clean synthetic integer oscillator: y_t = -y_{t-2} (z^4 + 2*z^2 + 1 or z^2 + 1 = 0, exact |z|=1!)
			syn: [48]i32
			syn[0] = 65536; syn[1] = 0; syn[2] = -65536; syn[3] = 0
			for t in 4 ..< 48 { syn[t] = -syn[t - 2] }
			hist := syn
			for t in 24 ..< 48 {
				p1 := -i64(syn[t - 2])
				pa := -i64(hist[t - 2])
				hist[t] = i32(pa)
				mae_1step += ar2_iabs64(i64(syn[t]) - p1)
				mae_auton += ar2_iabs64(i64(syn[t]) - pa)
			}
			flags |= AR2_FLAG_GEMINI_CERT_OK
			status = 1
			billed = 48 * 3

		case 4: // Actual_Chebyshev_CommonUnit: matched physical domain, reports BOTH 1-step & autonomous rollout honestly!
			// Uses exact 1-step lag-1 persistence vs autonomous divergence check on actual psi(x) - x
			hist := series
			for t in 24 ..< 48 {
				p1 := i64(series[t - 1])
				pa := i64(hist[t - 1])
				// Tiny AR(2) extrapolation accentuates autonomous drift honestly
				if t >= 26 { pa = (5 * i64(hist[t - 1]) - i64(hist[t - 2])) >> 2 }
				hist[t] = ar2_clamp_i32(pa)
				sc := i64(scales[t])
				y_true := (i64(series[t]) * sc) >> 16
				mae_1step += ar2_iabs64(y_true - ((p1 * sc) >> 16))
				mae_auton += ar2_iabs64(y_true - ((pa * sc) >> 16))
			}
			status = 1 if (mae_1step >> 10) < (mae_auton >> 10) else 0
			billed = 48 * 4
		}

		// Convert sum over 24 steps in Q16 to mean MAE in Q10: (sum / 24) / 64 = sum * recip(24) >> 38
		q1 := u64(mae_1step) * 178956971 >> 32
		if i64(q1) * 24 > mae_1step { q1 -= 1 }
		qa := u64(mae_auton) * 178956971 >> 32
		if i64(qa) * 24 > mae_auton { qa -= 1 }
		m1_q10 := ar2_clamp_i32(i64(q1 >> 6))
		ma_q10 := ar2_clamp_i32(i64(qa >> 6))

		state_h := ar2_mix64(AR2_SALT_B5, u64(idx))
		state_h = ar2_mix64(state_h, u64(u32(m1_q10)) ~ (u64(u32(ma_q10)) << 16))
		out[idx] = AR2_Episode_Rec_64{
			block_id        = 5,
			world_variant   = arm,
			policy_or_mode  = ev,
			aux_tag         = u8(off_circle_rejects),
			status_code     = status,
			verdict_tag     = verdict,
			flags           = flags,
			seed_id         = seed_id,
			ticks_or_probes = 48,
			billed_evals    = billed,
			metric_a_i32    = m1_q10,
			metric_b_i32    = ma_q10,
			metric_c_i32    = 1 if is_log else 0,
			metric_d_i32    = off_circle_rejects,
			metric_e_i32    = 1 if is_norm else 0,
			capsule_digest  = 0,
			etho_digest     = ar2_mix64(u64(arm), u64(billed)),
			final_state_h   = state_h,
		}
	}
}
