package holo

// ============================================================================
// A01 & A06 · Canonical GF(2) (-1)^b Memory Algebra & Committed VdC Decay
//   bit 0 <-> +1, bit 1 <-> -1 (EXACT parity with boundary-a001 Kerdock!)
//   XOR == exact bipolar multiply; acc < 0 == exact binarization;
//   XNOR + POPCNT == exact bipolar inner product D - 2*d_H.
// Zero floats, zero divisions in core algebra & VdC decay!
// ============================================================================

// Shared 64B base + 64B slope Q16 2^(-f/16) ROM (matches HoloKernelsV2)
HOLO_POW2_BASE_Q16 := [16]u32{
	65536, 62757, 60097, 57549, 55109, 52773, 50535, 48393,
	46341, 44376, 42495, 40693, 38968, 37316, 35734, 34219,
}
HOLO_POW2_NSLOPE_Q16 := [16]u32{
	2779, 2660, 2548, 2440, 2336, 2238, 2142, 2052,
	1965, 1881, 1802, 1725, 1652, 1582, 1515, 1451,
}

holo_pow2_neg_q16 :: proc "contextless" (delta_q12: i64) -> u32 {
	if delta_q12 <= 0 { return HOLO_Q16_ONE }
	q := u64(delta_q12 >> 12)
	if q >= 17 { return 0 }
	f := u64(delta_q12 & 4095)
	idx := f >> 8
	rem := f & 255
	mant := u64(HOLO_POW2_BASE_Q16[idx]) - ((u64(HOLO_POW2_NSLOPE_Q16[idx]) * rem + 128) >> 8)
	if q == 0 { return u32(mant) }
	return u32((mant + (u64(1) << (q - 1))) >> q)
}

holo_rshift_sym :: #force_inline proc "contextless" (val: i64, shift: uint) -> i64 {
	if shift == 0 { return val }
	half := i64(1) << (shift - 1)
	if val >= 0 { return (val + half) >> shift }
	return -(((-val) + half) >> shift)
}

holo_rot_left_16 :: proc "contextless" (a: Holo_Vec, shift_bits: int) -> (out: Holo_Vec) {
	s := shift_bits & 1023
	if s == 0 { return a }
	ws := (s >> 6) & 15
	bs := uint(s & 63)
	if bs == 0 {
		for w in 0 ..< 16 { out[w] = a[(w - ws) & 15] }
		return out
	}
	rbs := 64 - bs
	for w in 0 ..< 16 {
		out[w] = (a[(w - ws) & 15] << bs) | (a[(w - ws - 1) & 15] >> rbs)
	}
	return out
}

holo_rot_left_14 :: proc "contextless" (a: Holo_PayVec, shift_bits: int) -> (out: Holo_PayVec) {
	s := shift_bits
	for s >= HOLO_PAY_DIM { s -= HOLO_PAY_DIM }
	for s < 0 { s += HOLO_PAY_DIM }
	if s == 0 { return a }
	ws := s >> 6
	bs := uint(s & 63)
	if bs == 0 {
		for w in 0 ..< 14 {
			src := w - ws; if src < 0 { src += 14 }
			out[w] = a[src]
		}
		return out
	}
	rbs := 64 - bs
	for w in 0 ..< 14 {
		s1 := w - ws; if s1 < 0 { s1 += 14 }
		s2 := s1 - 1; if s2 < 0 { s2 += 14 }
		out[w] = (a[s1] << bs) | (a[s2] >> rbs)
	}
	return out
}

holo_vec_eq :: #force_inline proc "contextless" (a, b: Holo_Vec) -> bool {
	for i in 0 ..< 16 { if a[i] != b[i] { return false } }
	return true
}

holo_vec_xor :: #force_inline proc "contextless" (a, b: Holo_Vec) -> (out: Holo_Vec) {
	for i in 0 ..< 16 { out[i] = a[i] ~ b[i] }
	return out
}

holo_bind_gf2 :: #force_inline proc "contextless" (k, v: Holo_Vec) -> Holo_Vec {
	return holo_vec_xor(holo_rot_left_16(k, 1), v)
}

holo_xnor_dot_16 :: #force_inline proc "contextless" (a, b: Holo_Vec) -> i32 {
	agree := 0
	for w in 0 ..< 16 { agree += holo_pop64(~(a[w] ~ b[w])) }
	return i32((agree << 1) - HOLO_DIM)
}

holo_xnor_dot_prefix :: #force_inline proc "contextless" (a, b: Holo_Vec, n_words: int) -> i32 {
	agree := 0
	for w in 0 ..< n_words { agree += holo_pop64(~(a[w] ~ b[w])) }
	return i32((agree << 1) - (n_words << 6))
}

// GF(2) bundle into integer accumulator: bit 0 -> +weight, bit 1 -> -weight
holo_add_hv_i32 :: proc "contextless" (acc: []i32, hv: []u64, weight: i32) {
	for w in 0 ..< len(hv) {
		word := hv[w]
		base := w << 6
		for j in 0 ..< 64 {
			if ((word >> uint(j)) & 1) != 0 { acc[base + j] -= weight }
			else { acc[base + j] += weight }
		}
	}
}

holo_add_hv_i16_sat :: proc "contextless" (acc: []i16, hv: []u64, weight: i32) -> (sat_hits: u32) {
	for w in 0 ..< len(hv) {
		word := hv[w]
		base := w << 6
		for j in 0 ..< 64 {
			nv := i32(acc[base + j]) + (-weight if ((word >> uint(j)) & 1) != 0 else weight)
			if nv > 32767 { nv = 32767; sat_hits += 1 }
			else if nv < -32767 { nv = -32767; sat_hits += 1 }
			acc[base + j] = i16(nv)
		}
	}
	return sat_hits
}

holo_unbind_i32_gf2 :: proc "contextless" (acc: []i32, key: Holo_Vec, out: []i32) {
	rk := holo_rot_left_16(key, 1)
	for w in 0 ..< 16 {
		word := rk[w]
		base := w << 6
		for j in 0 ..< 64 {
			out[base + j] = -acc[base + j] if ((word >> uint(j)) & 1) != 0 else acc[base + j]
		}
	}
}

// Legacy BUG 0 unbind (bit 1 -> +acc, bit 0 -> -acc) ONLY to reproduce 0/16 wipeout!
holo_unbind_i32_bug0 :: proc "contextless" (acc: []i32, key: Holo_Vec, out: []i32) {
	rk := holo_rot_left_16(key, 1)
	for w in 0 ..< 16 {
		word := rk[w]
		base := w << 6
		for j in 0 ..< 64 {
			out[base + j] = acc[base + j] if ((word >> uint(j)) & 1) != 0 else -acc[base + j]
		}
	}
}

holo_binarize_i32_gf2 :: proc "contextless" (acc: []i32) -> (out: Holo_Vec) {
	for w in 0 ..< 16 {
		word: u64 = 0
		base := w << 6
		for j in 0 ..< 64 {
			if acc[base + j] < 0 { word |= u64(1) << uint(j) }
		}
		out[w] = word
	}
	return out
}

holo_dot_i32_hv_gf2 :: proc "contextless" (vec: []i32, hv: []u64) -> i64 {
	acc: i64 = 0
	for w in 0 ..< len(hv) {
		word := hv[w]
		base := w << 6
		for j in 0 ..< 64 {
			if ((word >> uint(j)) & 1) != 0 { acc -= i64(vec[base + j]) }
			else { acc += i64(vec[base + j]) }
		}
	}
	return acc
}

holo_bank_energy_i32 :: proc "contextless" (acc: []i32) -> u128 {
	e: u128 = 0
	for v in acc {
		iv := i64(v)
		e += u128(iv * iv)
	}
	return e
}

// A05: Division-free overflow-safe energy OOD gate: S > 0 && S^2 >= tau_sq * ||M||_2^2
holo_energy_admit_nodiv :: #force_inline proc "contextless" (score: i64, energy: u128, tau_sq: u64) -> bool {
	if energy == 0 || score <= 0 { return false }
	s := u128(score)
	return s * s >= u128(tau_sq) * energy
}

holo_cleanup_i32_top1 :: proc "contextless" (query: []i32, cb: []Holo_Vec) -> (best_i: int, best_s: i64, runner_s: i64) {
	best_s = min(i64)
	runner_s = min(i64)
	for i in 0 ..< len(cb) {
		lcb := cb[i]
		sc := holo_dot_i32_hv_gf2(query, lcb[:])
		if sc > best_s {
			runner_s = best_s; best_s = sc; best_i = i
		} else if sc > runner_s {
			runner_s = sc
		}
	}
	return
}

holo_cleanup_bin_top1 :: proc "contextless" (query: Holo_Vec, cb: []Holo_Vec) -> (best_i: int, best_s: i32) {
	best_s = min(i32)
	for i in 0 ..< len(cb) {
		sc := holo_xnor_dot_16(query, cb[i])
		if sc > best_s { best_s = sc; best_i = i }
	}
	return
}

// A06: Committed-clock coordinate-staggered Van der Corput decay (0 muls, 0 divs, 0 extra RAM!)
holo_vdc_bits :: #force_inline proc "contextless" (t: u32, k: uint) -> u32 {
	r: u32 = 0
	for i in uint(0) ..< k {
		if ((t >> i) & 1) != 0 { r |= u32(1) << (k - 1 - i) }
	}
	return r
}

holo_decay_vdc_i32 :: proc "contextless" (acc: []i32, write_clock: u32, k_shift: uint) {
	mask := (u32(1) << k_shift) - 1
	for j in 0 ..< len(acc) {
		v := acc[j]
		if v == 0 { continue }
		r := i32(holo_vdc_bits((write_clock + u32(j)) & mask, k_shift))
		if v > 0 { acc[j] = v - ((v + r) >> k_shift) }
		else { mag := -v; acc[j] = -(mag - ((mag + r) >> k_shift)) }
	}
}

holo_decay_vdc_i16 :: proc "contextless" (acc: []i16, write_clock: u32, k_shift: uint) {
	mask := (u32(1) << k_shift) - 1
	for j in 0 ..< len(acc) {
		v := i32(acc[j])
		if v == 0 { continue }
		r := i32(holo_vdc_bits((write_clock + u32(j)) & mask, k_shift))
		if v > 0 { acc[j] = i16(v - ((v + r) >> k_shift)) }
		else { mag := -v; acc[j] = i16(-(mag - ((mag + r) >> k_shift))) }
	}
}

holo_decay_mulshift_i32 :: proc "contextless" (acc: []i32, alpha_q16: i64) {
	for j in 0 ..< len(acc) {
		acc[j] = i32(holo_rshift_sym(i64(acc[j]) * alpha_q16, 16))
	}
}

// A03: Amplitude-estimated projected delta overwrite (0 div, eliminates negative ghost!)
holo_projected_delta_overwrite :: proc "contextless" (
	acc: []i32,
	key: Holo_Vec,
	v_new: Holo_Vec,
	cb: []Holo_Vec,
	w_write: i32,
	tau_sq: u64,
) -> (was_existing: bool, old_idx: int, c_hat: i32) {
	e := holo_bank_energy_i32(acc)
	ub: [HOLO_DIM]i32
	holo_unbind_i32_gf2(acc, key, ub[:])
	oi, os, _ := holo_cleanup_i32_top1(ub[:], cb)
	old_idx = oi
	if holo_energy_admit_nodiv(os, e, tau_sq) {
		was_existing = true
		est := (os + 512) >> 10
		if est < 0 { est = 0 }
		if est > i64(w_write) { est = i64(w_write) }
		c_hat = i32(est)
		old_pair := holo_bind_gf2(key, cb[oi])
		holo_add_hv_i32(acc, old_pair[:], -c_hat)
	}
	new_pair := holo_bind_gf2(key, v_new)
	holo_add_hv_i32(acc, new_pair[:], w_write)
	return
}
