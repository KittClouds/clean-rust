package hephaestus

// ============================================================================
// HEPHAESTUS-a001 · H03 METALLUM + H05 HAMMER + H06 LEGION + H07 FUSION
// Authoritative zero-float, zero-do, exact integer CPU reference kernels!
// Every single GPU shader MUST match these outputs BIT-FOR-BIT.
// ============================================================================

NTT_MOD :: u32(998244353)

pop32 :: #force_inline proc "contextless" (x: u32) -> u32 {
	v := x - ((x >> 1) & 0x55555555)
	v = (v & 0x33333333) + ((v >> 2) & 0x33333333)
	return (((v + (v >> 4)) & 0x0F0F0F0F) * 0x01010101) >> 24
}

// H03: Exact 32x32 -> (lo, hi) paired-limb multiply (portable, matches GLSL umulExtended!)
umul32_pair :: #force_inline proc "contextless" (a, b: u32) -> (lo, hi: u32) {
	p := u64(a) * u64(b)
	return u32(p & 0xFFFF_FFFF), u32(p >> 32)
}

// H03: Portable 128-bit add using 4x u32 limbs
add_u128_limbs :: #force_inline proc "contextless" (a, b: [4]u32) -> [4]u32 {
	out: [4]u32
	c: u64 = 0
	for i := 0; i < 4; i += 1 {
		s := u64(a[i]) + u64(b[i]) + c
		out[i] = u32(s & 0xFFFF_FFFF)
		c = s >> 32
	}
	return out
}

// H03: Exact saturating i32 add
sat_add_i32 :: #force_inline proc "contextless" (a, b: i32) -> i32 {
	s := i64(a) + i64(b)
	if s > i64(max(i32)) { return max(i32) }
	if s < i64(min(i32)) { return min(i32) }
	return i32(s)
}

// H03: Symmetric fixed-point right shift (matches LST-a003!)
rshift_sym_i32 :: #force_inline proc "contextless" (v: i32, sh: u32) -> i32 {
	h := (i32(1) << sh) >> 1
	return (v + h) >> sh if v >= 0 else -((h - v) >> sh)
}

// H03: Exact modular mul mod 998244353 (division-free on GPU via exact 64-bit product; u64 ref here)
mod_mul_ntt :: #force_inline proc "contextless" (a, b: u32) -> u32 {
	return u32((u64(a) * u64(b)) % u64(NTT_MOD))
}

// H03 test op (matches BOTH arith_u64.comp and arith_limb.comp bit-for-bit!)
ref_arith_op :: #force_inline proc "contextless" (a, b: u32) -> Arith_Out_16 {
	lo, hi := umul32_pair(a, b)
	// Mix with saturating add, symmetric shift, and mod_mul_ntt
	s := u32(sat_add_i32(i32(a), i32(b)))
	rs := u32(rshift_sym_i32(i32(a) - i32(b), 3))
	mm := mod_mul_ntt(a % NTT_MOD, b % NTT_MOD)
	return Arith_Out_16{lo = lo, hi = hi, aux0 = s ~ rs, aux1 = mm}
}

// H05 A. SYNAPSE dual-bitplane ternary MAC (128-bit = 4x u32 words per row)
ref_synapse_bp_mac :: #force_inline proc "contextless" (wp, wn, xp, xn: u32) -> i32 {
	return i32(pop32(wp & xp)) + i32(pop32(wn & xn)) - i32(pop32(wp & xn)) - i32(pop32(wn & xp))
}

// H05 B. HOLO bipolar similarity + 8-pt integer FWHT
ref_holo_sim_fwht :: #force_inline proc "contextless" (x, y: u32) -> (sim: i32, w0: i32) {
	dh := i32(pop32(x ~ y))
	sim = 32 - (dh << 1)
	// 8-pt integer FWHT over the 8 nibbles of (x ^ y)
	v: [8]i32
	d := x ~ y
	for i := 0; i < 8; i += 1 { v[i] = i32((d >> uint(i * 4)) & 15) }
	for half := 1; half < 8; half <<= 1 {
		for base := 0; base < 8; base += half << 1 {
			for i := 0; i < half; i += 1 {
				u := v[base + i]; w := v[base + i + half]
				v[base + i] = u + w; v[base + i + half] = u - w
			}
		}
	}
	return sim, v[0]
}

// H05 C. PALINDROMIA reversible FEISTEL2X2 step (forward & exact inverse!)
ref_pal_step :: #force_inline proc "contextless" (s: Pal_State_16, reverse: bool) -> Pal_State_16 {
	a, b, c, d := s.p0, s.p1, s.p2, s.p3
	if !reverse {
		f1 := (c ~ (d >> 1) ~ (d << 31)) ~ 0x55AA55AA
		a ~= f1; b ~= (f1 << 1) | (f1 >> 31)
		f2 := (a ~ (b >> 2) ~ (b << 30)) ~ 0x33CC33CC
		c ~= f2; d ~= (f2 << 3) | (f2 >> 29)
	} else {
		f2 := (a ~ (b >> 2) ~ (b << 30)) ~ 0x33CC33CC
		c ~= f2; d ~= (f2 << 3) | (f2 >> 29)
		f1 := (c ~ (d >> 1) ~ (d << 31)) ~ 0x55AA55AA
		a ~= f1; b ~= (f1 << 1) | (f1 >> 31)
	}
	return Pal_State_16{a, b, c, d}
}

// H05 D. NTT radix-2 butterfly mod p = 998244353
ref_ntt_butterfly :: #force_inline proc "contextless" (x, y, w: u32) -> (u, v: u32) {
	t := mod_mul_ntt(y, w)
	u = x + t; if u >= NTT_MOD { u -= NTT_MOD }
	v = x + NTT_MOD - t; if v >= NTT_MOD { v -= NTT_MOD }
	return
}

// H05 E. Boolean Algebra: exact 6-var SWAR ANF + Boolean deriv (bit-exact paired u32!)
ref_bool_anf64 :: #force_inline proc "contextless" (lo, hi: u32) -> (o_lo, o_hi: u32) {
	a := u64(lo) | (u64(hi) << 32)
	a ~= (a & 0x5555_5555_5555_5555) << 1
	a ~= (a & 0x3333_3333_3333_3333) << 2
	a ~= (a & 0x0F0F_0F0F_0F0F_0F0F) << 4
	a ~= (a & 0x00FF_00FF_00FF_00FF) << 8
	a ~= (a & 0x0000_FFFF_0000_FFFF) << 16
	a ~= (a & 0x0000_0000_FFFF_FFFF) << 32
	return u32(a & 0xFFFF_FFFF), u32(a >> 32)
}

// H05 F. ATTENTION exact integer score + tie-break (lower index wins on tie!)
ref_attention_score :: #force_inline proc "contextless" (q0, q1, k0, k1: u32) -> i32 {
	acc: i32 = 0
	for i := 0; i < 4; i += 1 {
		qs0 := i32(i8((q0 >> uint(i * 8)) & 0xFF))
		ks0 := i32(i8((k0 >> uint(i * 8)) & 0xFF))
		qs1 := i32(i8((q1 >> uint(i * 8)) & 0xFF))
		ks1 := i32(i8((k1 >> uint(i * 8)) & 0xFF))
		acc += qs0 * ks0 + qs1 * ks1
	}
	return acc
}

// H05 G. LST-a003 batched residual-conserving decay + discrete phase transition
ref_lst_phase_step :: #force_inline proc "contextless" (st: Lst_Fast_16, inp_addr: u32, want: u32) -> Lst_Fast_16 {
	addr := inp_addr & 31
	bit := u32(1) << addr
	lut := st.lut_lo
	known := st.known_lo
	phase := st.meta & 3
	err_s := (st.conf_pack & 0xFF)
	calm_s := ((st.conf_pack >> 8) & 0xFF)
	pred := (lut >> addr) & 1
	wrong := (pred != (want & 1))
	if wrong {
		err_s = min(err_s + 2, 255)
		if err_s >= 4 {
			known &= ~bit
			lut ~= bit
			phase = 0 // LOCAL_MELT -> LIQUID
			err_s = 0
		}
	} else {
		calm_s = min(calm_s + 1, 255)
		if err_s > 0 { err_s -= 1 }
		if calm_s >= 4 && (known & bit) == 0 {
			known |= bit
			phase = 2 // LOCAL_FROZEN -> CRYSTAL
			calm_s = 0
		}
	}
	cp := (err_s & 0xFF) | ((calm_s & 0xFF) << 8) | ((st.conf_pack >> 16) << 16)
	return Lst_Fast_16{lut_lo = lut, known_lo = known, conf_pack = cp, meta = phase | (u32(1) << 8 if wrong else 0)}
}

// H06 LEGION: Persistent 32 B independent population step (matches legion_pop_step.comp!)
ref_legion_step :: #force_inline proc "contextless" (inst: Legion_Inst_32, ticks: u32, melt_th: u32, noise_m: u32) -> Legion_Inst_32 {
	bel := inst.bel; truth := inst.truth; r := inst.seed
	stk := inst.streak_lo
	visc := inst.visc_phase & 0xFF
	phase := (inst.visc_phase >> 8) & 0xFF
	next_sh := inst.visc_phase >> 16
	err_c := inst.err_cnt; fa_c := inst.fa_cnt; t := inst.tick
	for i: u32 = 0; i < ticks; i += 1 {
		if t >= next_sh { next_sh += 64; truth ~= u32(0xFF) << ((t >> 3) & 24) }
		r = r * 1664525 + 1013904223
		a := (r >> 27) & 31
		tb := (truth >> a) & 1
		ob := tb
		if noise_m > 0 && ((r >> 16) & 63) < noise_m { ob ~= 1 }
		pb := (bel >> a) & 1
		if pb != tb { err_c += 1 }
		if pb != ob {
			if a < 8 {
				sh := a * 4
				sv := ((stk >> sh) & 0xF)
				if sv < 15 { sv += 1 }
				if sv >= melt_th {
					bel ~= u32(1) << a
					if ob != tb { fa_c += 1 }
					sv = 0; phase = 0
				}
				stk = (stk & ~(u32(0xF) << sh)) | (sv << sh)
			} else {
				bel ~= u32(1) << a
				if ob != tb { fa_c += 1 }
				phase = 0
			}
			visc = visc - 16 if visc >= 16 else 0
		} else {
			if a < 8 {
				sh := a * 4
				sv := ((stk >> sh) & 0xF)
				if sv > 0 { sv -= 1; stk = (stk & ~(u32(0xF) << sh)) | (sv << sh) }
			}
			visc = min(visc + 4, 255)
			if visc >= 200 { phase = 2 }
		}
		t += 1
	}
	vp := (visc & 0xFF) | ((phase & 0xFF) << 8) | (next_sh << 16)
	return Legion_Inst_32{bel = bel, truth = truth, seed = r, streak_lo = stk, visc_phase = vp, err_cnt = err_c, fa_cnt = fa_c, tick = t}
}

// H07 FUSION: 3-stage reaction (PALINDROMIA forward -> BOOL ANF -> SYNAPSE score!)
ref_fused_reaction :: #force_inline proc "contextless" (s: Pal_State_16) -> u32 {
	p := ref_pal_step(s, false)
	alo, ahi := ref_bool_anf64(p.p0, p.p1)
	sc := ref_synapse_bp_mac(alo, ahi, p.p2, p.p3)
	return u32(sc) ~ (alo ~ ahi)
}
