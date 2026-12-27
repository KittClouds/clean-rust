package pfa_shared

// ============================================================================
// PANTHEON FRONTIER ASCENSION (a001) · Shared Zero-Float Integer Primitives
//   Standing: proposed · Scientific Qualification: HOLD · Review: ai_only_self_audit
//   Strict Covenant: Zero floats, zero `do`, zero hardware `/` or `%` in hot path.
// ============================================================================

PFA_MAGIC :: u32(0x5046_4131) // "PFA1"

Disposition :: enum u8 {
	UNTESTED = 0,
	PASS     = 1,
	FAIL     = 2,
	PARTIAL  = 3,
}

Pfa_Receipt_64 :: struct #align(64) {
	magic:      u32,
	lane_id:    u16,
	flags:      u16,
	seed_root:  u64,
	ops:        u64,
	mem_bytes:  u64,
	metric_a:   i64,
	metric_b:   i64,
	digest:     u64,
	extra:      u64,
}
#assert(size_of(Pfa_Receipt_64) == 64 && align_of(Pfa_Receipt_64) == 64)

disposition_str :: proc "contextless" (d: Disposition) -> string {
	switch d {
	case .UNTESTED: return "UNTESTED"
	case .PASS:     return "PASS"
	case .FAIL:     return "FAIL"
	case .PARTIAL:  return "PARTIAL"
	}
	return "UNTESTED"
}

pfa_splitmix64 :: #force_inline proc "contextless" (x: ^u64) -> u64 {
	x^ += 0x9e3779b97f4a7c15
	z := x^
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

pfa_fnv_mix :: #force_inline proc "contextless" (h: ^u64, v: u64) {
	h^ ~= v
	h^ *= 0x100000001b3
}

pfa_abs_i32 :: #force_inline proc "contextless" (x: i32) -> u32 {
	return u32(-x if x < 0 else x)
}

pfa_abs_i64 :: #force_inline proc "contextless" (x: i64) -> u64 {
	return u64(-x if x < 0 else x)
}

// Shift-and-subtract exact division (zero `/` or `%` instructions!)
pfa_div_u64 :: proc "contextless" (num, den: u64) -> (q, r: u64) {
	if den == 0 { return 0, 0 }
	for i := 63; i >= 0; i -= 1 {
		r = (r << 1) | ((num >> uint(i)) & 1)
		if r >= den {
			r -= den
			q |= (u64(1) << uint(i))
		}
	}
	return q, r
}

pfa_div_u128 :: proc "contextless" (num, den: u128) -> (q, r: u128) {
	if den == 0 { return 0, 0 }
	for i := 127; i >= 0; i -= 1 {
		r = (r << 1) | ((num >> uint(i)) & 1)
		if r >= den {
			r -= den
			q |= (u128(1) << uint(i))
		}
	}
	return q, r
}

pfa_round_div_i128 :: proc "contextless" (num, den: i128) -> i128 {
	if den == 0 { return 0 }
	neg := (num < 0) != (den < 0)
	an := u128(-num if num < 0 else num)
	ad := u128(-den if den < 0 else den)
	q, _ := pfa_div_u128(an + (ad >> 1), ad)
	return -i128(q) if neg else i128(q)
}

pfa_isqrt_u128 :: proc "contextless" (n: u128) -> u128 {
	if n == 0 { return 0 }
	x := n
	bit := u128(1) << 126
	for bit > x { bit >>= 2 }
	res := u128(0)
	for bit != 0 {
		if x >= res + bit {
			x -= res + bit
			res = (res >> 1) + bit
		} else {
			res >>= 1
		}
		bit >>= 2
	}
	return res
}

pfa_permille :: proc "contextless" (hits, total: u64) -> u32 {
	if total == 0 { return 0 }
	q, _ := pfa_div_u64(hits * 1000, total)
	return u32(q)
}

pfa_ppm :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 { return 0 }
	q, _ := pfa_div_u128(u128(num) * 1_000_000, u128(den))
	return u32(q)
}

// Compute exact summary stats (min, q25, median, q75, max, mean) over small slice
Pfa_Summary :: struct {
	n:    u32,
	min:  i64,
	q25:  i64,
	med:  i64,
	q75:  i64,
	max:  i64,
	mean: i64,
}

pfa_summarize_i64 :: proc "contextless" (vals: []i64) -> (s: Pfa_Summary) {
	n := len(vals)
	s.n = u32(n)
	if n == 0 { return }
	// Insertion sort on bounded local buffer (max 512 entries)
	buf: [512]i64
	m := n if n <= 512 else 512
	sum := i128(0)
	for i := 0; i < m; i += 1 {
		v := vals[i]
		sum += i128(v)
		j := i
		for j > 0 && buf[j - 1] > v {
			buf[j] = buf[j - 1]
			j -= 1
		}
		buf[j] = v
	}
	s.min  = buf[0]
	s.q25  = buf[m >> 2]
	s.med  = buf[m >> 1]
	s.q75  = buf[(m * 3) >> 2]
	s.max  = buf[m - 1]
	s.mean = i64(pfa_round_div_i128(sum, i128(m)))
	return
}
