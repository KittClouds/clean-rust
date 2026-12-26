package main

// Strict zero-float, zero-div, zero-mod core for credit-idfa-parity-a002!
// Enforces float_hits=0, do_hits=0, bright_eye_hits=0, core_divmod=0.

D_IN :: 12
H1_N :: 48
H2_N :: 32
C_N  :: 4

pc_clamp :: #force_inline proc "contextless" (v, lo, hi: i32) -> i32 {
	if v < lo { return lo }
	if v > hi { return hi }
	return v
}

pc_rshift_sym :: #force_inline proc "contextless" (val: i64, shift: uint) -> i64 {
	if shift == 0 { return val }
	half := i64(1) << (shift - 1)
	if val >= 0 { return (val + half) >> shift }
	return -(((-val) + half) >> shift)
}

pc_sgn :: #force_inline proc "contextless" (v: i32) -> i32 {
	if v > 0 { return 1 }
	if v < 0 { return -1 }
	return 0
}

pc_qu :: #force_inline proc "contextless" (w_cur, m_cur: i8, dm: i32, t_hi, t_lo, m_cap: i32) -> (nw, nm_out: i8) {
	if dm == 0 { return w_cur, m_cur }
	nm := pc_clamp(i32(m_cur) + dm, -m_cap, m_cap)
	nw = w_cur
	if nw == 0 {
		if nm >= t_hi { nw = 1 } else if nm <= -t_hi { nw = -1 }
	} else if nw == 1 {
		if nm <= t_lo { nw = 0 }
	} else {
		if nm >= -t_lo { nw = 0 }
	}
	return nw, i8(nm)
}

pc_fwd3 :: proc "contextless" (x: [D_IN]i32, W1, W2, W3: []i8, b1, b2, b3, h1, h2, z: []i32) {
	for i in 0 ..< H1_N {
		a := b1[i]
		for j in 0 ..< D_IN {
			w := W1[i * D_IN + j]
			if w == 1 { a += x[j] } else if w == -1 { a -= x[j] }
		}
		h1[i] = a if a > 0 else 0
	}
	for i in 0 ..< H2_N {
		a := b2[i]
		for j in 0 ..< H1_N {
			w := W2[i * H1_N + j]
			if w == 1 { a += h1[j] } else if w == -1 { a -= h1[j] }
		}
		h2[i] = a if a > 0 else 0
	}
	for k in 0 ..< C_N {
		a := b3[k]
		for j in 0 ..< H2_N {
			w := W3[k * H2_N + j]
			if w == 1 { a += h2[j] } else if w == -1 { a -= h2[j] }
		}
		z[k] = a
	}
}

pc_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

pc_hash_i8 :: proc "contextless" (vals: []i8) -> u64 {
	h := u64(0xCBF2_9CE4_8422_2325)
	for v in vals { h = pc_mix64(h, u64(u32(i32(v)))) }
	return h
}

pc_hash_i32 :: proc "contextless" (vals: []i32) -> u64 {
	h := u64(0xCBF2_9CE4_8422_2325)
	for v in vals { h = pc_mix64(h, u64(u32(v))) }
	return h
}

pc_deep3_sample_step :: proc "contextless" (
	x: [D_IN]i32, y: int,
	W1, M1, W2, M2, W3, M3: []i8,
	b1, b2, b3: []i32,
	mb1, mb2, mb3: []i8,
	B1, B2: []i8,
	h1, h2, z: []i32,
) -> (kr: int) {
	th: i32 = 24; tl: i32 = 12; mc: i32 = 64
	pc_fwd3(x, W1, W2, W3, b1, b2, b3, h1, h2, z)
	kr = -1
	zr := min(i32)
	for k in 0 ..< C_N {
		if k != y && z[k] > zr { zr = z[k]; kr = k }
	}
	if z[y] - zr >= 32 { return kr }
	ks := [2]int{y, kr}
	eks := [2]i32{1, -1}
	for ti in 0 ..< 2 {
		k := ks[ti]; ek := eks[ti]
		mb3[k] = i8(pc_clamp(i32(mb3[k]) + ek, -mc, mc))
		b3[k] = i32(pc_rshift_sym(i64(mb3[k]), 2))
		for i in 0 ..< H2_N {
			if h2[i] > 0 {
				idx := k * H2_N + i
				W3[idx], M3[idx] = pc_qu(W3[idx], M3[idx], ek * h2[i], th, tl, mc)
			}
		}
	}
	for i in 0 ..< H2_N {
		if h2[i] <= 0 { continue }
		sd := pc_sgn(i32(B2[i * C_N + y]) - i32(B2[i * C_N + kr]))
		if sd == 0 { continue }
		mb2[i] = i8(pc_clamp(i32(mb2[i]) + sd, -32, 32))
		b2[i] = pc_clamp(i32(pc_rshift_sym(i64(mb2[i]), 3)), -4, 4)
		for j in 0 ..< H1_N {
			if h1[j] > 0 {
				idx := i * H1_N + j
				W2[idx], M2[idx] = pc_qu(W2[idx], M2[idx], sd * h1[j], th, tl, mc)
			}
		}
	}
	for i in 0 ..< H1_N {
		if h1[i] <= 0 { continue }
		sd := pc_sgn(i32(B1[i * C_N + y]) - i32(B1[i * C_N + kr]))
		if sd == 0 { continue }
		mb1[i] = i8(pc_clamp(i32(mb1[i]) + sd, -32, 32))
		b1[i] = pc_clamp(i32(pc_rshift_sym(i64(mb1[i]), 3)), -4, 4)
		for j in 0 ..< D_IN {
			idx := i * D_IN + j
			W1[idx], M1[idx] = pc_qu(W1[idx], M1[idx], sd * x[j] * 2, th, tl, mc)
		}
	}
	return kr
}
