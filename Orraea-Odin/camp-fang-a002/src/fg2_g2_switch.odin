package camp_fang_a002

// ============================================================================
// Block G2 · Switching-Geometry & Heavy-Tail Portfolio (57,344 eps).
//   G2A (40,960): 1,024 seeds x 4 curricula (Forward, Reversed, Shuffled, FastSwitch_Trap)
//                 x 10 policies (7 static rules + 3 online integer selectors).
//   G2B (16,384): Behind-the-glass modern opt ID (AdamW, Lion, RMSProp, Sophia_Clip).
// ============================================================================

import bus "../../victy/victy_bus"

// Phases: 0=Anisotropy(1000:1), 1=Curl_Saddle, 2=HeavyTail_50x, 3=Noisy_Nonconvex
fg2_g2a_eval :: proc "contextless" (phase: u8, th: [4]i64, noise: [4]i64, t: int, spike_sgn: i64) -> (loss_q10: i64, g: [4]i64) {
	switch phase {
	case 0: // 1000:1 Anisotropy (diagonal 1000, 100, 10, 1 -> scaled down by 16 for Q12 headroom!)
		c := [4]i64{64, 16, 4, 1}
		l: i128 = 0
		for j in 0 ..< 4 {
			l += i128(c[j]) * i128(th[j]) * i128(th[j])
			g[j] = c[j] * th[j]
		}
		loss_q10 = fg2_clamp_i64(i64(l >> 16), 0, 1 << 28)
		return
	case 1: // Curl_Saddle: rotational minimax field + tiny drift
		x0, y0, x1, y1 := th[0], th[1], th[2], th[3]
		loss_q10 = fg2_clamp_i64(i64((i128(x0)*i128(x0) + i128(y0)*i128(y0) + i128(x1)*i128(x1) + i128(y1)*i128(y1)) >> 15), 0, 1 << 28)
		g = {(x0 >> 3) + y0, -x0 + (y0 >> 3), (x1 >> 3) + y1, -x1 + (y1 >> 3)}
		return
	case 2: // HeavyTail_50x wrong-sign spikes every 4 steps!
		l: i128 = 0
		for j in 0 ..< 4 {
			l += i128(th[j]) * i128(th[j])
			g[j] = th[j]
			if t % 4 == 0 { g[j] += spike_sgn * (60000 if (j % 2 == 0) else -45000) }
		}
		loss_q10 = fg2_clamp_i64(i64(l >> 14), 0, 1 << 28)
		return
	}
	// Phase 3: Noisy_Nonconvex ripple
	l: i128 = 0
	for j in 0 ..< 4 {
		e := th[j]
		m := e % 4096; if m < 0 { m += 4096 }
		wd: i64 = 4 if m < 1024 else (-4 if m < 3072 else 4)
		l += ((i128(e) * i128(e)) >> 14)
		g[j] = (e >> 1) + wd * 1500 + noise[j]
	}
	loss_q10 = fg2_clamp_i64(i64(l >> 4), 0, 1 << 28)
	return
}

// Policies 0..6 static: R0_SGD, R1_Mom, R2_SignGD, R3_SignMom, R4_DyadicRayMom, R6_ExtraGrad, R8_WinsorMedianSign
// Policies 7..9 selectors: S0_Naive_1Tick, S1_Witness_Hyst, S2_Witness_Hyst_Clamp
fg2_g2a_run :: proc(curr: u8, pol: u8, seed_id: u32) -> (mean_loss: i32, switches: i32, blowups: i32, billed: u32, status: u8, dig: u64, fsh: u64) {
	rng := fg2_rng_init(FG2_SALT_G2 ~ 0x2A00_0000 ~ (u64(curr) << 24) ~ u64(seed_id))
	order: [4]u8
	switch curr {
	case 0: order = {0, 1, 2, 3} // Forward
	case 1: order = {3, 2, 1, 0} // Reversed
	case 2: // Shuffled deterministic per seed
		order = {0, 1, 2, 3}
		for i := 3; i > 0; i -= 1 {
			j := fg2_rng_range(&rng, i + 1)
			tmp := order[i]; order[i] = order[j]; order[j] = tmp
		}
	case: order = {0, 1, 2, 3} // FastSwitch_Adversarial_Trap (flips every 3 ticks!)
	}
	th: [4]i64
	for j in 0 ..< 4 { th[j] = i64(fg2_rng_range(&rng, 6000) - 3000) }
	spike_sgn: i64 = 1 if (seed_id & 1) == 0 else -1

	m: [4]i64; v: [4]i64; g_hist: [3][4]i64
	cur_rule: u8 = 2 // start safe at R2_SignGD
	cand_rule: u8 = 2
	cand_streak := 0
	hold_cd := 0
	loss_acc: i64 = 0
	T :: 64
	dig = 0xCBF2_9CE4_8422_2325

	for t in 0 ..< T {
		ph := order[(t / 3) & 3] if curr == 3 else order[(t / 16) & 3]
		noise: [4]i64
		if ph == 3 {
			for j in 0 ..< 4 { noise[j] = i64(fg2_rng_range(&rng, 3000) - 1500) }
		}
		loss, g := fg2_g2a_eval(ph, th, noise, t, spike_sgn)
		billed += 1
		// Track short 3-step gradient history for Winsor/median
		g_hist[t % 3] = g

		// Online causal integer witnesses (ZERO phase labels!)
		gmax: i64 = 0; gmin: i64 = 1 << 40; gabs_sum: i64 = 0
		for j in 0 ..< 4 {
			ag := fg2_iabs64(g[j])
			gabs_sum += ag
			if ag > gmax { gmax = ag }
			if ag < gmin { gmin = ag }
		}
		active_rule := pol
		if pol >= 7 {
			// Compute cheap curl probe only every 4 ticks for selectors
			cw: i64 = 0
			if t % 4 == 0 {
				p_dx := th; p_dx[0] += 512
				p_dy := th; p_dy[1] += 512
				_, fx := fg2_g2a_eval(ph, p_dx, noise, t, spike_sgn)
				_, fy := fg2_g2a_eval(ph, p_dy, noise, t, spike_sgn)
				billed += 2
				cw = fg2_iabs64((fy[0] - g[0]) - (fx[1] - g[1]))
			}
			// Pick desired specialist rule from raw integer witnesses only!
			want: u8 = 4 // default R4_DyadicRayMom
			if gmax > 25000 { want = 6 }         // HeavyTail spike -> R8_WinsorMedianSign!
			else if cw > 600 { want = 5 }        // Rotational curl -> R6_ExtraGrad!
			else if gmax > (gmin + 1) * 16 { want = 2 } // High anisotropy -> R2_SignGD!

			if pol == 7 { // S0_Naive_1Tick (thrashes instantaneously!)
				if want != cur_rule { switches += 1; cur_rule = want }
			} else if pol == 8 { // S1_Witness_Hysteresis (needs 3 consecutive confirmations)
				if want == cand_rule { cand_streak += 1 }
				else { cand_rule = want; cand_streak = 1 }
				if cand_streak >= 3 && cand_rule != cur_rule { switches += 1; cur_rule = cand_rule }
			} else { // S2_Witness_Hyst_Clamp (hysteresis + refractory hold=6 + immediate spike clamp)
				if hold_cd > 0 { hold_cd -= 1 }
				if want == 6 && cur_rule != 6 {
					switches += 1; cur_rule = 6; hold_cd = 6; cand_streak = 0
				} else if hold_cd == 0 {
					if want == cand_rule { cand_streak += 1 }
					else { cand_rule = want; cand_streak = 1 }
					if cand_streak >= 3 && cand_rule != cur_rule {
						switches += 1; cur_rule = cand_rule; hold_cd = 6
					}
				}
			}
			active_rule = cur_rule
		}

		step: [4]i64
		switch active_rule {
		case 0: // R0_IntSGD
			for j in 0 ..< 4 { step[j] = -fg2_clamp_i64((g[j] * 60) >> 12, -3000, 3000) }
		case 1: // R1_IntMom
			for j in 0 ..< 4 {
				m[j] = (m[j] * 17) / 20 + g[j]
				step[j] = -fg2_clamp_i64((m[j] * 35) >> 12, -3000, 3000)
			}
		case 2: // R2_SignGD
			for j in 0 ..< 4 { step[j] = -fg2_isign(g[j]) * 260 }
		case 3: // R3_SignMom
			for j in 0 ..< 4 {
				m[j] = m[j] - (m[j] >> 2) + g[j]
				step[j] = -fg2_isign(m[j]) * 240
			}
		case 4: // R4_DyadicRayMom
			for j in 0 ..< 4 {
				m[j] = m[j] - (m[j] >> 3) + (g[j] >> 3)
				g2 := u128(i128(fg2_clamp_i64(g[j], -1 << 20, 1 << 20)) * i128(fg2_clamp_i64(g[j], -1 << 20, 1 << 20)))
				vj := u128(v[j]); vj = vj - (vj >> 5) + (g2 >> 8)
				if vj > u128(1 << 44) { vj = u128(1 << 44) }
				v[j] = i64(vj)
				den := i64(fg2_isqrt_u128(u128(v[j]) << 8)) + 256
				step[j] = fg2_clamp_i64(-(m[j] * 380) / den, -2500, 2500)
			}
		case 5: // R6_ExtraGrad (2 field evals)
			mid: [4]i64
			for j in 0 ..< 4 { mid[j] = th[j] - fg2_clamp_i64((g[j] * 500) >> 12, -3000, 3000) }
			_, gm := fg2_g2a_eval(ph, mid, noise, t, spike_sgn)
			billed += 1
			for j in 0 ..< 4 { step[j] = -fg2_clamp_i64((gm[j] * 500) >> 12, -2500, 2500) }
		case: // 6: R8_WinsorMedianSign (median of last 3 grads per coord -> kills 50x outlier spikes!)
			for j in 0 ..< 4 {
				a, b, c := g_hist[0][j], g_hist[1][j], g_hist[2][j]
				// Exact branchless 3-element median
				med := b
				if (a >= b && a <= c) || (a <= b && a >= c) { med = a }
				else if (c >= a && c <= b) || (c <= a && c >= b) { med = c }
				step[j] = -fg2_isign(med) * 250
			}
		}
		for j in 0 ..< 4 {
			th[j] = fg2_clamp_i64(th[j] + step[j], -1 << 18, 1 << 18)
			if fg2_iabs64(th[j]) > 20000 { blowups += 1 }
		}
		if t >= 16 { loss_acc += loss }
		dig = fg2_mix64(dig, u64(u32(t)) | (u64(u32(loss)) << 32))
	}
	mean_loss = fg2_clamp_i32(loss_acc / (T - 16))
	status = 2 if blowups > 8 else (1 if mean_loss <= 600 else 0)
	fsh = fg2_mix64(u64(u32(th[0])) | (u64(u32(th[1])) << 32), u64(u32(th[2])) | (u64(u32(th[3])) << 32))
	return
}

// G2B: Blind modern optimizer ID over {0:AdamW, 1:Lion, 2:RMSProp, 3:Sophia_Clip}
// Pure integer structural signatures (ZERO labels!):
//   Lion: strict constant |d_j| across ALL coords & steps (zero MAD on |d_j|)!
//   RMSProp: zero first-moment lag (sign(d_j) == -sign(g_j) on EVERY step even after sign flip)!
//   AdamW: theta-proportional decoupled weight decay residual & smooth momentum
//   Sophia_Clip: momentum with discrete clipping plateau at +/- lr AND non-constant interior magnitudes!
fg2_g2b_identify :: proc "contextless" (fx: ^FG2_Fixture, trace_idx: int) -> (pred: u8, sig_a: i32, sig_b: i32) {
	sign_mismatch_vs_g := 0
	nz_cnt := 0
	// Step-wise scale-free structural stats (ZERO hardcoded lr constants!)
	max_abs_d: i64 = 0; min_abs_d: i64 = 1 << 40
	top_hits := 0
	for t in 2 ..< 24 {
		st := fg2_fx_step(fx, trace_idx, t)
		for j in 0 ..< 4 {
			d := i64(st.dtheta[j]); g := i64(st.grad[j])
			ad := fg2_iabs64(d)
			if ad > 0 {
				nz_cnt += 1
				if ad > max_abs_d { max_abs_d = ad; top_hits = 1 }
				else if fg2_iabs64(ad - max_abs_d) <= 4 { top_hits += 1 }
				if ad < min_abs_d { min_abs_d = ad }
			}
			if g != 0 && d != 0 && fg2_isign(d) != -fg2_isign(g) {
				sign_mismatch_vs_g += 1
			}
		}
	}
	spread := max_abs_d - min_abs_d
	if max_abs_d == 0 { spread = 0 }
	sig_a = fg2_clamp_i32(spread)
	sig_b = i32(sign_mismatch_vs_g)

	// Scale-free structural classification:
	if nz_cnt > 0 && spread <= 4 {
		pred = 1 // Lion (strictly constant |d| across all coords & steps!)
	} else if sign_mismatch_vs_g == 0 {
		pred = 2 // RMSProp (zero first-moment sign lag vs -g!)
	} else if top_hits >= 4 && spread > 4 {
		pred = 3 // Sophia_Clip (repeated flat clipping plateau + non-constant interior!)
	} else {
		pred = 0 // AdamW (smooth moment + weight decay, unclipped)
	}
	return
}

FG2_G2_Ctx :: struct {
	fx   : ^FG2_Fixture,
	mm_v : bus.Mother_Constitutional_State,
}

@(private)
fg2_g2_range :: proc(out: []FG2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^FG2_G2_Ctx)(ctx_ptr)
	m_anc := fg2_mother_words(&ctx.mm_v)
	for idx in lo ..< hi {
		mp := fg2_mother_words(&ctx.mm_v)
		fl: u16 = FG2_FLAG_MOTHER_OK if fg2_mother_eq(&mp, &m_anc) else 0
		if idx < FG2_G2A_COUNT {
			pol := u8(idx % 10)
			t1 := idx / 10
			curr := u8(t1 & 3)
			sid := u32(t1 >> 2)
			mloss, sw, bu, bil, st, dg, fsh := fg2_g2a_run(curr, pol, sid)
			if bu > 0 { fl |= FG2_FLAG_BLOWUP }
			if st == 1 { fl |= FG2_FLAG_EXACT }
			out[idx] = FG2_Episode_Rec_64{
				block_id = 2, world_or_alg = curr, policy_or_mode = pol, aux_tag = 0, // 0=G2A
				status_code = st, stolen_id = pol, flags = fl, seed_id = sid,
				ticks_or_probes = 64, billed_ops = bil,
				metric_a_q10 = mloss, metric_b_q10 = 0, metric_c_i32 = sw, metric_d_i32 = bu,
				etho_digest = dg, final_state_h = fsh,
			}
		} else {
			j := idx - FG2_G2A_COUNT
			fx_idx := FG2_G1A_COUNT + j
			pred, sa, sb := fg2_g2b_identify(ctx.fx, fx_idx)
			out[idx] = FG2_Episode_Rec_64{
				block_id = 2, world_or_alg = u8((j % 16) / 4), policy_or_mode = 1, // 1=G2B
				aux_tag = u8(j & 3), status_code = 1, stolen_id = pred, flags = fl,
				seed_id = u32(j / 16), ticks_or_probes = 24, billed_ops = 24,
				metric_a_q10 = sa, metric_b_q10 = sb,
				etho_digest = fg2_mix64(u64(j), u64(pred)), final_state_h = u64(pred),
			}
		}
	}
}

fg2_run_g2 :: proc(out: []FG2_Episode_Rec_64, fx: ^FG2_Fixture, n_threads: int) {
	ctx := FG2_G2_Ctx{fx = fx, mm_v = fg2_make_mother()}
	fg2_run_parallel(out, n_threads, &ctx, fg2_g2_range)
}

fg2_build_g2_capsule :: proc() -> (cap: FG2_Capsule_64) {
	cap.magic = 0x3247_4E54 // "TNG2"
	cap.version = 1; cap.block_id = 2; cap.kind_id = 9 // S2_Witness_Hyst_Clamp
	bus.victy_put_u32(cap.payload[:], 0, 25000) // spike clamp threshold
	bus.victy_put_u32(cap.payload[:], 4, 600)   // curl threshold
	bus.victy_put_u32(cap.payload[:], 8, 3)     // hysteresis streak
	bus.victy_put_u32(cap.payload[:], 12, 6)    // refractory hold ticks
	cap.lineage_tag = 0x544E_4732_0000_0001
	fg2_seal_capsule(&cap)
	return cap
}
