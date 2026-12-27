package her_shared

// ============================================================================
// PANTHEON · HEREDITAS (`pantheon-hereditas-a001`) · Shared Zero-Float Primitives
//
// Zero floats, zero `do`, zero `/` or `%`.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import "core:math/bits"

HER_MAGIC :: u32(0x4845_5231) // "HER1"

Disposition :: enum u8 {
	PASS    = 0,
	FAIL    = 1,
	PARTIAL = 2,
	HOLD    = 3,
}

Her_Summary :: struct {
	min, q25, med, q75, max, mean: i64,
}

her_abs_i64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

her_abs_i32 :: #force_inline proc "contextless" (x: i32) -> i32 {
	return -x if x < 0 else x
}

her_abs_int :: #force_inline proc "contextless" (x: int) -> int {
	return -x if x < 0 else x
}

her_min_int :: #force_inline proc "contextless" (a, b: int) -> int {
	return a if a < b else b
}

her_max_int :: #force_inline proc "contextless" (a, b: int) -> int {
	return a if a > b else b
}

her_clamp_i32 :: #force_inline proc "contextless" (x, lo, hi: i32) -> i32 {
	if x < lo { return lo }
	if x > hi { return hi }
	return x
}

her_splitmix64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9e37_79b9_7f4a_7c15
	z := s^
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

her_fnv_init :: #force_inline proc "contextless" () -> u64 {
	return 0xcbf2_9ce4_8422_2325
}

her_fnv_u64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01b3
}

// Shift-subtract exact unsigned 64-bit integer division without `/` or `%`.
her_div_u64 :: proc "contextless" (num, den: u64) -> (q, r: u64) {
	if den == 0 { return 0, num }
	if num < den { return 0, num }
	if den == 1 { return num, 0 }
	top_n := 63 - int(bits.count_leading_zeros(num))
	top_d := 63 - int(bits.count_leading_zeros(den))
	sh := uint(top_n - top_d)
	d := den << sh
	rem := num
	for i := int(sh); i >= 0; i -= 1 {
		if rem >= d {
			rem -= d
			q |= u64(1) << uint(i)
		}
		d >>= 1
	}
	return q, rem
}

her_div_i64 :: proc "contextless" (num, den: i64) -> i64 {
	if den == 0 { return 0 }
	neg := (num < 0) != (den < 0)
	an := u64(-num if num < 0 else num)
	ad := u64(-den if den < 0 else den)
	q, _ := her_div_u64(an, ad)
	return -i64(q) if neg else i64(q)
}

her_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 || num == 0 { return 0 }
	scaled := num * 1000
	if scaled >= den * 1000 { return 1000 }
	lo: u64 = 0
	hi: u64 = 1000
	for lo < hi {
		mid := (lo + hi + 1) >> 1
		if mid * den <= scaled { lo = mid } else { hi = mid - 1 }
	}
	return u32(lo)
}

her_summarize_i64 :: proc "contextless" (vals: []i64) -> (s: Her_Summary) {
	n := len(vals)
	if n == 0 { return }
	buf: [512]i64
	m := n if n <= 512 else 512
	sum: i64 = 0
	for i := 0; i < m; i += 1 {
		buf[i] = vals[i]
		sum += vals[i]
	}
	for i := 1; i < m; i += 1 {
		k := buf[i]
		j := i - 1
		for j >= 0 && buf[j] > k {
			buf[j + 1] = buf[j]
			j -= 1
		}
		buf[j + 1] = k
	}
	s.min = buf[0]
	s.q25 = buf[m >> 2]
	s.med = buf[m >> 1]
	idx75 := (m * 3) >> 2
	if idx75 >= m { idx75 = m - 1 }
	s.q75 = buf[idx75]
	s.max = buf[m - 1]
	s.mean = her_div_i64(sum, i64(m))
	return
}

her_disp_str :: proc(d: Disposition) -> string {
	switch d {
	case .PASS:    return "PASS"
	case .FAIL:    return "FAIL"
	case .PARTIAL: return "PARTIAL"
	case .HOLD:    return "HOLD"
	}
	return "HOLD"
}
