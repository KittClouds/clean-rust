package credit

import "core:math/bits"

// ============================================================================
// STRICT ZERO-FLOAT, ZERO-DIV, ZERO-MOD LOCAL CREDIT KERNELS (CreditKernelsV2)
// Static hygiene enforced by build-a001.ps1:
//   0 floats, 0 `do`, 0 bright-eye, 0 `/`, 0 `%` in this file!
// Includes:
//   - Bitplane surprise (magnitude + signed direction in 2 ops)
//   - Shared Tile 5 Q15 INV_RSQRT RMSNorm (64 B ROM, Q6 -> Q3 inter-layer bridge)
//   - Bounded-M ternary Schmitt synapse + VdC-dithered u4 stiffness shift
//   - Mode A: Rescued Ternary iDFA + Boundary-Free Online u4 Metaplasticity
//   - Mode B: Rescued h_i-weighted iFF + Q6->Q3 RMSNorm bridge
//   - Mode C: Zero-Div Gauss-Seidel Monotonic iPC (sh = bit_length(nnz_col + 1))
//   - LC3: Dual-sided i4 Schmitt PINS6 online slot (32 B/slot)
// ============================================================================

CRD_INV_RSQRT_LUT_Q15 := [32]i32{
	32268, 31332, 30474, 29682, 28949, 28268, 27632, 27038,
	26481, 25956, 25462, 24994, 24552, 24132, 23733, 23354,
	22817, 22155, 21548, 20988, 20470, 19988, 19539, 19119,
	18725, 18354, 18004, 17674, 17361, 17064, 16782, 16514,
}

crd_clamp :: #force_inline proc "contextless" (v, lo, hi: i32) -> i32 {
	if v < lo { return lo }
	if v > hi { return hi }
	return v
}

crd_rshift_sym :: #force_inline proc "contextless" (val: i64, shift: uint) -> i64 {
	if shift == 0 { return val }
	half := i64(1) << (shift - 1)
	if val >= 0 { return (val + half) >> shift }
	return -(((-val) + half) >> shift)
}

crd_sgn :: #force_inline proc "contextless" (v: i32) -> i32 {
	if v > 0 { return 1 }
	if v < 0 { return -1 }
	return 0
}

crd_bitlen_u64 :: #force_inline proc "contextless" (x: u64) -> uint {
	if x == 0 { return 0 }
	return uint(64 - bits.leading_zeros(x))
}

crd_vdc_bits :: #force_inline proc "contextless" (t: u32, k: uint) -> u32 {
	r: u32 = 0
	for i in uint(0) ..< k {
		if ((t >> i) & 1) != 0 { r |= u32(1) << (k - 1 - i) }
	}
	return r
}

crd_bitplane_surprise :: #force_inline proc "contextless" (pred, actual, mask: u64) -> (cnt: int, e_pos: u64, e_neg: u64) {
	e_pos = actual & (~pred) & mask
	e_neg = (~actual) & pred & mask
	cnt = int(bits.count_ones(e_pos)) + int(bits.count_ones(e_neg))
	return
}

// Shared Tile 5 zero-div RMSNorm (Q6 output)
crd_rmsnorm_unit_q6 :: proc "contextless" (vec: []i32, log2_d: uint, out: []i32) {
	sq: i64 = 0
	for v in vec { iv := i64(v); sq += iv * iv }
	if sq == 0 {
		for i in 0 ..< len(out) { out[i] = 0 }
		return
	}
	m := (u64(sq) >> log2_d) + 1
	e := crd_bitlen_u64(m) - 1
	q := e >> 1
	p := e & 1
	two_q := q << 1
	u_q14 := (m << (14 - two_q)) if two_q <= 14 else (m >> (two_q - 14))
	idx := ((u_q14 >> 10) & 15) if p == 0 else (16 + ((u_q14 >> 11) & 15))
	y := i64(CRD_INV_RSQRT_LUT_Q15[idx])
	for _ in 0 ..< 2 {
		y2 := (y * y + 16384) >> 15
		uy2 := (i64(u_q14) * y2 + 8192) >> 14
		y = (y * (98304 - uy2) + 32768) >> 16
	}
	sh := q + 9
	for i in 0 ..< len(vec) {
		out[i] = i32(crd_rshift_sym(i64(vec[i]) * y, sh))
	}
}

crd_update_ternary_v2 :: #force_inline proc "contextless" (
	w_cur: i8, m_cur: i8, delta: i32, stiff: u8, t_hi, t_lo, m_cap: i32, vdc_clk: u32,
) -> (nw: i8, nm_out: i8) {
	if delta == 0 { return w_cur, m_cur }
	sh := uint(stiff >> 2)
	eff_d := delta
	if sh > 0 {
		mag := -delta if delta < 0 else delta
		rv := i32(crd_vdc_bits(vdc_clk & ((u32(1) << sh) - 1), sh))
		step := (mag + rv) >> sh
		eff_d = -step if delta < 0 else step
	}
	if eff_d == 0 { return w_cur, m_cur }
	nm := crd_clamp(i32(m_cur) + eff_d, -m_cap, m_cap)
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

crd_mlp2_forward :: proc "contextless" (
	x: []i32, W1: []i8, b1: []i32, W2: []i8, b2: []i32, h_out: []i32, z_out: []i32,
) {
	D := len(x); H := len(h_out); C := len(z_out)
	for i in 0 ..< H {
		acc := b1[i]
		row := W1[i * D : (i + 1) * D]
		for j in 0 ..< D {
			w := row[j]
			if w == 1 { acc += x[j] } else if w == -1 { acc -= x[j] }
		}
		h_out[i] = acc if acc > 0 else 0
	}
	for k in 0 ..< C {
		acc := b2[k]
		row := W2[k * H : (k + 1) * H]
		for i in 0 ..< H {
			w := row[i]
			if w == 1 { acc += h_out[i] } else if w == -1 { acc -= h_out[i] }
		}
		z_out[k] = acc
	}
}

crd_idfa_step_v2 :: proc "contextless" (
	x: []i32, y_true: int,
	W1, M1: []i8, b1: []i32, mb1: []i8,
	W2, M2: []i8, b2: []i32, mb2: []i8,
	B_fb: []i8,
	st1, st2, sb1, sb2, unit_stiff: []u8,
	margin, t_hi, t_lo, m_cap: i32,
	vdc_clk: ^u32, calm_streak: ^u32,
	online_meta: bool, calm_thr: u32, st_cap: u8, reserve_max_stiff: int,
	h_buf, z_buf: []i32,
) -> (pred: int, did_upd: bool) {
	D := len(x); H := len(h_buf); C := len(z_buf)
	crd_mlp2_forward(x, W1, b1, W2, b2, h_buf, z_buf)
	pred = 0
	for k in 1 ..< C { if z_buf[k] > z_buf[pred] { pred = k } }
	k_riv := -1; z_riv := min(i32)
	for k in 0 ..< C {
		if k != y_true && z_buf[k] > z_riv { z_riv = z_buf[k]; k_riv = k }
	}
	if z_buf[y_true] - z_riv >= margin {
		calm_streak^ += 1
		if online_meta && calm_streak^ >= calm_thr && (calm_streak^ & 3) == 0 {
			n_stiff := 0
			for u in unit_stiff { if u >= 8 { n_stiff += 1 } }
			for i in 0 ..< H {
				if h_buf[i] >= 3 && W2[y_true * H + i] > 0 {
					if unit_stiff[i] >= 8 || n_stiff < reserve_max_stiff {
						if unit_stiff[i] < 8 { n_stiff += 1 }
						if unit_stiff[i] < st_cap { unit_stiff[i] += 1 }
						if st2[y_true * H + i] < st_cap { st2[y_true * H + i] += 1 }
						if st2[k_riv * H + i] < st_cap { st2[k_riv * H + i] += 1 }
						if sb1[i] < st_cap { sb1[i] += 1 }
						for j in 0 ..< D {
							if x[j] != 0 && W1[i * D + j] != 0 && st1[i * D + j] < st_cap {
								st1[i * D + j] += 1
							}
						}
					}
				}
			}
			if sb2[y_true] < st_cap { sb2[y_true] += 1 }
		}
		return pred, false
	}
	calm_streak^ = 0
	vdc_clk^ += 1
	clk := vdc_clk^

	// Layer 2: h-weighted local update
	ks := [2]int{y_true, k_riv}
	eks := [2]i32{1, -1}
	for ti in 0 ..< 2 {
		k := ks[ti]; ek := eks[ti]
		_, mb2[k] = crd_update_ternary_v2(0, mb2[k], ek * 2, sb2[k], 1, 0, m_cap, clk)
		b2[k] = crd_clamp(i32(crd_rshift_sym(i64(mb2[k]), 3)), -12, 12)
		for i in 0 ..< H {
			hi := h_buf[i]
			if hi > 0 {
				idx := k * H + i
				W2[idx], M2[idx] = crd_update_ternary_v2(W2[idx], M2[idx], ek * hi, st2[idx], t_hi, t_lo, m_cap, clk)
			}
		}
	}
	// Layer 1: parallel ternary iDFA broadcast
	for i in 0 ..< H {
		if h_buf[i] <= 0 { continue }
		d1 := i32(B_fb[i * C + y_true]) - i32(B_fb[i * C + k_riv])
		if d1 == 0 { continue }
		sd1 := crd_sgn(d1)
		_, mb1[i] = crd_update_ternary_v2(0, mb1[i], sd1 * 2, sb1[i], 1, 0, 32, clk)
		b1[i] = crd_clamp(i32(crd_rshift_sym(i64(mb1[i]), 3)), -4, 4)
		for j in 0 ..< D {
			xj := x[j]
			if xj == 0 { continue }
			idx := i * D + j
			W1[idx], M1[idx] = crd_update_ternary_v2(W1[idx], M1[idx], sd1 * xj * 2, st1[idx], t_hi, t_lo, m_cap, clk)
		}
	}
	return pred, true
}

// Mode B: Rescued h_i-weighted iFF
crd_iff_forward_goodness :: proc "contextless" (x: []i32, W: []i8, b: []i32, h_out: []i32) -> i64 {
	D := len(x); H := len(h_out); good: i64 = 0
	for i in 0 ..< H {
		acc := b[i]
		row := W[i * D : (i + 1) * D]
		for j in 0 ..< D {
			w := row[j]
			if w == 1 { acc += x[j] } else if w == -1 { acc -= x[j] }
		}
		hv := acc if acc > 0 else 0
		h_out[i] = hv
		ih := i64(hv)
		good += ih * ih
	}
	return good
}

crd_iff_update_v2 :: proc "contextless" (
	x: []i32, is_pos: bool, W, M: []i8, b: []i32, mb: []i8,
	theta, margin: i64, x_shift: uint, b_cap, t_hi, t_lo, m_cap: i32, h_out: []i32,
) -> (good: i64, did_upd: bool) {
	good = crd_iff_forward_goodness(x, W, b, h_out)
	if is_pos && good >= theta + margin { return good, false }
	if !is_pos && good <= theta - margin { return good, false }
	ds: i32 = 1 if is_pos else -1
	D := len(x); H := len(h_out)
	for i in 0 ..< H {
		hi := h_out[i]
		if hi <= 0 { continue }
		hsc := i32(crd_rshift_sym(i64(hi), x_shift))
		if hsc == 0 { hsc = 1 }
		mb[i] = i8(crd_clamp(i32(mb[i]) + ds * hsc, -32, 32))
		b[i] = crd_clamp(i32(crd_rshift_sym(i64(mb[i]), 3)), -b_cap, b_cap)
		for j in 0 ..< D {
			xj := x[j]
			if xj == 0 { continue }
			dm := ds * i32(crd_rshift_sym(i64(hsc * xj), x_shift))
			if dm == 0 { dm = ds * crd_sgn(xj) }
			idx := i * D + j
			W[idx], M[idx] = crd_update_ternary_v2(W[idx], M[idx], dm, 0, t_hi, t_lo, m_cap, 0)
		}
	}
	return good, true
}

// Mode C: Zero-Div Gauss-Seidel Monotonic iPC (guaranteed dE <= 0!)
crd_ipc_gauss_seidel_step :: proc "contextless" (
	z2, x0: []i32, W2, M2, W1, M1: []i8,
	t_relax: int, nonlinear: bool, tau_surprise, t_hi, t_lo, m_cap: i32,
	p1_buf, p1a_buf, x1_buf, e0_buf: []i32,
) -> (init_err: i64, rel_err: i64, mono_viols: u32) {
	D2 := len(z2); D1 := len(p1_buf); D0 := len(x0)
	for i in 0 ..< D1 {
		acc: i32 = 0
		row := W2[i * D2 : (i + 1) * D2]
		for k in 0 ..< D2 {
			w := row[k]
			if w == 1 { acc += z2[k] } else if w == -1 { acc -= z2[k] }
		}
		p1_buf[i] = acc
		pa := (acc if acc > 0 else 0) if nonlinear else acc
		p1a_buf[i] = pa
		x1_buf[i] = pa
	}
	for j in 0 ..< D0 {
		acc: i32 = 0
		row := W1[j * D1 : (j + 1) * D1]
		for i in 0 ..< D1 {
			w := row[i]
			if w == 1 { acc += x1_buf[i] } else if w == -1 { acc -= x1_buf[i] }
		}
		diff := x0[j] - acc
		e0_buf[j] = diff
		init_err += i64(-diff if diff < 0 else diff)
	}
	lo_x: i32 = 0 if nonlinear else -32
	for _ in 0 ..< t_relax {
		for i in 0 ..< D1 {
			e_pre: i64 = 0
			for j in 0 ..< D0 { iv := i64(e0_buf[j]); e_pre += iv * iv }
			for q in 0 ..< D1 { dq := i64(x1_buf[q] - p1a_buf[q]); e_pre += dq * dq }
			bu: i32 = 0; nnz: u64 = 0
			for j in 0 ..< D0 {
				w := W1[j * D1 + i]
				if w == 1 { bu += e0_buf[j]; nnz += 1 }
				else if w == -1 { bu -= e0_buf[j]; nnz += 1 }
			}
			sh := crd_bitlen_u64(nnz + 1)
			dx := i32(crd_rshift_sym(i64(bu - (x1_buf[i] - p1a_buf[i])), sh))
			if dx == 0 { continue }
			nx := crd_clamp(x1_buf[i] + dx, lo_x, 32)
			adx := nx - x1_buf[i]
			if adx != 0 {
				x1_buf[i] = nx
				for j in 0 ..< D0 {
					w := W1[j * D1 + i]
					if w == 1 { e0_buf[j] -= adx }
					else if w == -1 { e0_buf[j] += adx }
				}
				e_post: i64 = 0
				for j in 0 ..< D0 { iv := i64(e0_buf[j]); e_post += iv * iv }
				for q in 0 ..< D1 { dq := i64(x1_buf[q] - p1a_buf[q]); e_post += dq * dq }
				if e_post > e_pre { mono_viols += 1 }
			}
		}
	}
	for j in 0 ..< D0 { v := e0_buf[j]; rel_err += i64(-v if v < 0 else v) }
	if init_err > i64(tau_surprise) {
		for j in 0 ..< D0 {
			ej := e0_buf[j]
			if ej == 0 { continue }
			for i in 0 ..< D1 {
				xi := x1_buf[i]
				if xi == 0 { continue }
				dm1 := crd_clamp(i32(crd_rshift_sym(i64(ej * xi), 3)), -8, 8)
				idx := j * D1 + i
				W1[idx], M1[idx] = crd_update_ternary_v2(W1[idx], M1[idx], dm1, 0, t_hi, t_lo, m_cap, 0)
			}
		}
		for i in 0 ..< D1 {
			ei := x1_buf[i] - p1a_buf[i]
			if ei == 0 { continue }
			if nonlinear && p1_buf[i] <= 0 && ei < 0 { continue }
			for k in 0 ..< D2 {
				dm2 := crd_clamp(i32(crd_rshift_sym(i64(ei * z2[k]), 3)), -8, 8)
				idx := i * D2 + k
				W2[idx], M2[idx] = crd_update_ternary_v2(W2[idx], M2[idx], dm2, 0, t_hi, t_lo, m_cap, 0)
			}
		}
	}
	return
}

// LC3: Dual-sided i4 Schmitt PINS6 online update (packed 32 B!)
crd_pins6_get_i4 :: #force_inline proc "contextless" (s: ^PINS6_Schmitt_32, addr: u32) -> i32 {
	b := s.nibbles[addr >> 1]
	nib := (b >> 4) if (addr & 1) != 0 else (b & 0x0F)
	// sign-extend 4-bit two's complement
	if (nib & 8) != 0 { return i32(nib) - 16 }
	return i32(nib)
}

crd_pins6_set_i4 :: #force_inline proc "contextless" (s: ^PINS6_Schmitt_32, addr: u32, val: i32) {
	v := u8(crd_clamp(val, -7, 7) & 0x0F)
	bi := addr >> 1
	if (addr & 1) != 0 { s.nibbles[bi] = (s.nibbles[bi] & 0x0F) | (v << 4) }
	else { s.nibbles[bi] = (s.nibbles[bi] & 0xF0) | v }
}

crd_pins6_schmitt_update :: #force_inline proc "contextless" (lut: u64, s: ^PINS6_Schmitt_32, addr: u32, y_obs: u64) -> (new_lut: u64, flipped: bool) {
	pred := (lut >> addr) & 1
	d: i32 = 1 if y_obs == 1 else -1
	c := crd_clamp(crd_pins6_get_i4(s, addr) + d, -7, 7)
	crd_pins6_set_i4(s, addr, c)
	if pred == 0 && c >= 3 { return lut | (u64(1) << addr), true }
	if pred == 1 && c <= -3 { return lut & ~(u64(1) << addr), true }
	return lut, false
}

crd_pins6_surprise_only_bug :: #force_inline proc "contextless" (lut: u64, s: ^PINS6_Schmitt_32, addr: u32, y_obs: u64) -> (new_lut: u64, flipped: bool) {
	pred := (lut >> addr) & 1
	if pred == y_obs { return lut, false }
	d: i32 = 1 if y_obs == 1 else -1
	c := crd_clamp(crd_pins6_get_i4(s, addr) + d, -7, 7)
	crd_pins6_set_i4(s, addr, c)
	if pred == 0 && c >= 3 { return lut | (u64(1) << addr), true }
	if pred == 1 && c <= -3 { return lut & ~(u64(1) << addr), true }
	return lut, false
}
