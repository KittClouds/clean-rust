package attention

// ============================================================================
// A02 · Certified Outward-Rounded Pure-Integer Exponential Arithmetic (Q20)
// Guarantees E^-(x) <= exp(x) <= E^+(x) for all x <= 0:
//   - Taylor3 (0 B ROM)
//   - Taylor4 (0 B ROM)
//   - LUT8    (64 B serialized: 8 x u32 lo + 8 x u32 hi)
//   - LUT16   (128 B serialized: 16 x u32 lo + 16 x u32 hi)
// Preserves original R2 failed anchors strictly as negative-control evidence.
// All intermediate Taylor powers use exact i128 — zero silent overflow!
// ============================================================================

ATTN_LN2_LO_Q20    :: i64(726817)
ATTN_LN2_HI_Q20    :: i64(726818)
ATTN_STEP8_LO_Q20  :: i64(90852)
ATTN_STEP8_HI_Q20  :: i64(90853)
ATTN_STEP16_LO_Q20 :: i64(45426)
ATTN_STEP16_HI_Q20 :: i64(45427)

// Repaired 60-digit Decimal ROUND_FLOOR / ROUND_CEILING anchors (0 fails!)
ATTN_LUT8_LO_Q20 := [8]u32{
	1048576, 961548, 881743, 808562, 741455, 679917, 623487, 571740,
}
ATTN_LUT8_HI_Q20 := [8]u32{
	1048576, 961549, 881744, 808563, 741456, 679918, 623488, 571741,
}
#assert(size_of(ATTN_LUT8_LO_Q20) + size_of(ATTN_LUT8_HI_Q20) == 64)

ATTN_LUT16_LO_Q20 := [16]u32{
	1048576, 1004119, 961548, 920781, 881743, 844360, 808562, 774282,
	741455,  710019,  679917, 651091, 623487, 597053, 571740, 547500,
}
ATTN_LUT16_HI_Q20 := [16]u32{
	1048576, 1004120, 961549, 920782, 881744, 844361, 808563, 774283,
	741456,  710020,  679918, 651092, 623488, 597054, 571741, 547501,
}
#assert(size_of(ATTN_LUT16_LO_Q20) + size_of(ATTN_LUT16_HI_Q20) == 128)

// Preserved R2 historical failed anchor values (used ONLY by negative-control test!)
ATTN_R2_FAILED_LUT8_LO1  :: u32(961549)
ATTN_R2_FAILED_LUT16_LO1 :: u32(1004123)

attn_exp_rom_bytes :: #force_inline proc "contextless" (mode: Attn_Exp_Mode) -> u32 {
	switch mode {
	case .TAYLOR3, .TAYLOR4: return 0
	case .LUT8:              return 64
	case .LUT16:             return 128
	}
	return 0
}

// Range reduction: x in [x_lo, x_hi] <= 0  =>  x = -k*ln(2) - t, t in [t_min, t_max], t_min >= 0.
attn_reduce_ln2 :: #force_inline proc "contextless" (x_lo, x_hi: i64) -> (k: i64, t_min: i64, t_max: i64, clamped_pos: bool) {
	xl := x_lo
	xh := x_hi
	if xh > 0 {
		xh = 0
		clamped_pos = true
	}
	if xl > xh { xl = xh }
	k = (-xh) / ATTN_LN2_HI_Q20
	if k < 0 { k = 0 }
	t_min = (-xh) - k * ATTN_LN2_HI_Q20
	if t_min < 0 { t_min = 0 }
	t_max = (-xl) - k * ATTN_LN2_LO_Q20
	if t_max < t_min { t_max = t_min }
	return k, t_min, t_max, clamped_pos
}

// Exact Leibniz alternating-series enclosure for exp(-t) in Q20, 0 <= t_min <= t_max <= 2*Q20.
// Uses i128 intermediates so t^5 never approaches overflow.
attn_taylor_exp_neg_q20 :: proc "contextless" (t_min, t_max: i64, degree: int) -> (lo: i64, hi: i64) {
	S :: i128(ATTN_Q20_ONE)
	// Lower bound at t_max
	if t_max >= 2 * ATTN_Q20_ONE {
		lo = 0
	} else {
		tm := i128(t_max)
		t2_sq := tm * tm
		t2_fl := t2_sq >> ATTN_Q20_SHIFT
		t2_ce := attn_ceil_div_i128(t2_sq, S)
		t3_ce := attn_ceil_div_i128(t2_ce * tm, S)
		lv: i128
		if degree <= 3 {
			lv = S - tm + (t2_fl / 2) - attn_ceil_div_i128(t3_ce, 6)
		} else {
			t3_fl := (t2_fl * tm) / S
			t4_fl := (t3_fl * tm) / S
			t4_ce := attn_ceil_div_i128(t3_ce * tm, S)
			t5_ce := attn_ceil_div_i128(t4_ce * tm, S)
			lv = S - tm + (t2_fl / 2) - attn_ceil_div_i128(t3_ce, 6) + (t4_fl / 24) - attn_ceil_div_i128(t5_ce, 120)
		}
		if lv < 0 { lv = 0 }
		lo = i64(lv)
	}
	// Upper bound at t_min
	tn := i128(t_min)
	u2_sq := tn * tn
	u2_ce := attn_ceil_div_i128(u2_sq, S)
	hv: i128
	if degree <= 3 {
		hv = S - tn + attn_ceil_div_i128(u2_ce, 2)
	} else {
		u2_fl := u2_sq / S
		u3_fl := (u2_fl * tn) / S
		u3_ce := attn_ceil_div_i128(u2_ce * tn, S)
		u4_ce := attn_ceil_div_i128(u3_ce * tn, S)
		hv = S - tn + attn_ceil_div_i128(u2_ce, 2) - (u3_fl / 6) + attn_ceil_div_i128(u4_ce, 24)
	}
	if hv > S { hv = S }
	hi = i64(hv)
	if lo > hi { lo = hi }
	return lo, hi
}

attn_shift_scale_q20 :: #force_inline proc "contextless" (lo, hi: i64, k: i64) -> (i64, i64) {
	if k >= 21 { return 0, 1 }
	if k <= 0  { return lo, hi }
	sh := uint(k)
	return lo >> sh, attn_ceil_div_i64(hi, i64(1) << sh)
}

attn_exp_taylor_bounds :: proc "contextless" (x_lo, x_hi: i64, degree: int) -> (lo: i64, hi: i64) {
	k, t_min, t_max, _ := attn_reduce_ln2(x_lo, x_hi)
	if k >= 21 { return 0, 1 }
	if t_max > ATTN_LN2_HI_Q20 {
		l1, _ := attn_exp_taylor_bounds(x_lo, x_lo, degree)
		_, h1 := attn_exp_taylor_bounds(x_hi, x_hi, degree)
		if l1 > h1 { l1 = h1 }
		return l1, h1
	}
	l0, h0 := attn_taylor_exp_neg_q20(t_min, t_max, degree)
	return attn_shift_scale_q20(l0, h0, k)
}

attn_exp_point_lut_bounds :: proc "contextless" (
	x_q20: i64,
	n_lut: i64,
	step_lo, step_hi: i64,
	lut_lo, lut_hi: []u32,
) -> (lo: i64, hi: i64) {
	if x_q20 >= 0 { return ATTN_Q20_ONE, ATTN_Q20_ONE }
	k := (-x_q20) / ATTN_LN2_HI_Q20
	if k >= 21 { return 0, 1 }
	t_min := (-x_q20) - k * ATTN_LN2_HI_Q20
	if t_min < 0 { t_min = 0 }
	t_max := (-x_q20) - k * ATTN_LN2_LO_Q20

	// Lower bound from t_max using anchor s_lo
	k_lo := k
	tm := t_max
	for tm >= ATTN_LN2_LO_Q20 && k_lo < 22 {
		k_lo += 1
		tm -= ATTN_LN2_LO_Q20
	}
	if tm < 0 { tm = 0 }
	if k_lo >= 21 {
		lo = 0
	} else {
		s_lo := tm / step_lo
		if s_lo >= n_lut { s_lo = n_lut - 1 }
		dt_max := tm - s_lo * step_lo
		if dt_max < 0 { dt_max = 0 }
		r_lo, _ := attn_taylor_exp_neg_q20(dt_max, dt_max, 3)
		lv := (i128(lut_lo[s_lo]) * i128(r_lo)) >> ATTN_Q20_SHIFT
		lo = i64(lv) >> uint(k_lo)
	}

	// Upper bound from t_min using anchor s_hi
	s_hi := t_min / step_hi
	if s_hi >= n_lut { s_hi = n_lut - 1 }
	dt_min := t_min - s_hi * step_hi
	if dt_min < 0 { dt_min = 0 }
	_, r_hi := attn_taylor_exp_neg_q20(dt_min, dt_min, 3)
	hv := attn_ceil_div_i128(i128(lut_hi[s_hi]) * i128(r_hi), i128(ATTN_Q20_ONE))
	hi = attn_ceil_div_i64(i64(hv), i64(1) << uint(k))
	if lo > hi { lo = hi }
	return lo, hi
}

attn_exp_bounds :: proc "contextless" (x_lo, x_hi: i64, mode: Attn_Exp_Mode) -> (lo: i64, hi: i64) {
	xl := x_lo
	xh := x_hi
	if xh > 0 { xh = 0 }
	if xl > xh { xl = xh }
	switch mode {
	case .TAYLOR3:
		return attn_exp_taylor_bounds(xl, xh, 3)
	case .TAYLOR4:
		return attn_exp_taylor_bounds(xl, xh, 4)
	case .LUT8:
		l, _ := attn_exp_point_lut_bounds(xl, 8, ATTN_STEP8_LO_Q20, ATTN_STEP8_HI_Q20, ATTN_LUT8_LO_Q20[:], ATTN_LUT8_HI_Q20[:])
		_, h := attn_exp_point_lut_bounds(xh, 8, ATTN_STEP8_LO_Q20, ATTN_STEP8_HI_Q20, ATTN_LUT8_LO_Q20[:], ATTN_LUT8_HI_Q20[:])
		if l > h { l = h }
		return l, h
	case .LUT16:
		l, _ := attn_exp_point_lut_bounds(xl, 16, ATTN_STEP16_LO_Q20, ATTN_STEP16_HI_Q20, ATTN_LUT16_LO_Q20[:], ATTN_LUT16_HI_Q20[:])
		_, h := attn_exp_point_lut_bounds(xh, 16, ATTN_STEP16_LO_Q20, ATTN_STEP16_HI_Q20, ATTN_LUT16_LO_Q20[:], ATTN_LUT16_HI_Q20[:])
		if l > h { l = h }
		return l, h
	}
	return 0, ATTN_Q20_ONE
}

// Explicit checked wrapper flagging positive-input overflow clamps or negative underflow!
attn_exp_bounds_checked :: proc "contextless" (x_lo, x_hi: i64, mode: Attn_Exp_Mode) -> (lo: i64, hi: i64, pos_clamped: bool, underflowed: bool) {
	if x_hi > 0 { pos_clamped = true }
	lo, hi = attn_exp_bounds(x_lo, x_hi, mode)
	if lo == 0 && hi == 1 && x_hi <= -21 * ATTN_LN2_HI_Q20 { underflowed = true }
	return lo, hi, pos_clamped, underflowed
}
