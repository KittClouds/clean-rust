package prismatic

import "base:intrinsics"

// Whole numbers only, no division, no allocation, every loop bounded. States are bit vectors; a parity probe with
// mask m reads parity(m & x).

Outcome :: enum u8 {
	RESOLVED,
	ACQUIRABLE,                // open now, but the menu can settle it
	AMBIGUOUS,                 // proven open: two admissible worlds disagree
	STRUCTURALLY_UNOBSERVABLE, // proven: nothing on the menu can settle it
	INCONSISTENT,              // the evidence contradicts itself under the stated fault budget
	MODEL_MISMATCH,            // no admitted model explains the evidence
	BUDGET_EXHAUSTED,          // stopped early; proves nothing
	CAPACITY_EXCEEDED,         // does not fit; proves nothing
	INSTRUMENT_UNAVAILABLE,
	AUTHORITY_DENIED,
	UNSUPPORTED,
}

pop :: #force_inline proc "contextless" (v: u64) -> int { return int(intrinsics.count_ones(v)) }
par :: #force_inline proc "contextless" (v: u64) -> u64 { return intrinsics.count_ones(v) & 1 }
low :: #force_inline proc "contextless" (v: u64) -> int { return int(intrinsics.count_trailing_zeros(v)) } // v != 0
bit :: #force_inline proc "contextless" (i: int) -> u64 { return 1 << uint(i) }
ones :: #force_inline proc "contextless" (n: int) -> u64 { return bit(n) - 1 if n < 64 else max(u64) }

Rng :: struct { s: u64 }
rng_make :: proc "contextless" (seed: u64) -> Rng { return Rng{seed * 0x9E37_79B9_7F4A_7C15 + 0xBF58_476D_1CE4_E5B9} }
rng_u64 :: #force_inline proc "contextless" (r: ^Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}
// 0..n-1 for n up to 2^31, by multiplication.
rng_below :: #force_inline proc "contextless" (r: ^Rng, n: int) -> int { return int((rng_u64(r) >> 32) * u64(n) >> 32) }

fnv64 :: proc "contextless" (b: []u8) -> (h: u64) {
	h = 0xCBF2_9CE4_8422_2325
	for x in b { h = (h ~ u64(x)) * 0x0000_0100_0000_01B3 }
	return h
}
