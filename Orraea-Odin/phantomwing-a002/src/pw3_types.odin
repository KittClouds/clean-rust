package phantomwing_a002

// ============================================================================
// PHANTOMWING-A002 (V3 · Unified Algebraic-Spectral Phantomwing)
// Zero floats, zero `do`, zero `/` or `%`, zero warm heap allocations.
// Imports frozen phantomwing/src read-only without mutating any donor file.
// ============================================================================

import "core:math/bits"
import pw "../../phantomwing/src"

PW3_VERSION_ID   :: u32(0x5057_0003)
PW3_PINS5_COUNT  :: 5
PW3_PINS6_COUNT  :: 6
PW3_RM2_MAX_BAS  :: 22 // 1 + 6 + C(6,2) = 22 basis vectors for RM(2,6)
PW3_MAX_MACROS   :: 8
PW3_SEEN_CAP     :: 4096
PW3_SEEN_MASK    :: PW3_SEEN_CAP - 1
PW3_MAX_CANDS    :: 2048

PW3_PINS5 := [PW3_PINS5_COUNT]u32{
	0xAAAA_AAAA,
	0xCCCC_CCCC,
	0xF0F0_F0F0,
	0xFF00_FF00,
	0xFFFF_0000,
}

PW3_PINS6 := [PW3_PINS6_COUNT]u64{
	0xAAAA_AAAA_AAAA_AAAA,
	0xCCCC_CCCC_CCCC_CCCC,
	0xF0F0_F0F0_F0F0_F0F0,
	0xFF00_FF00_FF00_FF00,
	0xFFFF_0000_FFFF_0000,
	0xFFFF_FFFF_0000_0000,
}

// Re-export donor core state check so frozen phantomwing/src is genuinely linked.
pw3_donor_core_bytes :: #force_inline proc "contextless" () -> u32 {
	return u32(size_of(pw.PW_Core_State))
}

pw3_pop32 :: #force_inline proc "contextless" (x: u32) -> int {
	return int(bits.count_ones(x))
}

pw3_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(bits.count_ones(x))
}

pw3_err32 :: #force_inline proc "contextless" (v, y, m: u32) -> int {
	return int(bits.count_ones((v ~ y) & m))
}

pw3_err64 :: #force_inline proc "contextless" (v, y, m: u64) -> int {
	return int(bits.count_ones((v ~ y) & m))
}

pw3_ctz32 :: #force_inline proc "contextless" (x: u32) -> int {
	return int(bits.count_trailing_zeros(x))
}

pw3_ctz64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(bits.count_trailing_zeros(x))
}

pw3_fnv_init :: #force_inline proc "contextless" () -> u64 {
	return 0xcbf2_9ce4_8422_2325
}

pw3_fnv_u64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01b3
}

// Pure-integer SplitMix64 PRNG with division-free Lemire multiply-high range.
PW3_Rng :: struct {
	s: u64,
}

pw3_rng_seed :: #force_inline proc "contextless" (seed: u64) -> PW3_Rng {
	x := seed + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	x = x ~ (x >> 31)
	if x == 0 { x = 1 }
	return PW3_Rng{s = x}
}

pw3_rng_u64 :: #force_inline proc "contextless" (r: ^PW3_Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

pw3_rng_u32 :: #force_inline proc "contextless" (r: ^PW3_Rng) -> u32 {
	return u32(pw3_rng_u64(r) >> 32)
}

// Division-free bounded integer draw in [0, bound) via exact 128-bit high product.
pw3_rng_range :: #force_inline proc "contextless" (r: ^PW3_Rng, bound: int) -> int {
	if bound <= 1 { return 0 }
	v := pw3_rng_u64(r)
	return int((u128(v) * u128(u64(bound))) >> 64)
}

// Scratch deduplication table (zero heap allocations on hot path).
PW3_Table64 :: struct {
	keys:  [PW3_SEEN_CAP]u64,
	used:  [PW3_SEEN_CAP]u8,
	vals:  [PW3_MAX_CANDS]u64,
	errs:  [PW3_MAX_CANDS]u8,
	count: int,
}

pw3_tbl_reset :: #force_inline proc "contextless" (t: ^PW3_Table64) {
	t.used = {}
	t.count = 0
}

pw3_tbl_put :: proc "contextless" (t: ^PW3_Table64, v: u64, e: u8) {
	h := (v * 0x9e37_79b9_7f4a_7c15) >> 52
	idx := int(h) & PW3_SEEN_MASK
	for s in 0 ..< PW3_SEEN_CAP {
		sl := (idx + s) & PW3_SEEN_MASK
		if t.used[sl] == 0 {
			if t.count < PW3_MAX_CANDS {
				t.used[sl] = 1
				t.keys[sl] = v
				t.vals[t.count] = v
				t.errs[t.count] = e
				t.count += 1
			}
			return
		}
		if t.keys[sl] == v { return }
	}
}

pw3_sort64 :: proc "contextless" (vals: []u64, errs: []u8, n: int) {
	for i in 1 ..< n {
		kv := vals[i]
		ke := errs[i]
		j := i - 1
		for j >= 0 && (errs[j] > ke || (errs[j] == ke && vals[j] > kv)) {
			vals[j + 1] = vals[j]
			errs[j + 1] = errs[j]
			j -= 1
		}
		vals[j + 1] = kv
		errs[j + 1] = ke
	}
}
