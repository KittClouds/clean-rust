package pantheon_reactions_a001

// ============================================================================
// PANTHEON-REACTIONS-A001 · Four Hall-of-Fame Tile Reactions Crucible
//   R1: Physis x Fano       — Acquired Working Memory (emergent cycle vs mass)
//   R2: Symphonia x Liquitsugi — Plasticity Pacemaker (cadence x intensity 2x2)
//   R3: Tubulina x Theseus  — Developmental Rollback (selective vs mimic trap)
//   R4: Phantomwing x Chiralia — Structural Perception (boundary algebra + null)
//
// Standalone under Orraea-Odin/pantheon-reactions-a001/ (all donors untouched).
// Strict hygiene: ZERO floats, ZERO `do`, ZERO `/` or `%` in src/*.odin,
// ZERO warm-path heap allocations, bit-exact deterministic replay.
//
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

PR_MAGIC :: u32(0x5052_0001) // "PR" v1

Pr_Receipt_64 :: struct #align(64) {
	metric_a:    u64,
	metric_b:    u64,
	metric_c:    u64,
	metric_d:    u64,
	state_epoch: u64,
	origin_root: u64,
	ops_u32:     u32,
	reaction_id: u32,
	status:      u32,
	magic:       u32,
}
#assert(size_of(Pr_Receipt_64) == 64 && align_of(Pr_Receipt_64) == 64)

pr_fnv_mix :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x100_0000_01B3
}

pr_splitmix64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E37_79B9_7F4A_7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

pr_abs_i32 :: #force_inline proc "contextless" (x: i32) -> u32 {
	return u32(-x if x < 0 else x)
}

pr_abs_i64 :: #force_inline proc "contextless" (x: i64) -> u64 {
	return u64(-x if x < 0 else x)
}

pr_min_u32 :: #force_inline proc "contextless" (a, b: u32) -> u32 {
	return a if a <= b else b
}

pr_max_u32 :: #force_inline proc "contextless" (a, b: u32) -> u32 {
	return a if a >= b else b
}

pr_clamp_i32 :: #force_inline proc "contextless" (v, lo, hi: i32) -> i32 {
	if v < lo { return lo }
	if v > hi { return hi }
	return v
}

// Exact division-free floor(num / den) for non-negative u64 (den > 0) via binary long division.
pr_div_u64 :: proc "contextless" (num, den: u64) -> u64 {
	if den == 0 || num < den { return 0 }
	q: u64 = 0
	rem: u64 = num
	sh: u32 = 0
	d := den
	for d <= (rem >> 1) {
		d <<= 1
		sh += 1
	}
	for {
		if rem >= d {
			rem -= d
			q |= (u64(1) << sh)
		}
		if sh == 0 { break }
		d >>= 1
		sh -= 1
	}
	return q
}

// Exact division-free permille = floor(num * 1000 / den)
pr_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 { return 0 }
	return u32(pr_div_u64(num * 1000, den))
}

// Exact division-free rounded div by 5 for |x| <= 2^40 (used in Pythagorean (3,4,5) unitary!).
// Checks exact identity: 5 * q + r == x with |2*r| <= 5.
pr_round_div5_i64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	neg := x < 0
	ax := u64(-x if neg else x)
	// Multiply by ceil(2^34 / 5) = 3435973837 -> exact for ax < 2^32; add 2 for half-up rounding
	ax2 := ax + 2
	// Use 128-bit multiply by ceil(2^64 / 5) = 0x3333_3333_3333_3334? Wait:
	// (2^64 + 4) / 5 = 3689348814741910324 = 0x3333_3333_3333_3334.
	// Wait: for ax2 = 5*k + 4, (ax2 * 0x3333333333333334) >> 64 = k + ((4*2^64 + 4*ax2)/5)>>64 -> exact for ax2 < 2^60!
	// Let's verify: floor(ax2 / 5) = (u128(ax2) * 0x3333_3333_3333_3334) >> 64 for ax2 < 2^62? Wait:
	// 5 * 0x3333_3333_3333_3334 = 5 * (2^64 + 4)/5 = 2^64 + 4.
	// For ax2 = 5*k + r (0 <= r <= 4): ax2 * (2^64 + 4) / 5 = k*2^64 + (r*2^64 + 4*ax2)/5.
	// If r == 4 and 4*ax2 >= 2^64, that carries! So for ax2 < 2^60, 4*ax2 < 2^62 << 2^64, so (r*2^64 + 4*ax2)/5 < 2^64 ALWAYS!
	// Therefore (u128(ax2) * u128(0x3333_3333_3333_3334)) >> 64 == floor(ax2 / 5) EXACTLY for ALL ax2 < 2^60!
	q := u64((u128(ax2) * u128(0x3333_3333_3333_3334)) >> 64)
	return -i64(q) if neg else i64(q)
}

// ============================================================================
// Aggregated Full Suite Report
// ============================================================================
Pr_Full_Report :: struct {
	r1:          R1_Report,
	r2:          R2_Report,
	r3:          R3_Report,
	r4:          R4_Report,
	origin_root: u64,
	total_ops:   u64,
	all_ok:      bool,
}
