package act

// ============================================================================
// A01 + A02 + A03 + A04 · Native Integer Activations, 32 B Hillclimbed ROMs,
// Multiplier-Free FlexPWL Signed-Shift Execution & Dense Full-Width SwiGLU/GeGLU
// ============================================================================

Act_PWL_Table_32 :: struct #packed {
	base:  [16]u8, // 16 B unsigned residual bases
	slope: [16]i8, // 16 B signed slope differences k[i+1] - k[i]
}
#assert(size_of(Act_PWL_Table_32) == 32)

// Inherited Pass II Hillclimbed Construction Knots (17 knots -> 16 bases + 16 slopes = 32 B):
//   SiLU (bs=7, qs=1): 0,102,140,142,122,97,72,52,36,25,16,11,7,4,3,1,1  -> max 3 Q8.8 ULP
//   GELU (bs=6, qs=2): 0,107,161,175,163,135,102,71,45,27,15,7,4,1,1,0,0 -> max 1 Q8.8 ULP
ACT_SILU_KNOTS_PASS2 := [17]i32{0, 102, 140, 142, 122, 97, 72, 52, 36, 25, 16, 11, 7, 4, 3, 1, 1}
ACT_GELU_KNOTS_PASS2 := [17]i32{0, 107, 161, 175, 163, 135, 102, 71, 45, 27, 15, 7, 4, 1, 1, 0, 0}

act_make_pwl_from_knots :: proc "contextless" (knots: [17]i32) -> (tbl: Act_PWL_Table_32) {
	for i in 0 ..< 16 {
		tbl.base[i]  = u8(knots[i])
		tbl.slope[i] = i8(knots[i + 1] - knots[i])
	}
	return tbl
}

ACT_SILU_BS :: uint(7)
ACT_SILU_QS :: uint(1)
ACT_GELU_BS :: uint(6)
ACT_GELU_QS :: uint(2)

act_relu_q8 :: #force_inline proc "contextless" (x: i16) -> i64 {
	return i64(x) if x > 0 else 0
}

// Folded residual PWL: f(x) = ReLU(x) - r(|x|)
// Widens i16 -> i64 before abs so |-32768| = +32768 safely!
act_pwl_q8 :: #force_inline proc "contextless" (x: i16, tbl: ^Act_PWL_Table_32, bs, qs: uint) -> i64 {
	u := i64(act_abs_i16_safe(x))
	seg := u >> bs
	r: i64 = 0
	if seg < 16 {
		w_mask := (i64(1) << bs) - 1
		frac := u & w_mask
		b := i64(tbl.base[seg])
		s := i64(tbl.slope[seg])
		r_seg := b + act_round_rshift_sym(s * frac, bs)
		r = (r_seg + (i64(1) << (qs - 1))) >> qs
	}
	relu := i64(x) if x > 0 else 0
	return relu - r
}

// Scalar reference (explicit widening, identical mathematical definition)
act_pwl_scalar_ref :: proc "contextless" (x: i16, knots: ^[17]i32, bs, qs: uint) -> i64 {
	w := i64(x)
	u := -w if w < 0 else w
	seg := u >> bs
	r: i64 = 0
	if seg < 16 {
		frac := u & ((i64(1) << bs) - 1)
		slope := i64(knots[seg + 1] - knots[seg])
		r_seg := i64(knots[seg]) + act_round_rshift_sym(slope * frac, bs)
		r = (r_seg + (i64(1) << (qs - 1))) >> qs
	}
	return (w if w > 0 else 0) - r
}

// ---- A03 · FlexPWL Multiplier-Free Signed-Shift Execution ----
// Approximates each segment slope `s` as two signed-shift terms:
//   term(frac) = sign0 * (frac >> sh0) + sign1 * (frac >> sh1)
// ZERO `*` multiplications in runtime interpolation!
// Compact packed wire descriptor:
//   - base:       [16]u8 = 16 B
//   - dict:       [16]u8 = 16 B (each entry: b7=sign_neg, b6=is_zero, b5..0=shift)
//   - pair_ids:   [16]u8 = 16 B (lo4 = term0 id, hi4 = term1 id!)
//   Total actual serialized payload = 48 B (transparently measured vs 32 B PWL!).
Act_Flex_Term :: struct {
	sign:  i8, // -1, 0, +1
	shift: u8, // 0..15
}

Act_Flex_Packed_48 :: struct #packed {
	base:     [16]u8, // 16 B
	dict:     [16]u8, // 16 B
	pair_ids: [16]u8, // 16 B
}
#assert(size_of(Act_Flex_Packed_48) == 48)

act_encode_flex_term :: #force_inline proc "contextless" (t: Act_Flex_Term) -> u8 {
	if t.sign == 0 { return 0x40 } // is_zero bit
	neg: u8 = 0x80 if t.sign < 0 else 0
	return neg | (t.shift & 0x3F)
}

act_decode_flex_term :: #force_inline proc "contextless" (b: u8) -> Act_Flex_Term {
	if (b & 0x40) != 0 { return Act_Flex_Term{sign = 0, shift = 15} }
	sh := b & 0x3F
	sg: i8 = -1 if (b & 0x80) != 0 else 1
	return Act_Flex_Term{sign = sg, shift = sh}
}

// Greedy 2-term CSD fit of integer slope s in [-128..127] relative to width = (1 << bs).
// Represents delta = round((s * frac) / 2^bs) using s0*(frac >> sh0) + s1*(frac >> sh1)!
act_fit_2term_csd :: proc "contextless" (slope: i8, bs: uint) -> (t0, t1: Act_Flex_Term) {
	rem := i32(slope)
	pick_one :: proc "contextless" (r: i32, bs: uint) -> (t: Act_Flex_Term, used: i32) {
		if r == 0 { return Act_Flex_Term{0, 15}, 0 }
		sg: i8 = -1 if r < 0 else 1
		ar := -r if r < 0 else r
		best_sh: u8 = 0
		best_err: i32 = 999999
		best_val: i32 = 0
		for sh in u8(0) ..< u8(bs + 1) {
			val := i32(1) << (bs - uint(sh))
			err := ar - val
			if err < 0 { err = -err }
			if err < best_err {
				best_err = err
				best_sh = sh
				best_val = val
			}
		}
		return Act_Flex_Term{sign = sg, shift = best_sh}, i32(sg) * best_val
	}
	u0: i32
	t0, u0 = pick_one(rem, bs)
	rem -= u0
	t1, _ = pick_one(rem, bs)
	return t0, t1
}

act_build_flex_packed :: proc "contextless" (tbl: ^Act_PWL_Table_32, bs: uint) -> (fp: Act_Flex_Packed_48, dict_used: int) {
	fp.base = tbl.base
	for i in 0 ..< 16 { fp.dict[i] = 0x40 } // default zero
	for seg in 0 ..< 16 {
		t0, t1 := act_fit_2term_csd(tbl.slope[seg], bs)
		e0 := act_encode_flex_term(t0)
		e1 := act_encode_flex_term(t1)
		id0 := -1
		for k in 0 ..< dict_used { if fp.dict[k] == e0 { id0 = k; break } }
		if id0 < 0 && dict_used < 16 { id0 = dict_used; fp.dict[dict_used] = e0; dict_used += 1 }
		if id0 < 0 { id0 = 0 }
		id1 := -1
		for k in 0 ..< dict_used { if fp.dict[k] == e1 { id1 = k; break } }
		if id1 < 0 && dict_used < 16 { id1 = dict_used; fp.dict[dict_used] = e1; dict_used += 1 }
		if id1 < 0 { id1 = 0 }
		fp.pair_ids[seg] = u8(id0 & 0xF) | (u8(id1 & 0xF) << 4)
	}
	return fp, dict_used
}

// Multiplier-free runtime execution: ONLY shift + add/subtract/zero-select!
act_flex_term_apply :: #force_inline proc "contextless" (frac: i64, encoded: u8) -> i64 {
	if (encoded & 0x40) != 0 { return 0 }
	mag := frac >> uint(encoded & 0x3F)
	return -mag if (encoded & 0x80) != 0 else mag
}

act_flexpwl_q8 :: #force_inline proc "contextless" (x: i16, fp: ^Act_Flex_Packed_48, bs, qs: uint) -> i64 {
	u := i64(act_abs_i16_safe(x))
	seg := u >> bs
	r: i64 = 0
	if seg < 16 {
		frac := u & ((i64(1) << bs) - 1)
		pid := fp.pair_ids[seg]
		d0 := act_flex_term_apply(frac, fp.dict[pid & 0xF])
		d1 := act_flex_term_apply(frac, fp.dict[pid >> 4])
		r_seg := i64(fp.base[seg]) + d0 + d1
		if r_seg < 0 { r_seg = 0 }
		r = (r_seg + (i64(1) << (qs - 1))) >> qs
	}
	relu := i64(x) if x > 0 else 0
	return relu - r
}

// ---- A04 · Dense Full-Width Integer Gated Arithmetic (SwiGLU / GeGLU) ----
// Full-width signed i64 product followed by explicit symmetric Q8.8 rescaling.
// Returns both full-width Q16.16 product AND rescaled Q8.8 output + saturation flag!
act_gated_q8 :: #force_inline proc "contextless" (g, u: i16, tbl: ^Act_PWL_Table_32, bs, qs: uint) -> (prod_q16: i64, out_q8: i16, saturated: bool) {
	act_v := act_pwl_q8(g, tbl, bs, qs)
	prod_q16 = act_v * i64(u) // exact full-width signed product (no low-half truncation!)
	res := act_round_rshift_sym(prod_q16, 8)
	if res > 32767 {
		return prod_q16, 32767, true
	}
	if res < -32768 {
		return prod_q16, -32768, true
	}
	return prod_q16, i16(res), false
}
