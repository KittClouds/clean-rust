package folded_ocellus_v2

import "base:intrinsics"
import "core:math/bits"
import "core:simd"
import ar "../../eye_arith"

// Blade 1 · Two-Speed Exact Core (64 B hot state + lazy Exact_Side_Pool for [10]u64).

POW2_40           :: f64(1099511627776.0) // 2^40
SPIKE_RATIO_LIMIT :: POW2_40

pow2_f64 :: #force_inline proc "contextless" (exp: int) -> f64 {
	return transmute(f64)(u64(1023 + exp) << 52)
}

SUBNORMAL_GUARD := pow2_f64(-120)
DD_UNIT_ROUND   := pow2_f64(-53)
DD_ERR_FACTOR   := pow2_f64(-102)
POW2_NEG_50     := pow2_f64(-50)
POW2_NEG_52     := pow2_f64(-52)
POW2_NEG_96     := pow2_f64(-96)
POW2_NEG_149    := pow2_f64(-149)

two_sum_scalar :: #force_inline proc "contextless" (a, b: f64) -> (s, e: f64) {
	s = a + b
	bb := s - a
	e = (a - (s - bb)) + (b - bb)
	return
}

two_prod_fma_scalar :: #force_inline proc "contextless" (a, b: f64) -> (p, e: f64) {
	p = a * b
	e = intrinsics.fused_mul_add(a, b, -p)
	return
}

two_sum_v4 :: #force_inline proc "contextless" (a, b: #simd[4]f64) -> (s, e: #simd[4]f64) {
	s = a + b
	bb := s - a
	e = (a - (s - bb)) + (b - bb)
	return
}

two_prod_fma_v4 :: #force_inline proc "contextless" (a, b: #simd[4]f64) -> (p, e: #simd[4]f64) {
	p = a * b
	e = simd.fma(a, b, -p)
	return
}

f32_bits_finite :: #force_inline proc "contextless" (b: u32) -> bool {
	return ((b >> 23) & 0xFF) != 0xFF
}

@(private="file")
add_f64_exact_to_carry_save :: proc "contextless" (acc: ^ar.Carry_Save_640, val: f64) -> bool {
	if val == 0.0 {
		return true
	}
	u := transmute(u64)val
	neg := (u >> 63) != 0
	exp_raw := int((u >> 52) & 0x7FF)
	frac := u & 0x000F_FFFF_FFFF_FFFF
	if exp_raw == 0x7FF {
		return false
	}
	sig: u64
	unbiased_exp: int
	if exp_raw == 0 {
		sig = frac
		unbiased_exp = -1022 - 52
	} else {
		sig = (u64(1) << 52) | frac
		unbiased_exp = exp_raw - 1023 - 52
	}
	tz := int(bits.trailing_zeros(sig))
	sig >>= u64(tz)
	shift_from_298 := unbiased_exp + tz + 298
	if shift_from_298 < 0 {
		return false
	}
	dst := &acc.pos
	if neg {
		dst = &acc.neg
	}
	return ar.add_product_to(dst, sig, u32(shift_from_298))
}

dd_to_fixed640_exact :: proc "contextless" (dd_hi, dd_lo: f64) -> (ar.Fixed_640, bool) {
	acc: ar.Carry_Save_640
	if !add_f64_exact_to_carry_save(&acc, dd_hi) {
		return {}, false
	}
	if !add_f64_exact_to_carry_save(&acc, dd_lo) {
		return {}, false
	}
	res, err := ar.finalize(acc)
	if err != .None {
		return {}, false
	}
	return res, true
}

@(private="file")
dd_add_track :: #force_inline proc "contextless" (
	a_hi, a_lo, b_hi, b_lo: f64,
	lost: ^bool,
) -> (f64, f64) {
	s_hi, s_err := two_sum_scalar(a_hi, b_hi)
	t_hi, t_err := two_sum_scalar(a_lo, b_lo)
	c := s_err + t_hi
	c_err := (s_err - (c - t_hi)) + (t_hi - (c - s_err))
	if t_err != 0.0 || c_err != 0.0 {
		lost^ = true
	}
	v_hi, v_lo := two_sum_scalar(s_hi, c)
	return v_hi, v_lo
}

eval_dot_two_speed :: proc "contextless" (
	q_bits, x_bits:    []u32,
	require_exact_640: bool = true,
	has_latent_b:      bool = true,
	side_pool:         ^Exact_Side_Pool = nil,
) -> (Two_Speed_Score, Folded_Error) {
	n := len(q_bits)
	if n != len(x_bits) {
		return {}, .Length_Mismatch
	}
	if n > ar.MAX_DOT_DIM {
		return {}, .Dimension_Too_Large
	}

	v_hi  := #simd[4]f64{0, 0, 0, 0}
	v_lo  := #simd[4]f64{0, 0, 0, 0}
	v_abs := #simd[4]f64{0, 0, 0, 0}
	v_max := #simd[4]f64{0, 0, 0, 0}
	exact_lost := false
	flux := u64(0)

	i := 0
	for i + 4 <= n {
		q0, q1, q2, q3 := q_bits[i], q_bits[i+1], q_bits[i+2], q_bits[i+3]
		x0, x1, x2, x3 := x_bits[i], x_bits[i+1], x_bits[i+2], x_bits[i+3]
		if !f32_bits_finite(q0) || !f32_bits_finite(q1) || !f32_bits_finite(q2) || !f32_bits_finite(q3) ||
		   !f32_bits_finite(x0) || !f32_bits_finite(x1) || !f32_bits_finite(x2) || !f32_bits_finite(x3) {
			return {}, .Non_Finite_Input
		}

		flux += coord_flux_token(u32(i),     q0, x0)
		flux += coord_flux_token(u32(i + 1), q1, x1)
		flux += coord_flux_token(u32(i + 2), q2, x2)
		flux += coord_flux_token(u32(i + 3), q3, x3)

		vq := #simd[4]f64{f64(transmute(f32)q0), f64(transmute(f32)q1), f64(transmute(f32)q2), f64(transmute(f32)q3)}
		vx := #simd[4]f64{f64(transmute(f32)x0), f64(transmute(f32)x1), f64(transmute(f32)x2), f64(transmute(f32)x3)}
		vp, ve := two_prod_fma_v4(vq, vx)
		vs, v_se := two_sum_v4(v_hi, vp)
		v_t := v_se + ve
		v_new_lo, v_drop := two_sum_v4(v_lo, v_t)
		v_hi, v_lo = two_sum_v4(vs, v_new_lo)
		drop_arr := simd.to_array(v_drop)
		if drop_arr[0] != 0.0 || drop_arr[1] != 0.0 || drop_arr[2] != 0.0 || drop_arr[3] != 0.0 {
			exact_lost = true
		}

		v_ap := simd.abs(vp)
		v_abs = v_abs + v_ap
		v_max = simd.max(v_max, v_ap)
		i += 4
	}

	hi_arr  := simd.to_array(v_hi)
	lo_arr  := simd.to_array(v_lo)
	abs_arr := simd.to_array(v_abs)
	max_arr := simd.to_array(v_max)

	dd_hi := hi_arr[0]
	dd_lo := lo_arr[0]
	abs_sum := abs_arr[0]
	max_prod := max_arr[0]
	for lane := 1; lane < 4; lane += 1 {
		dd_hi, dd_lo = dd_add_track(dd_hi, dd_lo, hi_arr[lane], lo_arr[lane], &exact_lost)
		abs_sum += abs_arr[lane]
		if max_arr[lane] > max_prod {
			max_prod = max_arr[lane]
		}
	}

	for i < n {
		qb, xb := q_bits[i], x_bits[i]
		if !f32_bits_finite(qb) || !f32_bits_finite(xb) {
			return {}, .Non_Finite_Input
		}
		flux += coord_flux_token(u32(i), qb, xb)
		p, pe := two_prod_fma_scalar(f64(transmute(f32)qb), f64(transmute(f32)xb))
		s, se := two_sum_scalar(dd_hi, p)
		t := se + pe
		new_lo, drop := two_sum_scalar(dd_lo, t)
		if drop != 0.0 {
			exact_lost = true
		}
		dd_hi, dd_lo = two_sum_scalar(s, new_lo)
		ap := abs(p)
		abs_sum += ap
		if ap > max_prod {
			max_prod = ap
		}
		i += 1
	}

	bias_exp := affine_probe_bias_exp_for(abs_sum)
	bias := transmute(f64)(u64(bias_exp) << 52)
	canary_lost := false
	c_hi, c_lo := dd_add_track(dd_hi, dd_lo, bias, 0.0, &canary_lost)

	abs_sum_hi := ar.f64_next_up(abs_sum * (1.0 + f64(max(n, 1)) * POW2_NEG_50))
	err_eft := ar.f64_next_up(f64(max(n, 1)) * DD_ERR_FACTOR * abs_sum_hi)

	need_escalate := false
	if !ar.f64_is_finite_bits(dd_hi) || !ar.f64_is_finite_bits(dd_lo) || !ar.f64_is_finite_bits(abs_sum_hi) {
		need_escalate = true
	} else if abs_sum_hi > 1e250 || (abs_sum_hi > 0.0 && max_prod < 1e-250) {
		need_escalate = true
	} else if abs_sum_hi > 0.0 && dd_hi == 0.0 {
		need_escalate = true
	} else if dd_hi != 0.0 && abs(dd_hi) < SUBNORMAL_GUARD {
		need_escalate = true
	} else if dd_hi != 0.0 && (max_prod / abs(dd_hi)) > SPIKE_RATIO_LIMIT {
		need_escalate = true
	} else if require_exact_640 && exact_lost {
		need_escalate = true
	} else if dd_hi != 0.0 {
		pad := ar.f64_next_up(err_eft + abs(dd_lo)*POW2_NEG_52)
		s_lo := ar.f64_next_down(dd_hi + ar.f64_next_down(dd_lo - pad))
		s_hi := ar.f64_next_up(dd_hi + ar.f64_next_up(dd_lo + pad))
		if !ar.f64_is_finite_bits(s_lo) || !ar.f64_is_finite_bits(s_hi) {
			need_escalate = true
		} else {
			u_lo := transmute(u32)f32(s_lo)
			u_hi := transmute(u32)f32(s_hi)
			if u_lo != u_hi {
				need_escalate = true
			}
		}
	}

	state_bits := SCORE_BIT_HAS_LATENT_B if has_latent_b else u8(0)
	out := Two_Speed_Score{
		dd_hi           = dd_hi,
		dd_lo           = dd_lo,
		abs_sum         = abs_sum_hi,
		canary_hi       = c_hi,
		canary_lo       = c_lo,
		flux_checksum   = flux,
		exact_slot      = NO_EXACT_SLOT,
		dim             = u16(n),
		canary_bias_exp = bias_exp,
		state_bits      = state_bits,
	}

	if need_escalate {
		exact, err := ar.dot_f32_bits(q_bits, x_bits)
		if err != .None {
			return {}, .Width_Overflow if err == .Width_Overflow else .Non_Finite_Input
		}
		out.state_bits |= SCORE_BIT_ESCALATED | SCORE_BIT_EXACT_BITS_OK
		out.delivered_f32 = ar.round_to_f32_bits(exact)
		if side_pool != nil {
			slot, ok := side_pool_push(side_pool, exact.limbs)
			if !ok {
				return {}, .Side_Pool_Full
			}
			out.exact_slot = slot
		}
		return out, .None
	}

	if dd_hi == 0.0 && dd_lo == 0.0 {
		out.delivered_f32 = 0
	} else {
		out.delivered_f32 = transmute(u32)f32(dd_hi)
	}
	if require_exact_640 {
		if fixed, ok := dd_to_fixed640_exact(dd_hi, dd_lo); ok {
			out.delivered_f32 = ar.round_to_f32_bits(fixed)
			out.state_bits |= SCORE_BIT_EXACT_BITS_OK
			if side_pool != nil {
				slot, pushed := side_pool_push(side_pool, fixed.limbs)
				if !pushed {
					return {}, .Side_Pool_Full
				}
				out.exact_slot = slot
			}
		} else {
			exact, err := ar.dot_f32_bits(q_bits, x_bits)
			if err != .None {
				return {}, .Width_Overflow if err == .Width_Overflow else .Non_Finite_Input
			}
			out.state_bits |= SCORE_BIT_ESCALATED | SCORE_BIT_EXACT_BITS_OK
			out.delivered_f32 = ar.round_to_f32_bits(exact)
			if side_pool != nil {
				slot, pushed := side_pool_push(side_pool, exact.limbs)
				if !pushed {
					return {}, .Side_Pool_Full
				}
				out.exact_slot = slot
			}
		}
	}
	return out, .None
}

eval_dot_rn32_fast :: proc "contextless" (q_bits, x_bits: []u32) -> (delivered_bits: u32, escalated: bool, err: Folded_Error) {
	s, e := eval_dot_two_speed(q_bits, x_bits, false, true, nil)
	if e != .None {
		return 0, false, e
	}
	return s.delivered_f32, score_is_escalated(s), .None
}

eval_dot_direct_simd_f32 :: proc "contextless" (q_bits, x_bits: []u32) -> u32 {
	n := len(q_bits)
	v_acc := #simd[4]f32{0, 0, 0, 0}
	i := 0
	for i + 4 <= n {
		vq := #simd[4]f32{transmute(f32)q_bits[i], transmute(f32)q_bits[i+1], transmute(f32)q_bits[i+2], transmute(f32)q_bits[i+3]}
		vx := #simd[4]f32{transmute(f32)x_bits[i], transmute(f32)x_bits[i+1], transmute(f32)x_bits[i+2], transmute(f32)x_bits[i+3]}
		v_acc = v_acc + vq*vx
		i += 4
	}
	arr := simd.to_array(v_acc)
	sum := (arr[0] + arr[1]) + (arr[2] + arr[3])
	for i < n {
		sum += transmute(f32)q_bits[i] * transmute(f32)x_bits[i]
		i += 1
	}
	return transmute(u32)sum
}
