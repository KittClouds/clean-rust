package mahoraga_mimesis_a001

// ============================================================================
// MAHORAGA-MIMESIS-A001 · Shared Types & Strictly Division-Free Integer Math
//   Standalone under Orraea-Odin/mahoraga-mimesis-a001/ (all frozen donors untouched).
//   Fuses live unmodified:
//     - mahoraga-wheel-a001 (Tile #107: L1-L4 + Walshveil + Nemesis + Jester + CBWA v2.5)
//     - mimesis             (Black-box FORMULAS / ODD_EVEN / MACHINE / old-recall / doubt)
//   Our own src/*.odin: zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

MM_MAGIC :: u32(0x4D4D_0001) // "MM" v1

Mm_Receipt_64 :: struct #align(64) {
	metric_a:    u64,
	metric_b:    u64,
	metric_c:    u64,
	metric_d:    u64,
	state_epoch: u64,
	origin_root: u64,
	ops_u32:     u32,
	arm_id:      u32,
	status:      u32,
	magic:       u32,
}
#assert(size_of(Mm_Receipt_64) == 64 && align_of(Mm_Receipt_64) == 64)

mm_rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9e37_79b9_7f4a_7c15
	z := s^
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

mm_fnv_mix :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01b3
}

mm_div_u64 :: proc "contextless" (num, den: u64) -> u64 {
	if den == 0 || num < den { return 0 }
	q: u64 = 0
	r: u64 = 0
	for shift := uint(63); ; shift -= 1 {
		r = (r << 1) | ((num >> shift) & 1)
		if r >= den {
			r -= den
			q |= (u64(1) << shift)
		}
		if shift == 0 { break }
	}
	return q
}

mm_permille :: #force_inline proc "contextless" (num, den: u64) -> u32 {
	if den == 0 { return 0 }
	return u32(mm_div_u64(num * 1000, den))
}
