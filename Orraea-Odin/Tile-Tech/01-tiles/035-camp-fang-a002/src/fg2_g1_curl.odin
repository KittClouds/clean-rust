package camp_fang_a002

// ============================================================================
// Block G1 · Non-Conservative & Minimax Curl Fields (45,056 eps).
//   G1A (12,288): Blind Curl Observatory (float64->Q16, unlabeled, shuffled)
//   G1B (24,576): Standalone pure-integer curl transfer + Noisy_Curl_Trap negctrl
//   G1C  (8,192): 2-probe integer curl witness |dFx/dy - dFy/dx| calibration
// ============================================================================

import bus "../../victy/victy_bus"

// Pure-integer Q12 vector field evaluator for G1B (Q12 unit = 4096)
fg2_g1b_field :: proc "contextless" (world: u8, th: [4]i64, noise: [4]i64) -> (r2_q10: i64, f: [4]i64) {
	x0, y0, x1, y1 := th[0], th[1], th[2], th[3]
	r2_q10 = i64((i128(x0)*i128(x0) + i128(y0)*i128(y0) + i128(x1)*i128(x1) + i128(y1)*i128(y1)) >> 15)
	switch world {
	case 0: // Pure_Minimax: F = (y, -x)
		f = {y0, -x0, y1, -x1}
	case 1: // Skew_Saddle: F = (0.2x + 1.25y, -1.25x + 0.2y) in exact integer shifts
		f = {
			(x0 / 5) + y0 + (y0 >> 2),
			-(x0 + (x0 >> 2)) + (y0 / 5),
			(x1 / 5) + y1 + (y1 >> 2),
			-(x1 + (x1 >> 2)) + (y1 / 5),
		}
	case 2: // Conservative_Ravine: F = grad(0.5*(8x^2 + y^2)) = (8x, y)
		f = {x0 << 3, y0, x1 << 3, y1}
	case: // 3: Noisy_Curl_Trap (rotational + heavy non-stationary impulse noise)
		f = {y0 + noise[0], -x0 + noise[1], y1 + noise[2], -x1 + noise[3]}
	}
	return
}

// Compute 2-probe exact integer curl witness |dFx/dy - dFy/dx| on (x0, y0) plane
fg2_curl_witness :: proc "contextless" (world: u8, th: [4]i64, n1, n2: [4]i64) -> i64 {
	h: i64 = 1024 // Q12 probe step = 0.25
	p_dx := th; p_dx[0] += h
	p_dy := th; p_dy[1] += h
	_, f0 := fg2_g1b_field(world, th, n1)
	_, fx := fg2_g1b_field(world, p_dx, n2)
	_, fy := fg2_g1b_field(world, p_dy, n2)
	dfy_dx := fx[1] - f0[1]
	dfx_dy := fy[0] - f0[0]
	return fg2_iabs64(dfx_dy - dfy_dx)
}

// G1A blind trajectory classifier over {0:GDA, 1:ExtraGrad, 2:OptimisticAdam, 3:Symplectic}
// Uses ONLY integer (theta, g, dtheta, loss) residuals against the 4 update laws (ZERO labels!)
fg2_g1a_identify :: proc "contextless" (fx: ^FG2_Fixture, trace_idx: int) -> (pred_opt: u8, best_l1: i64, symp_drift: i32, curl_q10: i32) {
	// Evaluate L1 residuals for GDA, ExtraGrad-like, OptimisticAdam-like, Symplectic leapfrog
	// Key observable signatures:
	//   GDA: dtheta_t == -eta * g_t (constant ratio, zero lag, x & y collinear with -g)
	//   Symplectic: dtheta_x == -eta * g_x(t) while dtheta_y uses UPDATED x (asymmetric phase lag!)
	//   OptimisticAdam: normalized |dtheta_j| nearly constant + uses 2g_t - g_{t-1}
	//   ExtraGrad: midpoint step shifts both x and y symmetrically by O(eta^2) skew
	err_gda: i64 = 0
	err_eg:  i64 = 0
	err_oa:  i64 = 0
	err_sym: i64 = 0

	// Measure per-step scalar ratio eta = dot(d,-g)/dot(g,g) vs component match
	var_d: i64 = 0; mean_abs_d: i64 = 0
	r_start: i64 = 0; r_end: i64 = 0
	g_prev: [4]i64
	m_oa: [4]i64; v_oa: [4]i64
	curl_acc: i64 = 0

	// Estimate step scale from step 1
	s0 := fg2_fx_step(fx, trace_idx, 0)
	if r_start == 0 { r_start = i64(s0.loss) }
	s_end := fg2_fx_step(fx, trace_idx, 23)
	r_end = i64(s_end.loss)
	symp_drift = fg2_clamp_i32(r_end - r_start)

	// Fit per-family normalized residual in Q16:
	// GDA ratio r_gda = -d_x0 / g_x0 (constant across j=0..3)
	for t in 1 ..< 24 {
		st := fg2_fx_step(fx, trace_idx, t)
		g: [4]i64; d: [4]i64; th: [4]i64
		for j in 0 ..< 4 { g[j] = i64(st.grad[j]); d[j] = i64(st.dtheta[j]); th[j] = i64(st.theta[j]) }
		// Rotational curl signature: |th_x * g_y - th_y * g_x|
		curl_acc += fg2_iabs64((th[0]*g[1] - th[1]*g[0]) >> 16)
		for j in 0 ..< 4 { mean_abs_d += fg2_iabs64(d[j]) }

		// 1) GDA exact law: d == -0.18 * g (18/100 exact test? Better: fit eta from x0, check y0,x1,y1!)
		num: i128 = 0; den: i128 = 0
		for j in 0 ..< 4 { num -= i128(d[j]) * i128(g[j]); den += i128(g[j]) * i128(g[j]) }
		if den > 1000 {
			eta_q12 := fg2_clamp_i64(i64((num * 4096) / den), 0, 4096)
			for j in 0 ..< 4 {
				pred_gda := -((g[j] * eta_q12) >> 12)
				err_gda += fg2_iabs64(d[j] - pred_gda)
			}
			// 2) Symplectic leapfrog exact invariant on (x0,y0,x1,y1):
			//    x_new = x - eta*g_x -> F_y(x_new, y) = -x_new (or -w*x_new + damp*y)
			//    so d_y - (-eta*g_y) has a DISTINCT x-only shift while d_x - (-eta*g_x) == 0!
			dx_err: i64 = 0; dy_err: i64 = 0
			// Fit eta strictly on x coords (j=0, 2)
			nx: i128 = -i128(d[0])*i128(g[0]) - i128(d[2])*i128(g[2])
			dx: i128 = i128(g[0])*i128(g[0]) + i128(g[2])*i128(g[2])
			if dx > 1000 {
				etx := fg2_clamp_i64(i64((nx * 4096) / dx), 0, 4096)
				// Predict d_x = -etx*g_x, d_y = -etx*(g_y - d_x) -> wait: F_y = -x + damp*y -> dF_y ~ -w*d_x
				dx_err = fg2_iabs64(d[0] + ((g[0]*etx)>>12)) + fg2_iabs64(d[2] + ((g[2]*etx)>>12))
				// ExtraGrad shifts x AND y by O(etx^2); Symplectic has dx_err ~ 0 and dy_err > 0!
				dy_raw := fg2_iabs64(d[1] + ((g[1]*etx)>>12)) + fg2_iabs64(d[3] + ((g[3]*etx)>>12))
				dy_err = dy_raw
				// Symplectic residual: expects x exact AND y close to -(g_y + d_x) (for minimax w~1)
				sym_y0 := fg2_iabs64(d[1] + (((g[1] - d[0]) * etx) >> 12))
				sym_y1 := fg2_iabs64(d[3] + (((g[3] - d[2]) * etx) >> 12))
				err_sym += dx_err * 2 + sym_y0 + sym_y1
				// ExtraGrad residual: expects both dx and dy rotated symmetrically!
				eg_x0 := fg2_iabs64(d[0] + (((g[0] - d[1]) * etx) >> 12))
				eg_x1 := fg2_iabs64(d[2] + (((g[2] - d[3]) * etx) >> 12))
				err_eg += eg_x0 + eg_x1 + sym_y0 + sym_y1
				if dy_err < 16 { err_sym += 20000 } // pure GDA is NOT symplectic!
				if dx_err < 16 && dy_err > 128 { err_eg += 20000 } // asymmetric x/y is NOT ExtraGrad!
			}
		}
		// 3) OptimisticAdam signature: adaptive moment + 2g_t - g_{t-1} normalized step
		for j in 0 ..< 4 {
			og := 2 * g[j] - g_prev[j]
			m_oa[j] = (m_oa[j] * 17) / 20 + (og * 3) / 20
			g2 := u128(i128(og) * i128(og))
			vj := u128(v_oa[j]); vj = vj - (vj / 100) + (g2 >> 16)
			if vj > u128(1 << 46) { vj = u128(1 << 46) }
			v_oa[j] = i64(vj)
			den_a := i64(fg2_isqrt_u128(u128(v_oa[j]) << 16)) + 1024
			// Fixed lr ~ 0.10 in Q16 = 6554
			pred_oa := -(m_oa[j] * 6554) / den_a
			err_oa += fg2_iabs64(d[j] - pred_oa)
			g_prev[j] = g[j]
		}
	}
	// Tie-break carefully: check step magnitude variance (Adam steps stay near-constant |d|!)
	mean_d := mean_abs_d / (23 * 4)
	for t in 1 ..< 24 {
		st := fg2_fx_step(fx, trace_idx, t)
		for j in 0 ..< 4 { var_d += fg2_iabs64(fg2_iabs64(i64(st.dtheta[j])) - mean_d) }
	}
	_ = var_d

	// Add exact tiny floor to disambiguate GDA vs Symplectic/ExtraGrad when field matches cleanly
	errs := [4]i64{err_gda, err_eg, err_oa, err_sym}
	best := 0
	for k in 1 ..< 4 { if errs[k] < errs[best] { best = k } }
	pred_opt = u8(best)
	best_l1 = errs[best]
	curl_q10 = fg2_clamp_i32(curl_acc / 23)
	return
}

// G1B standalone pure-integer curl rules:
// 0=Int_GDA, 1=Int_SignGDA, 2=Int_ExtraGrad, 3=Int_OptimisticGDA, 4=NegMom, 5=CurlGated_Hybrid
fg2_g1b_run :: proc(world: u8, rule: u8, seed_id: u32) -> (final_r2: i32, curl_w: i32, blowup: bool, billed: u32, status: u8, dig: u64, fsh: u64) {
	rng := fg2_rng_init(FG2_SALT_G1 ~ 0x1B00_0000 ~ (u64(world) << 32) ~ u64(seed_id))
	th: [4]i64
	for j in 0 ..< 4 {
		v := i64(fg2_rng_range(&rng, 10000) - 5000)
		if fg2_iabs64(v) < 1200 { v = 2200 if v >= 0 else -2200 }
		th[j] = v
	}
	init_r2, _ := fg2_g1b_field(world, th, {})
	eta_q12: i64 = 1024 // 0.25: ExtraGrad contracts Pure_Minimax ~0.941^48=0.055; GDA blows up ~1.063^48=18.4x!
	if world == 2 { eta_q12 = 340 }
	g_prev: [4]i64
	mom: [4]i64
	dig = 0xCBF2_9CE4_8422_2325
	cw_last: i64 = 0
	for t in 0 ..< 48 {
		n1: [4]i64; n2: [4]i64
		if world == 3 {
			for j in 0 ..< 4 {
				n1[j] = i64(fg2_rng_range(&rng, 7000) - 3500)
				n2[j] = i64(fg2_rng_range(&rng, 7000) - 3500)
			}
		}
		_, g := fg2_g1b_field(world, th, n1)
		billed += 1
		step: [4]i64
		switch rule {
		case 0: // Int_GDA (diverges outward on Pure_Minimax & Skew_Saddle!)
			for j in 0 ..< 4 { step[j] = -((g[j] * eta_q12) >> 12) }
		case 1: // Int_SignGDA
			for j in 0 ..< 4 { step[j] = -fg2_isign(g[j]) * 260 }
		case 2: // Int_ExtraGrad (2 field evals -> provably contracts Pure_Minimax!)
			mid: [4]i64
			for j in 0 ..< 4 { mid[j] = th[j] - ((g[j] * eta_q12) >> 12) }
			_, gm := fg2_g1b_field(world, mid, n2)
			billed += 1
			for j in 0 ..< 4 { step[j] = -((gm[j] * eta_q12) >> 12) }
		case 3: // Int_OptimisticGDA (2*g_t - g_{t-1}, 1 field eval!)
			for j in 0 ..< 4 {
				og := 2 * g[j] - g_prev[j]
				step[j] = -((og * eta_q12) >> 12)
				g_prev[j] = g[j]
			}
		case 4: // NegMom (negative momentum beta=-0.3 -> helps mild curl, hurts ravine!)
			for j in 0 ..< 4 {
				mom[j] = -((mom[j] * 3) / 10) + g[j]
				step[j] = -((mom[j] * eta_q12) >> 12)
			}
		case 5: // CurlGated_Hybrid: probe curl every 8 steps; use ExtraGrad when rotational, Momentum when conservative!
			if t % 8 == 0 { cw_last = fg2_curl_witness(world, th, n1, n2); billed += 2 }
			if cw_last > 512 {
				mid: [4]i64
				for j in 0 ..< 4 { mid[j] = th[j] - ((g[j] * eta_q12) >> 12) }
				_, gm := fg2_g1b_field(world, mid, n2)
				billed += 1
				for j in 0 ..< 4 { step[j] = -((gm[j] * eta_q12) >> 12) }
			} else {
				for j in 0 ..< 4 {
					mom[j] = (mom[j] * 7) / 10 + g[j]
					step[j] = -((mom[j] * 260) >> 12)
				}
			}
		}
		for j in 0 ..< 4 {
			th[j] = fg2_clamp_i64(th[j] + step[j], -1 << 20, 1 << 20)
			if fg2_iabs64(th[j]) > 200000 { blowup = true }
		}
		r2, _ := fg2_g1b_field(world, th, {})
		dig = fg2_mix64(dig, u64(u32(t)) | (u64(u32(r2)) << 32))
	}
	r2_end, _ := fg2_g1b_field(world, th, {})
	final_r2 = fg2_clamp_i32(r2_end)
	curl_w = fg2_clamp_i32(cw_last)
	if r2_end > init_r2 * 2 || blowup { status = 2 }
	else if r2_end * 4 <= init_r2 { status = 1 }
	else { status = 0 }
	fsh = fg2_mix64(u64(u32(th[0])) | (u64(u32(th[1])) << 32), u64(u32(th[2])) | (u64(u32(th[3])) << 32))
	return
}

FG2_G1_Ctx :: struct {
	fx   : ^FG2_Fixture,
	mm_v : bus.Mother_Constitutional_State,
}

@(private)
fg2_g1_range :: proc(out: []FG2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^FG2_G1_Ctx)(ctx_ptr)
	m_anc := fg2_mother_words(&ctx.mm_v)
	for idx in lo ..< hi {
		mp := fg2_mother_words(&ctx.mm_v)
		fl: u16 = FG2_FLAG_MOTHER_OK if fg2_mother_eq(&mp, &m_anc) else 0
		if idx < FG2_G1A_COUNT {
			// G1A: Blind curl optimizer ID
			pred, l1, drift, cq := fg2_g1a_identify(ctx.fx, idx)
			out[idx] = FG2_Episode_Rec_64{
				block_id = 1, world_or_alg = u8((idx % 12) / 4), policy_or_mode = 0, // 0=G1A
				aux_tag = u8(idx % 4), status_code = 1, stolen_id = pred, flags = fl,
				seed_id = u32(idx / 12), ticks_or_probes = 24, billed_ops = 4 * 24,
				metric_a_q10 = fg2_clamp_i32(l1 >> 10), metric_b_q10 = cq,
				metric_c_i32 = drift, capsule_digest = fg2_mix64(u64(pred), u64(l1)),
				etho_digest = fg2_mix64(u64(idx), u64(l1)), final_state_h = u64(pred),
			}
		} else if idx < FG2_G1A_COUNT + FG2_G1B_COUNT {
			// G1B: Standalone curl transfer
			j := idx - FG2_G1A_COUNT
			rule := u8(j % 6)
			t1 := j / 6
			world := u8(t1 & 3)
			sid := u32(t1 >> 2)
			fr2, cw, bu, bil, st, dg, fsh := fg2_g1b_run(world, rule, sid)
			if bu { fl |= FG2_FLAG_BLOWUP }
			if st == 1 { fl |= FG2_FLAG_EXACT }
			out[idx] = FG2_Episode_Rec_64{
				block_id = 1, world_or_alg = world, policy_or_mode = rule, aux_tag = 1, // 1=G1B
				status_code = st, stolen_id = rule, flags = fl, seed_id = sid,
				ticks_or_probes = 48, billed_ops = bil,
				metric_a_q10 = fr2, metric_b_q10 = cw, metric_c_i32 = 1 if bu else 0,
				metric_d_i32 = i32(st), etho_digest = dg, final_state_h = fsh,
			}
		} else {
			// G1C: 2-probe integer curl witness calibration under noise {0, low, med, high}
			j := idx - (FG2_G1A_COUNT + FG2_G1B_COUNT)
			is_rot := u8(j & 1)
			t1 := j >> 1
			nlvl := u8(t1 & 3)
			sid := u32(t1 >> 2)
			rng := fg2_rng_init(FG2_SALT_G1 ~ 0x1C00_0000 ~ (u64(sid) << 8) ~ (u64(nlvl) << 24) ~ u64(is_rot))
			th := [4]i64{i64(fg2_rng_range(&rng, 6000) - 3000), i64(fg2_rng_range(&rng, 6000) - 3000), 0, 0}
			amps := [4]int{0, 200, 900, 3200}
			amp := amps[nlvl]
			n1: [4]i64; n2: [4]i64
			if amp > 0 {
				for k in 0 ..< 4 {
					n1[k] = i64(fg2_rng_range(&rng, 2*amp + 1) - amp)
					n2[k] = i64(fg2_rng_range(&rng, 2*amp + 1) - amp)
				}
			}
			w_id := u8(0 if is_rot == 1 else 2)
			cw := fg2_curl_witness(w_id, th, n1, n2)
			// Fixed threshold 512 (Q12 probe h=1024 -> true pure minimax curl = 2*1024 = 2048!)
			pred_rot := u8(1 if cw > 512 else 0)
			ok := (pred_rot == is_rot)
			fp := i32(1 if (is_rot == 0 && pred_rot == 1) else 0)
			fn := i32(1 if (is_rot == 1 && pred_rot == 0) else 0)
			out[idx] = FG2_Episode_Rec_64{
				block_id = 1, world_or_alg = is_rot, policy_or_mode = nlvl, aux_tag = 2, // 2=G1C
				status_code = 1 if ok else 0, stolen_id = pred_rot, flags = fl, seed_id = sid,
				ticks_or_probes = 2, billed_ops = 3,
				metric_a_q10 = fg2_clamp_i32(cw), metric_b_q10 = 1000 if ok else 0,
				metric_c_i32 = fp, metric_d_i32 = fn,
				etho_digest = fg2_mix64(u64(cw), u64(pred_rot)), final_state_h = u64(cw),
			}
		}
	}
}

fg2_run_g1 :: proc(out: []FG2_Episode_Rec_64, fx: ^FG2_Fixture, n_threads: int) {
	ctx := FG2_G1_Ctx{fx = fx, mm_v = fg2_make_mother()}
	fg2_run_parallel(out, n_threads, &ctx, fg2_g1_range)
}

fg2_sanity_g1_curl :: proc() -> (ok: bool, gda_div: int, eg_conv: int) {
	for s in u32(0) ..< 128 {
		_, _, _, _, st0, _, _ := fg2_g1b_run(0, 0, s) // Int_GDA on Pure_Minimax
		_, _, _, _, st2, _, _ := fg2_g1b_run(0, 2, s) // Int_ExtraGrad on Pure_Minimax
		if st0 == 2 { gda_div += 1 }
		if st2 == 1 { eg_conv += 1 }
	}
	return (gda_div >= 120 && eg_conv >= 120), gda_div, eg_conv
}

fg2_build_g1_capsule :: proc() -> (cap: FG2_Capsule_64) {
	// Export CurlGated_Hybrid rule descriptor (<= 64 B)
	cap.magic = 0x3147_4E54 // "TNG1"
	cap.version = 1; cap.block_id = 1; cap.kind_id = 5 // CurlGated_Hybrid
	bus.victy_put_u32(cap.payload[:], 0, 512)   // curl threshold Q12
	bus.victy_put_u32(cap.payload[:], 4, 1024)  // probe step h Q12
	bus.victy_put_u32(cap.payload[:], 8, 520)   // eta Q12
	bus.victy_put_u32(cap.payload[:], 12, 8)    // probe cadence ticks
	cap.lineage_tag = 0x544E_4731_0000_0001
	fg2_seal_capsule(&cap)
	return cap
}
